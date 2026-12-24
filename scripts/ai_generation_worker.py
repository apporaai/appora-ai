import json
import os
import re
import sys
import time
from pathlib import Path
import requests
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from google import genai
from ai_pricing import price_usage
from appora_cloud_support import inject_appora_cloud_support

BASE = os.environ["SUPABASE_URL"].rstrip("/") + "/functions/v1"
JOB_ID = os.environ["JOB_ID"]
RUN_ID = os.environ["RUN_ID"]
GH_TOKEN = os.environ["GH_TOKEN"]
GEMINI_API_KEY = os.environ["GEMINI_API_KEY"]
HEADERS = {"x-github-token": GH_TOKEN, "x-github-run-id": RUN_ID, "Content-Type": "application/json"}

def post(path, payload, timeout=90):
    response = requests.post(f"{BASE}/{path}", headers=HEADERS, json=payload, timeout=timeout)
    try:
        data = response.json()
    except Exception:
        data = {}
    if not response.ok:
        raise RuntimeError(f"{path} returned HTTP {response.status_code}: {data.get('error','request failed')}")
    return data

def extract_html(text):
    raw = str(text or "").strip()
    raw = re.sub(r"^\s*```(?:html)?\s*", "", raw, flags=re.IGNORECASE)
    raw = re.sub(r"\s*```\s*$", "", raw)
    match = re.search(r"<!DOCTYPE\s+html\b.*?</html\s*>", raw, re.IGNORECASE | re.DOTALL)
    if not match:
        raise RuntimeError("incomplete_html_response")
    html = match.group(0).strip()
    for pattern in (r"<head\b", r"<body\b", r"</body\s*>", r"</html\s*>\s*$"):
        if not re.search(pattern, html, re.IGNORECASE):
            raise RuntimeError("invalid_html_document")
    return html

def provider_status_code(error):
    for value in (getattr(error, "code", None), getattr(error, "status_code", None),
                  getattr(getattr(error, "response", None), "status_code", None)):
        try:
            if value is not None:
                return int(value)
        except (TypeError, ValueError):
            continue
    return None

def transient(error):
    code = provider_status_code(error)
    message = str(error).lower()
    return code == 429 or (code is not None and 500 <= code <= 599) or any(
        x in message for x in ("429", "resource_exhausted", "rate limit", "quota", "503", "502", "500", "504", "deadline exceeded", "timed out", "timeout", "connection reset", "connection error", "temporarily unavailable", "service unavailable")
    )

def generate_with_retry(client, contents, config):
    # Retry only transient provider/network failures; never retry validation or app-save errors.
    for attempt in range(3):
        try:
            return client.models.generate_content(
                model="gemini-3.8-flash",
                contents=contents,
                config=config,
            )
        except Exception as exc:
            if attempt >= 2 or not transient(exc):
                raise
            delay = 8 * (attempt + 1)
            print(
                f"AI_PROVIDER_RETRY attempt={attempt + 1}/2 "
                f"status_code={provider_status_code(exc)} wait_seconds={delay}",
                flush=True,
            )
            time.sleep(delay)

def safe_provider_error(error):
    message = str(error)
    message = re.sub(r"AIza[0-9A-Za-z_-]{20,}", "[REDACTED_API_KEY]", message)
    message = re.sub(r"(?i)(key|api[_-]?key)(\\s*[=:]\\s*)[^\\s,;]+", r"\\1\\2[REDACTED]", message)
    return message[:600].replace("\\n", " ")

def main():
    job = post("claim-ai-generation", {"job_id": JOB_ID})
    from google.genai import types
    client = genai.Client(api_key=GEMINI_API_KEY, http_options=types.HttpOptions(timeout=480000))
    response = generate_with_retry(
        client,
        job["prompt"],
        {"max_output_tokens": 65536},
    )

    # Gemini 3.8 Flash has a hard per-response ceiling of 65,536 output tokens.
    # If HTML is cut off at that ceiling, continue from the exact model response.
    # Each continuation is billed, so aggregate all provider usage before settlement.
    total_prompt = total_candidate = total_thinking = 0
    response_text = ""
    continuation_count = 0
    while True:
        usage = getattr(response, "usage_metadata", None)
        if usage is None:
            raise RuntimeError("provider_usage_metadata_missing")
        total_prompt += int(getattr(usage, "prompt_token_count", 0) or 0)
        total_candidate += int(getattr(usage, "candidates_token_count", 0) or 0)
        total_thinking += int(getattr(usage, "thoughts_token_count", 0) or 0)
        candidates = getattr(response, "candidates", None) or []
        finish = str(getattr(candidates[0], "finish_reason", "UNKNOWN")).split(".")[-1].upper() if candidates else "NO_CANDIDATE"
        response_text += getattr(response, "text", "") or ""
        print(
            f"AI_GENERATION_DIAGNOSTICS part={continuation_count + 1} finish_reason={finish} "
            f"prompt_tokens={total_prompt} candidate_tokens={total_candidate} "
            f"thinking_tokens={total_thinking} response_chars={len(response_text)}",
            flush=True,
        )
        try:
            html = extract_html(response_text)
            break
        except RuntimeError as exc:
            if str(exc) != "incomplete_html_response":
                raise
            if finish != "MAX_TOKENS":
                raise
            if continuation_count >= 3:
                raise RuntimeError("output_token_limit_reached")
            if not candidates or getattr(candidates[0], "content", None) is None:
                raise RuntimeError("continuation_context_missing")
            continuation_count += 1
            response = generate_with_retry(
                client,
                [
                    candidates[0].content,
                    "Continue the exact HTML document from the precise point where the previous response stopped. "
                    "Do not repeat any earlier content. Output only the remaining raw HTML, with no Markdown fences "
                    "or explanation. Finish the document with closing body and html tags.",
                ],
                {"max_output_tokens": 65536},
            )

    prompt_tokens = total_prompt
    candidate_tokens = total_candidate
    thinking_tokens = total_thinking
    html = inject_appora_cloud_support(
        html,
        job["appora_app_id"],
        job["app_name"],
        supabase_url=job["supabase_url"],
        publishable_key=job["supabase_publishable_key"],
    )
    quote = price_usage(prompt_tokens, candidate_tokens, thinking_tokens)
    actual = int(quote["credits_to_charge"])
    details = {
        "model_id": quote["model_id"],
        "pricing_version": quote["pricing_version"],
        "prompt_tokens": prompt_tokens,
        "candidate_tokens": candidate_tokens,
        "thinking_tokens": thinking_tokens,
        "provider_cost_usd": str(quote["provider_cost_usd"]),
        "provider_cost_inr": str(quote["provider_cost_inr"]),
        "gross_margin": str(quote["gross_margin"]),
        "user_id": job["user_id"],
        "appora_app_id": job["appora_app_id"],
        "operation_type": "generate",
        "continuation_count": continuation_count,
    }
    if actual > int(job["reserved_credits"]):
        raise RuntimeError("actual_usage_exceeded_reservation")
    result = post("complete-ai-generation", {
        "job_id": JOB_ID,
        "html_content": html,
        "actual_credits": actual,
        "usage_metadata": details,
    }, timeout=120)
    if not result.get("ok") or not result.get("app_id"):
        raise RuntimeError("atomic_app_save_or_credit_settlement_not_confirmed")
    print("APPORA AI generation completed and saved. Job status: succeeded.")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        # Send only a short technical code; never log the user's prompt or generated HTML.
        code = "provider_temporary_failure" if transient(exc) else str(exc).split(":", 1)[0][:80]
        try:
            post("fail-ai-generation", {"job_id": JOB_ID, "error_code": code}, timeout=60)
        except Exception:
            pass
        print(
            f"APPORA_GENERATION_ERROR type={type(exc).__name__} "
            f"status_code={provider_status_code(exc)} "
            f"transient={transient(exc)} message={safe_provider_error(exc)}",
            flush=True,
        )
        print(f"APPORA AI generation failed safely ({type(exc).__name__}).", flush=True)
        sys.exit(1)

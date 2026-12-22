import os,sys,time,re
from pathlib import Path
import requests
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT))
from google import genai
from google.genai import types
from ai_pricing import price_usage
from appora_cloud_support import inject_appora_cloud_support
BASE=os.environ["SUPABASE_URL"].rstrip("/")+"/functions/v1"
JOB_ID=os.environ["JOB_ID"];RUN_ID=os.environ["RUN_ID"];GH_TOKEN=os.environ["GH_TOKEN"];API=os.environ["GEMINI_API_KEY"]
H={"x-github-token":GH_TOKEN,"x-github-run-id":RUN_ID,"Content-Type":"application/json"}
def safe_provider_status(exc):
 value=getattr(exc,"code",None) or getattr(exc,"status_code",None) or getattr(exc,"http_status",None)
 try:
  status=int(value)
  return status if 100<=status<=599 else None
 except (TypeError,ValueError):
  return None
def retryable_provider_error(exc):
 status=safe_provider_status(exc)
 if status in (429,500,502,503,504):return True
 msg=str(exc).lower()
 return any(x in msg for x in ("429","503","502","500","504","timeout","temporarily unavailable","resource_exhausted"))
def post(payload,timeout=120):
 r=requests.post(BASE+"/ai-edit-job-runner",headers=H,json=payload,timeout=timeout)
 try:d=r.json()
 except Exception:d={}
 if not r.ok:raise RuntimeError(str(d.get("error","edit_job_operation_failed"))+":"+str(d.get("diagnostic_code","unknown")))
 return d
def extract_html(value):
 raw=str(value or "").strip();raw=re.sub(r"^\s*```(?:html)?\s*","",raw,flags=re.I);raw=re.sub(r"\s*```\s*$","",raw)
 m=re.search(r"<!DOCTYPE\s+html\b.*?</html\s*>",raw,re.I|re.S)
 if not m:raise RuntimeError("incomplete_html_response")
 html=m.group(0)
 for p in (r"<head\b",r"<body\b",r"</body\s*>",r"</html\s*>\s*$"):
  if not re.search(p,html,re.I):raise RuntimeError("invalid_html_document")
 return html
def enum_label(value):
 if value is None:return "UNKNOWN"
 return str(getattr(value,"name",None) or value).split(".")[-1].upper()[:40]
def main():
 job=post({"action":"claim","job_id":JOB_ID})
 # Bound each Gemini attempt so a slow provider cannot consume the full runner lifetime.
 client=genai.Client(api_key=API,http_options=types.HttpOptions(timeout=480000));response=None
 for attempt in range(2):
  try:
   response=client.models.generate_content(model="gemini-3.8-flash",contents=job["prompt"],config={"max_output_tokens":65536})
   break
  except Exception as e:
   status=safe_provider_status(e)
   retryable=retryable_provider_error(e)
   print(f"AI_EDIT_PROVIDER_ERROR attempt={attempt+1} exception_type={type(e).__name__[:80]} http_status={status if status is not None else 'unknown'} retryable={str(retryable).lower()}",flush=True)
   if attempt==0 and retryable:time.sleep(8);continue
   raise
 # Continue only when Gemini explicitly reports MAX_TOKENS. Keep every provider response
 # in the conversation so the model can continue from the exact cutoff. Aggregate usage
 # across all calls because every continuation is billable.
 total_p=total_c=total_t=0
 response_text=""
 finish="UNKNOWN"
 continuation_count=0
 while True:
  usage=getattr(response,"usage_metadata",None)
  if usage is None:raise RuntimeError("provider_usage_metadata_missing")
  total_p+=int(getattr(usage,"prompt_token_count",0) or 0)
  total_c+=int(getattr(usage,"candidates_token_count",0) or 0)
  total_t+=int(getattr(usage,"thoughts_token_count",0) or 0)
  candidates=getattr(response,"candidates",None) or []
  finish=enum_label(getattr(candidates[0],"finish_reason",None)) if candidates else "NO_CANDIDATE"
  piece=getattr(response,"text","") or ""
  response_text+=piece
  print(f"AI_EDIT_DIAGNOSTICS part={continuation_count+1} finish_reason={finish} prompt_tokens={total_p} candidate_tokens={total_c} thinking_tokens={total_t} response_chars={len(response_text)}",flush=True)
  try:
   html=extract_html(response_text)
   break
  except RuntimeError as e:
   if str(e)!="incomplete_html_response":raise
   if finish!="MAX_TOKENS":raise
   if continuation_count>=3:raise RuntimeError("output_token_limit_reached")
   if not candidates or getattr(candidates[0],"content",None) is None:
    raise RuntimeError("continuation_context_missing")
   continuation_count+=1
   response=client.models.generate_content(
    model="gemini-3.8-flash",
    contents=[
     candidates[0].content,
     "Continue the exact HTML document from the precise point where the previous response stopped. "
     "Do not repeat any earlier content. Output only the remaining raw HTML, with no Markdown fences "
     "or explanation. Finish the document with closing body and html tags."
    ],
    config={"max_output_tokens":65536}
   )
 p,c,t=total_p,total_c,total_t
 # Re-attach APPORA-owned integrations before validating them. Gemini may omit
 # these markers while rewriting the page; the deterministic injector restores
 # the supported cloud/auth bridge without trusting model-generated integration code.
 html=inject_appora_cloud_support(html,job["appora_app_id"],job["app_name"],supabase_url=job["supabase_url"],publishable_key=job["supabase_publishable_key"])
 if "window.APPORA.auth" in job["original_html"] and "window.APPORA.auth" not in html:raise RuntimeError("appora_auth_integration_missing")
 if "window.APPORA.data" in job["original_html"] and "window.APPORA.data" not in html:raise RuntimeError("appora_cloud_integration_missing")
 q=price_usage(p,c,t);actual=int(q["credits_to_charge"])
 if actual>int(job["reserved_credits"]):raise RuntimeError("actual_usage_exceeded_reservation")
 details={"model_id":q["model_id"],"pricing_version":q["pricing_version"],"prompt_tokens":p,"candidate_tokens":c,"thinking_tokens":t,"provider_cost_usd":str(q["provider_cost_usd"]),"provider_cost_inr":str(q["provider_cost_inr"]),"gross_margin":str(q["gross_margin"]),"operation_type":"edit","appora_app_id":job["appora_app_id"]}
 done=post({"action":"complete","job_id":JOB_ID,"html_content":html,"actual_credits":actual,"usage_metadata":details})
 if not done.get("ok") or not done.get("app_id"):raise RuntimeError("atomic_edit_save_not_confirmed")
 print("APPORA AI Edit saved and Credits settled.")
if __name__=="__main__":
 try:main()
 except Exception as e:
  status=safe_provider_status(e)
  msg=str(e).lower()
  code="provider_temporary_failure" if retryable_provider_error(e) else str(e).split(":")[0][:80]
  try:post({"action":"fail","job_id":JOB_ID,"error_code":code})
  except Exception:pass
  print(f"APPORA AI Edit failed safely; diagnostic_code={code} exception_type={type(e).__name__[:80]} http_status={status if status is not None else 'unknown'}",flush=True);sys.exit(1)

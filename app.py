
import streamlit as st
import google.genai as genai
import streamlit.components.v1 as components
from supabase import create_client
import re
import json
import uuid
import threading
import hashlib
import hmac
import requests
import time
import os
from datetime import datetime, timezone
from pathlib import Path
from collections import Counter
from ai_pricing import price_usage

ADMIN_EMAIL = "mahenderdeshwalia@gmail.com"
# Fail closed: the Production branch hides all Staging-only payment/test controls by default.
APPORA_ENV = str(os.getenv("APPORA_ENV", "production")).strip().lower()

st.set_page_config(
    page_title="APPORA AI | AI App Builder for Small Businesses in India",
    page_icon="assets/appora-icon.svg",
    layout="centered"
)

# Public introduction for search engines and first-time visitors.
st.header("APPORA AI – Create Your Own Business App with AI")
st.text(
    "APPORA AI helps small businesses and creators build apps with AI, "
    "manage app data online, and create branded Android APKs without "
    "needing to write code. Explore the app maker and start building."
)
# Public legal documents shown to visitors before account creation.
def render_legal_documents():
    legal_dir = Path(__file__).resolve().parent / "docs" / "legal"
    documents = [
        ("Privacy Policy", legal_dir / "PRIVACY_POLICY_DRAFT.md"),
        ("Terms & Conditions", legal_dir / "TERMS_AND_CONDITIONS_DRAFT.md"),
    ]
    for title, document_path in documents:
        with st.expander(title, expanded=False):
            try:
                st.markdown(document_path.read_text(encoding="utf-8"))
            except OSError:
                st.error(f"{title} is temporarily unavailable. Contact apporaai.support@gmail.com.")


# -------------------------------
# PUBLIC PRICING (DISPLAY ONLY)
# -------------------------------

st.subheader("APPORA AI Pricing")
st.caption("Har naye customer account ko registration par ek baar 100 Free Welcome Credits milenge. Har paid subscription purchase par plan Credits ke saath 100 Bonus Credits bhi milenge.")
st.caption("Subscription expiry ke baad pehle 7 din ke andar renewal par bache hue Subscription/Bonus Credits naye plan me carry forward honge. 7 din ke baad ye Credits expire ho jayenge. Top-up Credits par ye grace rule lagu nahi hota.")
st.caption(
    "HTML download free hai. Har naya Android APK build ya rebuild 100 Credits ka hai. "
    "Successfully built APK ko dobara download karna free hai."
)

with st.expander("AI Generation and Editing Credits", expanded=False):
    st.markdown(
        "AI app generation aur AI editing dono actual Gemini token usage ke hisaab se "
        "Credits charge karenge. Final per-request Credits provider ke verified input, "
        "output aur thinking-token usage se calculate honge. Failed AI requests par "
        "charge nahi lagega."
    )

with st.expander("App download and APK build", expanded=False):
    st.markdown("""
    | Action | Charge |
    |---|---:|
    | HTML download | Free |
    | New APK build / rebuild | 100 Credits each time |
    | Download an already-built APK | Free, including repeat downloads |
    """)

with st.expander("Credit top-up packs", expanded=True):
    st.markdown("""
    | Pack | Credits | Price |
    |---|---:|---:|
    | ₹199 Pack | 400 | ₹199 |
    | ₹299 Pack | 650 | ₹299 |
    """)
    st.caption(
        "Top-up validity: with an active Monthly or Yearly subscription, "
        "Credits remain valid until that active plan expires. Without an active "
        "subscription, top-up Credits remain valid for 24 hours from purchase."
    )

with st.expander("Monthly subscriptions", expanded=False):
    st.markdown("""
    | Plan | Price/month | Credits |
    |---|---:|---:|---:|
    | Basic | ₹499 | 1,000 |
    | Pro | ₹999 | 2,200 |
    | Business | ₹1,999 | 5,000 |
    """)

with st.expander("Yearly subscriptions", expanded=False):
    st.markdown("""
    | Plan | Price/year | Credits |
    |---|---:|---:|---:|
    | Basic | ₹999 | 2,000 |
    | Pro | ₹1,999 | 4,500 |
    | Business | ₹4,999 | 12,500 |
    """)

if APPORA_ENV == "staging":
    st.info(
        "Yeh APPORA AI ke approved launch prices hain. Customer payment checkout "
        "is Staging interface mein abhi enabled nahi hai; abhi yahan payment na karein."
    )
else:
    st.info(
        "Production Razorpay checkout available hai. Payment status uncertain ho to "
        "dobara payment na karein; [apporaai.support@gmail.com](mailto:apporaai.support@gmail.com) "
        "par sampark karein."
    )


# -------------------------------
# SUPABASE CONNECTION
# -------------------------------

try:
    supabase = create_client(
        st.secrets["SUPABASE_URL"],
        st.secrets["SUPABASE_PUBLISHABLE_KEY"]
    )
except Exception:
    st.error("Supabase connection nahi ho paaya. Secrets check karein.")
    st.stop()


def call_customer_apk_function(function_name, payload):
    """Call an authenticated APPORA customer APK Edge Function."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/{function_name}",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {st.session_state.access_token}",
            "Content-Type": "application/json",
        },
        json=payload,
        timeout=45,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok:
        raise RuntimeError(result.get("error") or f"APK service error ({response.status_code})")
    return result


def recover_customer_apk_job(app_id):
    """Recover the current/last APK job from the server after a page or browser restart."""
    recovered = st.session_state.setdefault("customer_apk_recovered", {})
    if recovered.get(app_id):
        return
    try:
        result = call_customer_apk_function("get-customer-apk-status", {"app_id": app_id})
        st.session_state.setdefault("customer_apk_status", {})[app_id] = result
        if result.get("job_id"):
            st.session_state.setdefault("customer_apk_jobs", {})[app_id] = result["job_id"]
        status = result.get("status")
        st.session_state.setdefault("customer_apk_active", {})[app_id] = status in ("queued", "building")
        download_url = result.get("download_url") or result.get("previous_apk_download_url")
        if download_url:
            st.session_state.setdefault("customer_apk_downloads", {})[app_id] = download_url
    except Exception as exc:
        st.session_state.setdefault("customer_apk_status", {})[app_id] = {
            "status": "checking", "message": str(exc)
        }
    finally:
        recovered[app_id] = True


@st.fragment(run_every="3s")
def render_customer_apk_progress(access_token, app_id):
    """Poll the same server-side job; refreshing this page never creates a new build."""
    job_id = st.session_state.get("customer_apk_jobs", {}).get(app_id)
    if not job_id:
        return
    active_map = st.session_state.setdefault("customer_apk_active", {})
    status_map = st.session_state.setdefault("customer_apk_status", {})
    try:
        result = call_customer_apk_function("get-customer-apk-status", {"job_id": job_id})
        status_map[app_id] = result
        status = result.get("status", "queued")
        if status in ("completed", "failed"):
            active_map[app_id] = False
        elif status in ("queued", "building"):
            active_map[app_id] = True
        download_url = result.get("download_url") or result.get("previous_apk_download_url")
        if download_url:
            st.session_state.setdefault("customer_apk_downloads", {})[app_id] = download_url
    except Exception as exc:
        result = status_map.get(app_id) or {"status": "checking", "message": str(exc)}
        status_map[app_id] = result
    status = (status_map.get(app_id) or {}).get("status", "queued")
    if status in ("queued", "building", "checking"):
        with st.status("⏳ APK build ho rahi hai…", state="running", expanded=True):
            st.write("Build status: " + ("Server se connection check ho raha hai" if status == "checking" else status.title()))
            st.caption("Page refresh ya browser close karne par bhi server par yahi build continue rahegi. Dobara Credits deduct nahi honge.")
    elif status == "completed":
        with st.status("✅ APK successfully ready hai", state="complete", expanded=True):
            st.write("APK private storage mein save hai.")
            st.caption("Is APK ko dobara download karna free hai.")
            version_name = (status_map.get(app_id) or {}).get("version_name")
            if version_name:
                st.caption(f"APK Version: {version_name}")
        download_url = st.session_state.get("customer_apk_downloads", {}).get(app_id)
        if download_url:
            st.markdown(f"[📥 Download APK]({download_url})")
    elif status == "failed":
        with st.status("❌ APK build fail ho gaya", state="error", expanded=True):
            st.write("100 reserved Credits refund ho chuke hain. Aap baad mein naya build request kar sakte hain.")
        previous_download = st.session_state.get("customer_apk_downloads", {}).get(app_id)
        if previous_download:
            st.caption("Aapka pichhla successful APK abhi bhi available hai:")
            previous_version = (status_map.get(app_id) or {}).get("previous_apk_version_name")
            if previous_version:
                st.caption(f"Available APK Version: {previous_version}")
            st.markdown(f"[📥 Download previous APK]({previous_download})")
    else:
        with st.status("⏳ APK build request received", state="running", expanded=True):
            st.write("Build queue mein hai. Status automatic check ho raha hai.")


def check_appora_internal_billing_secret(access_token, user_id):
    """Verify the Streamlit app and Edge Function share the same private secret."""
    try:
        secret = str(st.secrets["APPORA_INTERNAL_BILLING_SECRET"])
    except Exception:
        return {"configured": False, "reason": "Streamlit private billing secret is missing."}
    if not secret.strip():
        return {"configured": False, "reason": "Streamlit private billing secret is empty."}

    timestamp = str(int(datetime.now(timezone.utc).timestamp()))
    nonce = uuid.uuid4().hex
    message = f"{timestamp}.{nonce}.{user_id}"
    signature = hmac.new(secret.encode("utf-8"), message.encode("utf-8"), hashlib.sha256).hexdigest()
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/appora-billing-health",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
            "X-Appora-Timestamp": timestamp,
            "X-Appora-Nonce": nonce,
            "X-Appora-Signature": signature,
        },
        json={"action": "health", "user_id": str(user_id)},
        timeout=20,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok:
        return {"configured": False, "reason": result.get("error") or f"Health check failed ({response.status_code})."}
    return result



def load_admin_billing_summary(access_token):
    """Fetch admin-only billing data; authorization is enforced by the Production/Staging Edge Function."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/admin-billing-summary",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
        },
        json={},
        timeout=45,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok:
        raise RuntimeError(result.get("error") or f"Admin billing report error ({response.status_code})")
    return result

def check_razorpay_test_config(access_token):
    """Read-only check; the Edge Function returns only safe boolean status fields."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/check-razorpay-config",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
        },
        json={},
        timeout=30,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok:
        raise RuntimeError(result.get("error") or f"Configuration check failed ({response.status_code})")
    return result



def reconcile_razorpay_test_payment(order_id, payment_id, access_token):
    """Admin-only server verification and idempotent fulfillment of a captured Test Mode payment."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/reconcile-test-payment",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
        },
        json={"razorpay_order_id": order_id.strip(), "razorpay_payment_id": payment_id.strip()},
        timeout=60,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok and response.status_code != 202:
        raise RuntimeError(result.get("error") or f"Payment reconciliation failed ({response.status_code})")
    return result


def create_razorpay_test_order(product_code, access_token, app_id=None):
    """Create a server-validated Razorpay Test Mode order."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/create-payment-order",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
        },
        json={"product_code": product_code, "app_id": app_id},
        timeout=45,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok:
        raise RuntimeError(result.get("error") or f"Payment order error ({response.status_code})")
    return result



def call_ai_credit_billing(action, request_id, user_id, **payload):
    """Sign an authenticated internal request to the APPORA AI billing function."""
    secret = str(st.secrets["APPORA_INTERNAL_BILLING_SECRET"])
    user_id = str(user_id)
    body = {"action": action, "user_id": user_id, "request_id": request_id, **payload}
    raw_body = json.dumps(body, separators=(",", ":"), ensure_ascii=False)
    timestamp = str(int(datetime.now(timezone.utc).timestamp()))
    nonce = uuid.uuid4().hex
    signed = f"{timestamp}.{nonce}.{user_id}.{raw_body}"
    signature = hmac.new(secret.encode("utf-8"), signed.encode("utf-8"), hashlib.sha256).hexdigest()
    last_transport_error = None
    response = None
    for attempt in range(3):
        try:
            response = requests.post(
                f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/appora-ai-credit-billing",
                headers={
                    "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
                    "Authorization": f"Bearer {st.session_state.access_token}",
                    "Content-Type": "application/json",
                    "X-Appora-Timestamp": timestamp,
                    "X-Appora-Nonce": nonce,
                    "X-Appora-Signature": signature,
                },
                data=raw_body.encode("utf-8"),
                timeout=30,
            )
        except requests.RequestException as exc:
            last_transport_error = exc
            if attempt < 2:
                continue
            raise RuntimeError(
                "AI billing response confirm nahi hui. Same request ID ke saath retry safe hai; Admin review zaroori ho sakta hai."
            ) from exc

        if response.status_code == 429 or response.status_code >= 500:
            if attempt < 2:
                continue
        break

    try:
        result = response.json() if response is not None else {}
    except Exception:
        result = {}
    if response is None or not response.ok:
        status = response.status_code if response is not None else "network"
        raise RuntimeError(result.get("error") or result.get("message") or f"AI billing error ({status})")
    if not isinstance(result, dict):
        raise RuntimeError("AI billing returned an invalid response.")
    if result.get("ok") is False or result.get("error"):
        raise RuntimeError(result.get("error") or result.get("message") or result.get("reason") or "AI billing operation was not approved.")
    if result.get("ok") is not True:
        raise RuntimeError("AI billing response could not be verified; operation stopped safely.")
    # Successful RPC operations return {ok:true}; status varies by operation.
    return result




class InsufficientCreditsError(RuntimeError):
    """Structured server-confirmed quote when an AI reservation cannot be funded."""
    def __init__(self, operation, required_credits, available_credits):
        self.operation = str(operation)
        self.required_credits = max(0, int(required_credits or 0))
        self.available_credits = max(0, int(available_credits or 0))
        self.shortfall = max(0, self.required_credits - self.available_credits)
        super().__init__(f"{self.operation} ke liye paryapt Credits nahi hain.")


def render_insufficient_credits(error):
    """Show the server-confirmed minimum balance and a suitable launch package."""
    st.warning(f"{error.operation} abhi start nahi hui, kyunki Credits kam hain.")
    required_col, available_col, shortfall_col = st.columns(3)
    required_col.metric("Required Credits", f"{error.required_credits:,}")
    available_col.metric("Available Credits", f"{error.available_credits:,}")
    shortfall_col.metric("Additional Credits Needed", f"{error.shortfall:,}")
    st.caption(
        "Required Credits mein 1.25× estimated reservation rule included hai. "
        "Yeh estimate hai; final charge verified AI token usage ke hisaab se hi hoga."
    )
    packages = [
        ("₹199 Top-up", 400, "₹199"),
        ("₹299 Top-up", 650, "₹299"),
        ("Basic Monthly", 1000, "₹499/month"),
        ("Pro Monthly", 2200, "₹999/month"),
        ("Basic Yearly", 2000, "₹999/year"),
        ("Business Monthly", 5000, "₹1,999/month"),
        ("Pro Yearly", 4500, "₹1,999/year"),
        ("Business Yearly", 12500, "₹4,999/year"),
    ]
    suitable = next((item for item in packages if item[1] >= error.shortfall), None)
    if suitable:
        st.info(
            f"Single purchase mein shortfall cover karne wala smallest Credits option: "
            f"**{suitable[0]} — {suitable[1]:,} Credits ({suitable[2]})**."
        )
    else:
        st.info(
            "Is requirement ke liye ek single listed package kaafi nahi hoga; "
            "multiple top-ups/plans combine karne honge."
        )
    st.caption(
        "Production Razorpay checkout available hai. Successful payment ke baad Billing & Credits "
        "section mein balance refresh karein. Payment status uncertain ho to dobara pay na karein."
    )
    st.markdown(
        """
        <div style="display:flex;gap:10px;flex-wrap:wrap;margin:12px 0 4px">
          <a href="#appora-subscription-plans" style="flex:1;min-width:190px;text-align:center;text-decoration:none;background:#2563eb;color:white;padding:13px 12px;border-radius:9px;font-weight:700">
            📅 Buy / Renew Subscription
          </a>
          <a href="#appora-credit-topups" style="flex:1;min-width:190px;text-align:center;text-decoration:none;background:#0f766e;color:white;padding:13px 12px;border-radius:9px;font-weight:700">
            ⚡ Recharge Credits
          </a>
        </div>
        """,
        unsafe_allow_html=True,
    )
    st.caption("Button par click karke seedha Billing & Credits ke sambandhit purchase section par jaayein.")


def queue_ai_generation_job(payload):
    """Create a durable server-side job; Gemini generation runs in GitHub Actions."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/stage-ai-generation",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {st.session_state.access_token}",
            "Content-Type": "application/json",
        },
        json=payload,
        timeout=45,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if response.status_code == 402:
        raise InsufficientCreditsError(
            "AI app generation", result.get("required_credits") or payload.get("reserved_credits"),
            result.get("available_credits", result.get("balance", 0))
        )
    if not response.ok or not result.get("ok"):
        raise RuntimeError(result.get("error") or "AI generation job queue nahi ho saki.")
    return result


def get_ai_generation_job_status():
    """Restore the customer's most recent durable generation job after a refresh."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/get-ai-generation-status",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {st.session_state.access_token}",
            "Content-Type": "application/json",
        },
        json={},
        timeout=20,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok or not result.get("ok"):
        raise RuntimeError(result.get("error") or "Generation status load nahi ho saka.")
    return result.get("job")


class AIOperationInProgressError(RuntimeError):
    """Raised when another Generate/Edit job already owns the user's AI slot."""


def queue_ai_edit_job(payload):
    """Queue a durable AI Edit job; Gemini runs outside the Streamlit session."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/stage-ai-edit",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {st.session_state.access_token}",
            "Content-Type": "application/json",
        },
        json=payload,
        timeout=45,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if response.status_code == 402:
        raise InsufficientCreditsError(
            "AI Edit", result.get("required_credits") or payload.get("reserved_credits"),
            result.get("available_credits", result.get("balance", 0))
        )
    if response.status_code == 409 and result.get("reason") == "ai_operation_in_progress":
        raise AIOperationInProgressError(
            "Another AI task is already running. Please wait until it finishes or fails."
        )
    if not response.ok or not result.get("ok"):
        raise RuntimeError(result.get("error") or "AI Edit job queue nahi ho saki.")
    return result


def get_ai_edit_job_status():
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/stage-ai-edit",
        headers={"apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
                 "Authorization": f"Bearer {st.session_state.access_token}",
                 "Content-Type": "application/json"},
        json={"action": "status"}, timeout=20,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok or not result.get("ok"):
        raise RuntimeError(result.get("error") or "Edit status load nahi ho saka.")
    return result.get("job")


@st.fragment(run_every="30s")
def render_customer_notifications(current_user_id):
    """Show durable, user-scoped notifications created by database triggers."""
    try:
        response = (
            supabase.table("app_notifications")
            .select("id,category,title,message,read_at,created_at")
            .eq("user_id", str(current_user_id))
            .order("created_at", desc=True)
            .limit(20)
            .execute()
        )
        notifications = response.data or []
    except Exception as notification_error:
        print("APPORA notifications load pending: " + type(notification_error).__name__)
        return

    unread_count = sum(1 for item in notifications if not item.get("read_at"))
    with st.expander(f"🔔 Notifications ({unread_count} unread)", expanded=unread_count > 0):
        st.caption("APK build, AI Generate/Edit aur Credits ke latest 20 updates.")
        if not notifications:
            st.caption("Abhi koi notification nahi hai.")
        for item in notifications:
            left, right = st.columns([5, 1])
            with left:
                prefix = "🔵 " if not item.get("read_at") else "✓ "
                st.write(prefix + str(item.get("title") or "APPORA AI update"))
                st.write(str(item.get("message") or ""))
                created_at = str(item.get("created_at") or "").replace("T", " ")[:19]
                category = str(item.get("category") or "").replace("_", " ").title()
                st.caption(f"{category} · {created_at}")
            with right:
                if not item.get("read_at") and st.button(
                    "Mark read", key=f"appora_notification_read_{item['id']}"
                ):
                    try:
                        supabase.table("app_notifications").update(
                            {"read_at": datetime.now(timezone.utc).isoformat()}
                        ).eq("id", item["id"]).eq(
                            "user_id", str(current_user_id)
                        ).is_("read_at", "null").execute()
                        st.rerun()
                    except Exception as mark_error:
                        st.error("Notification update nahi ho saka.")
                        print("APPORA notification read update failed: " + type(mark_error).__name__)
                if st.button("Delete", key=f"appora_notification_delete_{item['id']}"):
                    try:
                        supabase.table("app_notifications").delete().eq(
                            "id", item["id"]
                        ).eq("user_id", str(current_user_id)).execute()
                        st.rerun()
                    except Exception as delete_error:
                        st.error("Notification delete nahi ho saka.")
                        print("APPORA notification delete failed: " + type(delete_error).__name__)
    st.caption("Email alerts abhi activate nahi hain; in-app notifications bina paid email service ke kaam karti hain.")


@st.fragment(run_every="5s")
def render_ai_job_progress(current_user_id):
    """Poll active generation/edit jobs and update the page without a manual refresh."""
    active = False
    try:
        generation_job = get_ai_generation_job_status()
        st.session_state["appora_generation_job"] = generation_job
        if generation_job and generation_job.get("status") in ("queued", "running"):
            st.session_state["appora_generation_job_status"] = generation_job.get("status")
            active = True
            st.info("⏳ Aapki app ban rahi hai. Jaise hi complete hogi, yahin automatic notification milegi.")
        elif not generation_job and st.session_state.get("appora_generation_job_id") and st.session_state.get("appora_generation_job_status") in ("queued", "running"):
            # Keep polling if the first status lookup is briefly unavailable after queueing.
            active = True
            st.info("⏳ Aapki app ban rahi hai. Status dobara check ho raha hai…")
        elif generation_job and generation_job.get("status") == "succeeded" and generation_job.get("saved_app_id"):
            if st.session_state.get("appora_generation_loaded_job_id") != generation_job.get("job_id"):
                completed_app = (
                    supabase.table("user_apps").select("*")
                    .eq("id", generation_job["saved_app_id"])
                    .eq("user_id", current_user_id).maybe_single().execute()
                )
                if completed_app.data:
                    saved_row = completed_app.data
                    st.session_state.generated_html = saved_row.get("html_content") or ""
                    st.session_state.generated_app_name = saved_row.get("app_name") or ""
                    st.session_state.generated_app_idea = saved_row.get("app_idea") or ""
                    st.session_state.selected_app_id = saved_row["id"]
                    st.session_state.selected_appora_app_id = saved_row.get("appora_app_id")
                    st.session_state["appora_generation_loaded_job_id"] = generation_job.get("job_id")
                    st.session_state["appora_generation_job_status"] = "succeeded"
                    st.session_state["appora_generation_success_notice"] = "✅ Aapki app ban gayi hai aur save ho gayi hai!"
                    st.session_state.my_apps = [
                        saved_row,
                        *[row for row in st.session_state.my_apps if row.get("id") != saved_row.get("id")],
                    ]
                    st.rerun(scope="app")
                active = True
        elif generation_job and generation_job.get("status") == "failed":
            st.session_state["appora_generation_job_status"] = "failed"
            st.session_state["appora_generation_error_notice"] = "❌ App generation poori nahi ho saki. Aapke purane apps safe hain; reserved Credits release kiye jayenge."
            st.rerun(scope="app")
    except Exception as generation_poll_error:
        active = bool(
            st.session_state.get("appora_generation_job_id")
            and st.session_state.get("appora_generation_job_status") in ("queued", "running")
        )
        if active:
            st.info("⏳ Aapki app ban rahi hai. Status dobara check ho raha hai…")
        print("APPORA generation auto-poll pending " + type(generation_poll_error).__name__)

    try:
        edit_job = get_ai_edit_job_status()
        st.session_state["appora_edit_job"] = edit_job
        if edit_job and edit_job.get("app_id") == st.session_state.get("selected_app_id"):
            if edit_job.get("status") in ("queued", "running"):
                active = True
                st.info("⏳ Aapki app update ho rahi hai. Complete hote hi yahin automatic notification milegi.")
            elif edit_job.get("status") == "succeeded" and edit_job.get("saved_app_id"):
                if st.session_state.get("appora_last_loaded_edit_job") != edit_job.get("id"):
                    saved_edit = (
                        supabase.table("user_apps").select("*")
                        .eq("id", edit_job["saved_app_id"])
                        .eq("user_id", current_user_id).maybe_single().execute()
                    )
                    if saved_edit.data:
                        saved_row = saved_edit.data
                        st.session_state.generated_html = saved_row.get("html_content") or st.session_state.generated_html
                        st.session_state.my_apps = [
                            saved_row if row.get("id") == saved_row.get("id") else row
                            for row in st.session_state.my_apps
                        ]
                        st.session_state["appora_last_loaded_edit_job"] = edit_job.get("id")
                        st.success("✅ AI Edit complete! Updated app isi page par save ho gayi hai.")
                        st.rerun()
            elif edit_job.get("status") == "failed":
                st.error("❌ AI Edit poori nahi ho saki. Aapki purani app safe hai; reserved Credits release kar diye jayenge.")
                st.rerun()
    except Exception as edit_poll_error:
        active = True
        print("APPORA edit auto-poll pending " + type(edit_poll_error).__name__)

    if not active:
        st.rerun()


def is_transient_gemini_error(error):
    """Provider/network failures do not count against the customer's app."""
    code = getattr(error, "code", None) or getattr(error, "status_code", None)
    try:
        code = int(code)
    except (TypeError, ValueError):
        code = None
    message = str(error).lower()
    return (
        code == 429 or (code is not None and 500 <= code <= 599)
        or any(term in message for term in (
            "429", "resource_exhausted", "rate limit", "quota", "503",
            "502", "500", "504", "deadline exceeded", "timed out",
            "timeout", "connection reset", "connection error",
            "temporarily unavailable", "service unavailable"
        ))
    )


def apply_html_edit_patch(original_html, response_text):
    """Apply validated, exact-anchor JSON patch operations to existing HTML."""
    raw = str(response_text or "").strip()
    if raw.startswith("```"):
        raw = raw.split("\n", 1)[-1].rsplit("```", 1)[0].strip()
    if not raw or len(raw) > 60000:
        raise RuntimeError("AI patch response khali ya bahut bada hai; purana app surakshit hai.")
    # Gemini may occasionally wrap otherwise-valid JSON in a short explanation or
    # Markdown fence. Recover the first complete JSON object without weakening
    # the exact-anchor and HTML safety checks below.
    patch = None
    parse_error = None
    candidates = []
    try:
        candidates.append(json.loads(raw))
    except Exception as exc:
        parse_error = exc
    # Search every JSON object in the response, not just the first one. Some
    # model responses include an outer metadata object before the actual patch.
    decoder = json.JSONDecoder()
    for start, char in enumerate(raw):
        if char not in "{[":
            continue
        try:
            candidate, _end = decoder.raw_decode(raw[start:])
            candidates.append(candidate)
        except Exception:
            continue
    for candidate in candidates:
        current = candidate
        # Accept common wrappers while still requiring the exact operations schema.
        for _depth in range(4):
            if isinstance(current, dict) and isinstance(current.get("operations"), list):
                patch = current
                break
            if isinstance(current, dict):
                wrapped = next((current.get(key) for key in
                    ("patch", "edit_patch", "result", "response", "data")
                    if isinstance(current.get(key), (dict, list))), None)
                if wrapped is not None:
                    current = wrapped
                    continue
            break
        if patch is not None:
            break
    if patch is None:
        raise RuntimeError("AI response mein operations wali JSON patch nahi mili; purana app surakshit hai.") from parse_error
    operations = patch["operations"]
    if not operations or len(operations) > 30:
        raise RuntimeError("AI edit patch mein operations ki sankhya valid nahi hai; purana app surakshit hai.")
    updated_html = str(original_html or "")
    for index, operation in enumerate(operations, start=1):
        if not isinstance(operation, dict):
            raise RuntimeError(f"Edit patch operation {index} invalid hai; purana app surakshit hai.")
        action = operation.get("action")
        anchor = operation.get("anchor")
        replacement = operation.get("content")
        if action not in ("replace", "insert_before", "insert_after"):
            raise RuntimeError(f"Edit patch operation {index} ka action supported nahi hai.")
        if not isinstance(anchor, str) or not anchor.strip() or len(anchor) > 8000:
            raise RuntimeError(f"Edit patch operation {index} ka anchor invalid hai.")
        if not isinstance(replacement, str) or not replacement.strip() or len(replacement) > 40000:
            raise RuntimeError(f"Edit patch operation {index} ka content invalid hai.")
        matches = updated_html.count(anchor)
        if matches != 1:
            raise RuntimeError(f"Edit patch operation {index} ka exact target ek baar nahi mila (matches: {matches}); purana app surakshit hai.")
        if action == "replace":
            updated_html = updated_html.replace(anchor, replacement, 1)
        elif action == "insert_before":
            updated_html = updated_html.replace(anchor, replacement + anchor, 1)
        else:
            updated_html = updated_html.replace(anchor, anchor + replacement, 1)
    if not re.search(r"<!DOCTYPE\s+html\b", updated_html, re.IGNORECASE):
        raise RuntimeError("Patch ke baad HTML document validation fail hui; purana app surakshit hai.")
    if not re.search(r"<body\b", updated_html, re.IGNORECASE) or not re.search(r"</body\s*>", updated_html, re.IGNORECASE):
        raise RuntimeError("Patch ke baad HTML body adhuri hai; purana app surakshit hai.")
    if not re.search(r"</html\s*>\s*$", updated_html, re.IGNORECASE):
        raise RuntimeError("Patch ke baad closing HTML tag missing hai; purana app surakshit hai.")
    for marker in ("window.APPORA.auth", "window.APPORA.data"):
        before_count = str(original_html or "").count(marker)
        if before_count and updated_html.count(marker) < before_count:
            raise RuntimeError("Existing APPORA login/data integration ko remove karne wala patch roka gaya.")
    return updated_html


def extract_and_validate_full_html(original_html, response_text):
    """Extract a complete regenerated HTML document and protect APPORA integrations."""
    raw = str(response_text or "").strip()
    raw = re.sub(r"^\s*```(?:html)?\s*", "", raw, flags=re.IGNORECASE)
    raw = re.sub(r"\s*```\s*$", "", raw)
    match = re.search(r"<!DOCTYPE\s+html\b.*?</html\s*>", raw, re.IGNORECASE | re.DOTALL)
    if not match:
        raise RuntimeError("AI response did not contain a complete HTML document.")
    updated_html = match.group(0).strip()
    if len(updated_html) < 100:
        raise RuntimeError("Generated HTML is unexpectedly short.")
    for pattern, message in [
        (r"<head\b", "Generated HTML is missing its head section."),
        (r"<body\b", "Generated HTML is missing its body section."),
        (r"</body\s*>", "Generated HTML has an incomplete body section."),
        (r"</html\s*>\s*$", "Generated HTML has an incomplete document ending."),
    ]:
        if not re.search(pattern, updated_html, re.IGNORECASE):
            raise RuntimeError(message)
    source = str(original_html or "")
    for marker in ("window.APPORA.auth", "window.APPORA.data"):
        if marker in source and marker not in updated_html:
            raise RuntimeError("Generated HTML omitted an existing APPORA integration.")
    return updated_html

def get_billing_summary(access_token):
    """Read the signed-in customer's own billing summary from the server."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/get-billing-summary",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
        },
        json={},
        timeout=30,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok or not result.get("ok"):
        raise RuntimeError(result.get("error") or f"Billing summary error ({response.status_code})")
    return result.get("summary") or {}



@st.fragment(run_every="5s")
def render_customer_credit_balance(access_token):
    """Refresh the signed-in customer's available Credits without a full-page reload."""
    try:
        latest = get_billing_summary(access_token)
        st.metric("Available credits", int(latest.get("balance") or 0))
    except Exception:
        st.caption("Credits balance refresh ho raha hai…")


def complete_paid_app_edit(app_id, app_format, html_content, access_token):
    """Atomically save an updated app and consume one matching paid edit entitlement."""
    response = requests.post(
        f"{st.secrets['SUPABASE_URL'].rstrip('/')}/functions/v1/complete-app-edit",
        headers={
            "apikey": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
        },
        json={"app_id": app_id, "app_format": app_format, "html_content": html_content},
        timeout=45,
    )
    try:
        result = response.json()
    except Exception:
        result = {}
    if not response.ok or not result.get("ok"):
        raise RuntimeError(result.get("error") or f"Paid edit error ({response.status_code})")
    return result


def render_customer_razorpay_checkout(product_code, access_token, customer_email):
    """Create a server-validated order and open Razorpay from one customer Pay Now action."""
    product_names = {
        "topup_99": "₹99 top-up — 200 credits",
        "topup_199": "₹199 top-up — 400 credits",
        "topup_299": "₹299 top-up — 650 credits",
        "monthly_basic": "Monthly Basic — 1,000 credits",
        "monthly_pro": "Monthly Pro — 2,200 credits",
        "monthly_business": "Monthly Business — 5,000 credits",
        "yearly_basic": "Yearly Basic — 2,000 credits",
        "yearly_pro": "Yearly Pro — 4,500 credits",
        "yearly_business": "Yearly Business — 12,500 credits",
    }
    product_name = product_names[product_code]
    product_prices = {
        "topup_99": "₹99",
        "topup_199": "₹199",
        "topup_299": "₹299",
        "monthly_basic": "₹499 / month",
        "monthly_pro": "₹999 / month",
        "monthly_business": "₹1,999 / month",
        "yearly_basic": "₹999 / year",
        "yearly_pro": "₹1,999 / year",
        "yearly_business": "₹4,999 / year",
    }
    product_display = f"{product_name} — {product_prices[product_code]}"
    subscription_products = {
        code: {"name": product_names[code], "price": product_prices[code]}
        for code in (
            "monthly_basic", "monthly_pro", "monthly_business",
            "yearly_basic", "yearly_pro", "yearly_business",
        )
    }
    plan_selector_html = ""
    if product_code in subscription_products:
        plan_options_html = "".join(
            f'<option value="{code}" {"selected" if code == product_code else ""}>{details["name"]} — {details["price"]}</option>'
            for code, details in subscription_products.items()
        )
        plan_selector_html = f"""
          <div style="margin-top:14px">
            <button type="button" id="appora-change-plan" style="background:white;color:#2563eb;border:1px solid #bfdbfe;border-radius:8px;padding:9px 13px;font-size:13px;font-weight:700;cursor:pointer">Change plan</button>
            <div id="appora-plan-picker" hidden style="margin-top:12px">
              <label for="appora-plan-select" style="display:block;font-size:13px;font-weight:700;color:#334155;margin-bottom:7px">Choose another plan</label>
              <select id="appora-plan-select" style="box-sizing:border-box;width:100%;padding:12px;border:1px solid #cbd5e1;border-radius:9px;background:white;color:#0f172a;font-size:15px">{plan_options_html}</select>
              <p style="font-size:12px;color:#64748b;margin:7px 0 0">Credits and price update automatically when you select a plan.</p>
            </div>
          </div>
        """
    values = {
        "product": product_code, "name": product_name,
        "email": customer_email or "", "token": access_token,
        "url": st.secrets["SUPABASE_URL"].rstrip("/"),
        "key": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
        "plans": subscription_products,
    }
    encoded = {key: json.dumps(value).replace("</", "<\\/") for key, value in values.items()}
    html = f"""
    <div style="box-sizing:border-box;width:100%;min-height:560px;padding:clamp(18px,4vw,36px);font-family:Arial,sans-serif;color:#172033;background:#f8fafc;border:1px solid #e2e8f0;border-radius:18px">
      <div style="max-width:760px;margin:0 auto">
        <div style="text-align:center;margin:8px 0 28px">
          <div style="font-size:13px;font-weight:700;letter-spacing:.08em;color:#2563eb;text-transform:uppercase">APPORA AI • Secure Checkout</div>
          <h2 style="font-size:clamp(23px,4vw,32px);line-height:1.2;margin:12px 0 8px;color:#0f172a">Complete your payment</h2>
          <p style="font-size:15px;line-height:1.5;color:#64748b;margin:0">Choose your preferred payment method on the secure Razorpay payment page.</p>
        </div>
        <div style="background:white;border:1px solid #e2e8f0;border-radius:14px;padding:20px;margin-bottom:20px">
          <div style="font-size:13px;color:#64748b;margin-bottom:7px">Selected plan / top-up</div>
          <div id="appora-selected-product" style="font-size:19px;font-weight:700;color:#0f172a">{product_display}</div>
          {plan_selector_html}
          <div style="font-size:13px;color:#64748b;margin-top:8px">UPI, Google Pay, PhonePe, Paytm, cards and other methods appear according to Razorpay availability for this transaction.</div>
        </div>
        <button id="appora-customer-pay" style="background:#2563eb;color:white;border:0;border-radius:10px;padding:16px 22px;font-size:16px;font-weight:700;width:100%;cursor:pointer">
          Continue to Secure Payment
        </button>
        <p id="appora-customer-payment-status" role="status" aria-live="polite" style="min-height:24px;text-align:center;margin:16px 0 0;color:#475569;font-size:14px">Your payment is processed securely by Razorpay.</p>
        <div style="text-align:center;color:#94a3b8;font-size:12px;margin-top:22px">APPORA AI never stores your card or UPI PIN.</div>
      </div>
    </div>
    <script src="https://checkout.razorpay.com/v1/checkout.js"></script>
    <script>
    (() => {{
      let productCode = {encoded["product"]}, productName = {encoded["name"]};
      const planOptions = {encoded["plans"]};
      const selectedProduct = document.getElementById("appora-selected-product");
      const changePlanButton = document.getElementById("appora-change-plan");
      const planPicker = document.getElementById("appora-plan-picker");
      const planSelect = document.getElementById("appora-plan-select");
      const customerEmail = {encoded["email"]}, accessToken = {encoded["token"]};
      if (changePlanButton && planPicker && planSelect) {{
        changePlanButton.addEventListener("click", () => {{
          planPicker.hidden = !planPicker.hidden;
          changePlanButton.textContent = planPicker.hidden ? "Change plan" : "Close plan selection";
        }});
        planSelect.addEventListener("change", () => {{
          const chosen = planOptions[planSelect.value];
          if (!chosen) return;
          productCode = planSelect.value;
          productName = chosen.name;
          selectedProduct.textContent = chosen.name + " — " + chosen.price;
          planPicker.hidden = true;
          changePlanButton.textContent = "Change plan";
        }});
      }}
      const supabaseUrl = {encoded["url"]}, publishableKey = {encoded["key"]};
      const button = document.getElementById("appora-customer-pay");
      const status = document.getElementById("appora-customer-payment-status");
      let busy = false, verifying = false;

      async function verifyPayment(payment) {{
        if (!payment || !payment.razorpay_order_id || !payment.razorpay_payment_id || !payment.razorpay_signature) {{
          status.textContent = "Payment details incomplete. Dobara pay na karein; support se sampark karein.";
          status.style.color = "#b45309"; busy = false; button.disabled = false; return;
        }}
        if (verifying) return;
        verifying = true; status.textContent = "Payment verify ho raha hai...";
        try {{
          let response, result;
          for (let attempt=0; attempt<3; attempt++) {{
            try {{
              response = await fetch(supabaseUrl + "/functions/v1/verify-payment", {{
                method:"POST", headers:{{"apikey":publishableKey,"Authorization":"Bearer "+accessToken,"Content-Type":"application/json"}},
                body:JSON.stringify({{razorpay_order_id:payment.razorpay_order_id,razorpay_payment_id:payment.razorpay_payment_id,razorpay_signature:payment.razorpay_signature}})
              }});
              result = await response.json();
              if (response.ok && result.verified) break;
              if (response.status < 500 || attempt===2) throw new Error(result.error || "Payment verification failed");
            }} catch(error) {{ if (attempt===2 || (response && response.status<500)) throw error; }}
            await new Promise(resolve=>setTimeout(resolve,attempt===0?700:1600));
          }}
          if (!response || !response.ok || !result || !result.verified) throw new Error((result && result.error)||"Verification pending");
          const f=result.fulfillment||{{}};
          if (f.pending) {{ status.textContent="Payment verified; activation pending. Dobara pay na karein. Billing & Credits refresh karein."; status.style.color="#b45309"; }}
          else if (f.eligible===false) {{ status.textContent="Order product grant ke liye eligible nahi hai. Support se sampark karein."; status.style.color="#b45309"; }}
          else {{ status.textContent="Payment verified and product activated. Billing & Credits refresh karein."; status.style.color="#087443"; }}
        }} catch(error) {{
          status.textContent="Verification pending: "+(error.message||"Dobara pay na karein; support se sampark karein.");
          status.style.color="#b45309";
        }} finally {{ verifying=false; busy=false; button.disabled=false; }}
      }}

      button.addEventListener("click", async () => {{
        if (busy) return;
        if (!window.Razorpay) {{ status.textContent="Razorpay load nahi hua. Refresh karke dobara try karein."; return; }}
        busy=true; button.disabled=true; status.textContent="Secure payment order ban raha hai...";
        try {{
          const response=await fetch(supabaseUrl+"/functions/v1/create-payment-order", {{
            method:"POST", headers:{{"apikey":publishableKey,"Authorization":"Bearer "+accessToken,"Content-Type":"application/json"}},
            body:JSON.stringify({{product_code:productCode}})
          }});
          const order=await response.json();
          if (!response.ok || !order.order_id || !order.key_id || !order.amount) throw new Error(order.error||"Order create nahi hua");
          status.textContent="Razorpay Checkout khul raha hai...";
          const checkout=new Razorpay({{
            key:order.key_id, amount:order.amount, currency:order.currency||"INR", order_id:order.order_id,
            name:"APPORA AI", description:productName, prefill:{{email:customerEmail}}, theme:{{color:"#2563eb"}},
            handler:async payment=>{{ await verifyPayment(payment); }},
            modal:{{ondismiss:()=>{{status.textContent="Checkout band hua. Payment complete hui ho to dobara pay na karein; Billing & Credits refresh karein.";busy=false;button.disabled=false;}}}}
          }});
          checkout.open();
        }} catch(error) {{
          status.textContent=error.message||"Checkout start nahi ho saka."; status.style.color="#b45309";
          busy=false; button.disabled=false;
        }}
      }});
    }})();
    </script>
    """
    components.html(html, height=620, scrolling=True)

def render_verify_callback_diagnostic(access_token):
    """Exercise the browser-to-Edge-Function verification path without creating or paying an order."""
    auth_json = json.dumps(access_token).replace("</", "<\\/")
    url_json = json.dumps(st.secrets["SUPABASE_URL"].rstrip("/")).replace("</", "<\\/")
    key_json = json.dumps(st.secrets["SUPABASE_PUBLISHABLE_KEY"]).replace("</", "<\\/")
    html = f"""
    <div style="font-family:Arial,sans-serif;padding:8px 0 14px;color:#172033;width:100%;box-sizing:border-box">
      <div style="display:flex;flex-wrap:wrap;gap:10px;align-items:stretch">
      <button id="appora-callback-diagnostic" style="background:#475569;color:white;border:0;border-radius:8px;padding:10px 14px;font-weight:700">
        Test verification connection (no payment)
      </button>
      <button id="appora-callback-simulation" style="background:#0f766e;color:white;border:0;border-radius:8px;padding:10px 14px;font-weight:700;margin-left:8px">
        Simulate Checkout success callback (no payment)
      </button>
      <button id="appora-captured-fallback-diagnostic" style="background:#7c3aed;color:white;border:0;border-radius:8px;padding:10px 14px;font-weight:700;margin:8px 0 0">
        Test captured-payment fallback (no payment)
      </button>
      <button id="appora-failure-callback-simulation" style="background:#b45309;color:white;border:0;border-radius:8px;padding:12px 14px;font-weight:700;max-width:100%;white-space:normal;line-height:1.35">
        Simulate payment.failed callback (no payment)
      </button>
      <button id="appora-razorpay-sdk-check" style="background:#1d4ed8;color:white;border:0;border-radius:8px;padding:12px 14px;font-weight:700;max-width:100%;white-space:normal;line-height:1.35">
        Check Razorpay SDK loaded (no order/payment)
      </button>
      </div>
      <div id="appora-callback-diagnostic-status" role="status" aria-live="polite" style="display:block;box-sizing:border-box;width:100%;min-height:76px;margin-top:14px;padding:12px;border:1px solid #94a3b8;border-radius:9px;background:#f8fafc;color:#172033;font-size:14px;line-height:1.5;white-space:normal;overflow-wrap:anywhere">All checks use deliberately fake IDs. They do not open Razorpay, create an order, charge money, or grant credits.</div>
    </div>
    <script src="https://checkout.razorpay.com/v1/checkout.js"></script>
    <script>
    (() => {{
      const accessToken = {auth_json};
      const supabaseUrl = {url_json};
      const publishableKey = {key_json};
      const button = document.getElementById("appora-callback-diagnostic");
      const simulateButton = document.getElementById("appora-callback-simulation");
      const status = document.getElementById("appora-callback-diagnostic-status");
      const failureSimulationButton = document.getElementById("appora-failure-callback-simulation");
      const sdkCheckButton = document.getElementById("appora-razorpay-sdk-check");
      sdkCheckButton.addEventListener("click", () => {{
        const sdk = window.Razorpay;
        if (typeof sdk === "function" && sdk.prototype &&
            typeof sdk.prototype.open === "function" && typeof sdk.prototype.on === "function") {{
          status.textContent = "Razorpay Checkout SDK loaded successfully. Constructor and open/on methods are available. No order was created, Checkout was not opened, and no payment was attempted. Live success/failure events are not tested by this check.";
          status.style.color = "#087443";
        }} else {{
          status.textContent = "Razorpay Checkout SDK is not ready or its expected methods are unavailable. No order or payment was attempted. Refresh and try again.";
          status.style.color = "#b45309";
        }}
      }});

      async function simulatedPaymentFailedHandler(event) {{
        const error = event && event.error ? event.error : {{}};
        const metadata = error.metadata || {{}};
        const failedOrderId = metadata.order_id || "order_appora_failure_callback_no_payment";
        const failedPaymentId = metadata.payment_id;
        if (!failedPaymentId || !failedOrderId) return "missing-id-handled";
        const response = await fetch(supabaseUrl + "/functions/v1/verify-captured-payment", {{
          method: "POST",
          headers: {{
            "apikey": publishableKey,
            "Authorization": "Bearer " + accessToken,
            "Content-Type": "application/json"
          }},
          body: JSON.stringify({{
            razorpay_order_id: failedOrderId,
            razorpay_payment_id: failedPaymentId
          }})
        }});
        let result = {{}};
        try {{ result = await response.json(); }} catch (_) {{}}
        if (response.status === 404 && result.error === "Order not found for this account") return "safely-rejected";
        throw new Error("HTTP " + response.status + ": " + (result.error || "Unexpected response"));
      }}

      async function simulatedCheckoutSuccessHandler(payment) {{
        if (!payment || !payment.razorpay_order_id || !payment.razorpay_payment_id || !payment.razorpay_signature) {{
          throw new Error("Fake Checkout response is incomplete.");
        }}
        const response = await fetch(supabaseUrl + "/functions/v1/verify-payment", {{
          method: "POST",
          headers: {{
            "apikey": publishableKey,
            "Authorization": "Bearer " + accessToken,
            "Content-Type": "application/json"
          }},
          body: JSON.stringify(payment)
        }});
        let result = {{}};
        try {{ result = await response.json(); }} catch (_) {{}}
        if (response.status === 404 && result.error === "Order not found for this account") {{
          return "passed";
        }}
        throw new Error("HTTP " + response.status + ": " + (result.error || "Unexpected response"));
      }}

      button.addEventListener("click", async () => {{
        button.disabled = true;
        status.textContent = "Checking secure verification endpoint...";
        try {{
          const result = await simulatedCheckoutSuccessHandler({{
            razorpay_order_id: "order_appora_callback_diagnostic_no_payment",
            razorpay_payment_id: "pay_appora_callback_diagnostic_no_payment",
            razorpay_signature: "0".repeat(64)
          }});
          status.textContent = "Connection test passed: browser reached verify-payment, login was accepted, and the fake order was safely rejected. No payment/order/credits changed.";
          status.style.color = "#087443";
        }} catch (error) {{
          status.textContent = "Connection test did not pass: " + (error.message || "Network error") + ". No payment was attempted.";
          status.style.color = "#b45309";
        }} finally {{
          button.disabled = false;
        }}
      }});

      simulateButton.addEventListener("click", async () => {{
        simulateButton.disabled = true;
        status.textContent = "Simulating Checkout success handler with fake payment details...";
        try {{
          await simulatedCheckoutSuccessHandler({{
            razorpay_order_id: "order_appora_simulated_checkout_no_payment",
            razorpay_payment_id: "pay_appora_simulated_checkout_no_payment",
            razorpay_signature: "0".repeat(64)
          }});
          status.textContent = "Simulation passed: fake Checkout success handler ran and called verify-payment; server safely rejected the fake order. No payment/order/credits changed. This does not test Razorpay's live Checkout SDK event.";
          status.style.color = "#087443";
        }} catch (error) {{
          status.textContent = "Simulation did not pass: " + (error.message || "Network error") + ". No payment was attempted.";
          status.style.color = "#b45309";
        }} finally {{
          simulateButton.disabled = false;
        }}
      }});

      failureSimulationButton.addEventListener("click", async () => {{
        failureSimulationButton.disabled = true;
        status.textContent = "Simulating payment.failed callback with fake event metadata...";
        try {{
          const result = await simulatedPaymentFailedHandler({{
            error: {{
              description: "Simulated failure event — no real payment",
              metadata: {{
                order_id: "order_APPORAFAILURE001",
                payment_id: "pay_APPORAFAILURE001"
              }}
            }}
          }});
          const missingIdResult = await simulatedPaymentFailedHandler({{
            error: {{ description: "Simulated event without payment ID", metadata: {{ order_id: "order_APPORAFAILURE002" }} }}
          }});
          if (result !== "safely-rejected" || missingIdResult !== "missing-id-handled") throw new Error("Unexpected failure callback branch result");
          status.textContent = "Failure callback simulation passed: fake payment.failed event reached verify-captured-payment and was safely rejected; missing-payment-ID branch was also handled without a request. No payment/order/credits changed. This does not trigger Razorpay's live SDK event.";
          status.style.color = "#087443";
        }} catch (error) {{
          status.textContent = "Failure callback simulation did not pass: " + (error.message || "Network error") + ". No payment was attempted.";
          status.style.color = "#b45309";
        }} finally {{
          failureSimulationButton.disabled = false;
        }}
      }});

      const capturedFallbackButton = document.getElementById("appora-captured-fallback-diagnostic");
      capturedFallbackButton.addEventListener("click", async () => {{
        capturedFallbackButton.disabled = true;
        status.textContent = "Checking captured-payment fallback with fake Razorpay IDs...";
        try {{
          const response = await fetch(supabaseUrl + "/functions/v1/verify-captured-payment", {{
            method: "POST",
            headers: {{
              "apikey": publishableKey,
              "Authorization": "Bearer " + accessToken,
              "Content-Type": "application/json"
            }},
            body: JSON.stringify({{
              razorpay_order_id: "order_APPORADIAGNOSTIC001",
              razorpay_payment_id: "pay_APPORADIAGNOSTIC001"
            }})
          }});
          let result = {{}};
          try {{ result = await response.json(); }} catch (_) {{}}
          if (response.status === 404 && result.error === "Order not found for this account") {{
            status.textContent = "Captured-payment fallback test passed: browser reached verify-captured-payment, login was accepted, and the fake order was safely rejected before contacting Razorpay. No payment/order/credits changed.";
            status.style.color = "#087443";
          }} else {{
            throw new Error("HTTP " + response.status + ": " + (result.error || "Unexpected response"));
          }}
        }} catch (error) {{
          status.textContent = "Captured-payment fallback test did not pass: " + (error.message || "Network error") + ". No payment was attempted.";
          status.style.color = "#b45309";
        }} finally {{
          capturedFallbackButton.disabled = false;
        }}
      }});
    }})();
    </script>
    """
    components.html(html, height=470, scrolling=True)


# -------------------------------
# GEMINI USAGE METERING (MEASUREMENT ONLY)
# -------------------------------

def record_gemini_usage(response, user_id, operation_type, appora_app_id=None):
    """Persist provider-reported token counts; never debit credits here."""
    usage = getattr(response, "usage_metadata", None)
    if usage is None:
        st.warning("AI response mila, lekin provider token usage metadata nahi mila.")
        return False

    def token_count(*names):
        for name in names:
            value = getattr(usage, name, None)
            if value is not None:
                try:
                    return max(0, int(value))
                except (TypeError, ValueError):
                    return None
        return None

    event = {
        "user_id": str(user_id),
        "appora_app_id": str(appora_app_id) if appora_app_id else None,
        "operation_type": operation_type,
        "model_id": "gemini-3.8-flash",
        "prompt_tokens": token_count("prompt_token_count", "prompt_tokens"),
        "output_tokens": token_count("candidates_token_count", "candidate_token_count", "output_tokens"),
        "thinking_tokens": token_count("thoughts_token_count", "thinking_token_count"),
        "total_tokens": token_count("total_token_count", "total_tokens"),
    }
    try:
        supabase.table("ai_usage_events").insert(event).execute()
        return True
    except Exception as error:
        # Do not fail an otherwise successful app generation/edit because
        # optional metering persistence is unavailable during rollout.
        print(f"APPORA usage metering insert failed: {type(error).__name__}")
        st.warning("App ban gaya, lekin token usage record save nahi ho saka. Is request ka cost report incomplete rahega.")
        return False


# -------------------------------
# GENERATED APP CLOUD DATA SUPPORT
# -------------------------------

def inject_appora_cloud_support(html, appora_app_id, app_name="Your App"):
    """Attach cloud helpers and an app-branded login panel."""
    config = json.dumps({
        "url": st.secrets["SUPABASE_URL"],
        "key": st.secrets["SUPABASE_PUBLISHABLE_KEY"],
        "appId": appora_app_id,
        "appName": app_name or "Your App"
    })

    support_script = """
<!-- APPORA CLOUD START -->
<script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2"></script>
<script>
(() => {
  const config = __APPORA_CONFIG__;
  if (!window.supabase || !window.supabase.createClient) {
    console.error("APPORA cloud library could not load.");
    document.addEventListener("DOMContentLoaded", () => {
      const blocked = document.createElement("div");
      blocked.style.cssText = "position:fixed;inset:0;z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:24px;background:#071329;color:#fff;font:16px Arial,sans-serif;text-align:center";
      blocked.textContent = "APPORA secure login could not load. Please check your internet connection and refresh this app.";
      document.body.appendChild(blocked);
    });
    return;
  }

  const client = window.supabase.createClient(config.url, config.key, {
    auth: {
      persistSession: true,
      autoRefreshToken: true,
      detectSessionInUrl: true
    }
  });

  // Durable, account-scoped local storage. Cloud sync is best-effort and never
  // blocks local CRUD. A successful save means IndexedDB committed the change.
  const DB_NAME = "appora_offline_v1";
  const DB_VERSION = 1;
  const RECORDS = "records";
  const OUTBOX = "outbox";
  let dbPromise;

  function openLocalDb() {
    if (!("indexedDB" in window)) {
      return Promise.reject(new Error("This browser does not support offline storage."));
    }
    if (!dbPromise) {
      dbPromise = new Promise((resolve, reject) => {
        const request = indexedDB.open(DB_NAME, DB_VERSION);
        request.onupgradeneeded = () => {
          const db = request.result;
          if (!db.objectStoreNames.contains(RECORDS)) {
            db.createObjectStore(RECORDS, { keyPath: "scope_key" });
          }
          if (!db.objectStoreNames.contains(OUTBOX)) {
            db.createObjectStore(OUTBOX, { keyPath: "scope_key" });
          }
        };
        request.onsuccess = () => resolve(request.result);
        request.onerror = () => reject(request.error || new Error("Could not open local database."));
      });
    }
    return dbPromise;
  }

  async function idbRequest(storeName, mode, operation) {
    const db = await openLocalDb();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(storeName, mode);
      const store = tx.objectStore(storeName);
      let request;
      try { request = operation(store); } catch (error) { reject(error); return; }
      let result;
      if (request) {
        request.onsuccess = () => { result = request.result; };
        request.onerror = () => reject(request.error || new Error("Local storage operation failed."));
      }
      tx.oncomplete = () => resolve(result);
      tx.onerror = () => reject(tx.error || new Error("Local storage transaction failed."));
      tx.onabort = () => reject(tx.error || new Error("Local storage transaction was aborted."));
    });
  }

  // File blobs use a separate local-only database so this feature never upgrades
  // or changes the existing cloud-record database used by older generated apps.
  const FILES_DB_NAME = "appora_files_v1";
  let filesDbPromise;
  function openFilesDb() {
    if (!("indexedDB" in window)) return Promise.reject(new Error("This browser does not support local file storage."));
    if (!filesDbPromise) {
      filesDbPromise = new Promise((resolve, reject) => {
        const request = indexedDB.open(FILES_DB_NAME, 1);
        request.onupgradeneeded = () => {
          if (!request.result.objectStoreNames.contains("files")) {
            request.result.createObjectStore("files", { keyPath: "scope_key" });
          }
        };
        request.onsuccess = () => resolve(request.result);
        request.onerror = () => reject(request.error || new Error("Could not open local file storage."));
      });
    }
    return filesDbPromise;
  }
  async function fileRequest(mode, operation) {
    const db = await openFilesDb();
    return new Promise((resolve, reject) => {
      const tx = db.transaction("files", mode);
      let request;
      try { request = operation(tx.objectStore("files")); } catch (error) { reject(error); return; }
      let result;
      if (request) {
        request.onsuccess = () => { result = request.result; };
        request.onerror = () => reject(request.error || new Error("Local file operation failed."));
      }
      tx.oncomplete = () => resolve(result);
      tx.onerror = () => reject(tx.error || new Error("Local file transaction failed."));
      tx.onabort = () => reject(tx.error || new Error("Local file transaction was aborted."));
    });
  }
  async function getAllFiles() {
    return fileRequest("readonly", (store) => store.getAll());
  }

  async function cachedUser() {
    const result = await client.auth.getSession();
    if (result.error) throw result.error;
    return result.data.session && result.data.session.user
      ? result.data.session.user
      : null;
  }

  async function requireUser() {
    const user = await cachedUser();
    if (!user) throw new Error("Please log in while connected to the internet before using this app offline.");
    return user;
  }

  function recordScope(userId, recordKey) {
    return config.appId + ":" + userId + ":" + String(recordKey);
  }

  // Defense in depth: reject file payloads before they can enter cloud-synced records.
  function containsInlineFilePayload(value, seen = new Set()) {
    if (value instanceof Blob || value instanceof ArrayBuffer || ArrayBuffer.isView(value)) return true;
    if (typeof value === "string") {
      if (/^data:(image|video|audio|application)\//i.test(value.trim())) return true;
      const compact = value.replace(/\s/g, "");
      if (compact.length >= 4096 && compact.length % 4 === 0 && /^[A-Za-z0-9+/]+=*$/.test(compact)) return true;
      return false;
    }
    if (!value || typeof value !== "object" || seen.has(value)) return false;
    seen.add(value);
    if (Array.isArray(value)) return value.some((item) => containsInlineFilePayload(item, seen));
    return Object.values(value).some((item) => containsInlineFilePayload(item, seen));
  }

  async function getAllFrom(storeName) {
    return idbRequest(storeName, "readonly", (store) => store.getAll());
  }

  async function syncPending(userId) {
    if (!navigator.onLine) return { synced: 0, pending: true };
    const verified = await client.auth.getUser();
    if (verified.error) throw verified.error;
    if (!verified.data.user || verified.data.user.id !== userId) {
      throw new Error("Your online session could not be verified. Local data is still safe.");
    }

    const prefix = config.appId + ":" + userId + ":";
    const pending = (await getAllFrom(OUTBOX)).filter((item) => item.scope_key.startsWith(prefix));
    let synced = 0;

    for (const item of pending) {
      if (item.operation === "delete") {
        const result = await client.from("appora_app_data").delete()
          .eq("app_id", config.appId)
          .eq("user_id", userId)
          .eq("record_key", item.record_key);
        if (result.error) throw result.error;
      } else {
        const result = await client.from("appora_app_data").upsert({
          app_id: config.appId,
          user_id: userId,
          record_key: item.record_key,
          record_data: item.record_data,
          updated_at: item.updated_at
        }, { onConflict: "app_id,user_id,record_key" });
        if (result.error) throw result.error;
      }

      await idbRequest(OUTBOX, "readwrite", (store) => store.delete(item.scope_key));
      if (item.operation !== "delete") {
        const current = await idbRequest(RECORDS, "readonly", (store) => store.get(item.scope_key));
        if (current) {
          current.pending = false;
          await idbRequest(RECORDS, "readwrite", (store) => store.put(current));
        }
      }
      synced += 1;
    }
    return { synced, pending: false };
  }

  async function refreshFromCloud(userId) {
    if (!navigator.onLine) return;
    await syncPending(userId);
    const result = await client.from("appora_app_data")
      .select("record_key,record_data,created_at,updated_at")
      .eq("app_id", config.appId)
      .eq("user_id", userId)
      .order("created_at", { ascending: true });
    if (result.error) throw result.error;

    for (const row of (result.data || [])) {
      const scopeKey = recordScope(userId, row.record_key);
      const queued = await idbRequest(OUTBOX, "readonly", (store) => store.get(scopeKey));
      if (queued) continue;
      await idbRequest(RECORDS, "readwrite", (store) => store.put({
        scope_key: scopeKey,
        user_id: userId,
        record_key: row.record_key,
        record_data: row.record_data,
        created_at: row.created_at,
        updated_at: row.updated_at,
        pending: false
      }));
    }
  }

  window.APPORA = {
    appId: config.appId,
    client,
    auth: {
      signUp: (email, password) => client.auth.signUp({
        email,
        password,
        options: { data: { account_type: "generated_app_user", appora_app_id: config.appId } }
      }),
      signIn: (email, password) => client.auth.signInWithPassword({ email, password }),
      resetPassword: (email) => {
        const pageUrl = window.location.href.split("#")[0];
        const options = /^https?:\/\//i.test(pageUrl) ? { redirectTo: pageUrl } : {};
        return client.auth.resetPasswordForEmail(email, options);
      },
      updatePassword: (password) => client.auth.updateUser({ password }),
      signOut: () => client.auth.signOut(),
      getUser: async () => {
        const localUser = await cachedUser();
        if (!localUser) return null;
        if (!navigator.onLine) return localUser;
        try {
          const result = await client.auth.getUser();
          if (result.error) return localUser;
          return result.data.user || localUser;
        } catch (_error) {
          return localUser;
        }
      },
      onChange: (callback) => client.auth.onAuthStateChange(callback)
    },
    files: {
      // File bytes are local-only. Browser preview uses IndexedDB; Android APK replaces this API with filesDir storage.
      save: async (file) => {
        const user = await requireUser();
        if (!(file instanceof Blob)) throw new Error("A File or Blob is required.");
        if (file.size < 1 || file.size > 1024 * 1024 * 1024) throw new Error("File size must be between 1 byte and 1 GB.");
        const name = String(file.name || ("upload-" + Date.now())).trim().slice(0, 120);
        if (!name) throw new Error("A file name is required.");
        const scopeKey = recordScope(user.id, "file:" + name);
        const row = { scope_key: scopeKey, user_id: user.id, name, mime_type: file.type || "application/octet-stream", size: file.size, blob: file, updated_at: new Date().toISOString() };
        await fileRequest("readwrite", (store) => store.put(row));
        return { name, mimeType: row.mime_type, size: row.size, localOnly: true };
      },
      list: async () => {
        const user = await requireUser();
        const prefix = config.appId + ":" + user.id + ":file:";
        return (await getAllFiles()).filter((item) => item.scope_key.startsWith(prefix)).map((item) => ({ name: item.name, mimeType: item.mime_type, size: item.size, updatedAt: item.updated_at }));
      },
      read: async (name) => {
        const user = await requireUser();
        const scopeKey = recordScope(user.id, "file:" + String(name));
        const item = await fileRequest("readonly", (store) => store.get(scopeKey));
        if (!item || !(item.blob instanceof Blob)) throw new Error("File not found.");
        return item.blob;
      },
      export: async (name) => {
        const blob = await window.APPORA.files.read(name);
        const url = URL.createObjectURL(blob);
        const link = document.createElement("a");
        link.href = url;
        link.download = String(name);
        link.style.display = "none";
        document.body.appendChild(link);
        link.click();
        link.remove();
        setTimeout(() => URL.revokeObjectURL(url), 60000);
        return { name: String(name), exported: true };
      },
      delete: async (name) => {
        const user = await requireUser();
        const scopeKey = recordScope(user.id, "file:" + String(name));
        await fileRequest("readwrite", (store) => store.delete(scopeKey));
        return true;
      }
    },
    data: {
      list: async () => {
        const user = await requireUser();
        if (navigator.onLine) {
          try { await refreshFromCloud(user.id); } catch (error) {
            console.warn("APPORA cloud sync paused; showing local data.", error);
          }
        }
        const prefix = config.appId + ":" + user.id + ":";
        const rows = (await getAllFrom(RECORDS))
          .filter((item) => item.scope_key.startsWith(prefix))
          .map((item) => ({
            record_key: item.record_key,
            record_data: item.record_data,
            created_at: item.created_at,
            updated_at: item.updated_at,
            _appora_pending_sync: Boolean(item.pending)
          }));
        return rows.sort((a, b) => String(a.created_at).localeCompare(String(b.created_at)));
      },
      save: async (recordKey, recordData) => {
        const user = await requireUser();
        if (recordKey === undefined || recordKey === null || String(recordKey) === "") {
          throw new Error("A record key is required.");
        }
        if (containsInlineFilePayload(recordData)) {
          throw new Error("File content is local-only. Use window.APPORA.files.save(file); do not save file bytes in business records.");
        }
        const key = String(recordKey);
        const scopeKey = recordScope(user.id, key);
        const now = new Date().toISOString();
        const existing = await idbRequest(RECORDS, "readonly", (store) => store.get(scopeKey));
        const row = {
          scope_key: scopeKey,
          user_id: user.id,
          record_key: key,
          record_data: recordData,
          created_at: existing ? existing.created_at : now,
          updated_at: now,
          pending: true
        };
        await idbRequest(RECORDS, "readwrite", (store) => store.put(row));
        await idbRequest(OUTBOX, "readwrite", (store) => store.put({
          scope_key: scopeKey,
          operation: "save",
          record_key: key,
          record_data: recordData,
          updated_at: now
        }));
        if (navigator.onLine) {
          try { await syncPending(user.id); } catch (error) {
            console.warn("APPORA local save complete; cloud sync will retry.", error);
          }
        }
        return true;
      },
      remove: async (recordKey) => {
        const user = await requireUser();
        const key = String(recordKey);
        const scopeKey = recordScope(user.id, key);
        const now = new Date().toISOString();
        await idbRequest(RECORDS, "readwrite", (store) => store.delete(scopeKey));
        await idbRequest(OUTBOX, "readwrite", (store) => store.put({
          scope_key: scopeKey,
          operation: "delete",
          record_key: key,
          updated_at: now
        }));
        if (navigator.onLine) {
          try { await syncPending(user.id); } catch (error) {
            console.warn("APPORA local delete complete; cloud sync will retry.", error);
          }
        }
        return true;
      }
    },
    sync: async () => {
      const user = await requireUser();
      return syncPending(user.id);
    },
    status: async () => {
      const user = await requireUser();
      const prefix = config.appId + ":" + user.id + ":";
      const pending = (await getAllFrom(OUTBOX)).filter((item) => item.scope_key.startsWith(prefix)).length;
      return { online: navigator.onLine, pending, mode: navigator.onLine ? "online" : "offline" };
    }
  };

  window.addEventListener("online", async () => {
    try {
      const user = await cachedUser();
      if (user) await syncPending(user.id);
    } catch (error) {
      console.warn("APPORA sync will retry later.", error);
    }
  });

  // A built-in login gate protects every generated app, even if its AI-created
  // business interface does not implement its own authentication screen.
  document.addEventListener("DOMContentLoaded", async () => {
    const gate = document.createElement("div");
    gate.id = "appora-auth-gate";
    gate.innerHTML = `
      <style>
        #appora-auth-gate{position:fixed;inset:0;z-index:2147483647;display:flex;align-items:center;justify-content:center;padding:16px;background:rgba(5,13,29,.96);font-family:Inter,Arial,sans-serif;box-sizing:border-box;overflow-y:auto}
        #appora-auth-gate *{box-sizing:border-box}
        #appora-auth-gate .appora-auth-card{width:min(100%,390px);max-height:calc(100dvh - 32px);overflow-y:auto;padding:clamp(20px,5vw,28px);border:1px solid rgba(255,255,255,.55);border-radius:22px;background:#fff;color:#172033;box-shadow:0 24px 70px rgba(0,0,0,.38)}
        #appora-auth-gate .appora-auth-brand{width:42px;height:42px;margin:0 auto 12px;border-radius:14px;display:grid;place-items:center;background:linear-gradient(135deg,#2563eb,#0f766e);color:#fff;font-size:20px;font-weight:800}
        #appora-auth-gate h2{margin:0 0 7px;text-align:center;font-size:clamp(21px,5vw,25px);line-height:1.2;font-weight:800;letter-spacing:-.5px}
        #appora-auth-gate p{margin:0 0 18px;text-align:center;color:#647084;font-size:14px;line-height:1.45}
        #appora-auth-gate .appora-auth-tabs{display:grid;grid-template-columns:1fr 1fr;gap:5px;margin:0 0 16px;padding:4px;border-radius:12px;background:#eef2f7}
        #appora-auth-gate .appora-auth-tabs button{margin:0;padding:10px;border-radius:9px;background:transparent;color:#526075;font-size:14px}
        #appora-auth-gate .appora-auth-tabs button.active{background:#fff;color:#1d4ed8;box-shadow:0 1px 5px rgba(15,23,42,.12)}
        #appora-auth-gate label{display:block;margin:11px 0 5px;font-weight:650;font-size:13px;color:#334155}
        #appora-auth-gate input{width:100%;min-height:44px;padding:10px 12px;border:1px solid #d5dce6;border-radius:10px;background:#fff;font-size:16px;outline:none}
        #appora-auth-gate input:focus{border-color:#3b82f6;box-shadow:0 0 0 3px rgba(59,130,246,.12)}
        #appora-auth-gate button{width:100%;margin-top:12px;padding:12px;border:0;border-radius:10px;background:#2563eb;color:#fff;font-weight:700;font-size:15px;cursor:pointer}
        #appora-auth-gate .appora-auth-secondary{background:#0f766e}
        #appora-auth-gate .appora-auth-link{margin-top:9px;padding:7px;background:transparent;color:#2563eb;font-size:13px;font-weight:650}
        #appora-auth-gate #appora-auth-status{min-height:18px;margin-top:10px;color:#a16207;font-size:13px;line-height:1.4;text-align:center}
        #appora-logout{position:fixed;right:14px;top:14px;z-index:2147483646;border:0;border-radius:999px;padding:10px 14px;background:#172033;color:#fff;font-weight:700;cursor:pointer;display:none}
        @media(max-height:620px){#appora-auth-gate .appora-auth-card{padding:16px}#appora-auth-gate .appora-auth-brand{width:34px;height:34px;margin-bottom:8px}#appora-auth-gate p{margin-bottom:12px}#appora-auth-gate label{margin-top:8px}}
      </style>
      <div class="appora-auth-card">
        <div class="appora-auth-brand" aria-hidden="true">A</div>
        <h2>Login to Your App</h2>
        <p>Your business data is private to your account.</p>
        <div class="appora-auth-tabs" role="tablist" aria-label="Account access">
          <button id="appora-login-tab" class="active" type="button" role="tab" aria-selected="true">Sign In</button>
          <button id="appora-signup-tab" type="button" role="tab" aria-selected="false">Create Account</button>
        </div>
        <form id="appora-login-form">
          <label for="appora-login-email">Email</label>
          <input id="appora-login-email" type="email" autocomplete="email" required>
          <label for="appora-login-password">Password</label>
          <input id="appora-login-password" type="password" autocomplete="current-password" required>
          <button type="submit">Login</button>
        </form>
        <button id="appora-forgot-toggle" type="button" class="appora-auth-link">Forgot password?</button>
        <button id="appora-back-to-login" type="button" class="appora-auth-link" style="display:none">Back to sign in</button>
        <form id="appora-reset-form" style="display:none">
          <label for="appora-reset-email">Account Email</label>
          <input id="appora-reset-email" type="email" autocomplete="email" required>
          <button type="submit">Send Password Reset Link</button>
        </form>
        <form id="appora-update-password-form" style="display:none">
          <label for="appora-new-password">New Password</label>
          <input id="appora-new-password" type="password" minlength="8" autocomplete="new-password" required>
          <label for="appora-confirm-password">Confirm New Password</label>
          <input id="appora-confirm-password" type="password" minlength="8" autocomplete="new-password" required>
          <button type="submit">Update Password</button>
        </form>
        <form id="appora-signup-form" style="display:none">
          <label for="appora-signup-email">Email</label>
          <input id="appora-signup-email" type="email" autocomplete="email" required>
          <label for="appora-signup-password">Create password</label>
          <input id="appora-signup-password" type="password" minlength="6" autocomplete="new-password" required>
          <button class="appora-auth-secondary" type="submit">Create Account</button>
        </form>
        <div id="appora-auth-status" role="status" aria-live="polite"></div>
      </div>`;
    document.body.appendChild(gate);

    // Give every generated app its own recognizable login-panel heading.
    const safeAppName = String(config.appName || "Your App");
    gate.querySelector(".appora-auth-card h2").textContent = "Welcome to " + safeAppName;
    gate.querySelector(".appora-auth-card > p").textContent =
      "Sign in to continue to " + safeAppName + ". Your account data is protected.";

    const logout = document.createElement("button");
    logout.id = "appora-logout";
    logout.type = "button";
    logout.textContent = "Log out";
    document.body.appendChild(logout);

    const status = gate.querySelector("#appora-auth-status");
    const loginForm = gate.querySelector("#appora-login-form");
    const signupForm = gate.querySelector("#appora-signup-form");
    const resetForm = gate.querySelector("#appora-reset-form");
    const updatePasswordForm = gate.querySelector("#appora-update-password-form");
    const tabs = gate.querySelector(".appora-auth-tabs");
    const forgotButton = gate.querySelector("#appora-forgot-toggle");
    const backButton = gate.querySelector("#appora-back-to-login");
    const setAuthView = (view) => {
      loginForm.style.display = view === "login" ? "block" : "none";
      signupForm.style.display = view === "signup" ? "block" : "none";
      resetForm.style.display = view === "forgot" ? "block" : "none";
      updatePasswordForm.style.display = view === "update" ? "block" : "none";
      tabs.style.display = view === "forgot" || view === "update" ? "none" : "grid";
      forgotButton.style.display = view === "login" ? "block" : "none";
      backButton.style.display = view === "forgot" ? "block" : "none";
      gate.querySelector("#appora-login-tab").classList.toggle("active", view === "login");
      gate.querySelector("#appora-signup-tab").classList.toggle("active", view === "signup");
      gate.querySelector("#appora-login-tab").setAttribute("aria-selected", String(view === "login"));
      gate.querySelector("#appora-signup-tab").setAttribute("aria-selected", String(view === "signup"));
    };
    gate.querySelector("#appora-login-tab").addEventListener("click", () => { setAuthView("login"); status.textContent = ""; });
    gate.querySelector("#appora-signup-tab").addEventListener("click", () => { setAuthView("signup"); status.textContent = ""; });
    backButton.addEventListener("click", () => { setAuthView("login"); status.textContent = ""; });
    setAuthView("login");
    const setSignedIn = (signedIn) => {
      gate.style.display = signedIn ? "none" : "flex";
      logout.style.display = signedIn ? "block" : "none";
    };

    gate.querySelector("#appora-forgot-toggle").addEventListener("click", () => {
      const loginEmail = gate.querySelector("#appora-login-email").value.trim();
      if (loginEmail) gate.querySelector("#appora-reset-email").value = loginEmail;
      setAuthView("forgot");
      status.textContent = "Enter the email used for this account.";
    });

    gate.querySelector("#appora-reset-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const email = gate.querySelector("#appora-reset-email").value.trim();
      status.textContent = "Sending password reset link...";
      try {
        const result = await window.APPORA.auth.resetPassword(email);
        status.textContent = result.error
          ? result.error.message
          : "If this email has an account, a password reset link has been sent. Check your inbox and spam folder.";
      } catch (error) {
        status.textContent = error.message || "Could not send the reset link. Please try again.";
      }
    });

    gate.querySelector("#appora-update-password-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const password = gate.querySelector("#appora-new-password").value;
      const confirmPassword = gate.querySelector("#appora-confirm-password").value;
      if (password.length < 8) {
        status.textContent = "Password must be at least 8 characters.";
        return;
      }
      if (password !== confirmPassword) {
        status.textContent = "Passwords do not match.";
        return;
      }
      status.textContent = "Updating password...";
      try {
        const result = await window.APPORA.auth.updatePassword(password);
        if (result.error) {
          status.textContent = result.error.message;
        } else {
          status.textContent = "Password updated successfully. You can now continue using the app.";
          setAuthView("login");
        }
      } catch (error) {
        status.textContent = error.message || "Password update failed. Please try again.";
      }
    });

    gate.querySelector("#appora-login-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      status.textContent = "Logging in...";
      const email = gate.querySelector("#appora-login-email").value.trim();
      const password = gate.querySelector("#appora-login-password").value;
      try {
        const result = await window.APPORA.auth.signIn(email, password);
        status.textContent = result.error ? result.error.message : "Login successful.";
      } catch (error) {
        status.textContent = error.message || "Login failed. Please try again.";
      }
    });

    gate.querySelector("#appora-signup-form").addEventListener("submit", async (event) => {
      event.preventDefault();
      status.textContent = "Creating account...";
      const email = gate.querySelector("#appora-signup-email").value.trim();
      const password = gate.querySelector("#appora-signup-password").value;
      try {
        const result = await window.APPORA.auth.signUp(email, password);
        if (result.error) {
          status.textContent = result.error.message;
        } else if (!result.data.session) {
          status.textContent = "Account created. Please confirm your email, then log in here.";
        } else {
          status.textContent = "Account created successfully.";
        }
      } catch (error) {
        status.textContent = error.message || "Account creation failed. Please try again.";
      }
    });

    logout.addEventListener("click", async () => {
      const result = await window.APPORA.auth.signOut();
      if (result.error) window.alert(result.error.message);
    });

    client.auth.onAuthStateChange((event, session) => {
      if (event === "PASSWORD_RECOVERY" && session) {
        gate.style.display = "flex";
        logout.style.display = "none";
        setAuthView("update");
        status.textContent = "Choose a new password for your account.";
        return;
      }
      setSignedIn(Boolean(session && session.user));
    });
    try {
      const user = await window.APPORA.auth.getUser();
      setSignedIn(Boolean(user));
    } catch (_error) {
      setSignedIn(false);
    }
  });
  // Automatically add APPORA AI attribution to every generated app.
  // Skip insertion when the app already contains this exact branding text.
  document.addEventListener("DOMContentLoaded", () => {
    const hasBranding = Array.from(document.querySelectorAll("body *")).some((element) => {
      return element.children.length === 0 &&
        /powered by appora ai/i.test(element.textContent || "");
    });
    if (hasBranding) return;

    const footer = document.createElement("div");
    footer.id = "appora-powered-by";
    footer.textContent = "Powered by APPORA AI";
    footer.style.cssText = "box-sizing:border-box;width:100%;margin:24px 0 0;padding:14px 12px;text-align:center;color:#8793a8;font:600 12px/1.5 Arial,sans-serif;letter-spacing:.3px;background:transparent;";
    document.body.appendChild(footer);
  });
})();
</script>
<!-- APPORA CLOUD END -->
""".replace("__APPORA_CONFIG__", config)

    # Replace an older injected block if an existing app is edited again.
    html = re.sub(
        r"<!-- APPORA CLOUD START -->.*?<!-- APPORA CLOUD END -->",
        "",
        html,
        flags=re.IGNORECASE | re.DOTALL
    )
    if re.search(r"</head\s*>", html, flags=re.IGNORECASE):
        return re.sub(
            r"</head\s*>",
            lambda match: support_script + chr(10) + match.group(0),
            html,
            count=1,
            flags=re.IGNORECASE
        )
    return re.sub(
        r"</body\s*>",
        lambda match: support_script + chr(10) + match.group(0),
        html,
        count=1,
        flags=re.IGNORECASE
    )


# -------------------------------
# PER-USER GENERATION LOCK
# -------------------------------

@st.cache_resource
def _generation_lock_registry():
    return {"guard": threading.Lock(), "locks": {}, "last_successful_requests": {}}


def _get_generation_lock(user_id):
    registry = _generation_lock_registry()
    key = str(user_id)
    with registry["guard"]:
        if key not in registry["locks"]:
            registry["locks"][key] = threading.Lock()
        return registry["locks"][key]


def _generation_request_fingerprint(app_name, idea):
    normalized_request = f"{app_name.strip()}\0{idea.strip()}"
    return hashlib.sha256(normalized_request.encode("utf-8")).hexdigest()


def _was_generation_request_saved(user_id, request_fingerprint):
    registry = _generation_lock_registry()
    with registry["guard"]:
        return registry["last_successful_requests"].get(str(user_id)) == request_fingerprint


def _mark_generation_request_saved(user_id, request_fingerprint):
    registry = _generation_lock_registry()
    with registry["guard"]:
        registry["last_successful_requests"][str(user_id)] = request_fingerprint


# -------------------------------
# SESSION STATE + BROWSER AUTH BRIDGE
# -------------------------------

if "access_token" not in st.session_state:
    st.session_state.access_token = None

if "refresh_token" not in st.session_state:
    st.session_state.refresh_token = None

if "my_apps" not in st.session_state:
    st.session_state.my_apps = []

if "generated_html" not in st.session_state:
    st.session_state.generated_html = ""

if "generated_app_name" not in st.session_state:
    st.session_state.generated_app_name = ""

if "generated_app_idea" not in st.session_state:
    st.session_state.generated_app_idea = ""

if "selected_app_id" not in st.session_state:
    st.session_state.selected_app_id = None

if "selected_appora_app_id" not in st.session_state:
    st.session_state.selected_appora_app_id = None

# Browser persistence is scoped to this APPORA Staging origin and user browser.
# Streamlit Session State is tied to its WebSocket and is reset by a browser
# refresh. Keep the Supabase session in this browser's local storage so the
# authenticated customer can safely restore it after a page reload.
_appora_auth_bridge = components.declare_component(
    "appora_auth_bridge",
    path=str(Path(__file__).parent / "auth_bridge"),
)
_auth_bridge_action = st.session_state.get("appora_auth_bridge_action", "restore")
_auth_bridge_payload = None
if _auth_bridge_action == "save" and st.session_state.access_token and st.session_state.refresh_token:
    _auth_bridge_payload = {
        "access_token": st.session_state.access_token,
        "refresh_token": st.session_state.refresh_token,
    }

_auth_bridge_value = _appora_auth_bridge(
    action=_auth_bridge_action,
    session=_auth_bridge_payload,
    key="appora_auth_bridge",
)

if _auth_bridge_action == "restore" and not st.session_state.access_token:
    if isinstance(_auth_bridge_value, dict) and _auth_bridge_value.get("action") == "restore":
        _stored_session = _auth_bridge_value.get("session") or {}
        if _stored_session.get("access_token") and _stored_session.get("refresh_token"):
            st.session_state.access_token = _stored_session["access_token"]
            st.session_state.refresh_token = _stored_session["refresh_token"]

elif _auth_bridge_action == "save":
    if isinstance(_auth_bridge_value, dict) and _auth_bridge_value.get("action") == "saved":
        st.session_state.appora_auth_bridge_action = "restore"
    elif isinstance(_auth_bridge_value, dict) and _auth_bridge_value.get("action") == "error":
        st.warning("Login is active, but this browser could not save the session. Please keep this tab open and sign in again if it reloads.")

elif _auth_bridge_action == "clear":
    if isinstance(_auth_bridge_value, dict) and _auth_bridge_value.get("action") == "cleared":
        st.session_state.appora_auth_bridge_action = "restore"

# Rehydrate and validate every restored/current session with Supabase.
# set_session automatically refreshes an expired access token using the
# one-time refresh token. The refreshed pair is persisted back to this browser.
if st.session_state.access_token and st.session_state.refresh_token:
    try:
        _session_response = supabase.auth.set_session(
            st.session_state.access_token,
            st.session_state.refresh_token,
        )
        if _session_response.session:
            _new_access_token = _session_response.session.access_token
            _new_refresh_token = _session_response.session.refresh_token
            if (
                _new_access_token != st.session_state.access_token
                or _new_refresh_token != st.session_state.refresh_token
            ):
                st.session_state.access_token = _new_access_token
                st.session_state.refresh_token = _new_refresh_token
                st.session_state.appora_auth_bridge_action = "save"
                # Persist rotated refresh tokens before any further user action.
                st.rerun()
    except Exception:
        st.session_state.access_token = None
        st.session_state.refresh_token = None
        st.session_state.appora_auth_bridge_action = "clear"
        st.session_state.my_apps = []
        st.rerun()

# -------------------------------
# PROFESSIONAL APPORA DESIGN
# -------------------------------

st.markdown("""
<style>

.stApp {
    background: linear-gradient(135deg,#071329,#101b3c);
    color: white;
}

header,
#MainMenu,
footer,
.stDeployButton {
    display: none !important;
    visibility: hidden !important;
}

[data-testid="stToolbar"],
[data-testid="stFooter"],
[data-testid="stDecoration"],
[data-testid="stAppDeployButton"] {
    display: none !important;
    visibility: hidden !important;
}

.main .block-container {
    max-width: 900px;
    padding-top: 1.5rem;
    padding-bottom: 2rem;
}

.brand {
    text-align: center;
    padding: 20px 5px;
}

.brand h1 {
    font-size: 44px;
    font-weight: 900;
    color: white;
    margin-bottom: 5px;
}

.brand span {
    background: linear-gradient(90deg,#00d4ff,#a855f7);
    -webkit-background-clip: text;
    -webkit-text-fill-color: transparent;
}

.tagline {
    color: #b8c8e8;
    font-size: 17px;
}

.panel {
    background: #142344;
    border: 1px solid #29436e;
    border-radius: 18px;
    padding: 20px;
    margin: 15px 0;
}

.stTextInput label,
.stTextArea label {
    color: white !important;
}

.stTextInput input,
.stTextArea textarea {
    background: #0b1730 !important;
    color: white !important;
    border: 1px solid #38527c !important;
    border-radius: 10px !important;
}

.stButton button,
.stDownloadButton button {
    background: linear-gradient(90deg,#087cff,#9333ea);
    color: white;
    border: none;
    border-radius: 12px;
    font-weight: bold;
    width: 100%;
    padding: 10px;
}

.stTabs [data-baseweb="tab"] {
    color: white;
}

.footer {
    text-align: center;
    color: #8da4c8;
    padding: 25px;
    font-size: 13px;
}

</style>
""", unsafe_allow_html=True)

# -------------------------------
# BRAND HEADER
# -------------------------------

st.markdown("""
<div class="brand">
    <h1>🚀 APPORA <span>AI</span></h1>
    <div class="tagline">AI App Maker</div>
    <p style="color:white;font-size:18px;">
        Build Your Ideas. Create Your Apps.
    </p>
</div>
""", unsafe_allow_html=True)

# Public Android APK download button (visible before login)
st.markdown("""
<div style="text-align:center;margin:12px 0 22px 0;">
  <a href="https://github.com/apporaai/appora-ai/releases/download/v1.0.2/app-debug.apk"
     style="display:inline-block;background:linear-gradient(90deg,#087cff,#9333ea);color:white;padding:13px 24px;border-radius:12px;text-decoration:none;font-weight:700;font-size:16px;">
     📥 Download APPORA AI Android App (APK)
  </a>
  <div style="color:#b8c8e8;font-size:13px;margin-top:7px;">Version 1.0.2 • Android</div>
</div>
""", unsafe_allow_html=True)


# -------------------------------
# PUBLIC PRODUCT ROADMAP
# -------------------------------

def render_public_roadmap():
    st.divider()
    st.markdown("## 🗺️ APPORA AI Product Roadmap")
    st.caption("Dekhein kaun-si capabilities abhi available hain aur kin par kaam chal raha hai.")

    status_styles = {
        "Live": "🟢",
        "In Development": "🟠",
        "Planned": "🔵",
        "Future": "⚪"
    }

    try:
        roadmap_response = (
            supabase.table("product_roadmap")
            .select("id,title,description,category,status,release_notes,updated_at,sort_order")
            .eq("is_published", True)
            .order("sort_order")
            .order("updated_at", desc=True)
            .execute()
        )
        roadmap_items = roadmap_response.data or []
    except Exception:
        st.info("Public roadmap jald available hoga. Team is section ko configure kar rahi hai.")
        return

    if not roadmap_items:
        st.info("APPORA AI ke naye feature updates yahan publish honge.")
        return

    for item in roadmap_items:
        status = item.get("status") or "Planned"
        with st.container(border=True):
            st.markdown(f"### {status_styles.get(status, '🔹')} {item.get('title') or 'Untitled feature'}")
            meta = " • ".join(part for part in [item.get("category"), status] if part)
            st.caption(meta)
            if item.get("description"):
                st.write(item["description"])
            if item.get("release_notes"):
                with st.expander("Update details"):
                    st.write(item["release_notes"])
            if item.get("updated_at"):
                st.caption(f"Last updated: {str(item['updated_at'])[:10]}")


# -------------------------------
# LOGIN AND SIGNUP
# -------------------------------

if not st.session_state.access_token:

    st.markdown("""
    <div class="panel">
        <h3 style="color:#48cfff;">
            Welcome to APPORA AI!
        </h3>
        <p style="color:#c5d4ef;">
            Apna account banayein aur AI se apps banana shuru karein.
        </p>
    </div>
    """, unsafe_allow_html=True)

    if st.session_state.get("appora_generation_success_notice"):
        st.success(st.session_state.pop("appora_generation_success_notice"))

    if st.session_state.get("appora_generation_error_notice"):
        st.error(st.session_state.pop("appora_generation_error_notice"))


    login_tab, signup_tab = st.tabs([
        "🔐 Login",
        "✨ Create Account"
    ])

    # LOGIN
    with login_tab:

        st.markdown("### Welcome Back")

        email = st.text_input(
            "Email Address",
            key="login_email",
            placeholder="Enter your Gmail"
        )

        password = st.text_input(
            "Password",
            type="password",
            key="login_password"
        )

        if st.button("Login", key="login_btn"):

            if not email.strip() or not password:
                st.warning("Email aur password bharein.")

            else:
                try:
                    response = supabase.auth.sign_in_with_password({
                        "email": email.strip(),
                        "password": password
                    })

                    if response.session:

                        st.session_state.access_token = (
                            response.session.access_token
                        )

                        st.session_state.refresh_token = (
                            response.session.refresh_token
                        )

                        st.session_state.appora_auth_bridge_action = "save"
                        st.success("Login successful!")
                        st.rerun()

                    else:
                        st.error("Login session nahi mila.")

                except Exception as e:
                    st.error(f"Login error: {e}")

    # FORGOT PASSWORD
    with st.expander("🔑 Forgot Password? Reset it using your email"):

        st.write("Enter your registered email. We will send a one-time reset code.")

        reset_email = st.text_input(
            "Registered Email Address",
            key="reset_email",
            placeholder="Enter your account email"
        )

        if st.button("📩 Send Reset Code", key="send_reset_code_btn"):

            if not reset_email.strip():
                st.warning("Please enter your registered email address.")
            else:
                try:
                    supabase.auth.reset_password_for_email(reset_email.strip())
                    st.session_state.password_reset_email = reset_email.strip()
                    st.success(
                        "If an APPORA account exists for this email, a reset code "
                        "has been sent. Please check your inbox and spam folder."
                    )
                except Exception:
                    # Keep the response generic so account existence is not disclosed.
                    st.success(
                        "If an APPORA account exists for this email, a reset code "
                        "has been sent. Please check your inbox and spam folder."
                    )

        if st.session_state.get("password_reset_email"):
            st.divider()
            st.markdown("**Enter the email code and choose a new password**")

            with st.form("complete_password_reset_form"):
                reset_code = st.text_input(
                    "8-digit email code",
                    max_chars=8,
                    placeholder="Enter 8-digit code from email"
                )
                reset_new_password = st.text_input(
                    "New Password",
                    type="password"
                )
                reset_confirm_password = st.text_input(
                    "Confirm New Password",
                    type="password"
                )
                complete_reset = st.form_submit_button("🔒 Reset Password")

            if complete_reset:
                if not reset_code.strip() or not reset_new_password:
                    st.warning("Email code aur naya password bharein.")
                elif len(reset_new_password) < 8:
                    st.warning("Naya password kam se kam 8 characters ka hona chahiye.")
                elif reset_new_password != reset_confirm_password:
                    st.warning("Dono passwords match nahi kar rahe.")
                else:
                    try:
                        reset_response = supabase.auth.verify_otp({
                            "email": st.session_state.password_reset_email,
                            "token": reset_code.strip(),
                            "type": "recovery"
                        })

                        if not reset_response.session:
                            st.error("Reset verification session nahi mila. Naya code mangwayein.")
                        else:
                            supabase.auth.set_session(
                                reset_response.session.access_token,
                                reset_response.session.refresh_token
                            )
                            supabase.auth.update_user({
                                "password": reset_new_password
                            })

                            st.session_state.access_token = reset_response.session.access_token
                            st.session_state.refresh_token = reset_response.session.refresh_token
                            st.session_state.appora_auth_bridge_action = "save"
                            st.session_state.pop("password_reset_email", None)
                            st.success("Password successfully reset ho gaya. Aap login ho gaye hain.")
                            st.rerun()

                    except Exception:
                        st.error(
                            "Code invalid ya expire ho gaya ho sakta hai. "
                            "Naya reset code mangwayein aur dobara try karein."
                        )

    # SIGNUP
    with signup_tab:

        st.markdown("### Create Your Account")

        new_name = st.text_input(
            "Your Name",
            key="signup_name",
            placeholder="Enter your name"
        )

        new_email = st.text_input(
            "Your Email Address",
            key="signup_email",
            placeholder="Enter your Gmail"
        )

        new_phone = st.text_input(
            "Mobile Number (Optional)",
            key="signup_phone",
            placeholder="Enter your mobile number"
        )

        new_password = st.text_input(
            "Create Password",
            type="password",
            key="signup_password"
        )

        confirm_password = st.text_input(
            "Confirm Password",
            type="password",
            key="confirm_password"
        )

        # Expose standard autofill hints and synchronize browser-filled values with Streamlit.
        components.html("""
        <script>
        (() => {
          const fieldConfig = [
            ["Your Name", "name", "signup_name", "words"],
            ["Your Email Address", "email", "signup_email", "none"],
            ["Mobile Number (Optional)", "tel", "signup_phone", "none"],
            ["Create Password", "new-password", "signup_password", "none"],
            ["Confirm Password", "new-password", "signup_password_confirm", "none"]
          ];
          const syncAutofillFields = () => {
            try {
              const doc = window.parent.document;
              fieldConfig.forEach(([label, autocomplete, fieldName, autocapitalize]) => {
                const input = doc.querySelector('input[aria-label="' + label + '"]');
                if (!input) return;
                input.setAttribute("autocomplete", autocomplete);
                input.setAttribute("name", "appora_" + fieldName);
                input.setAttribute("autocapitalize", autocapitalize);
                input.setAttribute("spellcheck", "false");
                if (input.value && input.dataset.apporaSyncedValue !== input.value) {
                  const setter = Object.getOwnPropertyDescriptor(
                    window.parent.HTMLInputElement.prototype, "value"
                  ).set;
                  setter.call(input, input.value);
                  input.dispatchEvent(new Event("input", { bubbles: true }));
                  input.dispatchEvent(new Event("change", { bubbles: true }));
                  input.dataset.apporaSyncedValue = input.value;
                }
              });
            } catch (_) {}
          };
          syncAutofillFields();
          const observer = new MutationObserver(syncAutofillFields);
          try { observer.observe(window.parent.document.body, { childList: true, subtree: true }); } catch (_) {}
          window.addEventListener("focus", syncAutofillFields);
          window.addEventListener("pageshow", syncAutofillFields);
          const timer = window.setInterval(syncAutofillFields, 500);
          window.setTimeout(() => { window.clearInterval(timer); observer.disconnect(); }, 30000);
        })();
        </script>
        """, height=0, scrolling=False)

        render_legal_documents()
        legal_acceptance = st.checkbox(
            "I have read and agree to the Privacy Policy and Terms & Conditions.",
            key="signup_legal_acceptance"
        )

        if st.button("Create My Account", key="signup_btn"):

            if not legal_acceptance:
                st.warning("Account banane ke liye Privacy Policy aur Terms & Conditions ko accept karein.")
            elif not new_name.strip() or not new_email.strip() or not new_password:
                st.warning("Naam, email aur password bharein.")

            elif len(new_password) < 6:
                st.warning("Password kam se kam 6 characters ka hona chahiye.")

            elif new_password != confirm_password:
                st.warning("Dono passwords match nahi kar rahe.")

            else:
                try:
                    response = supabase.auth.sign_up({
                        "email": new_email.strip(),
                        "password": new_password,
                        "options": {
                            "email_redirect_to": "https://appora.streamlit.app/",
                            "data": {
                                "full_name": new_name.strip(),
                                "phone": new_phone.strip(),
                                "terms_accepted_at": datetime.now(timezone.utc).isoformat(),
                                "terms_version": "2026-12-22",
                                "privacy_policy_version": "2026-12-22"
                            }
                        }
                    })

                    if response.session:

                        st.session_state.access_token = (
                            response.session.access_token
                        )

                        st.session_state.refresh_token = (
                            response.session.refresh_token
                        )

                        st.session_state.appora_auth_bridge_action = "save"
                        st.success("Account successfully ban gaya!")
                        st.rerun()

                    else:
                        st.success(
                            "Account request successful! "
                            "Apni Gmail inbox mein confirmation link check karein. "
                            "Confirmation ke baad Login karein."
                        )

                except Exception as e:
                    st.error(f"Signup error: {e}")

    # Keep the public roadmap below the login/signup panel for visitors.
    render_public_roadmap()

# -------------------------------
# CUSTOMER DASHBOARD
# -------------------------------

else:

    # CURRENT USER DETAILS
    try:
        user_response = supabase.auth.get_user()
        current_user = user_response.user

        if not current_user:
            st.error("Login session verify nahi ho paaya.")
            st.stop()

        current_user_id = current_user.id
        current_user_email = (current_user.email or "").lower()

        # Reconcile old interrupted AI reservations after login. The server only
        # releases reservations older than 10 minutes that were never saved.
        recovery_key = str(current_user_id)
        if st.session_state.get("appora_stale_reservation_recovery_user") != recovery_key:
            try:
                recovery_result = call_ai_credit_billing(
                    "recover_stale_reservations", None, user_id=current_user_id
                )
                if recovery_result.get("ok") is True:
                    st.session_state["appora_stale_reservation_recovery_user"] = recovery_key
                    recovered_count = int(recovery_result.get("recovered_count") or 0)
                    if recovered_count > 0:
                        st.success(
                            f"{recovered_count} interrupted AI request(s) recovered. "
                            "Reserved Credits have been returned; saved apps were not changed."
                        )
            except Exception as recovery_error:
                # Keep the recovery retryable on the next app rerun; never block login.
                print(f"APPORA stale AI reservation recovery pending: {type(recovery_error).__name__}")

        is_admin = current_user_email == ADMIN_EMAIL.lower()

        # Load this user's saved apps from Supabase on every app rerun.
        saved_apps_response = (
            supabase.table("user_apps")
            .select("*")
            .eq("user_id", current_user_id)
            .order("updated_at", desc=True)
            .execute()
        )
        st.session_state.my_apps = saved_apps_response.data or []

        # Restore the durable generation status after a browser refresh/re-login.
        generation_job = None
        try:
            generation_job = get_ai_generation_job_status()
            st.session_state["appora_generation_job"] = generation_job
            if generation_job and generation_job.get("status") == "succeeded" and generation_job.get("saved_app_id"):
                if st.session_state.get("appora_generation_loaded_job_id") != generation_job.get("job_id"):
                    completed_app = (
                        supabase.table("user_apps")
                        .select("*")
                        .eq("id", generation_job["saved_app_id"])
                        .eq("user_id", current_user_id)
                        .single()
                        .execute()
                    )
                    if completed_app.data:
                        saved_row = completed_app.data
                        st.session_state.generated_html = saved_row["html_content"]
                        st.session_state.generated_app_name = saved_row["app_name"]
                        st.session_state.generated_app_idea = saved_row.get("app_idea") or ""
                        st.session_state.selected_app_id = saved_row["id"]
                        st.session_state.selected_appora_app_id = saved_row["appora_app_id"]
                        st.session_state["appora_generation_loaded_job_id"] = generation_job["job_id"]
                        st.session_state.my_apps = [
                            saved_row,
                            *[row for row in st.session_state.my_apps if row.get("id") != saved_row["id"]],
                        ]
        except Exception as generation_status_error:
            print(f"APPORA generation status restore pending: {type(generation_status_error).__name__}")

        # Check the latest Edit job once on the normal page run; active jobs are
        # then monitored by the fragment below without requiring a browser refresh.
        try:
            latest_edit_job = get_ai_edit_job_status()
            st.session_state["appora_edit_job"] = latest_edit_job
        except Exception as edit_status_restore_error:
            latest_edit_job = None
            print("APPORA edit status restore pending: " + type(edit_status_restore_error).__name__)

        generation_active = bool(generation_job and generation_job.get("status") in ("queued", "running")) or bool(
            st.session_state.get("appora_generation_job_id")
            and st.session_state.get("appora_generation_job_status") in ("queued", "running")
        )
        edit_active = bool(latest_edit_job and latest_edit_job.get("status") in ("queued", "running"))
        if generation_active or edit_active:
            render_ai_job_progress(current_user_id)

    except Exception as e:
        st.error(f"User verification / My Apps loading error: {e}")
        st.stop()

    st.markdown("""
    <div class="panel">
        <h2 style="color:#48cfff;">
            🎉 APPORA AI Dashboard
        </h2>
        <p style="color:#c5d4ef;">
            Welcome! Ab apne ideas ko apps mein badaliye.
        </p>
    </div>
    """, unsafe_allow_html=True)

    if st.button("🚪 Logout"):

        try:
            supabase.auth.sign_out()
        except Exception:
            pass

        st.session_state.access_token = None
        st.session_state.refresh_token = None
        st.session_state.appora_auth_bridge_action = "clear"
        st.session_state.my_apps = []
        st.session_state.generated_html = ""
        st.session_state.generated_app_name = ""
        st.session_state.generated_app_idea = ""
        st.session_state.selected_app_id = None
        st.session_state.selected_appora_app_id = None

        st.rerun()

    st.divider()
    render_customer_notifications(current_user_id)
    st.markdown("### 💳 Billing & Credits")
    billing_summary = {}
    try:
        billing_summary = get_billing_summary(st.session_state.access_token)
        render_customer_credit_balance(st.session_state.access_token)
        recent_credit_history = billing_summary.get("recent_credit_history") or []
        if recent_credit_history:
            with st.expander("Recent Credits history", expanded=False):
                for credit_entry in recent_credit_history:
                    entry_type = str(credit_entry.get("entry_type") or "").lower()
                    amount = int(credit_entry.get("amount") or 0)
                    source = str(credit_entry.get("source") or "").replace("_", " ").title()
                    labels = {
                        "debit": "Credits used",
                        "refund": "Credits refunded",
                        "grant": "Credits added",
                    }
                    label = labels.get(entry_type, "Credits update")
                    amount_label = f"+{amount}" if amount > 0 else str(amount)
                    created_at = str(credit_entry.get("created_at") or "").replace("T", " ")[:19]
                    reason = credit_entry.get("reason") or source
                    st.write(
                        f"- **{label}: {amount_label}** | Balance: "
                        f"{int(credit_entry.get('balance_after') or 0)} | "
                        f"{reason} | {created_at}"
                    )
        else:
            st.caption("Abhi koi Credits transaction history available nahi hai.")
        active_subscriptions = billing_summary.get("subscriptions") or []
        latest_subscription = billing_summary.get("latest_subscription") or {}
        if active_subscriptions:
            st.markdown("**Active subscriptions**")
            for subscription in active_subscriptions:
                end_date = str(subscription.get("ends_at", ""))[:10]
                st.write(f"- {subscription.get('plan_code', '').replace('_', ' ').title()} — valid until {end_date}")
            st.info(
                "Plan expiry se pehle renew karne par naya plan aur 100 Bonus Credits milenge. "
                "Expiry ke baad bhi 7 din ka grace period rahega: is dauran renew karne par "
                "bache hue eligible Plan/Bonus Credits naye plan me carry forward honge aur "
                "100 Bonus Credits dobara milenge. Top-up Credits par ye carry-forward rule lagu nahi hai."
            )
        elif latest_subscription:
            latest_end = str(latest_subscription.get("ends_at") or "")[:10]
            grace_deadline = str(latest_subscription.get("grace_deadline") or "")[:10]
            if latest_subscription.get("grace_active"):
                st.warning(
                    f"Aapka {latest_subscription.get('plan_code', '').replace('_', ' ').title()} plan {latest_end} ko expire ho gaya. "
                    f"7-day renewal grace period {grace_deadline} tak hai. Is deadline se pehle renew karein: "
                    "bache hue eligible Plan/Bonus Credits carry forward honge aur naye plan ke saath 100 Bonus Credits milenge. "
                    "Top-up Credits is rule me shamil nahi hain."
                )
            else:
                st.warning(
                    f"Aapka pichhla subscription {latest_end} ko expire ho gaya aur 7-day renewal grace period khatam ho chuka hai. "
                    "Pichhle Plan/Bonus Credits expire ho gaye. Ab naya plan lene par uske plan Credits ke saath 100 Bonus Credits milenge. "
                    "Top-up Credits ki alag validity policy lagu rahegi."
                )
        else:
            st.caption(
                "Abhi koi subscription active nahi hai. Naya paid subscription lene par plan Credits ke saath "
                "100 Bonus Credits milenge. Registration ke 100 Welcome Credits alag hain."
            )
        customer_entitlements = billing_summary.get("entitlements") or []
        if customer_entitlements:
            st.markdown("**Purchased app access / edit packs**")
            for entitlement in customer_entitlements:
                label = "Download" if entitlement.get("entitlement_type") == "app_download" else "Paid edit"
                used_text = " (used)" if entitlement.get("used_at") else ""
                st.write(f"- {label} — {str(entitlement.get('app_format', '')).upper()}{used_text}")
        recent_payments = billing_summary.get("recent_payments") or []
        if recent_payments:
            with st.expander("Recent payment history", expanded=False):
                for payment in recent_payments:
                    st.write(
                        f"- {payment.get('product_code', '').replace('_', ' ').title()} | "
                        f"₹{int(payment.get('amount_paise') or 0) / 100:.2f} | "
                        f"{payment.get('status')} / {payment.get('fulfillment_status')}"
                    )
    except Exception as billing_error:
        st.warning(f"Billing summary abhi load nahi ho paaya: {billing_error}")

    billing_entitlements = billing_summary.get("entitlements") or []
    html_download_app_ids = {
        item.get("app_id") for item in billing_entitlements
        if item.get("entitlement_type") == "app_download" and item.get("app_format") == "html"
    }
    apk_download_app_ids = {
        item.get("app_id") for item in billing_entitlements
        if item.get("entitlement_type") == "app_download" and item.get("app_format") == "apk"
    }
    html_edit_app_ids = {
        item.get("app_id") for item in billing_entitlements
        if item.get("entitlement_type") == "app_edit" and item.get("app_format") == "html" and not item.get("used_at")
    }
    apk_edit_app_ids = {
        item.get("app_id") for item in billing_entitlements
        if item.get("entitlement_type") == "app_edit" and item.get("app_format") == "apk" and not item.get("used_at")
    }

    if st.button("Refresh billing and app access", key="appora_refresh_billing"):
        st.rerun()

    # Recharge panel UI refresh only: product IDs, labels, prices, credits,
    # order creation, payment verification, and fulfillment remain unchanged.
    st.markdown("""
    <div style="display:flex;gap:12px;flex-wrap:wrap;margin:8px 0 20px">
      <a href="#appora-subscription-plans" style="flex:1;min-width:220px;text-align:center;text-decoration:none;background:#1d4ed8;color:white;padding:16px 14px;border-radius:12px;font-weight:700;box-shadow:0 2px 8px rgba(15,23,42,.12)">📅 Buy / Renew Subscription</a>
      <a href="#appora-credit-topups" style="flex:1;min-width:220px;text-align:center;text-decoration:none;background:#0f766e;color:white;padding:16px 14px;border-radius:12px;font-weight:700;box-shadow:0 2px 8px rgba(15,23,42,.12)">⚡ Recharge Credits</a>
    </div>
    """, unsafe_allow_html=True)

    st.markdown('<div id="appora-subscription-plans"></div>', unsafe_allow_html=True)
    with st.container(border=True):
        st.markdown("### 📅 Subscription Plans")
        st.caption("Apna plan select karein. Payment se pehle selected plan aur amount ek baar check kar lein.")
        subscription_products = {
            "Monthly Basic — ₹499 / 1,000 Credits": "monthly_basic",
            "Monthly Pro — ₹999 / 2,200 Credits": "monthly_pro",
            "Monthly Business — ₹1,999 / 5,000 Credits": "monthly_business",
            "Yearly Basic — ₹999 / 2,000 Credits": "yearly_basic",
            "Yearly Pro — ₹1,999 / 4,500 Credits": "yearly_pro",
            "Yearly Business — ₹4,999 / 12,500 Credits": "yearly_business",
        }
        plan_col, pay_col = st.columns([1, 1.35], gap="large")
        with plan_col:
            selected_subscription_label = st.selectbox(
                "1. Choose your subscription",
                list(subscription_products.keys()),
                key="appora_customer_subscription_product",
            )
        with pay_col:
            st.markdown("**2. Continue to secure payment**")
            st.caption("UPI, Google Pay, PhonePe, Paytm, cards aur available payment methods Razorpay par dikhenge.")
            render_customer_razorpay_checkout(
                subscription_products[selected_subscription_label],
                st.session_state.access_token,
                current_user_email,
            )

    st.markdown('<div id="appora-credit-topups"></div>', unsafe_allow_html=True)
    with st.container(border=True):
        st.markdown("### ⚡ Credit Top-ups")
        st.caption("Sirf extra Credits chahiye? Yahan se top-up pack select karein.")
        topup_products = {
            "₹99 Top-up — 200 Credits": "topup_99",
            "₹199 Top-up — 400 Credits": "topup_199",
            "₹299 Top-up — 650 Credits": "topup_299",
        }
        pack_col, pay_col = st.columns([1, 1.35], gap="large")
        with pack_col:
            selected_topup_label = st.selectbox(
                "1. Choose your Credit top-up",
                list(topup_products.keys()),
                key="appora_customer_topup_product",
            )
        with pay_col:
            st.markdown("**2. Continue to secure payment**")
            st.caption("Payment Razorpay ke secure checkout par process hogi.")
            render_customer_razorpay_checkout(
                topup_products[selected_topup_label],
                st.session_state.access_token,
                current_user_email,
            )

    st.divider()

    st.markdown("### 🛠️ Create Your App")

    current_generation_job = st.session_state.get("appora_generation_job")
    if current_generation_job:
        generation_status = current_generation_job.get("status")
        if generation_status in ("queued", "running"):
            st.markdown("""
            <style>
            @keyframes appora-spin { to { transform: rotate(360deg); } }
            @keyframes appora-glow {
                0%, 100% { opacity: .72; filter: hue-rotate(0deg); }
                50% { opacity: 1; filter: hue-rotate(35deg); }
            }
            .appora-generation-status {
                display:flex; align-items:center; gap:12px;
                padding:14px 16px; border:1px solid #60a5fa;
                border-radius:12px; background:rgba(37,99,235,.09);
                font-weight:700; font-size:16px;
            }
            .appora-generation-spinner {
                width:22px; height:22px; flex:0 0 22px;
                border:3px solid rgba(59,130,246,.22);
                border-top-color:#2563eb; border-right-color:#a855f7;
                border-radius:50%; animation:appora-spin .85s linear infinite;
            }
            .appora-generation-text {
                background:linear-gradient(90deg,#2563eb,#9333ea,#0891b2,#2563eb);
                background-size:250% auto; color:#2563eb;
                -webkit-background-clip:text; background-clip:text;
                -webkit-text-fill-color:transparent;
                animation:appora-glow 2s ease-in-out infinite;
            }
            @media (prefers-reduced-motion: reduce) {
                .appora-generation-spinner,.appora-generation-text { animation:none; }
            }
            </style>
            <div class="appora-generation-status" role="status" aria-live="polite">
                <span class="appora-generation-spinner" aria-hidden="true"></span>
                <span class="appora-generation-text">Aapka app ban raha hai...</span>
            </div>
            """, unsafe_allow_html=True)
        elif generation_status == "succeeded":
            st.success("🎉 App successfully generate hokar My Apps mein save ho gayi hai.")
        elif generation_status == "failed":
            st.warning("Generation complete nahi ho saki. Reserved Credits release kar diye gaye hain; aap dobara try kar sakte hain.")

    app_name = st.text_input(
        "Apne App ka naam likhein",
        placeholder="Example: My Shop Manager"
    )

    idea = st.text_area(
        "Kaisa app banana hai? Apni zaroorat likhein",
        placeholder="Example: Mujhe shop management app chahiye...",
        height=150
    )

    # GENERATE APP — queue durably, then let the server-side worker continue.
    generation_busy = bool(current_generation_job and current_generation_job.get("status") in ("queued", "running"))
    if st.button("🚀 Generate My App", disabled=generation_busy):
        if not app_name.strip() or not idea.strip():
            st.warning("App ka naam aur zaroorat dono likhein.")
        else:
            request_fingerprint = _generation_request_fingerprint(app_name, idea)
            if _was_generation_request_saved(current_user_id, request_fingerprint):
                st.warning("Yahi App Request pehle hi save ho chuki hai. Dobara generate nahi ki gayi.")
            else:
                ai_request_id = str(uuid.uuid4())
                appora_app_id = str(uuid.uuid4())
                try:
                    api_key = st.secrets["GEMINI_API_KEY"]
                    client = genai.Client(api_key=api_key)
                    prompt = f"""
You are APPORA AI, an expert web app developer.
Create a complete, self-contained, mobile-friendly web application.

App name: {app_name.strip()}
User requirements:
{idea.strip()}

Unique APPORA app ID: {appora_app_id}

Mandatory APPORA login and cloud-data requirements:
- A built-in APPORA email/password Login and Sign Up gate is automatically injected into this HTML. Do not create a duplicate login form.
- The built-in gate blocks access until sign-in and provides a Log out button.
- Use ONLY the already-injected global JavaScript API window.APPORA. Do not create another Supabase client and do not hardcode credentials.
- CRITICAL: implement actual cloud persistence in every create, edit, delete, and page-load path. Merely displaying the built-in login gate is NOT sufficient.
- On initial page load, call window.APPORA.auth.getUser(); after a successful prior sign-in, the cached session can identify the local account while offline. Then call await window.APPORA.data.list() and render the returned records.
- Register window.APPORA.auth.onChange(async (event, session) => ...) and whenever a user signs in or the session is restored, call window.APPORA.data.list() again and refresh the visible UI. When signed out, clear in-memory business records and do not show another account's records.
- The injected window.APPORA.data API is LOCAL-FIRST: it commits ordinary business records to durable, account-scoped IndexedDB before returning success, then attempts queued cloud synchronization when online. Do not access IndexedDB directly; use only the APPORA API.
- NATIVE STORAGE SCOPE: Enable Native Storage ONLY when the app's primary purpose is storing, organizing, or managing user-owned files/media/data locally (for example, a file manager, photo/video organizer, or Clock One). For such a storage-focused app, include exactly `<meta name="appora-storage-mode" content="native-private">` in the document head and use window.APPORA.files.save(file), list(), read(name), export(name), and delete(name) for file contents. Add an Export/Download control where users need to take a stored file out of the app. Android APK stores files in that installed app's private internal storage; browser preview uses a separate local IndexedDB database. This mode is local-only: never sync file bytes to Supabase Database or Supabase Storage. Enforce the 1 GB per-file limit, show save errors, and save only non-sensitive file metadata in ordinary business records when needed. For image/document previews use URL.createObjectURL(await window.APPORA.files.read(name)) and revoke object URLs when finished. For video/audio playback in an Android APK, prefer window.APPORA.files.getPlayableUrl(name) as the video/audio element src when available so the WebView can stream and seek with byte ranges instead of buffering the entire file in JavaScript memory. In browser preview, or when getPlayableUrl is unavailable, fall back to URL.createObjectURL(await window.APPORA.files.read(name)) and revoke object URLs when finished. For ordinary apps whose primary purpose is NOT file/data management, do NOT add the native-private marker merely because users can attach a photo, PDF, or document. Preserve their existing APPORA Cloud business-data and subscription-entitlement behavior; use only an already-existing approved cloud-file integration if one is present. Do not invent a new backend, silently switch such an app to local-only storage, or claim an upload succeeded when no supported file-storage integration exists. Never put raw file bytes/blobs or DataURL/base64 payloads in window.APPORA.data.save().
- For every new business record, create a stable unique string key (for example "customer:" + crypto.randomUUID()), then await window.APPORA.data.save(recordKey, completeRecordObject) BEFORE showing a local-save success message. Do not claim cloud sync succeeded unless it is confirmed separately.
- For every edit, await window.APPORA.data.save(existingRecordKey, updatedCompleteRecordObject) before updating the UI as locally saved. For every delete, await window.APPORA.data.remove(existingRecordKey) before removing it from the UI.
- Show a clear Offline / Online and pending-sync status using window.APPORA.status(); offer a manual Sync button using window.APPORA.sync(). A sync error must not hide or discard locally saved records.
- The data.list() result is an array of rows shaped like {{ record_key, record_data, created_at, updated_at }}. Rebuild the app's business-record state from each row's record_data and preserve row.record_key for future edits/deletes.
- Do not use localStorage, sessionStorage, IndexedDB, or in-memory-only arrays as the source of truth for business records. In-memory state may be used only as a temporary display cache after cloud data is loaded.
- Do not write business records under unrelated keys or to any other table. Use window.APPORA.data.list(), window.APPORA.data.save(recordKey, recordObject), and window.APPORA.data.remove(recordKey) for ALL business data.
- Add visible loading, empty, and error states. Handle network and save errors visibly; never tell the user data was saved unless the cloud save succeeded.
- CURRENCY AND PRICE DISPLAY: Default to Indian Rupees (INR, symbol ₹) for all prices, amounts, totals, rates, invoices, bills, expenses, sales, purchases, balances, and currency fields unless the user's prompt explicitly requests another currency (such as USD). Never choose the dollar symbol ($) by default for an India-focused app. Format INR amounts using Indian digit grouping (for example ₹1,25,000.00 where decimals are useful). Keep numeric values and calculations unchanged; this is a display/currency-default rule, not an instruction to convert amounts.
- Keep the generated app's existing business features, make the layout responsive and touch-friendly, and make every visible button work.
- Never use a service-role key or any secret key. The injected client uses the public publishable key and row-level security.
- Before returning HTML, mentally trace and verify each flow: first login -> load list; add -> cloud save; reload -> cloud list; logout -> clear private UI; login again -> load same records; edit -> cloud update; delete -> cloud delete.
- Return one complete HTML document only, from <!DOCTYPE html> through </html>.
"""
                    with st.spinner("Generation request prepare ho rahi hai..."):
                        token_estimate = client.models.count_tokens(
                            model="gemini-3.8-flash", contents=prompt
                        )
                    prompt_token_estimate = int(getattr(token_estimate, "total_tokens", 0) or 0)
                    if prompt_token_estimate <= 0:
                        raise RuntimeError("Prompt token estimate nahi mila; Credits safe rakhne ke liye request roki gayi.")
                    reserve_quote = price_usage(prompt_token_estimate, 0, 65536)
                    estimated_generation_credits = int(reserve_quote["credits_to_charge"])
                    # Reserve 1.25x the estimate, rounded up, for generation safety; unused Credits are released at settlement.
                    reserved_credits = (estimated_generation_credits * 5 + 3) // 4
                    queued = queue_ai_generation_job({
                        "request_id": ai_request_id,
                        "appora_app_id": appora_app_id,
                        "app_name": app_name.strip(),
                        "app_idea": idea.strip(),
                        "prompt": prompt,
                        "reserved_credits": reserved_credits,
                    })
                    st.session_state["appora_generation_job_id"] = queued.get("job_id")
                    st.session_state["appora_generation_job_status"] = queued.get("status", "queued")
                    st.info("Aapka app background mein banne ke liye queue ho gaya hai. Browser refresh karne par bhi generation chalti rahegi.")
                    st.rerun()
                except InsufficientCreditsError as error:
                    render_insufficient_credits(error)
                except Exception as error:
                    st.error(f"Generation request start nahi ho saki: {error}")
    
    # EDIT GENERATED APP
    if st.session_state.generated_html:
        st.divider()
        st.markdown("### ✏️ Edit Your App")
        try:
            latest_edit_job = st.session_state.get("appora_edit_job")
            if latest_edit_job:
                latest_edit_status = latest_edit_job.get("status")
                if latest_edit_status in ("queued", "running"):
                    st.markdown("""
<div style="display:flex;align-items:center;gap:12px;padding:16px 18px;border-radius:12px;background:#eaf4ff;color:#174b86;font-size:1.05rem;font-weight:600;">
  <span style="width:22px;height:22px;flex:0 0 22px;border:3px solid #9cc8f5;border-top-color:#1769d2;border-radius:50%;animation:appora-edit-spin .8s linear infinite;"></span>
  <span>Aapki app update ho rahi hai...<br><small style="font-weight:400;">Page refresh karne par bhi update ka kaam jaari rahega.</small></span>
</div>
<style>@keyframes appora-edit-spin{to{transform:rotate(360deg);}}</style>
""", unsafe_allow_html=True)
                elif latest_edit_status == "succeeded" and latest_edit_job.get("saved_app_id") and latest_edit_job.get("app_id") == st.session_state.get("selected_app_id"):
                    saved_edit = (
                        supabase.table("user_apps").select("*")
                        .eq("id", latest_edit_job["saved_app_id"])
                        .eq("user_id", current_user_id).maybe_single().execute()
                    )
                    if saved_edit.data and st.session_state.get("appora_last_loaded_edit_job") != latest_edit_job.get("id"):
                        st.session_state.generated_html = saved_edit.data.get("html_content") or st.session_state.generated_html
                        st.session_state.my_apps = [saved_edit.data if x.get("id") == saved_edit.data.get("id") else x for x in st.session_state.my_apps]
                        st.session_state["appora_last_loaded_edit_job"] = latest_edit_job.get("id")
                        st.success("AI Edit complete! Updated version isi app mein save ho gaya hai.")
                elif latest_edit_status == "failed" and latest_edit_job.get("app_id") == st.session_state.get("selected_app_id"):
                    st.warning("Pichhla background Edit complete nahi hua. Reserved Credits release status backend mein verify karein.")
        except Exception as edit_status_error:
            print("APPORA_AI_EDIT_STATUS_LOAD_PENDING " + type(edit_status_error).__name__)
        selected_edit_app_id = st.session_state.get("selected_app_id")
        has_legacy_html = bool(selected_edit_app_id and selected_edit_app_id in html_edit_app_ids)
        has_legacy_apk = bool(selected_edit_app_id and selected_edit_app_id in apk_edit_app_ids)
        edit_modes = ["Credit-based HTML edit"]
        if has_legacy_html:
            edit_modes.append("Existing legacy HTML entitlement")
        if has_legacy_apk:
            edit_modes.append("Existing legacy APK entitlement")
        selected_edit_mode = st.selectbox(
            "Edit billing method",
            options=edit_modes,
            key="appora_edit_billing_mode",
        )
        is_credit_edit = selected_edit_mode == "Credit-based HTML edit"
        edit_request = st.text_area(
            "App mein kya badalna hai?",
            placeholder="Example: Login page add karo, button ka colour badlo, sales report feature jodo...",
            key="appora_edit_request",
            height=100
        )
        if is_credit_edit:
            st.caption("AI editing ka charge actual Gemini usage ke hisaab se hoga. Pehle maximum usage ke liye 1.25× estimated Credits (rounded up) reserve honge; successful save par actual charge settle hoga. Failed edit par reservation release hogi.")
        st.caption("Successful changes par koi limit nahi. Sirf isi app ki 3 lagatar genuine AI edit failures par 30-minute pause lagega; doosri apps par asar nahi padega. Gemini ki temporary API limit par failure count nahi badhega.")
        if st.button("💾 Apply Changes", key="apply_appora_edit"):
            if not edit_request.strip():
                st.warning("Pehle batayein ki app mein kya change karna hai.")
            elif not selected_edit_app_id:
                st.error("Pehle My Apps se apni saved app select karein. Unsaved preview edit nahi ki ja sakti.")
            else:
                edit_request_id = str(uuid.uuid4()) if is_credit_edit else None
                edit_guard_request_id = str(uuid.uuid4())
                edit_reservation_active = False
                edit_save_completed = False
                count_edit_failure = False
                provider_unavailable = False
                edit_stage = "limit_check"
                try:
                    limit_result = call_ai_credit_billing(
                        "edit_limit_check", edit_guard_request_id,
                        user_id=current_user_id, app_id=str(selected_edit_app_id)
                    )
                    if not limit_result.get("allowed", False):
                        retry_seconds = int(limit_result.get("retry_after_seconds") or 0)
                        retry_minutes = max(1, (retry_seconds + 59) // 60)
                        if limit_result.get("blocked_reason") == "provider_cooldown":
                            provider_unavailable = True
                            raise RuntimeError(
                                "Server temporarily unavailable. Please try again after some time."
                            )
                        raise RuntimeError(
                            f"Is app mein 3 lagatar failed edits ho chuke hain. "
                            f"Safety ke liye {retry_minutes} minute baad dobara try karein."
                        )
                    edit_stage = "prepare_prompt"
                    api_key = st.secrets["GEMINI_API_KEY"]
                    with st.spinner("APPORA AI aapke changes kar raha hai..."):
                        client = genai.Client(api_key=api_key)
                        current_edit_html = st.session_state.generated_html
                        edit_prompt = f"""
You are updating an existing customer web application. The current app is the source of truth.
App name: {st.session_state.generated_app_name}
Original requirements: {st.session_state.generated_app_idea}
Customer's complete change request:
{edit_request}

CURRENT COMPLETE HTML:
{current_edit_html}

APPORA CLOUD APP ID: {st.session_state.selected_appora_app_id}

Task:
- Understand the existing app before changing it.
- Apply EVERY requested addition and modification in this one update.
- Add new requested features and modify existing features exactly as requested.
- Preserve all existing working features, screens, navigation, styling, calculations, validation, and event handlers unless the customer explicitly asks to change them.
- Do not create an unrelated new app, blank app, or simplified replacement.
- Preserve the existing app's data model, record keys, field names, and compatibility with already-saved customer data. Do not delete or reset existing data.
- Preserve APPORA authentication and cloud persistence integrations. Keep all existing window.APPORA.auth and window.APPORA.data calls and behavior. Use auth.signUp(email,password), auth.signIn(email,password), auth.signOut(), auth.getUser(), auth.onChange(callback), and data.list(), data.save(recordKey,recordObject), data.remove(recordKey) where needed.
- NATIVE STORAGE SCOPE: Preserve or add the `<meta name="appora-storage-mode" content="native-private">` marker ONLY when this app's primary purpose is storing, organizing, or managing user-owned files/media/data locally. A storage-focused app uses window.APPORA.files.save(file), list(), read(name), export(name), and delete(name); Keep an Export/Download control where users need to take a stored file out of the app. Android APK storage is private to that installed app and browser preview uses separate local IndexedDB. File bytes in this mode never sync to Supabase Database or Supabase Storage; enforce the 1 GB per-file limit, show errors, and keep only non-sensitive metadata in ordinary records. For Android APK video/audio playback, use window.APPORA.files.getPlayableUrl(name) as the media element src when available; use Blob URLs from files.read(name) only as a browser-preview or compatibility fallback. Preserve an existing marker when editing a storage-focused app unless the customer explicitly changes its purpose/storage mode. Do NOT add or preserve the marker just because an ordinary business app has an occasional photo/PDF attachment; do not convert ordinary apps from their existing APPORA Cloud/subscription-entitlement behavior to local-only storage. For ordinary apps, use only an already-existing approved cloud-file integration if present; do not invent a backend or claim unsupported uploads work. Never put raw file bytes/blobs or DataURL/base64 payloads into window.APPORA.data.save().
- Never use localStorage, sessionStorage, IndexedDB, or in-memory-only arrays as the source of truth for business records. Temporary display caches are allowed only after cloud data is loaded.
- Do not expose secrets or change APPORA app identity.
- CURRENCY AND PRICE DISPLAY: For any new or existing price/amount UI touched by this edit, default to Indian Rupees (INR, symbol ₹) unless the customer explicitly asks for another currency. Replace an accidental/default dollar ($) display with ₹ for India-focused apps, including price labels, totals, invoices, bills, expenses, sales, purchases, balances, and currency fields. Use Indian digit grouping (for example ₹1,25,000.00 where decimals are useful). Preserve the underlying numeric values, calculations, saved data, and any explicitly selected non-INR currency; do not perform currency conversion.
- Make every visible button and form functional; ensure responsive mobile layout and clear loading, empty, and error states.
- Keep all CSS and JavaScript inside this single HTML file.
- Return one complete updated HTML document only, from <!DOCTYPE html> through </html>. Do not return a patch, JSON, Markdown fence, explanation, or partial HTML.
"""
                        # Credit-based edits are durable jobs; reserve and enqueue atomically
                        # in Supabase before the background worker can call Gemini.
                        edit_max_output_tokens = 32768
                        if is_credit_edit:
                            edit_stage = "token_estimation"
                            prompt_count = client.models.count_tokens(model="gemini-3.8-flash", contents=edit_prompt)
                            prompt_tokens_estimate = int(getattr(prompt_count, "total_tokens", 0) or 0)
                            if prompt_tokens_estimate <= 0:
                                raise RuntimeError("Prompt token estimate nahi mila; request safely roki gayi.")
                            estimate = int(price_usage(prompt_tokens_estimate, 0, edit_max_output_tokens)["credits_to_charge"])
                            reserved = (estimate * 5 + 3) // 4
                            edit_stage = "queue_background_job"
                            queued = queue_ai_edit_job({
                                "request_id": edit_request_id,
                                "app_id": str(selected_edit_app_id),
                                "appora_app_id": str(st.session_state.selected_appora_app_id),
                                "app_name": st.session_state.generated_app_name,
                                "prompt": edit_prompt,
                                "reserved_credits": reserved,
                            })
                            st.session_state["appora_edit_job_id"] = queued.get("job_id")
                            st.session_state["appora_edit_job_status"] = queued.get("status", "queued")
                            st.markdown("""
<div style="display:flex;align-items:center;gap:12px;padding:16px 18px;border-radius:12px;background:#eaf4ff;color:#174b86;font-size:1.05rem;font-weight:600;">
  <span style="width:22px;height:22px;flex:0 0 22px;border:3px solid #9cc8f5;border-top-color:#1769d2;border-radius:50%;animation:appora-edit-spin .8s linear infinite;"></span>
  <span>Aapki app update ho rahi hai...<br><small style="font-weight:400;">Page refresh karne par bhi update ka kaam jaari rahega.</small></span>
</div>
<style>@keyframes appora-edit-spin{to{transform:rotate(360deg);}}</style>
""", unsafe_allow_html=True)
                            st.rerun()

                        response = None
                        edit_stage = "gemini_generation"
                        for gemini_attempt in range(2):
                            try:
                                response = client.models.generate_content(
                                    model="gemini-3.8-flash",
                                    contents=edit_prompt,
                                    config={
                                        "max_output_tokens": edit_max_output_tokens
                                    }
                                )
                                break
                            except Exception as gemini_error:
                                if is_transient_gemini_error(gemini_error):
                                    if gemini_attempt == 0:
                                        time.sleep(5)
                                        continue
                                    try:
                                        call_ai_credit_billing(
                                            "edit_limit_provider_cooldown", edit_guard_request_id,
                                            user_id=current_user_id, app_id=str(selected_edit_app_id)
                                        )
                                    except Exception as cooldown_error:
                                        print(f"APPORA AI provider cooldown update pending: {type(cooldown_error).__name__}")
                                    provider_unavailable = True
                                    raise RuntimeError(
                                        "Server temporarily unavailable. Please try again after some time."
                                    ) from gemini_error
                                else:
                                    count_edit_failure = True
                                    raise
                        if response is None:
                            raise RuntimeError("Gemini se response nahi mila; thodi der baad dobara try karein.")
                        # Any failure after a valid provider response (including save errors)
                        # counts for this app; a completed save resets the counter below.
                        count_edit_failure = True
                        edit_stage = "usage_recording"
                        record_gemini_usage(
                            response, current_user_id, "edit",
                            st.session_state.selected_appora_app_id
                        )
                        edit_stage = "html_validation"
                        result = (response.text or "").strip()
                        updated_html = extract_and_validate_full_html(current_edit_html, result)
                        if st.session_state.selected_appora_app_id:
                            edit_stage = "cloud_integration"
                            updated_html = inject_appora_cloud_support(
                                updated_html,
                                st.session_state.selected_appora_app_id,
                                st.session_state.generated_app_name
                            )

                        if is_credit_edit:
                            edit_stage = "credit_settlement_and_save"
                            usage = getattr(response, "usage_metadata", None)
                            if usage is None:
                                actual_edit_credits = edit_reserved_credits
                                edit_usage_details = {
                                    "model_id": "gemini-3.8-flash",
                                    "pricing_version": "usage-metadata-missing-full-reservation",
                                    "usage_metadata_missing": True,
                                }
                            else:
                                prompt_used = int(getattr(usage, "prompt_token_count", 0) or 0)
                                candidate_used = int(getattr(usage, "candidates_token_count", 0) or 0)
                                thinking_used = int(getattr(usage, "thoughts_token_count", 0) or 0)
                                edit_quote = price_usage(prompt_used, candidate_used, thinking_used)
                                actual_edit_credits = int(edit_quote["credits_to_charge"])
                                edit_usage_details = {
                                    "model_id": edit_quote["model_id"],
                                    "pricing_version": edit_quote["pricing_version"],
                                    "prompt_tokens": prompt_used,
                                    "candidate_tokens": candidate_used,
                                    "thinking_tokens": thinking_used,
                                    "provider_cost_usd": str(edit_quote["provider_cost_usd"]),
                                    "provider_cost_inr": str(edit_quote["provider_cost_inr"]),
                                    "gross_margin": str(edit_quote["gross_margin"]),
                                }
                            if actual_edit_credits > edit_reserved_credits:
                                raise RuntimeError("Actual AI usage exceeded reserved Credits; save/charge roka gaya hai aur Admin review zaroori hai.")
                            save_result = call_ai_credit_billing(
                                "save_edit", edit_request_id, user_id=current_user_id,
                                app_id=str(selected_edit_app_id),
                                html_content=updated_html,
                                actual_credits=actual_edit_credits,
                                usage_metadata=edit_usage_details,
                            )
                            if not save_result.get("ok"):
                                raise RuntimeError("Updated app save aur Credit settlement confirm nahi hui.")
                            edit_reservation_active = False
                            edit_save_completed = True
                        else:
                            edit_stage = "legacy_app_save"
                            legacy_format = "html" if selected_edit_mode.endswith("HTML entitlement") else "apk"
                            complete_paid_app_edit(
                                selected_edit_app_id,
                                legacy_format,
                                updated_html,
                                st.session_state.access_token,
                            )
                            edit_save_completed = True

                        # The edit is already committed to the same app. From this point,
                        # any dashboard refresh/display issue must never count as an AI edit failure.
                        count_edit_failure = False
                        try:
                            call_ai_credit_billing(
                                "edit_limit_success", edit_guard_request_id,
                                user_id=current_user_id, app_id=str(selected_edit_app_id)
                            )
                        except Exception as reset_error:
                            print(f"APPORA AI edit failure counter reset pending: {type(reset_error).__name__}")
                        edit_stage = "dashboard_refresh"
                        refreshed_apps = (
                            supabase.table("user_apps")
                            .select("*")
                            .eq("user_id", current_user_id)
                            .order("updated_at", desc=True)
                            .execute()
                        )
                        st.session_state.my_apps = refreshed_apps.data or []
                        st.session_state.generated_html = updated_html
                        st.success("Changes apply ho gaye aur latest version My Apps mein save ho gaya!")
                        st.rerun()
                except Exception as e:
                    if isinstance(e, AIOperationInProgressError):
                        # A concurrency conflict is an expected guard, not a failed Edit.
                        # No job/credit reservation was created, so do not count a failure.
                        count_edit_failure = False
                        st.info(str(e))
                    elif isinstance(e, InsufficientCreditsError):
                        # Insufficient Credits is a purchase/balance issue, not an AI edit failure.
                        count_edit_failure = False
                        render_insufficient_credits(e)
                    else:
                        # Keep technical diagnostics in server logs only; never expose
                        # Gemini/provider internals or HTML snippets to customers.
                        # Structured, content-free diagnostics: never log prompts, HTML, tokens,
                        # customer identifiers, credentials, or provider response bodies.
                        failure_category = (
                            "provider_unavailable" if provider_unavailable else
                            "gemini_or_model" if edit_stage == "gemini_generation" else
                            "html_validation" if edit_stage == "html_validation" else
                            "cloud_integration" if edit_stage == "cloud_integration" else
                            "app_save_or_credit_settlement" if edit_stage in ("credit_settlement_and_save", "legacy_app_save") else
                            "dashboard_refresh" if edit_stage == "dashboard_refresh" else
                            "billing_or_preparation" if edit_stage in ("limit_check", "prepare_prompt", "token_estimation", "credit_reservation") else
                            "usage_recording" if edit_stage == "usage_recording" else
                            "other"
                        )
                        print("APPORA_AI_EDIT_DIAGNOSTIC " + json.dumps({
                            "stage": edit_stage,
                            "category": failure_category,
                            "exception_type": type(e).__name__,
                            "provider_status_code": getattr(e, "code", None) or getattr(e, "status_code", None),
                            "failure_counted": bool(count_edit_failure),
                            "credit_reservation_active": bool(edit_reservation_active),
                            "save_completed": bool(edit_save_completed),
                        }, separators=(",", ":"), default=str))
                        if count_edit_failure:
                            try:
                                failure_result = call_ai_credit_billing(
                                    "edit_limit_fail", edit_guard_request_id,
                                    user_id=current_user_id, app_id=str(selected_edit_app_id)
                                )
                                failed_count = int(failure_result.get("consecutive_failures") or 0)
                                if failure_result.get("blocked"):
                                    st.error(
                                        f"Is app mein 3 lagatar AI edits fail hue. "
                                        f"Ab 30 minute ka safety pause laga hai."
                                    )
                                else:
                                    st.warning(f"Is app ki lagatar failed edits: {failed_count}/3.")
                            except Exception as counter_error:
                                print(f"APPORA AI edit failure counter update pending: {type(counter_error).__name__}")
                        if provider_unavailable:
                            st.error("Server temporarily unavailable. Please try again after some time.")
                        else:
                            st.error("Edit could not be completed. Please try again. Your previous app is safe.")
                finally:
                    if edit_reservation_active and not edit_save_completed:
                        edit_stage = "credit_release"
                        try:
                            call_ai_credit_billing(
                                "release", edit_request_id, user_id=current_user_id, reason="edit_failed"
                            )
                            edit_reservation_active = False
                        except Exception as release_error:
                            st.error("Edit fail hui, lekin reserved Credits release confirm nahi hui. Admin review zaroori hai; request dobara na bhejein.")
                            print("APPORA_AI_EDIT_DIAGNOSTIC " + json.dumps({
                                "stage": "credit_release",
                                "category": "credit_release_failure",
                                "exception_type": type(release_error).__name__,
                                "failure_counted": bool(count_edit_failure),
                                "credit_reservation_active": True,
                                "save_completed": bool(edit_save_completed),
                            }, separators=(",", ":")))

        st.markdown("### 👀 App Preview")
        components.html(
            st.session_state.generated_html,
            height=700,
            scrolling=True
        )
        safe_name = re.sub(r"[^A-Za-z0-9_-]+", "_", st.session_state.generated_app_name).strip("_") or "APPORA_App"
        current_app_id = st.session_state.get("selected_app_id")
        st.download_button(
            "📥 Download My App (HTML)",
            data=st.session_state.generated_html.encode("utf-8"),
            file_name=f"{safe_name}.html",
            mime="text/html",
            key="download_generated_app"
        )

    # MY APPS
    st.divider()

    st.markdown("### 📱 My Apps")

    if st.session_state.my_apps:

        for app in st.session_state.my_apps:
            app_id = app["id"]
            app_updated_at = app.get("updated_at", "")
            app_is_open = st.session_state.get("expanded_my_app_id") == app_id
            app_toggle_label = (
                f"📱 {'▼' if app_is_open else '▶'} {app['app_name']}  ·  Last updated: {app_updated_at}"
            )
            if st.button(
                app_toggle_label,
                key=f"toggle_my_app_{app_id}",
                use_container_width=True,
            ):
                st.session_state["expanded_my_app_id"] = (
                    None if app_is_open else app_id
                )
                st.rerun()

            if app_is_open:

                with st.expander("🎨 App Icon / Logo", expanded=False):
                    st.caption("Apni app ka PNG/JPG/WebP logo upload karein. Upload na karne par app ke naam aur kaam ke hisaab se automatic icon banega.")
                    icon_file = st.file_uploader(
                        "Upload app logo",
                        type=["png", "jpg", "jpeg", "webp"],
                        key=f"customer_app_icon_{app_id}",
                        help="Square image behtar rahegi. Maximum 5 MB."
                    )
                    if icon_file is not None and st.button("💾 Save Logo", key=f"save_customer_app_icon_{app_id}"):
                        icon_bytes = icon_file.getvalue()
                        if len(icon_bytes) > 5 * 1024 * 1024:
                            st.error("Logo 5 MB se chhota hona chahiye.")
                        else:
                            try:
                                icon_ext = "png" if icon_file.type == "image/png" else ("webp" if icon_file.type == "image/webp" else "jpg")
                                icon_path = f"{current_user_id}/{app_id}/launcher-icon.{icon_ext}"
                                with st.spinner("App logo save ho raha hai..."):
                                    supabase.storage.from_("customer-apps").upload(
                                        icon_path, icon_bytes,
                                        file_options={"content-type": icon_file.type, "upsert": "true"}
                                    )
                                    supabase.table("user_apps").update({
                                        "icon_storage_path": icon_path,
                                        "updated_at": datetime.now(timezone.utc).isoformat()
                                    }).eq("id", app_id).eq("user_id", current_user_id).execute()
                                st.success("Logo save ho gaya. Agli APK build mein yahi icon aayega.")
                            except Exception as e:
                                st.error(f"Logo save nahi ho paya: {e}")
                    elif app.get("icon_storage_path"):
                        st.caption("Custom logo saved hai. Nayi APK banate waqt use hoga.")

                load_col, download_col, apk_col, delete_col = st.columns(4)

                with load_col:
                    if st.button("📂 Open / Edit", key=f"open_saved_app_{app_id}"):
                        saved_html = app["html_content"]
                        saved_appora_id = app.get("appora_app_id")
                        if saved_appora_id:
                            saved_html = inject_appora_cloud_support(
                                saved_html,
                                saved_appora_id,
                                app.get("app_name") or "Your App"
                            )
                        st.session_state.generated_html = saved_html
                        st.session_state.generated_app_name = app["app_name"]
                        st.session_state.generated_app_idea = app.get("app_idea") or ""
                        st.session_state.selected_app_id = app_id
                        st.session_state.selected_appora_app_id = app.get("appora_app_id")
                        st.rerun()

                with download_col:
                    safe_saved_name = re.sub(
                        r"[^A-Za-z0-9_-]+", "_", app["app_name"]
                    ).strip("_") or "APPORA_App"
                    download_html = app["html_content"]
                    saved_appora_id = app.get("appora_app_id")
                    if saved_appora_id:
                        download_html = inject_appora_cloud_support(
                            download_html,
                            saved_appora_id,
                            app.get("app_name") or "Your App"
                        )
                    st.download_button(
                        "📥 Download HTML",
                        data=download_html.encode("utf-8"),
                        file_name=f"{safe_saved_name}.html",
                        mime="text/html",
                        key=f"download_saved_app_{app_id}"
                    )

                with apk_col:
                    st.caption("Naya APK build / rebuild: 100 Credits. Pehle se built APK ka download FREE.")
                    recover_customer_apk_job(app_id)
                    apk_active = st.session_state.setdefault("customer_apk_active", {}).get(app_id, False)
                    build_label = "⏳ APK Building…" if apk_active else "📦 Build / Rebuild APK (100 Credits)"
                    if st.button(build_label, key=f"build_customer_apk_{app_id}", disabled=apk_active):
                        try:
                            with st.spinner("APK build request securely submit ho rahi hai…"):
                                build_result = call_customer_apk_function(
                                    "stage-customer-app-for-apk",
                                    {"app_id": app_id}
                                )
                            st.session_state.setdefault("customer_apk_jobs", {})[app_id] = build_result["job_id"]
                            st.session_state.setdefault("customer_apk_active", {})[app_id] = build_result.get("status") in ("queued", "building")
                            st.session_state.setdefault("customer_apk_status", {})[app_id] = {
                                "status": build_result.get("status", "queued"),
                                "job_id": build_result["job_id"],
                            }
                            st.session_state.setdefault("customer_apk_recovered", {})[app_id] = True
                            if build_result.get("already_running"):
                                st.info("Is app ka APK build pehle se chal raha hai. Wahi existing job continue hogi; dobara Credits nahi kate.")
                            else:
                                st.success("100 Credits deduct ho gaye. APK build shuru ho gaya hai.")
                            st.rerun()
                        except Exception as e:
                            st.error(f"APK request error: {e}")

                    download_url = st.session_state.get("customer_apk_downloads", {}).get(app_id)
                    apk_is_active = st.session_state.get("customer_apk_active", {}).get(app_id, False)

                    # One customer-facing control only. The recovery check above
                    # supplies the newest successful APK URL (including the last
                    # successful APK when a newer rebuild is still running/failed).
                    if download_url and not apk_is_active:
                        st.link_button(
                            "📥 Download APK (Free)",
                            download_url,
                            use_container_width=True,
                        )
                    else:
                        if st.button("📥 Download APK (Free)", key=f"existing_customer_apk_{app_id}", disabled=apk_is_active):
                            try:
                                existing_result = call_customer_apk_function(
                                    "get-customer-apk-status",
                                    {"app_id": app_id}
                                )
                                available_url = existing_result.get("download_url") or existing_result.get("previous_apk_download_url")
                                if available_url:
                                    st.session_state.setdefault("customer_apk_downloads", {})[app_id] = available_url
                                    st.rerun()
                                else:
                                    st.info("Is app ka abhi koi completed APK build nahi mila.")
                            except Exception as e:
                                st.error(f"Existing APK download check error: {e}")

                    render_customer_apk_progress(st.session_state.access_token, app_id)

                with delete_col:
                    if st.button("🗑️ Delete", key=f"delete_saved_app_{app_id}"):
                        try:
                            supabase.table("user_apps").delete().eq(
                                "id", app_id
                            ).eq(
                                "user_id", current_user_id
                            ).execute()

                            if st.session_state.selected_app_id == app_id:
                                st.session_state.selected_app_id = None
                                st.session_state.selected_appora_app_id = None
                                st.session_state.generated_html = ""
                                st.session_state.generated_app_name = ""
                                st.session_state.generated_app_idea = ""

                            st.success("App delete ho gaya.")
                            st.rerun()
                        except Exception as e:
                            st.error(f"App delete error: {e}")

    else:
        st.info("Abhi aapne koi app generate nahi kiya.")

    # -------------------------------
    # SUPPORT CHAT - CUSTOMER
    # -------------------------------

    st.divider()

    st.markdown("### 💬 Support & Feedback")

    st.write(
        "Koi sujhav, shikayat ya problem hai? "
        "Humein yahan message bhejein."
    )

    with st.form("customer_support_form", clear_on_submit=True):

        support_category = st.selectbox(
            "Message Category",
            [
                "Suggestion",
                "Complaint",
                "Technical Problem",
                "Other"
            ]
        )

        support_message = st.text_area(
            "Apna message likhein",
            placeholder="Yahan apna sujhav ya shikayat likhein..."
        )

        send_support = st.form_submit_button(
            "📨 Send Message"
        )

        if send_support:

            if not support_message.strip():
                st.warning("Pehle apna message likhein.")

            else:
                try:
                    supabase.table("support_messages").insert({
                        "user_id": current_user_id,
                        "category": support_category,
                        "message": support_message.strip()
                    }).execute()

                    st.success("Aapka message successfully bhej diya gaya!")

                    st.rerun()

                except Exception as e:
                    st.error(f"Message send error: {e}")

    # -------------------------------
    # CUSTOMER MESSAGE HISTORY
    # -------------------------------

    st.markdown("### 📩 My Support Messages")

    try:
        my_messages = (
            supabase.table("support_messages")
            .select("id,category,message,admin_reply,status,created_at")
            .eq("user_id", current_user_id)
            .order("created_at", desc=True)
            .execute()
        )

        if my_messages.data:

            for msg in my_messages.data:

                with st.container(border=True):

                    st.write("**Category:**", msg["category"])

                    st.write("**Your Message:**")
                    st.write(msg["message"])

                    st.write(
                        "**Status:**",
                        msg.get("status") or "Pending"
                    )

                    if msg.get("admin_reply"):

                        st.success(
                            "APPORA Admin Reply: "
                            + msg["admin_reply"]
                        )

                    else:
                        st.info("Admin ka reply abhi pending hai.")

        else:
            st.info("Abhi koi support message nahi hai.")

    except Exception as e:
        st.error(f"Message history error: {e}")

    # -------------------------------
    # ADMIN INBOX
    # -------------------------------

    if is_admin:

        st.divider()

        st.markdown("## 🛡️ APPORA Admin Dashboard")
        st.write("APPORA AI par register hue customers ki details.")

        with st.expander("🔐 AI Billing Secret Connection Check", expanded=False):
            st.caption("Yeh private billing secret ka match check karta hai. Secret ki value kabhi display nahi hoti.")
            if st.button("Check AI Billing Secret", key="admin_check_ai_billing_secret"):
                try:
                    health = check_appora_internal_billing_secret(
                        st.session_state.access_token,
                        current_user_id,
                    )
                    if health.get("configured") and health.get("authenticated"):
                        st.success("Dono taraf ka private secret match ho gaya. AI billing connection ready hai.")
                    else:
                        st.warning(health.get("reason") or "Secret connection abhi ready nahi hai.")
                except Exception as error:
                    st.error(f"Secret connection check nahi ho saka: {type(error).__name__}")


        # -------------------------------
        # ADMIN BILLING & CREDIT MONITOR
        # -------------------------------
        with st.expander("💳 Billing & Credits Monitor", expanded=True):
            st.caption("Read-only admin report. Customer passwords and payment secrets are never displayed.")
            if st.button("🔄 Refresh Billing Report", key="admin_refresh_billing"):
                st.session_state["admin_billing_refresh"] = datetime.now(timezone.utc).isoformat()
            try:
                admin_billing = load_admin_billing_summary(st.session_state.access_token)
                admin_customers = admin_billing.get("customers", [])
                admin_payments = admin_billing.get("payments", [])
                admin_subscriptions = admin_billing.get("subscriptions", [])
                admin_entitlements = admin_billing.get("entitlements", [])
                admin_grants = admin_billing.get("credit_grants", [])

                paid_orders = [p for p in admin_payments if p.get("status") == "paid"]
                pending_fulfilment = [p for p in paid_orders if p.get("fulfillment_status") != "fulfilled"]
                total_balance = sum(int(c.get("credit_balance") or 0) for c in admin_customers)
                metric1, metric2, metric3, metric4 = st.columns(4)
                metric1.metric("Customers", len(admin_customers))
                metric2.metric("Paid Orders", len(paid_orders))
                metric3.metric("Wallet Credits", total_balance)
                metric4.metric("Fulfilment Pending", len(pending_fulfilment))

                st.markdown("#### Customer balances")
                if admin_customers:
                    st.dataframe([{
                        "Name": c.get("full_name") or "—",
                        "Email": c.get("email") or "—",
                        "Mobile": c.get("phone") or "Not provided",
                        "Apps": c.get("apps_created", 0),
                        "Credit Balance": c.get("credit_balance", 0),
                        "Registered": c.get("created_at") or "—",
                    } for c in admin_customers], use_container_width=True, hide_index=True)
                else:
                    st.info("No customer records found.")

                st.markdown("#### Payment history")
                if admin_payments:
                    st.dataframe([{
                        "Date": p.get("created_at") or "—",
                        "Product": p.get("product_code") or "—",
                        "Amount (₹)": round(int(p.get("amount_paise") or 0) / 100, 2),
                        "Status": p.get("status") or "—",
                        "Fulfilment": p.get("fulfillment_status") or "—",
                        "Paid At": p.get("paid_at") or "—",
                    } for p in admin_payments], use_container_width=True, hide_index=True)
                else:
                    st.info("No payment orders found.")

                st.markdown("#### Active and historical subscriptions")
                if admin_subscriptions:
                    st.dataframe([{
                        "Plan": x.get("plan_code"),
                        "Interval": x.get("billing_interval"),
                        "Status": x.get("status"),
                        "Starts": x.get("starts_at"),
                        "Expires": x.get("ends_at"),
                    } for x in admin_subscriptions], use_container_width=True, hide_index=True)
                else:
                    st.info("No subscriptions found.")

                st.markdown("#### App entitlements")
                if admin_entitlements:
                    st.dataframe([{
                        "App ID": x.get("app_id"),
                        "Type": x.get("entitlement_type"),
                        "Format": x.get("app_format"),
                        "Purchased": x.get("created_at"),
                        "Used At": x.get("used_at") or "Unused",
                    } for x in admin_entitlements], use_container_width=True, hide_index=True)
                else:
                    st.info("No app entitlements found.")

                st.markdown("#### Credit grants and expiry")
                if admin_grants:
                    st.dataframe([{
                        "Customer ID": x.get("user_id"),
                        "Type": x.get("grant_type"),
                        "Source": x.get("source"),
                        "Granted": x.get("granted_amount"),
                        "Remaining": x.get("remaining_amount"),
                        "Expires": x.get("expires_at") or "No expiry",
                    } for x in admin_grants], use_container_width=True, hide_index=True)
                else:
                    st.info("No credit grants found.")

                st.caption("Report is capped at 500 rows per section. Pending fulfilment is highlighted for support follow-up.")
            except Exception as billing_admin_error:
                st.error(f"Billing report load error: {billing_admin_error}")


        # -------------------------------
        # PUBLIC ROADMAP MANAGEMENT
        # -------------------------------
        st.divider()
        with st.expander("🗺️ Manage Public Roadmap", expanded=True):
            st.write("Yahan se website aur customer dashboard par dikhne wale feature updates manage karein.")
            st.warning("Kisi feature ko Live tabhi karein jab woh customers ke liye sach mein implemented aur tested ho.")

            with st.form("roadmap_create_form", clear_on_submit=True):
                st.markdown("### Add Roadmap Feature")
                new_title = st.text_input("Feature name", key="roadmap_new_title")
                new_description = st.text_area("Short description", key="roadmap_new_description")
                new_category = st.text_input("Category", value="App Builder", key="roadmap_new_category")
                new_status = st.selectbox(
                    "Status",
                    ["In Development", "Planned", "Future", "Live"],
                    key="roadmap_new_status"
                )
                new_release_notes = st.text_area("Update details (optional)", key="roadmap_new_notes")
                new_sort_order = st.number_input("Display order (lower appears first)", min_value=0, max_value=10000, value=100, step=10, key="roadmap_new_order")
                new_is_published = st.checkbox("Publish publicly", value=False, key="roadmap_new_published")
                create_roadmap_item = st.form_submit_button("➕ Add Roadmap Feature")

            if create_roadmap_item:
                if not new_title.strip() or not new_description.strip():
                    st.warning("Feature name aur short description dono zaroori hain.")
                else:
                    try:
                        supabase.table("product_roadmap").insert({
                            "title": new_title.strip(),
                            "description": new_description.strip(),
                            "category": new_category.strip() or "General",
                            "status": new_status,
                            "release_notes": new_release_notes.strip(),
                            "sort_order": int(new_sort_order),
                            "is_published": bool(new_is_published),
                            "updated_at": datetime.now(timezone.utc).isoformat()
                        }).execute()
                        st.success("Roadmap feature save ho gaya.")
                        st.rerun()
                    except Exception as e:
                        st.error(f"Roadmap save nahi hua. Pehle migration 004 apply karein. Details: {e}")

            try:
                admin_roadmap_response = (
                    supabase.table("product_roadmap")
                    .select("*")
                    .order("sort_order")
                    .order("updated_at", desc=True)
                    .execute()
                )
                admin_roadmap_items = admin_roadmap_response.data or []

                if not admin_roadmap_items:
                    st.info("Abhi roadmap mein koi feature add nahi hua.")
                for roadmap_item in admin_roadmap_items:
                    item_id = roadmap_item["id"]
                    with st.container(border=True):
                        st.markdown(f"**{roadmap_item.get('title', 'Untitled')}**")
                        with st.form(f"roadmap_edit_form_{item_id}"):
                            edit_title = st.text_input("Feature name", value=roadmap_item.get("title") or "", key=f"roadmap_title_{item_id}")
                            edit_description = st.text_area("Description", value=roadmap_item.get("description") or "", key=f"roadmap_description_{item_id}")
                            edit_category = st.text_input("Category", value=roadmap_item.get("category") or "General", key=f"roadmap_category_{item_id}")
                            status_values = ["Live", "In Development", "Planned", "Future"]
                            current_status = roadmap_item.get("status") or "Planned"
                            if current_status not in status_values:
                                status_values.append(current_status)
                            edit_status = st.selectbox("Status", status_values, index=status_values.index(current_status), key=f"roadmap_status_{item_id}")
                            edit_notes = st.text_area("Update details", value=roadmap_item.get("release_notes") or "", key=f"roadmap_notes_{item_id}")
                            edit_order = st.number_input("Display order", min_value=0, max_value=10000, value=int(roadmap_item.get("sort_order") or 0), step=10, key=f"roadmap_order_{item_id}")
                            edit_published = st.checkbox("Published publicly", value=bool(roadmap_item.get("is_published")), key=f"roadmap_published_{item_id}")
                            save_roadmap_item = st.form_submit_button("💾 Save Feature")
                        if save_roadmap_item:
                            if not edit_title.strip() or not edit_description.strip():
                                st.warning("Feature name aur description khali nahi ho sakte.")
                            else:
                                try:
                                    supabase.table("product_roadmap").update({
                                        "title": edit_title.strip(),
                                        "description": edit_description.strip(),
                                        "category": edit_category.strip() or "General",
                                        "status": edit_status,
                                        "release_notes": edit_notes.strip(),
                                        "sort_order": int(edit_order),
                                        "is_published": bool(edit_published),
                                        "updated_at": datetime.now(timezone.utc).isoformat()
                                    }).eq("id", item_id).execute()
                                    st.success("Roadmap feature update ho gaya.")
                                    st.rerun()
                                except Exception as e:
                                    st.error(f"Roadmap update error: {e}")
                        if st.button("🗑️ Delete Feature", key=f"roadmap_delete_{item_id}"):
                            try:
                                supabase.table("product_roadmap").delete().eq("id", item_id).execute()
                                st.success("Roadmap feature delete ho gaya.")
                                st.rerun()
                            except Exception as e:
                                st.error(f"Roadmap delete error: {e}")
            except Exception as e:
                st.info(f"Roadmap table abhi available nahi hai. Supabase mein migration 004 apply karein. Details: {e}")

        try:
            profiles_response = (
                supabase.table("customer_profiles")
                .select("user_id,full_name,email,phone,created_at")
                .order("created_at", desc=True)
                .execute()
            )
            profiles = profiles_response.data or []

            app_owners_response = (
                supabase.table("user_apps")
                .select("user_id")
                .execute()
            )
            app_counts = Counter(
                row["user_id"] for row in (app_owners_response.data or [])
            )

            total_customers = len(profiles)
            total_customer_apps = sum(app_counts.values())
            metric_a, metric_b = st.columns(2)
            metric_a.metric("Total Registrations", total_customers)
            metric_b.metric("Apps Created", total_customer_apps)

            if profiles:
                dashboard_rows = []
                for profile in profiles:
                    dashboard_rows.append({
                        "Name": profile.get("full_name") or "—",
                        "Email": profile.get("email") or "—",
                        "Mobile": profile.get("phone") or "Not provided",
                        "Registration Date": profile.get("created_at") or "—",
                        "Apps Created": app_counts.get(profile["user_id"], 0)
                    })
                st.dataframe(dashboard_rows, use_container_width=True, hide_index=True)
            else:
                st.info("Abhi koi customer registration record nahi mila.")

            st.caption("Customer passwords kabhi dashboard mein store ya display nahi kiye jaate.")

        except Exception as e:
            st.error(f"Admin Dashboard load error: {e}")

        st.divider()
        st.markdown("## 🛡️ APPORA Admin Inbox")

        st.write("Customers ke sujhav aur shikayatein yahan dekhein.")

        try:

            admin_messages = (
                supabase.table("support_messages")
                .select(
                    "id,user_id,category,message,"
                    "admin_reply,status,created_at"
                )
                .order("created_at", desc=True)
                .execute()
            )

            if admin_messages.data:

                st.success(
                    f"Total Messages: {len(admin_messages.data)}"
                )

                for msg in admin_messages.data:

                    with st.container(border=True):

                        st.markdown(
                            f"### Message #{msg['id']}"
                        )

                        st.write(
                            "**Customer ID:**",
                            msg["user_id"]
                        )

                        st.write(
                            "**Category:**",
                            msg["category"]
                        )

                        st.write("**Customer Message:**")
                        st.write(msg["message"])

                        st.write(
                            "**Current Status:**",
                            msg.get("status") or "Pending"
                        )

                        with st.form(
                            f"admin_reply_form_{msg['id']}"
                        ):

                            reply = st.text_area(
                                "Admin Reply",
                                value=msg.get("admin_reply") or "",
                                key=f"admin_reply_{msg['id']}"
                            )

                            status_options = [
                                "Pending",
                                "In Progress",
                                "Solved"
                            ]

                            current_status = (
                                msg.get("status") or "Pending"
                            )

                            if current_status not in status_options:
                                status_options.insert(
                                    0,
                                    current_status
                                )

                            selected_status = st.selectbox(
                                "Update Status",
                                status_options,
                                index=status_options.index(
                                    current_status
                                ),
                                key=f"admin_status_{msg['id']}"
                            )

                            save_reply = st.form_submit_button(
                                "💬 Save Reply"
                            )

                            if save_reply:

                                try:

                                    supabase.table(
                                        "support_messages"
                                    ).update({

                                        "admin_reply": reply.strip(),
                                        "status": selected_status,
                                        "replied_at": datetime.now(
                                            timezone.utc
                                        ).isoformat()

                                    }).eq(
                                        "id",
                                        msg["id"]
                                    ).execute()

                                    st.success(
                                        "Reply successfully save ho gaya!"
                                    )

                                    st.rerun()

                                except Exception as e:
                                    st.error(
                                        f"Reply save error: {e}"
                                    )

            else:
                st.info("Abhi koi customer message nahi aaya.")

        except Exception as e:
            st.error(f"Admin Inbox error: {e}")

# -------------------------------
# APPORA FOOTER
# -------------------------------

render_legal_documents()

st.markdown("""
<div class="footer">
    APPORA AI © 2026<br>
    Build Your Ideas. Create Your Apps.<br>
    <a href="mailto:apporaai.support@gmail.com" style="color:inherit;">Contact Support</a>
</div>
""", unsafe_allow_html=True)

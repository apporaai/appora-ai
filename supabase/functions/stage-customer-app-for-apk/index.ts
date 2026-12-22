import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const corsHeaders = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = req.headers.get("Authorization");
  if (!auth?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);
  try {
    const url = Deno.env.get("SUPABASE_URL"), anon = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY"), service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"), gh = Deno.env.get("GITHUB_TOKEN");
    if (!url || !anon || !service || !gh) return json({ error: "Server configuration unavailable" }, 500);
    const userClient = createClient(url, anon, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
    const { data: user, error: authError } = await userClient.auth.getUser(auth.slice(7));
    if (authError || !user.user) return json({ error: "Invalid session" }, 401);
    const body = await req.json().catch(() => null), appId = body?.app_id;
    if (typeof appId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(appId)) return json({ error: "Valid app_id required" }, 400);
    const admin = createClient(url, service, { auth: { persistSession: false } });
    const { data: deletingBeforeStage, error: deletionCheckError } = await admin.rpc("appora_is_account_deletion_pending", { p_user_id: user.user.id });
    if (deletionCheckError) return json({ error: "Unable to verify account status" }, 503);
    if (deletingBeforeStage === true) return json({ error: "Account deletion is in progress" }, 409);
    const { data: app, error: appError } = await admin.from("user_apps").select("id,app_name,html_content,updated_at").eq("id", appId).eq("user_id", user.user.id).maybeSingle();
    if (appError) return json({ error: "Unable to verify app ownership" }, 500);
    if (!app || typeof app.html_content !== "string" || app.html_content.length < 20) return json({ error: "App not found or HTML invalid" }, 404);

    const jobId = crypto.randomUUID();
    const storagePath = `${user.user.id}/${app.id}/index.html`;
    const { data: created, error: createError } = await admin.rpc("create_customer_apk_build_job", {
      p_job_id: jobId,
      p_user_id: user.user.id,
      p_app_id: app.id,
      p_storage_path: storagePath,
      p_app_updated_at: app.updated_at,
      p_credits: 100,
    });
    if (createError) return json({ error: "Unable to reserve 100 Credits for APK build" }, 500);
    if (!created?.ok) {
      const insufficient = created?.reason === "insufficient_credits";
      return json({ error: insufficient ? "APK build ke liye 100 Credits available nahi hain." : "Unable to create APK build job", reason: created?.reason, balance: created?.balance }, insufficient ? 402 : 409);
    }
    if (created.already_active) {
      return json({ status: created.status, job_id: created.job_id, app_id: app.id, app_name: app.app_name, already_running: true, credits_charged: 0 }, 202);
    }

    const { error: uploadError } = await admin.storage.from("customer-apps").upload(storagePath, new Blob([app.html_content], { type: "text/html;charset=utf-8" }), { contentType: "text/html; charset=utf-8", cacheControl: "300", upsert: true });
    if (uploadError) {
      const { data: failedJob, error: refundError } = await admin.rpc("fail_customer_apk_build_job", {
        p_job_id: jobId,
        p_error_code: "html_stage_failed",
      });
      if (refundError || failedJob?.ok !== true) {
        console.error("Could not confirm APK staging failure/refund", refundError?.message ?? failedJob?.reason ?? "refund_not_confirmed");
        return json({ error: "Unable to stage app HTML; refund confirmation requires review." }, 500);
      }
      return json({ error: "Unable to stage app HTML; reserved Credits have been refunded." }, 500);
    }

    // The deletion request may have started while the HTML upload was in flight.
    // Remove this user's staged object and do not dispatch a new runner in that case.
    const { data: deletingAfterUpload, error: postUploadCheckError } = await admin.rpc("appora_is_account_deletion_pending", { p_user_id: user.user.id });
    if (postUploadCheckError || deletingAfterUpload === true) {
      const { error: removeError } = await admin.storage.from("customer-apps").remove([storagePath]);
      if (removeError) console.error("Could not remove staged HTML during account deletion", removeError.message);
      const { data: failedJob, error: refundError } = await admin.rpc("fail_customer_apk_build_job", {
        p_job_id: jobId,
        p_error_code: postUploadCheckError ? "deletion_status_check_failed" : "account_deletion_started",
      });
      if (refundError || !failedJob?.ok) {
        console.error("Could not confirm APK job failure/refund after staging race", refundError?.message ?? "refund_not_confirmed");
      }
      return json({ error: postUploadCheckError ? "Unable to verify account status" : "Account deletion is in progress" }, postUploadCheckError ? 503 : 409);
    }

    const dispatch = await fetch("https://api.github.com/repos/apporaai/appora-ai/actions/workflows/customer-apk-build-staging.yml/dispatches", { method: "POST", headers: { Authorization: `Bearer ${gh}`, Accept: "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28", "Content-Type": "application/json" }, body: JSON.stringify({ ref: "staging/appora-staging", inputs: { job_id: jobId } }) });
    if (!dispatch.ok) {
      await admin.rpc("fail_customer_apk_build_job", { p_job_id: jobId, p_error_code: "workflow_dispatch_failed" });
      return json({ error: "Unable to start Staging APK build; reserved Credits have been refunded." }, 502);
    }
    return json({ status: "queued", job_id: jobId, app_id: app.id, app_name: app.app_name, credits_charged: 100 }, 202);
  } catch (_e) { return json({ error: "Unexpected server error" }, 500); }
});

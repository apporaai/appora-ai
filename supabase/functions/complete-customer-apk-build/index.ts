import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-github-token, x-github-run-id", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors, "Content-Type": "application/json" } });
async function trusted(token: string, runId: string) {
  const r = await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${runId}`, { headers: { Authorization: `Bearer ${token}`, Accept: "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28" } });
  if (!r.ok) return false;
  const x = await r.json();
  return x.repository?.full_name === "apporaai/appora-ai" && x.event === "workflow_dispatch" && x.head_branch === "staging/appora-staging" && x.path === ".github/workflows/customer-apk-build-staging.yml";
}
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const token = req.headers.get("x-github-token"), runId = req.headers.get("x-github-run-id");
    if (!token || !/^\d+$/.test(runId ?? "") || !await trusted(token, runId!)) return json({ error: "Trusted Staging runner required" }, 403);
    const form = await req.formData(), jobId = form.get("job_id"), apk = form.get("apk");
    if (typeof jobId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(jobId) || !(apk instanceof File)) return json({ error: "Valid job_id and APK required" }, 400);
    if (apk.size < 1000 || apk.size > 50 * 1024 * 1024) return json({ error: "APK size outside allowed range" }, 413);
    const m = new Uint8Array(await apk.slice(0, 4).arrayBuffer());
    if (m[0] !== 0x50 || m[1] !== 0x4b || m[2] !== 0x03 || m[3] !== 0x04) return json({ error: "Invalid APK archive" }, 400);
    const url = Deno.env.get("SUPABASE_URL"), key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !key) return json({ error: "Server configuration unavailable" }, 500);
    const db = createClient(url, key, { auth: { persistSession: false } });
    const { data: job, error } = await db.from("apk_build_jobs").select("id,user_id,app_id,status,github_run_id").eq("id", jobId).eq("status", "building").eq("github_run_id", Number(runId)).maybeSingle();
    if (error) return json({ error: "Unable to validate build job" }, 500);
    if (!job) return json({ error: "Job or runner mismatch" }, 404);
    const { data: deletingBeforeUpload, error: deletionCheckError } = await db.rpc("appora_is_account_deletion_pending", { p_user_id: job.user_id });
    if (deletionCheckError) return json({ error: "Unable to verify account status" }, 503);
    if (deletingBeforeUpload === true) return json({ error: "Account deletion is in progress" }, 409);
    const { data: app, error: ae } = await db.from("user_apps").select("id").eq("id", job.app_id).eq("user_id", job.user_id).maybeSingle();
    if (ae || !app) return json({ error: "App ownership validation failed" }, 404);
    const path = `${job.user_id}/${job.app_id}/${job.id}/app.apk`;
    const { error: up } = await db.storage.from("customer-apps").upload(path, apk, { contentType: "application/vnd.android.package-archive", cacheControl: "3600", upsert: false });
    if (up) return json({ error: "Unable to store APK" }, 500);
    // Re-check after upload: if deletion began during the Storage write, remove this late artifact.
    const { data: deletingAfterUpload, error: postUploadCheckError } = await db.rpc("appora_is_account_deletion_pending", { p_user_id: job.user_id });
    if (postUploadCheckError || deletingAfterUpload === true) {
      await db.storage.from("customer-apps").remove([path]);
      return json({ error: postUploadCheckError ? "Unable to verify account status" : "Account deletion is in progress" }, postUploadCheckError ? 503 : 409);
    }
    const { data: done, error: de } = await db.from("apk_build_jobs").update({ status: "completed", apk_storage_path: path, error_code: null, updated_at: new Date().toISOString() }).eq("id", job.id).eq("status", "building").eq("github_run_id", Number(runId)).select("id").maybeSingle();
    if (de || !done) { await db.storage.from("customer-apps").remove([path]); return json({ error: "Unable to finalize APK" }, 500); }
    return json({ status: "completed", job_id: job.id });
  } catch (_e) { return json({ error: "Unexpected server error" }, 500); }
});

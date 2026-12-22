import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-github-token, x-github-run-id", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors, "Content-Type": "application/json" } });
function apkVersion(createdAt: string) {
  const created = new Date(createdAt);
  const epochMs = created.getTime();
  const versionCode = Math.floor((epochMs - Date.UTC(2024, 0, 1)) / 1000) + 1;
  if (!Number.isSafeInteger(versionCode) || versionCode < 1 || versionCode > 2100000000) {
    throw new Error("APK version code is outside Android's supported range");
  }
  const pad = (value: number) => String(value).padStart(2, "0");
  const versionName = `${created.getUTCFullYear()}.${pad(created.getUTCMonth() + 1)}.${pad(created.getUTCDate())}.${pad(created.getUTCHours())}${pad(created.getUTCMinutes())}${pad(created.getUTCSeconds())}`;
  return { version_code: versionCode, version_name: versionName };
}
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const token = req.headers.get("x-github-token"), runId = req.headers.get("x-github-run-id");
    if (!token || !/^\d+$/.test(runId ?? "")) return json({ error: "Trusted runner required" }, 401);
    const rr = await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${runId}`, { headers: { Authorization: `Bearer ${token}`, Accept: "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28" } });
    if (!rr.ok) return json({ error: "Unable to verify workflow run" }, 403);
    const run = await rr.json();
    if (run.repository?.full_name !== "apporaai/appora-ai" || run.event !== "workflow_dispatch" || run.head_branch !== "staging/appora-staging" || run.path !== ".github/workflows/customer-apk-build-staging.yml") return json({ error: "Untrusted Staging workflow" }, 403);
    const body = await req.json().catch(() => null), jobId = body?.job_id;
    if (typeof jobId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(jobId)) return json({ error: "Valid job_id required" }, 400);
    const url = Deno.env.get("SUPABASE_URL"), key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !key) return json({ error: "Server configuration unavailable" }, 500);
    const db = createClient(url, key, { auth: { persistSession: false } });
    const { data: job, error } = await db.from("apk_build_jobs").select("id,user_id,app_id,storage_path,status,created_at").eq("id", jobId).eq("status", "queued").maybeSingle();
    if (error) return json({ error: "Unable to load job" }, 500);
    if (!job) return json({ error: "Job unavailable or already claimed" }, 404);
    const { data: deleting, error: deletionCheckError } = await db.rpc("appora_is_account_deletion_pending", { p_user_id: job.user_id });
    if (deletionCheckError) return json({ error: "Unable to verify account status" }, 503);
    if (deleting === true) return json({ error: "Account deletion is in progress" }, 409);
    // Claim immediately so every later failure can be tied to this trusted run and refunded.
    const { data: claimed, error: ce } = await db.from("apk_build_jobs").update({ status: "building", github_run_id: Number(runId), updated_at: new Date().toISOString() }).eq("id", job.id).eq("status", "queued").select("id").maybeSingle();
    if (ce || !claimed) return json({ error: "Job already claimed" }, 409);
    const { data: app, error: ae } = await db.from("user_apps").select("app_name,app_idea,icon_storage_path").eq("id", job.app_id).eq("user_id", job.user_id).maybeSingle();
    if (ae || !app) return json({ error: "App ownership validation failed" }, 404);
    const { data: html, error: he } = await db.storage.from("customer-apps").createSignedUrl(job.storage_path, 900);
    if (he || !html?.signedUrl) return json({ error: "Unable to access staged HTML" }, 500);
    let iconUrl = "";
    if (app.icon_storage_path) { const { data, error } = await db.storage.from("customer-apps").createSignedUrl(app.icon_storage_path, 900); if (!error && data?.signedUrl) iconUrl = data.signedUrl; }
    const name = String(app.app_name || "APPORA App").replace(/[^\p{L}\p{N} _-]/gu, "").trim().slice(0, 40) || "APPORA App";
    const version = apkVersion(job.created_at);
    return json({ job_id: job.id, app_id: job.app_id, app_name: name, app_idea: String(app.app_idea || "").slice(0, 2000), icon_url: iconUrl, package_name: `com.appora.customer.a${job.app_id.replace(/-/g, "").slice(0, 12)}`, html_url: html.signedUrl, ...version }, 200);
  } catch (_e) { return json({ error: "Unexpected server error" }, 500); }
});

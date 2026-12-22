import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
}
const validUuid = (value: unknown) => typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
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
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);
  try {
    const url = Deno.env.get("SUPABASE_URL");
    const apiKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !apiKey || !serviceKey) return json({ error: "Server configuration unavailable" }, 500);
    const userClient = createClient(url, apiKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const token = authHeader.slice("Bearer ".length);
    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return json({ error: "Invalid session" }, 401);
    const body = await req.json().catch(() => null);
    const jobId = body?.job_id;
    const appId = body?.app_id;
    if (!validUuid(jobId) && !validUuid(appId)) return json({ error: "A valid job_id or app_id is required" }, 400);
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
    const { data: deleting, error: deletionCheckError } = await admin.rpc("appora_is_account_deletion_pending", {
      p_user_id: authData.user.id,
    });
    if (deletionCheckError) return json({ error: "Unable to verify account status" }, 503);
    if (deleting === true) return json({ error: "Account deletion is in progress; APK downloads are disabled." }, 409);
    const base = () => admin.from("apk_build_jobs")
      .select("id,app_id,status,apk_storage_path,created_at,updated_at,credits_charged,credits_refunded")
      .eq("user_id", authData.user.id);
    let job: any = null;
    if (validUuid(jobId)) {
      const { data, error } = await base().eq("id", jobId).maybeSingle();
      if (error) return json({ error: "Unable to load APK build status" }, 500);
      job = data;
    } else {
      const { data, error } = await base().eq("app_id", appId).order("created_at", { ascending: false }).limit(1).maybeSingle();
      if (error) return json({ error: "Unable to load latest APK build" }, 500);
      job = data;
    }
    if (!job) {
      if (validUuid(appId)) return json({ status: "not_built", app_id: appId });
      return json({ error: "Build job not found" }, 404);
    }
    const currentVersion = apkVersion(job.created_at);
    if (job.status !== "completed" || !job.apk_storage_path) {
      const { data: previous } = await base().eq("app_id", job.app_id).eq("status", "completed")
        .not("apk_storage_path", "is", null).order("created_at", { ascending: false }).limit(1).maybeSingle();
      let previousUrl: string | null = null;
      let previousVersion: ReturnType<typeof apkVersion> | null = null;
      if (previous?.apk_storage_path) {
        const { data: previousSigned } = await admin.storage.from("customer-apps")
          .createSignedUrl(previous.apk_storage_path, 300, { download: "appora-customer-app.apk" });
        previousUrl = previousSigned?.signedUrl ?? null;
        previousVersion = apkVersion(previous.created_at);
      }
      return json({
        status: job.status, job_id: job.id, app_id: job.app_id,
        version_code: currentVersion.version_code, version_name: currentVersion.version_name,
        created_at: job.created_at, updated_at: job.updated_at,
        credits_charged: job.credits_charged, credits_refunded: job.credits_refunded,
        previous_apk_download_url: previousUrl,
        previous_apk_version_code: previousVersion?.version_code ?? null,
        previous_apk_version_name: previousVersion?.version_name ?? null,
      });
    }
    const { data: signed, error: signError } = await admin.storage.from("customer-apps")
      .createSignedUrl(job.apk_storage_path, 300, { download: "appora-customer-app.apk" });
    if (signError || !signed?.signedUrl) return json({ error: "Unable to create secure APK download" }, 500);
    return json({
      status: "completed", job_id: job.id, app_id: job.app_id,
      download_url: signed.signedUrl,
      version_code: currentVersion.version_code, version_name: currentVersion.version_name,
      expires_in_seconds: 300, created_at: job.created_at, updated_at: job.updated_at,
      credits_charged: job.credits_charged, credits_refunded: job.credits_refunded,
    });
  } catch (_error) {
    return json({ error: "Unexpected server error" }, 500);
  }
});

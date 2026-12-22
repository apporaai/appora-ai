import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-github-token, x-github-run-id", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors, "Content-Type": "application/json" } });
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const token = req.headers.get("x-github-token"), runId = req.headers.get("x-github-run-id");
    if (!token || !/^\d+$/.test(runId ?? "")) return json({ error: "Trusted runner required" }, 401);
    const r = await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${runId}`, { headers: { Authorization: `Bearer ${token}`, Accept: "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28" } });
    if (!r.ok) return json({ error: "Unable to verify workflow run" }, 403);
    const x = await r.json();
    if (x.repository?.full_name !== "apporaai/appora-ai" || x.event !== "workflow_dispatch" || x.head_branch !== "staging/appora-staging" || x.path !== ".github/workflows/customer-apk-build-staging.yml") return json({ error: "Untrusted Staging workflow" }, 403);
    const body = await req.json().catch(() => null), id = body?.job_id;
    if (typeof id !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id)) return json({ error: "Valid job_id required" }, 400);
    const url = Deno.env.get("SUPABASE_URL"), key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !key) return json({ error: "Server configuration unavailable" }, 500);
    const db = createClient(url, key, { auth: { persistSession: false } });
    const { data: job, error } = await db.from("apk_build_jobs").select("id,status,github_run_id").eq("id", id).maybeSingle();
    if (error) return json({ error: "Unable to validate build job" }, 500);
    if (!job ||
        !["queued", "building"].includes(job.status) ||
        (job.status === "building" && job.github_run_id !== Number(runId)) ||
        (job.status === "queued" && job.github_run_id !== null)) {
      return json({ status: "unchanged", job_id: id });
    }
    const { data: result, error: refundError } = await db.rpc("fail_customer_apk_build_job", { p_job_id: id, p_error_code: "github_workflow_failed" });
    if (refundError) return json({ error: "Unable to fail job and refund Credits" }, 500);
    if (result?.ok !== true) return json({ error: "Failure/refund was not confirmed", reason: result?.reason ?? "unknown" }, 409);
    return json({ status: result.status, job_id: id, refunded: result.refunded === true });
  } catch (_e) { return json({ error: "Unexpected server error" }, 500); }
});

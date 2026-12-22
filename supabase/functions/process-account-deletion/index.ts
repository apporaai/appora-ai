import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" } });

function safeEqual(a: string, b: string): boolean {
  const aa = new TextEncoder().encode(a), bb = new TextEncoder().encode(b);
  if (aa.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < aa.length; i++) diff |= aa[i] ^ bb[i];
  return diff === 0;
}

async function removeUserPrefix(admin: any, userId: string, heartbeat: () => Promise<void>) {
  const bucket = admin.storage.from("customer-apps");
  const files: string[] = [];
  const MAX_OBJECTS = 10000;
  async function walk(folder: string): Promise<void> {
    for (let offset = 0; ; offset += 100) {
      const { data, error } = await bucket.list(folder, { limit: 100, offset, sortBy: { column: "name", order: "asc" } });
      if (error) throw new Error("storage_list_failed");
      const entries = data || [];
      await heartbeat();
      for (const entry of entries) {
        const name = entry.name;
        if (!name || name === "." || name === ".." || name.includes("/")) throw new Error("storage_path_invalid");
        const fullPath = folder ? folder + "/" + name : name;
        // Storage folder entries have no object id; files have an id.
        if (entry.id == null) {
          await walk(fullPath);
        } else {
          files.push(fullPath);
          if (files.length > MAX_OBJECTS) throw new Error("storage_object_limit_exceeded");
        }
      }
      if (entries.length < 100) break;
    }
  }

  await walk(userId);
  for (let i = 0; i < files.length; i += 100) {
    const { error } = await bucket.remove(files.slice(i, i + 100));
    if (error) throw new Error("storage_remove_failed");
    await heartbeat();
  }
  return files.length;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const expected = Deno.env.get("APPORA_ACCOUNT_DELETION_WORKER_SECRET") || "";
    const supplied = req.headers.get("x-appora-deletion-worker-secret") || "";
    if (!expected || !safeEqual(expected, supplied)) return json({ error: "Not authorized" }, 401);

    const body = await req.json().catch(() => ({}));
    const requestId = body?.request_id;
    if (requestId !== undefined && (typeof requestId !== "string" || !UUID.test(requestId))) {
      return json({ error: "Valid request_id required when processing a single request" }, 400);
    }

    const url = Deno.env.get("SUPABASE_URL") || "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    if (!url || !service) return json({ error: "Worker configuration unavailable" }, 503);
    const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });

    const { error: tombstoneCleanupError } = await admin.rpc("appora_cleanup_expired_account_deletion_tombstones");
    if (tombstoneCleanupError) {
      // This maintenance step is non-blocking; active tombstones remain in force.
      console.error("Expired account-deletion tombstone cleanup skipped", tombstoneCleanupError.message);
    }

    // Empty-body invocation is the scheduled queue mode. It discovers a small,
    // bounded batch and calls the same endpoint once per request. Every child call
    // is independently authenticated and the DB claim RPC prevents double work.
    if (requestId === undefined) {
      const { data: pending, error: pendingError } = await admin.rpc(
        "appora_list_pending_account_deletion_requests",
        { p_limit: 5 },
      );
      if (pendingError || !Array.isArray(pending)) {
        return json({ error: "Unable to list pending deletion requests" }, 503);
      }
      const results = [];
      for (const item of pending) {
        const id = item?.request_id;
        if (typeof id !== "string" || !UUID.test(id)) continue;
        const response = await fetch(url.replace(/\/+$/, "") + "/functions/v1/process-account-deletion", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-appora-deletion-worker-secret": expected,
          },
          body: JSON.stringify({ request_id: id }),
        });
        const result = await response.json().catch(() => ({ error: "Invalid worker response" }));
        results.push({ status: response.status, result });
      }
      return json({ ok: true, processed: results.length, results });
    }
    const { data: claim, error: claimError } = await admin.rpc("appora_claim_account_deletion_request", { p_request_id: requestId, p_worker_token: workerToken });
    if (claimError) return json({ error: "Unable to claim deletion request" }, 503);
    if (!claim?.ok) return json({ error: claim?.reason === "already_processing" ? "Deletion is already being processed" : "Deletion request not found" }, claim?.reason === "already_processing" ? 409 : 404);
    const userId = String(claim.user_id || "");
    const workerToken = String(claim.worker_token || "");
    if (!UUID.test(workerToken)) return json({ error: "Invalid deletion worker lease" }, 500);
    if (!UUID.test(userId)) return json({ error: "Invalid deletion request state" }, 500);

    const heartbeat = async () => {
      const { data, error } = await admin.rpc("appora_touch_account_deletion_request", { p_request_id: requestId });
      if (error || data !== true) throw new Error("deletion_lease_lost");
    };

    // Do not delete while any asynchronous worker may still be using this account.
    const checks = await Promise.all([
      admin.from("ai_generation_jobs").select("id", { count: "exact", head: true }).eq("user_id", userId).not("status", "in", "(succeeded,failed)"),
      admin.from("ai_edit_jobs").select("id", { count: "exact", head: true }).eq("user_id", userId).not("status", "in", "(succeeded,failed)"),
      admin.from("apk_build_jobs").select("id", { count: "exact", head: true }).eq("user_id", userId).not("status", "in", "(completed,failed)"),
      admin.from("payment_orders").select("id", { count: "exact", head: true }).eq("user_id", userId),
    ]);
    if (checks.some(x => x.error)) {
      await admin.rpc("appora_update_account_deletion_request", { p_request_id: requestId, p_status: "processing", p_error_code: "preflight_check_failed", p_worker_token: workerToken });
      return json({ error: "Unable to verify deletion prerequisites; request remains safely locked for retry" }, 503);
    }
    const activeJobs = (checks[0].count || 0) + (checks[1].count || 0) + (checks[2].count || 0);
    const paymentOrders = checks[3].count || 0;
    if (activeJobs > 0 || paymentOrders > 0) {
      const reason = activeJobs > 0 ? "active_jobs_pending" : "payment_retention_review_required";
      await admin.rpc("appora_update_account_deletion_request", { p_request_id: requestId, p_status: "failed", p_error_code: reason, p_worker_token: workerToken });
      return json({
        ok: false,
        status: "blocked",
        reason,
        message: activeJobs > 0
          ? "An AI/APK job is still active. The request has been paused; submit it again after the job finishes."
          : "Payment history needs an approved retention/anonymization policy before this account can be deleted.",
      }, 409);
    }

    // Storage cleanup is idempotent. If it fails part-way, the request remains processing
    // and a retry removes the remaining objects before touching database rows.
    await heartbeat();
    const removedObjects = await removeUserPrefix(admin, userId, heartbeat);
    await heartbeat();

    const { data: cleanup, error: cleanupError } = await admin.rpc("appora_cleanup_account_deletion_data", { p_user_id: userId });
    if (cleanupError || cleanup?.ok !== true) {
      await admin.rpc("appora_update_account_deletion_request", { p_request_id: requestId, p_status: "processing", p_error_code: "database_cleanup_failed", p_worker_token: workerToken });
      return json({ error: "Database cleanup could not be confirmed; request remains safely locked for retry" }, 503);
    }

    // Keep a short-lived tombstone until all existing Auth sessions expire.
    // Storage RLS and database write guards consult it after the Auth row is gone.
    const { data: tombstone, error: tombstoneError } = await admin.rpc("appora_mark_account_deletion_tombstone", { p_user_id: userId });
    if (tombstoneError || tombstone?.ok !== true) {
      await admin.rpc("appora_update_account_deletion_request", { p_request_id: requestId, p_status: "processing", p_error_code: "session_tombstone_failed", p_worker_token: workerToken });
      return json({ error: "Could not secure session revocation; Auth deletion was not attempted" }, 503);
    }

    // Auth deletion is deliberately last. Supabase documents that this operation requires service_role.
    const { error: authDeleteError } = await admin.auth.admin.deleteUser(userId);
    if (authDeleteError) {
      await admin.rpc("appora_update_account_deletion_request", { p_request_id: requestId, p_status: "processing", p_error_code: "auth_deletion_failed", p_worker_token: workerToken });
      return json({ error: "Cloud data was cleaned, but Auth deletion could not be confirmed. Retry this request." }, 503);
    }

    return json({ ok: true, status: "completed", removed_storage_objects: removedObjects });
  } catch (error) {
    // Never log user IDs, tokens, object names, or provider payloads.
    const code = error instanceof Error ? error.message : "unexpected_error";
    return json({ error: "Account deletion processor stopped safely", code }, 503);
  }
});

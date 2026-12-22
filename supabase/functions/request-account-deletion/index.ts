import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const authorization = req.headers.get("Authorization") || "";
    if (!authorization.startsWith("Bearer ")) return json({ error: "Authentication required" }, 401);

    const url = Deno.env.get("SUPABASE_URL") || "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") || Deno.env.get("SUPABASE_PUBLISHABLE_KEY") || "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    if (!url || !anon || !service) return json({ error: "Server configuration unavailable" }, 503);

    const userClient = createClient(url, anon, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: authData, error: authError } = await userClient.auth.getUser(authorization.slice(7));
    if (authError || !authData.user) return json({ error: "Invalid session" }, 401);

    // Ignore all client-supplied user identifiers. The authenticated session is authoritative.
    const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data, error } = await admin.rpc("appora_request_account_deletion", {
      p_user_id: authData.user.id,
    });
    if (error || !data?.ok) {
      console.error("Account deletion request could not be recorded", String(error?.code || "request_failed"));
      return json({ error: "Unable to start account deletion request" }, 503);
    }

    // This only records the request and activates write guards. Cleanup/Auth deletion is a separate,
    // retriable server-side processor and must not be represented as completed here.
    return json({
      ok: true,
      request_id: data.request_id,
      status: data.status,
      message: "Deletion request recorded. Account cleanup has not yet completed.",
    }, 202);
  } catch (_error) {
    return json({ error: "Unexpected server error" }, 500);
  }
});

import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

function adminKey() {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (keys) return JSON.parse(keys).default;
  throw new Error("Supabase server key is not configured");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const userClient = createClient(supabaseUrl, anonKey, { global: { headers: { Authorization: authHeader } } });
    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData.user) return json({ error: "Invalid or expired login" }, 401);

    const body = await req.json();
    const appId = String(body.app_id ?? "");
    const appFormat = String(body.app_format ?? "");
    const htmlContent = String(body.html_content ?? "");
    if (!appId || !["html", "apk"].includes(appFormat) || htmlContent.length < 100) {
      return json({ error: "App, edit format and updated HTML are required" }, 400);
    }

    const service = createClient(supabaseUrl, adminKey(), { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: deleting, error: deletionCheckError } = await service.rpc("appora_is_account_deletion_pending", { p_user_id: userData.user.id });
    if (deletionCheckError) return json({ error: "Unable to verify account status" }, 503);
    if (deleting === true) return json({ error: "Account deletion is in progress." }, 409);
    const { data, error } = await service.rpc("complete_app_edit", {
      p_user_id: userData.user.id,
      p_app_id: appId,
      p_app_format: appFormat,
      p_html_content: htmlContent,
    });
    if (error) {
      const message = error.message || "";
      if (message.includes("no_unused_edit_entitlement")) {
        return json({ error: "Is format ke liye unused paid edit available nahi hai. Billing & Credits se edit pack khareedein." }, 403);
      }
      if (message.includes("app_not_owned_by_customer")) return json({ error: "App not found for this account" }, 404);
      console.error("complete-app-edit failed", message);
      return json({ error: "Paid edit could not be saved" }, 500);
    }
    return json({ ok: true, result: data });
  } catch (error) {
    console.error("complete-app-edit error", error);
    return json({ error: "Unable to complete paid app edit" }, 500);
  }
});
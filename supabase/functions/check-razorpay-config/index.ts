import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data, error } = await userClient.auth.getUser();
    if (error || !data.user) return json({ error: "Invalid or expired login" }, 401);

    const mode = (Deno.env.get("RAZORPAY_MODE") ?? "test").toLowerCase();
    const testKeyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
    const testKeySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
    const liveKeyId = Deno.env.get("RAZORPAY_LIVE_KEY_ID") ?? "";
    const liveKeySecret = Deno.env.get("RAZORPAY_LIVE_KEY_SECRET") ?? "";
    const testConfigured = testKeyId.startsWith("rzp_test_") && Boolean(testKeySecret);
    const liveConfigured = liveKeyId.startsWith("rzp_live_") && Boolean(liveKeySecret);
    const configured = mode === "test" ? testConfigured : mode === "live" ? liveConfigured : false;

    // Never return key IDs, secrets, or secret-derived values.
    return json({
      mode: mode === "test" || mode === "live" ? mode : "invalid",
      configured,
      test_credentials_configured: testConfigured,
      live_credentials_configured: liveConfigured,
      webhook_secret_configured: Boolean(mode === "live"
        ? Deno.env.get("RAZORPAY_LIVE_WEBHOOK_SECRET")
        : (Deno.env.get("RAZORPAY_TEST_WEBHOOK_SECRET") ?? Deno.env.get("RAZORPAY_WEBHOOK_SECRET"))),
      message: !configured
        ? "Credentials are missing or do not match the selected Razorpay mode."
        : mode === "test"
          ? "Razorpay Test Mode credentials are configured."
          : "Razorpay Live Mode credentials are configured; live transactions can be initiated.",
    });
  } catch (_error) {
    return json({ error: "Unable to check Razorpay configuration" }, 500);
  }
});

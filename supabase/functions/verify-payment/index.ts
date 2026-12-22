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
function hex(bytes: ArrayBuffer) {
  return Array.from(new Uint8Array(bytes)).map((b) => b.toString(16).padStart(2, "0")).join("");
}
async function hmac(secret: string, message: string) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return hex(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(message)));
}
function safeEqual(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
async function fulfill(service: ReturnType<typeof createClient>, order: any) {
  if (!order.fulfillment_enabled) return { eligible: false, status: "legacy_order_not_eligible" };
  const { data, error } = await service.rpc("fulfill_payment_order", { p_order_id: order.id });
  if (error) {
    console.error("Payment fulfillment pending", error.message);
    return { pending: true };
  }
  return data;
}

function razorpayConfig() {
  const mode = (Deno.env.get("RAZORPAY_MODE") ?? "test").toLowerCase();
  if (mode === "test") {
    const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
    if (!keyId.startsWith("rzp_test_") || !keySecret) throw new Error("Test Mode Razorpay credentials are not configured");
    return { mode, keyId, keySecret };
  }
  if (mode === "live") {
    const keyId = Deno.env.get("RAZORPAY_LIVE_KEY_ID") ?? "";
    const keySecret = Deno.env.get("RAZORPAY_LIVE_KEY_SECRET") ?? "";
    if (!keyId.startsWith("rzp_live_") || !keySecret) throw new Error("Live Mode Razorpay credentials are not configured");
    return { mode, keyId, keySecret };
  }
  throw new Error("RAZORPAY_MODE must be test or live");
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
    const userId = userData.user.id;

    const body = await req.json();
    const orderId = String(body.razorpay_order_id ?? "");
    const paymentId = String(body.razorpay_payment_id ?? "");
    const signature = String(body.razorpay_signature ?? "");
    if (!orderId || !paymentId || !/^[a-f0-9]{64}$/i.test(signature)) return json({ error: "Missing or invalid payment details" }, 400);

    const service = createClient(supabaseUrl, adminKey(), { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: order, error: orderError } = await service.from("payment_orders")
      .select("id,user_id,amount_paise,currency,status,razorpay_order_id,razorpay_payment_id,fulfillment_enabled,fulfillment_status")
      .eq("razorpay_order_id", orderId).eq("user_id", userId).maybeSingle();
    if (orderError || !order) return json({ error: "Order not found for this account" }, 404);

    if (order.status === "paid") {
      if (order.razorpay_payment_id !== paymentId) return json({ error: "Order is already linked to a different payment" }, 409);
      const fulfillment = await fulfill(service, order);
      return json({ verified: true, already_verified: true, status: "paid", fulfillment });
    }
    if (order.status !== "created") return json({ error: "Order is not in a verifiable state" }, 409);

    let razorpay;
    try { razorpay = razorpayConfig(); }
    catch (configError) {
      console.error("Razorpay configuration error", configError instanceof Error ? configError.message : "unknown");
      return json({ error: "Razorpay credentials are not configured for the selected payment mode" }, 503);
    }
    const { keyId, keySecret } = razorpay;

    const expected = await hmac(keySecret, `${order.razorpay_order_id}|${paymentId}`);
    if (!safeEqual(expected.toLowerCase(), signature.toLowerCase())) return json({ error: "Payment signature verification failed" }, 400);

    const basic = btoa(`${keyId}:${keySecret}`);
    const paymentResponse = await fetch(`https://api.razorpay.com/v1/payments/${encodeURIComponent(paymentId)}`, {
      headers: { "Authorization": `Basic ${basic}` },
    });
    const payment = await paymentResponse.json();
    if (!paymentResponse.ok || payment.order_id !== order.razorpay_order_id ||
        payment.amount !== order.amount_paise || payment.currency !== order.currency ||
        payment.status !== "captured" || payment.captured !== true) {
      return json({ error: "Payment is not confirmed as captured for this order" }, 409);
    }

    const now = new Date().toISOString();
    const { data: updated, error: updateError } = await service.from("payment_orders").update({
      status: "paid", razorpay_payment_id: paymentId, signature_verified: true,
      payment_captured: true, paid_at: now, updated_at: now,
    }).eq("id", order.id).eq("user_id", userId).eq("status", "created")
      .select("id,user_id,amount_paise,currency,status,razorpay_order_id,razorpay_payment_id,fulfillment_enabled,fulfillment_status")
      .maybeSingle();

    if (updateError) {
      console.error("Payment status update failed", updateError.message);
      return json({ error: "Payment verified but order status could not be saved; contact support" }, 500);
    }
    if (!updated) {
      const { data: current } = await service.from("payment_orders")
        .select("id,status,razorpay_payment_id,fulfillment_enabled,fulfillment_status")
        .eq("id", order.id).maybeSingle();
      if (!current || current.status !== "paid" || current.razorpay_payment_id !== paymentId) {
        return json({ error: "Payment was verified but order update needs reconciliation" }, 409);
      }
      const fulfillment = await fulfill(service, current);
      return json({ verified: true, already_verified: true, status: "paid", fulfillment });
    }

    const fulfillment = await fulfill(service, updated);
    return json({ verified: true, status: "paid", fulfillment }, fulfillment?.pending ? 202 : 200);
  } catch (error) {
    console.error("verify-payment error", error);
    return json({ error: "Unable to verify payment" }, 500);
  }
});
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-appora-timestamp, x-appora-nonce, x-appora-signature",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

function hexToBytes(hex: string): Uint8Array | null {
  if (!/^[0-9a-f]{64}$/i.test(hex)) return null;
  const out = new Uint8Array(32);
  for (let i = 0; i < 32; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const secret = Deno.env.get("APPORA_INTERNAL_BILLING_SECRET");
    if (!secret) return json({ configured: false, authenticated: false, reason: "AI billing secret is not configured." }, 503);

    const authHeader = req.headers.get("Authorization") || "";
    const token = authHeader.replace(/^Bearer\s+/i, "");
    if (!token || token === authHeader) return json({ error: "User authentication required." }, 401);

    const publishableKeys = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
    const publishableKey = publishableKeys
      ? JSON.parse(publishableKeys).default
      : Deno.env.get("SUPABASE_ANON_KEY");
    if (!publishableKey) return json({ error: "Supabase publishable key unavailable." }, 500);

    const authClient = createClient(Deno.env.get("SUPABASE_URL")!, publishableKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: userData, error: authError } = await authClient.auth.getUser(token);
    if (authError || !userData.user) return json({ error: "Invalid user session." }, 401);

    const body = await req.json();
    if (body?.action !== "health" || String(body?.user_id || "") !== userData.user.id) {
      return json({ error: "Invalid health-check request." }, 400);
    }

    const timestamp = req.headers.get("X-Appora-Timestamp") || "";
    const nonce = req.headers.get("X-Appora-Nonce") || "";
    const signature = hexToBytes(req.headers.get("X-Appora-Signature") || "");
    const parsedTimestamp = Number(timestamp);
    const now = Math.floor(Date.now() / 1000);
    if (!Number.isSafeInteger(parsedTimestamp) || Math.abs(now - parsedTimestamp) > 300 ||
        !/^[a-f0-9]{32}$/i.test(nonce) || !signature) {
      return json({ error: "Invalid or expired signed request." }, 401);
    }

    const key = await crypto.subtle.importKey(
      "raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["verify"]
    );
    const message = new TextEncoder().encode(`${timestamp}.${nonce}.${userData.user.id}`);
    const valid = await crypto.subtle.verify("HMAC", key, signature, message);
    if (!valid) return json({ configured: false, authenticated: false, reason: "The private billing secrets do not match." }, 401);

    return json({ configured: true, authenticated: true });
  } catch (_error) {
    return json({ error: "Internal health-check error." }, 500);
  }
});

// Supabase Edge Function: send-push
// Sends every new row of public.notifications to the user's phones through
// Firebase Cloud Messaging (HTTP v1). Called by a Database Webhook on
// INSERT into public.notifications.
//
// Secrets (supabase secrets set ...):
//   FIREBASE_SERVICE_ACCOUNT=<the whole service-account JSON from Firebase>
//   PUSH_WEBHOOK_SECRET=<long random string, same value as in the webhook header>
// Deploy WITHOUT jwt (called by a DB webhook, protected by the secret header):
//   supabase functions deploy send-push --no-verify-jwt
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

type ServiceAccount = { client_email: string; private_key: string; project_id: string };

let cachedToken: { value: string; expires: number } | null = null;

const b64url = (data: ArrayBuffer | string) => {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

// OAuth access token for FCM, signed with the service account's private key.
async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expires - 60 > now) return cachedToken.value;

  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claim}`));
  const jwt = `${header}.${claim}.${b64url(sig)}`;

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: jwt }),
  });
  if (!res.ok) throw new Error(`oauth ${res.status}`);
  const json = await res.json();
  cachedToken = { value: json.access_token, expires: now + (json.expires_in ?? 3600) };
  return cachedToken.value;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });

  const secret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (!secret || req.headers.get("x-webhook-secret") !== secret) {
    return new Response("Unauthorized", { status: 401 });
  }
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const saRaw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!url || !key || !saRaw) return new Response("Not configured", { status: 500 });

  let sa: ServiceAccount;
  try {
    sa = JSON.parse(saRaw);
  } catch {
    return new Response("Bad FIREBASE_SERVICE_ACCOUNT", { status: 500 });
  }

  const payload = await req.json().catch(() => null);
  const row = payload?.record;
  if (payload?.type !== "INSERT" || !row?.user_id) return Response.json({ sent: 0 });

  const db = createClient(url, key);
  const { data: tokens } = await db.from("device_tokens").select("token").eq("user_id", row.user_id);
  if (!tokens || tokens.length === 0) return Response.json({ sent: 0 });

  const title = String(row.title ?? "Tez Rider").slice(0, 120);
  const body = String(row.message ?? "").slice(0, 400);
  const data: Record<string, string> = { type: String(row.type ?? "system") };
  if (row.related_order_id != null) data.order_id = String(row.related_order_id);
  if (row.related_errand_id != null) data.errand_id = String(row.related_errand_id);

  const bearer = await accessToken(sa);
  let sent = 0;
  const dead: string[] = [];
  for (const { token } of tokens) {
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${bearer}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body },
          data,
          android: { priority: "high", notification: { sound: "default" } },
          apns: { payload: { aps: { sound: "default" } } },
        },
      }),
    });
    if (res.ok) {
      sent++;
    } else if (res.status === 404 || res.status === 400) {
      // UNREGISTERED / INVALID_ARGUMENT: the app was removed or the token is stale.
      const err = await res.text();
      if (err.includes("UNREGISTERED") || err.includes("registration token")) dead.push(token);
    }
  }
  if (dead.length > 0) await db.from("device_tokens").delete().in("token", dead);

  return Response.json({ sent, removed: dead.length });
});

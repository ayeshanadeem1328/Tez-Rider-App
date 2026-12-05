// Supabase Edge Function: verify-document
// Checks a rider's uploaded document photo BEFORE it is saved:
//   * is it really the expected document (vehicle registration / driving licence)?
//   * is it readable (not blurry, dark or cropped)?
//   * what number is printed on it (number plate / licence number)?
// The app compares that number with what the rider typed. This is a first
// filter only — an admin still reviews and approves every document.
//
// Uses the same Groq key as tezrider-ai, with a vision model. The image is
// sent to Groq for this check only and is not stored by this function.
//
// Deploy:   supabase functions deploy verify-document
// Secrets:  GROQ_API_KEY (already set for tezrider-ai)
//           DOC_VISION_MODEL (optional; default below — any Groq vision model)
// (verify_jwt stays ON: only signed-in users can call it.)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const DEFAULT_MODEL = "meta-llama/llama-4-scout-17b-16e-instruct";
const MAX_IMAGE_B64 = 4_000_000; // Groq's base64 image limit is ~4 MB
const PER_MINUTE_LIMIT = 10;

const TYPES: Record<string, string> = {
  vehicle_registration:
    "a Pakistani vehicle registration document (registration book / smart card issued by an Excise & Taxation department, showing registration number, chassis number, engine number, owner, make/model)",
  driving_licence:
    "a driving licence card (Pakistani or international) showing licence number, holder name, photo, validity / expiry dates and vehicle categories",
};

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json(405, { error: "METHOD_NOT_ALLOWED" });

  const groqKey = Deno.env.get("GROQ_API_KEY");
  const supaUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const model = Deno.env.get("DOC_VISION_MODEL") || DEFAULT_MODEL;
  if (!groqKey || !supaUrl || !anonKey || !serviceKey) return json(500, { error: "NOT_CONFIGURED" });

  // 1. Authenticate the caller.
  const userClient = createClient(supaUrl, anonKey, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });
  const { data: userData, error: userErr } = await userClient.auth.getUser();
  if (userErr || !userData?.user) return json(401, { error: "UNAUTHENTICATED" });

  // 2. Validate input.
  let payload: any;
  try { payload = await req.json(); } catch { return json(400, { error: "BAD_JSON" }); }
  const type = String(payload?.type ?? "");
  const image = String(payload?.image ?? "");
  const mime = ["image/jpeg", "image/png", "image/webp"].includes(payload?.mime) ? payload.mime : "image/jpeg";
  if (!TYPES[type]) return json(400, { error: "BAD_TYPE" });
  if (!image || image.length > MAX_IMAGE_B64) return json(413, { error: "IMAGE_TOO_LARGE" });

  // 3. Rate limit (shared quota function used by tezrider-ai). If that SQL
  // function is not installed the check still runs (callers are signed in).
  const admin = createClient(supaUrl, serviceKey);
  const { data: allowed, error: rlErr } = await admin.rpc("consume_ai_quota", {
    p_user_key: `doc:${userData.user.id}`,
    p_limit: PER_MINUTE_LIMIT,
  });
  if (rlErr) console.error("rate limit unavailable", rlErr.message);
  else if (allowed !== true) return json(429, { error: "RATE_LIMITED" });

  const instructions =
    `You check identity documents for a delivery app. Decide whether the photo is ${TYPES[type]}.\n` +
    `Screenshots of spreadsheets, apps, websites, selfies, random objects, other documents ` +
    `(CNIC, bills, receipts) or drawings are NOT the document.\n` +
    `Reply ONLY with JSON: {"is_document": boolean, "readable": boolean, "number": string|null, ` +
    `"expiry": "YYYY-MM-DD"|null, "reason": string}.\n` +
    `"readable" is false if it is too blurry, dark, cropped or covered to read.\n` +
    (type === "vehicle_registration"
      ? `"number" = the vehicle registration / number plate (e.g. "LEA-1234"), else null.\n`
      : `"number" = the driving licence number, else null. "expiry" = the licence expiry date if printed.\n`) +
    `"reason" = one short English sentence for the rider when is_document or readable is false.`;

  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 40_000);
  try {
    const res = await fetch("https://api.groq.com/openai/v1/chat/completions", {
      method: "POST",
      signal: ctrl.signal,
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${groqKey}` },
      body: JSON.stringify({
        model,
        temperature: 0,
        max_tokens: 300,
        response_format: { type: "json_object" },
        messages: [{
          role: "user",
          content: [
            { type: "text", text: instructions },
            { type: "image_url", image_url: { url: `data:${mime};base64,${image}` } },
          ],
        }],
      }),
    });
    if (!res.ok) {
      console.error("groq status", res.status);
      return json(502, { error: "UPSTREAM_ERROR" });
    }
    const data = await res.json();
    let out: any;
    try { out = JSON.parse(data?.choices?.[0]?.message?.content ?? ""); } catch { return json(502, { error: "BAD_REPLY" }); }
    const clean = (v: unknown) => (typeof v === "string" && v.trim() && v.trim().toLowerCase() !== "null" ? v.trim() : null);
    return json(200, {
      is_document: out?.is_document === true,
      readable: out?.readable !== false,
      number: clean(out?.number),
      expiry: clean(out?.expiry),
      reason: clean(out?.reason),
    });
  } catch (e) {
    console.error("groq exception", (e as Error).name);
    return json(504, { error: "UPSTREAM_TIMEOUT" });
  } finally {
    clearTimeout(timer);
  }
});

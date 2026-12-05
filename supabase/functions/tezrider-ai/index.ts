// Supabase Edge Function: tezrider-ai
// Server-side proxy for Groq. The key lives ONLY in the function secret
// GROQ_API_KEY — it is never sent to, or readable by, the app.
//
// Deploy:   supabase functions deploy tezrider-ai
// Secret:   supabase secrets set GROQ_API_KEY=<new rotated key>
// (verify_jwt stays ON: only signed-in users can call it.)
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const MODEL = "openai/gpt-oss-120b";       // fixed server-side; client cannot pick a model
const MAX_MESSAGES = 40;
const MAX_TOTAL_CHARS = 40_000;
const PER_MINUTE_LIMIT = 20;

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
  if (!groqKey || !supaUrl || !anonKey || !serviceKey) {
    return json(500, { error: "NOT_CONFIGURED" });
  }

  // 1. Authenticate the caller from their own JWT.
  const authHeader = req.headers.get("Authorization") ?? "";
  const userClient = createClient(supaUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userErr } = await userClient.auth.getUser();
  if (userErr || !userData?.user) return json(401, { error: "UNAUTHENTICATED" });
  const userId = userData.user.id;

  // 2. Validate the request (whitelist roles, cap sizes).
  let payload: any;
  try { payload = await req.json(); } catch { return json(400, { error: "BAD_JSON" }); }
  const msgs = payload?.messages;
  if (!Array.isArray(msgs) || msgs.length === 0 || msgs.length > MAX_MESSAGES) {
    return json(400, { error: "BAD_MESSAGES" });
  }
  let total = 0;
  const clean: { role: string; content: string }[] = [];
  for (const m of msgs) {
    if (!m || !["system", "user", "assistant"].includes(m.role) || typeof m.content !== "string") {
      return json(400, { error: "BAD_MESSAGES" });
    }
    total += m.content.length;
    clean.push({ role: m.role, content: m.content });
  }
  if (total > MAX_TOTAL_CHARS) return json(413, { error: "TOO_LARGE" });

  // 3. Per-user rate limit (SQL function only executable by service_role).
  const admin = createClient(supaUrl, serviceKey);
  const { data: allowed, error: rlErr } = await admin.rpc("consume_ai_quota", {
    p_user_key: userId,
    p_limit: PER_MINUTE_LIMIT,
  });
  if (rlErr) return json(500, { error: "RATE_LIMIT_CHECK_FAILED" });
  if (allowed !== true) return json(429, { error: "RATE_LIMITED" });

  // 4. Call Groq with a timeout; never forward upstream error bodies.
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 45_000);
  try {
    const res = await fetch("https://api.groq.com/openai/v1/chat/completions", {
      method: "POST",
      signal: ctrl.signal,
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${groqKey}` },
      body: JSON.stringify({
        model: MODEL,
        temperature: 0.6,
        reasoning_effort: "low", // gpt-oss reasoning model: low effort = much faster replies
        max_tokens: 1024,
        response_format: { type: "json_object" },
        messages: clean,
      }),
    });
    if (!res.ok) {
      console.error("groq status", res.status);
      return json(502, { error: "UPSTREAM_ERROR" });
    }
    const data = await res.json();
    const content = data?.choices?.[0]?.message?.content;
    if (typeof content !== "string" || !content.trim()) return json(502, { error: "EMPTY_REPLY" });
    return json(200, { content });
  } catch (e) {
    console.error("groq exception", (e as Error).name);
    return json(504, { error: "UPSTREAM_TIMEOUT" });
  } finally {
    clearTimeout(timer);
  }
});
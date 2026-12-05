// Supabase Edge Function: send-emails
// Sends queued rows of public.email_outbox through Gmail SMTP.
// The Gmail App Password lives ONLY in function secrets (never in the app).
//
// Secrets (supabase secrets set ...):
//   GMAIL_USER=yourname@gmail.com
//   GMAIL_APP_PASSWORD=<16-char Google App Password, no spaces>
//   EMAIL_WEBHOOK_SECRET=<long random string, same value as in the DB webhook header>
// Deploy WITHOUT jwt (called by a DB webhook, protected by the secret header):
//   supabase functions deploy send-emails --no-verify-jwt
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import { SMTPClient } from "https://deno.land/x/denomailer@1.6.0/mod.ts";

const MAX_ATTEMPTS = 5;
const BATCH = 20;
const DAILY_LIMIT = Number(Deno.env.get("EMAIL_DAILY_LIMIT") ?? "450"); // Gmail ~500/day

const esc = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

function html(subject: string, text: string): string {
  const body = esc(text).replace(/\n/g, "<br>");
  return `<!doctype html><html><body style="margin:0;background:#f4f1ea;font-family:Arial,Helvetica,sans-serif">
<table width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:24px">
<table width="520" cellpadding="0" cellspacing="0" style="max-width:520px;background:#fff;border-radius:16px;overflow:hidden">
<tr><td style="background:#1b5e20;color:#fff;padding:18px 24px;font-size:20px;font-weight:bold">TezRider</td></tr>
<tr><td style="padding:24px;color:#222;font-size:15px;line-height:1.6">
<h2 style="margin:0 0 12px;font-size:18px;color:#1b5e20">${esc(subject)}</h2>${body}</td></tr>
<tr><td style="padding:14px 24px;background:#fafafa;color:#888;font-size:12px">
This is an automated message from TezRider. Please do not reply.</td></tr>
</table></td></tr></table></body></html>`;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });

  const secret = Deno.env.get("EMAIL_WEBHOOK_SECRET");
  if (!secret || req.headers.get("x-webhook-secret") !== secret) {
    return new Response("Unauthorized", { status: 401 });
  }
  const user = Deno.env.get("GMAIL_USER");
  const pass = Deno.env.get("GMAIL_APP_PASSWORD");
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!user || !pass || !url || !key) return new Response("Not configured", { status: 500 });

  const db = createClient(url, key);
  const now = Date.now();

  // Respect the Gmail daily cap.
  const since = new Date(now - 24 * 3600 * 1000).toISOString();
  const { count: sentToday } = await db.from("email_outbox")
    .select("id", { count: "exact", head: true }).eq("status", "sent").gte("sent_at", since);
  const room = DAILY_LIMIT - (sentToday ?? 0);
  if (room <= 0) return Response.json({ sent: 0, note: "daily limit reached" });

  // Candidates: pending, or 'sending' rows abandoned for > 5 minutes (crashed run).
  const stale = new Date(now - 5 * 60 * 1000).toISOString();
  const { data: cand, error: cErr } = await db.from("email_outbox")
    .select("id")
    .lt("attempts", MAX_ATTEMPTS)
    .or(`status.eq.pending,and(status.eq.sending,claimed_at.lt.${stale})`)
    .order("created_at", { ascending: true })
    .limit(Math.min(BATCH, room));
  if (cErr) return new Response("db error", { status: 500 });
  if (!cand || cand.length === 0) return Response.json({ sent: 0 });

  // Atomically claim them so two parallel webhooks never send the same email.
  const { data: rows } = await db.from("email_outbox")
    .update({ status: "sending", claimed_at: new Date().toISOString() })
    .in("id", cand.map((r) => r.id))
    .or(`status.eq.pending,and(status.eq.sending,claimed_at.lt.${stale})`)
    .select("*"); // "*" also picks up body_html when the order_experience migration is installed
  if (!rows || rows.length === 0) return Response.json({ sent: 0 });

  const client = new SMTPClient({
    connection: { hostname: "smtp.gmail.com", port: 465, tls: true, auth: { username: user, password: pass } },
  });

  let sent = 0, failed = 0;
  for (const r of rows) {
    try {
      await client.send({
        from: `TezRider <${user}>`,
        to: r.to_email,
        subject: r.subject,
        content: r.body_text,
        // Server-built templates (e.g. order confirmation) are used as-is; others get the default layout.
        html: r.body_html ? r.body_html : html(r.subject, r.body_text),
      });
      await db.from("email_outbox").update({
        status: "sent",
        sent_at: new Date().toISOString(),
        last_error: null,
        // never keep an OTP in the table once it has been delivered
        body_text: r.template === "otp" ? "[redacted after sending]" : r.body_text,
      }).eq("id", r.id);
      sent++;
    } catch (e) {
      const attempts = (r.attempts ?? 0) + 1;
      await db.from("email_outbox").update({
        status: attempts >= MAX_ATTEMPTS ? "failed" : "pending",
        attempts,
        last_error: String((e as Error).message ?? e).slice(0, 300),
      }).eq("id", r.id);
      failed++;
    }
  }
  try { await client.close(); } catch (_) { /* ignore */ }
  return Response.json({ sent, failed });
});
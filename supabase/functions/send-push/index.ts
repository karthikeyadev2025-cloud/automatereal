// Sends a push for every new row in public.notifications.
// Wire it up with a Database Webhook: table notifications, event INSERT, type Supabase Edge Function.
// Secrets: FCM_SERVICE_ACCOUNT (the Firebase service account JSON, as one line),
//          WEBHOOK_SECRET (any long random string, also added as an x-webhook-secret header on the webhook).
import { createClient } from "npm:@supabase/supabase-js@2";
import { SignJWT, importPKCS8 } from "npm:jose@5";

type Row = { id: number; consultant_id: string | null; title: string; body: string; data: Record<string, unknown> };

let cached: { token: string; exp: number } | null = null;

async function accessToken(sa: { client_email: string; private_key: string }) {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp - 60 > now) return cached.token;
  const key = await importPKCS8(sa.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  const out = await res.json();
  cached = { token: out.access_token, exp: now + out.expires_in };
  return cached.token;
}

Deno.serve(async (req) => {
  // the webhook sends this header; anything else is rejected
  if (req.headers.get("x-webhook-secret") !== Deno.env.get("WEBHOOK_SECRET")) {
    return new Response("forbidden", { status: 403 });
  }
  const payload = await req.json();
  const row: Row = payload.record;
  if (!row) return new Response("no record", { status: 400 });

  const sa = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT")!);
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const token = await accessToken(sa);
  const endpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

  const data: Record<string, string> = { notification_id: String(row.id) };
  for (const [k, v] of Object.entries(row.data ?? {})) data[k] = String(v);

  const base = {
    notification: { title: row.title, body: row.body },
    data,
    android: { priority: "HIGH", notification: { channel_id: "ra_updates", icon: "ic_stat_notify", color: "#12A8B8" } },
    apns: { payload: { aps: { sound: "default", badge: 1 } } },
  };

  const send = (target: Record<string, string>) =>
    fetch(endpoint, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ message: { ...base, ...target } }),
    });

  if (!row.consultant_id) {
    await send({ topic: "all" });
  } else {
    const { data: tokens } = await db.from("device_tokens").select("token").eq("consultant_id", row.consultant_id);
    for (const t of tokens ?? []) {
      const res = await send({ token: t.token });
      if (res.status === 404 || res.status === 400) {
        const err = await res.json().catch(() => ({}));
        if (JSON.stringify(err).includes("UNREGISTERED")) await db.from("device_tokens").delete().eq("token", t.token);
      }
    }
  }

  await db.from("notifications").update({ sent_at: new Date().toISOString() }).eq("id", row.id);
  return new Response("sent");
});

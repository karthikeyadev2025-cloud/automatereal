// Consultant sign-up from the app. The mobile number is the login ID, so the account is created
// with the service role and needs no email confirmation. Deploy with --no-verify-jwt.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const digits = (v: unknown) => String(v ?? "").replace(/\D/g, "").slice(-10);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid request" }, 400);
  }

  const phone = digits(body.phone);
  const password = String(body.password ?? "");
  const fullName = String(body.full_name ?? "").trim();
  const sponsor = String(body.sponsor_code ?? "").trim();
  const email = String(body.email ?? "").trim().toLowerCase();

  if (!/^[6-9]\d{9}$/.test(phone)) return json({ error: "Enter a valid 10 digit mobile number" }, 400);
  if (password.length < 8) return json({ error: "Password must have at least 8 characters" }, 400);
  if (fullName.length < 2) return json({ error: "Enter your full name as per PAN" }, 400);
  if (!sponsor) return json({ error: "Enter your sponsor ID or sponsor mobile number" }, 400);
  if (digits(sponsor) === phone) return json({ error: "You cannot use your own mobile number as sponsor. Enter the ID or mobile of the person who invited you." }, 400);
  if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ error: "Enter a valid email or leave it empty" }, 400);

  const service = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  const { data: check } = await service.rpc("check_sponsor", { p_code: sponsor });
  if (!check?.ok) return json({ error: "Sponsor not found or not active yet. A sponsor must be an active consultant with approved KYC." }, 400);

  const { data: taken } = await service.from("consultants").select("id").eq("phone", phone).maybeSingle();
  if (taken) return json({ error: "This mobile number is already registered. Please sign in." }, 409);

  const { error } = await service.auth.admin.createUser({
    email: `${phone}@m.realautomation.in`,
    password,
    email_confirm: true,
    user_metadata: {
      full_name: fullName,
      phone,
      email: email || null,
      city: String(body.city ?? "").trim() || null,
      state: String(body.state ?? "").trim() || null,
      sponsor_code: check.code,
      leg: body.leg === "A" || body.leg === "B" ? body.leg : null,
    },
  });
  if (error) {
    const msg = error.message.includes("already") ? "This mobile number is already registered. Please sign in."
      : error.message.includes("Database error") ? "Could not create the account. Check the sponsor and mobile number."
      : error.message;
    return json({ error: msg }, 400);
  }
  return json({ ok: true, sponsor: check.name });
});

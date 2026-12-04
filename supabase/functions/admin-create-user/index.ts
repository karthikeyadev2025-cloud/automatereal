// Creates a consultant (with sponsor + leg), the company root, or a staff admin.
// Only callable by an active admin. Uses the service role so no email confirmation is needed.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  const url = Deno.env.get("SUPABASE_URL")!;
  const service = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "");
  const { data: who } = await service.auth.getUser(token);
  if (!who?.user) return json({ error: "Sign in again" }, 401);

  const { data: me } = await service.from("admins").select("role,is_active").eq("user_id", who.user.id).maybeSingle();
  if (!me?.is_active) return json({ error: "Not allowed" }, 403);

  const body = await req.json();
  const kind: "consultant" | "root" | "admin" = body.kind ?? "consultant";
  const email = String(body.email ?? "").trim().toLowerCase();
  const password = String(body.password ?? "");
  if (!email || password.length < 8) return json({ error: "Email and a password of 8+ characters are required" }, 400);

  if (kind === "admin") {
    if (me.role !== "super_admin") return json({ error: "Only a super admin can add staff" }, 403);
    const { data, error } = await service.auth.admin.createUser({
      email, password, email_confirm: true, user_metadata: { account_type: "admin", full_name: body.full_name },
    });
    if (error) return json({ error: error.message }, 400);
    const { error: e2 } = await service.from("admins").insert({
      user_id: data.user.id, full_name: body.full_name, email, role: body.role ?? "admin",
    });
    if (e2) return json({ error: e2.message }, 400);
    return json({ ok: true, user_id: data.user.id });
  }

  const meta: Record<string, unknown> = {
    full_name: body.full_name, phone: body.phone, city: body.city, state: body.state,
  };
  if (kind === "consultant") {
    meta.sponsor_code = body.sponsor_code;
    if (body.leg) meta.leg = body.leg;
  }

  const { data, error } = await service.auth.admin.createUser({
    email, password, email_confirm: true,
    user_metadata: meta,
    app_metadata: kind === "root" ? { company_root: "true" } : {},
  });
  if (error) return json({ error: error.message.includes("Database error") ? "Check sponsor code and mobile number" : error.message }, 400);

  if (body.activate) {
    await service.from("consultants").update({ status: "active", activated_at: new Date().toISOString() })
      .eq("user_id", data.user.id);
  }
  const { data: c } = await service.from("consultants").select("id,code").eq("user_id", data.user.id).single();
  await service.from("audit_log").insert({
    actor_id: who.user.id, action: `consultant.create.${kind}`, entity: "consultants", entity_id: c?.id,
  });
  return json({ ok: true, consultant: c });
});

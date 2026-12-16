// Staff actions that need the service role:
//   kind "consultant" | "root"  create a consultant login (mobile number is the login ID)
//   kind "admin"                create a staff login (super admin; a DVE admin may add DVE staff)
//   action "reset_password"     set a new password for a consultant or staff login
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const digits = (v: unknown) => String(v ?? "").replace(/\D/g, "").slice(-10);
const STAFF_ROLES = ["super_admin", "admin", "finance", "support", "dve_admin", "dve_staff"];

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  const url = Deno.env.get("SUPABASE_URL")!;
  const service = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "");
  const { data: who } = await service.auth.getUser(token);
  if (!who?.user) return json({ error: "Sign in again" }, 401);

  const { data: me } = await service.from("admins").select("role,is_active").eq("user_id", who.user.id).maybeSingle();
  if (!me?.is_active) return json({ error: "Not allowed" }, 403);
  const isDve = me.role === "dve_admin" || me.role === "dve_staff";

  const body = await req.json();
  const audit = (action: string, entity: string, id?: string) =>
    service.from("audit_log").insert({ actor_id: who.user.id, action, entity, entity_id: id ?? null });

  // ---------------------------------------------------------------- password reset
  if (body.action === "reset_password") {
    const password = String(body.password ?? "");
    if (password.length < 8) return json({ error: "Password must have at least 8 characters" }, 400);
    let userId: string | null = null;
    if (body.consultant_id) {
      if (isDve || !["super_admin", "admin", "support"].includes(me.role)) return json({ error: "Not allowed" }, 403);
      const { data: c } = await service.from("consultants").select("user_id").eq("id", body.consultant_id).maybeSingle();
      userId = c?.user_id ?? null;
    } else if (body.user_id) {
      const { data: target } = await service.from("admins").select("role").eq("user_id", body.user_id).maybeSingle();
      if (!target) return json({ error: "Login not found" }, 404);
      const ok = me.role === "super_admin" || (me.role === "dve_admin" && target.role === "dve_staff");
      if (!ok) return json({ error: "Not allowed" }, 403);
      userId = body.user_id;
    }
    if (!userId) return json({ error: "Login not found" }, 404);
    const { error } = await service.auth.admin.updateUserById(userId, { password });
    if (error) return json({ error: error.message }, 400);
    await audit("login.reset_password", body.consultant_id ? "consultants" : "admins", body.consultant_id ?? userId);
    return json({ ok: true });
  }

  const kind: "consultant" | "root" | "admin" = body.kind ?? "consultant";
  const password = String(body.password ?? "");
  if (password.length < 8) return json({ error: "A password of 8+ characters is required" }, 400);

  // ---------------------------------------------------------------- staff logins
  if (kind === "admin") {
    const role = String(body.role ?? "admin");
    if (!STAFF_ROLES.includes(role)) return json({ error: "Unknown role" }, 400);
    const allowed = me.role === "super_admin" || (me.role === "dve_admin" && role === "dve_staff");
    if (!allowed) return json({ error: me.role === "dve_admin" ? "You can add DVE staff only" : "Only a super admin can add staff" }, 403);
    const email = String(body.email ?? "").trim().toLowerCase();
    if (!email.includes("@")) return json({ error: "Enter the staff email" }, 400);
    const { data, error } = await service.auth.admin.createUser({
      email, password, email_confirm: true, user_metadata: { account_type: "admin", full_name: body.full_name },
    });
    if (error) return json({ error: error.message }, 400);
    const { error: e2 } = await service.from("admins").insert({ user_id: data.user.id, full_name: body.full_name, email, role });
    if (e2) return json({ error: e2.message }, 400);
    await audit(`staff.create.${role}`, "admins", data.user.id);
    return json({ ok: true, user_id: data.user.id });
  }

  // ---------------------------------------------------------------- consultants
  if (isDve) return json({ error: "Not allowed" }, 403);
  const phone = digits(body.phone);
  if (phone.length !== 10) return json({ error: "Enter a valid 10 digit mobile number" }, 400);

  const meta: Record<string, unknown> = {
    full_name: body.full_name, phone, city: body.city, state: body.state,
    email: String(body.email ?? "").trim().toLowerCase() || null,
  };
  if (kind === "consultant") {
    meta.sponsor_code = body.sponsor_code;
    if (body.leg) meta.leg = body.leg;
  }

  const { data, error } = await service.auth.admin.createUser({
    email: `${phone}@m.realautomation.in`, password, email_confirm: true,
    user_metadata: meta,
    app_metadata: kind === "root" ? { company_root: "true" } : {},
  });
  if (error) {
    return json({
      error: error.message.includes("already") ? "This mobile number is already registered"
        : error.message.includes("Database error") ? "Check sponsor ID and mobile number" : error.message,
    }, 400);
  }

  if (body.activate) {
    await service.from("consultants").update({ status: "active", activated_at: new Date().toISOString() })
      .eq("user_id", data.user.id);
  }
  const { data: c } = await service.from("consultants").select("id,code").eq("user_id", data.user.id).single();
  await audit(`consultant.create.${kind}`, "consultants", c?.id);
  return json({ ok: true, consultant: c });
});

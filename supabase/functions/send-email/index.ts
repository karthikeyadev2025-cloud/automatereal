// Emails quotes and tax invoices (to DVE Automation, and to the client when enabled) through Resend.
// Triggered by a Database Webhook on public.email_outbox (INSERT), or by an admin pressing "Send again".
// Secrets: RESEND_API_KEY, MAIL_FROM (e.g. "Real Automation <quotes@realautomation.in>"),
//          WEBHOOK_SECRET (same value as the x-webhook-secret header on the webhook), SITE_URL (optional).
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-webhook-secret",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const esc = (v: unknown) =>
  String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));
const inr = (n: unknown) => "₹" + Number(n ?? 0).toLocaleString("en-IN", { maximumFractionDigits: 2 });

// deno-lint-ignore no-explicit-any
type Doc = Record<string, any>;

function render(doc: Doc, link: string) {
  const isQuote = doc.type === "quote";
  const navy = "#0E2A47", teal = "#12A8B8", line = "#E3E9F0";
  const items: Doc[] = doc.items ?? [];
  let rows = "";
  let lastRoom: string | null | undefined;
  items.forEach((it, i) => {
    if (isQuote && it.room && it.room !== lastRoom) {
      rows += `<tr><td colspan="4" style="padding:10px 8px 4px;font-weight:600;color:${navy}">${esc(it.room)}</td></tr>`;
      lastRoom = it.room;
    }
    rows += `<tr style="background:${i % 2 ? "#fff" : "#F6F9FB"}">
      <td style="padding:7px 8px;border-bottom:1px solid ${line}">${esc(it.name)}<div style="color:#66768A;font-size:12px">${esc(it.sku)}</div></td>
      <td style="padding:7px 8px;border-bottom:1px solid ${line};text-align:center">${esc(it.qty)}</td>
      <td style="padding:7px 8px;border-bottom:1px solid ${line};text-align:right">${inr(it.unit_price)}</td>
      <td style="padding:7px 8px;border-bottom:1px solid ${line};text-align:right">${inr(it.line_total)}</td></tr>`;
  });

  const party = isQuote
    ? { name: doc.client_name, phone: doc.client_phone, email: doc.client_email,
        address: [doc.billing_address, doc.city, doc.state, doc.pincode].filter(Boolean).join(", "), site: doc.site_address, gstin: doc.client_gstin }
    : { name: doc.buyer?.name, phone: doc.buyer?.phone, email: doc.buyer?.email, address: doc.buyer?.address, site: doc.buyer?.site_address, gstin: doc.buyer?.gstin };

  const totals = isQuote
    ? `<tr><td>Taxable value</td><td align="right">${inr(doc.taxable_value)}</td></tr>
       <tr><td>GST</td><td align="right">${inr(doc.gst_amount)}</td></tr>
       <tr><td style="font-weight:700;color:${navy}">Total (incl. GST)</td><td align="right" style="font-weight:700;color:${navy}">${inr(doc.total)}</td></tr>`
    : `<tr><td>Taxable value</td><td align="right">${inr(doc.taxable_value)}</td></tr>
       ${Number(doc.igst) > 0 ? `<tr><td>IGST</td><td align="right">${inr(doc.igst)}</td></tr>`
         : `<tr><td>CGST</td><td align="right">${inr(doc.cgst)}</td></tr><tr><td>SGST</td><td align="right">${inr(doc.sgst)}</td></tr>`}
       <tr><td style="font-weight:700;color:${navy}">Invoice total</td><td align="right" style="font-weight:700;color:${navy}">${inr(doc.total)}</td></tr>`;

  const title = isQuote ? `Quote ${esc(doc.quote_no)}` : `Tax invoice ${esc(doc.invoice_no)}`;
  const meta = isQuote
    ? `Date ${new Date(doc.updated_at ?? doc.created_at).toLocaleDateString("en-IN")} · Valid until ${doc.valid_until ? new Date(doc.valid_until).toLocaleDateString("en-IN") : "-"}${doc.revision > 1 ? ` · Revision ${esc(doc.revision)}` : ""}`
    : `Date ${new Date(doc.invoice_date).toLocaleDateString("en-IN")} · Order ${esc(doc.order_no)} · Seller ${esc(doc.seller?.name)}${doc.seller?.gstin ? ` (GSTIN ${esc(doc.seller.gstin)})` : ""}`;

  return `<!doctype html><html><body style="margin:0;background:#F3F6F9;font-family:Arial,Helvetica,sans-serif;color:#0F1B2A">
  <div style="max-width:680px;margin:0 auto;padding:24px 14px">
    <div style="background:${navy};color:#fff;border-radius:14px 14px 0 0;padding:20px 24px">
      <div style="font-size:12px;letter-spacing:2px;color:#2EE6C9;text-transform:uppercase">Real Automation</div>
      <div style="font-size:22px;font-weight:700;margin-top:4px">${title}</div>
      <div style="font-size:13px;color:#C9D6E3;margin-top:4px">${meta}</div>
    </div>
    <div style="background:#fff;border-radius:0 0 14px 14px;padding:20px 24px">
      <table width="100%" style="font-size:14px;margin-bottom:14px"><tr>
        <td valign="top" width="50%"><div style="color:#66768A;font-size:12px">${isQuote ? "Client" : "Billed to"}</div>
          <b>${esc(party.name)}</b><br>${esc(party.phone)}${party.email ? `<br>${esc(party.email)}` : ""}${party.address ? `<br>${esc(party.address)}` : ""}${party.gstin ? `<br>GSTIN ${esc(party.gstin)}` : ""}</td>
        <td valign="top"><div style="color:#66768A;font-size:12px">Consultant</div>
          <b>${esc(doc.consultant?.name)}</b><br>${esc(doc.consultant?.phone)}${doc.consultant?.code ? `<br>ID ${esc(doc.consultant.code)}` : ""}${party.site ? `<div style="color:#66768A;font-size:12px;margin-top:8px">Site address</div>${esc(party.site)}` : ""}</td>
      </tr></table>
      <table width="100%" cellspacing="0" style="font-size:13.5px;border-collapse:collapse">
        <tr style="background:${navy};color:#fff"><th align="left" style="padding:8px">Product</th><th style="padding:8px">Qty</th><th align="right" style="padding:8px">Unit price</th><th align="right" style="padding:8px">Amount</th></tr>
        ${rows}
      </table>
      <table width="260" align="right" style="font-size:14px;margin-top:12px">${totals}</table>
      <div style="clear:both"></div>
      ${isQuote && Array.isArray(doc.terms) ? `<div style="margin-top:18px;font-size:12.5px;color:#66768A"><b style="color:${navy}">Terms</b><ol style="padding-left:18px;margin:6px 0">${doc.terms.map((t: string) => `<li>${esc(t)}</li>`).join("")}</ol></div>` : ""}
      <div style="margin-top:20px"><a href="${link}" style="background:${teal};color:#fff;text-decoration:none;padding:11px 18px;border-radius:10px;font-weight:600;display:inline-block">View and print</a></div>
    </div>
    <p style="text-align:center;color:#8A98A8;font-size:12px">Real Automation · A unit of RB A to Z Services · info@realautomation.in</p>
  </div></body></html>`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  const url = Deno.env.get("SUPABASE_URL")!;
  const service = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const body = await req.json().catch(() => ({}));

  // either the database webhook (secret header) or a signed-in admin
  const secret = Deno.env.get("WEBHOOK_SECRET");
  let allowed = !!secret && req.headers.get("x-webhook-secret") === secret;
  if (!allowed) {
    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "");
    const { data: who } = await service.auth.getUser(token);
    if (who?.user) {
      const { data: me } = await service.from("admins").select("role,is_active").eq("user_id", who.user.id).maybeSingle();
      allowed = !!me?.is_active && !String(me.role).startsWith("dve");
    }
  }
  if (!allowed) return json({ error: "Not allowed" }, 401);

  const id = body?.record?.id ?? body?.id;
  if (!id) return json({ error: "Missing outbox id" }, 400);
  const { data: row } = await service.from("email_outbox").select("*").eq("id", id).maybeSingle();
  if (!row) return json({ error: "Email not found" }, 404);
  if (row.status === "sent" && !body.force) return json({ ok: true, skipped: "already sent" });

  const key = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("MAIL_FROM") ?? "Real Automation <quotes@realautomation.in>";
  const site = (Deno.env.get("SITE_URL") ?? "https://realautomation.in").replace(/\/$/, "");
  const fail = async (error: string) => {
    await service.from("email_outbox").update({ status: "failed", error, attempts: row.attempts + 1 }).eq("id", id);
    return json({ error }, 500);
  };
  if (!key) return fail("RESEND_API_KEY is not set");

  const { data: doc, error: docErr } = await service.rpc("email_document", { p_kind: row.kind, p_ref: row.ref_id });
  if (docErr || !doc) return fail(docErr?.message ?? "Document not found");

  const link = `${site}/d.html?k=${doc.share_key}`;
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      from, to: row.recipients, subject: row.subject, html: render(doc, link),
      reply_to: doc.consultant?.email ?? undefined,
    }),
  });
  if (!res.ok) return fail(`Resend ${res.status}: ${(await res.text()).slice(0, 300)}`);

  await service.from("email_outbox").update({ status: "sent", sent_at: new Date().toISOString(), error: null, attempts: row.attempts + 1 }).eq("id", id);
  return json({ ok: true });
});

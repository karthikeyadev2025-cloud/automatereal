import { FormEvent, useState } from 'react';
import { rpc } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { dateTime, download, inr, label, num, toCsv } from '../lib/format';
import { Badge, Card, Empty, Field, Loadable, Modal, Page, Stat, useAction, useLoad } from '../components/ui';

const SITE = (import.meta.env.VITE_SITE_URL as string) || 'https://realautomation.in';
const STEPS = ['pending', 'packed', 'dispatched', 'delivered'];
const NAMES: Record<string, string> = { pending: 'To pack', packed: 'Packed', dispatched: 'Dispatched', delivered: 'Delivered' };

export default function Dispatch() {
  const { admin } = useAuth();
  const isDve = admin?.role === 'dve_admin' || admin?.role === 'dve_staff';
  const { run, busy } = useAction();
  const [status, setStatus] = useState('pending');
  const [q, setQ] = useState('');
  const [edit, setEdit] = useState<any>(null);
  const [f, setF] = useState({ status: 'packed', courier: '', lr: '', note: '' });

  const all = useLoad(() => rpc<any[]>('dve_orders', { p_status: null, p_search: null, p_limit: 1000 }), []);
  const list = useLoad(() => rpc<any[]>('dve_orders', { p_status: status || null, p_search: q.trim() || null, p_limit: 500 }), [status, q]);
  const count = (s: string) => (all.data ?? []).filter((o) => o.dispatch_status === s).length;

  function open(o: any) {
    setEdit(o);
    const next = STEPS[Math.min(STEPS.indexOf(o.dispatch_status) + 1, 3)];
    setF({ status: next, courier: o.courier ?? '', lr: o.lr_no ?? '', note: o.dispatch_note ?? '' });
  }

  async function save(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => rpc('dve_update_dispatch', { p_order: edit.id, p_status: f.status, p_courier: f.courier, p_lr: f.lr, p_note: f.note }),
      f.status === 'dispatched' ? 'Dispatched. The consultant can see the LR number now.' : 'Updated');
    if (ok) { setEdit(null); list.reload(); all.reload(); }
  }

  return (
    <Page title={isDve ? 'DVE Automation · Dispatch' : 'Dispatch'} sub="Confirmed orders to pack and ship. Entering the LR number notifies the consultant instantly."
      actions={<button className="btn ghost" onClick={() => download('dispatch.csv', toCsv((list.data ?? []).map((o) => ({
        order: o.order_no, confirmed: o.confirmed_at, client: o.customer_name, phone: o.customer_phone, ship_to: o.site_address || o.customer_address,
        items: (o.items ?? []).map((i: any) => `${i.qty} x ${i.name}`).join('; '), status: o.dispatch_status, courier: o.courier, lr_no: o.lr_no, invoice: o.invoice?.invoice_no,
      }))))}>Export CSV</button>}>
      <div className="stats-grid">
        {STEPS.map((s) => (
          <button key={s} className="stat-btn" onClick={() => setStatus(s)} style={{ all: 'unset', cursor: 'pointer' }}>
            <Stat label={NAMES[s]} value={num(count(s))} tone={s === 'pending' ? 'amber' : s === 'delivered' ? 'teal' : s === 'dispatched' ? 'navy' : undefined} hint={status === s ? 'Showing' : 'Tap to show'} />
          </button>
        ))}
      </div>
      <Card actions={<>
        <input placeholder="Order, client, mobile or LR no." value={q} onChange={(e) => setQ(e.target.value)} />
        <select value={status} onChange={(e) => setStatus(e.target.value)}>
          <option value="">All</option>{STEPS.map((s) => <option key={s} value={s}>{NAMES[s]}</option>)}
        </select>
      </>}>
        <Loadable loading={list.loading} error={list.error}>
          {!list.data?.length ? <Empty text="Nothing here." /> : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Order</th><th>Ship to</th><th>Items</th><th>Consultant</th><th>Status</th><th /></tr></thead>
                <tbody>
                  {list.data.map((o) => (
                    <tr key={o.id}>
                      <td><b>{o.order_no}</b><div className="muted small">{dateTime(o.confirmed_at)}</div><div className="small">{inr(o.total)}</div>
                        {o.invoice && <a className="small" href={`${SITE}/d.html?k=${o.invoice.share_key}`} target="_blank" rel="noreferrer">{o.invoice.invoice_no}</a>}</td>
                      <td className="wrap-text"><b>{o.customer_name}</b> · <a href={`tel:${o.customer_phone}`}>{o.customer_phone}</a><div className="small">{o.site_address || o.customer_address}</div></td>
                      <td className="wrap-text small">{(o.items ?? []).map((i: any) => <div key={i.sku + i.name}>{i.qty} × {i.name}</div>)}</td>
                      <td>{o.consultant?.name}<div className="muted small">{o.consultant?.phone}</div></td>
                      <td><Badge value={o.dispatch_status} />{o.lr_no && <div className="small"><b>LR {o.lr_no}</b>{o.courier ? ` · ${o.courier}` : ''}</div>}
                        {!isDve && o.payable != null && <div className="muted small">Owed to DVE {inr(o.payable)}</div>}</td>
                      <td className="r">{o.dispatch_status !== 'delivered' || !isDve ? <button className="btn sm" onClick={() => open(o)}>Update</button> : null}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Loadable>
      </Card>

      <Modal open={!!edit} title={edit ? `${edit.order_no} · ${edit.customer_name}` : ''} onClose={() => setEdit(null)}>
        {edit && (
          <form className="form-grid" onSubmit={save}>
            <Field label="Status">
              <select value={f.status} onChange={(e) => setF({ ...f, status: e.target.value })}>
                {STEPS.map((s) => <option key={s} value={s}>{NAMES[s]}</option>)}
              </select>
            </Field>
            <Field label="Courier / transporter"><input value={f.courier} onChange={(e) => setF({ ...f, courier: e.target.value })} placeholder="e.g. VRL Logistics, DTDC" /></Field>
            <Field label="LR number" hint="Required to mark dispatched"><input value={f.lr} required={f.status === 'dispatched' || f.status === 'delivered'} onChange={(e) => setF({ ...f, lr: e.target.value })} /></Field>
            <Field label="Note"><input value={f.note} onChange={(e) => setF({ ...f, note: e.target.value })} placeholder="Boxes, weight, anything useful" /></Field>
            <p className="muted small">Ship to: {edit.site_address || edit.customer_address} · {label(edit.plan)} order</p>
            <div className="form-actions"><button type="button" className="btn ghost" onClick={() => setEdit(null)}>Cancel</button><button className="btn" disabled={busy}>Save</button></div>
          </form>
        )}
      </Modal>
    </Page>
  );
}

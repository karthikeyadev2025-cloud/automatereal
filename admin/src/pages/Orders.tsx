import { FormEvent, useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { dateTime, download, inr, num, toCsv } from '../lib/format';
import { Badge, Empty, Field, Loadable, Modal, Page, Pager, useAction, useLoad } from '../components/ui';

const PAGE = 25;

export default function Orders() {
  const [params, setParams] = useSearchParams();
  const status = params.get('status') ?? '';
  const [plan, setPlan] = useState('');
  const [q, setQ] = useState('');
  const [page, setPage] = useState(0);
  const [open, setOpen] = useState<any>(null);
  const [creating, setCreating] = useState(false);

  const { data, loading, error, reload } = useLoad(async () => {
    let query = supabase.from('orders')
      .select('*, consultant:consultant_id(full_name,code), items:order_items(*)')
      .order('created_at', { ascending: false })
      .range(page * PAGE, page * PAGE + PAGE);
    if (status) query = query.eq('status', status);
    if (plan) query = query.eq('plan', plan);
    if (q.trim()) query = query.or(`order_no.ilike.%${q.trim()}%,customer_name.ilike.%${q.trim()}%,customer_phone.ilike.%${q.trim()}%`);
    const { data, error } = await query;
    if (error) throw error;
    return data ?? [];
  }, [page, status, plan, q]);

  const rows = (data ?? []).slice(0, PAGE);

  async function exportCsv() {
    const { data } = await supabase.from('orders').select('order_no,plan,status,customer_name,customer_phone,subtotal,discount,total,taxable_value,total_bv,payment_mode,payment_ref,created_at,confirmed_at, consultant:consultant_id(code,full_name)').order('created_at');
    download('orders.csv', toCsv((data ?? []).map((o: any) => ({ ...o, consultant: `${o.consultant?.code} ${o.consultant?.full_name}` }))));
  }

  return (
    <Page title="Orders" sub="Confirming an order posts BV to the network and credits sale earnings."
      actions={<><button className="btn ghost" onClick={exportCsv}>Export CSV</button><button className="btn" onClick={() => setCreating(true)}>New order</button></>}>
      <div className="filters">
        <input className="search" placeholder="Order no, customer or phone" value={q} onChange={(e) => { setQ(e.target.value); setPage(0); }} />
        <select value={status} onChange={(e) => { const p = new URLSearchParams(params); e.target.value ? p.set('status', e.target.value) : p.delete('status'); setParams(p); setPage(0); }}>
          <option value="">All statuses</option>
          {['pending', 'confirmed', 'cancelled', 'returned'].map((s) => <option key={s}>{s}</option>)}
        </select>
        <select value={plan} onChange={(e) => { setPlan(e.target.value); setPage(0); }}>
          <option value="">All plans</option><option>B2B</option><option>B2C</option>
        </select>
      </div>
      <Loadable loading={loading} error={error}>
        {!rows.length ? <Empty text="No orders." /> : (
          <div className="table-wrap">
            <table className="table">
              <thead><tr><th>Order</th><th>Consultant</th><th>Customer</th><th>Plan</th><th className="r">Total</th><th className="r">BV</th><th>Status</th><th></th></tr></thead>
              <tbody>
                {rows.map((o: any) => (
                  <tr key={o.id}>
                    <td><b>{o.order_no}</b><div className="muted small">{dateTime(o.created_at)}</div></td>
                    <td><Link to={`/consultants/${o.consultant_id}`}>{o.consultant?.full_name}</Link><div className="muted small">{o.consultant?.code}</div></td>
                    <td>{o.customer_name}<div className="muted small">{o.customer_phone}</div></td>
                    <td><Badge value={o.plan} />{o.is_first_b2b && <div className="small teal">First B2B</div>}</td>
                    <td className="r">{inr(o.total)}{Number(o.discount) > 0 && <div className="muted small">−{inr(o.discount)}</div>}</td>
                    <td className="r">{num(o.total_bv)}</td>
                    <td><Badge value={o.status} /></td>
                    <td><button className="btn ghost sm" onClick={() => setOpen(o)}>Open</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <Pager page={page} setPage={setPage} hasMore={(data?.length ?? 0) > PAGE} />
      </Loadable>
      {open && <OrderModal order={open} onClose={() => setOpen(null)} onChanged={() => { setOpen(null); reload(); }} />}
      {creating && <CreateOrder onClose={() => setCreating(false)} onDone={() => { setCreating(false); reload(); }} />}
    </Page>
  );
}

function OrderModal({ order: o, onClose, onChanged }: { order: any; onClose: () => void; onChanged: () => void }) {
  const { run, busy } = useAction();
  const [ref, setRef] = useState(o.payment_ref ?? '');
  const [reason, setReason] = useState('');
  return (
    <Modal open title={`Order ${o.order_no}`} onClose={onClose} wide>
      <div className="grid-2">
        <div className="kv">
          <div><span>Status</span><b><Badge value={o.status} /></b></div>
          <div><span>Plan</span><b>{o.plan}{o.is_first_b2b ? ' · first B2B purchase' : ''}</b></div>
          <div><span>Consultant</span><b>{o.consultant?.full_name} ({o.consultant?.code})</b></div>
          <div><span>Customer</span><b>{o.customer_name} · {o.customer_phone}</b></div>
          <div><span>Address</span><b>{o.customer_address ?? '—'}</b></div>
          <div><span>GSTIN</span><b>{o.customer_gstin ?? '—'}</b></div>
          <div><span>Payment</span><b>{o.payment_mode ?? '—'} {o.payment_ref ?? ''}</b></div>
        </div>
        <div>
          <table className="table">
            <tbody>
              {o.items.map((i: any) => (
                <tr key={i.id}><td>{i.name}<div className="muted small">{i.sku} × {i.qty}</div></td><td className="r">{inr(i.line_total)}<div className="muted small">{num(i.line_bv)} BV</div></td></tr>
              ))}
              <tr><td>MRP value</td><td className="r">{inr(o.subtotal)}</td></tr>
              {Number(o.discount) > 0 && <tr><td>Self discount (MRP − DP)</td><td className="r">−{inr(o.discount)}</td></tr>}
              <tr><td><b>Total (incl. GST)</b></td><td className="r"><b>{inr(o.total)}</b></td></tr>
              <tr><td className="muted">Taxable value</td><td className="r muted">{inr(o.taxable_value)}</td></tr>
              <tr><td><b>Total BV</b></td><td className="r"><b>{num(o.total_bv)}</b></td></tr>
            </tbody>
          </table>
        </div>
      </div>
      {o.status === 'pending' && (
        <div className="action-box">
          <Field label="Payment reference (UTR / receipt no.)"><input value={ref} onChange={(e) => setRef(e.target.value)} /></Field>
          <div className="row gap">
            <button className="btn danger ghost" disabled={busy} onClick={() => confirm('Cancel this order?') && run(() => rpc('cancel_order', { p_order: o.id, p_reason: 'Cancelled by admin' }), 'Order cancelled').then((ok) => ok && onChanged())}>Cancel order</button>
            <button className="btn" disabled={busy} onClick={() => run(() => rpc('admin_confirm_order', { p_order: o.id, p_payment_ref: ref || null }), 'Order confirmed, BV posted').then((ok) => ok && onChanged())}>Payment received, confirm</button>
          </div>
        </div>
      )}
      {o.status === 'confirmed' && (
        <div className="action-box">
          <Field label="Return reason"><input value={reason} onChange={(e) => setReason(e.target.value)} /></Field>
          <button className="btn danger" disabled={busy || !reason} onClick={() => confirm('Mark as returned? BV is reversed in the current week and earnings are recovered.') && run(() => rpc('admin_reverse_order', { p_order: o.id, p_reason: reason }), 'Order returned').then((ok) => ok && onChanged())}>Mark returned</button>
        </div>
      )}
    </Modal>
  );
}

function CreateOrder({ onClose, onDone }: { onClose: () => void; onDone: () => void }) {
  const { run, busy } = useAction();
  const [code, setCode] = useState('');
  const [consultant, setConsultant] = useState<any>(null);
  const [plan, setPlan] = useState<'B2B' | 'B2C'>('B2B');
  const [qty, setQty] = useState<Record<number, number>>({});
  const [cust, setCust] = useState({ name: '', phone: '', address: '', gstin: '' });
  const [pay, setPay] = useState({ mode: 'UPI', ref: '' });
  const [key] = useState(() => crypto.randomUUID());
  const { data: products } = useLoad(async () => (await supabase.from('products_catalog').select('*').eq('is_active', true).order('sort')).data ?? []);

  async function lookup() {
    const { data } = await supabase.from('consultants').select('id,full_name,code,status,first_b2b_at').eq('code', code.trim().toUpperCase()).maybeSingle();
    setConsultant(data ?? false);
    if (data && !data.first_b2b_at) setPlan('B2B');
  }

  const list = (products ?? []).filter((p: any) => (plan === 'B2B' ? p.b2b_eligible : p.b2c_eligible));
  const items = Object.entries(qty).filter(([, n]) => n > 0).map(([id, n]) => ({ product_id: Number(id), qty: n }));
  const total = items.reduce((s, i) => s + Number((plan === 'B2B' ? list.find((p: any) => p.id === i.product_id)?.dp : list.find((p: any) => p.id === i.product_id)?.mrp) ?? 0) * i.qty, 0);

  async function submit(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => rpc('admin_create_order', {
      p_consultant: consultant.id, p_plan: plan, p_items: items, p_customer: cust, p_idempotency_key: key, p_payment: pay,
    }), 'Order created');
    if (ok) onDone();
  }

  return (
    <Modal open title="New order for a consultant" onClose={onClose} wide>
      <form onSubmit={submit} className="form-grid">
        <div className="row gap">
          <Field label="Consultant ID"><input value={code} onChange={(e) => setCode(e.target.value)} onBlur={lookup} /></Field>
          <button type="button" className="btn ghost" onClick={lookup}>Find</button>
          {consultant && <span><b>{consultant.full_name}</b> <Badge value={consultant.status} /></span>}
          {consultant === false && <span className="red">Not found</span>}
        </div>
        {consultant && (
          <>
            <Field label="Plan">
              <select value={plan} onChange={(e) => setPlan(e.target.value as any)}>
                <option>B2B</option>
                <option disabled={!consultant.first_b2b_at}>B2C</option>
              </select>
            </Field>
            <div className="pick-list">
              {list.map((p: any) => (
                <div key={p.id} className="pick">
                  <div><b>{p.name}</b><div className="muted small">{p.sku} · {inr(plan === 'B2B' ? p.dp : p.mrp)} · {num(plan === 'B2B' ? p.bv_b2b : p.bv_b2c)} BV</div></div>
                  <input type="number" min={0} value={qty[p.id] ?? 0} onChange={(e) => setQty({ ...qty, [p.id]: Number(e.target.value) })} />
                </div>
              ))}
            </div>
            <div className="grid-2">
              <Field label="Customer name"><input required value={cust.name} onChange={(e) => setCust({ ...cust, name: e.target.value })} /></Field>
              <Field label="Customer mobile"><input required value={cust.phone} onChange={(e) => setCust({ ...cust, phone: e.target.value })} /></Field>
              <Field label="Address"><input value={cust.address} onChange={(e) => setCust({ ...cust, address: e.target.value })} /></Field>
              <Field label="GSTIN (optional)"><input value={cust.gstin} onChange={(e) => setCust({ ...cust, gstin: e.target.value })} /></Field>
              <Field label="Payment mode"><select value={pay.mode} onChange={(e) => setPay({ ...pay, mode: e.target.value })}><option>UPI</option><option>Bank transfer</option><option>Cash</option><option>Card</option><option>Cheque</option></select></Field>
              <Field label="Payment reference"><input value={pay.ref} onChange={(e) => setPay({ ...pay, ref: e.target.value })} /></Field>
            </div>
            <div className="form-actions">
              <span className="muted">Total: <b>{inr(total)}</b> ({plan === 'B2B' ? 'DP' : 'MRP'})</span>
              <button className="btn" disabled={busy || !items.length}>Create order</button>
            </div>
          </>
        )}
      </form>
    </Modal>
  );
}

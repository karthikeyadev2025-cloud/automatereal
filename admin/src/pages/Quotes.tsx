import { useState } from 'react';
import { Link } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { date, dateTime, download, inr, label, num, toCsv } from '../lib/format';
import { Badge, Card, Empty, Loadable, Modal, Page, Stat, useLoad } from '../components/ui';

const SITE = (import.meta.env.VITE_SITE_URL as string) || 'https://realautomation.in';
const STATUSES = [['', 'All'], ['due', 'Follow-up due'], ['sent', 'Sent'], ['follow_up', 'Follow-up'], ['won', 'Won'], ['converted', 'Ordered'], ['lost', 'Lost']];

export default function Quotes() {
  const [status, setStatus] = useState('');
  const [q, setQ] = useState('');
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [open, setOpen] = useState<string | null>(null);

  const { data, loading, error } = useLoad(() => rpc<any[]>('admin_quotes', {
    p_status: status || null, p_search: q.trim() || null, p_from: from || null, p_to: to || null, p_limit: 500,
  }), [status, q, from, to]);

  const rows = data ?? [];
  const sum = (f: (r: any) => boolean) => rows.filter(f).reduce((s, r) => s + Number(r.total), 0);
  const detail = useLoad(() => (open ? rpc('quote_detail', { p_id: open }) : Promise.resolve(null)), [open]);

  return (
    <Page title="Quotes & leads" sub="Every quote your consultants send, with follow-ups and orders."
      actions={<button className="btn ghost" onClick={() => download('quotes.csv', toCsv(rows.map((r) => ({
        quote_no: r.quote_no, date: r.created_at, consultant: r.consultant?.name, consultant_id: r.consultant?.code,
        client: r.client_name, phone: r.client_phone, city: r.city, total: r.total, status: r.status, next_follow_up: r.next_follow_up, order_no: r.order_no,
      }))))}>Export CSV</button>}>
      <div className="stats-grid">
        <Stat label="Quotes" value={num(rows.length)} hint={inr(sum(() => true))} />
        <Stat label="Open (sent + follow-up)" value={num(rows.filter((r) => ['sent', 'follow_up'].includes(r.status)).length)} hint={inr(sum((r) => ['sent', 'follow_up'].includes(r.status)))} tone="amber" />
        <Stat label="Ordered" value={num(rows.filter((r) => r.status === 'converted').length)} hint={inr(sum((r) => r.status === 'converted'))} tone="teal" />
        <Stat label="Conversion" value={rows.length ? `${Math.round(rows.filter((r) => r.status === 'converted').length / rows.length * 100)}%` : '—'} tone="navy" />
      </div>
      <Card actions={<>
        <input placeholder="Client, mobile, quote no., consultant" value={q} onChange={(e) => setQ(e.target.value)} />
        <select value={status} onChange={(e) => setStatus(e.target.value)}>{STATUSES.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
        <input type="date" value={from} onChange={(e) => setFrom(e.target.value)} title="From" />
        <input type="date" value={to} onChange={(e) => setTo(e.target.value)} title="To" />
      </>}>
        <Loadable loading={loading} error={error}>
          {!rows.length ? <Empty text="No quotes match." /> : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Quote</th><th>Client</th><th>Consultant</th><th className="r">Total</th><th>Status</th><th>Next follow-up</th><th /></tr></thead>
                <tbody>
                  {rows.map((r) => (
                    <tr key={r.id}>
                      <td><b>{r.quote_no}</b>{r.revision > 1 && <span className="muted small"> rev {r.revision}</span>}<div className="muted small">{dateTime(r.created_at)}{r.package_key ? ` · ${r.package_key.toUpperCase()}` : ''}</div></td>
                      <td>{r.client_name}<div className="muted small">{r.client_phone}{r.city ? ` · ${r.city}` : ''}</div></td>
                      <td><Link to={`/consultants/${r.consultant?.id}`}>{r.consultant?.name}</Link><div className="muted small">{r.consultant?.code} · {r.consultant?.phone}</div></td>
                      <td className="r"><b>{inr(r.total)}</b></td>
                      <td><Badge value={r.status} />{r.order_no && <div className="muted small">{r.order_no}</div>}</td>
                      <td>{r.next_follow_up ? date(r.next_follow_up) : '—'}</td>
                      <td className="r nowrap">
                        <button className="btn ghost sm" onClick={() => setOpen(r.id)}>Details</button>{' '}
                        <a className="btn ghost sm" href={`${SITE}/d.html?k=${r.share_key}`} target="_blank" rel="noreferrer">View</a>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Loadable>
      </Card>

      <Modal open={!!open} title={detail.data ? `${detail.data.quote_no} · ${detail.data.client_name}` : 'Quote'} onClose={() => setOpen(null)} wide>
        <Loadable loading={detail.loading} error={detail.error}>
          {detail.data && (() => {
            const d = detail.data;
            let room: string | null = null;
            return (
              <>
                <div className="kv">
                  <div><span>Client</span><b>{d.client_name} · {d.client_phone}{d.client_email ? ` · ${d.client_email}` : ''}</b></div>
                  <div><span>Billing</span><b>{[d.billing_address, d.city, d.state, d.pincode].filter(Boolean).join(', ') || '—'}</b></div>
                  {d.site_address && <div><span>Site</span><b>{d.site_address}</b></div>}
                  {d.client_gstin && <div><span>GSTIN</span><b>{d.client_gstin}</b></div>}
                  <div><span>Consultant</span><b>{d.consultant?.name} ({d.consultant?.code}) · {d.consultant?.phone}</b></div>
                  {d.notes && <div><span>Consultant note</span><b>{d.notes}</b></div>}
                </div>
                <table className="table" style={{ marginTop: 14 }}>
                  <thead><tr><th>Product</th><th className="r">Qty</th><th className="r">Unit</th><th className="r">Amount</th></tr></thead>
                  <tbody>
                    {d.items.flatMap((it: any) => {
                      const out = [];
                      if (it.room && it.room !== room) { room = it.room; out.push(<tr key={`r${it.id}`}><td colSpan={4}><b className="muted">{it.room}</b></td></tr>); }
                      out.push(<tr key={it.id}><td>{it.name}<div className="muted small">{it.sku}</div></td><td className="r">{it.qty}</td><td className="r">{inr(it.unit_price)}</td><td className="r">{inr(it.line_total)}</td></tr>);
                      return out;
                    })}
                    <tr><td colSpan={3} className="r">Taxable value</td><td className="r">{inr(d.taxable_value)}</td></tr>
                    <tr><td colSpan={3} className="r">GST</td><td className="r">{inr(d.gst_amount)}</td></tr>
                    <tr><td colSpan={3} className="r"><b>Total</b></td><td className="r"><b>{inr(d.total)}</b></td></tr>
                  </tbody>
                </table>
                <h4 style={{ margin: '18px 0 6px' }}>Lead history</h4>
                {d.followups.map((f: any) => (
                  <div key={f.id} className="muted small" style={{ padding: '4px 0', borderBottom: '1px solid #eef2f6' }}>
                    {dateTime(f.created_at)} · <b>{label(f.status)}</b>{f.note ? ` · ${f.note}` : ''}{f.next_follow_up ? ` · next ${date(f.next_follow_up)}` : ''}
                  </div>
                ))}
              </>
            );
          })()}
        </Loadable>
      </Modal>
    </Page>
  );
}

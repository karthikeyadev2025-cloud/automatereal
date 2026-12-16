import { FormEvent, useState } from 'react';
import { rpc } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { date, download, inr, label, toCsv } from '../lib/format';
import { Card, Empty, Field, Loadable, Modal, Page, Stat, useAction, useLoad } from '../components/ui';

const MODE: Record<string, string> = { cost_price: 'DVE price per product + GST', dp_percent: '% of DP', full_dp: 'Full DP' };

export default function DveAccount() {
  const { admin } = useAuth();
  const isSuper = admin?.role === 'super_admin';
  const { run, busy } = useAction();
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [open, setOpen] = useState<null | 'payment' | 'adjustment'>(null);
  const [f, setF] = useState({ amount: '', ref: '', note: '', date: new Date().toISOString().slice(0, 10) });

  const { data: s, loading, error, reload } = useLoad(() => rpc('dve_statement', { p_from: from || null, p_to: to || null }), [from, to]);

  async function save(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => rpc('dve_add_entry', { p_kind: open, p_amount: Number(f.amount), p_ref: f.ref, p_note: f.note, p_date: f.date }),
      open === 'payment' ? 'Payment recorded' : 'Adjustment recorded');
    if (ok) { setOpen(null); setF({ amount: '', ref: '', note: '', date: new Date().toISOString().slice(0, 10) }); reload(); }
  }

  let running = Number(s?.opening ?? 0);
  return (
    <Page title="Real Automation ↔ DVE Automation" sub="What Real Automation owes DVE for dispatched orders, payments made and the running balance. Both sides see the same statement."
      actions={<>
        <button className="btn ghost" onClick={() => download('dve-statement.csv', toCsv((s?.entries ?? []).map((x: any) => ({ date: x.date, type: x.kind, order: x.order_no, lr_no: x.lr_no, ref: x.ref, note: x.note, amount: x.amount }))))}>Export CSV</button>
        {isSuper && <><button className="btn ghost" onClick={() => setOpen('adjustment')}>Adjustment</button><button className="btn" onClick={() => setOpen('payment')}>Record payment to DVE</button></>}
      </>}>
      <Loadable loading={loading} error={error}>
        {s && (
          <>
            <div className="stats-grid">
              <Stat label="Balance owed to DVE" value={inr(s.closing)} tone={Number(s.closing) > 0 ? 'amber' : 'teal'} hint={`as of ${date(s.to)}`} />
              <Stat label="Orders dispatched (period)" value={inr(s.orders)} />
              <Stat label="Paid to DVE (period)" value={inr(s.paid)} tone="teal" />
              <Stat label="Settlement" value={MODE[s.settlement?.mode] ?? '—'} hint={s.settlement?.mode !== 'full_dp' ? `Fallback ${s.settlement?.percent ?? 65}% of DP` : undefined} tone="navy" />
            </div>
            <Card title="Statement" actions={<>
              <input type="date" value={from} onChange={(e) => setFrom(e.target.value)} title="From" />
              <input type="date" value={to} onChange={(e) => setTo(e.target.value)} title="To" />
            </>}>
              {!s.entries.length ? <Empty text="No entries in this period." /> : (
                <div className="table-wrap">
                  <table className="table">
                    <thead><tr><th>Date</th><th>Type</th><th>Details</th><th className="r">Owed (+)</th><th className="r">Paid / less (−)</th><th className="r">Balance</th></tr></thead>
                    <tbody>
                      <tr><td colSpan={5} className="muted">Opening balance</td><td className="r">{inr(s.opening)}</td></tr>
                      {s.entries.map((x: any) => {
                        running += Number(x.amount);
                        return (
                          <tr key={x.id}>
                            <td>{date(x.date)}</td><td>{label(x.kind)}</td>
                            <td className="wrap-text">{[x.order_no && `Order ${x.order_no}`, x.lr_no && `LR ${x.lr_no}`, x.ref, x.note].filter(Boolean).join(' · ')}</td>
                            <td className="r">{Number(x.amount) > 0 ? inr(x.amount) : ''}</td>
                            <td className="r">{Number(x.amount) < 0 ? inr(-x.amount) : ''}</td>
                            <td className="r"><b>{inr(running)}</b></td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              )}
            </Card>
          </>
        )}
      </Loadable>
      <Modal open={!!open} title={open === 'payment' ? 'Record payment to DVE Automation' : 'Adjustment'} onClose={() => setOpen(null)}>
        <form className="form-grid" onSubmit={save}>
          <Field label="Amount (₹)" hint={open === 'adjustment' ? 'Positive = Real Automation owes more, negative = owes less' : undefined}>
            <input required type="number" step="any" value={f.amount} onChange={(e) => setF({ ...f, amount: e.target.value })} />
          </Field>
          <Field label="Date"><input type="date" value={f.date} onChange={(e) => setF({ ...f, date: e.target.value })} /></Field>
          <Field label={open === 'payment' ? 'UTR / reference' : 'Reference'}><input value={f.ref} onChange={(e) => setF({ ...f, ref: e.target.value })} /></Field>
          <Field label="Note"><input value={f.note} onChange={(e) => setF({ ...f, note: e.target.value })} /></Field>
          <div className="form-actions"><button type="button" className="btn ghost" onClick={() => setOpen(null)}>Cancel</button><button className="btn" disabled={busy}>Save</button></div>
        </form>
      </Modal>
    </Page>
  );
}

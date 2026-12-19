import { FormEvent, useState } from 'react';
import { rpc } from '../lib/supabase';
import { date, download, inr, label, toCsv } from '../lib/format';
import { Card, Empty, Field, Loadable, Modal, Page, Stat, useAction, useLoad } from '../components/ui';

const today = () => new Date().toISOString().slice(0, 10);
const monthStart = () => today().slice(0, 8) + '01';

export default function TechFee() {
  const { run, busy } = useAction();
  const [from, setFrom] = useState(monthStart());
  const [to, setTo] = useState(today());
  const [open, setOpen] = useState<null | 'payment' | 'adjustment'>(null);
  const [f, setF] = useState({ amount: '', mode: 'Bank', ref: '', note: '', date: today() });

  const { data: s, loading, error, reload } = useLoad(() => rpc('tech_fee_statement', { p_from: from || null, p_to: to || null }), [from, to]);

  async function save(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => rpc('tech_fee_add_entry', {
      p_kind: open, p_amount: Number(f.amount), p_mode: open === 'payment' ? f.mode : null, p_ref: f.ref, p_note: f.note, p_date: f.date,
    }), open === 'payment' ? 'Payment recorded' : 'Adjustment recorded');
    if (ok) { setOpen(null); setF({ amount: '', mode: 'Bank', ref: '', note: '', date: today() }); reload(); }
  }

  let running = Number(s?.opening ?? 0);
  return (
    <Page title="Technology fee" sub="The technology partner's agreed fee on every confirmed order, the monthly fee, payments made and the balance. Change the fee under Compensation Plan → Technology fee."
      actions={<>
        <button className="btn ghost" onClick={() => download('technology-fee.csv', toCsv((s?.entries ?? []).map((x: any) => ({
          date: x.date, type: x.kind, order: x.order_no, order_total: x.order_total, worked_on: x.basis_amount, percent: x.percent, amount: x.amount, mode: x.mode, ref: x.ref, note: x.note,
        }))))}>Export CSV</button>
        <button className="btn ghost" onClick={() => setOpen('adjustment')}>Adjustment</button>
        <button className="btn" onClick={() => setOpen('payment')}>Record payment</button>
      </>}>
      <Loadable loading={loading} error={error}>
        {s && (
          <>
            {!s.enabled && <div className="alert">The technology fee is off. Turn it on under Compensation Plan → Technology fee once the agreement is signed.</div>}
            <div className="stats-grid">
              <Stat label={`Balance owed to ${s.partner || 'partner'}`} value={inr(s.closing)} tone={Number(s.closing) > 0 ? 'amber' : 'teal'} hint={`as of ${date(s.to)}`} />
              <Stat label="Fees in period" value={inr(s.fees)} hint={`${s.orders} order(s)`} />
              <Stat label="Paid in period" value={inr(s.paid)} tone="teal" />
              <Stat label="Current terms" value={`${s.percent}% of ${s.basis === 'order' ? 'order' : 'margin'}`} hint={Number(s.monthly) > 0 ? `+ ${inr(s.monthly)} a month` : 'No monthly fee'} tone="navy" />
            </div>
            <Card title="Statement" actions={<>
              <input type="date" value={from} onChange={(e) => setFrom(e.target.value)} title="From" />
              <input type="date" value={to} onChange={(e) => setTo(e.target.value)} title="To" />
            </>}>
              {!s.entries.length ? <Empty text="No entries in this period." /> : (
                <div className="table-wrap">
                  <table className="table">
                    <thead><tr><th>Date</th><th>Type</th><th>Details</th><th className="r">Worked on</th><th className="r">Fee (+)</th><th className="r">Paid / less (−)</th><th className="r">Balance</th></tr></thead>
                    <tbody>
                      <tr><td colSpan={6} className="muted">Opening balance</td><td className="r">{inr(s.opening)}</td></tr>
                      {s.entries.map((x: any) => {
                        running += Number(x.amount);
                        return (
                          <tr key={x.id}>
                            <td>{date(x.date)}</td>
                            <td>{label(x.kind)}</td>
                            <td className="wrap-text">{[x.order_no && `Order ${x.order_no} (${inr(x.order_total)})`, x.mode, x.ref, x.note].filter(Boolean).join(' · ')}</td>
                            <td className="r">{x.basis_amount != null ? `${inr(x.basis_amount)} × ${Number(x.percent)}%` : ''}</td>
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

      <Modal open={!!open} title={open === 'payment' ? `Record payment to ${s?.partner || 'partner'}` : 'Adjustment'} onClose={() => setOpen(null)}>
        <form onSubmit={save} className="form">
          <Field label="Amount (₹)" hint={open === 'adjustment' ? 'Positive adds to what is owed, negative takes off' : undefined}>
            <input type="number" step="0.01" required value={f.amount} onChange={(e) => setF({ ...f, amount: e.target.value })} />
          </Field>
          {open === 'payment' && (
            <Field label="Paid by" hint={f.mode === 'RB Points' ? 'Adds the same RB Points to the partner consultant ID set in Settings' : undefined}>
              <select value={f.mode} onChange={(e) => setF({ ...f, mode: e.target.value })}>
                {['Bank', 'UPI', 'Cash', 'RB Points'].map((m) => <option key={m}>{m}</option>)}
              </select>
            </Field>
          )}
          <Field label="Reference"><input value={f.ref} onChange={(e) => setF({ ...f, ref: e.target.value })} placeholder="UTR, cheque or receipt no." /></Field>
          <Field label="Note"><input value={f.note} onChange={(e) => setF({ ...f, note: e.target.value })} /></Field>
          <Field label="Date"><input type="date" value={f.date} onChange={(e) => setF({ ...f, date: e.target.value })} /></Field>
          <button className="btn" disabled={busy || !Number(f.amount)}>{busy ? 'Saving…' : 'Save'}</button>
        </form>
      </Modal>
    </Page>
  );
}

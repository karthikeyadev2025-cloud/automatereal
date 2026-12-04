import { useState } from 'react';
import { Link } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { date, inr, num } from '../lib/format';
import { Badge, Card, Empty, Field, Loadable, Page, useAction, useLoad } from '../components/ui';

export default function EmiClaims() {
  const { run, busy } = useAction();
  const [status, setStatus] = useState('pending');
  const prev = (() => { const d = new Date(); d.setDate(1); d.setMonth(d.getMonth() - 1); return d.toISOString().slice(0, 7); })();
  const [month, setMonth] = useState(prev);

  const { data, loading, error, reload } = useLoad(async () => {
    let q = supabase.from('emi_claims').select('*, c:consultant_id(full_name,code), s:slab_id(title)').order('created_at', { ascending: false }).limit(200);
    if (status) q = q.eq('status', status);
    return (await q).data ?? [];
  }, [status]);

  const decide = (id: number, approve: boolean) => {
    const note = approve ? null : prompt('Reason for rejection');
    if (!approve && !note) return;
    run(() => rpc('admin_decide_emi_claim', { p_id: id, p_approve: approve, p_note: note }), approve ? 'Claim approved and credited' : 'Claim rejected').then(reload);
  };

  return (
    <Page title="EMI claims" sub="Unlocked after the Car Down Payment achievement is approved. Claims are created on the 2nd of each month from the previous month's matched BV.">
      <Card title="Generate claims for a month">
        <div className="row gap end">
          <Field label="Month"><input type="month" value={month} onChange={(e) => setMonth(e.target.value)} /></Field>
          <button className="btn" disabled={busy} onClick={() => run(async () => {
            const n = await rpc<number>('generate_emi_claims', { p_month: `${month}-01` });
            alert(`${n} new claim(s) created`);
          }).then(reload)}>Generate</button>
        </div>
      </Card>
      <Card title="Claims" actions={
        <select value={status} onChange={(e) => setStatus(e.target.value)}>
          <option value="">All</option>{['pending', 'approved', 'rejected', 'paid'].map((s) => <option key={s}>{s}</option>)}
        </select>}>
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty text="No claims." /> : (
            <table className="table">
              <thead><tr><th>Consultant</th><th>Month</th><th>Slab</th><th className="r">Qualifying BV</th><th className="r">Amount</th><th>Status</th><th></th></tr></thead>
              <tbody>
                {data.map((c: any) => (
                  <tr key={c.id}>
                    <td><Link to={`/consultants/${c.consultant_id}`}>{c.c.full_name}</Link><div className="muted small">{c.c.code}</div></td>
                    <td>{new Date(c.claim_month).toLocaleDateString('en-IN', { month: 'short', year: 'numeric' })}</td>
                    <td>{c.s?.title}</td>
                    <td className="r">{num(c.qualifying_bv)}</td>
                    <td className="r">{inr(c.amount)}</td>
                    <td><Badge value={c.status} />{c.note && <div className="muted small">{c.note}</div>}<div className="muted small">{date(c.decided_at)}</div></td>
                    <td className="r">{c.status === 'pending' && <div className="row gap end">
                      <button className="btn sm" disabled={busy} onClick={() => decide(c.id, true)}>Approve</button>
                      <button className="btn danger ghost sm" disabled={busy} onClick={() => decide(c.id, false)}>Reject</button>
                    </div>}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Loadable>
      </Card>
    </Page>
  );
}

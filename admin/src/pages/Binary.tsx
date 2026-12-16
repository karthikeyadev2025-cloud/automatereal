import { FormEvent, useState } from 'react';
import { Link } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { date, download, inr, num, toCsv } from '../lib/format';
import { Card, Empty, Field, Loadable, Modal, Page, Stat, useAction, useLoad } from '../components/ui';

export default function Binary() {
  const isSuper = useAuth().admin?.role === 'super_admin';
  const { run, busy } = useAction();
  const [q, setQ] = useState('');
  const [adj, setAdj] = useState<any>(null);
  const [f, setF] = useState({ leg: 'A', bv: '', target: 'week', note: '' });

  const { data: d, loading, error, reload } = useLoad(() => rpc('admin_binary_overview', { p_search: q.trim() || null, p_limit: 500 }), [q]);
  const rows: any[] = d?.consultants ?? [];
  const projected = rows.reduce((s, r) => s + Number(r.matchable) * Number(r.match_percent) / 100, 0);
  const b2bBv = Number(d?.totals?.lifetime_personal_b2b ?? 0);
  const share = b2bBv ? (Number(d?.paid?.matching ?? 0) + Number(d?.paid?.referral ?? 0)) / b2bBv * 100 : 0;

  async function save(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => rpc('admin_adjust_bv', { p_consultant: adj.id, p_leg: f.leg, p_bv: Number(f.bv), p_target: f.target, p_note: f.note }), 'BV updated');
    if (ok) { setAdj(null); setF({ leg: 'A', bv: '', target: 'week', note: '' }); reload(); }
  }

  return (
    <Page title="Binary & BV" sub="Team A (left) and Team B (right) BV for every consultant, what the next weekly closing will match, what has been released and paid."
      actions={<>
        <button className="btn ghost" onClick={() => download('binary-bv.csv', toCsv(rows.map((r) => ({
          code: r.code, name: r.full_name, phone: r.phone, week_left: r.week_a, week_right: r.week_b, carry_left: r.carry_a, carry_right: r.carry_b,
          matchable: r.matchable, match_percent: r.match_percent, lifetime_matched: r.lifetime_matched_bv, matching_income: r.matching_income,
        }))))}>Export CSV</button>
        <Link className="btn" to="/closings">Release weekly matching</Link>
      </>}>
      <Loadable loading={loading} error={error}>
        {d && (
          <>
            <div className="stats-grid">
              <Stat label={`Left (Team A) BV this week`} value={num(d.totals.week_a)} hint={`+ carry ${num(d.carry.a)}`} tone="navy" />
              <Stat label="Right (Team B) BV this week" value={num(d.totals.week_b)} hint={`+ carry ${num(d.carry.b)}`} tone="navy" />
              <Stat label="Next closing (estimate)" value={inr(projected)} hint={`week from ${date(d.week_start)}`} tone="amber" />
              <Stat label="Released so far" value={inr(d.released.income)} hint={`${num(d.released.matched_bv)} BV matched in ${num(d.released.weeks)} closings`} tone="teal" />
              <Stat label="Paid out to consultants" value={inr(d.paid.paid_out)} hint={`${inr(d.paid.all)} earned in total`} />
              <Stat label="B2B payout share" value={`${share.toFixed(1)}%`} hint="Referral + matching ÷ B2B BV generated" />
              <Stat label="Confirmed sales" value={inr(Number(d.b2b_sales) + Number(d.b2c_sales))} hint={`B2B ${inr(d.b2b_sales)} · B2C ${inr(d.b2c_sales)}`} />
              <Stat label="Personal BV (lifetime)" value={num(b2bBv)} hint={`B2C ${num(d.totals.lifetime_personal_b2c)}`} />
            </div>
            <Card title="Consultants" actions={<input placeholder="Name, ID or mobile" value={q} onChange={(e) => setQ(e.target.value)} />}>
              {!rows.length ? <Empty text="No BV yet." /> : (
                <div className="table-wrap">
                  <table className="table">
                    <thead><tr>
                      <th>Consultant</th><th className="r">Left this week</th><th className="r">Right this week</th><th className="r">Carry L / R</th>
                      <th className="r">Will match</th><th className="r">Match %</th><th className="r">Matched lifetime</th><th className="r">Matching income</th>{isSuper && <th />}
                    </tr></thead>
                    <tbody>
                      {rows.map((r) => (
                        <tr key={r.id}>
                          <td><Link to={`/consultants/${r.id}`}><b>{r.full_name}</b></Link><div className="muted small">{r.code} · {r.phone} · {num(r.active_directs)} active directs</div></td>
                          <td className="r">{num(r.week_a)}</td>
                          <td className="r">{num(r.week_b)}</td>
                          <td className="r">{num(r.carry_a)} / {num(r.carry_b)}</td>
                          <td className="r"><b>{num(r.matchable)}</b>{Number(r.match_percent) > 0 && <div className="muted small">{inr(Number(r.matchable) * Number(r.match_percent) / 100)}</div>}</td>
                          <td className="r">{Number(r.match_percent) > 0 ? `${r.match_percent}%` : <span className="muted small">not qualified</span>}</td>
                          <td className="r">{num(r.lifetime_matched_bv)}</td>
                          <td className="r">{inr(r.matching_income)}</td>
                          {isSuper && <td className="r"><button className="btn ghost sm" onClick={() => setAdj(r)}>Adjust BV</button></td>}
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </Card>
            <div className="alert">Matching %, direct-sponsor tiers, carry-forward and caps are set in <Link to="/settings">Compensation plan</Link>. DP and BV per product are set in <Link to="/products">Products</Link>.</div>
          </>
        )}
      </Loadable>
      <Modal open={!!adj} title={`Adjust BV · ${adj?.full_name ?? ''}`} onClose={() => setAdj(null)}>
        <form className="form-grid" onSubmit={save}>
          <Field label="Side">
            <select value={f.leg} onChange={(e) => setF({ ...f, leg: e.target.value })}><option value="A">Left · Team A</option><option value="B">Right · Team B</option></select>
          </Field>
          <Field label="Where">
            <select value={f.target} onChange={(e) => setF({ ...f, target: e.target.value })}><option value="week">This week's BV (matched at the next closing)</option><option value="carry">Carry forward</option></select>
          </Field>
          <Field label="BV" hint="Use a minus sign to reduce"><input required type="number" step="any" value={f.bv} onChange={(e) => setF({ ...f, bv: e.target.value })} /></Field>
          <Field label="Reason" hint="Shown to the consultant"><input required value={f.note} onChange={(e) => setF({ ...f, note: e.target.value })} /></Field>
          <div className="form-actions"><button type="button" className="btn ghost" onClick={() => setAdj(null)}>Cancel</button><button className="btn" disabled={busy}>Save</button></div>
        </form>
      </Modal>
    </Page>
  );
}

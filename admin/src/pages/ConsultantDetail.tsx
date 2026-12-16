import { useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { callFunction, rpc, supabase } from '../lib/supabase';
import { date, dateTime, inr, label, num } from '../lib/format';
import { Badge, Card, Field, Loadable, Modal, Page, Stat, useAction, useLoad } from '../components/ui';
import { useAuth } from '../lib/auth';

export default function ConsultantDetail() {
  const isSuper = useAuth().admin?.role === 'super_admin';
  const { id } = useParams();
  const { data: d, loading, error, reload } = useLoad(() => rpc('admin_consultant_profile', { p_consultant: id }), [id]);
  const { run, busy } = useAction();
  const [adj, setAdj] = useState(false);
  const [reject, setReject] = useState(false);
  const [note, setNote] = useState('');
  const [amount, setAmount] = useState('');
  const [pwOpen, setPwOpen] = useState(false);
  const [pw, setPw] = useState('');
  const role = useAuth().admin?.role;
  const canReset = role === 'super_admin' || role === 'admin' || role === 'support';

  const c = d?.consultant;
  const k = d?.kyc;

  async function openDoc(path?: string) {
    if (!path) return;
    const { data } = await supabase.storage.from('kyc').createSignedUrl(path, 120);
    if (data?.signedUrl) window.open(data.signedUrl, '_blank');
  }

  const setStatus = (s: string) => run(() => rpc('admin_set_status', { p_consultant: id, p_status: s }), `Status set to ${s}`).then(reload);

  return (
    <Page
      title={c?.full_name ?? 'Consultant'}
      sub={c ? `${c.code} · joined ${date(c.joined_at)}` : undefined}
      actions={c && <>
        <Link className="btn ghost" to={`/genealogy/${c.id}`}>View team tree</Link>
        {canReset && <button className="btn ghost" onClick={() => setPwOpen(true)}>Reset password</button>}
        {isSuper && <button className="btn ghost" onClick={() => setAdj(true)}>Add adjustment</button>}
        {c.status !== 'active' && <button className="btn" disabled={busy} onClick={() => setStatus('active')}>Activate</button>}
        {c.status === 'active' && <button className="btn danger" disabled={busy} onClick={() => confirm('Suspend this consultant? They will lose sales access and payouts.') && setStatus('suspended')}>Suspend</button>}
      </>}
    >
      <Loadable loading={loading} error={error}>
        {c && (
          <>
            <div className="stats-grid">
              <Stat label="Current balance" value={inr(d.wallet.current_balance)} tone="teal" />
              <Stat label="Paid till date" value={inr(d.wallet.paid)} />
              <Stat label="Reserved (qualification wallet)" value={inr(d.wallet.reserved)} tone="amber" />
              <Stat label="Team A / Team B" value={`${num(d.team.a)} / ${num(d.team.b)}`} hint={`${d.directs} direct referrals`} />
              <Stat label="Carry forward A / B" value={`${num(d.carry?.carry_a)} / ${num(d.carry?.carry_b)}`} />
              <Stat label="Lifetime matched BV" value={num(c.lifetime_matched_bv)} tone="navy" />
            </div>

            <div className="grid-2">
              <Card title="Profile">
                <div className="kv">
                  <div><span>Status</span><b><Badge value={c.status} /></b></div>
                  <div><span>Mobile (login ID)</span><b>{c.phone}</b></div>
                  <div><span>Email</span><b>{c.email ?? '—'}</b></div>
                  <div><span>City / State</span><b>{[c.city, c.state].filter(Boolean).join(', ') || '—'}</b></div>
                  <div><span>Sponsor</span><b>{d.sponsor ? <Link to={`/consultants/${d.sponsor.id}`}>{d.sponsor.name} ({d.sponsor.code})</Link> : 'Company root'}</b></div>
                  <div><span>Placed under</span><b>{d.parent ? <>{d.parent.name} · Team {c.leg}</> : '—'}</b></div>
                  <div><span>Level from root</span><b>{c.depth}</b></div>
                  <div><span>First B2B sale</span><b>{c.first_b2b_at ? dateTime(c.first_b2b_at) : 'Not yet'}</b></div>
                  <div><span>New recruits go to</span><b>{c.preferred_leg === 'auto' ? 'Weaker team' : `Team ${c.preferred_leg}`}</b></div>
                </div>
              </Card>

              <Card title="KYC & payout details" actions={c.kyc_status === 'submitted' && <>
                <button className="btn danger sm" onClick={() => setReject(true)}>Reject</button>
                <button className="btn sm" disabled={busy} onClick={() => run(() => rpc('admin_review_kyc', { p_consultant: id, p_approve: true }), 'KYC approved').then(reload)}>Approve</button>
              </>}>
                <p><Badge value={c.kyc_status} /> {c.payout_verified && <Badge value="verified" />}</p>
                {k?.submitted_at ? (
                  <div className="kv">
                    <div><span>PAN</span><b>{k.pan_number}</b></div>
                    <div><span>Aadhaar</span><b>XXXX XXXX {k.aadhaar_last4 ?? '----'}</b></div>
                    <div><span>Account holder</span><b>{k.account_holder}</b></div>
                    <div><span>Bank / A/c</span><b>{k.bank_name} · {k.account_number}</b></div>
                    <div><span>IFSC</span><b>{k.ifsc}</b></div>
                    <div><span>UPI</span><b>{k.upi_id ?? '—'}</b></div>
                    <div><span>Nominee</span><b>{k.nominee_name ? `${k.nominee_name} (${k.nominee_relation})` : '—'}</b></div>
                    <div><span>Address</span><b>{k.address} {k.pincode}</b></div>
                    <div><span>Documents</span><b className="row gap">
                      <button className="btn ghost sm" disabled={!k.pan_doc_path} onClick={() => openDoc(k.pan_doc_path)}>PAN</button>
                      <button className="btn ghost sm" disabled={!k.aadhaar_doc_path} onClick={() => openDoc(k.aadhaar_doc_path)}>Aadhaar</button>
                      <button className="btn ghost sm" disabled={!k.bank_doc_path} onClick={() => openDoc(k.bank_doc_path)}>Bank proof</button>
                    </b></div>
                    {k.rejection_note && <div><span>Last rejection</span><b className="red">{k.rejection_note}</b></div>}
                  </div>
                ) : <p className="muted">KYC not submitted yet.</p>}
              </Card>
            </div>

            <PlanCard id={id!} d={d} onChange={reload} />

            <div className="grid-2">
              <Card title="BV">
                <table className="table">
                  <thead><tr><th></th><th className="r">This week</th><th className="r">This month</th><th className="r">Lifetime</th></tr></thead>
                  <tbody>
                    {[['Personal B2B', 'personal_b2b'], ['Team A', 'team_a'], ['Team B', 'team_b'], ['Personal B2C', 'personal_b2c'], ['B2C team', 'b2c_team']].map(([l, key]) => (
                      <tr key={key}><td>{l}</td><td className="r">{num(d.week[key])}</td><td className="r">{num(d.month?.[key])}</td><td className="r">{num(d.lifetime[key])}</td></tr>
                    ))}
                  </tbody>
                </table>
              </Card>
              <Card title="Recent orders">
                <table className="table">
                  <tbody>
                    {d.orders.map((o: any) => (
                      <tr key={o.id}><td><b>{o.order_no}</b><div className="muted small">{date(o.created_at)}</div></td><td><Badge value={o.plan} /></td><td className="r">{inr(o.total)}<div className="muted small">{num(o.total_bv)} BV</div></td><td><Badge value={o.status} /></td></tr>
                    ))}
                    {!d.orders.length && <tr><td className="muted">No orders yet.</td></tr>}
                  </tbody>
                </table>
              </Card>
            </div>

            <Card title="Earnings ledger">
              <div className="table-wrap">
                <table className="table">
                  <thead><tr><th>Date</th><th>Type</th><th>Note</th><th>Status</th><th className="r">Amount</th></tr></thead>
                  <tbody>
                    {d.earnings.map((e: any) => (
                      <tr key={e.id}><td>{dateTime(e.created_at)}</td><td>{label(e.type)}</td><td>{e.note}</td><td><Badge value={e.status} /></td><td className={`r ${e.amount < 0 ? 'red' : ''}`}>{inr(e.amount)}</td></tr>
                    ))}
                    {!d.earnings.length && <tr><td colSpan={5} className="muted">No earnings yet.</td></tr>}
                  </tbody>
                </table>
              </div>
            </Card>
          </>
        )}
      </Loadable>

      <Modal open={adj} onClose={() => setAdj(false)} title="Manual adjustment">
        <div className="form-grid">
          <Field label="Amount (negative to recover)"><input type="number" step="0.01" value={amount} onChange={(e) => setAmount(e.target.value)} /></Field>
          <Field label="Reason (shown to consultant)"><input value={note} onChange={(e) => setNote(e.target.value)} /></Field>
          <div className="form-actions">
            <button className="btn ghost" onClick={() => setAdj(false)}>Cancel</button>
            <button className="btn" disabled={busy || !amount || !note} onClick={async () => {
              if (await run(() => rpc('admin_add_adjustment', { p_consultant: id, p_amount: Number(amount), p_note: note }), 'Adjustment added')) { setAdj(false); setAmount(''); setNote(''); reload(); }
            }}>Save</button>
          </div>
        </div>
      </Modal>

      <Modal open={reject} onClose={() => setReject(false)} title="Reject KYC">
        <div className="form-grid">
          <Field label="What needs fixing?"><textarea rows={3} value={note} onChange={(e) => setNote(e.target.value)} /></Field>
          <div className="form-actions">
            <button className="btn ghost" onClick={() => setReject(false)}>Cancel</button>
            <button className="btn danger" disabled={!note} onClick={async () => {
              if (await run(() => rpc('admin_review_kyc', { p_consultant: id, p_approve: false, p_note: note }), 'KYC rejected')) { setReject(false); setNote(''); reload(); }
            }}>Reject</button>
          </div>
        </div>
      </Modal>
      <Modal open={pwOpen} onClose={() => setPwOpen(false)} title="Reset login password">
        <form className="form-grid" onSubmit={async (e) => {
          e.preventDefault();
          const ok = await run(() => callFunction('admin-create-user', { action: 'reset_password', consultant_id: id, password: pw }), 'Password changed. Share it with the consultant.');
          if (ok) { setPwOpen(false); setPw(''); }
        }}>
          <Field label="New password" hint={`They sign in with ${c?.phone ?? 'their mobile number'} and this password.`}>
            <input required minLength={8} value={pw} onChange={(e) => setPw(e.target.value)} />
          </Field>
          <div className="form-actions"><button type="button" className="btn ghost" onClick={() => setPwOpen(false)}>Cancel</button><button className="btn" disabled={busy}>Save</button></div>
        </form>
      </Modal>
    </Page>
  );
}

function PlanCard({ id, d, onChange }: { id: string; d: any; onChange: () => void }) {
  const isSuper = useAuth().admin?.role === 'super_admin';
  const { run, busy } = useAction();
  const { data: ranks } = useLoad(async () => (await supabase.from('ranks').select('id,name,percent').order('sort')).data ?? []);
  const c = d.consultant;
  return (
    <Card title="Plan status">
      <div className="grid-2">
        <div className="kv">
          <div><span>Rank</span><b>{d.rank ? `${d.rank.name} · ${d.rank.percent}%` : 'No rank yet'}</b></div>
          <div><span>Matching bonus</span><b>{d.matching.percent}% <span className="muted small">({d.matching.counted} counted directs: A {d.matching.a} / B {d.matching.b})</span></b></div>
          <div><span>Experience centre</span><b>{c.is_experience_centre ? 'Yes, shares the experience pool' : 'No'}</b></div>
        </div>
        <div className="form-grid">
          <label className="field"><span>Set rank manually</span>
            <select disabled={busy || !isSuper} value={c.rank_id ?? ''} onChange={(e) => run(() => rpc('admin_set_rank', { p_consultant: id, p_rank: e.target.value ? Number(e.target.value) : null }), 'Rank updated').then(onChange)}>
              <option value="">No rank</option>
              {(ranks ?? []).map((r: any) => <option key={r.id} value={r.id}>{r.name} ({r.percent}%)</option>)}
            </select>
          </label>
          <label className="check"><input type="checkbox" disabled={busy} checked={!!c.is_experience_centre}
            onChange={(e) => run(() => rpc('admin_set_experience_centre', { p_consultant: id, p_on: e.target.checked }), 'Updated').then(onChange)} /> Runs an Experience Centre</label>
        </div>
      </div>
    </Card>
  );
}

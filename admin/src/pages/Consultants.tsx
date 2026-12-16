import { FormEvent, useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { supabase, callFunction } from '../lib/supabase';
import { date, num, toCsv, download } from '../lib/format';
import { Badge, Field, Loadable, Modal, Page, Pager, useAction, useLoad, Empty } from '../components/ui';

const PAGE = 25;

export default function Consultants() {
  const [params, setParams] = useSearchParams();
  const [q, setQ] = useState('');
  const [page, setPage] = useState(0);
  const [adding, setAdding] = useState(false);
  const status = params.get('status') ?? '';
  const kyc = params.get('kyc') ?? '';

  const { data, loading, error, reload } = useLoad(async () => {
    let query = supabase
      .from('consultants')
      .select('id,code,full_name,phone,city,status,kyc_status,first_b2b_at,lifetime_matched_bv,joined_at,depth,leg,sponsor:sponsor_id(full_name,code)', { count: 'exact' })
      .order('joined_at', { ascending: false })
      .range(page * PAGE, page * PAGE + PAGE);
    if (status) query = query.eq('status', status);
    if (kyc) query = query.eq('kyc_status', kyc);
    if (q.trim()) {
      const s = q.trim().replace(/[%,]/g, '');
      query = query.or(`full_name.ilike.%${s}%,code.ilike.%${s}%,phone.ilike.%${s}%`);
    }
    const { data, error, count } = await query;
    if (error) throw error;
    return { rows: data ?? [], count: count ?? 0 };
  }, [page, status, kyc, q]);

  const rows = (data?.rows ?? []).slice(0, PAGE);
  const setFilter = (k: string, v: string) => {
    const p = new URLSearchParams(params);
    v ? p.set(k, v) : p.delete(k);
    setParams(p);
    setPage(0);
  };

  async function exportCsv() {
    const { data } = await supabase.from('consultants').select('code,full_name,phone,email,city,state,status,kyc_status,joined_at,first_b2b_at,lifetime_matched_bv').order('joined_at');
    download('consultants.csv', toCsv(data ?? []));
  }

  return (
    <Page
      title="Consultants"
      sub={data ? `${num(data.count)} matching` : undefined}
      actions={<>
        <button className="btn ghost" onClick={exportCsv}>Export CSV</button>
        <button className="btn" onClick={() => setAdding(true)}>Add consultant</button>
      </>}
    >
      <div className="filters">
        <input className="search" placeholder="Search name, ID or mobile" value={q} onChange={(e) => { setQ(e.target.value); setPage(0); }} />
        <select value={status} onChange={(e) => setFilter('status', e.target.value)}>
          <option value="">All statuses</option>
          {['pending', 'active', 'suspended', 'terminated'].map((s) => <option key={s}>{s}</option>)}
        </select>
        <select value={kyc} onChange={(e) => setFilter('kyc', e.target.value)}>
          <option value="">All KYC</option>
          {['not_submitted', 'submitted', 'verified', 'rejected'].map((s) => <option key={s} value={s}>{s.replace('_', ' ')}</option>)}
        </select>
      </div>

      <Loadable loading={loading} error={error}>
        {rows.length === 0 ? <Empty text="No consultants found. Start by adding the company root account." /> : (
          <div className="table-wrap">
            <table className="table">
              <thead><tr><th>Consultant</th><th>Mobile</th><th>Sponsor</th><th>Position</th><th>Status</th><th>KYC</th><th>Qualified</th><th className="r">Lifetime matched BV</th><th>Joined</th></tr></thead>
              <tbody>
                {rows.map((c: any) => (
                  <tr key={c.id}>
                    <td><Link to={`/consultants/${c.id}`}><b>{c.full_name}</b></Link><div className="muted small">{c.code}</div></td>
                    <td>{c.phone}</td>
                    <td>{c.sponsor ? <>{c.sponsor.full_name}<div className="muted small">{c.sponsor.code}</div></> : <span className="muted">Company root</span>}</td>
                    <td>{!c.sponsor ? 'Root' : !c.leg ? <span className="muted">Placed after KYC</span> : <>Level {c.depth} · <Badge value={c.leg} /></>}</td>
                    <td><Badge value={c.status} /></td>
                    <td><Badge value={c.kyc_status} /></td>
                    <td>{c.first_b2b_at ? date(c.first_b2b_at) : <span className="muted">No</span>}</td>
                    <td className="r">{num(c.lifetime_matched_bv)}</td>
                    <td>{date(c.joined_at)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <Pager page={page} setPage={setPage} hasMore={(data?.rows.length ?? 0) > PAGE} />
      </Loadable>

      <AddConsultant open={adding} onClose={() => setAdding(false)} onDone={() => { setAdding(false); reload(); }} />
    </Page>
  );
}

function AddConsultant({ open, onClose, onDone }: { open: boolean; onClose: () => void; onDone: () => void }) {
  const [f, setF] = useState({ kind: 'consultant', full_name: '', phone: '', email: '', password: '', sponsor_code: '', leg: '', city: '', state: 'Telangana', activate: true });
  const [sponsor, setSponsor] = useState<string>('');
  const { run, busy } = useAction();
  const set = (k: string, v: any) => setF((x) => ({ ...x, [k]: v }));

  async function checkSponsor(code: string) {
    set('sponsor_code', code.toUpperCase());
    if (code.length < 6) return setSponsor('');
    const { data } = await supabase.rpc('check_sponsor', { p_code: code });
    setSponsor(data?.ok ? `Sponsor: ${data.name}` : 'Sponsor not found');
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => callFunction('admin-create-user', f), 'Consultant created');
    if (ok) onDone();
  }

  return (
    <Modal open={open} onClose={onClose} title="Add consultant">
      <form onSubmit={submit} className="form-grid">
        <Field label="Account type">
          <select value={f.kind} onChange={(e) => set('kind', e.target.value)}>
            <option value="consultant">Consultant (under a sponsor)</option>
            <option value="root">Company root (top of the tree, only once)</option>
          </select>
        </Field>
        <Field label="Full name"><input value={f.full_name} onChange={(e) => set('full_name', e.target.value)} required /></Field>
        <Field label="Mobile (login ID)" hint="The consultant signs in with this mobile number and the password below."><input value={f.phone} onChange={(e) => set('phone', e.target.value)} required inputMode="tel" pattern="[0-9 +]{10,14}" /></Field>
        <Field label="Email (optional)"><input type="email" value={f.email} onChange={(e) => set('email', e.target.value)} /></Field>
        <Field label="Temporary password" hint="8+ characters. Share it with the consultant."><input value={f.password} onChange={(e) => set('password', e.target.value)} required minLength={8} /></Field>
        {f.kind === 'consultant' && (
          <>
            <Field label="Sponsor ID" hint={sponsor}><input value={f.sponsor_code} onChange={(e) => checkSponsor(e.target.value)} required /></Field>
            <Field label="Placement">
              <select value={f.leg} onChange={(e) => set('leg', e.target.value)}>
                <option value="">Sponsor's preference / weaker team</option>
                <option value="A">Team A</option>
                <option value="B">Team B</option>
              </select>
            </Field>
          </>
        )}
        <Field label="City"><input value={f.city} onChange={(e) => set('city', e.target.value)} /></Field>
        <Field label="State"><input value={f.state} onChange={(e) => set('state', e.target.value)} /></Field>
        <label className="check"><input type="checkbox" checked={f.activate} onChange={(e) => set('activate', e.target.checked)} /> Activate immediately</label>
        <div className="form-actions"><button type="button" className="btn ghost" onClick={onClose}>Cancel</button><button className="btn" disabled={busy}>{busy ? 'Creating...' : 'Create'}</button></div>
      </form>
    </Modal>
  );
}

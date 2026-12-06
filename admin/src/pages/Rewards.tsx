import { useState } from 'react';
import { Link } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { date, inr, num } from '../lib/format';
import { Badge, Card, Empty, Loadable, Page, useAction, useLoad } from '../components/ui';
import { CrudTable } from '../components/CrudTable';
import { useAuth } from '../lib/auth';

export default function Rewards() {
  const ro = useAuth().admin?.role !== 'super_admin';
  const { run, busy } = useAction();
  const [state, setState] = useState('qualified');
  const { data, loading, error, reload } = useLoad(async () => {
    let q = supabase.from('consultant_achievements').select('*, c:consultant_id(full_name,code,lifetime_matched_bv), a:achievement_id(title,reward_amount,reward_item,is_car_down_payment)').order('qualified_at', { ascending: false }).limit(200);
    if (state) q = q.eq('state', state);
    return (await q).data ?? [];
  }, [state]);

  const decide = (id: number, s: string) => {
    const note = s === 'rejected' ? prompt('Reason') : null;
    if (s === 'rejected' && !note) return;
    run(() => rpc('admin_decide_achievement', { p_id: id, p_state: s, p_note: note }), 'Updated').then(reload);
  };

  return (
    <Page title="Rewards & achievements" sub="Achievements qualify on lifetime matched BV during weekly closing. Approve to credit the cash reward; the car down payment unlocks EMI support.">
      <Card title="Qualified consultants" actions={
        <select value={state} onChange={(e) => setState(e.target.value)}>
          <option value="">All</option>{['qualified', 'approved', 'delivered', 'rejected'].map((s) => <option key={s}>{s}</option>)}
        </select>}>
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty text="Nobody in this state." /> : (
            <table className="table">
              <thead><tr><th>Consultant</th><th>Achievement</th><th className="r">Lifetime BV</th><th>Qualified</th><th>State</th><th></th></tr></thead>
              <tbody>
                {data.map((r: any) => (
                  <tr key={r.id}>
                    <td><Link to={`/consultants/${r.consultant_id}`}>{r.c.full_name}</Link><div className="muted small">{r.c.code}</div></td>
                    <td><b>{r.a.title}</b><div className="muted small">{r.a.reward_item} · {inr(r.a.reward_amount)}{r.a.is_car_down_payment && ' · unlocks EMI'}</div></td>
                    <td className="r">{num(r.c.lifetime_matched_bv)}</td>
                    <td>{date(r.qualified_at)}</td>
                    <td><Badge value={r.state} /></td>
                    <td className="r"><div className="row gap end">
                      {r.state === 'qualified' && <><button className="btn sm" disabled={busy} onClick={() => decide(r.id, 'approved')}>Approve</button><button className="btn danger ghost sm" disabled={busy} onClick={() => decide(r.id, 'rejected')}>Reject</button></>}
                      {r.state === 'approved' && <button className="btn ghost sm" disabled={busy} onClick={() => decide(r.id, 'delivered')}>Mark delivered</button>}
                    </div></td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Loadable>
      </Card>
      <Card>
        <CrudTable readOnly={ro} table="achievements" title="Achievement" order="sort" defaults={{ is_active: true, reward_amount: 0, sort: 0, is_car_down_payment: false }} cols={[
          { key: 'image_url', label: 'Image', type: 'image' },
          { key: 'title', label: 'Title', required: true },
          { key: 'required_bv', label: 'Lifetime matched BV needed', type: 'number', required: true, render: (r) => num(r.required_bv) },
          { key: 'reward_item', label: 'Reward' },
          { key: 'reward_amount', label: 'Cash credit (Rs)', type: 'number', render: (r) => inr(r.reward_amount) },
          { key: 'is_car_down_payment', label: 'Car down payment (unlocks EMI)', type: 'bool' },
          { key: 'is_active', label: 'Active', type: 'bool' },
          { key: 'sort', label: 'Sort', type: 'number', hideInTable: true },
          { key: 'description', label: 'Description', type: 'textarea', hideInTable: true },
        ]} />
      </Card>
      <Card>
        <CrudTable readOnly={ro} table="emi_slabs" title="EMI slab" order="required_bv" defaults={{ is_active: true }} cols={[
          { key: 'title', label: 'Title', required: true },
          { key: 'required_bv', label: 'Monthly matched BV needed', type: 'number', required: true, render: (r) => num(r.required_bv) },
          { key: 'amount', label: 'EMI support (Rs)', type: 'number', required: true, render: (r) => inr(r.amount) },
          { key: 'is_active', label: 'Active', type: 'bool' },
        ]} />
      </Card>
    </Page>
  );
}

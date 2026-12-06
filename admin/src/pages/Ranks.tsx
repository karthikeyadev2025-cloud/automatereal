import { Link } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { num } from '../lib/format';
import { Card, Loadable, Page, useAction, useLoad } from '../components/ui';
import { CrudTable } from '../components/CrudTable';
import { useAuth } from '../lib/auth';

export default function Ranks() {
  const ro = useAuth().admin?.role !== 'super_admin';
  const { run, busy } = useAction();
  const { data, loading, error, reload } = useLoad(async () => {
    const { data } = await supabase.from('consultants').select('rank_id, ranks:rank_id(name,percent,sort)').not('rank_id', 'is', null);
    const counts: Record<string, { name: string; percent: number; sort: number; n: number }> = {};
    (data ?? []).forEach((c: any) => {
      const k = c.ranks.name;
      counts[k] = counts[k] ?? { ...c.ranks, n: 0 };
      counts[k].n++;
    });
    return Object.values(counts).sort((a, b) => a.sort - b.sort);
  });

  return (
    <Page
      title="Ranks"
      sub="Team difference income on B2C BV. Each consultant earns their rank % minus the highest % already paid to someone below them in the sponsor line."
      actions={<button className="btn ghost" disabled={busy} onClick={() => run(async () => {
        const n = await rpc<number>('evaluate_all_ranks', {});
        alert(`${n} consultant(s) promoted`);
      }).then(reload)}>Recalculate ranks now</button>}
    >
      <Card>
        <CrudTable readOnly={ro} table="ranks" title="Rank" order="sort" defaults={{ window_months: 3, is_active: true }} cols={[
          { key: 'sort', label: 'Order', type: 'number', required: true },
          { key: 'code', label: 'Code', required: true, hint: 'Short code, e.g. TM, DIR' },
          { key: 'name', label: 'Name', required: true },
          { key: 'percent', label: 'Rank %', type: 'number', required: true, render: (r) => `${r.percent}%` },
          { key: 'required_bv', label: 'Personal + team B2C BV needed', type: 'number', required: true, render: (r) => num(r.required_bv) },
          { key: 'window_months', label: 'Within (months)', type: 'number', required: true },
          { key: 'is_active', label: 'Active', type: 'bool' },
        ]} />
      </Card>
      <Card title="Consultants by rank">
        <Loadable loading={loading} error={error}>
          {!data?.length ? <p className="muted">No ranked consultants yet. Ranks are checked automatically at every monthly closing.</p> : (
            <table className="table">
              <tbody>{data.map((r) => <tr key={r.name}><td><b>{r.name}</b> · {r.percent}%</td><td className="r">{num(r.n)}</td></tr>)}</tbody>
            </table>
          )}
          <p className="muted small">To set a rank by hand, open the consultant in <Link to="/consultants">Consultants</Link>.</p>
        </Loadable>
      </Card>
    </Page>
  );
}

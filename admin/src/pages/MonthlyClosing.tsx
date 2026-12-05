import { useState } from 'react';
import { rpc, supabase } from '../lib/supabase';
import { dateTime, inr, num } from '../lib/format';
import { Card, Empty, Field, Loadable, Page, useAction, useLoad } from '../components/ui';

export default function MonthlyClosing() {
  const { run, busy } = useAction();
  const prev = (() => { const d = new Date(); d.setDate(1); d.setMonth(d.getMonth() - 1); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`; })();
  const [month, setMonth] = useState(prev);
  const { data, loading, error, reload } = useLoad(async () => (await supabase.from('monthly_closings').select('*').order('month', { ascending: false }).limit(36)).data ?? []);

  return (
    <Page title="Monthly closing" sub="Performance bonus, rank upgrades, royalty pool and experience centre pool. Runs automatically on the 2nd of every month at 00:45 IST.">
      <Card title="Close a month manually">
        <div className="row gap end">
          <Field label="Month"><input type="month" value={month} onChange={(e) => setMonth(e.target.value)} /></Field>
          <button className="btn" disabled={busy} onClick={() => confirm(`Close ${month}? This cannot be undone.`) && run(async () => {
            const r = await rpc('close_month', { p_month: `${month}-01` });
            alert(`Closed. Performance ${inr(r.performance.amount)}, ${r.rank_upgrades} promotion(s), royalty ${inr(r.royalty.pool)}, experience ${inr(r.experience.pool)}`);
          }).then(reload)}>Run monthly closing</button>
        </div>
      </Card>
      <Card title="History">
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty text="No month closed yet." /> : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Month</th><th className="r">Performance bonus</th><th className="r">Promotions</th><th className="r">Royalty pool</th><th className="r">Experience pool</th><th>Closed</th></tr></thead>
                <tbody>
                  {data.map((m: any) => {
                    const t = m.totals ?? {};
                    return (
                      <tr key={m.id}>
                        <td><b>{new Date(m.month).toLocaleDateString('en-IN', { month: 'long', year: 'numeric' })}</b></td>
                        <td className="r">{inr(t.performance?.amount)}<div className="muted small">{num(t.performance?.consultants)} consultants</div></td>
                        <td className="r">{num(t.rank_upgrades)}</td>
                        <td className="r">{inr(t.royalty?.pool)}<div className="muted small">{num(t.royalty?.members)} × {inr(t.royalty?.share)} · on {num(t.royalty?.basis_bv)} BV</div></td>
                        <td className="r">{inr(t.experience?.pool)}<div className="muted small">{num(t.experience?.members)} × {inr(t.experience?.share)} · on {num(t.experience?.basis_bv)} BV</div></td>
                        <td>{dateTime(m.closed_at)}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </Loadable>
      </Card>
    </Page>
  );
}

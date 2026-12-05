import { useState } from 'react';
import { Link } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { date, dateTime, download, inr, mondayOf, num, toCsv } from '../lib/format';
import { Card, Empty, Field, Loadable, Modal, Page, useAction, useLoad } from '../components/ui';

export default function Closings() {
  const { run, busy } = useAction();
  const lastMonday = (() => { const d = new Date(); d.setDate(d.getDate() - 7); return mondayOf(d); })();
  const [week, setWeek] = useState(lastMonday);
  const [view, setView] = useState<any>(null);
  const { data, loading, error, reload } = useLoad(async () => (await supabase.from('weekly_closings').select('*').order('week_start', { ascending: false }).limit(52)).data ?? []);

  return (
    <Page title="Weekly matching" sub="Monday to Sunday. Matches Team A against Team B (with carry forward) at 8 / 10 / 12% by number of direct sponsors. Runs automatically every Monday 00:30 IST.">
      <Card title="Close a week manually">
        <div className="row gap end">
          <Field label="Week starting (Monday)"><input type="date" value={week} onChange={(e) => setWeek(mondayOf(new Date(e.target.value)))} /></Field>
          <button className="btn" disabled={busy} onClick={() => confirm(`Close week ${week}? This cannot be undone.`) && run(async () => {
            const r = await rpc('close_week', { p_week_start: week });
            alert(`Closed: ${r.consultants} consultants, ${num(r.matched)} matched BV, ${inr(r.income)} income`);
          }).then(reload)}>Run closing</button>
        </div>
      </Card>
      <Card title="History">
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty text="No weeks closed yet." /> : (
            <table className="table">
              <thead><tr><th>Week</th><th className="r">Consultants</th><th className="r">Matched BV</th><th className="r">Income</th><th>Closed at</th><th></th></tr></thead>
              <tbody>
                {data.map((w: any) => (
                  <tr key={w.id}>
                    <td><b>{date(w.week_start)} – {date(w.week_end)}</b></td>
                    <td className="r">{num(w.consultants)}</td>
                    <td className="r">{num(w.total_matched)}</td>
                    <td className="r">{inr(w.total_income)}</td>
                    <td>{dateTime(w.closed_at)}</td>
                    <td className="r"><button className="btn ghost sm" onClick={() => setView(w)}>Details</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Loadable>
      </Card>
      {view && <ClosingDetail closing={view} onClose={() => setView(null)} />}
    </Page>
  );
}

function ClosingDetail({ closing, onClose }: { closing: any; onClose: () => void }) {
  const { data, loading, error } = useLoad(async () =>
    (await supabase.from('binary_matches').select('*, c:consultant_id(full_name,code)').eq('closing_id', closing.id).order('income', { ascending: false })).data ?? []);
  return (
    <Modal open wide title={`Week ${date(closing.week_start)} – ${date(closing.week_end)}`} onClose={onClose}>
      <div className="row end"><button className="btn ghost sm" onClick={() => download(`closing-${closing.week_start}.csv`, toCsv((data ?? []).map((m: any) => ({
        code: m.c.code, name: m.c.full_name, week_a: m.week_a, week_b: m.week_b, prev_carry_a: m.prev_carry_a, prev_carry_b: m.prev_carry_b,
        matched: m.matched, income: m.income, capped: m.capped, new_carry_a: m.new_carry_a, new_carry_b: m.new_carry_b, qualified: m.qualified,
      }))))}>Export CSV</button></div>
      <Loadable loading={loading} error={error}>
        <div className="table-wrap">
          <table className="table">
            <thead><tr><th>Consultant</th><th className="r">A (+carry)</th><th className="r">B (+carry)</th><th className="r">Matched</th><th className="r">Income</th><th className="r">Carry A / B</th></tr></thead>
            <tbody>
              {(data ?? []).map((m: any) => (
                <tr key={m.id}>
                  <td><Link to={`/consultants/${m.consultant_id}`}>{m.c.full_name}</Link><div className="muted small">{m.c.code}{!m.qualified && ' · not qualified'}</div></td>
                  <td className="r">{num(m.week_a)} <span className="muted">+{num(m.prev_carry_a)}</span></td>
                  <td className="r">{num(m.week_b)} <span className="muted">+{num(m.prev_carry_b)}</span></td>
                  <td className="r">{num(m.matched)}</td>
                  <td className="r">{inr(m.income)}{m.capped && <div className="small amber">capped</div>}</td>
                  <td className="r">{num(m.new_carry_a)} / {num(m.new_carry_b)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Loadable>
    </Modal>
  );
}

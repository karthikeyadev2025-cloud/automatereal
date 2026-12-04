import { Link } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { inr, num, date } from '../lib/format';
import { Card, Loadable, Page, Stat, useLoad } from '../components/ui';

export default function Dashboard() {
  const { data: d, loading, error } = useLoad(() => rpc('admin_dashboard'));

  const series: { day: string; value: number; bv: number }[] = d?.sales_series ?? [];
  const max = Math.max(1, ...series.map((s) => Number(s.value)));

  return (
    <Page title="Dashboard" sub={d ? `Week ${date(d.week.start)} – ${date(d.week.end)}` : undefined}>
      <Loadable loading={loading} error={error}>
        {d && (
          <>
            <div className="stats-grid">
              <Stat label="Total consultants" value={num(d.consultants.total)} hint={`${d.consultants.joined_today} joined today`} tone="navy" />
              <Stat label="Active" value={num(d.consultants.active)} hint={`${d.consultants.qualified} qualified (first B2B done)`} tone="teal" />
              <Stat label="Sales today" value={inr(d.orders.today_value)} hint={`Month ${inr(d.orders.month_value)}`} />
              <Stat label="BV this month" value={num(d.orders.month_bv)} hint={`This week personal BV ${num(d.week.personal_bv)}`} />
              <Stat label="Payable balance" value={inr(d.liability.confirmed_unpaid)} hint={`Reserved ${inr(d.liability.reserved)}`} tone="amber" />
              <Stat label="Paid till date" value={inr(d.liability.paid)} />
            </div>

            <div className="grid-3">
              <Card title="Action queue">
                <ul className="queue">
                  <li><Link to="/orders?status=pending">Orders awaiting payment check</Link><b>{d.orders.pending}</b></li>
                  <li><Link to="/consultants?kyc=submitted">KYC to review</Link><b>{d.consultants.kyc_pending}</b></li>
                  <li><Link to="/consultants?status=pending">Pending consultants</Link><b>{d.consultants.pending}</b></li>
                  <li><Link to="/emi">EMI claims to decide</Link><b>{d.queues.emi_pending}</b></li>
                  <li><Link to="/rewards">Achievements to approve</Link><b>{d.queues.achievements_pending}</b></li>
                  <li><Link to="/payouts">Open payout batches</Link><b>{d.queues.payout_batches_open}</b></li>
                  <li><Link to="/leads">New website leads</Link><b>{d.queues.leads_new}</b></li>
                </ul>
              </Card>

              <Card title="Sales, last 14 days" className="span-2">
                <div className="bars">
                  {series.map((s) => (
                    <div key={s.day} className="bar-col" title={`${date(s.day)}: ${inr(s.value)} · ${num(s.bv)} BV`}>
                      <div className="bar" style={{ height: `${(Number(s.value) / max) * 100}%` }} />
                      <span>{new Date(s.day).getDate()}</span>
                    </div>
                  ))}
                </div>
              </Card>
            </div>

            <div className="grid-2">
              <Card title="Last weekly closing" actions={<Link className="btn ghost sm" to="/closings">Open</Link>}>
                {d.last_closing ? (
                  <div className="kv">
                    <div><span>Week</span><b>{date(d.last_closing.week_start)} – {date(d.last_closing.week_end)}</b></div>
                    <div><span>Consultants processed</span><b>{num(d.last_closing.consultants)}</b></div>
                    <div><span>Matched BV</span><b>{num(d.last_closing.total_matched)}</b></div>
                    <div><span>Team matching income</span><b>{inr(d.last_closing.total_income)}</b></div>
                  </div>
                ) : <p className="muted">No week closed yet. Closing runs automatically every Monday 00:30 IST.</p>}
              </Card>
              <Card title="Top earners this month">
                {d.top_earners.length ? (
                  <table className="table">
                    <tbody>
                      {d.top_earners.map((t: any) => (
                        <tr key={t.code}><td><b>{t.full_name}</b><div className="muted small">{t.code}</div></td><td className="r">{inr(t.amount)}</td></tr>
                      ))}
                    </tbody>
                  </table>
                ) : <p className="muted">No earnings yet this month.</p>}
              </Card>
            </div>
          </>
        )}
      </Loadable>
    </Page>
  );
}

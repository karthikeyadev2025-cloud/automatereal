import { Link } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { dateTime } from '../lib/format';
import { Badge, Card, Empty, Loadable, Page, useLoad } from '../components/ui';

type Acc = { id: string; code: string; name: string; phone: string; status: string; sponsor: string | null; joined_at: string };
type Group = { reason: string; value: string; accounts: Acc[] };

export default function Duplicates() {
  const { data, loading, error } = useLoad(async () => {
    const { data, error } = await supabase.rpc('admin_duplicate_accounts');
    if (error) throw error;
    return (data ?? []) as Group[];
  }, []);

  return (
    <Page title="Duplicate check" sub="Consultant accounts that share a PAN, bank account, UPI, email, or name with Aadhaar. Review them before approving KYC or releasing payouts.">
      <Loadable loading={loading} error={error}>
        {!data?.length ? <Card><Empty text="No duplicate accounts found." /></Card> : data.map((g, i) => (
          <Card key={i} title={`${g.reason} · ${g.accounts.length} accounts`}>
            <p className="muted small">{g.value}</p>
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Consultant</th><th>Mobile</th><th>Sponsor</th><th>Status</th><th>Joined</th></tr></thead>
                <tbody>
                  {g.accounts.map((a) => (
                    <tr key={a.id}>
                      <td><Link to={`/consultants/${a.id}`}>{a.name}</Link> <span className="muted small">{a.code}</span></td>
                      <td>{a.phone}</td>
                      <td>{a.sponsor ?? '—'}</td>
                      <td><Badge value={a.status} /></td>
                      <td className="small">{dateTime(a.joined_at)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </Card>
        ))}
      </Loadable>
    </Page>
  );
}

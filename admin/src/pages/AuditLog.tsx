import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { dateTime } from '../lib/format';
import { Card, Empty, Loadable, Page, Pager, useLoad } from '../components/ui';

const PAGE = 50;

export default function AuditLog() {
  const [page, setPage] = useState(0);
  const { data, loading, error } = useLoad(async () => {
    const [{ data: rows }, { data: admins }] = await Promise.all([
      supabase.from('audit_log').select('*').order('created_at', { ascending: false }).range(page * PAGE, page * PAGE + PAGE),
      supabase.from('admins').select('user_id,full_name'),
    ]);
    const names = Object.fromEntries((admins ?? []).map((a: any) => [a.user_id, a.full_name]));
    return (rows ?? []).map((r: any) => ({ ...r, who: names[r.actor_id] ?? (r.actor_id ? 'Consultant / system' : 'Scheduled job') }));
  }, [page]);

  return (
    <Page title="Audit log" sub="Every money-affecting admin action is recorded here.">
      <Card>
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty /> : (
            <table className="table">
              <thead><tr><th>When</th><th>Who</th><th>Action</th><th>Record</th><th>Detail</th></tr></thead>
              <tbody>
                {data.slice(0, PAGE).map((r: any) => (
                  <tr key={r.id}>
                    <td>{dateTime(r.created_at)}</td><td>{r.who}</td><td><code>{r.action}</code></td>
                    <td className="muted small">{r.entity} {r.entity_id}</td>
                    <td className="small wrap-text">{r.detail ? JSON.stringify(r.detail) : ''}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
          <Pager page={page} setPage={setPage} hasMore={(data?.length ?? 0) > PAGE} />
        </Loadable>
      </Card>
    </Page>
  );
}

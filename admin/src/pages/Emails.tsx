import { useState } from 'react';
import { callFunction, supabase } from '../lib/supabase';
import { dateTime } from '../lib/format';
import { Badge, Card, Empty, Loadable, Page, useAction, useLoad } from '../components/ui';

export default function Emails() {
  const { run, busy } = useAction();
  const [status, setStatus] = useState('');
  const { data, loading, error, reload } = useLoad(async () => {
    let q = supabase.from('email_outbox').select('*').order('id', { ascending: false }).limit(300);
    if (status) q = q.eq('status', status);
    const { data, error } = await q;
    if (error) throw error;
    return data ?? [];
  }, [status]);

  const send = (id: number) => run(() => callFunction('send-email', { id, force: true }), 'Email sent').then(reload);

  return (
    <Page title="Emails" sub="Quotes and tax invoices emailed to DVE Automation (and clients) through Resend.">
      <Card actions={<select value={status} onChange={(e) => setStatus(e.target.value)}>
        <option value="">All</option><option value="queued">Queued</option><option value="sent">Sent</option><option value="failed">Failed</option>
      </select>}>
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty text="No emails yet." /> : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>When</th><th>Subject</th><th>To</th><th>Status</th><th /></tr></thead>
                <tbody>
                  {data.map((m: any) => (
                    <tr key={m.id}>
                      <td>{dateTime(m.created_at)}</td>
                      <td className="wrap-text">{m.subject}</td>
                      <td className="wrap-text small">{(m.recipients ?? []).join(', ')}</td>
                      <td><Badge value={m.status === 'sent' ? 'paid' : m.status === 'failed' ? 'rejected' : 'pending'} /> <span className="small">{m.status}</span>
                        {m.error && <div className="muted small">{m.error}</div>}{m.sent_at && <div className="muted small">{dateTime(m.sent_at)}</div>}</td>
                      <td className="r"><button className="btn ghost sm" disabled={busy} onClick={() => send(m.id)}>{m.status === 'sent' ? 'Send again' : 'Send now'}</button></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Loadable>
      </Card>
    </Page>
  );
}

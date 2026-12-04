import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { dateTime, download, toCsv } from '../lib/format';
import { Badge, Card, Empty, Loadable, Page, useAction, useLoad } from '../components/ui';

export default function Leads() {
  const { run } = useAction();
  const [status, setStatus] = useState('');
  const { data, loading, error, reload } = useLoad(async () => {
    let q = supabase.from('leads').select('*').order('created_at', { ascending: false }).limit(300);
    if (status) q = q.eq('status', status);
    return (await q).data ?? [];
  }, [status]);

  const update = (id: number, patch: Record<string, unknown>) =>
    run(async () => { const { error } = await supabase.from('leads').update(patch).eq('id', id); if (error) throw error; }, 'Updated').then(reload);

  return (
    <Page title="Dealership leads" sub="Enquiries from the website form."
      actions={<button className="btn ghost" onClick={() => download('leads.csv', toCsv(data ?? []))}>Export CSV</button>}>
      <Card actions={<select value={status} onChange={(e) => setStatus(e.target.value)}><option value="">All</option>{['new', 'contacted', 'converted', 'closed'].map((s) => <option key={s}>{s}</option>)}</select>}>
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty text="No enquiries yet." /> : (
            <div className="table-wrap">
              <table className="table">
                <thead><tr><th>Received</th><th>Name</th><th>Contact</th><th>Message</th><th>Status</th><th>Notes</th></tr></thead>
                <tbody>
                  {data.map((l: any) => (
                    <tr key={l.id}>
                      <td>{dateTime(l.created_at)}</td>
                      <td><b>{l.full_name}</b><div className="muted small">{l.address}</div></td>
                      <td><a href={`tel:${l.phone}`}>{l.phone}</a><div className="small"><a href={`https://wa.me/91${String(l.phone).replace(/\D/g, '').slice(-10)}`} target="_blank" rel="noreferrer">WhatsApp</a></div><div className="muted small">{l.email}</div></td>
                      <td className="wrap-text">{l.message}</td>
                      <td>
                        <Badge value={l.status} />
                        <select className="sm" value={l.status} onChange={(e) => update(l.id, { status: e.target.value })}>
                          {['new', 'contacted', 'converted', 'closed'].map((s) => <option key={s}>{s}</option>)}
                        </select>
                      </td>
                      <td><input className="sm" defaultValue={l.notes ?? ''} onBlur={(e) => e.target.value !== (l.notes ?? '') && update(l.id, { notes: e.target.value })} placeholder="Add note" /></td>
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

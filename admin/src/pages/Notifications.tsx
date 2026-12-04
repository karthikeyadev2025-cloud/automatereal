import { FormEvent, useState } from 'react';
import { rpc, supabase } from '../lib/supabase';
import { dateTime } from '../lib/format';
import { Card, Empty, Field, Loadable, Page, useAction, useLoad } from '../components/ui';

export default function Notifications() {
  const { run, busy } = useAction();
  const [f, setF] = useState({ title: '', body: '', code: '' });
  const { data, loading, error, reload } = useLoad(async () =>
    (await supabase.from('notifications').select('*, c:consultant_id(full_name,code)').order('created_at', { ascending: false }).limit(100)).data ?? []);

  async function send(e: FormEvent) {
    e.preventDefault();
    let consultant: string | null = null;
    if (f.code.trim()) {
      const { data } = await supabase.from('consultants').select('id').eq('code', f.code.trim().toUpperCase()).maybeSingle();
      if (!data) return alert('Consultant ID not found');
      consultant = data.id;
    }
    const ok = await run(() => rpc('admin_broadcast', { p_title: f.title, p_body: f.body, p_consultant: consultant }), 'Notification sent');
    if (ok) { setF({ title: '', body: '', code: '' }); reload(); }
  }

  return (
    <Page title="Notifications" sub="Push notifications to the consultant app. Leave the consultant ID empty to send to everyone.">
      <Card title="Send">
        <form className="form-grid" onSubmit={send}>
          <Field label="Title"><input value={f.title} onChange={(e) => setF({ ...f, title: e.target.value })} required maxLength={60} /></Field>
          <Field label="Message"><textarea rows={3} value={f.body} onChange={(e) => setF({ ...f, body: e.target.value })} required maxLength={240} /></Field>
          <Field label="Consultant ID (optional)"><input value={f.code} onChange={(e) => setF({ ...f, code: e.target.value })} placeholder="Everyone" /></Field>
          <div className="form-actions"><button className="btn" disabled={busy}>Send</button></div>
        </form>
      </Card>
      <Card title="Recent">
        <Loadable loading={loading} error={error}>
          {!data?.length ? <Empty /> : (
            <table className="table">
              <thead><tr><th>Created</th><th>To</th><th>Title</th><th>Message</th><th>Pushed</th></tr></thead>
              <tbody>
                {data.map((n: any) => (
                  <tr key={n.id}>
                    <td>{dateTime(n.created_at)}</td>
                    <td>{n.c ? `${n.c.full_name} (${n.c.code})` : <b>Everyone</b>}</td>
                    <td><b>{n.title}</b></td>
                    <td className="wrap-text">{n.body}</td>
                    <td>{n.sent_at ? dateTime(n.sent_at) : <span className="muted">—</span>}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </Loadable>
      </Card>
    </Page>
  );
}

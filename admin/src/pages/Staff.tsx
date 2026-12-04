import { FormEvent, useState } from 'react';
import { callFunction, supabase } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { date } from '../lib/format';
import { Badge, Card, Field, Loadable, Modal, Page, useAction, useLoad } from '../components/ui';

export default function Staff() {
  const { admin } = useAuth();
  const { run, busy } = useAction();
  const [adding, setAdding] = useState(false);
  const [f, setF] = useState({ full_name: '', email: '', password: '', role: 'admin' });
  const { data, loading, error, reload } = useLoad(async () => (await supabase.from('admins').select('*').order('created_at')).data ?? []);
  const isSuper = admin?.role === 'super_admin';

  async function add(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => callFunction('admin-create-user', { kind: 'admin', ...f }), 'Staff account created');
    if (ok) { setAdding(false); setF({ full_name: '', email: '', password: '', role: 'admin' }); reload(); }
  }

  const toggle = (u: any) => run(async () => {
    const { error } = await supabase.from('admins').update({ is_active: !u.is_active }).eq('user_id', u.user_id);
    if (error) throw error;
  }, 'Updated').then(reload);

  return (
    <Page title="Staff" sub="Admin panel users." actions={isSuper && <button className="btn" onClick={() => setAdding(true)}>Add staff</button>}>
      <Card>
        <Loadable loading={loading} error={error}>
          <table className="table">
            <thead><tr><th>Name</th><th>Email</th><th>Role</th><th>Status</th><th>Added</th><th></th></tr></thead>
            <tbody>
              {(data ?? []).map((u: any) => (
                <tr key={u.user_id}>
                  <td><b>{u.full_name}</b></td><td>{u.email}</td><td>{u.role.replace('_', ' ')}</td>
                  <td><Badge value={u.is_active ? 'active' : 'suspended'} /></td><td>{date(u.created_at)}</td>
                  <td className="r">{isSuper && u.user_id !== admin?.user_id && <button className="btn ghost sm" disabled={busy} onClick={() => toggle(u)}>{u.is_active ? 'Disable' : 'Enable'}</button>}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </Loadable>
      </Card>
      <Modal open={adding} onClose={() => setAdding(false)} title="Add staff">
        <form className="form-grid" onSubmit={add}>
          <Field label="Full name"><input required value={f.full_name} onChange={(e) => setF({ ...f, full_name: e.target.value })} /></Field>
          <Field label="Email"><input required type="email" value={f.email} onChange={(e) => setF({ ...f, email: e.target.value })} /></Field>
          <Field label="Temporary password"><input required minLength={8} value={f.password} onChange={(e) => setF({ ...f, password: e.target.value })} /></Field>
          <Field label="Role">
            <select value={f.role} onChange={(e) => setF({ ...f, role: e.target.value })}>
              <option value="admin">Admin</option><option value="finance">Finance</option><option value="support">Support</option><option value="super_admin">Super admin</option>
            </select>
          </Field>
          <div className="form-actions"><button type="button" className="btn ghost" onClick={() => setAdding(false)}>Cancel</button><button className="btn" disabled={busy}>Create</button></div>
        </form>
      </Modal>
    </Page>
  );
}

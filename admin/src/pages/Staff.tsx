import { FormEvent, useState } from 'react';
import { callFunction, supabase } from '../lib/supabase';
import { isDveRole, useAuth } from '../lib/auth';
import { date } from '../lib/format';
import { Badge, Card, Field, Loadable, Modal, Page, useAction, useLoad } from '../components/ui';

export default function Staff() {
  const { admin } = useAuth();
  const { run, busy } = useAction();
  const [adding, setAdding] = useState(false);
  const isSuper = admin?.role === 'super_admin';
  const isDveHead = admin?.role === 'dve_admin';
  const blank = { full_name: '', email: '', password: '', role: isDveHead ? 'dve_staff' : 'admin' };
  const [f, setF] = useState(blank);
  const [reset, setReset] = useState<any>(null);
  const [pw, setPw] = useState('');
  const { data, loading, error, reload } = useLoad(async () => {
    let q = supabase.from('admins').select('*').order('created_at');
    if (isDveHead) q = q.in('role', ['dve_admin', 'dve_staff']);
    return (await q).data ?? [];
  });
  const canManage = (u: any) => u.user_id !== admin?.user_id && (isSuper || (isDveHead && u.role === 'dve_staff'));

  async function add(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => callFunction('admin-create-user', { kind: 'admin', ...f }), 'Staff account created');
    if (ok) { setAdding(false); setF(blank); reload(); }
  }

  const toggle = (u: any) => run(async () => {
    const { error } = await supabase.rpc('dve_set_staff_active', { p_user: u.user_id, p_active: !u.is_active });
    if (error) throw error;
  }, 'Updated').then(reload);

  async function doReset(e: FormEvent) {
    e.preventDefault();
    const ok = await run(() => callFunction('admin-create-user', { action: 'reset_password', user_id: reset.user_id, password: pw }), 'Password changed');
    if (ok) { setReset(null); setPw(''); }
  }

  return (
    <Page title={isDveHead ? 'DVE team' : 'Staff'} sub={isDveHead ? 'Logins for your dispatch team.' : 'Admin panel users, including DVE Automation logins.'}
      actions={(isSuper || isDveHead) && <button className="btn" onClick={() => setAdding(true)}>{isDveHead ? 'Add team member' : 'Add staff'}</button>}>
      <Card>
        <Loadable loading={loading} error={error}>
          <table className="table">
            <thead><tr><th>Name</th><th>Email</th><th>Role</th><th>Status</th><th>Added</th><th></th></tr></thead>
            <tbody>
              {(data ?? []).map((u: any) => (
                <tr key={u.user_id}>
                  <td><b>{u.full_name}</b></td><td>{u.email}</td><td>{isDveRole(u.role) ? (u.role === 'dve_admin' ? 'DVE head' : 'DVE staff') : u.role.replace('_', ' ')}</td>
                  <td><Badge value={u.is_active ? 'active' : 'suspended'} /></td><td>{date(u.created_at)}</td>
                  <td className="r nowrap">{canManage(u) && <>
                    <button className="btn ghost sm" disabled={busy} onClick={() => setReset(u)}>Password</button>{' '}
                    <button className="btn ghost sm" disabled={busy} onClick={() => toggle(u)}>{u.is_active ? 'Disable' : 'Enable'}</button>
                  </>}</td>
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
            <select value={f.role} onChange={(e) => setF({ ...f, role: e.target.value })} disabled={isDveHead}>
              {isDveHead ? <option value="dve_staff">DVE staff</option> : <>
                <option value="admin">Admin</option><option value="finance">Finance</option><option value="support">Support</option><option value="super_admin">Super admin</option>
                <option value="dve_admin">DVE Automation head (dispatch panel, can add DVE staff)</option><option value="dve_staff">DVE Automation staff (dispatch only)</option>
              </>}
            </select>
          </Field>
          <div className="form-actions"><button type="button" className="btn ghost" onClick={() => setAdding(false)}>Cancel</button><button className="btn" disabled={busy}>Create</button></div>
        </form>
      </Modal>
      <Modal open={!!reset} onClose={() => setReset(null)} title={`New password for ${reset?.full_name ?? ''}`}>
        <form className="form-grid" onSubmit={doReset}>
          <Field label="New password" hint="8+ characters. Share it privately."><input required minLength={8} value={pw} onChange={(e) => setPw(e.target.value)} /></Field>
          <div className="form-actions"><button type="button" className="btn ghost" onClick={() => setReset(null)}>Cancel</button><button className="btn" disabled={busy}>Save</button></div>
        </form>
      </Modal>
    </Page>
  );
}

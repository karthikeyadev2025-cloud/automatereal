import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { Card, Loadable, Page, useAction, useLoad } from '../components/ui';

export default function Settings() {
  const { admin } = useAuth();
  const { run, busy } = useAction();
  const { data, loading, error, reload } = useLoad(async () => (await supabase.from('settings').select('*').order('key')).data ?? []);
  const [draft, setDraft] = useState<Record<string, string>>({});

  useEffect(() => {
    if (data) setDraft(Object.fromEntries(data.map((s: any) => [s.key, JSON.stringify(s.value)])));
  }, [data]);

  const canEdit = admin?.role === 'super_admin';

  async function save() {
    const changed = (data ?? []).filter((s: any) => draft[s.key] !== JSON.stringify(s.value));
    for (const s of changed) {
      try { JSON.parse(draft[s.key]); } catch { return alert(`"${s.label ?? s.key}" is not valid. Numbers as 10, text in "quotes", lists as [5,3,2].`); }
    }
    const ok = await run(async () => {
      for (const s of changed) {
        const { error } = await supabase.from('settings').update({ value: JSON.parse(draft[s.key]), updated_at: new Date().toISOString() }).eq('key', s.key);
        if (error) throw error;
        await supabase.from('audit_log').insert({ actor_id: admin?.user_id, action: 'settings.update', entity: 'settings', entity_id: s.key, detail: { from: s.value, to: JSON.parse(draft[s.key]) } });
      }
    }, `${changed.length} setting(s) saved`);
    if (ok) reload();
  }

  return (
    <Page title="Settings" sub="Compensation plan and app configuration. Changes apply from the next order or weekly closing."
      actions={canEdit && <button className="btn" disabled={busy} onClick={save}>Save changes</button>}>
      {!canEdit && <div className="alert">Only a super admin can change settings.</div>}
      <Card>
        <Loadable loading={loading} error={error}>
          <div className="settings">
            {(data ?? []).map((s: any) => {
              const isObj = typeof s.value === 'object' && !Array.isArray(s.value);
              return (
                <label key={s.key} className="setting">
                  <div><b>{s.label ?? s.key}</b><code>{s.key}</code></div>
                  {isObj ? (
                    <textarea rows={3} disabled={!canEdit} value={draft[s.key] ?? ''} onChange={(e) => setDraft({ ...draft, [s.key]: e.target.value })} />
                  ) : (
                    <input disabled={!canEdit} value={draft[s.key] ?? ''} onChange={(e) => setDraft({ ...draft, [s.key]: e.target.value })} />
                  )}
                </label>
              );
            })}
          </div>
        </Loadable>
      </Card>
    </Page>
  );
}

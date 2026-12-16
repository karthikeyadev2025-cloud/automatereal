import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { Card, Field, Loadable, Page, useAction, useLoad } from '../components/ui';

type Release = {
  latest_version: string; latest_build: number; min_build: number;
  apk_url: string; play_url: string; ios_url: string; notes: string;
};

export default function AppRelease() {
  const { admin } = useAuth();
  const canEdit = admin?.role === 'super_admin';
  const { run, busy } = useAction();
  const [f, setF] = useState<Release | null>(null);
  const [progress, setProgress] = useState('');

  const { data, loading, error, reload } = useLoad(async () => {
    const { data, error } = await supabase.from('settings').select('value').eq('key', 'app_release').maybeSingle();
    if (error) throw error;
    return (data?.value ?? {}) as Partial<Release>;
  });
  useEffect(() => { if (data) setF({ latest_version: '', latest_build: 0, min_build: 0, apk_url: '', play_url: '', ios_url: '', notes: '', ...data }); }, [data]);

  const save = (value: Release) => run(async () => {
    const { error } = await supabase.from('settings').upsert({ key: 'app_release', value, updated_at: new Date().toISOString() });
    if (error) throw error;
    await supabase.from('audit_log').insert({ actor_id: admin?.user_id, action: 'app.release', entity: 'settings', entity_id: 'app_release', detail: value });
  }, 'Saved. Apps pick this up the next time they open.').then(reload);

  async function upload(file: File) {
    if (!f) return;
    const name = `real-automation-${(f.latest_version || 'latest').replace(/[^0-9a-z.]/gi, '')}-${Date.now()}.apk`;
    setProgress(`Uploading ${(file.size / 1048576).toFixed(1)} MB…`);
    const ok = await run(async () => {
      const { error } = await supabase.storage.from('releases').upload(name, file, { upsert: true, contentType: 'application/vnd.android.package-archive' });
      if (error) throw error;
      const { data } = supabase.storage.from('releases').getPublicUrl(name);
      setF({ ...f, apk_url: data.publicUrl });
    }, 'APK uploaded. Press Save to publish it.');
    setProgress(ok ? '' : 'Upload failed');
  }

  const set = (k: keyof Release, v: string | number) => f && setF({ ...f, [k]: v });

  return (
    <Page title="App update" sub="Publish a new consultant app version. Everyone sees the update prompt when they open the app; below the minimum version the app asks to update before it can be used."
      actions={canEdit && f && <button className="btn" disabled={busy} onClick={() => save(f)}>Save</button>}>
      {!canEdit && <div className="alert">Only a super admin can publish app updates.</div>}
      <Loadable loading={loading} error={error}>
        {f && (
          <div className="grid-2">
            <Card title="Version">
              <div className="form-grid">
                <Field label="Latest version name" hint="Shown to users, e.g. 1.1.1"><input disabled={!canEdit} value={f.latest_version} onChange={(e) => set('latest_version', e.target.value)} /></Field>
                <Field label="Latest build number" hint="The number after + in the app version (1.1.1+6 → 6)"><input disabled={!canEdit} type="number" value={f.latest_build} onChange={(e) => set('latest_build', Number(e.target.value))} /></Field>
                <Field label="Minimum build allowed" hint="Older apps must update before use. Keep it low unless an update is critical."><input disabled={!canEdit} type="number" value={f.min_build} onChange={(e) => set('min_build', Number(e.target.value))} /></Field>
                <Field label="What's new"><textarea disabled={!canEdit} rows={3} value={f.notes} onChange={(e) => set('notes', e.target.value)} /></Field>
              </div>
            </Card>
            <Card title="Download links">
              <div className="form-grid">
                <Field label="APK file" hint="Upload the arm64 APK (under 50 MB). The website download button and Android update use it.">
                  <input type="file" accept=".apk" disabled={!canEdit || busy} onChange={(e) => e.target.files?.[0] && upload(e.target.files[0])} />
                  {progress && <small className="muted">{progress}</small>}
                </Field>
                <Field label="APK link"><input disabled={!canEdit} value={f.apk_url} onChange={(e) => set('apk_url', e.target.value)} placeholder="Filled after upload" /></Field>
                <Field label="Play Store link" hint="Used when there is no APK link"><input disabled={!canEdit} value={f.play_url} onChange={(e) => set('play_url', e.target.value)} /></Field>
                <Field label="App Store link"><input disabled={!canEdit} value={f.ios_url} onChange={(e) => set('ios_url', e.target.value)} /></Field>
              </div>
              {f.apk_url && <p className="small"><a href={f.apk_url} target="_blank" rel="noreferrer">Test the APK download</a></p>}
            </Card>
          </div>
        )}
      </Loadable>
    </Page>
  );
}

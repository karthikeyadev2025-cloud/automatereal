import { Check } from 'lucide-react';
import { FormEvent, ReactNode, useState } from 'react';
import { supabase } from '../lib/supabase';
import { Field, Loadable, Modal, useAction, useLoad, Empty } from './ui';

const SITE = (import.meta.env.VITE_SITE_ASSETS_URL as string) || 'https://realautomation.in/assets';
const assetUrl = (u: string) => (/^https?:/.test(u) ? u : SITE + u);

export type Col = {
  key: string;
  label: string;
  type?: 'text' | 'number' | 'bool' | 'textarea' | 'image' | 'select';
  options?: { value: string | number; label: string }[];
  render?: (row: any) => ReactNode;
  hideInTable?: boolean;
  required?: boolean;
  hint?: string;
};

export function CrudTable({ table, cols, order = 'id', title, defaults = {}, pk = 'id', onSaved, readOnly, hideInactive }: {
  table: string; cols: Col[]; order?: string; title: string; defaults?: Record<string, unknown>; pk?: string; onSaved?: () => void; readOnly?: boolean;
  hideInactive?: boolean;
}) {
  const [showOff, setShowOff] = useState(false);
  const { data, loading, error, reload } = useLoad(async () => {
    const { data, error } = await supabase.from(table).select('*').order(order);
    if (error) throw error;
    return data ?? [];
  }, [table]);
  const [edit, setEdit] = useState<any>(null);
  const { run, busy } = useAction();

  async function save(e: FormEvent) {
    e.preventDefault();
    const row: Record<string, unknown> = {};
    cols.forEach((c) => {
      let v = edit[c.key];
      if (c.type === 'number') v = v === '' || v == null ? null : Number(v);
      if (c.type === 'select' && typeof c.options?.[0]?.value === 'number') v = v === '' || v == null ? null : Number(v);
      row[c.key] = v;
    });
    const ok = await run(async () => {
      const q = edit[pk] != null ? supabase.from(table).update(row).eq(pk, edit[pk]) : supabase.from(table).insert(row);
      const { error } = await q;
      if (error) throw error;
    }, 'Saved');
    if (ok) { setEdit(null); reload(); onSaved?.(); }
  }

  async function upload(key: string, file: File) {
    const path = `${table}/${Date.now()}-${file.name.replace(/[^a-z0-9.]/gi, '-')}`;
    const { error } = await supabase.storage.from('public').upload(path, file, { upsert: true });
    if (error) return alert(error.message);
    const { data } = supabase.storage.from('public').getPublicUrl(path);
    setEdit((x: any) => ({ ...x, [key]: data.publicUrl }));
  }

  const shown = cols.filter((c) => !c.hideInTable);
  const offCount = hideInactive ? (data ?? []).filter((r: any) => r.is_active === false).length : 0;
  const rows = hideInactive && !showOff ? (data ?? []).filter((r: any) => r.is_active !== false) : (data ?? []);

  return (
    <>
      <div className="card-head"><h3>{title}{hideInactive && <span className="muted small"> · {rows.length} shown</span>}</h3>{offCount > 0 && <label className="muted small row gap"><input type="checkbox" checked={showOff} onChange={(e) => setShowOff(e.target.checked)} /> Show {offCount} switched off</label>}{readOnly ? <span className="muted small">View only · super admin can edit</span> : <button className="btn sm" onClick={() => setEdit({ ...defaults })}>Add</button>}</div>
      <Loadable loading={loading} error={error}>
        {!data?.length ? <Empty /> : (
          <div className="table-wrap">
            <table className="table">
              <thead><tr>{shown.map((c) => <th key={c.key}>{c.label}</th>)}<th></th></tr></thead>
              <tbody>
                {rows.map((r: any) => (
                  <tr key={r[pk]}>
                    {shown.map((c) => (
                      <td key={c.key}>
                        {c.render ? c.render(r) : c.type === 'bool' ? (r[c.key] ? <Check size={16} /> : '—') : c.type === 'image' ? (r[c.key] ? <img className="thumb" src={assetUrl(r[c.key])} alt="" /> : '—') : String(r[c.key] ?? '—')}
                      </td>
                    ))}
                    <td className="r">{!readOnly && <button className="btn ghost sm" onClick={() => setEdit({ ...r })}>Edit</button>}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Loadable>
      <Modal open={!!edit} onClose={() => setEdit(null)} title={edit?.[pk] != null ? `Edit ${title.toLowerCase()}` : `Add ${title.toLowerCase()}`} wide>
        {edit && (
          <form onSubmit={save} className="form-grid two">
            {cols.map((c) => (
              <Field key={c.key} label={c.label} hint={c.hint}>
                {c.type === 'bool' ? (
                  <input type="checkbox" checked={!!edit[c.key]} onChange={(e) => setEdit({ ...edit, [c.key]: e.target.checked })} />
                ) : c.type === 'textarea' ? (
                  <textarea rows={3} value={edit[c.key] ?? ''} onChange={(e) => setEdit({ ...edit, [c.key]: e.target.value })} />
                ) : c.type === 'select' ? (
                  <select value={edit[c.key] ?? ''} onChange={(e) => setEdit({ ...edit, [c.key]: e.target.value })}>
                    <option value="">—</option>
                    {c.options?.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
                  </select>
                ) : c.type === 'image' ? (
                  <div className="row gap">
                    {edit[c.key] && <img className="thumb" src={assetUrl(edit[c.key])} alt="" />}
                    <input value={edit[c.key] ?? ''} onChange={(e) => setEdit({ ...edit, [c.key]: e.target.value })} placeholder="URL" />
                    <input type="file" accept="image/*" onChange={(e) => e.target.files?.[0] && upload(c.key, e.target.files[0])} />
                  </div>
                ) : (
                  <input type={c.type === 'number' ? 'number' : 'text'} step="any" required={c.required} value={edit[c.key] ?? ''} onChange={(e) => setEdit({ ...edit, [c.key]: e.target.value })} />
                )}
              </Field>
            ))}
            <div className="form-actions"><button type="button" className="btn ghost" onClick={() => setEdit(null)}>Cancel</button><button className="btn" disabled={busy}>Save</button></div>
          </form>
        )}
      </Modal>
    </>
  );
}

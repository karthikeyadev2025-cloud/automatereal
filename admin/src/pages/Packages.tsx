import { X } from 'lucide-react';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { useAuth } from '../lib/auth';
import { inr } from '../lib/format';
import { Card, Empty, Field, Loadable, Modal, Page, useAction, useLoad } from '../components/ui';

type Item = { sku: string; qty: number };
type Room = { room: string; items: Item[] };
type Pkg = { key: string; name: string; subtitle: string | null; rooms: Room[]; is_active: boolean; sort: number };

export default function Packages() {
  const canEdit = useAuth().admin?.role === 'super_admin';
  const { run, busy } = useAction();
  const [edit, setEdit] = useState<Pkg | null>(null);
  const [isNew, setIsNew] = useState(false);

  const { data, loading, error, reload } = useLoad(async () => {
    const [p, pr] = await Promise.all([
      supabase.from('packages').select('*').order('sort'),
      supabase.from('products').select('sku,name,mrp,is_active').order('sort'),
    ]);
    if (p.error) throw p.error;
    return { packages: (p.data ?? []) as Pkg[], products: pr.data ?? [] };
  });
  const products = data?.products ?? [];
  const price = (sku: string) => Number(products.find((p: any) => p.sku === sku)?.mrp ?? 0);
  const total = (pk: Pkg) => pk.rooms.reduce((s, r) => s + r.items.reduce((t, i) => t + price(i.sku) * i.qty, 0), 0);

  async function save() {
    if (!edit) return;
    const ok = await run(async () => {
      const clean = { ...edit, key: edit.key.trim().toLowerCase(), rooms: edit.rooms.filter((r) => r.room.trim() && r.items.length), updated_at: new Date().toISOString() };
      const { error } = await supabase.from('packages').upsert(clean);
      if (error) throw error;
    }, 'Package saved');
    if (ok) { setEdit(null); reload(); }
  }

  return (
    <Page title="Fast quote packages" sub="2BHK, 3BHK and villa presets. One tap in the app fills the cart room by room; consultants can still change anything."
      actions={canEdit && <button className="btn" onClick={() => { setIsNew(true); setEdit({ key: '', name: '', subtitle: '', rooms: [{ room: 'Living Room', items: [] }], is_active: true, sort: (data?.packages.length ?? 0) + 1 }); }}>Add package</button>}>
      <Loadable loading={loading} error={error}>
        {!data?.packages.length ? <Empty text="No packages yet." /> : (
          <div className="grid-2">
            {data.packages.map((pk) => (
              <Card key={pk.key} title={`${pk.name}${pk.is_active ? '' : ' (hidden)'}`} actions={canEdit && <button className="btn ghost sm" onClick={() => { setIsNew(false); setEdit(structuredClone(pk)); }}>Edit</button>}>
                <p className="muted" style={{ marginTop: -6 }}>{pk.subtitle} · <b>{inr(total(pk))}</b> MRP incl. GST</p>
                {pk.rooms.map((r) => (
                  <div key={r.room} style={{ marginBottom: 6 }}>
                    <b className="small">{r.room}</b>
                    <div className="muted small">{r.items.map((i) => `${i.qty} × ${products.find((p: any) => p.sku === i.sku)?.name ?? i.sku}`).join(' · ')}</div>
                  </div>
                ))}
              </Card>
            ))}
          </div>
        )}
      </Loadable>

      <Modal open={!!edit} title={isNew ? 'New package' : `Edit ${edit?.name}`} onClose={() => setEdit(null)} wide>
        {edit && <Editor pkg={edit} setPkg={setEdit} products={products} isNew={isNew} price={price} total={total(edit)} />}
        <div className="form-actions">
          <button className="btn ghost" onClick={() => setEdit(null)}>Cancel</button>
          <button className="btn" disabled={busy || !edit?.key || !edit?.name} onClick={save}>Save package</button>
        </div>
      </Modal>
    </Page>
  );
}

function Editor({ pkg, setPkg, products, isNew, price, total }: {
  pkg: Pkg; setPkg: (p: Pkg) => void; products: any[]; isNew: boolean; price: (s: string) => number; total: number;
}) {
  const [rooms, setRooms] = useState<Room[]>(pkg.rooms);
  useEffect(() => { setPkg({ ...pkg, rooms }); }, [rooms]); // eslint-disable-line react-hooks/exhaustive-deps
  const upRoom = (i: number, r: Partial<Room>) => setRooms(rooms.map((x, j) => (j === i ? { ...x, ...r } : x)));
  return (
    <>
      <div className="form-grid">
        <Field label="Key" hint="Short id, e.g. 2bhk"><input value={pkg.key} disabled={!isNew} onChange={(e) => setPkg({ ...pkg, key: e.target.value, rooms })} /></Field>
        <Field label="Name"><input value={pkg.name} onChange={(e) => setPkg({ ...pkg, name: e.target.value, rooms })} /></Field>
        <Field label="Subtitle"><input value={pkg.subtitle ?? ''} onChange={(e) => setPkg({ ...pkg, subtitle: e.target.value, rooms })} /></Field>
        <Field label="Sort"><input type="number" value={pkg.sort} onChange={(e) => setPkg({ ...pkg, sort: Number(e.target.value), rooms })} /></Field>
        <Field label="Show in app"><label className="switch"><input type="checkbox" checked={pkg.is_active} onChange={(e) => setPkg({ ...pkg, is_active: e.target.checked, rooms })} /><span>{pkg.is_active ? 'On' : 'Off'}</span></label></Field>
      </div>
      <p className="muted">Total MRP <b>{inr(total)}</b> incl. GST</p>
      {rooms.map((r, i) => (
        <div key={i} className="card" style={{ padding: 12, marginBottom: 10 }}>
          <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
            <input value={r.room} onChange={(e) => upRoom(i, { room: e.target.value })} placeholder="Room name" style={{ flex: 1 }} />
            <button className="btn ghost sm" onClick={() => setRooms(rooms.filter((_, j) => j !== i))}>Remove room</button>
          </div>
          {r.items.map((it, k) => (
            <div key={k} style={{ display: 'flex', gap: 8, marginTop: 8, alignItems: 'center' }}>
              <select value={it.sku} style={{ flex: 1 }} onChange={(e) => upRoom(i, { items: r.items.map((x, m) => (m === k ? { ...x, sku: e.target.value } : x)) })}>
                {products.filter((p) => p.is_active || p.sku === it.sku).map((p) => <option key={p.sku} value={p.sku}>{p.name} · {inr(p.mrp)}</option>)}
              </select>
              <input type="number" min={1} value={it.qty} style={{ width: 70 }} onChange={(e) => upRoom(i, { items: r.items.map((x, m) => (m === k ? { ...x, qty: Math.max(1, Number(e.target.value)) } : x)) })} />
              <span className="muted small" style={{ width: 90, textAlign: 'right' }}>{inr(price(it.sku) * it.qty)}</span>
              <button className="btn ghost sm" onClick={() => upRoom(i, { items: r.items.filter((_, m) => m !== k) })} aria-label="Remove"><X size={16} /></button>
            </div>
          ))}
          <button className="btn ghost sm" style={{ marginTop: 8 }} onClick={() => upRoom(i, { items: [...r.items, { sku: products.find((p) => p.is_active)?.sku ?? '', qty: 1 }] })}>+ Product</button>
        </div>
      ))}
      <button className="btn ghost" onClick={() => setRooms([...rooms, { room: '', items: [] }])}>+ Room</button>
    </>
  );
}

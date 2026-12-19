import { useState } from 'react';
import { rpc, supabase } from '../lib/supabase';
import { inr, num } from '../lib/format';
import { Card, Field, Modal, Page, useAction, useLoad } from '../components/ui';
import { useAuth } from '../lib/auth';
import { CrudTable } from '../components/CrudTable';

export default function Products() {
  const ro = useAuth().admin?.role !== 'super_admin';
  const { data: cats } = useLoad(async () => (await supabase.from('product_categories').select('*').order('sort')).data ?? []);
  const { data: eff, reload } = useLoad(async () => {
    const { data } = await supabase.from('products_catalog').select('id,dp,bv_b2b,bv_b2c,dp_discount_effective');
    return Object.fromEntries((data ?? []).map((p: any) => [p.id, p]));
  });
  const catOpts = (cats ?? []).map((c: any) => ({ value: c.id, label: c.name }));
  const [bulk, setBulk] = useState(false);
  const [version, setVersion] = useState(0);
  const e = (r: any) => eff?.[r.id] ?? {};
  const how = (fixed: unknown, pct: unknown, unit: string) =>
    <div className="muted small">{fixed != null ? 'fixed value' : pct != null ? `product ${pct}% ${unit}` : `plan % ${unit}`}</div>;

  return (
    <Page title="Products" sub="MRP (GST included) is the customer price (B2C), DP the consultant price (B2B). For each product: fixed value, else product %, else plan % from Compensation plan. Only a super admin can change prices."
      actions={!ro && <button className="btn" onClick={() => setBulk(true)}>Change all prices by %</button>}>
      <BulkPrice open={bulk} onClose={() => setBulk(false)} cats={catOpts} onDone={() => { setBulk(false); setVersion((v) => v + 1); reload(); }} />
      <Card>
        <CrudTable
          key={version}
          readOnly={ro}
          table="products"
          title="Product"
          order="sort"
          hideInactive
          onSaved={reload}
          defaults={{ gst_rate: 18, b2b_eligible: true, b2c_eligible: true, is_active: true, sort: 0 }}
          cols={[
            { key: 'image_url', label: 'Image', type: 'image' },
            { key: 'name', label: 'Name', required: true, render: (r) => <><b>{r.name}</b><div className="muted small">{r.sku}</div></> },
            { key: 'sku', label: 'SKU', required: true, hideInTable: true },
            { key: 'category_id', label: 'Category', type: 'select', options: catOpts, render: (r) => catOpts.find((c) => c.value === r.category_id)?.label ?? '—' },
            { key: 'mrp', label: 'MRP (GST included)', type: 'number', required: true, render: (r) => inr(r.mrp) },
            { key: 'dp_discount_percent', label: 'DP discount % (optional)', type: 'number', hint: 'This product only. Empty = plan self discount %', hideInTable: true },
            { key: 'dp', label: 'Fixed DP (optional)', type: 'number', hint: 'Overrides every %', render: (r) => <>{inr(e(r).dp)}<div className="muted small">{e(r).dp_discount_effective}% off</div>{how(r.dp, r.dp_discount_percent, 'off MRP')}</> },
            { key: 'gst_rate', label: 'GST %', type: 'number' },
            { key: 'dve_cost_price', label: 'DVE price', type: 'number', hint: 'What Real Automation pays DVE per unit (GST included unless set otherwise in Compensation plan)', render: (r) => r.dve_cost_price == null ? <span className="muted">% of DP</span> : inr(r.dve_cost_price) },
            { key: 'b2b_bv_percent', label: 'B2B BV % of DP (optional)', type: 'number', hint: 'This product only. Empty = plan %', hideInTable: true },
            { key: 'bv_b2b', label: 'Fixed B2B BV (optional)', type: 'number', hint: 'Overrides every %', render: (r) => <>{num(e(r).bv_b2b)}{how(r.bv_b2b, r.b2b_bv_percent, 'of DP')}</> },
            { key: 'b2c_bv_percent', label: 'B2C BV % of MRP (optional)', type: 'number', hint: 'This product only. Empty = plan %', hideInTable: true },
            { key: 'bv_b2c', label: 'Fixed B2C BV (optional)', type: 'number', hint: 'Overrides every %', render: (r) => <>{num(e(r).bv_b2c)}{how(r.bv_b2c, r.b2c_bv_percent, 'of MRP')}</> },
            { key: 'stock', label: 'Stock', type: 'number', hint: 'Leave empty to not track stock', render: (r) => r.stock ?? '∞' },
            { key: 'b2b_eligible', label: 'B2B', type: 'bool' },
            { key: 'b2c_eligible', label: 'B2C', type: 'bool' },
            { key: 'is_active', label: 'Active', type: 'bool' },
            { key: 'sort', label: 'Sort', type: 'number', hideInTable: true },
            { key: 'description', label: 'Description', type: 'textarea', hideInTable: true },
          ]}
        />
      </Card>
      <Card>
        <CrudTable readOnly={ro} table="product_categories" title="Category" order="sort" cols={[
          { key: 'name', label: 'Name', required: true },
          { key: 'sort', label: 'Sort', type: 'number' },
        ]} />
      </Card>
      <Card>
        <CrudTable table="banners" title="App banner" order="sort" defaults={{ is_active: true, sort: 0 }} cols={[
          { key: 'image_url', label: 'Image', type: 'image', required: true },
          { key: 'title', label: 'Title', required: true },
          { key: 'link', label: 'Link (optional)' },
          { key: 'is_active', label: 'Active', type: 'bool' },
          { key: 'sort', label: 'Sort', type: 'number' },
        ]} />
      </Card>
    </Page>
  );
}

function BulkPrice({ open, onClose, cats, onDone }: { open: boolean; onClose: () => void; cats: { value: number; label: string }[]; onDone: () => void }) {
  const { run, busy } = useAction();
  const [f, setF] = useState({ percent: '10', category: '', round: '1', fixed: true, dve: false });
  const [preview, setPreview] = useState<any>(null);
  const args = (dry: boolean) => ({
    p_percent: Number(f.percent), p_category: f.category ? Number(f.category) : null, p_round_to: Number(f.round),
    p_scale_fixed: f.fixed, p_scale_dve: f.dve, p_skus: null, p_dry_run: dry,
  });
  const close = () => { setPreview(null); onClose(); };
  return (
    <Modal open={open} title="Change MRP by percentage" onClose={close} wide>
      <div className="form-grid">
        <Field label="Change by %" hint="10 = raise 10%. Use a minus sign to reduce."><input type="number" step="any" value={f.percent} onChange={(e) => { setF({ ...f, percent: e.target.value }); setPreview(null); }} /></Field>
        <Field label="Products">
          <select value={f.category} onChange={(e) => { setF({ ...f, category: e.target.value }); setPreview(null); }}>
            <option value="">All active products</option>{cats.map((c) => <option key={c.value} value={c.value}>{c.label}</option>)}
          </select>
        </Field>
        <Field label="Round MRP to">
          <select value={f.round} onChange={(e) => { setF({ ...f, round: e.target.value }); setPreview(null); }}>
            <option value="1">₹1</option><option value="10">₹10</option><option value="50">₹50</option><option value="100">₹100</option>
          </select>
        </Field>
        <Field label="Fixed DP and BV" hint="Products with a fixed DP or BV move by the same %. Percent-based DP and BV follow MRP automatically.">
          <label className="switch"><input type="checkbox" checked={f.fixed} onChange={(e) => setF({ ...f, fixed: e.target.checked })} /><span>{f.fixed ? 'Change too' : 'Keep'}</span></label>
        </Field>
        <Field label="DVE price">
          <label className="switch"><input type="checkbox" checked={f.dve} onChange={(e) => setF({ ...f, dve: e.target.checked })} /><span>{f.dve ? 'Change too' : 'Keep'}</span></label>
        </Field>
      </div>
      {preview && (
        <div className="table-wrap" style={{ maxHeight: 320, overflow: 'auto', marginTop: 12 }}>
          <table className="table">
            <thead><tr><th>Product</th><th className="r">Now</th><th className="r">New MRP</th></tr></thead>
            <tbody>{preview.products.map((p: any) => <tr key={p.sku}><td>{p.name}<div className="muted small">{p.sku}</div></td><td className="r">{inr(p.old_mrp)}</td><td className="r"><b>{inr(p.new_mrp)}</b></td></tr>)}</tbody>
          </table>
        </div>
      )}
      <div className="form-actions">
        <button className="btn ghost" onClick={close}>Cancel</button>
        {!preview
          ? <button className="btn" disabled={busy || !Number(f.percent)} onClick={() => run(async () => setPreview(await rpc('admin_bulk_price', args(true))))}>Preview</button>
          : <button className="btn" disabled={busy} onClick={async () => {
              if (!confirm(`Change the MRP of ${preview.count} products by ${f.percent}%?`)) return;
              const ok = await run(() => rpc('admin_bulk_price', args(false)), `${preview.count} prices updated`);
              if (ok) { setPreview(null); onDone(); }
            }}>Apply to {num(preview.count)} products</button>}
      </div>
    </Modal>
  );
}

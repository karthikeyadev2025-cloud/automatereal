import { supabase } from '../lib/supabase';
import { inr, num } from '../lib/format';
import { Card, Page, useLoad } from '../components/ui';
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
  const e = (r: any) => eff?.[r.id] ?? {};
  const how = (fixed: unknown, pct: unknown, unit: string) =>
    <div className="muted small">{fixed != null ? 'fixed value' : pct != null ? `product ${pct}% ${unit}` : `plan % ${unit}`}</div>;

  return (
    <Page title="Products" sub="MRP is the customer price (B2C), DP the consultant price (B2B). For each product: fixed value, else product %, else plan % from Compensation plan. Only a super admin can change prices.">
      <Card>
        <CrudTable
          readOnly={ro}
          table="products"
          title="Product"
          order="sort"
          onSaved={reload}
          defaults={{ gst_rate: 18, b2b_eligible: true, b2c_eligible: true, is_active: true, sort: 0 }}
          cols={[
            { key: 'image_url', label: 'Image', type: 'image' },
            { key: 'name', label: 'Name', required: true, render: (r) => <><b>{r.name}</b><div className="muted small">{r.sku}</div></> },
            { key: 'sku', label: 'SKU', required: true, hideInTable: true },
            { key: 'category_id', label: 'Category', type: 'select', options: catOpts, render: (r) => catOpts.find((c) => c.value === r.category_id)?.label ?? '—' },
            { key: 'mrp', label: 'MRP (incl. GST)', type: 'number', required: true, render: (r) => inr(r.mrp) },
            { key: 'dp_discount_percent', label: 'DP discount % (optional)', type: 'number', hint: 'This product only. Empty = plan self discount %', hideInTable: true },
            { key: 'dp', label: 'Fixed DP (optional)', type: 'number', hint: 'Overrides every %', render: (r) => <>{inr(e(r).dp)}<div className="muted small">{e(r).dp_discount_effective}% off</div>{how(r.dp, r.dp_discount_percent, 'off MRP')}</> },
            { key: 'gst_rate', label: 'GST %', type: 'number' },
            { key: 'dve_cost_price', label: 'DVE price (before GST)', type: 'number', hint: 'What Real Automation pays DVE per unit', render: (r) => r.dve_cost_price == null ? <span className="muted">% of DP</span> : inr(r.dve_cost_price) },
            { key: 'b2b_bv_percent', label: 'B2B BV % of DP after GST (optional)', type: 'number', hint: 'This product only. Empty = plan %', hideInTable: true },
            { key: 'bv_b2b', label: 'Fixed B2B BV (optional)', type: 'number', hint: 'Overrides every %', render: (r) => <>{num(e(r).bv_b2b)}{how(r.bv_b2b, r.b2b_bv_percent, 'of DP')}</> },
            { key: 'b2c_bv_percent', label: 'B2C BV % of MRP after GST (optional)', type: 'number', hint: 'This product only. Empty = plan %', hideInTable: true },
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

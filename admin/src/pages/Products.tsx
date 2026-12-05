import { supabase } from '../lib/supabase';
import { inr, num } from '../lib/format';
import { Card, Page, useLoad } from '../components/ui';
import { CrudTable } from '../components/CrudTable';

export default function Products() {
  const { data: cats } = useLoad(async () => (await supabase.from('product_categories').select('*').order('sort')).data ?? []);
  const { data: eff, reload } = useLoad(async () => {
    const { data } = await supabase.from('products_catalog').select('id,dp,bv_b2b,bv_b2c');
    return Object.fromEntries((data ?? []).map((p: any) => [p.id, p]));
  });
  const catOpts = (cats ?? []).map((c: any) => ({ value: c.id, label: c.name }));
  const e = (r: any) => eff?.[r.id] ?? {};
  const auto = (fixed: unknown) => (fixed == null ? <div className="muted small">from plan %</div> : <div className="muted small">fixed</div>);

  return (
    <Page title="Products" sub="MRP is the customer price (B2C). DP is the consultant price (B2B). Leave DP or BV empty to follow the plan percentages in Compensation plan.">
      <Card>
        <CrudTable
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
            { key: 'dp', label: 'DP for B2B (optional)', type: 'number', hint: 'Empty = MRP minus self discount %', render: (r) => <>{inr(e(r).dp)}{auto(r.dp)}</> },
            { key: 'gst_rate', label: 'GST %', type: 'number' },
            { key: 'bv_b2b', label: 'B2B BV (optional)', type: 'number', hint: 'Empty = plan % of DP after GST', render: (r) => <>{num(e(r).bv_b2b)}{auto(r.bv_b2b)}</> },
            { key: 'bv_b2c', label: 'B2C BV (optional)', type: 'number', hint: 'Empty = plan % of MRP after GST', render: (r) => <>{num(e(r).bv_b2c)}{auto(r.bv_b2c)}</> },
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
        <CrudTable table="product_categories" title="Category" order="sort" cols={[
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

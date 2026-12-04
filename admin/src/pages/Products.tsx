import { supabase } from '../lib/supabase';
import { inr, num } from '../lib/format';
import { Card, Page, useLoad } from '../components/ui';
import { CrudTable } from '../components/CrudTable';

export default function Products() {
  const { data: cats } = useLoad(async () => (await supabase.from('product_categories').select('*').order('sort')).data ?? []);
  const catOpts = (cats ?? []).map((c: any) => ({ value: c.id, label: c.name }));

  return (
    <Page title="Products" sub="Price includes GST. BV is per unit and drives every team calculation.">
      <Card>
        <CrudTable
          table="products"
          title="Product"
          order="sort"
          defaults={{ gst_rate: 18, b2b_eligible: true, b2c_eligible: true, is_active: true, sort: 0 }}
          cols={[
            { key: 'image_url', label: 'Image', type: 'image' },
            { key: 'name', label: 'Name', required: true, render: (r) => <><b>{r.name}</b><div className="muted small">{r.sku}</div></> },
            { key: 'sku', label: 'SKU', required: true, hideInTable: true },
            { key: 'category_id', label: 'Category', type: 'select', options: catOpts, render: (r) => catOpts.find((c) => c.value === r.category_id)?.label ?? '—' },
            { key: 'mrp', label: 'MRP', type: 'number', required: true, render: (r) => inr(r.mrp) },
            { key: 'price', label: 'Price (incl. GST)', type: 'number', required: true, render: (r) => inr(r.price) },
            { key: 'gst_rate', label: 'GST %', type: 'number' },
            { key: 'bv', label: 'BV', type: 'number', required: true, render: (r) => num(r.bv) },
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

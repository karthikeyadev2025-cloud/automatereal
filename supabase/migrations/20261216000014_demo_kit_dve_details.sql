-- Demo kit briefcase as a product, and DVE's registered details for tax invoices.

insert into product_categories (name, sort) values ('Demo Kits', 19) on conflict (name) do nothing;

insert into products (sku, name, category_id, description, image_url, mrp, gst_rate, b2b_eligible, b2c_eligible, is_active, sort)
select 'RA-44', 'Demo Kit Briefcase', c.id,
       'Portable demo case with four working touch panels (Royal Edge, Color, Edge and a white glass panel) and a lit room display. Plugs into any socket, for showing clients at their site.',
       '/img/products/44-demo-kit-briefcase.jpg', 60000, 18, true, false, true, 44
  from product_categories c where c.name = 'Demo Kits'
on conflict (sku) do update set name = excluded.name, description = excluded.description,
       image_url = excluded.image_url, mrp = excluded.mrp, category_id = excluded.category_id, is_active = true, sort = 44;

-- keeps any bank details already saved from the admin panel
update settings set value = value || jsonb_build_object(
    'name', 'DVEHOME AUTOMATION SOLUTIONS LLP',
    'gstin', '36ABAFD1550D1Z1',
    'address', 'H.No 9-1-127/4 & 9-1-127/4/1, Sarojini Devi Road, General Bazar, Secunderabad, Hyderabad, Telangana 500003',
    'state', 'Telangana', 'state_code', '36',
    'email', 'info@dveautomation.in',
    'bank_name', ''),
  updated_at = now()
 where key = 'dve_company';

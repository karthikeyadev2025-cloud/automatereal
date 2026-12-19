-- Visitors see MRP (GST included). Dealer price and BV stay for signed-in consultants.
create or replace function public_products() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'sku', p.sku, 'name', p.name, 'description', p.description, 'image_url', p.image_url,
           'category', c.name, 'mrp', p.mrp)
         order by p.sort, p.id), '[]')
    from products p left join product_categories c on c.id = p.category_id
   where p.is_active;
$$;

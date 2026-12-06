-- Real Automation : pricing and plan values are managed by super admins only.
--
-- Product price chain, first match wins:
--   DP        = fixed DP on the product
--             | MRP - product DP discount %
--             | MRP - plan DP discount % (settings.b2b_dp_discount_percent)
--   B2B BV    = fixed B2B BV | product B2B BV % of DP after GST | plan b2b_bv_percent
--   B2C BV    = fixed B2C BV | product B2C BV % of MRP after GST | plan b2c_bv_percent

alter table products add column if not exists dp_discount_percent numeric(5,2);
alter table products add column if not exists b2b_bv_percent numeric(5,2);
alter table products add column if not exists b2c_bv_percent numeric(5,2);

create or replace function product_dp(p products) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(p.dp, round(p.mrp * (1 - coalesce(p.dp_discount_percent, setting_num('b2b_dp_discount_percent', 15)) / 100)));
$$;

create or replace function product_bv(p products, p_plan plan_type) returns numeric
language sql stable security definer set search_path = public as $$
  select case p_plan
    when 'B2B' then coalesce(p.bv_b2b, round(product_dp(p) / (1 + p.gst_rate / 100)
                                             * coalesce(p.b2b_bv_percent, setting_num('b2b_bv_percent', 50)) / 100))
    else coalesce(p.bv_b2c, round(p.mrp / (1 + p.gst_rate / 100)
                                  * coalesce(p.b2c_bv_percent, setting_num('b2c_bv_percent', 5)) / 100))
  end;
$$;

drop view if exists products_catalog;
create view products_catalog with (security_invoker = true) as
select p.id, p.category_id, p.sku, p.name, p.description, p.image_url, p.mrp, p.gst_rate,
       product_dp(p) as dp, product_bv(p, 'B2B') as bv_b2b, product_bv(p, 'B2C') as bv_b2c,
       round(100 - product_dp(p) / nullif(p.mrp, 0) * 100, 2) as dp_discount_effective,
       p.dp as dp_fixed, p.bv_b2b as bv_b2b_fixed, p.bv_b2c as bv_b2c_fixed,
       p.dp_discount_percent, p.b2b_bv_percent, p.b2c_bv_percent,
       p.b2b_eligible, p.b2c_eligible, p.stock, p.is_active, p.sort
  from products p;
grant select on products_catalog to anon, authenticated;

-- Staff admins can read everything; only super admins can change prices and plan values.
do $$
declare t text;
begin
  foreach t in array array['settings', 'products', 'product_categories', 'ranks', 'achievements', 'emi_slabs'] loop
    execute format('drop policy if exists admin_all on %I', t);
    execute format('create policy admin_read on %I for select to authenticated using (is_admin())', t);
    execute format('create policy super_admin_write on %I for all to authenticated using (is_super_admin()) with check (is_super_admin())', t);
  end loop;
end $$;

-- Rank changes and manual adjustments move money: super admins only.
create or replace function admin_set_rank(p_consultant uuid, p_rank int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_super_admin() then raise exception 'Only a super admin can change ranks'; end if;
  update consultants set rank_id = p_rank, rank_at = now() where id = p_consultant;
  if p_rank is not null then
    insert into rank_history (consultant_id, rank_id, by_admin) values (p_consultant, p_rank, auth.uid());
  end if;
  perform log_action('consultant.rank', 'consultants', p_consultant::text, jsonb_build_object('rank_id', p_rank));
end $$;

create or replace function admin_add_adjustment(p_consultant uuid, p_amount numeric, p_note text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_super_admin() then raise exception 'Only a super admin can add adjustments'; end if;
  insert into earnings (consultant_id, type, status, amount, note, confirmed_at)
  values (p_consultant, 'adjustment', 'confirmed', p_amount, p_note, now());
  perform log_action('earning.adjustment', 'consultants', p_consultant::text, jsonb_build_object('amount', p_amount, 'note', p_note));
end $$;

-- Price changes are recorded in the audit log
create or replace function audit_product_change() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and (old.mrp, old.dp, old.gst_rate, old.bv_b2b, old.bv_b2c, old.dp_discount_percent, old.b2b_bv_percent, old.b2c_bv_percent)
     is not distinct from (new.mrp, new.dp, new.gst_rate, new.bv_b2b, new.bv_b2c, new.dp_discount_percent, new.b2b_bv_percent, new.b2c_bv_percent) then
    return new;
  end if;
  perform log_action('product.' || lower(tg_op), 'products', coalesce(new.id, old.id)::text,
    jsonb_build_object('sku', coalesce(new.sku, old.sku), 'mrp', new.mrp, 'dp', new.dp, 'gst', new.gst_rate,
                       'bv_b2b', new.bv_b2b, 'bv_b2c', new.bv_b2c, 'dp_pct', new.dp_discount_percent,
                       'b2b_bv_pct', new.b2b_bv_percent, 'b2c_bv_pct', new.b2c_bv_percent));
  return coalesce(new, old);
end $$;

drop trigger if exists products_audit on products;
create trigger products_audit after insert or update on products for each row execute function audit_product_change();

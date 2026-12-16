-- Prices are GST inclusive (MRP = price list price), bulk MRP change by percentage,
-- binary / BV control for the super admin, packages on the website. Safe to run more than once.

-- ================================================================ MRP = price list (GST included)
update products p set mrp = v.price
  from (values ('RA-01', 8798), ('RA-02', 10998), ('RA-03', 11998), ('RA-04', 11798), ('RA-05', 11898), ('RA-06', 12100),
               ('RA-07', 14598), ('RA-08', 14299), ('RA-09', 10349), ('RA-10', 10549), ('RA-11', 16799), ('RA-12', 18099),
               ('RA-13', 19099), ('RA-14', 18350), ('RA-15', 18799), ('RA-16', 22998), ('RA-17', 23778), ('RA-18', 23998),
               ('RA-19', 16898), ('RA-20', 21998), ('RA-21', 21098), ('RA-22', 25698), ('RA-23', 25398), ('RA-24', 25998),
               ('RA-25', 33398), ('RA-26', 33998), ('RA-27', 38998), ('RA-28', 35198), ('RA-29', 44458), ('RA-30', 21798),
               ('RA-31', 32398), ('RA-32', 33398), ('RA-33', 22898), ('RA-34', 28898), ('RA-35', 36398), ('RA-36', 8998),
               ('RA-37', 1598), ('RA-38', 1798), ('RA-39', 500), ('RA-40', 700), ('RA-41', 400), ('RA-42', 25000),
               ('RA-43', 4499)) as v(sku, price)
 where p.sku = v.sku and p.mrp = round(v.price * 1.18);

-- DVE price list: GST included unless the super admin switches gst_extra on
update settings set value = value || '{"gst_extra": false}'::jsonb
 where key = 'dve_settlement' and not (value ? 'gst_extra');

create or replace function dve_payable(p_order uuid) returns numeric
language sql stable security definer set search_path = public as $$
  with s as (
    select coalesce(setting('dve_settlement')->>'mode', 'cost_price') as mode,
           coalesce((setting('dve_settlement')->>'percent')::numeric, 65) as pct,
           coalesce((setting('dve_settlement')->>'gst_extra')::boolean, false) as gst_extra
  )
  select round(coalesce(sum(
    case s.mode
      when 'full_dp'    then product_dp(p) * oi.qty
      when 'dp_percent' then product_dp(p) * s.pct / 100 * oi.qty
      else coalesce(p.dve_cost_price * case when s.gst_extra then 1 + p.gst_rate / 100 else 1 end,
                    product_dp(p) * s.pct / 100) * oi.qty
    end), 0), 2)
    from order_items oi join products p on p.id = oi.product_id, s
   where oi.order_id = p_order;
$$;
revoke execute on function dve_payable(uuid) from public, anon, authenticated;
comment on column products.dve_cost_price is 'Price Real Automation pays DVE per unit (GST included unless dve_settlement.gst_extra)';

-- ================================================================ bulk MRP change
-- Raise (or lower) MRP of many products at once. Fixed DP / BV / DVE price can move by the same percent.
create or replace function admin_bulk_price(
  p_percent numeric, p_category int default null, p_round_to int default 1,
  p_scale_fixed boolean default true, p_scale_dve boolean default false, p_skus text[] default null, p_dry_run boolean default false
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  f    numeric := 1 + coalesce(p_percent, 0) / 100;
  r    int := greatest(coalesce(p_round_to, 1), 1);
  rows jsonb;
begin
  if not is_super_admin() then raise exception 'Only the super admin can change prices'; end if;
  if p_percent is null or p_percent = 0 then raise exception 'Enter a percentage'; end if;
  if p_percent <= -90 or p_percent > 500 then raise exception 'Percentage looks wrong'; end if;

  select coalesce(jsonb_agg(jsonb_build_object('sku', sku, 'name', name, 'old_mrp', mrp,
           'new_mrp', round(mrp * f / r) * r) order by sort), '[]')
    into rows
    from products
   where is_active and (p_category is null or category_id = p_category) and (p_skus is null or sku = any(p_skus));

  if not p_dry_run then
    update products set
        mrp = round(mrp * f / r) * r,
        dp = case when p_scale_fixed and dp is not null then round(dp * f / r) * r else dp end,
        bv_b2b = case when p_scale_fixed and bv_b2b is not null then round(bv_b2b * f) else bv_b2b end,
        bv_b2c = case when p_scale_fixed and bv_b2c is not null then round(bv_b2c * f) else bv_b2c end,
        dve_cost_price = case when p_scale_dve and dve_cost_price is not null then round(dve_cost_price * f) else dve_cost_price end
     where is_active and (p_category is null or category_id = p_category) and (p_skus is null or sku = any(p_skus));
    perform log_action('products.bulk_price', 'products', null,
      jsonb_build_object('percent', p_percent, 'category', p_category, 'round_to', r, 'scale_fixed', p_scale_fixed,
                         'scale_dve', p_scale_dve, 'count', jsonb_array_length(rows)));
  end if;
  return jsonb_build_object('count', jsonb_array_length(rows), 'products', rows, 'applied', not p_dry_run);
end $$;
revoke execute on function admin_bulk_price(numeric, int, int, boolean, boolean, text[], boolean) from anon;

-- ================================================================ binary / BV control
-- Team A = left, Team B = right. Week BV is what is waiting for the next weekly closing.
create or replace function admin_binary_overview(p_search text default null, p_limit int default 300)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_week date := week_start_of(ist_today());
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'week_start', v_week,
    'totals', (select jsonb_build_object(
        'week_a', coalesce(sum(bv) filter (where kind = 'team_A' and week_start = v_week), 0),
        'week_b', coalesce(sum(bv) filter (where kind = 'team_B' and week_start = v_week), 0),
        'week_personal_b2b', coalesce(sum(bv) filter (where kind = 'personal' and plan = 'B2B' and week_start = v_week), 0),
        'lifetime_personal_b2b', coalesce(sum(bv) filter (where kind = 'personal' and plan = 'B2B'), 0),
        'lifetime_personal_b2c', coalesce(sum(bv) filter (where kind = 'personal' and plan = 'B2C'), 0))
       from bv_ledger),
    'carry', (select jsonb_build_object('a', coalesce(sum(carry_a), 0), 'b', coalesce(sum(carry_b), 0)) from binary_carry),
    'released', (select jsonb_build_object(
        'matched_bv', coalesce(sum(matched), 0), 'income', coalesce(sum(income), 0), 'weeks', count(distinct closing_id))
       from binary_matches),
    'paid', (select jsonb_build_object(
        'matching', coalesce(sum(amount) filter (where type = 'binary_match' and status <> 'reversed'), 0),
        'referral', coalesce(sum(amount) filter (where type = 'referral' and status <> 'reversed'), 0),
        'all', coalesce(sum(amount) filter (where status <> 'reversed'), 0),
        'paid_out', coalesce(sum(amount) filter (where status = 'paid'), 0))
       from earnings),
    'b2b_sales', (select coalesce(sum(total), 0) from orders where status = 'confirmed' and plan = 'B2B'),
    'b2c_sales', (select coalesce(sum(total), 0) from orders where status = 'confirmed' and plan = 'B2C'),
    'consultants', (select coalesce(jsonb_agg(x order by x.week_a + x.week_b + x.carry_a + x.carry_b desc), '[]') from (
        select c.id, c.code, c.full_name, c.phone, c.status, c.lifetime_matched_bv,
               coalesce(w.a, 0) as week_a, coalesce(w.b, 0) as week_b,
               coalesce(bc.carry_a, 0) as carry_a, coalesce(bc.carry_b, 0) as carry_b,
               least(coalesce(w.a, 0) + coalesce(bc.carry_a, 0), coalesce(w.b, 0) + coalesce(bc.carry_b, 0)) as matchable,
               matching_percent_of(c.id) as match_percent,
               (select coalesce(sum(amount), 0) from earnings e where e.consultant_id = c.id and e.type = 'binary_match' and e.status <> 'reversed') as matching_income,
               (select count(*) from consultants d where d.sponsor_id = c.id and d.status = 'active' and d.first_b2b_at is not null) as active_directs
          from consultants c
          left join binary_carry bc on bc.consultant_id = c.id
          left join (select consultant_id,
                            sum(bv) filter (where kind = 'team_A') as a, sum(bv) filter (where kind = 'team_B') as b
                       from bv_ledger where week_start = v_week group by consultant_id) w on w.consultant_id = c.id
         where p_search is null or c.full_name ilike '%' || p_search || '%' or c.code ilike '%' || p_search || '%' or c.phone like '%' || p_search || '%'
         order by coalesce(w.a, 0) + coalesce(w.b, 0) + coalesce(bc.carry_a, 0) + coalesce(bc.carry_b, 0) desc
         limit p_limit) x));
end $$;
revoke execute on function admin_binary_overview(text, int) from anon;

-- manual BV correction: this week's Team A / Team B BV, or the carry forward
create or replace function admin_adjust_bv(p_consultant uuid, p_leg text, p_bv numeric, p_target text, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_week date := week_start_of(ist_today());
begin
  if not is_super_admin() then raise exception 'Only the super admin can change BV'; end if;
  if p_leg not in ('A', 'B') then raise exception 'Choose Team A or Team B'; end if;
  if p_bv is null or p_bv = 0 then raise exception 'Enter the BV'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'Enter a reason'; end if;
  if not exists (select 1 from consultants where id = p_consultant) then raise exception 'Consultant not found'; end if;

  if p_target = 'carry' then
    insert into binary_carry (consultant_id) values (p_consultant) on conflict do nothing;
    update binary_carry set
        carry_a = case when p_leg = 'A' then greatest(carry_a + p_bv, 0) else carry_a end,
        carry_b = case when p_leg = 'B' then greatest(carry_b + p_bv, 0) else carry_b end,
        updated_at = now()
     where consultant_id = p_consultant;
  else
    insert into bv_ledger (consultant_id, kind, plan, bv, business_date, week_start)
    values (p_consultant, 'team_' || p_leg, 'B2B', p_bv, ist_today(), v_week);
  end if;
  perform log_action('bv.adjust', 'consultants', p_consultant::text,
    jsonb_build_object('leg', p_leg, 'bv', p_bv, 'target', coalesce(p_target, 'week'), 'note', p_note));
  perform notify(p_consultant, 'BV updated',
    'Team ' || p_leg || ' BV ' || case when p_bv > 0 then 'increased' else 'reduced' end || ' by ' || abs(p_bv) || ': ' || p_note,
    jsonb_build_object('route', '/bv'));
end $$;
revoke execute on function admin_adjust_bv(uuid, text, numeric, text, text) from anon;

-- ================================================================ packages on the website
grant execute on function list_packages() to anon;

-- Real Automation : Hybrid Business Plan
--
-- B2B (binary)  : DP = MRP - 15%, BV = 50% of DP after GST, referral 10% of BV to the sponsor,
--                 weekly matching 8 / 10 / 12% by number of direct sponsors, carry forward.
-- B2C (customer): customer pays MRP, retail margin 15%, personal commission 20% of BV,
--                 demo expenses 3% of BV, performance bonus 2-12% on 2-month cumulative BV,
--                 rank difference income TM 3% ... Area Director 24%,
--                 royalty pool 10% of company BV, experience centre pool 10% of B2C BV.
-- Fixed incentives: matched BV milestones (kit, car down payment) and monthly EMI support.
--
-- Every number lives in settings, ranks, achievements or emi_slabs and is edited from the admin panel.

alter type earning_type add value if not exists 'referral';
alter type earning_type add value if not exists 'retail_margin';
alter type earning_type add value if not exists 'personal_commission';
alter type earning_type add value if not exists 'demo_expense';
alter type earning_type add value if not exists 'performance_bonus';
alter type earning_type add value if not exists 'team_bonus';
alter type earning_type add value if not exists 'royalty_pool';
alter type earning_type add value if not exists 'experience_pool';

-- ---------------------------------------------------------------- products: MRP, DP and BV per plan
alter table products add column if not exists dp numeric(12,2);
alter table products add column if not exists bv_b2b numeric(12,2);
alter table products add column if not exists bv_b2c numeric(12,2);
alter table products drop column if exists price;
alter table products drop column if exists bv;

comment on column products.mrp    is 'Customer price incl. GST. B2C orders are billed at MRP.';
comment on column products.dp     is 'Distributor price incl. GST for B2B. Empty = MRP minus b2b_dp_discount_percent.';
comment on column products.bv_b2b is 'BV per unit on B2B. Empty = b2b_bv_percent of DP after GST.';
comment on column products.bv_b2c is 'BV per unit on B2C. Empty = b2c_bv_percent of MRP after GST.';

create or replace function product_dp(p products) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(p.dp, round(p.mrp * (1 - setting_num('b2b_dp_discount_percent', 15) / 100)));
$$;

create or replace function product_bv(p products, p_plan plan_type) returns numeric
language sql stable security definer set search_path = public as $$
  select case p_plan
    when 'B2B' then coalesce(p.bv_b2b, round(product_dp(p) / (1 + p.gst_rate / 100) * setting_num('b2b_bv_percent', 50) / 100))
    else coalesce(p.bv_b2c, round(p.mrp / (1 + p.gst_rate / 100) * setting_num('b2c_bv_percent', 5) / 100))
  end;
$$;

create or replace view products_catalog with (security_invoker = true) as
select p.id, p.category_id, p.sku, p.name, p.description, p.image_url, p.mrp, p.gst_rate,
       product_dp(p) as dp, product_bv(p, 'B2B') as bv_b2b, product_bv(p, 'B2C') as bv_b2c,
       p.dp as dp_fixed, p.bv_b2b as bv_b2b_fixed, p.bv_b2c as bv_b2c_fixed,
       p.b2b_eligible, p.b2c_eligible, p.stock, p.is_active, p.sort
  from products p;
grant select on products_catalog to anon, authenticated;

-- ---------------------------------------------------------------- ranks
create table if not exists ranks (
  id            serial primary key,
  code          text not null unique,
  name          text not null,
  percent       numeric(5,2) not null,
  required_bv   numeric(16,2) not null,
  window_months int not null default 3,
  sort          int not null default 0,
  is_active     boolean not null default true
);

alter table consultants add column if not exists rank_id int references ranks(id);
alter table consultants add column if not exists rank_at timestamptz;
alter table consultants add column if not exists is_experience_centre boolean not null default false;

create table if not exists rank_history (
  id            bigserial primary key,
  consultant_id uuid not null references consultants(id) on delete cascade,
  rank_id       int not null references ranks(id),
  qualifying_bv numeric(16,2),
  by_admin      uuid references auth.users(id),
  created_at    timestamptz not null default now()
);
create index if not exists rank_history_c on rank_history (consultant_id);

create table if not exists monthly_closings (
  id           serial primary key,
  month        date not null unique,
  closed_at    timestamptz not null default now(),
  closed_by    uuid references auth.users(id),
  totals       jsonb not null default '{}'
);

alter table earnings add column if not exists ref_month_id int references monthly_closings(id);

alter table ranks enable row level security;
alter table rank_history enable row level security;
alter table monthly_closings enable row level security;
create policy admin_all on ranks for all to authenticated using (is_admin()) with check (is_admin());
create policy admin_all on rank_history for all to authenticated using (is_admin()) with check (is_admin());
create policy admin_all on monthly_closings for all to authenticated using (is_admin()) with check (is_admin());
create policy read_ranks on ranks for select to authenticated using (is_active);
create policy read_months on monthly_closings for select to authenticated using (true);
create policy own_rank_history on rank_history for select to authenticated using (consultant_id = my_consultant_id());

-- obsolete starter settings from the first plan draft
delete from settings where key in ('binary_percent', 'first_purchase_benefit_percent', 'direct_sale_percent_b2c', 'b2c_level_percents');

-- ================================================================ helpers

create or replace function rank_percent(p_consultant uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select r.percent from consultants c join ranks r on r.id = c.rank_id
                    where c.id = p_consultant and c.status = 'active'), 0);
$$;

create or replace function counted_directs(p_consultant uuid) returns table (total int, leg_a int, leg_b int)
language sql stable security definer set search_path = public as $$
  select count(*)::int,
         count(*) filter (where tp.leg = 'A')::int,
         count(*) filter (where tp.leg = 'B')::int
    from consultants d
    left join tree_paths tp on tp.ancestor_id = p_consultant and tp.descendant_id = d.id
   where d.sponsor_id = p_consultant
     and d.status = 'active'
     and (coalesce(setting('matching_direct_rule') #>> '{}', 'qualified') = 'any' or d.first_b2b_at is not null);
$$;

-- Matching % for a consultant from the tiers in settings (0 = not eligible yet)
create or replace function matching_percent_of(p_consultant uuid) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare
  d record;
  t jsonb;
  v numeric := 0;
begin
  select * into d from counted_directs(p_consultant);
  if coalesce((setting('matching_requires_each_leg') #>> '{}')::boolean, false) and (d.leg_a = 0 or d.leg_b = 0) then
    return 0;
  end if;
  for t in select * from jsonb_array_elements(coalesce(setting('matching_tiers'), '[]')) order by (value->>'min_directs')::int loop
    if d.total >= (t->>'min_directs')::int then v := (t->>'percent')::numeric; end if;
  end loop;
  return v;
end $$;

create or replace function earning_status_for(p_consultant uuid) returns earning_status
language sql stable security definer set search_path = public as $$
  select case
    when coalesce((setting('qualification_required') #>> '{}')::boolean, true)
         and (select first_b2b_at from consultants where id = p_consultant) is null
    then 'reserved'::earning_status else 'confirmed'::earning_status end;
$$;

create or replace function credit(p_consultant uuid, p_type earning_type, p_amount numeric, p_order uuid,
                                  p_note text, p_from uuid default null, p_level int default null)
returns void language plpgsql security definer set search_path = public as $$
declare s earning_status;
begin
  if p_amount is null or p_amount <= 0 then return; end if;
  s := earning_status_for(p_consultant);
  insert into earnings (consultant_id, type, status, amount, ref_order_id, from_consultant_id, level, note, confirmed_at)
  values (p_consultant, p_type, s, round(p_amount, 2), p_order, p_from, p_level, p_note,
          case when s = 'confirmed' then now() end);
end $$;

-- personal + team B2C BV of a consultant between two dates (ranks)
create or replace function rank_bv(p_consultant uuid, p_from date, p_to date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(bv), 0) from bv_ledger
   where consultant_id = p_consultant and business_date between p_from and p_to
     and (
       (kind = 'personal' and plan = 'B2C') or kind = 'b2c_team'
       or (coalesce((setting('rank_bv_includes_b2b') #>> '{}')::boolean, false)
           and ((kind = 'personal' and plan = 'B2B') or kind in ('team_A', 'team_B')))
     );
$$;

create or replace function personal_b2c_bv(p_consultant uuid, p_from date, p_to date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(bv), 0) from bv_ledger
   where consultant_id = p_consultant and kind = 'personal' and plan = 'B2C'
     and business_date between p_from and p_to;
$$;

create or replace function performance_percent(p_bv numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(max((s->>'percent')::numeric) filter (where p_bv >= (s->>'bv')::numeric), 0)
    from jsonb_array_elements(coalesce(setting('performance_slabs'), '[]')) s;
$$;

-- ================================================================ orders

create or replace function create_order_for(
  p_consultant uuid, p_plan plan_type, p_items jsonb, p_customer jsonb,
  p_idempotency_key text, p_payment jsonb default '{}'
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  c          consultants%rowtype;
  v_order    orders%rowtype;
  v_item     jsonb;
  p          products%rowtype;
  v_qty      int;
  v_unit     numeric;
  v_ubv      numeric;
  v_subtotal numeric := 0;
  v_taxable  numeric := 0;
  v_bv       numeric := 0;
  v_mrp      numeric := 0;
  v_id       uuid;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'Missing order reference';
  end if;

  select * into v_order from orders where idempotency_key = p_idempotency_key;
  if found then
    if v_order.consultant_id <> p_consultant then raise exception 'Order reference already used'; end if;
    return jsonb_build_object('id', v_order.id, 'order_no', v_order.order_no, 'total', v_order.total,
                              'total_bv', v_order.total_bv, 'status', v_order.status, 'duplicate', true);
  end if;

  select * into c from consultants where id = p_consultant for update;
  if not found then raise exception 'Consultant not found'; end if;
  if c.status <> 'active' then raise exception 'Sales access is not active for this account'; end if;
  if c.first_b2b_at is null and p_plan <> 'B2B'
     and coalesce((setting('first_sale_must_be_b2b') #>> '{}')::boolean, true) then
    raise exception 'Your first purchase must be under the B2B Plan';
  end if;
  if coalesce(trim(p_customer->>'name'), '') = '' or coalesce(trim(p_customer->>'phone'), '') = '' then
    raise exception 'Customer name and phone are required';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Select at least one product';
  end if;

  v_id := gen_random_uuid();
  insert into orders (id, consultant_id, plan, customer_name, customer_phone, customer_email, customer_address,
                      customer_gstin, subtotal, total, taxable_value, total_bv, payment_mode, payment_ref, notes,
                      idempotency_key, is_first_b2b)
  values (v_id, c.id, p_plan, trim(p_customer->>'name'), trim(p_customer->>'phone'), p_customer->>'email',
          p_customer->>'address', p_customer->>'gstin', 0, 0, 0, 0, p_payment->>'mode', p_payment->>'ref',
          p_customer->>'notes', p_idempotency_key,
          p_plan = 'B2B' and c.first_b2b_at is null);

  for v_item in select * from jsonb_array_elements(p_items) loop
    v_qty := greatest(coalesce((v_item->>'qty')::int, 1), 1);
    select * into p from products where id = (v_item->>'product_id')::int and is_active;
    if not found then raise exception 'A selected product is no longer available'; end if;
    if (p_plan = 'B2B' and not p.b2b_eligible) or (p_plan = 'B2C' and not p.b2c_eligible) then
      raise exception '% is not eligible for the % Plan', p.name, p_plan;
    end if;
    if p.stock is not null and p.stock < v_qty then raise exception '% is out of stock', p.name; end if;

    v_unit := case p_plan when 'B2B' then product_dp(p) else p.mrp end;
    v_ubv  := product_bv(p, p_plan);

    insert into order_items (order_id, product_id, name, sku, qty, unit_price, unit_bv, line_total, line_bv)
    values (v_id, p.id, p.name, p.sku, v_qty, v_unit, v_ubv, v_unit * v_qty, v_ubv * v_qty);

    v_subtotal := v_subtotal + v_unit * v_qty;
    v_mrp      := v_mrp + p.mrp * v_qty;
    v_taxable  := v_taxable + (v_unit * v_qty) / (1 + p.gst_rate / 100);
    v_bv       := v_bv + v_ubv * v_qty;
  end loop;

  -- discount column records the self discount (MRP - DP) on B2B
  update orders set subtotal = v_mrp, discount = v_mrp - v_subtotal, total = v_subtotal,
                    taxable_value = round(v_taxable, 2), total_bv = v_bv
   where id = v_id returning * into v_order;

  if coalesce((setting('auto_confirm_orders') #>> '{}')::boolean, false) then
    perform post_order(v_id, null);
    select * into v_order from orders where id = v_id;
  end if;

  return jsonb_build_object('id', v_order.id, 'order_no', v_order.order_no, 'mrp_total', v_order.subtotal,
                            'discount', v_order.discount, 'total', v_order.total, 'total_bv', v_order.total_bv,
                            'status', v_order.status, 'duplicate', false);
end $$;

create or replace function post_order(p_order uuid, p_actor uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  o       orders%rowtype;
  seller  consultants%rowtype;
  v_day   date := ist_today();
  v_week  date := week_start_of(ist_today());
  v_node  uuid;
  v_pct   numeric;
  v_paid  numeric := 0;
  v_max   numeric;
  v_lvl   int := 0;
  v_sp    consultants%rowtype;
begin
  select * into o from orders where id = p_order for update;
  if not found then raise exception 'Order not found'; end if;
  if o.status <> 'pending' then raise exception 'Only pending orders can be confirmed'; end if;
  select * into seller from consultants where id = o.consultant_id for update;

  update products p set stock = p.stock - oi.qty
    from order_items oi where oi.order_id = o.id and oi.product_id = p.id and p.stock is not null;

  insert into bv_ledger (consultant_id, kind, plan, bv, source_order_id, source_consultant_id, business_date, week_start)
  values (seller.id, 'personal', o.plan, o.total_bv, o.id, seller.id, v_day, v_week);

  if o.plan = 'B2B' then
    -- BV up the binary tree, on the team the buyer sits in
    insert into bv_ledger (consultant_id, kind, plan, bv, source_order_id, source_consultant_id, business_date, week_start)
    select tp.ancestor_id, 'team_' || tp.leg::text, 'B2B', o.total_bv, o.id, seller.id, v_day, v_week
      from tree_paths tp where tp.descendant_id = seller.id;

    -- referral commission to the sponsor
    if seller.sponsor_id is not null
       and (coalesce(setting('referral_on') #>> '{}', 'every') = 'every' or seller.first_b2b_at is null) then
      select * into v_sp from consultants where id = seller.sponsor_id;
      if v_sp.status = 'active' then
        perform credit(v_sp.id, 'referral', o.total_bv * setting_num('referral_percent', 10) / 100, o.id,
                       'Referral on ' || o.order_no || ' by ' || seller.full_name, seller.id, 1);
      end if;
    end if;

    perform credit(seller.id, 'direct_sale', o.taxable_value * setting_num('direct_sale_percent_b2b', 0) / 100, o.id,
                   'Direct purchase ' || o.order_no);

    if seller.first_b2b_at is null then
      update consultants set first_b2b_at = now() where id = seller.id;
      update earnings set status = 'confirmed', confirmed_at = now()
       where consultant_id = seller.id and status = 'reserved';
      perform notify(seller.id, 'You are qualified',
        'Your first B2B purchase is confirmed. Reserved earnings are now confirmed.', jsonb_build_object('route', '/earnings'));
    end if;
  else
    -- seller's own B2C income
    perform credit(seller.id, 'retail_margin', o.taxable_value * setting_num('retail_margin_percent', 15) / 100, o.id,
                   'Retail margin ' || o.order_no);
    perform credit(seller.id, 'personal_commission', o.total_bv * setting_num('personal_commission_percent', 20) / 100, o.id,
                   'Personal commission ' || o.order_no);
    perform credit(seller.id, 'demo_expense', o.total_bv * setting_num('demo_expense_percent', 3) / 100, o.id,
                   'Demo expenses ' || o.order_no);

    -- B2C BV to every sponsor upline (ranks use personal + team B2C BV)
    insert into bv_ledger (consultant_id, kind, plan, bv, source_order_id, source_consultant_id, business_date, week_start)
    with recursive up as (
      select sponsor_id as id, 1 as lvl from consultants where id = seller.id
      union all
      select c.sponsor_id, up.lvl + 1 from consultants c join up on c.id = up.id
       where c.sponsor_id is not null and up.lvl < 500
    )
    select id, 'b2c_team', 'B2C', o.total_bv, o.id, seller.id, v_day, v_week from up where id is not null;

    -- rank difference income: seller first, then up the sponsor line; each earns only the
    -- difference between their rank % and the highest % already paid below them
    select coalesce(max(percent), 0) into v_max from ranks where is_active;
    v_node := seller.id;
    while v_node is not null and v_paid < v_max and v_lvl < 500 loop
      v_pct := rank_percent(v_node);
      if v_pct > v_paid then
        perform credit(v_node, 'team_bonus', o.total_bv * (v_pct - v_paid) / 100, o.id,
                       case when v_node = seller.id then 'Rank income on own sale ' else 'Team difference income ' end || o.order_no,
                       case when v_node = seller.id then null else seller.id end, v_lvl);
        v_paid := v_pct;
      end if;
      select sponsor_id into v_node from consultants where id = v_node;
      v_lvl := v_lvl + 1;
    end loop;
  end if;

  update orders set status = 'confirmed', confirmed_at = now(), confirmed_by = p_actor where id = o.id;
  perform notify(seller.id, 'Order confirmed',
    o.order_no || ' confirmed. ' || o.total_bv || ' BV added.', jsonb_build_object('route', '/orders', 'order_id', o.id));
end $$;

-- ================================================================ weekly matching (B2B binary)

create or replace function close_week(p_week_start date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_week     date := coalesce(week_start_of(p_week_start), week_start_of(ist_today()) - 7);
  v_cap      numeric := setting_num('binary_weekly_cap', 0);
  v_cfmax    numeric := setting_num('carry_forward_max', 0);
  v_closing  int;
  v_count    int := 0;
  v_mt       numeric := 0;
  v_it       numeric := 0;
  r          record;
  ta numeric; tb numeric; m numeric; inc numeric; na numeric; nb numeric; pct numeric; capped boolean; ok boolean;
begin
  if auth.uid() is not null and not is_admin() then raise exception 'Not allowed'; end if;
  if v_week >= week_start_of(ist_today()) then raise exception 'The running week cannot be closed yet'; end if;
  if exists (select 1 from weekly_closings where week_start = v_week) then
    raise exception 'Week starting % is already closed', v_week;
  end if;

  insert into weekly_closings (week_start, week_end, closed_by) values (v_week, v_week + 6, auth.uid())
  returning id into v_closing;

  for r in
    with wk as (
      select consultant_id,
             coalesce(sum(bv) filter (where kind = 'team_A'), 0) a,
             coalesce(sum(bv) filter (where kind = 'team_B'), 0) b
        from bv_ledger where week_start = v_week and kind in ('team_A', 'team_B') group by consultant_id
    )
    select c.id, c.status, c.first_b2b_at, coalesce(wk.a, 0) a, coalesce(wk.b, 0) b,
           coalesce(bc.carry_a, 0) ca, coalesce(bc.carry_b, 0) cb
      from consultants c
      left join wk on wk.consultant_id = c.id
      left join binary_carry bc on bc.consultant_id = c.id
     where wk.consultant_id is not null or coalesce(bc.carry_a, 0) <> 0 or coalesce(bc.carry_b, 0) <> 0
  loop
    ta := greatest(r.a + r.ca, 0);
    tb := greatest(r.b + r.cb, 0);
    pct := case when r.status = 'active' and r.first_b2b_at is not null then matching_percent_of(r.id) else 0 end;
    ok := pct > 0;
    capped := false;
    if ok then
      m := least(ta, tb);
      inc := round(m * pct / 100, 2);
      if v_cap > 0 and inc > v_cap then inc := v_cap; capped := true; end if;
      na := ta - m; nb := tb - m;
    else
      m := 0; inc := 0; na := ta; nb := tb;   -- not eligible yet: keep everything as carry forward
    end if;
    if v_cfmax > 0 then na := least(na, v_cfmax); nb := least(nb, v_cfmax); end if;

    insert into binary_matches (closing_id, consultant_id, week_a, week_b, prev_carry_a, prev_carry_b,
                                matched, income, capped, new_carry_a, new_carry_b, qualified)
    values (v_closing, r.id, r.a, r.b, r.ca, r.cb, m, inc, capped, na, nb, ok);

    insert into binary_carry (consultant_id, carry_a, carry_b, updated_at) values (r.id, na, nb, now())
    on conflict (consultant_id) do update set carry_a = excluded.carry_a, carry_b = excluded.carry_b, updated_at = now();

    if inc > 0 then
      insert into earnings (consultant_id, type, status, amount, ref_closing_id, note, confirmed_at)
      values (r.id, 'binary_match', 'confirmed', inc, v_closing,
              'Matching ' || pct || '% on ' || m || ' BV, ' || to_char(v_week, 'DD Mon') || ' - ' || to_char(v_week + 6, 'DD Mon YYYY'), now());
      perform notify(r.id, 'Weekly matching credited',
        'Rs ' || to_char(inc, 'FM99,99,99,990.00') || ' for ' || m || ' matched BV at ' || pct || '%.', jsonb_build_object('route', '/earnings'));
    end if;
    if m > 0 then
      update consultants set lifetime_matched_bv = lifetime_matched_bv + m where id = r.id;
      perform evaluate_achievements(r.id);
    end if;
    v_count := v_count + 1; v_mt := v_mt + m; v_it := v_it + inc;
  end loop;

  update weekly_closings set consultants = v_count, total_matched = v_mt, total_income = v_it where id = v_closing;
  perform log_action('week.close', 'weekly_closings', v_closing::text, jsonb_build_object('week_start', v_week, 'income', v_it));
  return jsonb_build_object('closing_id', v_closing, 'week_start', v_week, 'consultants', v_count, 'matched', v_mt, 'income', v_it);
end $$;

-- ================================================================ ranks

-- Upgrades a consultant to the highest rank they qualify for at p_on (ranks are kept once achieved)
create or replace function evaluate_rank(p_consultant uuid, p_on date default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_on   date := coalesce(p_on, ist_today());
  cur    int;
  rk     ranks%rowtype;
  v_bv   numeric;
  best   ranks%rowtype;
  best_bv numeric;
begin
  select coalesce(r.sort, -1) into cur from consultants c left join ranks r on r.id = c.rank_id where c.id = p_consultant;
  for rk in select * from ranks where is_active and sort > cur order by sort loop
    v_bv := rank_bv(p_consultant, (date_trunc('month', v_on) - make_interval(months => rk.window_months - 1))::date, v_on);
    if v_bv >= rk.required_bv then best := rk; best_bv := v_bv; end if;
  end loop;
  if best.id is not null then
    update consultants set rank_id = best.id, rank_at = now() where id = p_consultant;
    insert into rank_history (consultant_id, rank_id, qualifying_bv) values (p_consultant, best.id, best_bv);
    perform notify(p_consultant, 'New rank: ' || best.name,
      'Congratulations! You are now ' || best.name || ' and earn ' || best.percent || '% on team B2C BV.',
      jsonb_build_object('route', '/rank'));
  end if;
end $$;

create or replace function evaluate_all_ranks(p_on date default null) returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; before int;
begin
  if auth.uid() is not null and not is_admin() then raise exception 'Not allowed'; end if;
  for r in select distinct consultant_id from bv_ledger where plan = 'B2C'
            or coalesce((setting('rank_bv_includes_b2b') #>> '{}')::boolean, false) loop
    select rank_id into before from consultants where id = r.consultant_id;
    perform evaluate_rank(r.consultant_id, p_on);
    if (select rank_id from consultants where id = r.consultant_id) is distinct from before then n := n + 1; end if;
  end loop;
  return n;
end $$;

create or replace function admin_set_rank(p_consultant uuid, p_rank int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update consultants set rank_id = p_rank, rank_at = now() where id = p_consultant;
  if p_rank is not null then
    insert into rank_history (consultant_id, rank_id, by_admin) values (p_consultant, p_rank, auth.uid());
  end if;
  perform log_action('consultant.rank', 'consultants', p_consultant::text, jsonb_build_object('rank_id', p_rank));
end $$;

create or replace function admin_set_experience_centre(p_consultant uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update consultants set is_experience_centre = p_on where id = p_consultant;
  perform log_action('consultant.experience_centre', 'consultants', p_consultant::text, jsonb_build_object('on', p_on));
end $$;

-- ================================================================ monthly closing (B2C)
-- performance bonus, rank upgrades, royalty pool, experience centre pool

create or replace function close_month(p_month date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_m      date := date_trunc('month', coalesce(p_month, (ist_today() - interval '1 month')::date))::date;
  v_end    date := (date_trunc('month', coalesce(p_month, (ist_today() - interval '1 month')::date)) + interval '1 month - 1 day')::date;
  v_win    int := greatest(setting_num('performance_window_months', 2)::int, 1);
  v_id     int;
  r        record;
  v_cum    numeric; v_pct numeric; v_amt numeric;
  v_perf_n int := 0; v_perf_t numeric := 0;
  v_ranks  int;
  v_basis  numeric; v_pool numeric; v_n int; v_share numeric;
  v_roy    jsonb := '{}'; v_exp jsonb := '{}';
  v_min_sort int;
begin
  if auth.uid() is not null and not is_admin() then raise exception 'Not allowed'; end if;
  if v_m >= date_trunc('month', ist_today())::date then raise exception 'The running month cannot be closed yet'; end if;
  if exists (select 1 from monthly_closings where month = v_m) then raise exception 'Month % is already closed', to_char(v_m, 'Mon YYYY'); end if;

  insert into monthly_closings (month, closed_by) values (v_m, auth.uid()) returning id into v_id;

  -- 1. performance bonus on this month's personal B2C BV, slab from cumulative BV of the window
  for r in
    select c.id from consultants c
     where c.status = 'active' and personal_b2c_bv(c.id, v_m, v_end) > 0
  loop
    v_cum := personal_b2c_bv(r.id, (v_m - make_interval(months => v_win - 1))::date, v_end);
    v_pct := performance_percent(v_cum);
    v_amt := round(personal_b2c_bv(r.id, v_m, v_end) * v_pct / 100, 2);
    if v_amt > 0 then
      insert into earnings (consultant_id, type, status, amount, ref_month_id, note, confirmed_at)
      values (r.id, 'performance_bonus', earning_status_for(r.id), v_amt, v_id,
              'Performance ' || v_pct || '% for ' || to_char(v_m, 'Mon YYYY') || ' (' || v_win || '-month BV ' || v_cum || ')', now());
      perform notify(r.id, 'Performance bonus credited',
        'Rs ' || to_char(v_amt, 'FM99,99,99,990.00') || ' at ' || v_pct || '% for ' || to_char(v_m, 'Mon YYYY') || '.',
        jsonb_build_object('route', '/earnings'));
      v_perf_n := v_perf_n + 1; v_perf_t := v_perf_t + v_amt;
    end if;
  end loop;

  -- 2. rank upgrades as of month end
  v_ranks := evaluate_all_ranks(v_end);

  -- 3. royalty pool: % of company BV for the month, equal shares to the qualifying ranks
  select coalesce(sum(bv), 0) into v_basis from bv_ledger
   where kind = 'personal' and business_date between v_m and v_end
     and (coalesce(setting('royalty_pool_basis') #>> '{}', 'all') = 'all' or plan = 'B2C');
  v_pool := round(v_basis * setting_num('royalty_pool_percent', 10) / 100, 2);
  select sort into v_min_sort from ranks where code = coalesce(setting('royalty_pool_min_rank') #>> '{}', 'DIR');
  select count(*) into v_n from consultants c join ranks rk on rk.id = c.rank_id
   where c.status = 'active' and rk.sort >= coalesce(v_min_sort, 999999);
  if v_pool > 0 and v_n > 0 then
    v_share := round(v_pool / v_n, 2);
    insert into earnings (consultant_id, type, status, amount, ref_month_id, note, confirmed_at)
    select c.id, 'royalty_pool', 'confirmed', v_share, v_id, 'Royalty pool share ' || to_char(v_m, 'Mon YYYY'), now()
      from consultants c join ranks rk on rk.id = c.rank_id
     where c.status = 'active' and rk.sort >= v_min_sort;
  end if;
  v_roy := jsonb_build_object('basis_bv', v_basis, 'pool', v_pool, 'members', v_n, 'share', coalesce(v_share, 0));

  -- 4. experience centre pool: % of B2C BV, equal shares to active experience centres
  v_share := null;
  select coalesce(sum(bv), 0) into v_basis from bv_ledger
   where kind = 'personal' and plan = 'B2C' and business_date between v_m and v_end;
  v_pool := round(v_basis * setting_num('experience_pool_percent', 10) / 100, 2);
  select count(*) into v_n from consultants where status = 'active' and is_experience_centre;
  if v_pool > 0 and v_n > 0 then
    v_share := round(v_pool / v_n, 2);
    insert into earnings (consultant_id, type, status, amount, ref_month_id, note, confirmed_at)
    select id, 'experience_pool', 'confirmed', v_share, v_id, 'Experience centre pool ' || to_char(v_m, 'Mon YYYY'), now()
      from consultants where status = 'active' and is_experience_centre;
  end if;
  v_exp := jsonb_build_object('basis_bv', v_basis, 'pool', v_pool, 'members', v_n, 'share', coalesce(v_share, 0));

  update monthly_closings set totals = jsonb_build_object(
    'performance', jsonb_build_object('consultants', v_perf_n, 'amount', v_perf_t),
    'rank_upgrades', v_ranks, 'royalty', v_roy, 'experience', v_exp) where id = v_id;

  perform log_action('month.close', 'monthly_closings', v_id::text, jsonb_build_object('month', v_m));
  return (select totals || jsonb_build_object('month', month, 'id', id) from monthly_closings where id = v_id);
end $$;

-- ================================================================ consultant reads

create or replace function my_dashboard() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  c       consultants%rowtype;
  v_ws    date := week_start_of(ist_today());
  v_m     date := date_trunc('month', ist_today())::date;
  v_win   int := greatest(setting_num('performance_window_months', 2)::int, 1);
  v_bv    jsonb;
  v_carry binary_carry%rowtype;
  v_mp    numeric;
  v_pot   numeric := 0;
  v_ta    numeric; v_tb numeric;
  v_car   achievements%rowtype;
  v_next  achievements%rowtype;
  v_rank  ranks%rowtype;
  v_nr    ranks%rowtype;
  v_d     record;
  v_cum   numeric;
begin
  select * into c from consultants where user_id = auth.uid();
  if not found then raise exception 'Not a consultant account'; end if;

  v_bv := week_bv_of(c.id, v_ws, v_ws + 6);
  select * into v_carry from binary_carry where consultant_id = c.id;
  v_mp := case when c.status = 'active' and c.first_b2b_at is not null then matching_percent_of(c.id) else 0 end;
  v_ta := greatest((v_bv->>'team_a')::numeric + coalesce(v_carry.carry_a, 0), 0);
  v_tb := greatest((v_bv->>'team_b')::numeric + coalesce(v_carry.carry_b, 0), 0);
  v_pot := round(least(v_ta, v_tb) * v_mp / 100, 2);
  if setting_num('binary_weekly_cap', 0) > 0 then v_pot := least(v_pot, setting_num('binary_weekly_cap', 0)); end if;

  select * into v_car from achievements where is_car_down_payment and is_active order by required_bv limit 1;
  select * into v_next from achievements where is_active and required_bv > c.lifetime_matched_bv order by required_bv limit 1;
  select * into v_rank from ranks where id = c.rank_id;
  select * into v_nr from ranks where is_active and sort > coalesce(v_rank.sort, -1) order by sort limit 1;
  select * into v_d from counted_directs(c.id);
  v_cum := personal_b2c_bv(c.id, (v_m - make_interval(months => v_win - 1))::date, ist_today());

  return jsonb_build_object(
    'consultant', jsonb_build_object(
      'id', c.id, 'code', c.code, 'full_name', c.full_name, 'phone', c.phone, 'email', c.email,
      'status', c.status, 'kyc_status', c.kyc_status, 'payout_verified', c.payout_verified,
      'qualified', c.first_b2b_at is not null, 'joined_at', c.joined_at, 'avatar_url', c.avatar_url,
      'preferred_leg', c.preferred_leg, 'city', c.city, 'state', c.state, 'is_experience_centre', c.is_experience_centre,
      'sponsor', (select jsonb_build_object('name', s.full_name, 'code', s.code) from consultants s where s.id = c.sponsor_id)),
    'wallet', wallet_of(c.id) || jsonb_build_object('potential', v_pot),
    'week', v_bv || jsonb_build_object('start', v_ws, 'end', v_ws + 6, 'number', extract(week from v_ws)::int,
              'total_b2b_team', (v_bv->>'team_a')::numeric + (v_bv->>'team_b')::numeric,
              'total_b2b', (v_bv->>'team_a')::numeric + (v_bv->>'team_b')::numeric + (v_bv->>'personal_b2b')::numeric),
    'carry', jsonb_build_object('a', coalesce(v_carry.carry_a, 0), 'b', coalesce(v_carry.carry_b, 0)),
    'team', (select jsonb_build_object('a', count(*) filter (where leg = 'A'), 'b', count(*) filter (where leg = 'B'), 'total', count(*))
               from tree_paths where ancestor_id = c.id)
            || jsonb_build_object('direct', (select count(*) from consultants where sponsor_id = c.id)),
    'matching', jsonb_build_object('percent', v_mp, 'directs', v_d.total, 'directs_a', v_d.leg_a, 'directs_b', v_d.leg_b,
                                   'tiers', coalesce(setting('matching_tiers'), '[]')),
    'rank', jsonb_build_object(
      'code', v_rank.code, 'name', coalesce(v_rank.name, 'No rank yet'), 'percent', coalesce(v_rank.percent, 0),
      'next_name', v_nr.name, 'next_percent', v_nr.percent, 'next_required_bv', v_nr.required_bv,
      'next_window_months', v_nr.window_months,
      'next_current_bv', case when v_nr.id is null then null
                          else rank_bv(c.id, (v_m - make_interval(months => v_nr.window_months - 1))::date, ist_today()) end),
    'performance', jsonb_build_object('window_months', v_win, 'cumulative_bv', v_cum, 'percent', performance_percent(v_cum),
                                      'month_bv', personal_b2c_bv(c.id, v_m, ist_today()),
                                      'slabs', coalesce(setting('performance_slabs'), '[]')),
    'sales', jsonb_build_object(
      'access', c.status = 'active',
      'next_plan', case when c.first_b2b_at is null and coalesce((setting('first_sale_must_be_b2b') #>> '{}')::boolean, true)
                        then 'B2B' else 'B2B / B2C' end,
      'plans', case when c.first_b2b_at is null and coalesce((setting('first_sale_must_be_b2b') #>> '{}')::boolean, true)
                    then '["B2B"]'::jsonb else '["B2B","B2C"]'::jsonb end,
      'self_discount', setting_num('b2b_dp_discount_percent', 15),
      'retail_margin', setting_num('retail_margin_percent', 15),
      'personal_commission', setting_num('personal_commission_percent', 20),
      'demo_expense', setting_num('demo_expense_percent', 3)),
    'emi', jsonb_build_object(
      'unlocked', emi_unlocked(c.id),
      'claims_used', (select count(*) from emi_claims where consultant_id = c.id and status in ('approved', 'paid')),
      'max_claims', setting_num('emi_max_claims', 60),
      'qualifying_bv', c.lifetime_matched_bv, 'required_bv', coalesce(v_car.required_bv, 0)),
    'rewards', jsonb_build_object('qualifying_bv', c.lifetime_matched_bv, 'next_title', v_next.title, 'next_required_bv', v_next.required_bv),
    'support', coalesce(setting('support_contact'), '{}'::jsonb),
    'unread', (select count(*) from notifications where consultant_id = c.id and read_at is null)
  );
end $$;

-- Ranks, performance slabs, matching tiers and pools with the consultant's progress
create or replace function plan_overview() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c consultants%rowtype; v_m date := date_trunc('month', ist_today())::date; cur_sort int;
begin
  select * into c from consultants where user_id = auth.uid();
  if not found then raise exception 'Not a consultant account'; end if;
  select sort into cur_sort from ranks where id = c.rank_id;
  return jsonb_build_object(
    'ranks', coalesce((select jsonb_agg(jsonb_build_object(
        'code', r.code, 'name', r.name, 'percent', r.percent, 'required_bv', r.required_bv, 'window_months', r.window_months,
        'achieved', r.sort <= coalesce(cur_sort, -1), 'current', r.id = c.rank_id,
        'my_bv', rank_bv(c.id, (v_m - make_interval(months => r.window_months - 1))::date, ist_today())) order by r.sort)
      from ranks r where r.is_active), '[]'),
    'performance', jsonb_build_object(
      'window_months', setting_num('performance_window_months', 2),
      'slabs', coalesce(setting('performance_slabs'), '[]'),
      'cumulative_bv', personal_b2c_bv(c.id, (v_m - make_interval(months => setting_num('performance_window_months', 2)::int - 1))::date, ist_today()),
      'month_bv', personal_b2c_bv(c.id, v_m, ist_today())),
    'matching', jsonb_build_object('tiers', coalesce(setting('matching_tiers'), '[]'), 'percent', matching_percent_of(c.id),
                                   'directs', (select total from counted_directs(c.id)),
                                   'requires_each_leg', coalesce((setting('matching_requires_each_leg') #>> '{}')::boolean, false)),
    'b2b', jsonb_build_object('self_discount', setting_num('b2b_dp_discount_percent', 15), 'bv_percent', setting_num('b2b_bv_percent', 50),
                              'referral', setting_num('referral_percent', 10)),
    'b2c', jsonb_build_object('retail_margin', setting_num('retail_margin_percent', 15),
                              'personal_commission', setting_num('personal_commission_percent', 20),
                              'demo_expense', setting_num('demo_expense_percent', 3)),
    'pools', jsonb_build_object('royalty_percent', setting_num('royalty_pool_percent', 10),
                                'royalty_min_rank', (select name from ranks where code = coalesce(setting('royalty_pool_min_rank') #>> '{}', 'DIR')),
                                'experience_percent', setting_num('experience_pool_percent', 10),
                                'is_experience_centre', c.is_experience_centre));
end $$;

-- ================================================================ admin reads

create or replace function admin_consultant_profile(p_consultant uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c consultants%rowtype; v_ws date := week_start_of(ist_today()); v_m date := date_trunc('month', ist_today())::date; d record;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  select * into c from consultants where id = p_consultant;
  select * into d from counted_directs(c.id);
  return jsonb_build_object(
    'consultant', to_jsonb(c),
    'sponsor', (select jsonb_build_object('id', id, 'name', full_name, 'code', code) from consultants where id = c.sponsor_id),
    'parent',  (select jsonb_build_object('id', id, 'name', full_name, 'code', code) from consultants where id = c.parent_id),
    'kyc', (select to_jsonb(k) from kyc_details k where consultant_id = c.id),
    'wallet', wallet_of(c.id),
    'week', week_bv_of(c.id, v_ws, v_ws + 6),
    'month', week_bv_of(c.id, v_m, ist_today()),
    'lifetime', week_bv_of(c.id, null, null),
    'carry', (select to_jsonb(b) from binary_carry b where consultant_id = c.id),
    'team', (select jsonb_build_object('a', count(*) filter (where leg = 'A'), 'b', count(*) filter (where leg = 'B'), 'total', count(*))
               from tree_paths where ancestor_id = c.id),
    'directs', (select count(*) from consultants where sponsor_id = c.id),
    'matching', jsonb_build_object('percent', matching_percent_of(c.id), 'counted', d.total, 'a', d.leg_a, 'b', d.leg_b),
    'rank', (select jsonb_build_object('id', r.id, 'name', r.name, 'percent', r.percent) from ranks r where r.id = c.rank_id),
    'orders', (select coalesce(jsonb_agg(row_to_json(o) order by o.created_at desc), '[]') from
                 (select id, order_no, plan, total, total_bv, status, created_at from orders where consultant_id = c.id
                  order by created_at desc limit 20) o),
    'earnings', (select coalesce(jsonb_agg(row_to_json(e) order by e.created_at desc), '[]') from
                 (select id, type, status, amount, note, created_at from earnings where consultant_id = c.id
                  order by created_at desc limit 40) e));
end $$;

revoke execute on function credit(uuid, earning_type, numeric, uuid, text, uuid, int) from public, anon, authenticated;
revoke execute on function evaluate_rank(uuid, date) from public, anon, authenticated;

-- 2nd of every month 00:45 IST: monthly closing, then EMI claims at 06:00 IST
select cron.schedule('ra-monthly-close', '15 19 1 * *', $$ select public.close_month(null); $$);
select cron.schedule('ra-monthly-emi', '30 0 2 * *', $$ select public.generate_emi_claims(null); $$);

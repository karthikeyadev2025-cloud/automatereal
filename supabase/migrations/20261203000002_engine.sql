-- Real Automation : network + compensation engine
-- Every money/BV decision is made here, on the server. Apps only call these RPCs.

-- ================================================================ internal helpers

create or replace function gen_consultant_code() returns text
language plpgsql volatile set search_path = public as $$
declare
  chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v text;
begin
  loop
    v := 'RA';
    for i in 1..7 loop
      v := v || substr(chars, 1 + floor(random() * length(chars))::int, 1);
    end loop;
    exit when not exists (select 1 from consultants where code = v);
  end loop;
  return v;
end $$;

create or replace function notify(p_consultant uuid, p_title text, p_body text, p_data jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into notifications (consultant_id, title, body, data) values (p_consultant, p_title, p_body, coalesce(p_data, '{}'));
$$;

-- Places p_new in the binary tree under p_sponsor.
-- Leg: explicit > sponsor preference > weaker leg. Spill-over runs down the outer edge of that leg.
create or replace function place_consultant(p_new uuid, p_sponsor uuid, p_leg text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_leg     team_leg;
  v_pref    text;
  v_parent  uuid;
  v_child   uuid;
  v_depth   int;
  v_a       bigint;
  v_b       bigint;
begin
  perform pg_advisory_xact_lock(hashtext('ra_tree_placement'));

  if p_sponsor is null then
    if exists (select 1 from consultants where depth = 0 and id <> p_new and parent_id is null and sponsor_id is null) then
      raise exception 'A company root already exists. A sponsor code is required.';
    end if;
    update consultants set depth = 0, parent_id = null, leg = null where id = p_new;
    return;
  end if;

  select preferred_leg into v_pref from consultants where id = p_sponsor;
  v_pref := coalesce(nullif(upper(p_leg), ''), v_pref, 'auto');

  if v_pref in ('A', 'B') then
    v_leg := v_pref::team_leg;
  else
    select count(*) filter (where leg = 'A'), count(*) filter (where leg = 'B')
      into v_a, v_b
      from tree_paths where ancestor_id = p_sponsor;
    v_leg := case when v_b < v_a then 'B' else 'A' end;
  end if;

  v_parent := p_sponsor;
  loop
    select id into v_child from consultants where parent_id = v_parent and leg = v_leg;
    exit when v_child is null;
    v_parent := v_child;
    v_child := null;
  end loop;

  select depth into v_depth from consultants where id = v_parent;

  update consultants
     set parent_id = v_parent, leg = v_leg, depth = v_depth + 1
   where id = p_new;

  insert into tree_paths (ancestor_id, descendant_id, depth, leg, rel_pos)
  values (v_parent, p_new, 1, v_leg, case v_leg when 'A' then 1 else 2 end);

  insert into tree_paths (ancestor_id, descendant_id, depth, leg, rel_pos)
  select tp.ancestor_id, p_new, tp.depth + 1, tp.leg,
         (tp.rel_pos - 1) * 2 + case v_leg when 'A' then 1 else 2 end
    from tree_paths tp
   where tp.descendant_id = v_parent;
end $$;

-- Sign-up hook: an auth user whose metadata carries a sponsor_code (or root flag) becomes a consultant.
create or replace function handle_new_auth_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  m          jsonb := coalesce(new.raw_user_meta_data, '{}');
  v_sponsor  uuid;
  v_id       uuid;
  v_phone    text;
begin
  if coalesce(m->>'account_type', '') = 'admin' then
    return new;
  end if;
  -- company root can only be flagged through app_metadata, which only the service role can set
  if (m ? 'sponsor_code') is false and coalesce(new.raw_app_meta_data->>'company_root', '') <> 'true' then
    return new;
  end if;

  v_phone := regexp_replace(coalesce(m->>'phone', new.phone, ''), '[^0-9]', '', 'g');
  if length(v_phone) > 10 then v_phone := right(v_phone, 10); end if;
  if length(v_phone) <> 10 then
    raise exception 'A valid 10 digit mobile number is required';
  end if;
  if exists (select 1 from consultants where phone = v_phone) then
    raise exception 'This mobile number is already registered';
  end if;

  if coalesce(new.raw_app_meta_data->>'company_root', '') = 'true' then
    v_sponsor := null;
  else
    select id into v_sponsor from consultants
     where code = upper(trim(m->>'sponsor_code')) and status in ('pending', 'active');
    if v_sponsor is null then
      raise exception 'Invalid sponsor code';
    end if;
  end if;

  insert into consultants (user_id, code, full_name, phone, email, city, state, sponsor_id)
  values (new.id, gen_consultant_code(), coalesce(nullif(trim(m->>'full_name'), ''), 'Consultant'),
          v_phone, new.email, m->>'city', m->>'state', v_sponsor)
  returning id into v_id;

  insert into binary_carry (consultant_id) values (v_id);
  insert into kyc_details (consultant_id) values (v_id);

  perform place_consultant(v_id, v_sponsor, m->>'leg');

  if v_sponsor is not null then
    perform notify(v_sponsor, 'New team member',
      coalesce(m->>'full_name', 'A new consultant') || ' joined your team.', jsonb_build_object('route', '/team'));
  end if;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_auth_user();

-- ================================================================ public lookups

create or replace function check_sponsor(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('ok', true, 'code', code, 'name', split_part(full_name, ' ', 1) || ' ' ||
              left(coalesce(nullif(split_part(full_name, ' ', 2), ''), ''), 1))
       from consultants where code = upper(trim(p_code)) and status in ('pending', 'active')),
    jsonb_build_object('ok', false));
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
  v_subtotal numeric := 0;
  v_taxable  numeric := 0;
  v_bv       numeric := 0;
  v_discount numeric := 0;
  v_first    boolean := false;
  v_total    numeric;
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
  if c.first_b2b_at is null and p_plan <> 'B2B' then
    raise exception 'Your first sale must be under the B2B Plan';
  end if;
  if coalesce(trim(p_customer->>'name'), '') = '' or coalesce(trim(p_customer->>'phone'), '') = '' then
    raise exception 'Customer name and phone are required';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Select at least one product';
  end if;

  v_id := gen_random_uuid();

  if p_plan = 'B2B' and c.first_b2b_at is null
     and not exists (select 1 from orders where consultant_id = c.id and is_first_b2b and status = 'pending') then
    v_first := true;
  end if;

  insert into orders (id, consultant_id, plan, customer_name, customer_phone, customer_email, customer_address,
                      customer_gstin, subtotal, total, taxable_value, total_bv, payment_mode, payment_ref, notes,
                      idempotency_key, is_first_b2b)
  values (v_id, c.id, p_plan, trim(p_customer->>'name'), trim(p_customer->>'phone'), p_customer->>'email',
          p_customer->>'address', p_customer->>'gstin', 0, 0, 0, 0, p_payment->>'mode', p_payment->>'ref',
          p_customer->>'notes', p_idempotency_key, v_first);

  for v_item in select * from jsonb_array_elements(p_items) loop
    v_qty := greatest(coalesce((v_item->>'qty')::int, 1), 1);
    select * into p from products where id = (v_item->>'product_id')::int and is_active;
    if not found then raise exception 'A selected product is no longer available'; end if;
    if (p_plan = 'B2B' and not p.b2b_eligible) or (p_plan = 'B2C' and not p.b2c_eligible) then
      raise exception '% is not eligible for the % Plan', p.name, p_plan;
    end if;
    if p.stock is not null and p.stock < v_qty then
      raise exception '% is out of stock', p.name;
    end if;

    insert into order_items (order_id, product_id, name, sku, qty, unit_price, unit_bv, line_total, line_bv)
    values (v_id, p.id, p.name, p.sku, v_qty, p.price, p.bv, p.price * v_qty, p.bv * v_qty);

    v_subtotal := v_subtotal + p.price * v_qty;
    v_taxable  := v_taxable + (p.price * v_qty) / (1 + p.gst_rate / 100);
    v_bv       := v_bv + p.bv * v_qty;
  end loop;

  if v_first then
    v_discount := round(v_subtotal * setting_num('first_purchase_benefit_percent', 0) / 100, 2);
  end if;
  v_total := v_subtotal - v_discount;

  update orders
     set subtotal = v_subtotal, discount = v_discount, total = v_total,
         taxable_value = round(v_taxable * (v_total / nullif(v_subtotal, 0)), 2), total_bv = v_bv
   where id = v_id
   returning * into v_order;

  if coalesce((setting('auto_confirm_orders') #>> '{}')::boolean, false) then
    perform post_order(v_id, null);
    select * into v_order from orders where id = v_id;
  end if;

  return jsonb_build_object('id', v_order.id, 'order_no', v_order.order_no, 'subtotal', v_order.subtotal,
                            'discount', v_order.discount, 'total', v_order.total, 'total_bv', v_order.total_bv,
                            'status', v_order.status, 'duplicate', false);
end $$;

create or replace function create_order(p_plan plan_type, p_items jsonb, p_customer jsonb,
                                        p_idempotency_key text, p_payment jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me uuid := my_consultant_id();
begin
  if v_me is null then raise exception 'Not a consultant account'; end if;
  return create_order_for(v_me, p_plan, p_items, p_customer, p_idempotency_key, p_payment);
end $$;

create or replace function admin_create_order(p_consultant uuid, p_plan plan_type, p_items jsonb, p_customer jsonb,
                                              p_idempotency_key text, p_payment jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return create_order_for(p_consultant, p_plan, p_items, p_customer, p_idempotency_key, p_payment);
end $$;

-- Posts BV and sale earnings for a pending order. Internal.
create or replace function post_order(p_order uuid, p_actor uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  o           orders%rowtype;
  seller      consultants%rowtype;
  v_day       date := ist_today();
  v_week      date := week_start_of(ist_today());
  v_pct       numeric;
  v_levels    jsonb;
  v_upline    uuid;
  v_receiver  consultants%rowtype;
  v_lvl       int := 0;
  v_amount    numeric;
  r           record;
begin
  select * into o from orders where id = p_order for update;
  if not found then raise exception 'Order not found'; end if;
  if o.status <> 'pending' then raise exception 'Only pending orders can be confirmed'; end if;

  select * into seller from consultants where id = o.consultant_id for update;

  -- stock
  update products p set stock = p.stock - oi.qty
    from order_items oi
   where oi.order_id = o.id and oi.product_id = p.id and p.stock is not null;

  -- personal BV
  insert into bv_ledger (consultant_id, kind, plan, bv, source_order_id, source_consultant_id, business_date, week_start)
  values (seller.id, 'personal', o.plan, o.total_bv, o.id, seller.id, v_day, v_week);

  if o.plan = 'B2B' then
    -- B2B BV flows up the binary tree to every ancestor, on the leg the seller sits in
    insert into bv_ledger (consultant_id, kind, plan, bv, source_order_id, source_consultant_id, business_date, week_start)
    select tp.ancestor_id, 'team_' || tp.leg::text, 'B2B', o.total_bv, o.id, seller.id, v_day, v_week
      from tree_paths tp
     where tp.descendant_id = seller.id;

    if seller.first_b2b_at is null then
      update consultants set first_b2b_at = now() where id = seller.id;
      seller.first_b2b_at := now();
      update earnings set status = 'confirmed', confirmed_at = now()
       where consultant_id = seller.id and status = 'reserved';
      perform notify(seller.id, 'You are qualified',
        'Your first B2B sale is confirmed. Reserved earnings have moved to confirmed earnings.',
        jsonb_build_object('route', '/earnings'));
    end if;
  else
    -- B2C level income up the sponsor line
    v_levels := coalesce(setting('b2c_level_percents'), '[]'::jsonb);
    v_upline := seller.sponsor_id;
    while v_upline is not null and v_lvl < jsonb_array_length(v_levels) loop
      v_lvl := v_lvl + 1;
      select * into v_receiver from consultants where id = v_upline;
      insert into bv_ledger (consultant_id, kind, plan, bv, source_order_id, source_consultant_id, business_date, week_start)
      values (v_receiver.id, 'b2c_team', 'B2C', o.total_bv, o.id, seller.id, v_day, v_week);

      v_amount := round(o.taxable_value * (v_levels->>(v_lvl - 1))::numeric / 100, 2);
      if v_amount > 0 and v_receiver.status = 'active' then
        insert into earnings (consultant_id, type, status, amount, ref_order_id, from_consultant_id, level, note, confirmed_at)
        values (v_receiver.id, 'b2c_level',
                case when v_receiver.first_b2b_at is null then 'reserved' else 'confirmed' end::earning_status,
                v_amount, o.id, seller.id, v_lvl, 'B2C level ' || v_lvl || ' on ' || o.order_no,
                case when v_receiver.first_b2b_at is null then null else now() end);
      end if;
      v_upline := v_receiver.sponsor_id;
    end loop;
  end if;

  -- direct product sale earning for the seller
  v_pct := setting_num(case o.plan when 'B2B' then 'direct_sale_percent_b2b' else 'direct_sale_percent_b2c' end, 0);
  v_amount := round(o.taxable_value * v_pct / 100, 2);
  if v_amount > 0 then
    insert into earnings (consultant_id, type, status, amount, ref_order_id, note, confirmed_at)
    values (seller.id, 'direct_sale',
            case when seller.first_b2b_at is null then 'reserved' else 'confirmed' end::earning_status,
            v_amount, o.id, 'Direct sale ' || o.order_no,
            case when seller.first_b2b_at is null then null else now() end);
  end if;

  update orders set status = 'confirmed', confirmed_at = now(), confirmed_by = p_actor where id = o.id;

  perform notify(seller.id, 'Sale confirmed',
    o.order_no || ' confirmed. ' || o.total_bv || ' BV added.', jsonb_build_object('route', '/sales', 'order_id', o.id));
end $$;

create or replace function admin_confirm_order(p_order uuid, p_payment_ref text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  if p_payment_ref is not null then
    update orders set payment_ref = p_payment_ref where id = p_order;
  end if;
  perform post_order(p_order, auth.uid());
  perform log_action('order.confirm', 'orders', p_order::text, jsonb_build_object('payment_ref', p_payment_ref));
end $$;

create or replace function cancel_order(p_order uuid, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare o orders%rowtype;
begin
  select * into o from orders where id = p_order for update;
  if not found then raise exception 'Order not found'; end if;
  if not is_admin() and o.consultant_id is distinct from my_consultant_id() then raise exception 'Not allowed'; end if;
  if o.status <> 'pending' then raise exception 'Only pending orders can be cancelled'; end if;
  update orders set status = 'cancelled', cancelled_at = now(), cancel_reason = p_reason where id = p_order;
  perform log_action('order.cancel', 'orders', p_order::text, jsonb_build_object('reason', p_reason));
end $$;

-- Return of a confirmed order: BV is backed out in the current week, unpaid earnings reversed,
-- paid earnings recovered through a negative adjustment.
create or replace function admin_reverse_order(p_order uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare
  o orders%rowtype;
  e record;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  select * into o from orders where id = p_order for update;
  if o.status <> 'confirmed' then raise exception 'Only confirmed orders can be returned'; end if;

  insert into bv_ledger (consultant_id, kind, plan, bv, source_order_id, source_consultant_id, business_date, week_start)
  select consultant_id, kind, plan, -bv, source_order_id, source_consultant_id, ist_today(), week_start_of(ist_today())
    from bv_ledger where source_order_id = o.id and bv > 0;

  for e in select * from earnings where ref_order_id = o.id and type <> 'adjustment' and status <> 'reversed' loop
    if e.status = 'paid' or e.payout_id is not null then
      insert into earnings (consultant_id, type, status, amount, ref_order_id, note, confirmed_at)
      values (e.consultant_id, 'adjustment', 'confirmed', -e.amount, o.id, 'Recovery: return of ' || o.order_no, now());
    else
      update earnings set status = 'reversed', reversed_at = now() where id = e.id;
    end if;
  end loop;

  update products p set stock = p.stock + oi.qty
    from order_items oi where oi.order_id = o.id and oi.product_id = p.id and p.stock is not null;

  update orders set status = 'returned', cancelled_at = now(), cancel_reason = p_reason where id = o.id;
  perform log_action('order.return', 'orders', o.id::text, jsonb_build_object('reason', p_reason));
end $$;

-- ================================================================ weekly binary closing

create or replace function evaluate_achievements(p_consultant uuid)
returns void language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in
    insert into consultant_achievements (consultant_id, achievement_id)
    select c.id, a.id
      from consultants c join achievements a on a.is_active and a.required_bv <= c.lifetime_matched_bv
     where c.id = p_consultant
    on conflict (consultant_id, achievement_id) do nothing
    returning achievement_id
  loop
    perform notify(p_consultant, 'Achievement unlocked',
      (select title from achievements where id = r.achievement_id) || ' qualified. Our team will verify and approve it.',
      jsonb_build_object('route', '/rewards'));
  end loop;
end $$;

create or replace function close_week(p_week_start date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_week     date := coalesce(week_start_of(p_week_start), week_start_of(ist_today()) - 7);
  v_pct      numeric := setting_num('binary_percent', 10);
  v_cap      numeric := setting_num('binary_weekly_cap', 0);
  v_cfmax    numeric := setting_num('carry_forward_max', 0);
  v_closing  int;
  v_count    int := 0;
  v_matched_total numeric := 0;
  v_income_total  numeric := 0;
  r          record;
  ta numeric; tb numeric; m numeric; inc numeric; na numeric; nb numeric; capped boolean;
begin
  if auth.uid() is not null and not is_admin() then raise exception 'Not allowed'; end if;
  if v_week >= week_start_of(ist_today()) then raise exception 'The running week cannot be closed yet'; end if;
  if exists (select 1 from weekly_closings where week_start = v_week) then
    raise exception 'Week starting % is already closed', v_week;
  end if;

  insert into weekly_closings (week_start, week_end, closed_by)
  values (v_week, v_week + 6, auth.uid()) returning id into v_closing;

  for r in
    with wk as (
      select consultant_id,
             coalesce(sum(bv) filter (where kind = 'team_A'), 0) as a,
             coalesce(sum(bv) filter (where kind = 'team_B'), 0) as b
        from bv_ledger
       where week_start = v_week and kind in ('team_A', 'team_B')
       group by consultant_id
    )
    select c.id, c.status, c.first_b2b_at,
           coalesce(wk.a, 0) as a, coalesce(wk.b, 0) as b,
           coalesce(bc.carry_a, 0) as ca, coalesce(bc.carry_b, 0) as cb
      from consultants c
      left join wk on wk.consultant_id = c.id
      left join binary_carry bc on bc.consultant_id = c.id
     where wk.consultant_id is not null or coalesce(bc.carry_a, 0) <> 0 or coalesce(bc.carry_b, 0) <> 0
     for update of c
  loop
    ta := greatest(r.a + r.ca, 0);
    tb := greatest(r.b + r.cb, 0);
    capped := false;

    if r.status = 'active' and r.first_b2b_at is not null then
      m   := least(ta, tb);
      inc := round(m * v_pct / 100, 2);
      if v_cap > 0 and inc > v_cap then inc := v_cap; capped := true; end if;
      na  := ta - m;
      nb  := tb - m;
    else
      m := 0; inc := 0; na := ta; nb := tb;
    end if;

    if v_cfmax > 0 then na := least(na, v_cfmax); nb := least(nb, v_cfmax); end if;

    insert into binary_matches (closing_id, consultant_id, week_a, week_b, prev_carry_a, prev_carry_b,
                                matched, income, capped, new_carry_a, new_carry_b, qualified)
    values (v_closing, r.id, r.a, r.b, r.ca, r.cb, m, inc, capped, na, nb,
            r.status = 'active' and r.first_b2b_at is not null);

    insert into binary_carry (consultant_id, carry_a, carry_b, updated_at) values (r.id, na, nb, now())
    on conflict (consultant_id) do update set carry_a = excluded.carry_a, carry_b = excluded.carry_b, updated_at = now();

    if inc > 0 then
      insert into earnings (consultant_id, type, status, amount, ref_closing_id, note, confirmed_at)
      values (r.id, 'binary_match', 'confirmed', inc, v_closing,
              'Team matching ' || to_char(v_week, 'DD Mon') || ' - ' || to_char(v_week + 6, 'DD Mon YYYY'), now());
      perform notify(r.id, 'Weekly earnings credited',
        'Rs ' || to_char(inc, 'FM99,99,99,990.00') || ' credited for ' || m || ' matched BV.',
        jsonb_build_object('route', '/earnings'));
    end if;

    if m > 0 then
      update consultants set lifetime_matched_bv = lifetime_matched_bv + m where id = r.id;
      perform evaluate_achievements(r.id);
    end if;

    v_count := v_count + 1;
    v_matched_total := v_matched_total + m;
    v_income_total := v_income_total + inc;
  end loop;

  update weekly_closings
     set consultants = v_count, total_matched = v_matched_total, total_income = v_income_total
   where id = v_closing;

  perform log_action('week.close', 'weekly_closings', v_closing::text,
    jsonb_build_object('week_start', v_week, 'consultants', v_count, 'income', v_income_total));

  return jsonb_build_object('closing_id', v_closing, 'week_start', v_week, 'consultants', v_count,
                            'matched', v_matched_total, 'income', v_income_total);
end $$;

-- ================================================================ achievements & EMI

create or replace function admin_decide_achievement(p_id int, p_state achievement_state, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare ca consultant_achievements%rowtype; a achievements%rowtype;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  select * into ca from consultant_achievements where id = p_id for update;
  select * into a from achievements where id = ca.achievement_id;

  update consultant_achievements set state = p_state, decided_at = now(), decided_by = auth.uid(), note = p_note
   where id = p_id;

  if p_state = 'approved' and ca.state = 'qualified' and a.reward_amount > 0 then
    insert into earnings (consultant_id, type, status, amount, ref_achievement_id, note, confirmed_at)
    values (ca.consultant_id, 'reward', 'confirmed', a.reward_amount, a.id, a.title, now());
  end if;

  if p_state in ('approved', 'delivered', 'rejected') then
    perform notify(ca.consultant_id, a.title,
      case p_state when 'rejected' then 'Your achievement request was not approved. ' || coalesce(p_note, '')
                   when 'delivered' then 'Your reward has been delivered. Congratulations!'
                   else 'Your achievement is approved. Congratulations!' end,
      jsonb_build_object('route', '/rewards'));
  end if;
  perform log_action('achievement.' || p_state, 'consultant_achievements', p_id::text, jsonb_build_object('note', p_note));
end $$;

create or replace function emi_unlocked(p_consultant uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from consultant_achievements ca join achievements a on a.id = ca.achievement_id
     where ca.consultant_id = p_consultant and a.is_car_down_payment and ca.state in ('approved', 'delivered'));
$$;

create or replace function monthly_matched_bv(p_consultant uuid, p_month date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(bm.matched), 0)
    from binary_matches bm join weekly_closings wc on wc.id = bm.closing_id
   where bm.consultant_id = p_consultant
     and wc.week_start >= date_trunc('month', p_month)::date
     and wc.week_start <  (date_trunc('month', p_month) + interval '1 month')::date;
$$;

create or replace function generate_emi_claims(p_month date default null)
returns int language plpgsql security definer set search_path = public as $$
declare
  v_month date := date_trunc('month', coalesce(p_month, (ist_today() - interval '1 month')::date))::date;
  v_max   int := setting_num('emi_max_claims', 60)::int;
  v_n     int := 0;
  r       record;
  s       emi_slabs%rowtype;
  v_bv    numeric;
begin
  if auth.uid() is not null and not is_admin() then raise exception 'Not allowed'; end if;
  for r in
    select c.id from consultants c
     where c.status = 'active' and emi_unlocked(c.id)
       and (select count(*) from emi_claims ec where ec.consultant_id = c.id and ec.status in ('pending','approved','paid')) < v_max
       and not exists (select 1 from emi_claims ec where ec.consultant_id = c.id and ec.claim_month = v_month)
  loop
    v_bv := monthly_matched_bv(r.id, v_month);
    select * into s from emi_slabs where is_active and required_bv <= v_bv order by required_bv desc limit 1;
    if found then
      insert into emi_claims (consultant_id, claim_month, slab_id, qualifying_bv, amount)
      values (r.id, v_month, s.id, v_bv, s.amount);
      perform notify(r.id, 'EMI support claim created',
        s.title || ' claim for ' || to_char(v_month, 'Mon YYYY') || ' is under review.',
        jsonb_build_object('route', '/emi'));
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end $$;

create or replace function admin_decide_emi_claim(p_id bigint, p_approve boolean, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare cl emi_claims%rowtype;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  select * into cl from emi_claims where id = p_id for update;
  if cl.status <> 'pending' then raise exception 'Claim already decided'; end if;
  update emi_claims set status = case when p_approve then 'approved' else 'rejected' end::claim_status,
         decided_by = auth.uid(), decided_at = now(), note = p_note
   where id = p_id;
  if p_approve then
    insert into earnings (consultant_id, type, status, amount, ref_claim_id, note, confirmed_at)
    values (cl.consultant_id, 'emi_support', 'confirmed', cl.amount, cl.id,
            'EMI support ' || to_char(cl.claim_month, 'Mon YYYY'), now());
  end if;
  perform notify(cl.consultant_id, 'EMI support claim ' || case when p_approve then 'approved' else 'rejected' end,
    coalesce(p_note, 'Open the app for details.'), jsonb_build_object('route', '/emi'));
  perform log_action('emi.' || case when p_approve then 'approve' else 'reject' end, 'emi_claims', p_id::text, null);
end $$;

-- ================================================================ payouts

create or replace function admin_create_payout_batch(p_title text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_batch  int;
  v_min    numeric := setting_num('min_payout', 500);
  v_tds    numeric := setting_num('tds_percent', 2);
  v_chg    numeric := setting_num('admin_charge_percent', 0);
  r        record;
  v_pid    bigint;
  g numeric; t numeric; ch numeric;
  v_n int := 0;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  insert into payout_batches (title, created_by) values (p_title, auth.uid()) returning id into v_batch;

  for r in
    select e.consultant_id, sum(e.amount) as gross
      from earnings e join consultants c on c.id = e.consultant_id
     where e.status = 'confirmed' and e.payout_id is null
       and c.status = 'active' and c.payout_verified
     group by e.consultant_id
    having sum(e.amount) >= v_min
  loop
    g := round(r.gross, 2);
    t := round(g * v_tds / 100, 2);
    ch := round(g * v_chg / 100, 2);
    insert into payouts (batch_id, consultant_id, gross, tds, admin_charge, net)
    values (v_batch, r.consultant_id, g, t, ch, g - t - ch) returning id into v_pid;
    update earnings set payout_id = v_pid
     where consultant_id = r.consultant_id and status = 'confirmed' and payout_id is null;
    v_n := v_n + 1;
  end loop;

  update payout_batches b set
    gross_total = coalesce((select sum(gross) from payouts where batch_id = v_batch), 0),
    tds_total   = coalesce((select sum(tds) from payouts where batch_id = v_batch), 0),
    charge_total = coalesce((select sum(admin_charge) from payouts where batch_id = v_batch), 0),
    net_total   = coalesce((select sum(net) from payouts where batch_id = v_batch), 0)
  where b.id = v_batch;

  perform log_action('payout.batch_create', 'payout_batches', v_batch::text, jsonb_build_object('payouts', v_n));
  return jsonb_build_object('batch_id', v_batch, 'payouts', v_n);
end $$;

create or replace function admin_approve_payout_batch(p_batch int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update payout_batches set status = 'approved', approved_at = now() where id = p_batch and status = 'draft';
  update payouts set status = 'approved' where batch_id = p_batch and status = 'draft';
  perform log_action('payout.batch_approve', 'payout_batches', p_batch::text, null);
end $$;

create or replace function admin_mark_payout(p_payout bigint, p_paid boolean, p_utr text default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare p payouts%rowtype;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  select * into p from payouts where id = p_payout for update;
  if p.status not in ('approved', 'failed') then raise exception 'Approve the batch before marking payouts'; end if;

  if p_paid then
    update payouts set status = 'paid', utr = p_utr, paid_at = now(), failure_note = null where id = p_payout;
    update earnings set status = 'paid', paid_at = now() where payout_id = p_payout;
    perform notify(p.consultant_id, 'Payout sent',
      'Rs ' || to_char(p.net, 'FM99,99,99,990.00') || ' transferred. UTR ' || coalesce(p_utr, '-'),
      jsonb_build_object('route', '/earnings'));
  else
    update payouts set status = 'failed', failure_note = p_note where id = p_payout;
    update earnings set payout_id = null where payout_id = p_payout;
  end if;

  if not exists (select 1 from payouts where batch_id = p.batch_id and status in ('draft', 'approved')) then
    update payout_batches set status = 'paid', paid_at = now() where id = p.batch_id;
  end if;
  perform log_action(case when p_paid then 'payout.paid' else 'payout.failed' end, 'payouts', p_payout::text,
                     jsonb_build_object('utr', p_utr, 'note', p_note));
end $$;

create or replace function admin_cancel_payout_batch(p_batch int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  if exists (select 1 from payouts where batch_id = p_batch and status = 'paid') then
    raise exception 'Batch already has paid transfers';
  end if;
  update earnings set payout_id = null where payout_id in (select id from payouts where batch_id = p_batch);
  update payouts set status = 'cancelled' where batch_id = p_batch;
  update payout_batches set status = 'cancelled' where id = p_batch;
  perform log_action('payout.batch_cancel', 'payout_batches', p_batch::text, null);
end $$;

-- ================================================================ consultant reads

create or replace function wallet_of(p_consultant uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'current_balance', coalesce(sum(amount) filter (where status = 'confirmed'), 0),
    'confirmed',       coalesce(sum(amount) filter (where status in ('confirmed', 'paid')), 0),
    'paid',            coalesce(sum(amount) filter (where status = 'paid'), 0),
    'reserved',        coalesce(sum(amount) filter (where status = 'reserved'), 0),
    'reversed',        coalesce(abs(sum(amount) filter (where status = 'reversed')), 0)
                     + coalesce(abs(sum(amount) filter (where type = 'adjustment' and amount < 0)), 0))
  from earnings where consultant_id = p_consultant;
$$;

create or replace function week_bv_of(p_consultant uuid, p_from date, p_to date) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'personal_b2b', coalesce(sum(bv) filter (where kind = 'personal' and plan = 'B2B'), 0),
    'personal_b2c', coalesce(sum(bv) filter (where kind = 'personal' and plan = 'B2C'), 0),
    'team_a',       coalesce(sum(bv) filter (where kind = 'team_A'), 0),
    'team_b',       coalesce(sum(bv) filter (where kind = 'team_B'), 0),
    'b2c_team',     coalesce(sum(bv) filter (where kind = 'b2c_team'), 0))
  from bv_ledger
  where consultant_id = p_consultant
    and (p_from is null or business_date >= p_from)
    and (p_to is null or business_date <= p_to);
$$;

create or replace function my_dashboard() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  c       consultants%rowtype;
  v_ws    date := week_start_of(ist_today());
  v_bv    jsonb;
  v_carry binary_carry%rowtype;
  v_pot   numeric := 0;
  v_ta    numeric; v_tb numeric;
  v_car   achievements%rowtype;
  v_next  achievements%rowtype;
begin
  select * into c from consultants where user_id = auth.uid();
  if not found then raise exception 'Not a consultant account'; end if;

  v_bv := week_bv_of(c.id, v_ws, v_ws + 6);
  select * into v_carry from binary_carry where consultant_id = c.id;
  v_ta := greatest((v_bv->>'team_a')::numeric + coalesce(v_carry.carry_a, 0), 0);
  v_tb := greatest((v_bv->>'team_b')::numeric + coalesce(v_carry.carry_b, 0), 0);
  if c.status = 'active' and c.first_b2b_at is not null then
    v_pot := round(least(v_ta, v_tb) * setting_num('binary_percent', 10) / 100, 2);
    if setting_num('binary_weekly_cap', 0) > 0 then v_pot := least(v_pot, setting_num('binary_weekly_cap', 0)); end if;
  end if;

  select * into v_car from achievements where is_car_down_payment and is_active order by required_bv limit 1;
  select * into v_next from achievements
   where is_active and required_bv > c.lifetime_matched_bv order by required_bv limit 1;

  return jsonb_build_object(
    'consultant', jsonb_build_object(
      'id', c.id, 'code', c.code, 'full_name', c.full_name, 'phone', c.phone, 'email', c.email,
      'status', c.status, 'kyc_status', c.kyc_status, 'payout_verified', c.payout_verified,
      'qualified', c.first_b2b_at is not null, 'joined_at', c.joined_at, 'avatar_url', c.avatar_url,
      'preferred_leg', c.preferred_leg, 'city', c.city, 'state', c.state,
      'sponsor', (select jsonb_build_object('name', s.full_name, 'code', s.code) from consultants s where s.id = c.sponsor_id)),
    'wallet', wallet_of(c.id) || jsonb_build_object('potential', v_pot),
    'week', v_bv || jsonb_build_object('start', v_ws, 'end', v_ws + 6, 'number', extract(week from v_ws)::int,
              'total_b2b_team', (v_bv->>'team_a')::numeric + (v_bv->>'team_b')::numeric,
              'total_b2b', (v_bv->>'team_a')::numeric + (v_bv->>'team_b')::numeric + (v_bv->>'personal_b2b')::numeric),
    'carry', jsonb_build_object('a', coalesce(v_carry.carry_a, 0), 'b', coalesce(v_carry.carry_b, 0)),
    'team', (select jsonb_build_object(
               'a', count(*) filter (where leg = 'A'), 'b', count(*) filter (where leg = 'B'), 'total', count(*))
             from tree_paths where ancestor_id = c.id)
            || jsonb_build_object('direct', (select count(*) from consultants where sponsor_id = c.id)),
    'sales', jsonb_build_object(
      'access', c.status = 'active',
      'next_plan', case when c.first_b2b_at is null then 'B2B' else 'B2B / B2C' end,
      'plans', case when c.first_b2b_at is null then '["B2B"]'::jsonb else '["B2B","B2C"]'::jsonb end,
      'first_purchase_benefit', case when c.first_b2b_at is null then setting_num('first_purchase_benefit_percent', 0) else 0 end),
    'emi', jsonb_build_object(
      'unlocked', emi_unlocked(c.id),
      'claims_used', (select count(*) from emi_claims where consultant_id = c.id and status in ('approved', 'paid')),
      'max_claims', setting_num('emi_max_claims', 60),
      'qualifying_bv', c.lifetime_matched_bv,
      'required_bv', coalesce(v_car.required_bv, 0)),
    'rewards', jsonb_build_object(
      'qualifying_bv', c.lifetime_matched_bv,
      'next_title', v_next.title, 'next_required_bv', v_next.required_bv),
    'support', coalesce(setting('support_contact'), '{}'::jsonb),
    'unread', (select count(*) from notifications where consultant_id = c.id and read_at is null)
  );
end $$;

create or replace function bv_summary(p_from date default null, p_to date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := my_consultant_id(); v jsonb; cr binary_carry%rowtype;
begin
  if v_me is null then raise exception 'Not a consultant account'; end if;
  v := week_bv_of(v_me, p_from, p_to);
  select * into cr from binary_carry where consultant_id = v_me;
  return v || jsonb_build_object(
    'total_b2b', (v->>'team_a')::numeric + (v->>'team_b')::numeric,
    'carry_a', coalesce(cr.carry_a, 0), 'carry_b', coalesce(cr.carry_b, 0),
    'team_members', (select count(*) from tree_paths where ancestor_id = v_me),
    'from', p_from, 'to', p_to);
end $$;

-- Six levels of the binary tree below p_root (default: me). Consultants can open themselves or their downline.
create or replace function team_levels(p_root uuid default null, p_from_level int default 1, p_levels int default 6)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me    uuid := my_consultant_id();
  v_root  uuid;
  v_rc    consultants%rowtype;
  v_lv    jsonb := '[]'::jsonb;
  v_rel   tree_paths%rowtype;
  i       int;
begin
  if is_admin() then
    v_root := coalesce(p_root, (select id from consultants where depth = 0 order by joined_at limit 1));
  else
    if v_me is null then raise exception 'Not a consultant account'; end if;
    v_root := coalesce(p_root, v_me);
    if v_root <> v_me and not exists (select 1 from tree_paths where ancestor_id = v_me and descendant_id = v_root) then
      raise exception 'This consultant is not in your team';
    end if;
  end if;

  select * into v_rc from consultants where id = v_root;
  select * into v_rel from tree_paths where ancestor_id = v_me and descendant_id = v_root;

  for i in p_from_level .. p_from_level + p_levels - 1 loop
    v_lv := v_lv || jsonb_build_object(
      'level', i,
      'capacity', power(2, least(i, 60))::numeric,
      'occupied', (select count(*) from tree_paths where ancestor_id = v_root and depth = i),
      'members', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', c.id, 'name', c.full_name, 'code', c.code, 'status', c.status,
                 'leg', tp.leg, 'position', tp.rel_pos) order by tp.rel_pos)
          from (select * from tree_paths where ancestor_id = v_root and depth = i order by rel_pos limit 256) tp
          join consultants c on c.id = tp.descendant_id), '[]'::jsonb));
  end loop;

  return jsonb_build_object(
    'root', jsonb_build_object(
      'id', v_rc.id, 'name', v_rc.full_name, 'code', v_rc.code, 'status', v_rc.status,
      'is_me', v_rc.id = v_me, 'leg', v_rel.leg, 'position', v_rel.rel_pos, 'level', v_rel.depth,
      'below', (select count(*) from tree_paths where ancestor_id = v_root),
      'a', (select count(*) from tree_paths where ancestor_id = v_root and leg = 'A'),
      'b', (select count(*) from tree_paths where ancestor_id = v_root and leg = 'B'),
      'sponsor', (select full_name from consultants where id = v_rc.sponsor_id)),
    'from_level', p_from_level,
    'levels', v_lv,
    'has_more', exists (select 1 from tree_paths where ancestor_id = v_root and depth >= p_from_level + p_levels));
end $$;

create or replace function my_directs() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.full_name, 'code', c.code, 'status', c.status,
           'leg', tp.leg, 'joined_at', c.joined_at, 'phone', c.phone) order by c.joined_at desc), '[]')
    from consultants c
    left join tree_paths tp on tp.ancestor_id = c.sponsor_id and tp.descendant_id = c.id
   where c.sponsor_id = my_consultant_id();
$$;

create or replace function emi_overview() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c consultants%rowtype; v_car achievements%rowtype; v_used int; v_max int := setting_num('emi_max_claims', 60);
begin
  select * into c from consultants where user_id = auth.uid();
  if not found then raise exception 'Not a consultant account'; end if;
  select * into v_car from achievements where is_car_down_payment and is_active order by required_bv limit 1;
  select count(*) into v_used from emi_claims where consultant_id = c.id and status in ('approved', 'paid');
  return jsonb_build_object(
    'unlocked', emi_unlocked(c.id),
    'milestone', v_car.title,
    'qualifying_bv', c.lifetime_matched_bv,
    'required_bv', coalesce(v_car.required_bv, 0),
    'month_bv', monthly_matched_bv(c.id, ist_today()),
    'claims_used', v_used, 'max_claims', v_max, 'remaining', greatest(v_max - v_used, 0),
    'slabs', coalesce((select jsonb_agg(jsonb_build_object('title', title, 'required_bv', required_bv, 'amount', amount)
                        order by required_bv) from emi_slabs where is_active), '[]'),
    'claims', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'month', claim_month, 'amount', amount,
                          'bv', qualifying_bv, 'status', status, 'note', note) order by claim_month desc)
                        from emi_claims where consultant_id = c.id), '[]'));
end $$;

create or replace function rewards_overview() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'qualifying_bv', c.lifetime_matched_bv,
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'title', a.title, 'description', a.description, 'required_bv', a.required_bv,
        'reward_amount', a.reward_amount, 'reward_item', a.reward_item, 'image_url', a.image_url,
        'progress', least(c.lifetime_matched_bv / nullif(a.required_bv, 0), 1),
        'state', ca.state, 'qualified_at', ca.qualified_at) order by a.sort, a.required_bv)
      from achievements a
      left join consultant_achievements ca on ca.achievement_id = a.id and ca.consultant_id = c.id
      where a.is_active), '[]'))
  from consultants c where c.user_id = auth.uid();
$$;

create or replace function my_earnings(p_limit int default 50, p_offset int default 0, p_type text default null)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(row_to_json(x)), '[]') from (
    select e.id, e.type, e.status, e.amount, e.note, e.level, e.created_at, e.confirmed_at, e.paid_at,
           o.order_no, f.full_name as from_name
      from earnings e
      left join orders o on o.id = e.ref_order_id
      left join consultants f on f.id = e.from_consultant_id
     where e.consultant_id = my_consultant_id() and (p_type is null or e.type::text = p_type)
     order by e.created_at desc limit p_limit offset p_offset) x;
$$;

-- ================================================================ consultant writes

create or replace function submit_kyc(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_me uuid := my_consultant_id();
begin
  if v_me is null then raise exception 'Not a consultant account'; end if;
  if coalesce(p->>'pan_number', '') !~ '^[A-Z]{5}[0-9]{4}[A-Z]$' then raise exception 'Enter a valid PAN'; end if;
  if coalesce(p->>'ifsc', '') !~ '^[A-Z]{4}0[A-Z0-9]{6}$' then raise exception 'Enter a valid IFSC'; end if;

  insert into kyc_details (consultant_id) values (v_me) on conflict do nothing;
  update kyc_details set
    pan_number = p->>'pan_number', aadhaar_last4 = nullif(p->>'aadhaar_last4', ''),
    account_holder = p->>'account_holder', bank_name = p->>'bank_name',
    account_number = p->>'account_number', ifsc = p->>'ifsc', upi_id = nullif(p->>'upi_id', ''),
    pan_doc_path = coalesce(p->>'pan_doc_path', pan_doc_path),
    aadhaar_doc_path = coalesce(p->>'aadhaar_doc_path', aadhaar_doc_path),
    bank_doc_path = coalesce(p->>'bank_doc_path', bank_doc_path),
    address = p->>'address', pincode = p->>'pincode',
    nominee_name = p->>'nominee_name', nominee_relation = p->>'nominee_relation',
    submitted_at = now(), rejection_note = null
  where consultant_id = v_me;

  update consultants set kyc_status = 'submitted', payout_verified = false where id = v_me;
end $$;

create or replace function update_my_profile(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  update consultants set
    email = coalesce(nullif(p->>'email', ''), email),
    city = coalesce(p->>'city', city),
    state = coalesce(p->>'state', state),
    avatar_url = coalesce(p->>'avatar_url', avatar_url),
    preferred_leg = coalesce(nullif(p->>'preferred_leg', ''), preferred_leg)
  where user_id = auth.uid();
end $$;

create or replace function register_device(p_token text, p_platform text) returns void
language plpgsql security definer set search_path = public as $$
declare v_me uuid := my_consultant_id();
begin
  if v_me is null then return; end if;
  insert into device_tokens (token, consultant_id, platform) values (p_token, v_me, p_platform)
  on conflict (token) do update set consultant_id = excluded.consultant_id, platform = excluded.platform, updated_at = now();
end $$;

create or replace function mark_notifications_read() returns void
language sql security definer set search_path = public as $$
  update notifications set read_at = now() where consultant_id = my_consultant_id() and read_at is null;
$$;

create or replace function request_account_deletion() returns void
language plpgsql security definer set search_path = public as $$
declare v_me uuid := my_consultant_id();
begin
  if v_me is null then raise exception 'Not a consultant account'; end if;
  update consultants set deletion_requested_at = now() where id = v_me;
  delete from device_tokens where consultant_id = v_me;
  perform log_action('consultant.deletion_request', 'consultants', v_me::text, null);
end $$;

-- ================================================================ admin

create or replace function admin_dashboard() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_ws date := week_start_of(ist_today()); v_month date := date_trunc('month', ist_today())::date;
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'consultants', (select jsonb_build_object(
        'total', count(*), 'active', count(*) filter (where status = 'active'),
        'pending', count(*) filter (where status = 'pending'),
        'suspended', count(*) filter (where status = 'suspended'),
        'kyc_pending', count(*) filter (where kyc_status = 'submitted'),
        'qualified', count(*) filter (where first_b2b_at is not null),
        'joined_today', count(*) filter (where (joined_at at time zone 'Asia/Kolkata')::date = ist_today()))
      from consultants),
    'orders', (select jsonb_build_object(
        'pending', count(*) filter (where status = 'pending'),
        'today_value', coalesce(sum(total) filter (where status = 'confirmed' and (confirmed_at at time zone 'Asia/Kolkata')::date = ist_today()), 0),
        'month_value', coalesce(sum(total) filter (where status = 'confirmed' and confirmed_at >= v_month), 0),
        'month_bv', coalesce(sum(total_bv) filter (where status = 'confirmed' and confirmed_at >= v_month), 0),
        'lifetime_value', coalesce(sum(total) filter (where status = 'confirmed'), 0))
      from orders),
    'week', jsonb_build_object('start', v_ws, 'end', v_ws + 6,
        'personal_bv', (select coalesce(sum(bv), 0) from bv_ledger where week_start = v_ws and kind = 'personal')),
    'liability', (select jsonb_build_object(
        'confirmed_unpaid', coalesce(sum(amount) filter (where status = 'confirmed'), 0),
        'reserved', coalesce(sum(amount) filter (where status = 'reserved'), 0),
        'paid', coalesce(sum(amount) filter (where status = 'paid'), 0))
      from earnings),
    'queues', jsonb_build_object(
        'emi_pending', (select count(*) from emi_claims where status = 'pending'),
        'achievements_pending', (select count(*) from consultant_achievements where state = 'qualified'),
        'payout_batches_open', (select count(*) from payout_batches where status in ('draft', 'approved')),
        'leads_new', (select count(*) from leads where status = 'new')),
    'last_closing', (select row_to_json(w) from weekly_closings w order by week_start desc limit 1),
    'sales_series', (select coalesce(jsonb_agg(jsonb_build_object('day', d, 'value', v, 'bv', b) order by d), '[]')
        from (select gs::date d,
                     coalesce((select sum(total) from orders where status = 'confirmed'
                               and (confirmed_at at time zone 'Asia/Kolkata')::date = gs::date), 0) v,
                     coalesce((select sum(total_bv) from orders where status = 'confirmed'
                               and (confirmed_at at time zone 'Asia/Kolkata')::date = gs::date), 0) b
                from generate_series(ist_today() - 13, ist_today(), interval '1 day') gs) s),
    'top_earners', (select coalesce(jsonb_agg(row_to_json(t)), '[]') from (
        select c.full_name, c.code, sum(e.amount) as amount
          from earnings e join consultants c on c.id = e.consultant_id
         where e.status in ('confirmed', 'paid') and e.created_at >= v_month
         group by c.id order by 3 desc limit 5) t));
end $$;

create or replace function admin_set_status(p_consultant uuid, p_status consultant_status, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  update consultants set status = p_status,
         activated_at = case when p_status = 'active' and activated_at is null then now() else activated_at end
   where id = p_consultant;
  perform notify(p_consultant, 'Account ' || p_status::text,
    coalesce(p_note, 'Your consultant account status is now ' || p_status::text || '.'), '{}');
  perform log_action('consultant.status', 'consultants', p_consultant::text,
                     jsonb_build_object('status', p_status, 'note', p_note));
end $$;

create or replace function admin_review_kyc(p_consultant uuid, p_approve boolean, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  if p_approve then
    update kyc_details set verified_at = now(), verified_by = auth.uid(), rejection_note = null where consultant_id = p_consultant;
    update consultants set kyc_status = 'verified', payout_verified = true,
           status = case when status = 'pending' and coalesce((setting('activate_on_kyc') #>> '{}')::boolean, true)
                         then 'active'::consultant_status else status end,
           activated_at = case when status = 'pending' then now() else activated_at end
     where id = p_consultant;
    perform notify(p_consultant, 'KYC verified', 'Your KYC and payout details are verified.', jsonb_build_object('route', '/profile'));
  else
    update kyc_details set rejection_note = p_note where consultant_id = p_consultant;
    update consultants set kyc_status = 'rejected', payout_verified = false where id = p_consultant;
    perform notify(p_consultant, 'KYC needs attention', coalesce(p_note, 'Please re-submit your KYC details.'),
                   jsonb_build_object('route', '/kyc'));
  end if;
  perform log_action(case when p_approve then 'kyc.approve' else 'kyc.reject' end, 'consultants', p_consultant::text,
                     jsonb_build_object('note', p_note));
end $$;

create or replace function admin_consultant_profile(p_consultant uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c consultants%rowtype; v_ws date := week_start_of(ist_today());
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  select * into c from consultants where id = p_consultant;
  return jsonb_build_object(
    'consultant', to_jsonb(c),
    'sponsor', (select jsonb_build_object('id', id, 'name', full_name, 'code', code) from consultants where id = c.sponsor_id),
    'parent',  (select jsonb_build_object('id', id, 'name', full_name, 'code', code) from consultants where id = c.parent_id),
    'kyc', (select to_jsonb(k) from kyc_details k where consultant_id = c.id),
    'wallet', wallet_of(c.id),
    'week', week_bv_of(c.id, v_ws, v_ws + 6),
    'lifetime', week_bv_of(c.id, null, null),
    'carry', (select to_jsonb(b) from binary_carry b where consultant_id = c.id),
    'team', (select jsonb_build_object('a', count(*) filter (where leg = 'A'), 'b', count(*) filter (where leg = 'B'),
                                       'total', count(*)) from tree_paths where ancestor_id = c.id),
    'directs', (select count(*) from consultants where sponsor_id = c.id),
    'orders', (select coalesce(jsonb_agg(row_to_json(o) order by o.created_at desc), '[]') from
                 (select id, order_no, plan, total, total_bv, status, created_at from orders where consultant_id = c.id
                  order by created_at desc limit 20) o),
    'earnings', (select coalesce(jsonb_agg(row_to_json(e) order by e.created_at desc), '[]') from
                 (select id, type, status, amount, note, created_at from earnings where consultant_id = c.id
                  order by created_at desc limit 30) e));
end $$;

create or replace function admin_add_adjustment(p_consultant uuid, p_amount numeric, p_note text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  insert into earnings (consultant_id, type, status, amount, note, confirmed_at)
  values (p_consultant, 'adjustment', 'confirmed', p_amount, p_note, now());
  perform log_action('earning.adjustment', 'consultants', p_consultant::text, jsonb_build_object('amount', p_amount, 'note', p_note));
end $$;

create or replace function admin_broadcast(p_title text, p_body text, p_consultant uuid default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  perform notify(p_consultant, p_title, p_body, jsonb_build_object('route', '/notifications'));
  perform log_action('notification.send', 'notifications', coalesce(p_consultant::text, 'all'), jsonb_build_object('title', p_title));
end $$;

-- ================================================================ grants
revoke execute on function place_consultant(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function post_order(uuid, uuid) from public, anon, authenticated;
revoke execute on function create_order_for(uuid, plan_type, jsonb, jsonb, text, jsonb) from public, anon, authenticated;
revoke execute on function notify(uuid, text, text, jsonb) from public, anon, authenticated;
revoke execute on function evaluate_achievements(uuid) from public, anon, authenticated;
revoke execute on function gen_consultant_code() from public, anon, authenticated;
revoke execute on function handle_new_auth_user() from public, anon, authenticated;
grant execute on function check_sponsor(text) to anon, authenticated;

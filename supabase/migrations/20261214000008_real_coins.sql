-- Real Coins: internal prepaid wallet. 1 coin = 1 rupee.
-- The company collects cash / PhonePe / UPI offline and a super admin credits coins.
-- Consultants spend coins only on Real Automation orders. Coins cannot be withdrawn as cash
-- or sent between consultants.

create table coin_ledger (
  id            bigserial primary key,
  consultant_id uuid not null references consultants(id),
  amount        numeric(12,2) not null check (amount <> 0),
  kind          text not null check (kind in ('admin_credit', 'admin_debit', 'order_payment', 'order_refund')),
  collected_via text,
  order_id      uuid references orders(id),
  note          text,
  created_by    uuid references auth.users(id),
  created_at    timestamptz not null default now()
);
create index on coin_ledger (consultant_id, created_at desc);
create unique index coin_refund_once on coin_ledger (order_id) where kind = 'order_refund';

alter table coin_ledger enable row level security;
create policy coin_own on coin_ledger for select to authenticated using (consultant_id = my_consultant_id());
create policy coin_admin on coin_ledger for select to authenticated using (is_admin());

create or replace function coin_balance(p_consultant uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from coin_ledger where consultant_id = p_consultant;
$$;

create or replace function admin_coin_entry(p_consultant uuid, p_amount numeric, p_via text default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  c   consultants%rowtype;
  bal numeric;
begin
  if not is_super_admin() then raise exception 'Only the super admin can add or remove Real Coins'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'Enter an amount'; end if;
  if abs(p_amount) > 10000000 then raise exception 'Amount is too large'; end if;
  select * into c from consultants where id = p_consultant for update;
  if not found then raise exception 'Consultant not found'; end if;
  bal := coin_balance(c.id);
  if bal + p_amount < 0 then raise exception 'Balance is only % coins', bal; end if;

  insert into coin_ledger (consultant_id, amount, kind, collected_via, note, created_by)
  values (c.id, round(p_amount, 2), case when p_amount > 0 then 'admin_credit' else 'admin_debit' end,
          nullif(trim(p_via), ''), nullif(trim(p_note), ''), auth.uid());

  perform notify(c.id,
    case when p_amount > 0 then 'Real Coins added' else 'Real Coins deducted' end,
    case when p_amount > 0
      then trim(to_char(p_amount, '99,99,99,990')) || ' Real Coins were added to your wallet' || coalesce(' (' || nullif(trim(p_via), '') || ')', '') || '.'
      else trim(to_char(-p_amount, '99,99,99,990')) || ' Real Coins were deducted from your wallet' || coalesce(': ' || nullif(trim(p_note), ''), '') || '.' end,
    jsonb_build_object('route', '/coins'));
  perform log_action('coins.' || case when p_amount > 0 then 'credit' else 'debit' end, 'consultants', c.id::text,
                     jsonb_build_object('amount', p_amount, 'via', p_via, 'note', p_note));
  return jsonb_build_object('balance', coin_balance(c.id));
end $$;

create or replace function my_coins(p_limit int default 100) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'balance', coin_balance(my_consultant_id()),
    'history', coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (
        select l.id, l.amount, l.kind, l.collected_via, l.note, l.created_at, o.order_no
          from coin_ledger l left join orders o on o.id = l.order_id
         where l.consultant_id = my_consultant_id()
         order by l.created_at desc limit p_limit) x), '[]'::jsonb));
$$;

create or replace view coin_balances with (security_invoker = true) as
  select c.id as consultant_id, c.code, c.full_name, c.phone,
         coalesce(sum(l.amount), 0) as balance,
         coalesce(sum(l.amount) filter (where l.kind = 'admin_credit'), 0) as total_added,
         coalesce(-sum(l.amount) filter (where l.kind = 'order_payment'), 0) - coalesce(sum(l.amount) filter (where l.kind = 'order_refund'), 0) as total_spent,
         max(l.created_at) as last_activity
    from consultants c join coin_ledger l on l.consultant_id = c.id
   group by c.id;

-- A returned order that was paid with coins gives the coins back.
create or replace function refund_coins_on_return() returns trigger
language plpgsql security definer set search_path = public as $$
declare paid numeric;
begin
  select -sum(amount) into paid from coin_ledger where order_id = new.id and kind = 'order_payment';
  if coalesce(paid, 0) > 0 then
    insert into coin_ledger (consultant_id, amount, kind, order_id, note, created_by)
    values (new.consultant_id, paid, 'order_refund', new.id, 'Return of ' || new.order_no, auth.uid())
    on conflict do nothing;
    perform notify(new.consultant_id, 'Real Coins refunded',
      trim(to_char(paid, '99,99,99,990')) || ' Real Coins are back in your wallet for the return of ' || new.order_no || '.',
      jsonb_build_object('route', '/coins'));
  end if;
  return new;
end $$;
create trigger orders_coin_refund after update of status on orders
  for each row when (old.status = 'confirmed' and new.status = 'returned') execute function refund_coins_on_return();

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

  -- Paid from the Real Coins wallet: debit and confirm in the same transaction.
  if p_payment->>'mode' = 'Real Coins' then
    if coin_balance(c.id) < v_order.total then
      raise exception 'Not enough Real Coins. Balance %, order total %', coin_balance(c.id), v_order.total;
    end if;
    insert into coin_ledger (consultant_id, amount, kind, order_id, note, created_by)
    values (c.id, -v_order.total, 'order_payment', v_id, 'Order ' || v_order.order_no, auth.uid());
    update orders set payment_ref = coalesce(nullif(payment_ref, ''), 'COINS-' || v_order.order_no) where id = v_id;
    perform post_order(v_id, null);
    select * into v_order from orders where id = v_id;
  elsif coalesce((setting('auto_confirm_orders') #>> '{}')::boolean, false) then
    perform post_order(v_id, null);
    select * into v_order from orders where id = v_id;
  end if;

  return jsonb_build_object('id', v_order.id, 'order_no', v_order.order_no, 'mrp_total', v_order.subtotal,
                            'discount', v_order.discount, 'total', v_order.total, 'total_bv', v_order.total_bv,
                            'status', v_order.status, 'duplicate', false);
end $$;

revoke execute on function create_order_for(uuid, plan_type, jsonb, jsonb, text, jsonb) from anon, authenticated;
revoke execute on function refund_coins_on_return() from anon, authenticated;
revoke execute on function coin_balance(uuid) from anon, authenticated;
revoke execute on function admin_coin_entry(uuid, numeric, text, text) from anon;
revoke execute on function my_coins(int) from anon;
grant select on coin_ledger, coin_balances to authenticated, service_role;
grant usage, select on sequence coin_ledger_id_seq to authenticated, service_role;

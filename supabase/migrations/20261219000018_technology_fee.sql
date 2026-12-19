-- Technology fee: the software partner's agreed share, worked out on every confirmed order
-- and a fixed monthly amount, with a statement the super admin can see and settle.

insert into settings (key, value, label) values
  ('tech_fee_enabled', 'false', 'Charge the technology fee'),
  ('tech_fee_basis', '"margin"', 'Technology fee worked out on: margin = order total minus DVE price, order = order total'),
  ('tech_fee_percent', '5', 'Technology fee %'),
  ('tech_fee_monthly', '0', 'Fixed monthly technology fee (₹)'),
  ('tech_fee_partner', '"Nikki Technologies"', 'Technology partner name'),
  ('tech_fee_partner_consultant', '""', 'Consultant ID that receives the fee when it is paid as RB Points')
on conflict (key) do nothing;

create table if not exists tech_fee_ledger (
  id            bigserial primary key,
  entry_date    date not null default (now() at time zone 'Asia/Kolkata')::date,
  kind          text not null check (kind in ('order_fee', 'reversal', 'monthly', 'payment', 'adjustment')),
  order_id      uuid references orders(id),
  month         date,
  basis_amount  numeric(14,2),
  percent       numeric(6,3),
  amount        numeric(14,2) not null,
  mode          text,
  ref           text,
  note          text,
  created_by    uuid,
  created_at    timestamptz not null default now()
);
create unique index if not exists tech_fee_order_once on tech_fee_ledger (order_id, kind) where order_id is not null;
create unique index if not exists tech_fee_month_once on tech_fee_ledger (month) where kind = 'monthly';
alter table tech_fee_ledger enable row level security;
drop policy if exists tech_fee_super_admin_read on tech_fee_ledger;
create policy tech_fee_super_admin_read on tech_fee_ledger for select to authenticated using (is_super_admin());
revoke insert, update, delete on tech_fee_ledger from anon, authenticated;

-- fee on confirm, reversed on return
create or replace function tech_fee_on_order() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_basis numeric;
  v_pct   numeric := setting_num('tech_fee_percent', 5);
begin
  if new.status = 'confirmed' and old.status is distinct from 'confirmed'
     and coalesce((setting('tech_fee_enabled') #>> '{}')::boolean, false) and v_pct > 0 then
    v_basis := case when coalesce(setting('tech_fee_basis') #>> '{}', 'margin') = 'order'
                    then new.total else greatest(new.total - dve_payable(new.id), 0) end;
    insert into tech_fee_ledger (kind, order_id, basis_amount, percent, amount, note)
    values ('order_fee', new.id, v_basis, v_pct, round(v_basis * v_pct / 100, 2), 'Order ' || new.order_no)
    on conflict do nothing;
  elsif new.status = 'returned' and old.status = 'confirmed' then
    insert into tech_fee_ledger (kind, order_id, basis_amount, percent, amount, note)
    select 'reversal', new.id, l.basis_amount, l.percent, -l.amount, 'Return of ' || new.order_no
      from tech_fee_ledger l where l.order_id = new.id and l.kind = 'order_fee'
    on conflict do nothing;
  end if;
  return new;
end $$;

drop trigger if exists orders_tech_fee on orders;
create trigger orders_tech_fee after update of status on orders
  for each row execute function tech_fee_on_order();

-- fixed monthly fee, charged once for the month before
create or replace function tech_fee_charge_month(p_month date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_month date := date_trunc('month', coalesce(p_month,
                    ((now() at time zone 'Asia/Kolkata')::date - interval '1 month')::date))::date;
  v_amt   numeric := setting_num('tech_fee_monthly', 0);
begin
  if auth.uid() is not null and not is_super_admin() then raise exception 'Not allowed'; end if;
  if not coalesce((setting('tech_fee_enabled') #>> '{}')::boolean, false) or v_amt <= 0 then
    return jsonb_build_object('charged', false);
  end if;
  insert into tech_fee_ledger (entry_date, kind, month, amount, note)
  values ((v_month + interval '1 month - 1 day')::date, 'monthly', v_month, v_amt,
          'Monthly fee for ' || to_char(v_month, 'Mon YYYY'))
  on conflict do nothing;
  return jsonb_build_object('charged', found, 'month', v_month, 'amount', v_amt);
end $$;
revoke execute on function tech_fee_charge_month(date) from public, anon;

do $$ begin perform cron.unschedule('ra-tech-fee-monthly'); exception when others then null; end $$;
select cron.schedule('ra-tech-fee-monthly', '30 19 1 * *', $q$ select public.tech_fee_charge_month(null); $q$);

-- payment to the partner (bank, UPI, cash or RB Points) or an adjustment
create or replace function tech_fee_add_entry(p_kind text, p_amount numeric, p_mode text default null,
  p_ref text default null, p_note text default null, p_date date default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_amount numeric;
  v_cons   consultants%rowtype;
begin
  if not is_super_admin() then raise exception 'Only the super admin can record this'; end if;
  if p_kind not in ('payment', 'adjustment') then raise exception 'Unknown entry'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'Enter an amount'; end if;
  if p_kind = 'payment' and p_amount < 0 then raise exception 'Enter the payment as a positive amount'; end if;
  v_amount := case when p_kind = 'payment' then -abs(p_amount) else p_amount end;

  if p_kind = 'payment' and p_mode = 'RB Points' then
    select * into v_cons from consultants
     where code = upper(trim(coalesce(setting('tech_fee_partner_consultant') #>> '{}', '')));
    if not found then
      raise exception 'Set the partner''s consultant ID in Settings to pay in RB Points';
    end if;
    insert into points_ledger (consultant_id, amount, kind, collected_via, note, created_by)
    values (v_cons.id, abs(p_amount), 'admin_credit', 'Technology fee', coalesce(nullif(trim(p_note), ''), 'Technology fee payment'), auth.uid());
    perform notify(v_cons.id, 'RB Points added', fmt_points(abs(p_amount)) || ' RB Points were added to your wallet (technology fee).',
                   jsonb_build_object('route', '/points'));
  end if;

  insert into tech_fee_ledger (entry_date, kind, amount, mode, ref, note, created_by)
  values (coalesce(p_date, (now() at time zone 'Asia/Kolkata')::date), p_kind, round(v_amount, 2),
          nullif(trim(p_mode), ''), nullif(trim(p_ref), ''), nullif(trim(p_note), ''), auth.uid());
  perform log_action('tech_fee.' || p_kind, 'tech_fee_ledger', null, jsonb_build_object('amount', v_amount, 'mode', p_mode, 'ref', p_ref));
  return jsonb_build_object('ok', true);
end $$;

create or replace function tech_fee_statement(p_from date default null, p_to date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_from date := coalesce(p_from, date_trunc('month', (now() at time zone 'Asia/Kolkata')::date)::date);
  v_to   date := coalesce(p_to, (now() at time zone 'Asia/Kolkata')::date);
begin
  if not is_super_admin() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'from', v_from, 'to', v_to,
    'partner', setting('tech_fee_partner') #>> '{}',
    'enabled', coalesce((setting('tech_fee_enabled') #>> '{}')::boolean, false),
    'basis', setting('tech_fee_basis') #>> '{}',
    'percent', setting_num('tech_fee_percent', 5),
    'monthly', setting_num('tech_fee_monthly', 0),
    'opening', (select coalesce(sum(amount), 0) from tech_fee_ledger where entry_date < v_from),
    'fees', (select coalesce(sum(amount), 0) from tech_fee_ledger where entry_date between v_from and v_to and kind in ('order_fee', 'reversal', 'monthly', 'adjustment')),
    'paid', (select coalesce(-sum(amount), 0) from tech_fee_ledger where entry_date between v_from and v_to and kind = 'payment'),
    'orders', (select count(*) from tech_fee_ledger where entry_date between v_from and v_to and kind = 'order_fee'),
    'closing', (select coalesce(sum(amount), 0) from tech_fee_ledger where entry_date <= v_to),
    'entries', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', l.id, 'date', l.entry_date, 'kind', l.kind, 'order_no', o.order_no, 'order_total', o.total,
        'basis_amount', l.basis_amount, 'percent', l.percent, 'amount', l.amount,
        'mode', l.mode, 'ref', l.ref, 'note', l.note) order by l.entry_date, l.id), '[]')
      from tech_fee_ledger l left join orders o on o.id = l.order_id
     where l.entry_date between v_from and v_to));
end $$;
revoke execute on function tech_fee_statement(date, date) from public, anon;
revoke execute on function tech_fee_add_entry(text, numeric, text, text, text, date) from public, anon;
grant execute on function tech_fee_statement(date, date), tech_fee_add_entry(text, numeric, text, text, text, date),
                          tech_fee_charge_month(date) to authenticated;

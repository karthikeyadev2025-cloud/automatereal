-- Mobile number login, quotes and leads, quick packages, tax invoices issued by DVE Automation,
-- email outbox, DVE Automation dispatch panel and the Real Automation <-> DVE account.
-- Safe to run more than once.

-- ================================================================ roles
alter type admin_role add value if not exists 'dve_admin';
alter type admin_role add value if not exists 'dve_staff';

-- DVE logins never see network, earnings or payouts: they are not "admins" for the existing policies.
create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid() and is_active and role::text not in ('dve_admin', 'dve_staff'));
$$;

create or replace function is_dve() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid() and is_active and role::text in ('dve_admin', 'dve_staff'));
$$;

create or replace function is_dve_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid() and is_active and role::text = 'dve_admin');
$$;

drop policy if exists admins_self on admins;
drop policy if exists admins_dve_read on admins;
create policy admins_self on admins for select to authenticated using (user_id = auth.uid());
create policy admins_dve_read on admins for select to authenticated using (is_dve_admin() and role::text in ('dve_admin', 'dve_staff'));

create or replace function dve_set_staff_active(p_user uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (is_super_admin() or is_dve_admin()) then raise exception 'Not allowed'; end if;
  if is_dve_admin() and not is_super_admin()
     and not exists (select 1 from admins where user_id = p_user and role::text = 'dve_staff') then
    raise exception 'You can only manage DVE staff';
  end if;
  if p_user = auth.uid() then raise exception 'You cannot change your own access'; end if;
  update admins set is_active = p_active where user_id = p_user;
  perform log_action('staff.active', 'admins', p_user::text, jsonb_build_object('active', p_active));
end $$;

-- ================================================================ mobile number = login ID
-- Consultants sign in with mobile + password. The auth account carries <mobile>@m.realautomation.in;
-- the consultant's real email, if any, stays on the consultant record.
create or replace function login_email(p_phone text) returns text language sql immutable as $$
  select right(regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g'), 10) || '@m.realautomation.in';
$$;

create or replace function handle_new_auth_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  m          jsonb := coalesce(new.raw_user_meta_data, '{}');
  v_sponsor  uuid;
  v_id       uuid;
  v_phone    text;
  v_email    text;
begin
  if coalesce(m->>'account_type', '') = 'admin' then
    return new;
  end if;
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
     where (code = upper(trim(m->>'sponsor_code')) or phone = right(regexp_replace(m->>'sponsor_code', '[^0-9]', '', 'g'), 10))
       and status in ('pending', 'active')
     limit 1;
    if v_sponsor is null then
      raise exception 'Invalid sponsor ID';
    end if;
  end if;

  v_email := nullif(lower(trim(m->>'email')), '');
  if v_email is null and new.email not like '%@m.realautomation.in' then v_email := new.email; end if;

  insert into consultants (user_id, code, full_name, phone, email, city, state, sponsor_id)
  values (new.id, gen_consultant_code(), coalesce(nullif(trim(m->>'full_name'), ''), 'Consultant'),
          v_phone, v_email, m->>'city', m->>'state', v_sponsor)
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

-- sponsor lookup accepts the consultant ID or the sponsor's mobile number
create or replace function check_sponsor(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('ok', true, 'name', full_name, 'code', code)
       from consultants
      where (code = upper(trim(p_code)) or phone = right(regexp_replace(p_code, '[^0-9]', '', 'g'), 10))
        and status in ('pending', 'active')
      limit 1),
    jsonb_build_object('ok', false));
$$;

-- move existing consultant logins to mobile number
do $$
begin
  update consultants c set email = u.email
    from auth.users u
   where u.id = c.user_id and c.email is null and u.email not like '%@m.realautomation.in';
  update auth.users u set email = login_email(c.phone)
    from consultants c
   where c.user_id = u.id and u.email is distinct from login_email(c.phone);
  if to_regclass('auth.identities') is not null then
    update auth.identities i
       set identity_data = coalesce(i.identity_data, '{}'::jsonb) || jsonb_build_object('email', login_email(c.phone), 'email_verified', true)
      from consultants c
     where c.user_id = i.user_id and i.provider = 'email';
  end if;
end $$;

-- ================================================================ settings
insert into settings (key, value, label) values
  ('dve_company', jsonb_build_object(
      'name', 'DVE AUTOMATION PVT. LTD.',
      'address', 'Hyderabad, Telangana',
      'state', 'Telangana', 'state_code', '36', 'gstin', '',
      'email', 'dveautomationpvtltd@gmail.com', 'phone', '040-29395747',
      'bank_name', 'DVE AUTOMATION PVT. LTD', 'bank_account_no', '', 'bank_ifsc', '', 'bank_branch', ''),
   'Seller on tax invoices (DVE Automation) and where quotes and invoices are emailed'),
  ('dve_settlement', '{"mode": "cost_price", "percent": 65}',
   'What Real Automation owes DVE per dispatched order: cost_price (DVE price per product, GST extra), dp_percent (percent of DP) or full_dp'),
  ('invoice_prefix', '"DVE"', 'Tax invoice number prefix'),
  ('quote_validity_days', '15', 'Days a quote stays valid'),
  ('email_copy_to_client', 'true', 'Also email quotes and invoices to the client when an email is given'),
  ('quote_terms', jsonb_build_array(
      '50% advance payment, remaining 50% after completion of work.',
      '5 years manufacturer warranty against any manufacturing defect.',
      'Remote cost will be extra.',
      'Automated curtain controller and curtains will be extra.',
      'Goods once sold will not be taken back.',
      'Quotation and total may vary after site visit and as per the electrical plan.'),
   'Terms printed on every quote')
on conflict (key) do nothing;

-- ================================================================ products: DVE price and Alexa
alter table products add column if not exists dve_cost_price numeric(12,2);
comment on column products.dve_cost_price is 'Price Real Automation pays DVE per unit, before GST';

insert into product_categories (name, sort) values ('Voice Control', 18) on conflict (name) do nothing;
insert into products (sku, name, category_id, description, image_url, mrp, gst_rate, b2b_eligible, b2c_eligible, is_active, sort)
select 'RA-43', 'Alexa Voice Speaker', c.id,
       'Smart speaker for voice control of lights, fans and curtains in a room. Works with the Real Automation touch panels.',
       '/img/products/43-alexa-voice-speaker.jpg', 5309, 18, true, true, true, 43
  from product_categories c where c.name = 'Voice Control'
on conflict (sku) do nothing;

update products p set dve_cost_price = v.cost
  from (values ('RA-01', 5719), ('RA-02', 7149), ('RA-03', 7799), ('RA-04', 7669), ('RA-05', 7734), ('RA-06', 7865),
               ('RA-07', 9489), ('RA-08', 9294), ('RA-09', 6727), ('RA-10', 6857), ('RA-11', 10919), ('RA-12', 11764),
               ('RA-13', 12414), ('RA-14', 11927), ('RA-15', 12219), ('RA-16', 14949), ('RA-17', 15456), ('RA-18', 15599),
               ('RA-19', 10984), ('RA-20', 14299), ('RA-21', 13714), ('RA-22', 16704), ('RA-23', 16509), ('RA-24', 16899),
               ('RA-25', 21709), ('RA-26', 22099), ('RA-27', 25349), ('RA-28', 22879), ('RA-29', 28898), ('RA-30', 14169),
               ('RA-31', 21059), ('RA-32', 21709), ('RA-33', 14884), ('RA-34', 18784), ('RA-35', 23659), ('RA-36', 5849),
               ('RA-37', 1039), ('RA-38', 1169), ('RA-39', 325), ('RA-40', 455)) as v(sku, cost)
 where p.sku = v.sku and p.dve_cost_price is null;

-- ================================================================ quick packages (2BHK, 3BHK, villas)
create table if not exists packages (
  key        text primary key,
  name       text not null,
  subtitle   text,
  rooms      jsonb not null default '[]',   -- [{"room": "Kitchen", "items": [{"sku": "RA-17", "qty": 1}]}]
  is_active  boolean not null default true,
  sort       int not null default 0,
  updated_at timestamptz not null default now()
);
alter table packages enable row level security;
drop policy if exists packages_read on packages;
drop policy if exists packages_write on packages;
create policy packages_read on packages for select to authenticated using (is_active or is_admin());
create policy packages_write on packages for all to authenticated using (is_super_admin()) with check (is_super_admin());
grant select on packages to authenticated;
grant insert, update, delete on packages to authenticated;

insert into packages (key, name, subtitle, sort, rooms) values
('2bhk', '2BHK', 'Apartment · 5 rooms', 1, '[
  {"room": "Living & Dining Room", "items": [{"sku": "RA-28", "qty": 1}, {"sku": "RA-15", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Pooja Room", "items": [{"sku": "RA-08", "qty": 1}]},
  {"room": "Kitchen", "items": [{"sku": "RA-17", "qty": 1}]},
  {"room": "Master Bedroom", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Children Room", "items": [{"sku": "RA-17", "qty": 1}]}]'),
('3bhk', '3BHK', 'Apartment · 7 rooms', 2, '[
  {"room": "Living & Dining Room", "items": [{"sku": "RA-28", "qty": 1}, {"sku": "RA-15", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Pooja Room", "items": [{"sku": "RA-08", "qty": 1}]},
  {"room": "Kitchen", "items": [{"sku": "RA-17", "qty": 1}]},
  {"room": "Drawing Room", "items": [{"sku": "RA-15", "qty": 1}]},
  {"room": "Master Bedroom", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Guest Bedroom", "items": [{"sku": "RA-17", "qty": 1}]},
  {"room": "Children Room", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-43", "qty": 1}]}]'),
('4bhk', '4BHK Villa', 'Villa · 10 rooms', 3, '[
  {"room": "Living Room", "items": [{"sku": "RA-28", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Dining Room", "items": [{"sku": "RA-17", "qty": 1}]},
  {"room": "Pooja Room", "items": [{"sku": "RA-08", "qty": 1}]},
  {"room": "Kitchen", "items": [{"sku": "RA-17", "qty": 1}]},
  {"room": "Drawing Room", "items": [{"sku": "RA-15", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "1st Floor Living", "items": [{"sku": "RA-28", "qty": 1}]},
  {"room": "Master Bedroom", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-08", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Children Room", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-08", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Guest Bedroom", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-08", "qty": 1}]},
  {"room": "Home Theater", "items": [{"sku": "RA-28", "qty": 1}, {"sku": "RA-43", "qty": 1}]}]'),
('5bhk', '5BHK Villa', 'Villa · 12 rooms', 4, '[
  {"room": "Living Room", "items": [{"sku": "RA-28", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Dining Room", "items": [{"sku": "RA-17", "qty": 1}]},
  {"room": "Pooja Room", "items": [{"sku": "RA-08", "qty": 1}]},
  {"room": "Kitchen", "items": [{"sku": "RA-17", "qty": 1}]},
  {"room": "Drawing Room", "items": [{"sku": "RA-15", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "1st Floor Living", "items": [{"sku": "RA-28", "qty": 1}]},
  {"room": "Master Bedroom", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-08", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Children Room", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-08", "qty": 1}, {"sku": "RA-43", "qty": 1}]},
  {"room": "Guest Bedroom", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-08", "qty": 1}]},
  {"room": "Bedroom 4", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-08", "qty": 1}]},
  {"room": "Bedroom 5", "items": [{"sku": "RA-17", "qty": 1}, {"sku": "RA-08", "qty": 1}]},
  {"room": "Home Theater", "items": [{"sku": "RA-28", "qty": 1}, {"sku": "RA-43", "qty": 1}]}]')
on conflict (key) do nothing;

-- packages with product details for the app
create or replace function list_packages() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'key', pk.key, 'name', pk.name, 'subtitle', pk.subtitle,
           'rooms', (select coalesce(jsonb_agg(jsonb_build_object('room', r->>'room', 'items',
                        (select coalesce(jsonb_agg(jsonb_build_object('product_id', p.id, 'sku', p.sku, 'name', p.name, 'qty', (i->>'qty')::int)), '[]')
                           from jsonb_array_elements(r->'items') i join products p on p.sku = i->>'sku' and p.is_active))), '[]')
                       from jsonb_array_elements(pk.rooms) r),
           'mrp_total', (select coalesce(sum(p.mrp * (i->>'qty')::int), 0)
                           from jsonb_array_elements(pk.rooms) r, jsonb_array_elements(r->'items') i
                           join products p on p.sku = i->>'sku' and p.is_active))
         order by pk.sort), '[]')
    from packages pk where pk.is_active;
$$;

-- ================================================================ orders: client, dispatch
alter table orders add column if not exists quote_id uuid;
alter table orders add column if not exists site_address text;
alter table orders add column if not exists customer_state text;
alter table orders add column if not exists dispatch_status text not null default 'pending';
alter table orders add column if not exists courier text;
alter table orders add column if not exists lr_no text;
alter table orders add column if not exists dispatched_at timestamptz;
alter table orders add column if not exists delivered_at timestamptz;
alter table orders add column if not exists dispatch_note text;
alter table orders add column if not exists dispatch_by uuid references auth.users(id);
alter table orders drop constraint if exists orders_dispatch_status_check;
alter table orders add constraint orders_dispatch_status_check
  check (dispatch_status in ('pending', 'packed', 'dispatched', 'delivered'));
create index if not exists orders_dispatch_idx on orders (dispatch_status, confirmed_at desc);

-- ================================================================ quotes and leads
create sequence if not exists quote_no_seq start 10001;

create table if not exists quotes (
  id              uuid primary key default gen_random_uuid(),
  quote_no        text not null unique default ('RAQ' || nextval('quote_no_seq')),
  consultant_id   uuid not null references consultants(id),
  plan            plan_type not null default 'B2C',
  package_key     text,
  client_name     text not null,
  client_phone    text not null,
  client_email    text,
  billing_address text,
  site_address    text,
  city            text,
  state           text,
  pincode         text,
  client_gstin    text,
  taxable_value   numeric(12,2) not null default 0,
  gst_amount      numeric(12,2) not null default 0,
  total           numeric(12,2) not null default 0,
  status          text not null default 'sent'
                  check (status in ('draft', 'sent', 'follow_up', 'won', 'lost', 'converted')),
  next_follow_up  date,
  valid_until     date,
  notes           text,
  order_id        uuid references orders(id),
  share_key       text not null unique default replace(gen_random_uuid()::text, '-', ''),
  revision        int not null default 1,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index if not exists quotes_consultant_idx on quotes (consultant_id, created_at desc);
create index if not exists quotes_status_idx on quotes (status, next_follow_up);

create table if not exists quote_items (
  id          bigserial primary key,
  quote_id    uuid not null references quotes(id) on delete cascade,
  room        text,
  product_id  int not null references products(id),
  name        text not null,
  sku         text not null,
  qty         int not null check (qty > 0),
  unit_price  numeric(12,2) not null,
  gst_rate    numeric(5,2) not null,
  line_total  numeric(12,2) not null,
  sort        int not null default 0
);
create index if not exists quote_items_quote_idx on quote_items (quote_id);

create table if not exists quote_followups (
  id             bigserial primary key,
  quote_id       uuid not null references quotes(id) on delete cascade,
  status         text,
  note           text,
  next_follow_up date,
  created_by     uuid references auth.users(id),
  created_at     timestamptz not null default now()
);
create index if not exists quote_followups_quote_idx on quote_followups (quote_id, created_at desc);

alter table quotes enable row level security;
alter table quote_items enable row level security;
alter table quote_followups enable row level security;
drop policy if exists quotes_read on quotes;
drop policy if exists quote_items_read on quote_items;
drop policy if exists quote_followups_read on quote_followups;
create policy quotes_read on quotes for select to authenticated using (consultant_id = my_consultant_id() or is_admin());
create policy quote_items_read on quote_items for select to authenticated
  using (exists (select 1 from quotes q where q.id = quote_id and (q.consultant_id = my_consultant_id() or is_admin())));
create policy quote_followups_read on quote_followups for select to authenticated
  using (exists (select 1 from quotes q where q.id = quote_id and (q.consultant_id = my_consultant_id() or is_admin())));
grant select on quotes, quote_items, quote_followups to authenticated;

-- ================================================================ email outbox (sent by the send-email edge function via Resend)
create table if not exists email_outbox (
  id          bigserial primary key,
  kind        text not null check (kind in ('quote', 'invoice')),
  ref_id      uuid not null,
  recipients  text[] not null,
  subject     text not null,
  status      text not null default 'queued' check (status in ('queued', 'sent', 'failed')),
  error       text,
  attempts    int not null default 0,
  created_at  timestamptz not null default now(),
  sent_at     timestamptz
);
create index if not exists email_outbox_status_idx on email_outbox (status, created_at);
alter table email_outbox enable row level security;
drop policy if exists email_outbox_read on email_outbox;
create policy email_outbox_read on email_outbox for select to authenticated using (is_admin());
grant select on email_outbox to authenticated;

create or replace function queue_email(p_kind text, p_ref uuid, p_subject text, p_client_email text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_to text[] := array[]::text[];
  v_dve text := nullif(trim(setting('dve_company')->>'email'), '');
begin
  if v_dve is not null then v_to := v_to || lower(v_dve); end if;
  if coalesce((setting('email_copy_to_client') #>> '{}')::boolean, false)
     and nullif(trim(p_client_email), '') is not null and position('@' in p_client_email) > 1 then
    v_to := v_to || lower(trim(p_client_email));
  end if;
  if cardinality(v_to) > 0 then
    insert into email_outbox (kind, ref_id, recipients, subject) values (p_kind, p_ref, v_to, p_subject);
  end if;
end $$;

-- ================================================================ quote RPCs
create or replace function save_quote(
  p_id uuid, p_plan plan_type, p_items jsonb, p_client jsonb, p_package text default null, p_notes text default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  c        consultants%rowtype;
  q        quotes%rowtype;
  v_id     uuid;
  it       jsonb;
  p        products%rowtype;
  v_price  numeric;
  v_need   jsonb := '{}';   -- product_id -> qty still to place
  v_left   int;
  v_take   int;
  r        jsonb;
  ri       jsonb;
  v_sort   int := 0;
  v_pid    int;
begin
  select * into c from consultants where id = my_consultant_id();
  if not found then raise exception 'Only consultants can create quotes'; end if;
  if coalesce(trim(p_client->>'name'), '') = '' then raise exception 'Enter the client name'; end if;
  if length(regexp_replace(coalesce(p_client->>'phone', ''), '[^0-9]', '', 'g')) < 10 then raise exception 'Enter the client mobile number'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Add at least one product'; end if;

  if p_id is not null then
    select * into q from quotes where id = p_id and consultant_id = c.id for update;
    if not found then raise exception 'Quote not found'; end if;
    if q.status = 'converted' then raise exception 'This quote is already an order'; end if;
    update quotes set plan = p_plan, package_key = p_package,
        client_name = trim(p_client->>'name'), client_phone = right(regexp_replace(p_client->>'phone', '[^0-9]', '', 'g'), 10),
        client_email = nullif(trim(p_client->>'email'), ''), billing_address = nullif(trim(p_client->>'billing_address'), ''),
        site_address = nullif(trim(p_client->>'site_address'), ''), city = nullif(trim(p_client->>'city'), ''),
        state = nullif(trim(p_client->>'state'), ''), pincode = nullif(trim(p_client->>'pincode'), ''),
        client_gstin = nullif(upper(trim(p_client->>'gstin')), ''), notes = nullif(trim(p_notes), ''),
        revision = revision + 1, updated_at = now(),
        valid_until = current_date + setting_num('quote_validity_days', 15)::int
     where id = p_id;
    delete from quote_items where quote_id = p_id;
    v_id := p_id;
  else
    insert into quotes (consultant_id, plan, package_key, client_name, client_phone, client_email, billing_address,
                        site_address, city, state, pincode, client_gstin, notes, valid_until, next_follow_up)
    values (c.id, p_plan, p_package, trim(p_client->>'name'), right(regexp_replace(p_client->>'phone', '[^0-9]', '', 'g'), 10),
            nullif(trim(p_client->>'email'), ''), nullif(trim(p_client->>'billing_address'), ''),
            nullif(trim(p_client->>'site_address'), ''), nullif(trim(p_client->>'city'), ''), nullif(trim(p_client->>'state'), ''),
            nullif(trim(p_client->>'pincode'), ''), nullif(upper(trim(p_client->>'gstin')), ''), nullif(trim(p_notes), ''),
            current_date + setting_num('quote_validity_days', 15)::int, current_date + 2)
    returning id into v_id;
  end if;

  -- what to place
  for it in select * from jsonb_array_elements(p_items) loop
    if coalesce((it->>'qty')::int, 0) > 0 then
      v_need := jsonb_set(v_need, array[it->>'product_id'], to_jsonb(coalesce((v_need->>(it->>'product_id'))::int, 0) + (it->>'qty')::int));
    end if;
  end loop;

  -- room-wise lines from the package first, the rest as additional items
  if p_package is not null then
    for r in select value from jsonb_array_elements((select rooms from packages where key = p_package)) loop
      for ri in select value from jsonb_array_elements(r->'items') loop
        select id into v_pid from products where sku = ri->>'sku';
        v_left := coalesce((v_need->>v_pid::text)::int, 0);
        v_take := least(v_left, (ri->>'qty')::int);
        if v_take > 0 then
          select * into p from products where id = v_pid;
          v_price := case when p_plan = 'B2B' then product_dp(p) else p.mrp end;
          v_sort := v_sort + 1;
          insert into quote_items (quote_id, room, product_id, name, sku, qty, unit_price, gst_rate, line_total, sort)
          values (v_id, r->>'room', p.id, p.name, p.sku, v_take, v_price, p.gst_rate, v_price * v_take, v_sort);
          v_need := jsonb_set(v_need, array[v_pid::text], to_jsonb(v_left - v_take));
        end if;
      end loop;
    end loop;
  end if;

  for v_pid, v_left in select key::int, value::text::int from jsonb_each(v_need) loop
    if v_left > 0 then
      select * into p from products where id = v_pid and is_active;
      if not found then raise exception 'Product % is not available', v_pid; end if;
      if (p_plan = 'B2B' and not p.b2b_eligible) or (p_plan = 'B2C' and not p.b2c_eligible) then
        raise exception '% is not available for the % plan', p.name, p_plan;
      end if;
      v_price := case when p_plan = 'B2B' then product_dp(p) else p.mrp end;
      v_sort := v_sort + 1;
      insert into quote_items (quote_id, room, product_id, name, sku, qty, unit_price, gst_rate, line_total, sort)
      values (v_id, case when p_package is not null then 'Additional items' end, p.id, p.name, p.sku, v_left, v_price, p.gst_rate, v_price * v_left, 1000 + v_sort);
    end if;
  end loop;

  update quotes set
      total = (select coalesce(sum(line_total), 0) from quote_items where quote_id = v_id),
      taxable_value = (select coalesce(sum(round(line_total / (1 + gst_rate / 100), 2)), 0) from quote_items where quote_id = v_id)
   where id = v_id;
  update quotes set gst_amount = total - taxable_value where id = v_id;
  select * into q from quotes where id = v_id;

  insert into quote_followups (quote_id, status, note, created_by)
  values (v_id, q.status, case when p_id is null then 'Quote created' else 'Quote revised (rev ' || q.revision || ')' end, auth.uid());

  perform queue_email('quote', v_id,
    case when q.revision > 1 then 'Revised quote ' else 'New quote ' end || q.quote_no || ' · ' || q.client_name || ' · ' || c.full_name,
    q.client_email);

  return jsonb_build_object('id', q.id, 'quote_no', q.quote_no, 'total', q.total, 'share_key', q.share_key);
end $$;

create or replace function quote_json(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select to_jsonb(q) - 'consultant_id'
         || jsonb_build_object(
              'consultant', jsonb_build_object('id', c.id, 'name', c.full_name, 'code', c.code, 'phone', c.phone),
              'items', (select coalesce(jsonb_agg(to_jsonb(i) order by i.sort, i.id), '[]') from quote_items i where i.quote_id = q.id),
              'followups', (select coalesce(jsonb_agg(to_jsonb(f) order by f.created_at desc), '[]') from quote_followups f where f.quote_id = q.id),
              'order', (select jsonb_build_object('id', o.id, 'order_no', o.order_no, 'status', o.status, 'dispatch_status', o.dispatch_status,
                                                  'lr_no', o.lr_no, 'courier', o.courier)
                          from orders o where o.id = q.order_id),
              'terms', setting('quote_terms'))
    from quotes q join consultants c on c.id = q.consultant_id
   where q.id = p_id;
$$;

create or replace function quote_detail(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from quotes where id = p_id and (consultant_id = my_consultant_id() or is_admin())) then
    raise exception 'Quote not found';
  end if;
  return quote_json(p_id);
end $$;

create or replace function my_quotes(p_status text default null, p_search text default null, p_limit int default 200)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by x.updated_at desc), '[]') from (
    select q.id, q.quote_no, q.client_name, q.client_phone, q.city, q.total, q.status, q.next_follow_up,
           q.package_key, q.created_at, q.updated_at, q.share_key,
           (select count(*) from quote_items i where i.quote_id = q.id) as lines
      from quotes q
     where q.consultant_id = my_consultant_id()
       and (p_status is null or q.status = p_status
            or (p_status = 'due' and q.next_follow_up <= current_date and q.status in ('sent', 'follow_up')))
       and (p_search is null or q.client_name ilike '%' || p_search || '%' or q.client_phone like '%' || p_search || '%'
            or q.quote_no ilike '%' || p_search || '%')
     order by q.updated_at desc limit p_limit) x;
$$;

create or replace function add_quote_followup(p_id uuid, p_status text, p_note text, p_next date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare q quotes%rowtype;
begin
  select * into q from quotes where id = p_id and (consultant_id = my_consultant_id() or is_admin()) for update;
  if not found then raise exception 'Quote not found'; end if;
  if q.status = 'converted' and p_status is distinct from 'converted' then raise exception 'This quote is already an order'; end if;
  if p_status is not null and p_status not in ('sent', 'follow_up', 'won', 'lost') then raise exception 'Unknown status'; end if;
  update quotes set status = coalesce(p_status, status), next_follow_up = p_next, updated_at = now() where id = p_id;
  insert into quote_followups (quote_id, status, note, next_follow_up, created_by)
  values (p_id, coalesce(p_status, q.status), nullif(trim(p_note), ''), p_next, auth.uid());
  return quote_json(p_id);
end $$;

-- turn an accepted quote into an order (pay with RB Points for instant confirmation)
create or replace function convert_quote(p_id uuid, p_payment jsonb, p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  q    quotes%rowtype;
  res  jsonb;
  v_items jsonb;
begin
  select * into q from quotes where id = p_id and consultant_id = my_consultant_id() for update;
  if not found then raise exception 'Quote not found'; end if;
  if q.order_id is not null then
    return jsonb_build_object('duplicate', true) || (select to_jsonb(o) from orders o where o.id = q.order_id);
  end if;
  select jsonb_agg(jsonb_build_object('product_id', product_id, 'qty', qty)) into v_items
    from (select product_id, sum(qty) as qty from quote_items where quote_id = q.id group by product_id) s;

  res := create_order(q.plan, v_items,
    jsonb_build_object('name', q.client_name, 'phone', q.client_phone, 'email', q.client_email,
                       'address', concat_ws(', ', q.billing_address, q.city, q.state, q.pincode),
                       'gstin', q.client_gstin, 'notes', 'From quote ' || q.quote_no),
    p_idempotency_key, p_payment);

  update orders set quote_id = q.id, site_address = coalesce(q.site_address, q.billing_address), customer_state = q.state
   where id = (res->>'id')::uuid;
  update quotes set status = 'converted', order_id = (res->>'id')::uuid, updated_at = now() where id = q.id;
  insert into quote_followups (quote_id, status, note, created_by)
  values (q.id, 'converted', 'Order ' || (res->>'order_no') || ' placed', auth.uid());

  -- the invoice is issued when the order is confirmed (straight away when paid with RB Points);
  -- carry the site address and place of supply from the quote onto it
  update invoices i set
      buyer = i.buyer || jsonb_build_object('site_address', coalesce(q.site_address, q.billing_address), 'state', q.state),
      cgst = case when intra then round((i.total - i.taxable_value) / 2, 2) else 0 end,
      sgst = case when intra then (i.total - i.taxable_value) - round((i.total - i.taxable_value) / 2, 2) else 0 end,
      igst = case when intra then 0 else i.total - i.taxable_value end
    from (select q.state is null or lower(trim(q.state)) = lower(coalesce(setting('dve_company')->>'state', 'Telangana')) as intra) t
   where i.order_id = (res->>'id')::uuid;
  return res;
end $$;

-- ================================================================ tax invoices (seller: DVE Automation)
create table if not exists invoice_counters (fy text primary key, last_no int not null default 0);

create table if not exists invoices (
  id            uuid primary key default gen_random_uuid(),
  invoice_no    text not null unique,
  order_id      uuid not null unique references orders(id),
  fy            text not null,
  invoice_date  date not null default current_date,
  seller        jsonb not null,
  buyer         jsonb not null,
  items         jsonb not null,
  taxable_value numeric(12,2) not null,
  cgst          numeric(12,2) not null default 0,
  sgst          numeric(12,2) not null default 0,
  igst          numeric(12,2) not null default 0,
  total         numeric(12,2) not null,
  share_key     text not null unique default replace(gen_random_uuid()::text, '-', ''),
  cancelled     boolean not null default false,
  cancel_reason text,
  created_at    timestamptz not null default now()
);
alter table invoices enable row level security;
drop policy if exists invoices_read on invoices;
create policy invoices_read on invoices for select to authenticated
  using (is_admin() or is_dve() or exists (select 1 from orders o where o.id = order_id and o.consultant_id = my_consultant_id()));
grant select on invoices to authenticated;

create or replace function issue_invoice(p_order uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  o       orders%rowtype;
  v_id    uuid;
  v_fy    text;
  v_no    int;
  v_sell  jsonb := setting('dve_company');
  v_items jsonb;
  v_tax   numeric;
  v_gst   numeric;
  v_intra boolean;
  m       int := extract(month from (now() at time zone 'Asia/Kolkata'));
  y       int := extract(year from (now() at time zone 'Asia/Kolkata'));
begin
  select * into o from orders where id = p_order;
  if not found or o.status <> 'confirmed' then return null; end if;
  select id into v_id from invoices where order_id = p_order;
  if v_id is not null then return v_id; end if;

  v_fy := case when m >= 4 then right(y::text, 2) || '-' || right((y + 1)::text, 2)
               else right((y - 1)::text, 2) || '-' || right(y::text, 2) end;
  insert into invoice_counters (fy, last_no) values (v_fy, 1)
  on conflict (fy) do update set last_no = invoice_counters.last_no + 1
  returning last_no into v_no;

  select jsonb_agg(jsonb_build_object('name', oi.name, 'sku', oi.sku, 'qty', oi.qty, 'unit_price', oi.unit_price,
           'gst_rate', p.gst_rate, 'taxable', round(oi.line_total / (1 + p.gst_rate / 100), 2), 'line_total', oi.line_total) order by oi.id)
    into v_items
    from order_items oi join products p on p.id = oi.product_id where oi.order_id = p_order;
  select sum(round(oi.line_total / (1 + p.gst_rate / 100), 2)) into v_tax
    from order_items oi join products p on p.id = oi.product_id where oi.order_id = p_order;
  v_gst := o.total - v_tax;
  v_intra := o.customer_state is null or lower(trim(o.customer_state)) = lower(coalesce(v_sell->>'state', 'Telangana'));

  insert into invoices (invoice_no, order_id, fy, seller, buyer, items, taxable_value, cgst, sgst, igst, total)
  values (coalesce(setting('invoice_prefix') #>> '{}', 'DVE') || '/' || v_fy || '/' || lpad(v_no::text, 5, '0'),
          p_order, v_fy, v_sell,
          jsonb_build_object('name', o.customer_name, 'phone', o.customer_phone, 'email', o.customer_email,
                             'address', o.customer_address, 'site_address', o.site_address, 'state', o.customer_state,
                             'gstin', o.customer_gstin),
          v_items, v_tax,
          case when v_intra then round(v_gst / 2, 2) else 0 end,
          case when v_intra then v_gst - round(v_gst / 2, 2) else 0 end,
          case when v_intra then 0 else v_gst end,
          o.total)
  returning id into v_id;

  perform queue_email('invoice', v_id,
    'Tax invoice ' || coalesce(setting('invoice_prefix') #>> '{}', 'DVE') || '/' || v_fy || '/' || lpad(v_no::text, 5, '0')
      || ' · ' || o.customer_name || ' · order ' || o.order_no,
    o.customer_email);
  return v_id;
end $$;

create or replace function invoice_on_confirm() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'confirmed' and old.status is distinct from 'confirmed' then
    perform issue_invoice(new.id);
  elsif new.status = 'returned' and old.status = 'confirmed' then
    update invoices set cancelled = true, cancel_reason = coalesce(new.cancel_reason, 'Order returned') where order_id = new.id;
    -- undo what Real Automation owed DVE for a dispatched order
    insert into dve_ledger (order_id, kind, amount, note)
    select new.id, 'reversal', -amount, 'Return of ' || new.order_no from dve_ledger where order_id = new.id and kind = 'order'
    on conflict do nothing;
  end if;
  return new;
end $$;

-- ================================================================ Real Automation <-> DVE account
create table if not exists dve_ledger (
  id          bigserial primary key,
  order_id    uuid references orders(id),
  kind        text not null check (kind in ('order', 'payment', 'adjustment', 'reversal')),
  amount      numeric(14,2) not null,   -- + Real Automation owes DVE more, - paid or reduced
  ref         text,
  note        text,
  entry_date  date not null default current_date,
  created_by  uuid references auth.users(id),
  created_at  timestamptz not null default now()
);
create unique index if not exists dve_ledger_order_once on dve_ledger (order_id) where kind = 'order';
create unique index if not exists dve_ledger_reversal_once on dve_ledger (order_id) where kind = 'reversal';
alter table dve_ledger enable row level security;
drop policy if exists dve_ledger_read on dve_ledger;
create policy dve_ledger_read on dve_ledger for select to authenticated using (is_admin() or is_dve_admin());
grant select on dve_ledger to authenticated;

drop trigger if exists orders_invoice on orders;
create trigger orders_invoice after update of status on orders for each row execute function invoice_on_confirm();

-- amount owed to DVE for one order, by the settlement mode in settings
create or replace function dve_payable(p_order uuid) returns numeric
language sql stable security definer set search_path = public as $$
  with s as (
    select coalesce(setting('dve_settlement')->>'mode', 'cost_price') as mode,
           coalesce((setting('dve_settlement')->>'percent')::numeric, 65) as pct
  )
  select round(coalesce(sum(
    case s.mode
      when 'full_dp'    then product_dp(p) * oi.qty
      when 'dp_percent' then product_dp(p) * s.pct / 100 * oi.qty
      else coalesce(p.dve_cost_price * (1 + p.gst_rate / 100), product_dp(p) * s.pct / 100) * oi.qty
    end), 0), 2)
    from order_items oi join products p on p.id = oi.product_id, s
   where oi.order_id = p_order;
$$;

create or replace function dve_orders(p_status text default null, p_search text default null, p_limit int default 200)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not (is_dve() or is_admin()) then raise exception 'Not allowed'; end if;
  return (select coalesce(jsonb_agg(x order by x.confirmed_at desc nulls last), '[]') from (
    select o.id, o.order_no, o.plan, o.total, o.confirmed_at, o.created_at, o.dispatch_status, o.courier, o.lr_no,
           o.dispatched_at, o.delivered_at, o.dispatch_note, o.customer_name, o.customer_phone, o.customer_email,
           o.customer_address, o.site_address, o.customer_state,
           jsonb_build_object('name', c.full_name, 'code', c.code, 'phone', c.phone) as consultant,
           (select jsonb_agg(jsonb_build_object('name', oi.name, 'sku', oi.sku, 'qty', oi.qty) order by oi.id) from order_items oi where oi.order_id = o.id) as items,
           (select jsonb_build_object('invoice_no', i.invoice_no, 'share_key', i.share_key, 'cancelled', i.cancelled) from invoices i where i.order_id = o.id) as invoice,
           (select amount from dve_ledger l where l.order_id = o.id and l.kind = 'order') as payable
      from orders o join consultants c on c.id = o.consultant_id
     where o.status = 'confirmed'
       and (p_status is null or o.dispatch_status = p_status)
       and (p_search is null or o.order_no ilike '%' || p_search || '%' or o.customer_name ilike '%' || p_search || '%'
            or o.customer_phone like '%' || p_search || '%' or o.lr_no ilike '%' || p_search || '%')
     order by o.confirmed_at desc nulls last limit p_limit) x);
end $$;

create or replace function dve_update_dispatch(p_order uuid, p_status text, p_courier text default null, p_lr text default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  o orders%rowtype;
begin
  if not (is_dve() or is_admin()) then raise exception 'Not allowed'; end if;
  if p_status not in ('pending', 'packed', 'dispatched', 'delivered') then raise exception 'Unknown status'; end if;
  select * into o from orders where id = p_order for update;
  if not found or o.status <> 'confirmed' then raise exception 'Only confirmed orders can be dispatched'; end if;
  if p_status in ('dispatched', 'delivered') and coalesce(nullif(trim(p_lr), ''), o.lr_no) is null then
    raise exception 'Enter the LR number';
  end if;

  update orders set
      dispatch_status = p_status,
      courier = coalesce(nullif(trim(p_courier), ''), courier),
      lr_no = coalesce(nullif(trim(p_lr), ''), lr_no),
      dispatch_note = coalesce(nullif(trim(p_note), ''), dispatch_note),
      dispatched_at = case when p_status in ('dispatched', 'delivered') then coalesce(dispatched_at, now()) else dispatched_at end,
      delivered_at = case when p_status = 'delivered' then coalesce(delivered_at, now()) else delivered_at end,
      dispatch_by = auth.uid()
   where id = p_order
  returning * into o;

  if p_status in ('dispatched', 'delivered') then
    insert into dve_ledger (order_id, kind, amount, note, created_by)
    values (o.id, 'order', dve_payable(o.id), 'Order ' || o.order_no || ' · ' || o.customer_name, auth.uid())
    on conflict do nothing;
  end if;

  if p_status = 'dispatched' then
    perform notify(o.consultant_id, 'Order dispatched',
      'Order ' || o.order_no || ' for ' || o.customer_name || ' is dispatched' || coalesce(' by ' || o.courier, '')
        || '. LR number: ' || o.lr_no, jsonb_build_object('route', '/orders'));
  elsif p_status = 'delivered' then
    perform notify(o.consultant_id, 'Order delivered',
      'Order ' || o.order_no || ' for ' || o.customer_name || ' is delivered.', jsonb_build_object('route', '/orders'));
  end if;
  perform log_action('dispatch.' || p_status, 'orders', o.id::text, jsonb_build_object('lr_no', o.lr_no, 'courier', o.courier));
  return to_jsonb(o);
end $$;

create or replace function dve_add_entry(p_kind text, p_amount numeric, p_ref text, p_note text, p_date date default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_super_admin() then raise exception 'Only the super admin can record payments to DVE'; end if;
  if p_kind not in ('payment', 'adjustment') then raise exception 'Unknown entry type'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'Enter an amount'; end if;
  insert into dve_ledger (kind, amount, ref, note, entry_date, created_by)
  values (p_kind, case when p_kind = 'payment' then -abs(p_amount) else p_amount end,
          nullif(trim(p_ref), ''), nullif(trim(p_note), ''), coalesce(p_date, current_date), auth.uid());
  perform log_action('dve.' || p_kind, 'dve_ledger', null, jsonb_build_object('amount', p_amount, 'ref', p_ref));
end $$;

create or replace function dve_statement(p_from date default null, p_to date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_from date := coalesce(p_from, date '2000-01-01');
  v_to   date := coalesce(p_to, current_date);
begin
  if not (is_admin() or is_dve_admin()) then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'from', p_from, 'to', v_to,
    'opening', (select coalesce(sum(amount), 0) from dve_ledger where entry_date < v_from),
    'closing', (select coalesce(sum(amount), 0) from dve_ledger where entry_date <= v_to),
    'orders',  (select coalesce(sum(amount), 0) from dve_ledger where entry_date between v_from and v_to and kind in ('order', 'reversal')),
    'paid',    (select coalesce(-sum(amount), 0) from dve_ledger where entry_date between v_from and v_to and kind = 'payment'),
    'settlement', setting('dve_settlement'),
    'entries', (select coalesce(jsonb_agg(jsonb_build_object(
                  'id', l.id, 'date', l.entry_date, 'kind', l.kind, 'amount', l.amount, 'ref', l.ref, 'note', l.note,
                  'order_no', o.order_no, 'lr_no', o.lr_no) order by l.entry_date, l.id), '[]')
                  from dve_ledger l left join orders o on o.id = l.order_id
                 where l.entry_date between v_from and v_to));
end $$;

-- ================================================================ public documents (link shared on WhatsApp)
create or replace function public_document(p_key text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_id uuid;
begin
  if p_key is null or length(p_key) < 20 then return null; end if;
  select id into v_id from quotes where share_key = p_key;
  if v_id is not null then
    return jsonb_build_object('type', 'quote') || (quote_json(v_id) - 'followups' - 'notes' - 'order');
  end if;
  return (select jsonb_build_object('type', 'invoice') || (to_jsonb(i) - 'id')
                 || jsonb_build_object('order_no', o.order_no, 'payment_mode', o.payment_mode,
                                       'consultant', jsonb_build_object('name', c.full_name, 'phone', c.phone))
            from invoices i join orders o on o.id = i.order_id join consultants c on c.id = o.consultant_id
           where i.share_key = p_key);
end $$;

-- documents for the email sender (service role only)
create or replace function email_document(p_kind text, p_ref uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case p_kind
    when 'quote' then jsonb_build_object('type', 'quote') || quote_json(p_ref)
    else (select jsonb_build_object('type', 'invoice') || to_jsonb(i) || jsonb_build_object('order_no', o.order_no,
                   'consultant', jsonb_build_object('name', c.full_name, 'phone', c.phone, 'code', c.code))
            from invoices i join orders o on o.id = i.order_id join consultants c on c.id = o.consultant_id where i.id = p_ref)
  end;
$$;

-- ================================================================ order list for the consultant app
create or replace function my_orders(p_limit int default 100) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select o.id, o.order_no, o.plan, o.status, o.total, o.total_bv, o.customer_name, o.customer_phone, o.payment_mode,
           o.created_at, o.confirmed_at, o.dispatch_status, o.courier, o.lr_no, o.dispatched_at, o.delivered_at,
           (select q.quote_no from quotes q where q.id = o.quote_id) as quote_no,
           (select jsonb_build_object('invoice_no', i.invoice_no, 'share_key', i.share_key, 'cancelled', i.cancelled)
              from invoices i where i.order_id = o.id) as invoice,
           (select jsonb_agg(jsonb_build_object('name', oi.name, 'qty', oi.qty, 'line_total', oi.line_total) order by oi.id)
              from order_items oi where oi.order_id = o.id) as items
      from orders o where o.consultant_id = my_consultant_id()
     order by o.created_at desc limit p_limit) x;
$$;

-- admin: all quotes with filters
create or replace function admin_quotes(p_status text default null, p_search text default null, p_consultant uuid default null,
                                        p_from date default null, p_to date default null, p_limit int default 300)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return (select coalesce(jsonb_agg(x order by x.updated_at desc), '[]') from (
    select q.id, q.quote_no, q.client_name, q.client_phone, q.city, q.total, q.status, q.next_follow_up, q.package_key,
           q.created_at, q.updated_at, q.share_key, q.revision,
           jsonb_build_object('id', c.id, 'name', c.full_name, 'code', c.code, 'phone', c.phone) as consultant,
           (select o.order_no from orders o where o.id = q.order_id) as order_no
      from quotes q join consultants c on c.id = q.consultant_id
     where (p_status is null or q.status = p_status
            or (p_status = 'due' and q.next_follow_up <= current_date and q.status in ('sent', 'follow_up')))
       and (p_consultant is null or q.consultant_id = p_consultant)
       and (p_from is null or q.created_at >= p_from) and (p_to is null or q.created_at < p_to + 1)
       and (p_search is null or q.client_name ilike '%' || p_search || '%' or q.client_phone like '%' || p_search || '%'
            or q.quote_no ilike '%' || p_search || '%' or c.full_name ilike '%' || p_search || '%'
            or c.phone like '%' || p_search || '%' or c.code ilike '%' || p_search || '%')
     order by q.updated_at desc limit p_limit) x);
end $$;

-- ================================================================ grants
revoke execute on function public_document(text) from public;
grant execute on function public_document(text) to anon, authenticated;
revoke execute on function email_document(text, uuid) from public, anon, authenticated;
revoke execute on function issue_invoice(uuid) from public, anon, authenticated;
revoke execute on function queue_email(text, uuid, text, text) from public, anon, authenticated;
revoke execute on function invoice_on_confirm() from public, anon, authenticated;
revoke execute on function quote_json(uuid) from public, anon, authenticated;
revoke execute on function dve_payable(uuid) from public, anon, authenticated;
revoke execute on function save_quote(uuid, plan_type, jsonb, jsonb, text, text) from anon;
revoke execute on function quote_detail(uuid) from anon;
revoke execute on function my_quotes(text, text, int) from anon;
revoke execute on function add_quote_followup(uuid, text, text, date) from anon;
revoke execute on function convert_quote(uuid, jsonb, text) from anon;
revoke execute on function list_packages() from anon;
revoke execute on function my_orders(int) from anon;
revoke execute on function dve_orders(text, text, int) from anon;
revoke execute on function dve_update_dispatch(uuid, text, text, text, text) from anon;
revoke execute on function dve_add_entry(text, numeric, text, text, date) from anon;
revoke execute on function dve_statement(date, date) from anon;
revoke execute on function admin_quotes(text, text, uuid, date, date, int) from anon;
revoke execute on function dve_set_staff_active(uuid, boolean) from anon;
grant usage, select on sequence quote_no_seq to authenticated, service_role;
grant usage, select on all sequences in schema public to service_role;

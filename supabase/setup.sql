-- Real Automation: complete database setup (paste in Supabase > SQL Editor > New query > Run)

-- ===== migrations/20261203000001_schema.sql
-- Real Automation : core schema
-- Binary network (Team A / Team B), BV ledger, weekly matching, earnings, payouts, EMI benefits.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- enums
create type admin_role       as enum ('super_admin', 'admin', 'finance', 'support');
create type consultant_status as enum ('pending', 'active', 'suspended', 'terminated');
create type kyc_status       as enum ('not_submitted', 'submitted', 'verified', 'rejected');
create type team_leg         as enum ('A', 'B');
create type plan_type        as enum ('B2B', 'B2C');
create type order_status     as enum ('pending', 'confirmed', 'cancelled', 'returned');
create type earning_type     as enum ('direct_sale', 'binary_match', 'b2c_level', 'reward', 'emi_support', 'adjustment');
create type earning_status   as enum ('reserved', 'confirmed', 'paid', 'reversed');
create type payout_status    as enum ('draft', 'approved', 'paid', 'failed', 'cancelled');
create type claim_status     as enum ('pending', 'approved', 'rejected', 'paid');
create type achievement_state as enum ('qualified', 'approved', 'rejected', 'delivered');

-- ---------------------------------------------------------------- admins
create table admins (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  full_name  text not null,
  email      text not null,
  role       admin_role not null default 'admin',
  is_active  boolean not null default true,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- settings
create table settings (
  key        text primary key,
  value      jsonb not null,
  label      text,
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- consultants
create table consultants (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid unique references auth.users(id) on delete set null,
  code               text not null unique,
  full_name          text not null,
  phone              text not null unique,
  email              text,
  city               text,
  state              text,
  sponsor_id         uuid references consultants(id),
  parent_id          uuid references consultants(id),
  leg                team_leg,                   -- side of parent this node sits on
  depth              int not null default 0,     -- 0 = company root
  preferred_leg      text not null default 'auto' check (preferred_leg in ('auto', 'A', 'B')),
  status             consultant_status not null default 'pending',
  kyc_status         kyc_status not null default 'not_submitted',
  payout_verified    boolean not null default false,
  first_b2b_at       timestamptz,
  lifetime_matched_bv numeric(16,2) not null default 0,
  avatar_url         text,
  joined_at          timestamptz not null default now(),
  activated_at       timestamptz,
  deletion_requested_at timestamptz,
  constraint one_child_per_leg unique (parent_id, leg)
);
create index on consultants (sponsor_id);
create index on consultants (parent_id);
create index on consultants (status);

-- closure table: every ancestor of every node, with the leg of the ancestor the node sits in
-- and the 1-based position of the node inside that level, counted from the ancestor.
create table tree_paths (
  ancestor_id   uuid not null references consultants(id) on delete cascade,
  descendant_id uuid not null references consultants(id) on delete cascade,
  depth         int  not null,
  leg           team_leg not null,
  rel_pos       bigint not null,
  primary key (ancestor_id, descendant_id)
);
create index on tree_paths (descendant_id);
create index on tree_paths (ancestor_id, depth);

-- ---------------------------------------------------------------- KYC / payout details
create table kyc_details (
  consultant_id   uuid primary key references consultants(id) on delete cascade,
  pan_number      text,
  aadhaar_last4   text check (aadhaar_last4 ~ '^[0-9]{4}$'),
  account_holder  text,
  bank_name       text,
  account_number  text,
  ifsc            text,
  upi_id          text,
  pan_doc_path    text,
  aadhaar_doc_path text,
  bank_doc_path   text,
  address         text,
  pincode         text,
  nominee_name    text,
  nominee_relation text,
  rejection_note  text,
  submitted_at    timestamptz,
  verified_at     timestamptz,
  verified_by     uuid references auth.users(id)
);

-- ---------------------------------------------------------------- products
create table product_categories (
  id    serial primary key,
  name  text not null unique,
  sort  int not null default 0
);

create table products (
  id           serial primary key,
  category_id  int references product_categories(id),
  sku          text not null unique,
  name         text not null,
  description  text,
  image_url    text,
  mrp          numeric(12,2) not null,
  price        numeric(12,2) not null,        -- incl. GST
  gst_rate     numeric(5,2) not null default 18,
  bv           numeric(12,2) not null default 0,
  b2b_eligible boolean not null default true,
  b2c_eligible boolean not null default true,
  stock        int,
  is_active    boolean not null default true,
  sort         int not null default 0,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------- orders
create sequence order_no_seq start 10001;

create table orders (
  id               uuid primary key default gen_random_uuid(),
  order_no         text not null unique default ('RA' || nextval('order_no_seq')),
  consultant_id    uuid not null references consultants(id),
  plan             plan_type not null,
  customer_name    text not null,
  customer_phone   text not null,
  customer_email   text,
  customer_address text,
  customer_gstin   text,
  subtotal         numeric(12,2) not null,
  discount         numeric(12,2) not null default 0,
  total            numeric(12,2) not null,
  taxable_value    numeric(12,2) not null,
  total_bv         numeric(12,2) not null,
  payment_mode     text,
  payment_ref      text,
  notes            text,
  status           order_status not null default 'pending',
  idempotency_key  text not null unique,
  is_first_b2b     boolean not null default false,
  created_at       timestamptz not null default now(),
  confirmed_at     timestamptz,
  confirmed_by     uuid references auth.users(id),
  cancelled_at     timestamptz,
  cancel_reason    text
);
create index on orders (consultant_id, created_at desc);
create index on orders (status);

create table order_items (
  id          bigserial primary key,
  order_id    uuid not null references orders(id) on delete cascade,
  product_id  int not null references products(id),
  name        text not null,
  sku         text not null,
  qty         int not null check (qty > 0),
  unit_price  numeric(12,2) not null,
  unit_bv     numeric(12,2) not null,
  line_total  numeric(12,2) not null,
  line_bv     numeric(12,2) not null
);
create index on order_items (order_id);

-- ---------------------------------------------------------------- BV
create table bv_ledger (
  id                   bigserial primary key,
  consultant_id        uuid not null references consultants(id),
  kind                 text not null check (kind in ('personal', 'team_A', 'team_B', 'b2c_team')),
  plan                 plan_type not null,
  bv                   numeric(14,2) not null,
  source_order_id      uuid references orders(id),
  source_consultant_id uuid references consultants(id),
  business_date        date not null,
  week_start           date not null,
  created_at           timestamptz not null default now()
);
create index on bv_ledger (consultant_id, week_start);
create index on bv_ledger (consultant_id, business_date);
create index on bv_ledger (week_start, kind);

create table binary_carry (
  consultant_id uuid primary key references consultants(id) on delete cascade,
  carry_a       numeric(16,2) not null default 0,
  carry_b       numeric(16,2) not null default 0,
  updated_at    timestamptz not null default now()
);

create table weekly_closings (
  id           serial primary key,
  week_start   date not null unique,
  week_end     date not null,
  status       text not null default 'closed',
  consultants  int not null default 0,
  total_matched numeric(16,2) not null default 0,
  total_income numeric(14,2) not null default 0,
  closed_at    timestamptz not null default now(),
  closed_by    uuid references auth.users(id)
);

create table binary_matches (
  id             bigserial primary key,
  closing_id     int not null references weekly_closings(id) on delete cascade,
  consultant_id  uuid not null references consultants(id),
  week_a         numeric(16,2) not null,
  week_b         numeric(16,2) not null,
  prev_carry_a   numeric(16,2) not null,
  prev_carry_b   numeric(16,2) not null,
  matched        numeric(16,2) not null,
  income         numeric(14,2) not null,
  capped         boolean not null default false,
  new_carry_a    numeric(16,2) not null,
  new_carry_b    numeric(16,2) not null,
  qualified      boolean not null,
  unique (closing_id, consultant_id)
);
create index on binary_matches (consultant_id);

-- ---------------------------------------------------------------- earnings & payouts
create table payout_batches (
  id          serial primary key,
  title       text not null,
  status      payout_status not null default 'draft',
  gross_total numeric(14,2) not null default 0,
  tds_total   numeric(14,2) not null default 0,
  charge_total numeric(14,2) not null default 0,
  net_total   numeric(14,2) not null default 0,
  created_by  uuid references auth.users(id),
  created_at  timestamptz not null default now(),
  approved_at timestamptz,
  paid_at     timestamptz
);

create table payouts (
  id            bigserial primary key,
  batch_id      int not null references payout_batches(id) on delete cascade,
  consultant_id uuid not null references consultants(id),
  gross         numeric(14,2) not null,
  tds           numeric(14,2) not null,
  admin_charge  numeric(14,2) not null,
  net           numeric(14,2) not null,
  status        payout_status not null default 'draft',
  utr           text,
  failure_note  text,
  paid_at       timestamptz,
  unique (batch_id, consultant_id)
);

create table earnings (
  id             bigserial primary key,
  consultant_id  uuid not null references consultants(id),
  type           earning_type not null,
  status         earning_status not null,
  amount         numeric(14,2) not null,
  ref_order_id   uuid references orders(id),
  ref_closing_id int references weekly_closings(id),
  ref_claim_id   bigint,
  ref_achievement_id int,
  from_consultant_id uuid references consultants(id),
  level          int,
  note           text,
  payout_id      bigint references payouts(id),
  created_at     timestamptz not null default now(),
  confirmed_at   timestamptz,
  paid_at        timestamptz,
  reversed_at    timestamptz
);
create index on earnings (consultant_id, status);
create index on earnings (payout_id);
create index on earnings (ref_order_id);

-- ---------------------------------------------------------------- rewards & EMI
create table achievements (
  id                  serial primary key,
  title               text not null,
  description         text,
  required_bv         numeric(16,2) not null,
  reward_amount       numeric(14,2) not null default 0,
  reward_item         text,
  is_car_down_payment boolean not null default false,
  image_url           text,
  sort                int not null default 0,
  is_active           boolean not null default true
);

create table consultant_achievements (
  id             serial primary key,
  consultant_id  uuid not null references consultants(id),
  achievement_id int not null references achievements(id),
  state          achievement_state not null default 'qualified',
  qualified_at   timestamptz not null default now(),
  decided_at     timestamptz,
  decided_by     uuid references auth.users(id),
  note           text,
  unique (consultant_id, achievement_id)
);

create table emi_slabs (
  id          serial primary key,
  title       text not null,
  required_bv numeric(16,2) not null,
  amount      numeric(12,2) not null,
  is_active   boolean not null default true
);

create table emi_claims (
  id            bigserial primary key,
  consultant_id uuid not null references consultants(id),
  claim_month   date not null,
  slab_id       int not null references emi_slabs(id),
  qualifying_bv numeric(16,2) not null,
  amount        numeric(12,2) not null,
  status        claim_status not null default 'pending',
  decided_by    uuid references auth.users(id),
  decided_at    timestamptz,
  note          text,
  created_at    timestamptz not null default now(),
  unique (consultant_id, claim_month)
);
alter table earnings add constraint earnings_claim_fk foreign key (ref_claim_id) references emi_claims(id);
alter table earnings add constraint earnings_ach_fk foreign key (ref_achievement_id) references achievements(id);

-- ---------------------------------------------------------------- notifications, leads, audit
create table notifications (
  id            bigserial primary key,
  consultant_id uuid references consultants(id) on delete cascade,   -- null = broadcast
  title         text not null,
  body          text not null,
  data          jsonb not null default '{}',
  read_at       timestamptz,
  sent_at       timestamptz,
  created_at    timestamptz not null default now()
);
create index on notifications (consultant_id, created_at desc);

create table device_tokens (
  token         text primary key,
  consultant_id uuid not null references consultants(id) on delete cascade,
  platform      text not null,
  updated_at    timestamptz not null default now()
);

create table leads (
  id         bigserial primary key,
  full_name  text not null,
  phone      text not null,
  email      text,
  address    text,
  message    text,
  source     text not null default 'website',
  status     text not null default 'new' check (status in ('new', 'contacted', 'converted', 'closed')),
  notes      text,
  created_at timestamptz not null default now()
);

create table banners (
  id         serial primary key,
  title      text not null,
  image_url  text not null,
  link       text,
  is_active  boolean not null default true,
  sort       int not null default 0
);

create table audit_log (
  id         bigserial primary key,
  actor_id   uuid,
  action     text not null,
  entity     text,
  entity_id  text,
  detail     jsonb,
  created_at timestamptz not null default now()
);
create index on audit_log (created_at desc);

-- ---------------------------------------------------------------- helpers
create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid() and is_active);
$$;

create or replace function is_super_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid() and is_active and role = 'super_admin');
$$;

create or replace function my_consultant_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from consultants where user_id = auth.uid();
$$;

create or replace function setting(p_key text) returns jsonb
language sql stable security definer set search_path = public as $$
  select value from settings where key = p_key;
$$;

create or replace function setting_num(p_key text, p_default numeric default 0) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select (value #>> '{}')::numeric from settings where key = p_key), p_default);
$$;

-- Monday of the IST week a timestamp falls in
create or replace function week_start_of(p_date date) returns date
language sql immutable as $$
  select p_date - (extract(isodow from p_date)::int - 1);
$$;

create or replace function ist_today() returns date
language sql stable as $$
  select (now() at time zone 'Asia/Kolkata')::date;
$$;

create or replace function log_action(p_action text, p_entity text, p_entity_id text, p_detail jsonb default null)
returns void language sql security definer set search_path = public as $$
  insert into audit_log (actor_id, action, entity, entity_id, detail)
  values (auth.uid(), p_action, p_entity, p_entity_id, p_detail);
$$;

-- ---------------------------------------------------------------- RLS
alter table admins                  enable row level security;
alter table settings                enable row level security;
alter table consultants             enable row level security;
alter table tree_paths              enable row level security;
alter table kyc_details             enable row level security;
alter table product_categories      enable row level security;
alter table products                enable row level security;
alter table orders                  enable row level security;
alter table order_items             enable row level security;
alter table bv_ledger               enable row level security;
alter table binary_carry            enable row level security;
alter table weekly_closings         enable row level security;
alter table binary_matches          enable row level security;
alter table payout_batches          enable row level security;
alter table payouts                 enable row level security;
alter table earnings                enable row level security;
alter table achievements            enable row level security;
alter table consultant_achievements enable row level security;
alter table emi_slabs               enable row level security;
alter table emi_claims              enable row level security;
alter table notifications           enable row level security;
alter table device_tokens           enable row level security;
alter table leads                   enable row level security;
alter table banners                 enable row level security;
alter table audit_log               enable row level security;

-- admin full access everywhere
do $$
declare t text;
begin
  foreach t in array array['settings','consultants','tree_paths','kyc_details','product_categories','products',
    'orders','order_items','bv_ledger','binary_carry','weekly_closings','binary_matches','payout_batches','payouts',
    'earnings','achievements','consultant_achievements','emi_slabs','emi_claims','notifications','device_tokens',
    'leads','banners','audit_log']
  loop
    execute format('create policy admin_all on %I for all to authenticated using (is_admin()) with check (is_admin())', t);
  end loop;
end $$;

create policy admins_read  on admins for select to authenticated using (is_admin());
create policy admins_write on admins for all    to authenticated using (is_super_admin()) with check (is_super_admin());

-- consultant self access
create policy own_row      on consultants for select to authenticated using (user_id = auth.uid());
create policy own_kyc_read on kyc_details for select to authenticated using (consultant_id = my_consultant_id());
create policy own_orders   on orders      for select to authenticated using (consultant_id = my_consultant_id());
create policy own_items    on order_items for select to authenticated
  using (exists (select 1 from orders o where o.id = order_id and o.consultant_id = my_consultant_id()));
create policy own_bv       on bv_ledger   for select to authenticated using (consultant_id = my_consultant_id());
create policy own_carry    on binary_carry for select to authenticated using (consultant_id = my_consultant_id());
create policy own_matches  on binary_matches for select to authenticated using (consultant_id = my_consultant_id());
create policy own_earnings on earnings    for select to authenticated using (consultant_id = my_consultant_id());
create policy own_payouts  on payouts     for select to authenticated using (consultant_id = my_consultant_id());
create policy own_ach      on consultant_achievements for select to authenticated using (consultant_id = my_consultant_id());
create policy own_claims   on emi_claims  for select to authenticated using (consultant_id = my_consultant_id());
create policy own_notifs   on notifications for select to authenticated
  using (consultant_id = my_consultant_id() or consultant_id is null);
create policy own_notifs_read on notifications for update to authenticated
  using (consultant_id = my_consultant_id()) with check (consultant_id = my_consultant_id());
create policy own_tokens   on device_tokens for all to authenticated
  using (consultant_id = my_consultant_id()) with check (consultant_id = my_consultant_id());

-- shared reference data
create policy read_settings     on settings           for select to authenticated using (true);
create policy read_categories   on product_categories for select to anon, authenticated using (true);
create policy read_products     on products           for select to anon, authenticated using (is_active);
create policy read_achievements on achievements       for select to authenticated using (is_active);
create policy read_slabs        on emi_slabs          for select to authenticated using (is_active);
create policy read_closings     on weekly_closings    for select to authenticated using (true);
create policy read_banners      on banners            for select to anon, authenticated using (is_active);

-- website dealership enquiries
create policy website_lead on leads for insert to anon, authenticated with check (status = 'new');

-- ---------------------------------------------------------------- storage
insert into storage.buckets (id, name, public) values ('kyc', 'kyc', false) on conflict do nothing;
insert into storage.buckets (id, name, public) values ('public', 'public', true) on conflict do nothing;

create policy kyc_owner_rw on storage.objects for all to authenticated
  using (bucket_id = 'kyc' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'kyc' and (storage.foldername(name))[1] = auth.uid()::text);
create policy kyc_admin_read on storage.objects for select to authenticated
  using (bucket_id = 'kyc' and is_admin());
create policy public_admin_write on storage.objects for all to authenticated
  using (bucket_id = 'public' and is_admin()) with check (bucket_id = 'public' and is_admin());
create policy public_read on storage.objects for select to anon, authenticated using (bucket_id = 'public');

-- ===== migrations/20261203000002_engine.sql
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

-- ===== migrations/20261203000003_settings_and_cron.sql
-- Real Automation : compensation plan settings and scheduled jobs.
-- Every value can be changed from the admin panel (Settings > Compensation plan).

insert into settings (key, value, label) values
  -- general
  ('first_sale_must_be_b2b',          'true',  'First sale of a consultant must be a B2B Plan purchase'),
  ('qualification_required',          'true',  'Hold earnings in the qualification wallet until the first B2B purchase'),
  ('auto_confirm_orders',             'false', 'Confirm orders without admin payment check'),
  ('activate_on_kyc',                 'true',  'Activate pending consultants when KYC is approved'),

  -- B2B (binary)
  ('b2b_dp_discount_percent',         '15',    'Self discount: DP = MRP minus this %'),
  ('b2b_bv_percent',                  '50',    'B2B BV = this % of DP after GST (when a product has no fixed BV)'),
  ('referral_percent',                '10',    'Referral commission to the sponsor, % of BV'),
  ('referral_on',                     '"every"', 'Referral paid on "every" B2B purchase or only the "first"'),
  ('direct_sale_percent_b2b',         '0',     'Extra direct earning to the buyer on B2B, % of taxable value'),
  ('matching_tiers',                  '[{"min_directs": 2, "percent": 8}, {"min_directs": 4, "percent": 10}, {"min_directs": 6, "percent": 12}]', 'Matching bonus % by number of direct sponsors'),
  ('matching_direct_rule',            '"qualified"', 'Directs counted for matching: "qualified" (made a B2B purchase) or "any"'),
  ('matching_requires_each_leg',      'false', 'Matching needs at least one counted direct on Team A and Team B'),
  ('binary_weekly_cap',               '0',     'Weekly cap on matching income (Rs, 0 = no cap)'),
  ('carry_forward_max',               '0',     'Maximum carry forward per team (BV, 0 = unlimited)'),

  -- B2C
  ('b2c_bv_percent',                  '5',     'B2C BV = this % of MRP after GST (when a product has no fixed BV)'),
  ('retail_margin_percent',           '15',    'Retail margin to the seller, % of sale value after GST'),
  ('personal_commission_percent',     '20',    'Personal commission to the seller, % of BV'),
  ('demo_expense_percent',            '3',     'Demo expenses to the seller, % of BV'),
  ('performance_slabs',               '[{"bv": 25000, "percent": 2}, {"bv": 50000, "percent": 4}, {"bv": 75000, "percent": 6}, {"bv": 100000, "percent": 8}, {"bv": 125000, "percent": 10}, {"bv": 150000, "percent": 12}]', 'Performance bonus slabs on cumulative personal B2C BV'),
  ('performance_window_months',       '2',     'Months of cumulative BV used for the performance slab'),
  ('rank_bv_includes_b2b',            'false', 'Count B2B BV towards ranks (normally only B2C personal + team)'),

  -- pools
  ('royalty_pool_percent',            '10',    'Company royalty pool, % of total monthly BV'),
  ('royalty_pool_basis',              '"all"', 'Royalty pool basis: "all" company BV or "b2c" only'),
  ('royalty_pool_min_rank',           '"DIR"', 'Lowest rank code that shares the royalty pool'),
  ('experience_pool_percent',         '10',    'Experience centre pool, % of monthly B2C BV'),

  -- EMI and payouts
  ('emi_max_claims',                  '60',    'Maximum EMI support claims per consultant'),
  ('tds_percent',                     '2',     'TDS deducted on payouts %'),
  ('admin_charge_percent',            '0',     'Admin / processing charge on payouts %'),
  ('min_payout',                      '500',   'Minimum balance for a payout (Rs)'),

  ('support_contact',                 '{"phone": "+917993775414", "whatsapp": "+917993775414", "email": "info@realautomation.in"}', 'Support contact shown in the app'),
  ('company',                         '{"name": "Real Automation Private Limited", "address": "1st Floor, Santosh Nagar, Opp. St. Ann''s Women''s College Road, Mehdipatnam, Hyderabad", "gstin": ""}', 'Company details on invoices')
on conflict (key) do nothing;

-- Scheduled jobs (needs the pg_cron extension: Dashboard > Database > Extensions > pg_cron)
create extension if not exists pg_cron;

-- Monday 00:30 IST : close the previous Monday-Sunday week (team matching)
select cron.schedule('ra-weekly-close', '0 19 * * 0', $$ select public.close_week(null); $$);

-- ===== migrations/20261205000004_hybrid_plan.sql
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

-- ===== migrations/20261206000005_super_admin_pricing.sql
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

-- ===== seed.sql
-- Starter catalogue, ranks, fixed incentives and EMI slabs.
-- MRP and GST are starting figures: set your real prices in Admin > Products.
-- DP and BV are left empty so they follow the plan settings (DP = MRP - 15%, BV = % of price after GST);
-- type a value on a product to fix it for that product only.

insert into product_categories (name, sort) values
  ('Touch Switch Boards', 1), ('Smart Modules', 2), ('Touch Screen Panels', 3),
  ('Lighting & Curtains', 4), ('Gate & Security', 5), ('Home Packages', 6)
on conflict do nothing;

insert into products (category_id, sku, name, description, image_url, mrp, gst_rate, b2b_eligible, b2c_eligible, sort) values
  (1, 'RA-TSB-02', 'Smart Touch Switch Board 2 Module', 'Glass touch switch board with 2 smart switches, app, voice and offline control.', '/img/products/touch-switch.jpg', 6999, 18, true, true, 1),
  (1, 'RA-TSB-04', 'Smart Touch Switch Board 4 Module', 'Glass touch board, 4 switches, works on Wi-Fi and without internet.', '/img/products/touch-switch.jpg', 9999, 18, true, true, 2),
  (1, 'RA-TSB-08', 'Smart Touch Switch Board 8 Module', '8 switch + fan regulator glass board with scheduling and scenes.', '/img/products/touch-switch.jpg', 15999, 18, true, true, 3),
  (2, 'RA-RTM-04', 'Retrofit Smart Module 4 Channel', 'Fits behind your existing switches. Automate your home with no rewiring.', '/img/products/retrofit.jpg', 5499, 18, true, true, 4),
  (2, 'RA-DTS-01', 'Digital Touch Sensor', 'Motion and touch sensor for automatic lighting and energy saving.', '/img/products/sensor.jpg', 2999, 18, true, true, 5),
  (3, 'RA-TSP-07', 'Smart Touch Screen Panel 7"', 'Wall mounted control panel for lights, fans, curtains, AC and scenes.', '/img/products/panel.jpg', 34999, 18, true, true, 6),
  (2, 'RA-IRR-01', 'Smart IR Remote', 'Control AC, TV and set-top box from your phone or by voice.', '/img/products/ir-remote.jpg', 3499, 18, true, true, 7),
  (4, 'RA-RGB-01', 'RGB Lighting Controller', 'Millions of colours, scenes and music sync for LED strips.', '/img/products/rgb.jpg', 3999, 18, true, true, 8),
  (4, 'RA-CUR-01', 'Smart Curtain Motor with Track', 'Silent curtain motor with app, remote, voice and timer control.', '/img/products/curtain.jpg', 24999, 18, true, true, 9),
  (5, 'RA-GTC-01', 'Smart Gate Controller', 'Open and close sliding or swing gates from anywhere.', '/img/products/gate.jpg', 18999, 18, true, true, 10),
  (6, 'RA-KIT-STARTER', 'Smart Home Starter Kit', 'Business kit: touch boards, retrofit modules, IR remote and sensor.', '/img/products/package.jpg', 60000, 18, true, true, 11),
  (6, 'RA-PKG-3BHK', 'Smart Home Package 3BHK', 'Complete 3BHK automation with touch screen panel and curtain motor.', '/img/products/package.jpg', 159999, 18, true, true, 12)
on conflict (sku) do nothing;

-- Ranks for team difference income. TM rule is from the plan; the BV for higher ranks are starting
-- values: set the real targets in Admin > Ranks.
insert into ranks (code, name, percent, required_bv, window_months, sort) values
  ('TM',    'Team Manager',            3,   125000, 3, 1),
  ('STM',   'Senior Team Manager',     6,   250000, 3, 2),
  ('DM',    'Division Manager',        9,   500000, 3, 3),
  ('SDM',   'Senior Division Manager', 12, 1000000, 3, 4),
  ('AM',    'Area Manager',            15, 2000000, 3, 5),
  ('RM',    'Regional Manager',        18, 4000000, 3, 6),
  ('DIR',   'Director',                21, 7500000, 3, 7),
  ('ADIR',  'Area Director',           24, 15000000, 3, 8)
on conflict (code) do nothing;

-- Fixed incentives on lifetime matched BV
insert into achievements (title, description, required_bv, reward_amount, reward_item, is_car_down_payment, sort, is_active) values
  ('Business Kit Reward', '3 lakh matched BV: Rs 40,000 worth kit', 300000, 0, 'Rs 40,000 worth kit', false, 1, true),
  ('Car Down Payment', '30 lakh matched BV: Rs 2 lakh car down payment, then monthly EMI support for 60 months', 3000000, 0, 'Rs 2,00,000 car down payment', true, 2, true),
  ('House Fund', 'Details to be announced', 10000000, 0, 'House fund', false, 3, false)
on conflict do nothing;

-- Monthly EMI support after the car down payment (matched BV in the month)
insert into emi_slabs (title, required_bv, amount) values
  ('EMI Support Rs 15,000', 225000, 15000),
  ('EMI Support Rs 30,000', 450000, 30000),
  ('EMI Support Rs 45,000', 650000, 45000)
on conflict do nothing;

-- ===== super admin (account already created in Authentication)
insert into admins (user_id, full_name, email, role)
select id, 'Real Automation Admin', email, 'super_admin' from auth.users where email = 'realautomationofficial@gmail.com'
on conflict (user_id) do update set role = 'super_admin', is_active = true;

-- ===== migrations/20261206000006_api_grants.sql
-- Real Automation : API access for the app, admin panel and edge functions.
-- Newer Supabase projects do not expose new public tables automatically; row level security
-- policies decide what each signed-in user can see, these grants only open the door.

grant usage on schema public to anon, authenticated, service_role;

grant select, insert, update, delete on all tables in schema public to authenticated, service_role;
grant usage, select on all sequences in schema public to authenticated, service_role;
grant select on products, products_catalog, product_categories, banners to anon;
grant insert on leads to anon;

grant execute on all functions in schema public to authenticated, service_role;
grant execute on function check_sponsor(text) to anon;

-- internal engine functions are never called directly by users
revoke execute on function place_consultant(uuid, uuid, text) from anon, authenticated;
revoke execute on function post_order(uuid, uuid) from anon, authenticated;
revoke execute on function create_order_for(uuid, plan_type, jsonb, jsonb, text, jsonb) from anon, authenticated;
revoke execute on function notify(uuid, text, text, jsonb) from anon, authenticated;
revoke execute on function evaluate_achievements(uuid) from anon, authenticated;
revoke execute on function gen_consultant_code() from anon, authenticated;
revoke execute on function handle_new_auth_user() from anon, authenticated;
revoke execute on function credit(uuid, earning_type, numeric, uuid, text, uuid, int) from anon, authenticated;
revoke execute on function evaluate_rank(uuid, date) from anon, authenticated;
revoke execute on function audit_product_change() from anon, authenticated;

alter default privileges in schema public grant select, insert, update, delete on tables to authenticated, service_role;
alter default privileges in schema public grant usage, select on sequences to authenticated, service_role;
alter default privileges in schema public grant execute on functions to authenticated, service_role;

-- super admin
insert into admins (user_id, full_name, email, role)
select id, 'Real Automation Admin', email, 'super_admin' from auth.users where email = 'realautomationofficial@gmail.com'
on conflict (user_id) do update set role = 'super_admin', is_active = true;

-- ===== migrations/20261214000007_price_list.sql
-- Official price list (valid to 31 March 2027). Unit prices are before GST; MRP below = unit price + 18% GST.
-- DP and BV follow the plan %; change any product in Admin > Products.

insert into product_categories (name, sort) values
  ('2 Module Touch Panels', 10),
  ('4 Module Touch Panels', 11),
  ('6 Module Touch Panels', 12),
  ('8 Module Touch Panels', 13),
  ('12 Module Touch Panels', 14),
  ('Sockets', 15),
  ('IR Remotes', 16),
  ('IoT Modules', 17)
on conflict (name) do update set sort = excluded.sort;

-- Earlier starter catalogue stays in the database for old orders but is hidden.
update products set is_active = false where sku not like 'RA-__';

insert into products (sku, name, category_id, description, image_url, mrp, gst_rate, b2b_eligible, b2c_eligible, is_active, sort)
select v.sku, v.name, c.id, v.description, v.image_url, v.mrp, 18, true, true, true, v.sort
  from (values
  ('RA-01', 'Touch 2 Switch (1 × 2-Way) · 2 Module', '2 Module Touch Panels', '2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/01-touch-2-switch-1-x-2-way.jpg', 10382, 1),
  ('RA-02', 'Touch 2 Switch (1 × 16A) · 2 Module', '2 Module Touch Panels', '2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 16A channel for AC, geyser and other heavy loads. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/02-touch-2-switch-1-x-16a.jpg', 12978, 2),
  ('RA-03', 'Touch 2 Switch (2 × 16A) · 2 Module', '2 Module Touch Panels', '2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. Both channels 16A for AC, geyser and heavy loads. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/03-touch-2-switch-2-x-16a.jpg', 14158, 3),
  ('RA-36', 'Touch Curtain Switch · 2 Module', '2 Module Touch Panels', '2-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. Open, close and stop for motorised curtains. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/36-touch-curtain-switch.jpg', 10618, 4),
  ('RA-04', 'Touch 2 Switch + 1 Socket · 4 Module', '4 Module Touch Panels', '4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/04-touch-2-switch-1-socket.jpg', 13922, 5),
  ('RA-05', 'Touch 2 Switch (1 × 16A) + 1 Socket · 4 Module', '4 Module Touch Panels', '4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 16A channel for AC, geyser and other heavy loads. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/05-touch-2-switch-1-x-16a-1-socket.jpg', 14040, 6),
  ('RA-06', 'Touch 2 Switch (1 × 16A) + 16A Socket · 4 Module', '4 Module Touch Panels', '4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 16A channel for AC, geyser and other heavy loads. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/06-touch-2-switch-1-x-16a-16a-socket.jpg', 14278, 7),
  ('RA-07', 'Touch 4 Switch · 4 Module', '4 Module Touch Panels', '4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/07-touch-4-switch.jpg', 17226, 8),
  ('RA-08', 'Touch 4 Switch + 1 Fan Regulator · 4 Module', '4 Module Touch Panels', '4-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/08-touch-4-switch-1-fan-regulator.jpg', 16873, 9),
  ('RA-09', 'Touch 2 Switch + 2 Socket · 6 Module', '6 Module Touch Panels', '6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/09-touch-2-switch-2-socket.jpg', 12212, 10),
  ('RA-10', 'Touch 2 Switch (1 × 16A) + 2 Socket (1 × 16A) · 6 Module', '6 Module Touch Panels', '6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 16A channel for AC, geyser and other heavy loads. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/10-touch-2-switch-1-x-16a-2-socket-1-x-16a.jpg', 12448, 11),
  ('RA-11', 'Touch 4 Switch + 1 Socket · 6 Module', '6 Module Touch Panels', '6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/11-touch-4-switch-1-socket.jpg', 19823, 12),
  ('RA-12', 'Touch 6 Switch · 6 Module', '6 Module Touch Panels', '6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/12-touch-6-switch.jpg', 21357, 13),
  ('RA-13', 'Touch 8 Switch · 6 Module', '6 Module Touch Panels', '6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/13-touch-8-switch.jpg', 22537, 14),
  ('RA-14', 'Touch 6 Switch + 1 Socket · 6 Module', '6 Module Touch Panels', '6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/14-touch-6-switch-1-socket.jpg', 21653, 15),
  ('RA-15', 'Touch 4 Switch + 1 Fan + 1 Socket · 6 Module', '6 Module Touch Panels', '6-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/15-touch-4-switch-1-fan-1-socket.jpg', 22183, 16),
  ('RA-16', 'Touch 6 Switch + 1 Fan · 8 Module', '8 Module Touch Panels', '8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/16-touch-6-switch-1-fan.jpg', 27138, 17),
  ('RA-17', 'Touch 6 Switch + 1 Fan + 1 Socket · 8 Module', '8 Module Touch Panels', '8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/17-touch-6-switch-1-fan-1-socket.jpg', 28058, 18),
  ('RA-18', 'Touch 8 Switch + 1 Socket · 8 Module', '8 Module Touch Panels', '8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/18-touch-8-switch-1-socket.jpg', 28318, 19),
  ('RA-19', 'Touch 4 Switch + 2 Socket · 8 Module', '8 Module Touch Panels', '8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/19-touch-4-switch-2-socket.jpg', 19940, 20),
  ('RA-20', 'Touch 6 Switch + 2 Socket · 8 Module', '8 Module Touch Panels', '8-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/20-touch-6-switch-2-socket.jpg', 25958, 21),
  ('RA-21', 'Touch 4 Switch + 1 Fan + 1 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/21-touch-4-switch-1-fan-1-socket.jpg', 24896, 22),
  ('RA-22', 'Touch 4 Switch + 1 Fan + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/22-touch-4-switch-1-fan-2-socket.jpg', 30324, 23),
  ('RA-23', 'Touch 6 Switch + 1 Fan + 1 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/23-touch-6-switch-1-fan-1-socket.jpg', 29970, 24),
  ('RA-24', 'Touch 6 Switch + 1 Fan + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/24-touch-6-switch-1-fan-2-socket.jpg', 30678, 25),
  ('RA-25', 'Touch 8 Switch + 1 Fan + 1 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/25-touch-8-switch-1-fan-1-socket.jpg', 39410, 26),
  ('RA-26', 'Touch 8 Switch + 1 Fan + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/26-touch-8-switch-1-fan-2-socket.jpg', 40118, 27),
  ('RA-27', 'Touch 10 Switch + 1 Fan + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 4-step fan regulator with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/27-touch-10-switch-1-fan-2-socket.jpg', 46018, 28),
  ('RA-28', 'Touch 8 Switch + 2 Fan + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. Two 4-step fan regulators with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/28-touch-8-switch-2-fan-2-socket.jpg', 41534, 29),
  ('RA-29', 'Touch 12 Switch + 2 Fan · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. Two 4-step fan regulators with slider speed control. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/29-touch-12-switch-2-fan.jpg', 52460, 30),
  ('RA-30', 'Touch 6 Switch + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/30-touch-6-switch-2-socket.jpg', 25722, 31),
  ('RA-31', 'Touch 12 Switch · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/31-touch-12-switch.jpg', 38230, 32),
  ('RA-32', 'Touch 12 Switch + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/32-touch-12-switch-2-socket.jpg', 39410, 33),
  ('RA-33', 'Touch 8 Switch + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/33-touch-8-switch-2-socket.jpg', 27020, 34),
  ('RA-34', 'Touch 10 Switch + 2 Socket · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/34-touch-10-switch-2-socket.jpg', 34100, 35),
  ('RA-35', 'Touch 16 Switch · 12 Module', '12 Module Touch Panels', '12-module black glass touch panel with Wi-Fi app control, and touch control that keeps working without internet. 230 V AC, capacitive glass touch rated for 1 million touches, 6A per load, works with LED, CFL, tube light and resistive loads.', '/img/products/35-touch-16-switch.jpg', 42950, 36),
  ('RA-37', '6A Socket', 'Sockets', '6A Socket in matching black glass 2 module plate. For lamps, chargers and small appliances.', '/img/products/37-6a-socket.jpg', 1886, 37),
  ('RA-38', '16A Socket', 'Sockets', '16A Socket in matching black glass 2 module plate. For AC, geyser and heavy appliances.', '/img/products/38-16a-socket.jpg', 2122, 38),
  ('RA-39', 'IR Nano Remote (9 Switch + 2 Fan)', 'IR Remotes', 'Pocket IR remote for touch panels: 9 switches and 2 fan regulators.', '/img/products/39-ir-nano-remote-9-switch-2-fan.jpg', 590, 39),
  ('RA-40', 'IR Remote (20 Switch + 2 Fan + 2 Dimmer)', 'IR Remotes', 'IR remote for 20 switches, 2 fan regulators and 2 dimmers, with master on/off, child lock and backlight off.', '/img/products/40-ir-remote-20-switch-2-fan-2-dimmer.jpg', 826, 40),
  ('RA-41', 'ESP DC-DC Wi-Fi Module', 'IoT Modules', 'ESP Wi-Fi module with on-board DC-DC supply, for retrofitting and custom smart switch builds.', '/img/products/41-esp-dc-dc-wi-fi-module.jpg', 472, 41),
  ('RA-42', 'IoT Development Board (4 Switch + 1 Fan, with API)', 'IoT Modules', 'IoT development board with 4 switch channels and 1 fan regulator, with API access, for developers and OEM projects. OEM/ODM available (minimum 150 pcs).', '/img/products/42-iot-development-board-4-switch-1-fan-with-api.jpg', 29500, 42)
  ) as v(sku, name, category, description, image_url, mrp, sort)
  join product_categories c on c.name = v.category
on conflict (sku) do update set
  name = excluded.name, category_id = excluded.category_id, description = excluded.description,
  image_url = excluded.image_url, mrp = excluded.mrp, is_active = true, sort = excluded.sort;

-- ===== migrations/20261214000008_rb_points.sql
-- RB Points: internal prepaid wallet. 1 RB Point = 1 rupee.
-- Every consultant gets a preloaded balance (setting rb_points_preload, default 1,00,000) once, when the
-- account becomes active. The super admin adds more after collecting cash / PhonePe / UPI offline.
-- Points are spent only on Real Automation orders. They cannot be withdrawn as cash or sent between consultants.
-- Safe to run more than once.

-- earlier draft of this wallet (Real Coins) -> RB Points
drop trigger if exists orders_coin_refund on orders;
drop function if exists refund_coins_on_return() cascade;
drop view if exists coin_balances;
drop function if exists admin_coin_entry(uuid, numeric, text, text);
drop function if exists my_coins(int);
drop function if exists coin_balance(uuid) cascade;
do $$ begin
  if to_regclass('public.coin_ledger') is not null and to_regclass('public.points_ledger') is null then
    alter table coin_ledger rename to points_ledger;
    alter sequence if exists coin_ledger_id_seq rename to points_ledger_id_seq;
    drop policy if exists coin_own on points_ledger;
    drop policy if exists coin_admin on points_ledger;
    drop index if exists coin_refund_once;
  end if;
end $$;

create table if not exists points_ledger (
  id            bigserial primary key,
  consultant_id uuid not null references consultants(id),
  amount        numeric(12,2) not null check (amount <> 0),
  kind          text not null,
  collected_via text,
  order_id      uuid references orders(id),
  note          text,
  created_by    uuid references auth.users(id),
  created_at    timestamptz not null default now()
);
alter table points_ledger drop constraint if exists coin_ledger_kind_check;
alter table points_ledger drop constraint if exists points_ledger_kind_check;
alter table points_ledger add constraint points_ledger_kind_check
  check (kind in ('preload', 'admin_credit', 'admin_debit', 'order_payment', 'order_refund'));
create index if not exists points_ledger_consultant_idx on points_ledger (consultant_id, created_at desc);
create unique index if not exists points_refund_once on points_ledger (order_id) where kind = 'order_refund';
create unique index if not exists points_preload_once on points_ledger (consultant_id) where kind = 'preload';

alter table points_ledger enable row level security;
drop policy if exists points_own on points_ledger;
drop policy if exists points_admin on points_ledger;
create policy points_own on points_ledger for select to authenticated using (consultant_id = my_consultant_id());
create policy points_admin on points_ledger for select to authenticated using (is_admin());

insert into settings (key, value, label) values
  ('rb_points_preload', '100000', 'RB Points preloaded into every consultant wallet when the account becomes active (0 = off)')
on conflict (key) do nothing;

create or replace function points_balance(p_consultant uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0) from points_ledger where consultant_id = p_consultant;
$$;

create or replace function fmt_points(n numeric) returns text language sql immutable as $$
  select trim(to_char(n, '99,99,99,990'));
$$;

create or replace function admin_points_entry(p_consultant uuid, p_amount numeric, p_via text default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  c   consultants%rowtype;
  bal numeric;
begin
  if not is_super_admin() then raise exception 'Only the super admin can add or remove RB Points'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'Enter an amount'; end if;
  if abs(p_amount) > 10000000 then raise exception 'Amount is too large'; end if;
  select * into c from consultants where id = p_consultant for update;
  if not found then raise exception 'Consultant not found'; end if;
  bal := points_balance(c.id);
  if bal + p_amount < 0 then raise exception 'Balance is only % RB Points', bal; end if;

  insert into points_ledger (consultant_id, amount, kind, collected_via, note, created_by)
  values (c.id, round(p_amount, 2), case when p_amount > 0 then 'admin_credit' else 'admin_debit' end,
          nullif(trim(p_via), ''), nullif(trim(p_note), ''), auth.uid());

  perform notify(c.id,
    case when p_amount > 0 then 'RB Points added' else 'RB Points deducted' end,
    case when p_amount > 0
      then fmt_points(p_amount) || ' RB Points were added to your wallet' || coalesce(' (' || nullif(trim(p_via), '') || ')', '') || '.'
      else fmt_points(-p_amount) || ' RB Points were deducted from your wallet' || coalesce(': ' || nullif(trim(p_note), ''), '') || '.' end,
    jsonb_build_object('route', '/points'));
  perform log_action('points.' || case when p_amount > 0 then 'credit' else 'debit' end, 'consultants', c.id::text,
                     jsonb_build_object('amount', p_amount, 'via', p_via, 'note', p_note));
  return jsonb_build_object('balance', points_balance(c.id));
end $$;

create or replace function my_points(p_limit int default 100) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'balance', points_balance(my_consultant_id()),
    'history', coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (
        select l.id, l.amount, l.kind, l.collected_via, l.note, l.created_at, o.order_no
          from points_ledger l left join orders o on o.id = l.order_id
         where l.consultant_id = my_consultant_id()
         order by l.created_at desc limit p_limit) x), '[]'::jsonb));
$$;

create or replace view points_balances with (security_invoker = true) as
  select c.id as consultant_id, c.code, c.full_name, c.phone,
         coalesce(sum(l.amount), 0) as balance,
         coalesce(sum(l.amount) filter (where l.kind in ('preload', 'admin_credit')), 0) as total_added,
         coalesce(-sum(l.amount) filter (where l.kind = 'order_payment'), 0)
           - coalesce(sum(l.amount) filter (where l.kind = 'order_refund'), 0) as total_spent,
         max(l.created_at) as last_activity
    from consultants c join points_ledger l on l.consultant_id = c.id
   group by c.id;

-- preload once when an account becomes active
create or replace function preload_points() returns trigger
language plpgsql security definer set search_path = public as $$
declare amt numeric := coalesce((setting('rb_points_preload') #>> '{}')::numeric, 0);
begin
  if amt > 0 then
    insert into points_ledger (consultant_id, amount, kind, note)
    values (new.id, amt, 'preload', 'Preloaded RB Points') on conflict do nothing;
    if found then
      perform notify(new.id, 'RB Points ready',
        fmt_points(amt) || ' RB Points are in your wallet. Use them to buy Real Automation products.',
        jsonb_build_object('route', '/points'));
    end if;
  end if;
  return new;
end $$;
drop trigger if exists consultants_preload_points on consultants;
create trigger consultants_preload_points after insert or update of status on consultants
  for each row when (new.status = 'active') execute function preload_points();

insert into points_ledger (consultant_id, amount, kind, note)
select c.id, (setting('rb_points_preload') #>> '{}')::numeric, 'preload', 'Preloaded RB Points'
  from consultants c
 where c.status = 'active' and coalesce((setting('rb_points_preload') #>> '{}')::numeric, 0) > 0
on conflict do nothing;

-- a returned order that was paid with points gives the points back
create or replace function refund_points_on_return() returns trigger
language plpgsql security definer set search_path = public as $$
declare paid numeric;
begin
  select -sum(amount) into paid from points_ledger where order_id = new.id and kind = 'order_payment';
  if coalesce(paid, 0) > 0 then
    insert into points_ledger (consultant_id, amount, kind, order_id, note, created_by)
    values (new.consultant_id, paid, 'order_refund', new.id, 'Return of ' || new.order_no, auth.uid())
    on conflict do nothing;
    perform notify(new.consultant_id, 'RB Points refunded',
      fmt_points(paid) || ' RB Points are back in your wallet for the return of ' || new.order_no || '.',
      jsonb_build_object('route', '/points'));
  end if;
  return new;
end $$;
drop trigger if exists orders_points_refund on orders;
create trigger orders_points_refund after update of status on orders
  for each row when (old.status = 'confirmed' and new.status = 'returned') execute function refund_points_on_return();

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

  -- Paid from the RB Points wallet: debit and confirm in the same transaction.
  if p_payment->>'mode' in ('RB Points', 'Real Coins') then
    if points_balance(c.id) < v_order.total then
      raise exception 'Not enough RB Points. Balance %, order total %', points_balance(c.id), v_order.total;
    end if;
    insert into points_ledger (consultant_id, amount, kind, order_id, note, created_by)
    values (c.id, -v_order.total, 'order_payment', v_id, 'Order ' || v_order.order_no, auth.uid());
    update orders set payment_mode = 'RB Points', payment_ref = coalesce(nullif(payment_ref, ''), 'RBP-' || v_order.order_no) where id = v_id;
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
revoke execute on function refund_points_on_return() from anon, authenticated;
revoke execute on function preload_points() from anon, authenticated;
revoke execute on function points_balance(uuid) from anon, authenticated;
revoke execute on function admin_points_entry(uuid, numeric, text, text) from anon;
revoke execute on function my_points(int) from anon;
grant select on points_ledger, points_balances to authenticated, service_role;
grant usage, select on sequence points_ledger_id_seq to authenticated, service_role;

-- ===== migrations/20261216000009_quotes_dispatch_dve.sql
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

-- ===== migrations/20261216000010_pricing_tools_binary.sql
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

-- ===== migrations/20261216000011_app_release.sql
-- App updates controlled by the super admin: latest version, minimum version (forces the update),
-- APK file in the public "releases" bucket. The app and the website read it through app_info().
-- Safe to run more than once.

insert into settings (key, value, label) values
  ('app_release', jsonb_build_object(
      'latest_version', '1.1.1', 'latest_build', 6, 'min_build', 1,
      'apk_url', '', 'play_url', 'https://play.google.com/store/apps/details?id=in.realautomation.consultant',
      'ios_url', '', 'notes', 'New quotes and leads, fast quote packages, RB Points and dispatch tracking.'),
   'Consultant app: latest version, minimum version and download links')
on conflict (key) do nothing;

create or replace function app_info() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(setting('app_release'), '{}'::jsonb);
$$;
grant execute on function app_info() to anon, authenticated;

-- public bucket for APK files (super admin uploads from the admin panel)
insert into storage.buckets (id, name, public, file_size_limit)
values ('releases', 'releases', true, 104857600)
on conflict (id) do update set public = true;

drop policy if exists releases_read on storage.objects;
drop policy if exists releases_write on storage.objects;
drop policy if exists releases_update on storage.objects;
drop policy if exists releases_delete on storage.objects;
create policy releases_read on storage.objects for select using (bucket_id = 'releases');
create policy releases_write on storage.objects for insert to authenticated with check (bucket_id = 'releases' and is_super_admin());
create policy releases_update on storage.objects for update to authenticated using (bucket_id = 'releases' and is_super_admin());
create policy releases_delete on storage.objects for delete to authenticated using (bucket_id = 'releases' and is_super_admin());


-- ============================================================ 20261216000012_private_prices_sponsor_rules.sql
-- Prices only for signed-in consultants, and rules that stop people from sponsoring themselves
-- through extra accounts. Sponsor is taken by consultant ID only (never by mobile number). Safe to run more than once.

-- ================================================================ prices are private
-- Visitors see products, never prices. Signed-in consultants and staff still read the full catalogue.
drop policy if exists read_products on products;
create policy read_products on products for select to authenticated using (is_active or is_admin());
revoke select on products, products_catalog from anon;
revoke execute on function list_packages() from anon;

create or replace function public_products() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'sku', p.sku, 'name', p.name, 'description', p.description, 'image_url', p.image_url, 'category', c.name)
         order by p.sort, p.id), '[]')
    from products p left join product_categories c on c.id = p.category_id
   where p.is_active;
$$;
revoke execute on function public_products() from public;
grant execute on function public_products() to anon, authenticated;

-- ================================================================ sponsor rules
insert into settings (key, value, label) values
  ('sponsor_must_be_active', 'true', 'Only active (KYC approved) consultants can sponsor new members'),
  ('unique_pan_and_bank', 'true', 'One PAN and one bank account per consultant')
on conflict (key) do nothing;

create or replace function sponsor_lookup(p_code text) returns consultants
language sql stable security definer set search_path = public as $$
  select c.* from consultants c
   where c.code = upper(regexp_replace(coalesce(p_code, ''), '\s', '', 'g'))
     and (c.status = 'active'
          or (c.status = 'pending' and not coalesce((setting('sponsor_must_be_active') #>> '{}')::boolean, true)))
   limit 1;
$$;
revoke execute on function sponsor_lookup(text) from public, anon, authenticated;

create or replace function check_sponsor(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('ok', true, 'name', s.full_name, 'code', s.code) from sponsor_lookup(p_code) s where s.id is not null),
    jsonb_build_object('ok', false));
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
    select id into v_sponsor from sponsor_lookup(m->>'sponsor_code');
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

-- one PAN and one bank account per consultant
create or replace function submit_kyc(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me   uuid := my_consultant_id();
  v_pan  text := upper(trim(coalesce(p->>'pan_number', '')));
  v_acc  text := regexp_replace(coalesce(p->>'account_number', ''), '\s', '', 'g');
begin
  if v_me is null then raise exception 'Not a consultant account'; end if;
  if v_pan !~ '^[A-Z]{5}[0-9]{4}[A-Z]$' then raise exception 'Enter a valid PAN'; end if;
  if coalesce(p->>'ifsc', '') !~ '^[A-Z]{4}0[A-Z0-9]{6}$' then raise exception 'Enter a valid IFSC'; end if;
  if coalesce((setting('unique_pan_and_bank') #>> '{}')::boolean, true) then
    if exists (select 1 from kyc_details where consultant_id <> v_me and upper(trim(pan_number)) = v_pan) then
      raise exception 'This PAN is already linked to another consultant account. One PAN can have only one account.';
    end if;
    if v_acc <> '' and exists (select 1 from kyc_details where consultant_id <> v_me
                                and regexp_replace(coalesce(account_number, ''), '\s', '', 'g') = v_acc
                                and upper(coalesce(ifsc, '')) = upper(coalesce(p->>'ifsc', ''))) then
      raise exception 'This bank account is already linked to another consultant account.';
    end if;
  end if;

  insert into kyc_details (consultant_id) values (v_me) on conflict do nothing;
  update kyc_details set
    pan_number = v_pan, aadhaar_last4 = nullif(p->>'aadhaar_last4', ''),
    account_holder = p->>'account_holder', bank_name = p->>'bank_name',
    account_number = v_acc, ifsc = upper(p->>'ifsc'), upi_id = nullif(p->>'upi_id', ''),
    pan_doc_path = coalesce(p->>'pan_doc_path', pan_doc_path),
    aadhaar_doc_path = coalesce(p->>'aadhaar_doc_path', aadhaar_doc_path),
    bank_doc_path = coalesce(p->>'bank_doc_path', bank_doc_path),
    address = p->>'address', pincode = p->>'pincode',
    nominee_name = p->>'nominee_name', nominee_relation = p->>'nominee_relation',
    submitted_at = now(), rejection_note = null
  where consultant_id = v_me;

  update consultants set kyc_status = 'submitted', payout_verified = false where id = v_me;
end $$;

-- accounts that share a PAN, bank account, UPI, email, Aadhaar + name, or sit directly under themselves
create or replace function admin_duplicate_accounts() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Not allowed'; end if;
  return (select coalesce(jsonb_agg(g order by g.reason, g.value), '[]') from (
    select reason, value, jsonb_agg(jsonb_build_object('id', c.id, 'code', c.code, 'name', c.full_name, 'phone', c.phone,
                                                      'status', c.status, 'sponsor', s.code, 'joined_at', c.joined_at) order by c.joined_at) as accounts
      from (
        select 'Same PAN' as reason, upper(trim(k.pan_number)) as value, k.consultant_id from kyc_details k where coalesce(k.pan_number, '') <> ''
        union all
        select 'Same bank account', regexp_replace(k.account_number, '\s', '', 'g') || ' · ' || upper(coalesce(k.ifsc, '')), k.consultant_id from kyc_details k where coalesce(k.account_number, '') <> ''
        union all
        select 'Same UPI', lower(k.upi_id), k.consultant_id from kyc_details k where coalesce(k.upi_id, '') <> ''
        union all
        select 'Same email', lower(c.email), c.id from consultants c where coalesce(c.email, '') <> ''
        union all
        select 'Same name + Aadhaar last 4', lower(regexp_replace(c.full_name, '\s+', ' ', 'g')) || ' · ' || k.aadhaar_last4, c.id
          from consultants c join kyc_details k on k.consultant_id = c.id where coalesce(k.aadhaar_last4, '') <> ''
      ) d
      join consultants c on c.id = d.consultant_id
      left join consultants s on s.id = c.sponsor_id
     group by reason, value
    having count(*) > 1) g);
end $$;
revoke execute on function admin_duplicate_accounts() from anon;


-- ============================================================ 20261216000013_packages_login_only.sql
-- Package totals carry prices, so only signed-in users can read them.
revoke execute on function list_packages() from public, anon;
grant execute on function list_packages() to authenticated;


-- ============================================================ 20261216000014_demo_kit_dve_details.sql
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


-- ============================================================ 20261217000015_place_after_kyc.sql
-- Tree positions go only to verified consultants, and sign-ups that never submit KYC are removed.

alter table consultants add column if not exists join_leg text check (join_leg in ('A', 'B'));
comment on column consultants.join_leg is 'Team chosen at sign-up; used when the consultant is placed after KYC approval';

insert into settings (key, value, label) values
  ('unverified_purge_days', '7', 'Remove sign-ups that have not submitted KYC after this many days (0 = never)')
on conflict (key) do nothing;

create or replace function public.handle_new_auth_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    select id into v_sponsor from sponsor_lookup(m->>'sponsor_code');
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

  -- only the company root is placed straight away; everyone else gets a place in the tree
  -- when their KYC is approved, so unverified sign-ups never take a position
  if v_sponsor is null then
    perform place_consultant(v_id, null, null);
  else
    update consultants set join_leg = nullif(upper(m->>'leg'), '') where id = v_id;
  end if;

  if v_sponsor is not null then
    perform notify(v_sponsor, 'New team member',
      coalesce(m->>'full_name', 'A new consultant') || ' joined your team.', jsonb_build_object('route', '/team'));
  end if;
  return new;
end $function$;

-- place in the tree the moment the account becomes active
create or replace function place_on_activation() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'active' and new.parent_id is null and new.sponsor_id is not null
     and (tg_op = 'INSERT' or old.status is distinct from 'active') then
    perform place_consultant(new.id, new.sponsor_id, new.join_leg);
  end if;
  return new;
end $$;

drop trigger if exists consultants_place_on_activation on consultants;
create trigger consultants_place_on_activation after insert or update of status on consultants
  for each row execute function place_on_activation();

-- daily clean-up of sign-ups that never submitted KYC
create or replace function purge_unverified() returns int
language plpgsql security definer set search_path = public, auth as $$
declare
  v_days int := coalesce(setting_num('unverified_purge_days', 7), 7)::int;
  r record;
  n int := 0;
begin
  if v_days <= 0 then return 0; end if;
  for r in
    select c.id, c.user_id, c.code, c.phone from consultants c
     where c.status = 'pending' and c.parent_id is null and c.sponsor_id is not null
       and c.kyc_status in ('not_submitted', 'rejected')
       and c.joined_at < now() - make_interval(days => v_days)
       and not exists (select 1 from consultants x where x.sponsor_id = c.id)
       and not exists (select 1 from orders o where o.consultant_id = c.id)
       and not exists (select 1 from quotes q where q.consultant_id = c.id)
       and not exists (select 1 from earnings e where e.consultant_id = c.id or e.from_consultant_id = c.id)
       and not exists (select 1 from points_ledger p where p.consultant_id = c.id)
  loop
    delete from consultants where id = r.id;
    if r.user_id is not null then delete from auth.users where id = r.user_id; end if;
    perform log_action('consultant.purge_unverified', 'consultants', r.id::text, jsonb_build_object('code', r.code, 'phone', r.phone));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function purge_unverified() from public, anon, authenticated;

do $$ begin
  perform cron.unschedule('ra-purge-unverified');
exception when others then null; end $$;
select cron.schedule('ra-purge-unverified', '30 21 * * *', $q$ select public.purge_unverified(); $q$);

-- Supabase saves app_metadata a moment after the login row is created, so a company root made
-- from the admin panel is picked up on that second write.
drop trigger if exists on_auth_user_root_flag on auth.users;
create trigger on_auth_user_root_flag after update of raw_app_meta_data on auth.users
  for each row
  when (new.raw_app_meta_data->>'company_root' = 'true'
        and (old.raw_app_meta_data->>'company_root') is distinct from 'true')
  execute function public.handle_new_auth_user();

-- a company-root login made before this fix has no consultant behind it: remove it so the
-- company root can be created again from the admin panel with the same mobile number
delete from auth.users a
 where a.raw_app_meta_data->>'company_root' = 'true'
   and not exists (select 1 from public.consultants c where c.user_id = a.id);


-- ============================================================ 20261219000016_dp_markup_points_due.sql
-- DP from DVE's price plus one markup %, and RB Points that can go below zero when the
-- super admin gives points on credit.

insert into settings (key, value, label) values
  ('dp_basis', '"mrp_discount"', 'How DP is worked out: dve_markup = DVE price + markup %, mrp_discount = MRP minus discount %'),
  ('dp_markup_percent', '20', 'DP = DVE price plus this %')
on conflict (key) do nothing;

-- DP, first match wins:
--   fixed DP on the product
--   product DP discount % (MRP minus %)
--   dve_markup: DVE price (GST included) + dp_markup_percent, never above MRP
--               (products without a DVE price use the DVE settlement % of MRP)
--   mrp_discount: MRP minus b2b_dp_discount_percent
create or replace function product_dp(p products) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
    p.dp,
    case when p.dp_discount_percent is not null
         then round(p.mrp * (1 - p.dp_discount_percent / 100)) end,
    case when coalesce(setting('dp_basis') #>> '{}', 'mrp_discount') = 'dve_markup'
         then least(p.mrp, round(
                coalesce(p.dve_cost_price * case when coalesce((setting('dve_settlement')->>'gst_extra')::boolean, false)
                                                 then 1 + p.gst_rate / 100 else 1 end,
                         p.mrp * coalesce((setting('dve_settlement')->>'percent')::numeric, 65) / 100)
                * (1 + setting_num('dp_markup_percent', 20) / 100))) end,
    round(p.mrp * (1 - setting_num('b2b_dp_discount_percent', 15) / 100)));
$$;

-- super admin can take a balance below zero; a minus balance is the amount the consultant owes
create or replace function admin_points_entry(p_consultant uuid, p_amount numeric, p_via text default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  c   consultants%rowtype;
  bal numeric;
begin
  if not is_super_admin() then raise exception 'Only the super admin can add or remove RB Points'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'Enter an amount'; end if;
  if abs(p_amount) > 10000000 then raise exception 'Amount is too large'; end if;
  if p_amount < 0 and nullif(trim(p_note), '') is null then
    raise exception 'Add a note saying why the points are deducted';
  end if;
  select * into c from consultants where id = p_consultant for update;
  if not found then raise exception 'Consultant not found'; end if;

  insert into points_ledger (consultant_id, amount, kind, collected_via, note, created_by)
  values (c.id, round(p_amount, 2), case when p_amount > 0 then 'admin_credit' else 'admin_debit' end,
          nullif(trim(p_via), ''), nullif(trim(p_note), ''), auth.uid());
  bal := points_balance(c.id);

  perform notify(c.id,
    case when p_amount > 0 then 'RB Points added' else 'RB Points deducted' end,
    case when p_amount > 0
      then fmt_points(p_amount) || ' RB Points were added to your wallet' || coalesce(' (' || nullif(trim(p_via), '') || ')', '') || '.'
      else fmt_points(-p_amount) || ' RB Points were deducted from your wallet: ' || trim(p_note) || '.'
           || case when bal < 0 then ' Amount due: ₹' || fmt_points(-bal) || '.' else '' end end,
    jsonb_build_object('route', '/points'));
  perform log_action('points.' || case when p_amount > 0 then 'credit' else 'debit' end, 'consultants', c.id::text,
                     jsonb_build_object('amount', p_amount, 'via', p_via, 'note', p_note, 'balance', bal));
  return jsonb_build_object('balance', bal);
end $$;

-- BV worked out on prices with GST included (tick in Settings), B2B BV at 40% of DP
insert into settings (key, value, label) values
  ('bv_includes_gst', 'true', 'BV is worked out on prices including GST')
on conflict (key) do nothing;
update settings set value = '40' where key = 'b2b_bv_percent' and value::text = '50';

create or replace function product_bv(p products, p_plan plan_type) returns numeric
language sql stable security definer set search_path = public as $$
  select case p_plan
    when 'B2B' then coalesce(p.bv_b2b, round(product_dp(p)
                    / case when coalesce((setting('bv_includes_gst') #>> '{}')::boolean, true) then 1 else 1 + p.gst_rate / 100 end
                    * coalesce(p.b2b_bv_percent, setting_num('b2b_bv_percent', 40)) / 100))
    else coalesce(p.bv_b2c, round(p.mrp
                    / case when coalesce((setting('bv_includes_gst') #>> '{}')::boolean, true) then 1 else 1 + p.gst_rate / 100 end
                    * coalesce(p.b2c_bv_percent, setting_num('b2c_bv_percent', 5)) / 100))
  end;
$$;


-- ============================================================ 20261219000017_quotes_at_mrp.sql
-- Client quotes always show MRP. A B2B order from a quote is billed to the consultant at DP
-- and delivered to the client's site.

CREATE OR REPLACE FUNCTION public.save_quote(p_id uuid, p_plan plan_type, p_items jsonb, p_client jsonb, p_package text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
          v_price := p.mrp;  -- clients are always quoted at MRP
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
      v_price := p.mrp;  -- clients are always quoted at MRP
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
end $function$;

CREATE OR REPLACE FUNCTION public.convert_quote(p_id uuid, p_payment jsonb, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  q    quotes%rowtype;
  res  jsonb;
  v_items jsonb;
  me   consultants%rowtype;
begin
  select * into q from quotes where id = p_id and consultant_id = my_consultant_id() for update;
  if not found then raise exception 'Quote not found'; end if;
  if q.order_id is not null then
    return jsonb_build_object('duplicate', true) || (select to_jsonb(o) from orders o where o.id = q.order_id);
  end if;
  select jsonb_agg(jsonb_build_object('product_id', product_id, 'qty', qty)) into v_items
    from (select product_id, sum(qty) as qty from quote_items where quote_id = q.id group by product_id) s;

  -- B2C: the client buys at MRP and is invoiced directly.
  -- B2B: the consultant buys at DP, so the invoice is made out to the consultant and only
  --      the delivery goes to the client's site; the client never sees the dealer price.
  if q.plan = 'B2B' then
    select * into me from consultants where id = q.consultant_id;
    res := create_order(q.plan, v_items,
      jsonb_build_object('name', me.full_name || ' (' || me.code || ')', 'phone', me.phone, 'email', me.email,
                         'address', concat_ws(', ', me.city, me.state),
                         'notes', 'From quote ' || q.quote_no || ' for ' || q.client_name),
      p_idempotency_key, p_payment);
  else
    res := create_order(q.plan, v_items,
      jsonb_build_object('name', q.client_name, 'phone', q.client_phone, 'email', q.client_email,
                         'address', concat_ws(', ', q.billing_address, q.city, q.state, q.pincode),
                         'gstin', q.client_gstin, 'notes', 'From quote ' || q.quote_no),
      p_idempotency_key, p_payment);
  end if;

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
end $function$;


-- ============================================================ 20261219000018_technology_fee.sql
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


-- ============================================================ 20261219000019_public_mrp.sql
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

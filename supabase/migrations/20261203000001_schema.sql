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

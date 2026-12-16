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

-- logins already flagged as company root that have no consultant yet
do $$
declare u record;
begin
  for u in select a.id from auth.users a
            where a.raw_app_meta_data->>'company_root' = 'true'
              and not exists (select 1 from public.consultants c where c.user_id = a.id)
              and not exists (select 1 from public.consultants c where c.depth = 0 and c.sponsor_id is null and c.parent_id is null)
  loop
    update auth.users set raw_app_meta_data = raw_app_meta_data - 'company_root' where id = u.id;
    update auth.users set raw_app_meta_data = raw_app_meta_data || '{"company_root": "true"}' where id = u.id;
    update public.consultants set status = 'active', activated_at = now() where user_id = u.id and status = 'pending';
  end loop;
end $$;

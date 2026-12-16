-- Prices only for signed-in consultants, and rules that stop people from sponsoring themselves
-- through extra accounts. Safe to run more than once.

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
   where (c.code = upper(trim(p_code)) or c.phone = right(regexp_replace(coalesce(p_code, ''), '[^0-9]', '', 'g'), 10))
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
    if right(regexp_replace(coalesce(m->>'sponsor_code', ''), '[^0-9]', '', 'g'), 10) = v_phone then
      raise exception 'You cannot be your own sponsor';
    end if;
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

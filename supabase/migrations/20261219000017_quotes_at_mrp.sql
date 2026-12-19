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

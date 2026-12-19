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

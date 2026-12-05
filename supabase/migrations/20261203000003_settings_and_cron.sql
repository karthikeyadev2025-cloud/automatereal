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

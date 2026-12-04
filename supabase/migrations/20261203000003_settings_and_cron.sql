-- Real Automation : default compensation settings and scheduled jobs.
-- Every value here can be changed from the admin panel (Settings > Compensation plan).

insert into settings (key, value, label) values
  ('binary_percent',                 '10',     'Team matching income % of matched BV'),
  ('binary_weekly_cap',              '50000',  'Weekly cap on team matching income (Rs, 0 = no cap)'),
  ('carry_forward_max',              '0',      'Maximum carry forward per team (BV, 0 = unlimited)'),
  ('first_purchase_benefit_percent', '15',     'B2B Plan first purchase benefit %'),
  ('direct_sale_percent_b2b',        '10',     'Direct product sale earning on B2B orders (% of taxable value)'),
  ('direct_sale_percent_b2c',        '12',     'Direct product sale earning on B2C orders (% of taxable value)'),
  ('b2c_level_percents',             '[5, 3, 2, 1, 1]', 'B2C level income % by sponsor level'),
  ('tds_percent',                    '2',      'TDS deducted on payouts %'),
  ('admin_charge_percent',           '0',      'Admin / processing charge on payouts %'),
  ('min_payout',                     '500',    'Minimum balance for a payout (Rs)'),
  ('emi_max_claims',                 '60',     'Maximum EMI support claims per consultant'),
  ('auto_confirm_orders',            'false',  'Confirm orders without admin payment check'),
  ('activate_on_kyc',                'true',   'Activate pending consultants when KYC is approved'),
  ('support_contact',                '{"phone": "+917993775414", "whatsapp": "+917993775414", "email": "info@realautomation.in"}', 'Support contact shown in the app'),
  ('company',                        '{"name": "Real Automation Private Limited", "address": "1st Floor, Santosh Nagar, Opp. St. Ann''s Women''s College Road, Mehdipatnam, Hyderabad", "gstin": ""}', 'Company details on invoices')
on conflict (key) do nothing;

-- Scheduled jobs (needs the pg_cron extension: Dashboard > Database > Extensions > pg_cron)
create extension if not exists pg_cron;

-- Monday 00:30 IST : close the previous Monday-Sunday week
select cron.schedule('ra-weekly-close', '0 19 * * 0', $$ select public.close_week(null); $$);

-- 2nd of every month 06:00 IST : create EMI support claims for the previous month
select cron.schedule('ra-monthly-emi', '30 0 2 * *', $$ select public.generate_emi_claims(null); $$);

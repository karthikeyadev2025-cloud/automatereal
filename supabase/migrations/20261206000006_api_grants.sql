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

-- Package totals carry prices, so only signed-in users can read them.
revoke execute on function list_packages() from public, anon;
grant execute on function list_packages() to authenticated;

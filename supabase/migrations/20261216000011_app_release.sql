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

-- issue-12: kill switch for the per-peer NAN data path in group mode.
-- Read by the app from the cached remote_config map before a join
-- (GroupRepository, `nan_data_path_enabled` >= 0.5 => on). A missing key is
-- also off; this row only makes the default explicit and gives the owner one
-- place to flip it. Enable for the field A/B:
--   update public.remote_config set value = '1'::jsonb, updated_at = now()
--   where key = 'nan_data_path_enabled';
insert into public.remote_config (key, value)
values ('nan_data_path_enabled', '0'::jsonb)
on conflict (key) do nothing;

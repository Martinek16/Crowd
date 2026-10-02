-- issue-14: kill switch for the per-link guest ceilings on the host's Setup
-- page (excellent 20, good 12, poor/offline 8). Read from the cached
-- remote_config map; a MISSING key means ON (the owner asked for the caps), so
-- this row makes the default explicit and gives one place to pull it.
-- Pull it (every tier back on 20; the tier is still shown):
--   update public.remote_config set value = '0'::jsonb, updated_at = now()
--   where key = 'link_tier_caps';
insert into public.remote_config (key, value)
values ('link_tier_caps', '1'::jsonb)
on conflict (key) do nothing;

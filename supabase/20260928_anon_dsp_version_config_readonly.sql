-- 2026-09-28 — anon loses INSERT and UPDATE on dsp_version_config.
--
-- NOT APPLIED YET. The owner reviews this file before it runs.
--
-- Why: the anon key is compiled into every APK (`dart_defines/prod.json` →
-- SUPABASE_KEY), so it is public the moment a build leaves the building. Today
-- that key can INSERT and UPDATE `dsp_version_config`, which is the table the
-- whole fleet reads its DSP configuration from — anyone who decompiles an APK
-- can rewrite the light show for every user. `20260914_anon_privileges.sql`
-- deliberately kept that write path because the release app upserts the row;
-- this migration takes it back and moves config writing to a service-role key
-- that never ships (see "After this" below).
--
-- Both layers have to go, because either one alone still stops the write:
--   * the GRANT, handed back by 20260914_anon_privileges.sql §2;
--   * the two RLS policies from bootstrap.sql:1091-1092, which are written
--     `to public` — they cover anon, authenticated and every future role.
--     `service_role` bypasses RLS entirely, so dropping them costs it nothing.
--
-- What this breaks, precisely: `SupabaseService.upsertDspVersionConfig`
-- (lib/core/supabase_service.dart, called once per visualizer start from
-- visualizer_screen.dart:1061) will start failing with 42501. It is wrapped in
-- try/catch and only logs `upsertDspVersionConfig failed: …` at warning level,
-- so no session, no telemetry and no config READ is affected — `fetchDspVersionConfig`
-- and `fetchDspConfigV2` are SELECT and stay open.
--
-- The consequence to plan for: a new app version no longer creates its own
-- config row on first run. Someone has to insert the row for the next version
-- before or with the release, or the build runs on Dart defaults — which is the
-- failure mode already recorded in memory as "wrong config row". Put it in the
-- release checklist.
--
-- The side effect is a fix, not a cost: that upsert writes the DART DEFAULTS of
-- every column it names on every session start, so any value tuned by hand in
-- one of those columns was being reset by the next phone to open the app. The
-- workaround for that is still visible in `dsp_config` row 1, whose note reads
-- "published via v2 so upsertDspVersionConfig cannot revert it". After this
-- migration a hand-tuned column stays tuned.
--
-- `dsp_config` is untouched on purpose: anon has SELECT there and nothing else,
-- which is exactly right, and no write policy is to be added to it.

begin;

-- ── 1. Privilege ────────────────────────────────────────────────────────────
revoke insert, update on table public.dsp_version_config from anon;

-- ── 2. Policies (bootstrap.sql:1091-1092, both `to public`) ─────────────────
drop policy if exists "anon insert dsp_version_config" on public.dsp_version_config;
drop policy if exists "anon update dsp_version_config" on public.dsp_version_config;

-- Reading stays exactly as it was — the app must fetch its row at every start.
--   policy "anon read dsp_version_config" ... for select to public using (true)

commit;

-- ── Verify (run as anon, e.g. with the APK's key) ───────────────────────────
--   select count(*) from dsp_version_config;               -- still works
--   update dsp_version_config set notes = notes            -- 0 rows / 42501
--    where app_version = '1.6.7';
--
-- ── Rollback ────────────────────────────────────────────────────────────────
-- begin;
--   grant insert, update on table public.dsp_version_config to anon;
--   create policy "anon insert dsp_version_config" on public.dsp_version_config
--     for insert to public with check (true);
--   create policy "anon update dsp_version_config" on public.dsp_version_config
--     for update to public using (true);
-- commit;

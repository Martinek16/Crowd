-- 1.4.4 config row — 2026-07-31
--
-- fetchDspVersionConfig() looks the row up by AppInfo.version, so a build with
-- no matching row reads NOTHING and every key silently falls back to its
-- compile-time default. That is how the 1.3.0 -> 1.3.1 carry-over was lost
-- (bc_bias, ugoff — see DSP_MODULES.md), so the row is copied wholesale rather
-- than re-listing keys.
--
-- 1.4.4 carries the same values as 1.4.3. What changed is code, not config:
--   * warm-up hold and settle-stride removed (no correct release signal;
--     the proposed replacement was simulated on six sessions and rejected)
--   * learned_state + oct telemetry added
--   * DspLearner takes 3x steps while the device is cold (~3 sessions to
--     converge instead of ~10), bounded by the existing inner band and the
--     regret brake
--   * compile-time defaults for native_osf_beat_thresh (0.70 -> 0.55) and
--     native_adaptive_osf_floor (0.35 -> 0.28) aligned with what this table has
--     shipped for months, so a first launch with no network is no longer a
--     materially worse detector than every other session
--
-- Apply BEFORE installing a 1.4.4 build.

insert into public.dsp_version_config
  select (r).* from (
    select r from public.dsp_version_config r where app_version = '1.4.3'
  ) s
  where not exists (
    select 1 from public.dsp_version_config where app_version = '1.4.4'
  );

update public.dsp_version_config
  set app_version = '1.4.4'
  where app_version = '1.4.3' and false; -- no-op marker; row is stamped below

update public.dsp_version_config
  set first_seen_at = now()
  where app_version = '1.4.4' and first_seen_at is null;

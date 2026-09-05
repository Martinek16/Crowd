-- 2026-08-14 — restore bpm_range_min = 80 on 1.4.7 and make it stick.
--
-- The bug. SupabaseService.upsertDspVersionConfig (supabase_service.dart:237)
-- writes compile-time DSP constants into dsp_version_config on EVERY session
-- start, and 'bpm_range_min': BeatDetector.kMinBpm is one of them. That column
-- stopped being a passive record on 2026-07-30, when it became a live
-- remote-tunable key (beat_detector.dart:693) — so an updating upsert reverts
-- fleet tuning to the compile-time default on every run.
--
-- Observed: the 1.4.7 row was created 08:32 as a %ROWTYPE copy of 1.4.6 and
-- verified at 80.0. Session 6e2dcc01 started 08:44. The column now reads 40.0,
-- which is BeatDetector.kMinBpm. Fetch and upsert are both fired unawaited at
-- session start, so it is not knowable whether 6e2dcc01 itself read 80 or 40 —
-- but every session after it would read 40.
--
-- Two-part fix:
--   1. Code: the upsert is now insert-only (ignoreDuplicates: true). Needs a
--      rebuild, so it does not protect the 1.4.7+36 APK already in the field.
--   2. This migration: restore the column AND publish the same value through
--      dsp_config v2 (JSONB), which is merged AFTER the per-version columns
--      (visualizer_screen.dart:839) and is therefore immune to the upsert.
--      This is what protects tonight's session on the existing build.
--
-- Value unchanged on purpose: 80.0 is what the 1.4.7 row was cut with and what
-- we believe the build was tested against. Dropping to 40 would be a third
-- untested lever on the same day — not now.
--
-- REVERT: update public.dsp_version_config set bpm_range_min = 40.0
--         where app_version = '1.4.7';
--         update public.dsp_config set active = false
--         where params ? 'bpm_range_min';

update public.dsp_version_config
set bpm_range_min = 80.0
where app_version = '1.4.7';

insert into public.dsp_config
  (min_app_version, schema_version, rollout_pct, active, params, note)
values
  ('1.4.7', 1, 100, true, '{"bpm_range_min": 80}'::jsonb,
   'bpm_range_min floor, published via v2 so upsertDspVersionConfig cannot '
   'revert it on the 1.4.7+36 build');

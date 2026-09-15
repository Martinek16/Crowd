-- Phase 4: the start-up runs in the same band as the settled cadence (spec 4.2-b
-- on the live path).
--
-- Every damper on the live swap path requires a LOCKED clock: the phase guard,
-- the colour fold and the downbeat anchor all test it. Before the lock there is
-- nothing between a FIRE and a colour swap, so the colour runs at one swap per
-- fired beat; at the instant of the lock three dampers engage at once and the
-- cadence steps down. That step is what the owner sees as "at the start it
-- swapped on every beat, then it shifts".
--
-- se_startup_band = 1 floors the colour stride, while UNLOCKED only, into the
-- same band the settled path uses (se_stride_band_min_ms, 560 ms). It only ever
-- raises the stride, it does nothing at all without a tempo, and it stops at the
-- lock. Dart default OFF; NULL leaves it off.
--
-- It does NOT remove the whole step, and is not meant to: the settled cadence is
-- 3.0-4.0 beats because the phase guard parks 40 % of the decisions, and a
-- start-up that imitated that would be imitating the defect the grid exists to
-- remove.

alter table public.dsp_version_config
  add column if not exists se_startup_band double precision;

comment on column public.dsp_version_config.se_startup_band is
  'Start-up colour cadence floored into the settled band (se_stride_band_min_ms) while the beat clock is unlocked. Raises the stride only, no-op without a tempo, released at lock. Dart default OFF; NULL leaves it off.';

-- No UPDATE. The flag stays off until the shadow run says whether the step is
-- still there once the grid owns the cadence.

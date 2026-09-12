-- Close the tempo dwell guard's bypass on the Dart source — 2026-09-12
--
-- The guard holds a >=25 % tempo change for ~2.5 s before it propagates, unless
-- the smoothed confidence clears a hard-coded 0.45, in which case it passes in
-- one frame. That bar was calibrated against the NATIVE PLL, whose windowed
-- confidence EMA lives at 0.14-0.29 (see the guard block in audio_analyzer.dart
-- and the v1.2.5 session 56e1b34a note) — on that source the bypass really was
-- the exception.
--
-- Session 3dda6199 (1.5.0, 1371 s, 137 windows, 91 % locked) ran at src_nat
-- 0.125: the Dart IOI detector was the tempo source, and its confidence
-- plateaus at 0.85 while locked. Measured consequence:
--   dwl_hold    705 frames
--   dwl_commit    1
--   dwl_byp      17
--   bpm_jump     32 (1.4/min) at average confidence 0.81
--
-- And the jumps are not an octave or subdivision problem, so nothing else was
-- ever going to catch them:
--   near 2.0   0 of 32
--   near 1.5  10 of 32
--   1.15-1.40 19 of 32   <- non-harmonic re-pick, unfoldable by design
-- TempoOctaveArbiter already covers the 3:2 family (factors 1/2, 2, 2/3, 3/2,
-- 1/3, 3) and is enabled; it is not the gap. The guard that exists for exactly
-- this failure has simply been open ever since the source moved to Dart.
--
-- aa_dwell_bypass_conf makes the bar remote-tunable, clamped [0.30, 1.0]. The
-- Dart default stays 0.45, so the key is inert until set and the flag-off
-- behaviour is bit-exact.
--
-- A/B expectation: bpm_jump falls sharply, dwl_byp toward 0, dwl_commit rises.
-- swaps/beat, sphase and blocks.rf must not move at all — this touches the
-- tempo, not the cadence. Kill it if the grid visibly lags a song change by
-- more than the ~2.5 s dwell, or if lock_lost findings increase.
--
-- Revert: update public.dsp_version_config set aa_dwell_bypass_conf = 0.45
--         where app_version = '1.5.1';   -- or null, same effect
alter table public.dsp_version_config
  add column if not exists aa_dwell_bypass_conf double precision;

update public.dsp_version_config
  set aa_dwell_bypass_conf = 0.95
  where app_version = '1.5.1';

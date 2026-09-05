-- toa_enabled=1 + se_color_anchor_downbeat=1 — 2026-08-05
--
-- B arms for the two cadence levers, from the 1.4.4 telemetry review
-- (16 sessions / ~17 h, single device SM-G780G, 2026-08-01..08-04):
--
--  * 268 bpm_jump findings (~16/h). Jump ratios cluster at 1.4-1.75
--    (3:2 and 5:3 families), NOT 2:1 — and TempoOctaveArbiter, which folds
--    exactly these families with time hysteresis, has been sitting dark
--    (toa_enabled null -> Dart default off). Longest session dda893f4
--    flapped 71.6<->107-119 BPM all night with lock at 0.98.
--  * Cadence class (every-beat / every-other / sparse) changes between
--    consecutive locked 10 s windows in ~45 % of windows -> the visible
--    "colour cadence keeps changing" complaint.
--
-- toa_enabled=1: works on the CURRENT APK (arbiter shipped ~1.2.x).
--   A/B expectation: bpm_jump findings/h down, cadence-class switch rate
--   down from ~45 %. Lock/goff must not degrade (arbiter only folds
--   family candidates; non-family tempo changes pass through).
--   TOA tuning params stay null -> compiled defaults (tol .06, hold 8 s,
--   refractory 30 s) — enable is the only lever pulled today.
--
-- se_color_anchor_downbeat=1: NEEDS an APK built after 2026-08-03 (the
--   Dart flag reader is only in the working tree). Harmless meanwhile —
--   unknown key is simply not read. Once live: cov_reg up toward ~0.9,
--   swaps/min down ~1/3 at mid tempo; off_mean/sphase/lock must NOT move.
--
-- Revert (independently):
--   update public.dsp_version_config set toa_enabled = null
--     where app_version = '1.4.4';
--   update public.dsp_version_config set se_color_anchor_downbeat = 0
--     where app_version = '1.4.4';

update public.dsp_version_config
  set toa_enabled = 1,
      se_color_anchor_downbeat = 1
  where app_version = '1.4.4';

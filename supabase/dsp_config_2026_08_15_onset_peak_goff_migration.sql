-- goff measured at the onset PEAK instead of the detector threshold — 2026-08-15
--
-- goff drives AdaptiveFireLead and GridPhaseBias, and it has always been
-- sampled on the gated-onset rising edge: the frame where the onset envelope
-- first crosses 0.5. That crossing is not a property of the music. It moves
-- with the detector threshold and with AutoGain normalisation, so a louder or
-- sharper passage timestamps the same physical attack earlier and a soft one
-- later.
--
-- Measured across sessions:
--   corr(goff, avg_thresh) = -0.707 (dbe92709) and -0.630 (d02e5897)
--   corr(goff, avg_rms)    ~ -0.09
--   emitted fire lead swings 11-85 ms inside a single session
--   per-session mean swap offset lands between -58.5 and +16.1 ms on the SAME
--   device (1.4.7 swap_quality, 14 sessions)
-- A constant device latency cannot produce that spread; the measurement itself
-- is the moving part, which is why loopback calibration (a constant term)
-- cannot fix it.
--
-- The PEAK of the same envelope is threshold-free: raising the gate moves the
-- crossing but not where the attack tops out. OnsetPeakGoff watches the
-- envelope through the onset event, finds the local maximum and reports the
-- grid distance there. The vertex of the parabola through the three samples
-- around the maximum gives the sub-frame position, so the resolution is no
-- longer capped at one analyser frame (10-20 ms, and device dependent).
--
-- Verified in test/audio/onset_peak_goff_test.dart: the same attack shape seen
-- through a 0.75x gain moves the legacy rising-edge sample by a full frame
-- while the peak sample stays within 1 ms.
--
-- A/B expectation: goff decorrelates from avg_thresh; the fire-lead swing
-- inside a session shrinks; swap off_mean stops wandering between sessions on
-- the same device. Beat/lock/bpm telemetry unchanged - this only changes where
-- the offset is measured, not the grid.
-- Kill switch: opg_enabled = 0 (the legacy rising edge feeds the loop again).

alter table public.dsp_version_config
  add column if not exists opg_enabled double precision,
  add column if not exists opg_max_lag_frac double precision;

comment on column public.dsp_version_config.opg_enabled is
  'Sample goff at the onset envelope peak (parabolic sub-frame vertex) instead of the 0.5 threshold crossing. Dart default 0 = legacy rising edge.';
comment on column public.dsp_version_config.opg_max_lag_frac is
  'How long after the onset edge a peak may arrive, as a fraction of the beat; past it the strongest frame so far is reported uninterpolated so a plateau cannot starve the lead loop. Dart default 0.15, clamped 0.02-0.5.';

-- Dart default is 0 (legacy); 1.4.7 runs the B arm from the next build.
update public.dsp_version_config set
    opg_enabled = 1
  where app_version = '1.4.7';

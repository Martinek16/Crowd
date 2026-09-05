-- Let the measured input latency through when the HAL reports none — 2026-08-15
--
-- Owner report: the show "zamuja in ni tocen" while goff telemetry looks fine.
-- goff is structurally blind to a constant pipeline delay (grid and onsets
-- shift together), so the only place it can be corrected is the loopback
-- self-calibration -> SwapEffect.calibrationLatencyLeadMs.
--
-- First field run of that calibration (SM-G780G, repeated, 10/12 clicks kept):
--   measured correction ~252 ms, HAL input latency not reported
-- The live pipeline compensates by the HAL estimate, so an unreported latency
-- is carried in full: the fires land ~a quarter second after the sound. That
-- matches the measured swap-phase histogram (two humps ~200 ms apart, only
-- 50-68 % of swaps within +/-65 ms of the beat).
--
-- calibrationLatencyLeadMs was clamped at 150 ms, so such a device would have
-- had 100 ms of its own measurement silently discarded. se_lat_cal_max_ms
-- raises that ceiling; the clamp now happens where the value is used, so the
-- ceiling and the stored measurement may arrive in any order.
--
-- Only devices that have actually run the calibration are affected — the
-- stored offset is 0 everywhere else, and se_lat_cal_enabled = 0 still kills
-- the whole term.
--
-- A/B expectation: on a calibrated device, sphase concentrates in bins 0/7
-- (share within +/-65 ms of the beat rises), goff is unchanged by design.
-- Kill switch: se_lat_cal_max_ms = 150 (legacy ceiling) or
-- se_lat_cal_enabled = 0 (drops the correction entirely).

alter table public.dsp_version_config
  add column if not exists se_lat_cal_max_ms double precision;

comment on column public.dsp_version_config.se_lat_cal_max_ms is
  'Ceiling in ms for the loopback-measured fire-lead correction. Dart default 150 = legacy; clamped 0..400.';

-- Dart default is 150 (legacy); 1.4.7 runs the B arm from the next build.
update public.dsp_version_config set
    se_lat_cal_max_ms = 300
  where app_version = '1.4.7';

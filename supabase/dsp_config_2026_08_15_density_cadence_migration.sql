-- Colour cadence from measured note density, not from tempo — 2026-08-15
--
-- Owner report (Für Elise remix, session cbaf02cf): the track opens with solo
-- piano and "preveč spreminja in utripa ... bolje da spreminja na tempo kot na
-- beat". The colour swapped once per beat for the whole two-minute intro,
-- which on a stream of sixteenths reads as flicker, while the very same
-- one-per-beat cadence is correct in the drum sections that follow.
--
-- Tempo does not separate the two passages (both sit near 100 BPM). Note
-- density does. Gated onsets per beat, measured per 10 s window in cbaf02cf:
--   piano intro   t=20–220 s   2.9 – 6.4   (median ~3.6)
--   drum sections t=280–880 s  0.4 – 1.6
--
-- se_density_cadence takes the colour stride off that measurement instead of a
-- tempo threshold: the largest bar subdivision (1, 2, 4) that fits under the
-- running onsets-per-beat, walked one level at a time with a hysteresis band
-- and a dwell time so the cadence cannot flap. Dense material widens the
-- cadence by itself; a backbeat leaves it at every beat. Nothing is keyed on a
-- tempo constant or a genre, so it adapts to material we have never seen.
--
-- Measured in test/features/visualizer/density_cadence_wiring_test.dart,
-- 60 beats at 100 BPM:
--   5 onsets/beat (piano)   57 swaps legacy → 21 with the flag
--   1 onset/beat  (drums)   unchanged within 3 swaps
--
-- A/B expectation: swaps per beat drops toward 0.25–0.5 during dense passages
-- and stays near 1.0 during sparse ones; bpm/lock telemetry unchanged.
-- Kill switch: se_density_cadence = 0. Knobs if the cadence reacts too slowly
-- (raise se_density_alpha) or hunts between strides (raise the hysteresis or
-- the dwell).

alter table public.dsp_version_config
  add column if not exists se_density_cadence double precision,
  add column if not exists se_density_alpha double precision,
  add column if not exists se_density_hysteresis double precision,
  add column if not exists se_density_dwell_ms double precision;

comment on column public.dsp_version_config.se_density_cadence is
  'Colour stride from measured gated onsets per beat (1/2/4 bar subdivisions) instead of a tempo threshold. Dart default 0 = legacy.';
comment on column public.dsp_version_config.se_density_alpha is
  'EMA weight per beat for the onsets-per-beat measurement. Dart default 0.15, clamped 0.01–1.0.';
comment on column public.dsp_version_config.se_density_hysteresis is
  'Dead band around a stride level, in onsets per beat. Dart default 0.35, clamped 0–1.5.';
comment on column public.dsp_version_config.se_density_dwell_ms is
  'Minimum time a stride holds before the next change. Dart default 3000, clamped 0–20000.';

-- Dart default is 0 (legacy); 1.4.7 runs the B arm from the next build.
update public.dsp_version_config set
    se_density_cadence = 1
  where app_version = '1.4.7';

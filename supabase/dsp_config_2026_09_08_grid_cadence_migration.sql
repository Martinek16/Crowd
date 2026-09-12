-- Basic effect: colour on the tempo, once, without a flash (2026-09-08).
--
-- Three levers, each default-OFF in Dart, each with its own revert line.
-- Motivation measured on 1.4.9 (three 2026-09-07 sessions, 28 049 locked
-- beats, median 124 BPM): 1.23 swaps/s + 1.14 brightness pulses/s = 2.37
-- visual events/s, one every 0.42 s. The colour cadence knobs only ever moved
-- the first term, which is why every attempt to slow the show down failed.
--
--   se_hold_pulse    1 = a withheld colour still fires a full-amplitude
--                    brightness pulse (the 1.4.9 behaviour, and the flash the
--                    owner reports). 0 = the colour is simply held.
--                    Dart default 1 → live behaviour is unchanged until set.
--
--   se_grid_commit   1 = while locked, a ColorMetronome swap is parked and
--                    committed on the next GRID EDGE instead of on the chain's
--                    lead-shifted `due`. 97 % of colours commit on that path
--                    and 27 % of them landed in the middle half of the beat,
--                    44 % more than 60 ms late. Reuses the parked phase-guard
--                    machinery, so the never-freeze expiry still applies.
--                    Parked swaps count as blocks.gc and land on path 'cg'.
--
--   cm_target_ms     wanted wall-clock interval between colour swaps. The
--                    stride becomes round(target / beat) clamped 1–4 and the
--                    tempo band, the quiet-room floor, the weak-evidence floor
--                    and the acceleration burst all stop touching the rate.
--                    A breakdown (cm_break_stride) and the watchdog clamp are
--                    still respected. 0 = keep the four-rule stack.
--
-- Expected in the A/B, read from the new beat_sample fields (ev_s, ev_beat,
-- gap_p50, gap_p05, grid_frac, off_p50) and the report's `visual` section:
--   ev_s      2.37 -> ~1.0        grid_frac  -> >= 0.9
--   off_p50   -> <= 40 ms         pulses     -> ~0 while locked
--   freeze_escapes must stay 0; blocks.gc appears, blocks.pg goes to ~0.

alter table public.dsp_version_config
  add column if not exists se_hold_pulse  double precision,
  add column if not exists se_grid_commit double precision,
  add column if not exists cm_target_ms   double precision;

comment on column public.dsp_version_config.se_hold_pulse is
  'Unified swap path: 1 = a withheld colour still fires a full-amplitude brightness pulse (1.4.9 behaviour), 0 = the colour is held quietly. Dart default 1.';

comment on column public.dsp_version_config.se_grid_commit is
  'Unified swap path: 1 = while locked, park the ColorMetronome swap and commit it on the next grid edge instead of the chain lead-shifted due. Counted as blocks.gc, path cg. Dart default 0.';

comment on column public.dsp_version_config.cm_target_ms is
  'ColorMetronome: wanted wall-clock ms between colour swaps; stride = round(target/beat) clamped 1-4 and it replaces the tempo/quiet/weak/burst stride rules. Clamp 400-3000, 0 = off. Dart default 0.';

-- B arm for the next build. 1.4.9 is left untouched — it has no code for these.
-- update public.dsp_version_config
--    set se_hold_pulse = 0, se_grid_commit = 1, cm_target_ms = 1000
--  where app_version = '1.4.10';

-- Revert (one lever at a time):
--   update public.dsp_version_config set se_hold_pulse  = 1 where app_version = '1.4.10';
--   update public.dsp_version_config set se_grid_commit = 0 where app_version = '1.4.10';
--   update public.dsp_version_config set cm_target_ms   = 0 where app_version = '1.4.10';

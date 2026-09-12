-- Unified swap path: se_beat_refractory — one visual event per grid beat.
--
-- Measured over the three 2026-09-07 sessions (1.4.9, 28 049 locked beats,
-- median 124 BPM): swaps/s 1.23 + pulses/s 1.14 = 2.37 visual events/s
-- = 1.15 per beat, one every 0.42 s. The evidence path ('uc') and the
-- ColorMetronome ('cm') are independent controllers on one output, and every
-- swap the stride withholds still fires a full-amplitude brightness pulse, so
-- the cadence knobs cut colour changes without cutting the flash rate
-- (se_weak_stride: swaps/s -20 %, but visual events/s only -6 %).
--
-- This is the missing floor: after any visual event, the next one waits
-- se_beat_refractory beat intervals. Dart default 0 (dark launch), clamp
-- 0.0-1.0. Locked grid only. The never-freeze paths (watchdog, the chain's
-- anti-freeze max-hold, the post-silence restart) are exempt.
--
-- Expected in the A/B: visual events/s 2.37 -> ~1.4 at 0.9; swaps/beat roughly
-- unchanged; blocks.rf + blocks.rfp appear in beat_sample.

alter table public.dsp_version_config
  add column if not exists se_beat_refractory double precision;

comment on column public.dsp_version_config.se_beat_refractory is
  'Unified swap path: minimum gap between ANY two visual events (colour swap or brightness pulse), in beat intervals. Dart default 0 = off, clamp 0.0-1.0. Locked grid only; watchdog and anti-freeze max-hold exempt.';

-- B arm: one visual event per beat on 1.4.9.
update public.dsp_version_config set se_beat_refractory = 0.9 where app_version = '1.4.9';

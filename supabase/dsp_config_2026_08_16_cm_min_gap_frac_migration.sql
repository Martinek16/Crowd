-- ColorMetronome minimum swap gap (cm_min_gap_frac).
--
-- Owner report 2026-08-16: "prevec utripa .. se pravi da na drugo barvo
-- prestavi samo za moment" — the colour moves to another one and is gone again
-- within a fraction of a beat.
--
-- The metronome counts grid ticks, so it is only as even as the tick stream it
-- is fed. UnifiedBeatChain deduplicates its `due` flag with a refractory of
-- half a beat (unified_beat_chain.dart, `_lastDueMs`), which admits two ticks
-- 0.5 beat apart whenever the grid re-phases backwards — the gentle pull
-- toward BeatClock's phase is uncapped in the backward direction by design.
--
-- Measured, session 66ebfcf9 (1.4.8, 56 min, SM-G780G, 318 locked windows),
-- ticks per window against the window's own beat count (avg_bpm/6):
--
--   53 of 318 windows carry MORE ticks than beats, up to 1.65x
--   the worst windows are ~90 BPM with poor onset quality (bad 10.9 vs good
--   5.0 per window); the cleanest windows (clusters <= 2, no tempo change
--   between neighbours) sit at 0.92
--
-- A real drop mechanism cannot exceed 1.0, so the excess is extra ticks, not
-- missing ones — exactly the reported flicker.
--
-- cm_min_gap_frac is the shortest gap between two accepted ticks as a fraction
-- of the anchor (smoothed) beat. A tick inside the gap is discarded and does
-- NOT advance the bar phase — gating on the last accepted tick rather than the
-- last swap matters at stride >= 2, where a spurious tick on a withheld beat
-- would otherwise shift the whole pattern off the grid. Dart default 0 = off,
-- otherwise clamped to [0.50, 0.95].
--
-- 0.75 at 128 BPM = 352 ms: a genuine next beat (469 ms) always passes, a
-- half-beat re-phase (234 ms) never does. It cannot cause a freeze — the
-- longest it can extend a hold is one beat, far under the 7 s watchdog.
--
-- Expected on the B arm: windows with ticks/beat > 1.0 collapse from 53/318 to
-- ~0, swap_burst events go to 0, swaps/beat tightens onto 1.0, freeze % and
-- wd/tx stay at zero. If wd rises, the gap is eating real beats and 0.75 is
-- too wide.
--
-- Not addressed here: cm_slow_ms stays null (Dart default 400). 540 was tried
-- and reverted the same evening — it put the stride-2 knee at 120.8 BPM, below
-- everything the material plays, and it also woke the downbeat realign in
-- color_metronome.dart which is unreachable at stride 1.

alter table public.dsp_version_config
  add column if not exists cm_min_gap_frac double precision;

comment on column public.dsp_version_config.cm_min_gap_frac is
  'ColorMetronome: shortest gap between two accepted grid ticks as a fraction of the anchor beat. Ticks inside the gap are discarded and do not advance the bar phase. 0 = off, otherwise clamped to [0.50, 0.95]. Dart default 0.';

-- B arm: 1.4.9 is a clone of the 1.4.8 row (cm_enabled 1, cm_break_stride 1,
-- ms_break_strict 1, cm_slow_ms null) with the gap on.
update public.dsp_version_config set cm_min_gap_frac = 0.75 where app_version = '1.4.9';

-- Revert: update public.dsp_version_config set cm_min_gap_frac = 0 where app_version = '1.4.9';

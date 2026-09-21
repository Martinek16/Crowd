-- 2026-09-21 — `bc_half_phase_guard`. The first defence in BeatClock that asks
-- whether the PHASE, not the period, is half a beat wrong.
--
-- BUILT, DARK. NULL / 0 = byte-identical to today.
--
-- WHY IT DID NOT EXIST. BeatClock has three octave defences — TempoOctaveArbiter
-- (toa_*), HalfTempoGuard (htg_*), NativeOctaveGuard (noct_*) — and all three
-- answer the same question: is the period wrong. None answers the other one: is
-- the period right and the phase half a beat out. That failure is stable by
-- construction: on a half-beat lock every second onset still lands on a grid
-- beat, so the miss counter climbs at half rate and bc_miss_drifting (10) is
-- never reached. The clock stays on the wrong half for the whole session.
--
-- HOW IT WORKS. Two accumulators fed with the bass-weighted onset the clock
-- already computes (onsetStrength * spectralKickWeight — a treble transient
-- cannot vote): one for the +/-0.125-beat window around the grid beat, one for
-- the same window around grid + half a beat. Over a sliding 16-beat (4-bar)
-- window the kick has to win the on-grid bucket. If the off-grid bucket wins by
-- 1.5x for 2 consecutive windows, the phase is shifted by half a beat.
--
-- WHY IT CANNOT OSCILLATE. A flip needs two full windows of consistent
-- evidence; the accumulators are cleared on every flip; an 8 s refractory blocks
-- the next one; a window below a minimum energy casts no vote; leaving `locked`
-- clears everything. A correct flip removes its own evidence — the buckets swap
-- roles, so the next window sees the kick on-grid and the counter never re-arms.
--
-- A/B EXPECTATION: on hi-hat-heavy material the grid moves onto the kick
-- (goff distribution tightens, sphase bimodality collapses toward one mode).
-- Phase shifts per session must stay at 0-1. If swaps/beat or blocks.abs move,
-- or shifts per session exceed 1, the flag comes off.
--
-- Depends on bc_kick_weight_prelock > 0 to be useful: without it the clock does
-- not reach `locked` at all on this material, and the guard only runs locked.
--
-- Revert: bc_half_phase_guard = 0.
alter table dsp_version_config
  add column if not exists bc_half_phase_guard double precision;

comment on column dsp_version_config.bc_half_phase_guard is
  'Half-beat phase correction in BeatClock. 0/NULL = off (legacy: nothing ever '
  'corrects a half-beat phase error once locked). 1 = compare bass-weighted '
  'onset energy on the grid vs grid + 1/2 beat over 16-beat windows and shift '
  'the phase when the off-grid bucket wins 1.5x for 2 consecutive windows.';

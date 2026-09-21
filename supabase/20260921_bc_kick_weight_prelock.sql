-- 2026-09-21 — `bc_kick_weight_prelock`. The spectral kick weight starts
-- applying BEFORE the clock is locked, not only after.
--
-- BUILT, DARK. NULL / 0 = byte-identical to today.
--
-- WHAT IT IS. `spectralKickWeight` (audio_analyzer.dart:1363-1383) measures how
-- bass-dominant the current frame is and maps it to [0.45, 1.0]. beat_clock.dart
-- applied it to the onset that drives the phase pull only while `locked`:
--
--     effectiveOnset = locked ? onsetStrength * spectralKickWeight : onsetStrength
--
-- The grid phase, however, is decided in `searching` / `drifting`. So for the
-- whole lock-forming window a hi-hat louder than the kick presents its full
-- onset to the phase corrector, and once a phase is adopted nothing re-decides
-- it: on a half-beat lock every other onset still confirms, so the miss counter
-- never reaches bc_miss_drifting (10) and the clock never returns to searching.
--
-- WHAT THE VALUE MEANS. It is the pre-lock FLOOR the analyzer's [0.45, 1.0]
-- weight is remapped onto. 0.20 turns a pure-treble frame's weight into 0.20,
-- so an onset of 1.0 presents 0.20 — under bc_onset_thresh_searching (0.35) —
-- while a bass-dominant kick frame still presents its full 1.0. Clamped
-- 0.05-1.0; 1.0 is a no-op by construction.
--
-- MEASURED, AND WHAT IT DOES NOT FIX. Offline harness, 128 BPM, 16 start-phase
-- offsets per signal, 120 s each, warm-up 20 s discarded, live 1.6.3 config.
-- "phase OK" = median |grid - kick| <= 0.15 beat AND beat rate within 10 %
-- of the true tempo. "lk" = mean share of frames in `locked`.
--
--   signal                        live        live + 0.20
--   kick every beat               100 % lk 76   100 % lk 76
--   kick + accent on 1             94 % lk 68    94 % lk 68
--   kick + open hat on the "and"   38 % lk  0    38 % lk 70
--   kick + 16th hats               31 % lk  0    31 % lk 44
--   ...same, phone mic (band0 -12 dB, band1 -6 dB)
--   kick + open hat                94 % lk  0    94 % lk 69
--   kick + 16th hats                0 % lk  0    25 % lk 95
--
-- So it buys the LOCK STATE on hi-hat-dominant material, where the clock
-- previously never reached `locked` at any of the 16 offsets, and it does not
-- regress the two clean signals. It does NOT move the grid onto the kick: the
-- phase share is unchanged at 38 % / 31 %. Putting the grid on the downbeat
-- needs a second, different lever — this one is a prerequisite, not the fix.
--
-- A/B EXPECTATION: locked share up on dense-percussion material, goff unchanged,
-- swap counts unchanged. If swaps/beat or blocks.abs move, that is a surprise
-- and the flag should come off.
--
-- Revert: bc_kick_weight_prelock = 0.
alter table dsp_version_config
  add column if not exists bc_kick_weight_prelock double precision;

comment on column dsp_version_config.bc_kick_weight_prelock is
  'Pre-lock floor for the spectral kick weight in BeatClock. 0/NULL = the '
  'weight applies in `locked` only (legacy). 0.20 suppresses non-bass onsets '
  'below bc_onset_thresh_searching while the clock is still deciding. Buys the '
  'locked state on hi-hat-heavy material; does NOT move the grid onto the kick.';

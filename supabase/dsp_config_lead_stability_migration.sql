-- Two knobs against the same complaint: "sometimes it runs ahead, sometimes it
-- lags, and the start takes too long before the colour follows the beat".
--
-- 1. afl_slow_alpha — long-run smoothing for the fire-lead loop.
--
-- `goff` is sampled at the onset THRESHOLD crossing, so it moves with the
-- detector's adaptive threshold as well as with the grid. Session d02e5897
-- (1.4.7, 587 s, 59 windows): corr(goff, avg_thresh) = -0.630 against
-- corr(goff, avg_rms) = -0.094, with avg_thresh ranging 0.29-0.55. At the fixed
-- alpha 0.04 (~25 beats) that artefact passes straight into the emitted lead,
-- which swung 11.3-85.1 ms inside the one session, corr(lead, avg_thresh) =
-- -0.534. A 74 ms swing is exactly what "sometimes early, sometimes late" looks
-- like on the phone. After minSamples*4 = 32 samples the loop has already found
-- the device's real alignment; the only thing left to track is genuine drift,
-- which is far slower than the threshold's excursions.
--
-- Dart default 0 = legacy (alpha 0.04 forever), clamp 0-0.04.
--
-- 2. se_fold_locked_only — suspend the colour fold until the grid is locked.
--
-- The fold divides by the DETECTED tempo, and before lock that estimate is
-- routinely the double octave. d02e5897 opened at 169.9 BPM avg while searching,
-- which folds to stride 2 and turns most of the first 30 s into brightness-only
-- pulses: 10 pulses against 7 colour swaps in the first window, with only one of
-- them attributable to the ucm demotion (blocks.up = 1). Folding on a tempo we
-- do not trust yet is folding on noise. The searching gap floor
-- (se_gap_floor_searching_ms) and se_color_min_gap_frac still bound the rate, so
-- the colour cannot strobe during the unlocked stretch.
--
-- Dart default false = legacy (fold in every clock state).
--
-- NULL leaves the Dart default untouched, so other versions are unaffected.

alter table public.dsp_version_config
  add column if not exists afl_slow_alpha double precision,
  add column if not exists se_fold_locked_only double precision;

comment on column public.dsp_version_config.afl_slow_alpha is
  'AdaptiveFireLead: EMA alpha used after the loop has converged (32 samples). Dart default 0 = keep 0.04 forever, clamp 0-0.04. Lower = the lead stops tracking the onset-threshold artefact and stops wandering early/late within a session.';

comment on column public.dsp_version_config.se_fold_locked_only is
  'Colour fold (se_color_fold_min_ms) only applies while the beat clock is locked. Dart default 0 = fold in every state. 1 = an unlocked double-octave tempo estimate can no longer fold the cold start into brightness-only pulses.';

-- B arm for 1.4.7.
-- 0.005 averages over ~200 beats (~1.5-2 min): long enough that the threshold
-- excursions cancel, short enough to follow a real device/venue change.
update public.dsp_version_config
  set afl_slow_alpha = 0.005,
      se_fold_locked_only = 1
  where app_version = '1.4.7';

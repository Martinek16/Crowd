-- Evidence path: share the metronome's weak-evidence stride floor (se_weak_stride)
--
-- WHY
-- cm_weak_osf_knee = 0.5 works, and the measurement says so. Session c77053b7
-- (2026-09-06, 1.4.9, 35 min, quiet/jazz material, 3656 beats, locked 92.6 %)
-- bucketed by the share of grid beats whose onset cleared the gate:
--
--     good ratio   n    thresh  pulses  uc/b   cm/b   tot/b   mid-beat%
--     0.38        39    0.325    13.1   0.71   0.31    1.04      5.0
--     0.54        39    0.344    10.7   0.55   0.38    0.94      4.9
--     0.66        39    0.378    11.7   0.58   0.34    0.92      8.3
--     0.74        39    0.437    10.9   0.45   0.35    0.82      8.2
--     0.87        40    0.429    10.2   0.36   0.39    0.76      3.8
--
-- Against the same table on the previous session (aa03a84c, knee not yet live)
-- the weakest bucket moved cm/beat 0.68 -> 0.31 and pulses 6.9 -> 13.1: the
-- metronome now holds where it used to fire. But total/beat is unchanged at
-- 1.04, because uc/beat went 0.36 -> 0.71 in the same bucket. The freed beats
-- were handed straight to the evidence path.
--
-- Correlations over the 193 locked windows with >= 5 beats confirm which path
-- is now the offender:
--     r(good ratio, cm/beat) = +0.098   (knee did its job)
--     r(good ratio, uc/beat) = -0.285   (fires MORE the less audible the beat)
--     r(good ratio, avg_thresh) = +0.514
--
-- That last one is the mechanism. The detector's adaptive threshold lowers
-- itself when too many beats fail the gate, so unclear material manufactures
-- the onsets the evidence path then fires on. Raising the threshold floor is
-- the other end of the same lever and was rejected: bd_adaptive_ceiling = 0.46
-- has just removed the opposite failure (a railed threshold stalling the
-- colour for 40 s) and a floor would reintroduce it. Damping the cadence
-- cannot stall anything -- the watchdog is still the 4.5 s liveness floor.
--
-- Drifting is the sharpest case and today has no guard at all: the phase guard
-- is locked-only and the metronome is inactive below cm_min_conf, so the
-- evidence path ran raw at 1.72 swaps/beat over 65 beats at a 0.25 good ratio.
-- The metronome's clarity EMA is fed on every due tick regardless of lock, so
-- one flag covers both the locked-but-unclear and the drifting case.
--
-- WHAT IT DOES
-- The uc stride floor rises to 2 while ColorMetronome.weakEvidence is true --
-- the same EMA (alpha 0.12, ~8 beats, 8-tick warm-up) and the same knee the
-- cm path already uses. It joins foldStride / se_color_stride_beats /
-- se_density_cadence as one more contender for the maximum, so nothing that
-- already widens the cadence is narrowed. Brightness still pulses on every
-- withheld fire; the watchdog and the textural takeover are untouched.
--
-- A/B EXPECTATION
-- In windows with good/(good+bad) < 0.5: uc/beat falls from ~0.71 toward ~0.4
-- and total/beat from ~1.04 toward ~0.7. Windows above the knee must not move.
-- r(good ratio, uc/beat) must rise from -0.285 toward 0. Drifting windows fall
-- from 1.72 swaps/beat toward ~1.0. The mid-beat sphase share (b2-b5, 6.7 %
-- session-wide) must not grow -- this changes the rate, never the phase.
-- freeze_escapes stays 0 and no new `freeze` finding may appear during music.
--
-- Needs the next APK: se_weak_stride is new Dart code, not just a column.
--
-- REVERT: update public.dsp_version_config
--            set se_weak_stride = 0 where app_version = '1.4.9';

alter table public.dsp_version_config
  add column if not exists se_weak_stride double precision;

comment on column public.dsp_version_config.se_weak_stride is
  'Evidence path (uc): raise the colour stride floor to 2 while '
  'ColorMetronome.weakEvidence holds, i.e. while the share of recent grid '
  'beats carrying a corroborating onset sits below cm_weak_osf_knee. '
  'Requires cm_weak_osf_knee > 0. 0/null = off.';

update public.dsp_version_config
   set se_weak_stride = 1
 where app_version = '1.4.9';

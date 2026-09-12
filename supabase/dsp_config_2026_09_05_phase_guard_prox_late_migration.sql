-- Asymmetric swap-commit window (se_phase_guard_prox_late).
--
-- Owner report, field session 2026-08-18: "dela super, samo cisto malo zamuja"
-- — the show follows the music but the colour lands slightly after the beat.
--
-- Measured in swap_quality (1.4.9, SM-G780G, sessions of 2026-08-18):
--
--   within +/-15 ms of the beat   1-2 %   of swaps
--   later than +60 ms            16-18 %  of swaps
--   off_mean                     -30.6 / -45.2 ms
--
-- The distribution is bimodal, not a shifted mean: most swaps are designed
-- early (fire lead = se_lead_target_early_ms + emaGoff, ~74 ms), and a second
-- hump sits well past the beat. The lead is not what produces that hump — the
-- phase guard is. Its commit window is symmetric at prox = 0.25, so a swap that
-- misses the leading edge is still allowed to commit up to a quarter beat AFTER
-- the beat: 139 ms at 108 BPM, three times the ~40 ms at which a late colour
-- becomes visible. Early is not seen, late is; the window should not treat the
-- two halves as equal.
--
-- se_phase_guard_prox_late is the TRAILING half of that window, in beat
-- fractions. The leading half stays se_phase_guard_prox. Dart default is null
-- = symmetric = byte-identical to 1.4.9. Clamped to [0.0, 0.45].
--
-- Value chosen from the measured distribution, not from feel. Across 33 field
-- sessions the late share is material-dependent, not constant: bin 6 (> +60 ms)
-- runs 7-38 % and correlates with input level (avg_thresh r = +0.56, clarity
-- r = +0.44), i.e. the loud, clean sessions are the late ones. A trailing half
-- of 0.05 (28 ms at 108 BPM) would therefore defer up to a third of all colour
-- changes in the worst session — a large behavioural change, not a trim.
--
-- 0.12 x 555 ms = 67 ms sits on the bin-6 edge, so the window clips exactly the
-- population that is already measured as too late and leaves bins 4-5
-- (+15..60 ms) alone, which have never been shown to be visible. The existing
-- never-freeze expiry (se_phase_guard_expiry, 1.5 beats) still commits a
-- deferred swap unconditionally, so the guard cannot stall the visual.
--
-- Expected on the B arm: swap_quality bin 6 falls toward single digits;
-- blocks.pg is non-zero for the first time (it was 0 in every session so far,
-- because 97 % of swaps commit on the ColorMetronome path which did not reach
-- the guard until the 2026-09-05 change); swaps/beat may fall from ~1.08 toward
-- every-other-beat, which rule 6 allows. freeze_escapes must stay 0 and wd/tx
-- must not rise — if they do, the trailing half is too tight.
--
-- Deliberately NOT paired with a se_lead_target_early_ms change: across the
-- same 33 sessions the effective lead swings 30-121 ms while its correlation
-- with the late share is r = 0.049. The lead lever does not move this outcome.
--
-- Requires an APK containing the 2026-09-05 visualizer_effects.dart change;
-- older builds ignore the key.

alter table public.dsp_version_config
  add column if not exists se_phase_guard_prox_late double precision;

comment on column public.dsp_version_config.se_phase_guard_prox_late is
  'Swap phase guard: trailing half of the commit window in beat fractions (phase just past 0 = swap fires after the beat). The leading half stays se_phase_guard_prox. null = symmetric window (1.4.9 behaviour). Clamped to [0.0, 0.45]. Dart default null.';

-- B arm, enable only once the new APK is in the field:
-- update public.dsp_version_config set se_phase_guard_prox_late = 0.12 where app_version = '1.4.9';

-- Revert: update public.dsp_version_config set se_phase_guard_prox_late = null where app_version = '1.4.9';

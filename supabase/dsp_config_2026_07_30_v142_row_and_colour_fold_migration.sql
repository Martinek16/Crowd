-- 1.4.2 config row + colour fold for doubled grids — 2026-07-30
--
-- ============================================================================
-- 1. CARRY THE CONFIG FORWARD TO '1.4.2'  (must run before the APK ships)
-- ============================================================================
--
-- fetchDspVersionConfig() looks the row up by AppInfo.version. A 1.4.2 build with
-- no 1.4.2 row reads NOTHING and every key silently falls back to its Dart
-- default — which would undo, in one step: swq_enabled=1, clar_dgi_relief=0.30,
-- native_superflux_enabled=0 (back ON, the retired arm), se_ucm_pulse_only=0 and
-- se_phase_guard_enabled=0 (back to parking the colour), htg/dgi/hb_fold, and the
-- rest of 1.4.0's tuning. This is exactly how the 1.3.0 -> 1.3.1 carry-over was
-- lost before (bc_bias, ugoff — see DSP_MODULES.md). Copy the whole row rather
-- than re-listing keys, so nothing can be forgotten.
--
-- ============================================================================
-- 2. se_color_fold_min_ms = 320  (new: fixes the A-B-A flicker)
-- ============================================================================
--
-- Field report: "colour one changes to colour two on the beat and then back to
-- colour one" — read as flicker between two colours rather than a rhythm.
--
-- Basic alternates exactly two palette colours by design (_showingA toggles;
-- every palette in models.dart holds two). So A->B->A is not the bug. The bug is
-- the RATE: at a 192-BPM grid the colour flips every ~312 ms, and three flips
-- inside one second stops reading as a beat and starts reading as strobe.
--
-- This is the same root cause as the previous report, seen from the other side.
-- The grid does not sit at half tempo — it OSCILLATES between half and full
-- (src_nat flapping 0.50-0.62, dart/grid ratio 1.17-1.71, 20 bpm_jump in 11 min):
--
--   grid at ~95  -> colour every ~630 ms, and the mid-beat guards park half of
--                   them -> "does not change on every beat", "freezes"
--   grid at ~192 -> colour every ~312 ms -> "flips back and forth", flicker
--                   (70 swap_burst events in 660 s; the burst threshold is 3
--                   swaps in 1 s, not 5 — the comment above it is stale)
--
-- One unstable octave, two opposite-looking symptoms.
--
-- Why the existing gates do not catch it: colorSwapAllowed has an absolute floor
-- of 250 ms (hardcoded default argument, no remote lever) and a tempo-relative
-- floor of 0.7 x beatMs. Both are computed from the CURRENT grid tempo, so when
-- the grid doubles, both floors halve with it — 0.7 x 312 = 218 ms, under the
-- absolute 250 ms floor, which then allows a flip every 250 ms. A gate scaled by
-- the quantity that is wrong cannot fix the thing that is wrong.
--
-- colorFoldStride is the mechanism built for precisely this (swap_color_gate.dart:36):
-- ceil(foldMinMs / beatMs) FIREs per colour swap. At 320 ms:
--
--   grid 192 -> beatMs 312 -> stride 2 -> colour every ~625 ms  (flicker gone)
--   grid 95  -> beatMs 630 -> stride 1 -> unchanged              (no regression
--                                          on the slow half of the flap)
--   grid 158 and below -> stride 1 -> untouched
--
-- Brightness still pulses on every withheld fire, so no beat is dropped visually.
--
-- Why it was 0 until now: the Dart comment pins the default to the EVERY-BEAT
-- mandate of 2026-07-06 ("must fire on EVERY beat, never every other"). That
-- mandate was replaced by the owner on 2026-07-29 with the evidence-first rule,
-- which states plainly that firing on every other beat is acceptable and that
-- half-time folding is allowed. The 0 is a leftover of a retired rule, not a
-- live decision.
--
-- A/B expectation: swap_burst events -> near 0; colour swaps/min DOWN only in
-- windows where the grid is above ~187 BPM; sphase/goff unchanged. If swaps/min
-- drops in normal-tempo windows too, the fold is catching legitimate fast tempi
-- and 320 is too low — raise it or revert.
--
-- Kill switch / revert line: se_color_fold_min_ms = 0 for '1.4.2'.

-- Copy 1.4.1 wholesale, then re-stamp the version and apply the one change.
create temp table _v142 on commit drop as
  select * from public.dsp_version_config where app_version = '1.4.1';

update _v142
  set app_version = '1.4.2',
      se_color_fold_min_ms = 320;

insert into public.dsp_version_config
  select * from _v142
  where not exists (
    select 1 from public.dsp_version_config where app_version = '1.4.2'
  );

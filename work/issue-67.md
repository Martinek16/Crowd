# Issue 67 — Quiet-Room Calm/Stride Stability & Webapp Diagnostic Alignment (`1.7.2+148`)

## Root Causes Verified from Field Sessions (`11b6121b`, `7a6f43e8`, `815f8898`, `60b13b3c`)
1. **`_isCalmEnergy` 1.8s `2 <-> 4` Stride Flapping in Quiet Rooms:**
   - In quiet playback (`avg_rms = 0.025..0.042`, `-37..-30 dBFS`), `energyLevel` hovered around `0.22`, triggering `_isCalmEnergy` in 15 frames (~375ms) and clearing it ~2s later (`134` `sl_stride_chg` events in `7a6f43e8`, `28` in `815f8898`, `12` in `60b13b3c`), while `calm_toggles` showed `0` because `_isCalmEnergy` did not emit `calm_on`/`calm_off`.
2. **Quiet `hd` Blocks (`liveNbEdge`):**
   - Hardcoded `(nativeOsf ?? gatedOsf) >= 0.30` rejected quiet locked beats even when adaptive `onsetThreshold` dropped to `~0.20`.
3. **App & Webapp Diagnostic Misattribution:**
   - Pulse-only refractory `swp_rf` was reported as `top_block_reason` for colour swaps (`1057` in `7a6f43e8`).
   - `consistency` and `tempo` check thresholds were unscaled by session duration, failing healthy 1–2h sessions (`95%` stride-2).
   - `webapp/lib/plainDiagnostics.ts` had an off-by-one `sgap` index mapping (`sgap[2]` shown as `3 (napaka)`), and `AnalysisTab.tsx` read `mean_ev_s` instead of `ev_s`.

## Changes
- **`lib/features/visualizer/visualizer_effects.dart`:** Adaptive `osfFloor` for `liveNbEdge`; 45-frame locked entry + `-4` beat decay + `2500ms` min hold (`_calmEnergyEnteredMs`) for `_calmEnergyThresh`; `calm_on`/`calm_off` telemetry for `_isCalmEnergy` transitions.
- **`lib/core/session_report.dart` & `test/core/session_report_test.dart`:** Exclude `swp_rf`/`rfp` from `top_block_reason`; scale `consistency` & `tempo` check thresholds by `activeMin`.
- **`C:\Crowd\webapp` (`plainDiagnostics.ts`, `findings.ts`, `PlainDiagnosisBanner.tsx`, `AnalysisTab.tsx`):** Fix 6-bucket `sgap` indexing (`extractSgap4`), exclude `swp_rf`/`rfp` from colour blockers, sanitize saved-session checks, fix `ev_s`/`ev_beat` keys and rate/pct grading, and use 5-column desktop grid.
- **Live `dsp_config` row 10:** `calm_energy_thresh=0.14`, `bl_prefer_stride_2_min_bpm=55.0`.

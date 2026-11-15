# Issue 66 — Consistent Stride-2 Cadence & Piano-Over-Beat Stability (`1.7.2+147`)

## Problem (Evidence from Session `e776b9a1-8743-4e43-954c-e053473b4c74` on `SM_G780G`)
On `1.7.2+146` during a 300 s test on `SM_G780G` (125.0 BPM track with piano over beat):
1. **Startup 1-beat flip-back (`t = 4.0s..12.96s`):** With `bl_prefer_stride_2 = 0.0`, `fast_start` (`fs`) and `BarCadence` (`cap1`) started at `stride = 1` (`480 ms`), flipping `A -> B` and immediately back `B -> A` every 460 ms until `_densityCadence` overrode the stride to `2` at `t = 11.04s`.
2. **Mid-song stride thrashing (`t = 33.5s..230s`):**
   - `PulseState` (`calm_enabled = 1.0`) toggled `calm_on` / `calm_off` **23 times** as piano chords reduced spectral clarity below `0.35` for 500 ms.
   - In `BarCadence._onBeat` (line 886), exiting `calm` (`_wasCalm && !calm`) reset `_stride` to `_tempoStride` (`1`) instead of `strideOverride` (`2`), causing 14-swap bursts of 1-beat (`480 ms`) flipping after each `calm_off`.
   - Across the steady 125 BPM song, `sgap` split into `stride 1: 26% (49)`, `stride 2: 23% (43)`, `stride 3: 4% (7)`, `stride 4+: 47% (89)` with **15 `sl_stride_chg` events**.

## Changes
1. **`lib/audio/bar_cadence.dart` (`_onBeat`):**
   - On `_wasCalm && !calm`, restore `(sectionStride && strideOverride != null) ? strideOverride! : (_tempoStride > 0 ? _tempoStride : 0)`.
2. **`lib/features/visualizer/visualizer_effects.dart`:**
   - `sectionStrideOverride` does not allow `sl_dyn` DROP to force stride 1 when `_barCadence.preferStride2` is enabled.
   - `_commitUnifiedSwap` uses `effBpm = a.bpm > 0 ? a.bpm : a.dartBpm` and enforces `strideMult = 1.35` whenever `_barCadence.preferStride2 && effBpm >= _barCadence.preferStride2MinBpm`.
   - `_calmEnergyThresh` resets on bass/kick hits (`bassSum >= 0.45`) and decays inter-beat troughs so drum-backed piano passages never trigger false calm.
3. **`lib/core/session_report.dart` & `C:\Crowd\webapp\lib\plainDiagnostics.ts`:**
   - Added `stride_changes`, `calm_toggles`, `dominant_stride`, `dominant_stride_pct` to `visual` and the 5th traffic-light check `consistency` (*"Konsistentnost načina menjave (korak 1 / 2 / 4)"*).
4. **Live `dsp_config` row 10:**
   - Set `bl_prefer_stride_2=1.0`, `se_density_cadence=0.0`, `sl_dyn=0.0`, `calm_enabled=0.0`, `calm_energy_thresh=0.22`, `se_fire_lead_ms=70.0`, `se_color_anchor_fold_ms=600`, `vocal_filter_enabled=1.0`, `bex_hold_max_ms=5000.0`.

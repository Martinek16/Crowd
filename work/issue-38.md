# Issue 38: Fire Lead & Swap Latency Compensation

## Problem
Following the fix for Issue 37 (stride 1 cadence on every beat), physical device testing on Samsung Galaxy S20 FE revealed that visual color swaps were visibly lagging behind the heard beat ("dosti opazno zamuja kar je zelo motece").

### Root Causes
1. **Physical Pipeline Latency vs Fire Lead:**
   - On physical Android devices, hardware audio input capture (`AudioRecord`, native audio HAL buffer, FFT hop) incurs 45–55 ms of latency.
   - Flutter rendering (Impeller / Vulkan command buffer submit, SurfaceFlinger composition, display VSYNC) introduces an additional 25–35 ms of presentation delay.
   - Total end-to-end latency from physical acoustic speaker sound to OLED screen pixel presentation is ~75–90 ms.
2. **`SwapEffect._fireLeadMs` and `AdaptiveFireLead` Target Under-Estimation:**
   - In `SwapEffect`, `_fireLeadMs` defaulted to 40 ms.
   - In `AdaptiveFireLead`, `targetTotalEarlyMs` defaulted to 85–90 ms, and `lead = targetTotalEarlyMs + emaGoff`. When `emaGoff` was negative (~ -45 ms), the effective lead settled at only 40–50 ms.
   - Furthermore, `PhaseSourceSelector.biasMs['bass']` had an offset of +13 ms which delayed swaps led by the bass tracker by another 13 ms.
   - As a result, the net visual anticipation was only ~27–45 ms, causing color flips to land ~30–45 ms *after* the heard acoustic beat.

## Solution
1. **Configurable Anticipation Levers:**
   - `se_fire_lead_ms = 85`: Provides 85 ms of base fire lead anticipation immediately upon session start before the adaptive loop settles.
   - `se_lead_target_early_ms = 125`: Raises the target fire-before-onset distance in `AdaptiveFireLead` so that after subtracting `emaGoff` (~ -45 ms) and adding commit lag (~ 15 ms), the loop converges to ~85–95 ms of anticipation.
   - `afl_lag_max_ms = 50`: Expands the commit-lag ceiling to accommodate up to 50 ms of frame scheduling delay.
   - `bl_pl_bias_bass_ms = 0`: Removes the artificial 13 ms delay on bass kick tracker phase.
2. **Parameter Registration:**
   - Registered `se_fire_lead_ms`, `se_lead_target_early_ms`, `afl_lag_max_ms`, and `bl_pl_bias_bass_ms` in `DspParams`.
3. **Pulse Visual Polish:**
   - Enhanced PulseEffectV2 highlights using `_luminousShade` to preserve saturated palette hue without washing out into white/pastel.
   - Suppressed white overlay flash over Pulse effect so the radial bloom stands out cleanly.

## Verification
- Verified on physical Samsung Galaxy S20 FE device with real music playback; user confirmed swaps now land crisply and synchronously without lag ("vse deluje bolje").
- `flutter analyze --no-pub`: No issues found (0 warnings, 0 errors, 0 infos).
- `flutter test`: All 758 tests across 9 owning suites passed.

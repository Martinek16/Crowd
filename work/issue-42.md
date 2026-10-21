# Issue 42 — Visualizer Decision Hierarchy, Latency Compensation, Never-Freeze Unblock, and Drop Snap

## Problem Statement & Context
Following user testing with acoustic material (*Oasis — Wonderwall*) and transitions, telemetry analysis (`probe_wonderwall.jsonl`) revealed:
1. **Severe Freeze during Music (97.4% of Session Frozen):** Out of 1061.5 seconds with active music and 5,527 detected kicks, only 14 swaps occurred. The screen remained frozen for continuous intervals of 2.5 to 4.3 minutes.
   - *Root cause:* `_calmBlocks` blocked `BarCadence` (`bl`) because `HeardGate` lacked OSF $> 0.55$ acoustic onsets, AND `_calmBlocks` simultaneously blocked `Watchdog` (`wd`) commits inside `_commitWatchdogSwap` because `barCadenceLeads(nowMs)` was true while `pulseHolds` was true. Furthermore, `_calmBlocks` blocked heard-hits (`path != 'bl'`).
2. **Perceived Audio-to-Visual Lag ("malce zamuja"):**
   - *Root cause:* Physical hardware capture (35ms) + feature rate quantization (11ms) + platform channel (6ms) + Impeller composition (28ms) adds ~80–90ms of physical latency. `AdaptiveFireLead` was running with `afl_lag_enabled: false` (not registered in `DspParams`), and `se_fire_lead_ms` defaulted to 40ms, leaving pixel swaps +50 to +70ms late on screen. In host-grid mode, `HostGridSteer` had zero fire lead.
3. **Hyperactive / Strumming Octave Doubling ("menja na 2 beata vedno", Wonderwall 175 BPM):**
   - *Root cause:* Strumming steel-string acoustic guitar caused rises $>0.15$ across bands 2, 3, 4, 5, satisfying `broadBands = 2` without any low-end energy, triggering pulse and doubling tempo to 174.5 BPM. `OnsetDensityCadence` was completely bypassed because `_barCadence.onFrame` early returned without reading `_densityCadence.stride`.
4. **Missed Drops & Post-Breakdown Freezes:**
   - *Root cause:* `_heard.takeHit` was blocked by `barCadenceLeads(nowMs)`, and `_calmBlocks` suppressed `blh` and `bl`. Drops were ignored for minutes.

## Changes Made

### 1. `lib/features/visualizer/visualizer_effects.dart`
- **Never-Freeze Watchdog Unblock (CLAUDE.md Hard Rule 7):**
  - In `_calmBlocks(int nowMs, String path)`: During non-silent active music (`!(_evidence.isSilent || _silentFrame)`), if no swap has occurred for `_watchdogMaxHoldMs`, `wd` and `txm` are NOT blocked (`return false`).
  - In NO PULSE (`pulseHolds = true`), allowed swaps on the app's own grid every `st >= 4` beats per SPEC R1 without starvation from `_heard.quietMs > calmWindowMs`.
  - Added exemption for `blh` (heard hit) and `wk` (wake) in `_calmBlocks`.
  - In watchdog `deliberateHold`: During active music, capped hold to `_watchdogMaxHoldMs * 2` (9 seconds max).
- **Acoustic Kick & Drop Onset Sensitivity:**
  - In `_heardOnset`: Added low-band kick rise ($\Delta \ge 0.15$ on bands 0+1) and `a.isDropEdge` so acoustic material and drop impacts feed `HeardGate`.
- **Note Density Stride Wiring (`OnsetDensityCadence`):**
  - Wired `_densityCadence.stride` into `_barCadence.strideOverride` and `gridStride()`.
- **Instant Drop Snap:**
  - On `a.isDropEdge`: Calls `_barCadence.snapNextObservation(phaseOnly: false)` and allows immediate `blh` swap in `takeHit`.

### 2. `lib/audio/pulse_state.dart`
- Added `requireBass` (`calm_require_bass`, dark-launched, default false): When enabled, broadband attacks require low-end (bands 0/1) rise, preventing acoustic guitars from declaring `CONFIDENT PULSE`.

### 3. `lib/audio/host_grid_steer.dart`
- Added `fireLeadMs` (`hgs_fire_lead_ms`, default 0.0): Subtracted from `beatAnchor` so host grid flips are compensated for display latency.

### 4. `lib/core/dsp_params.dart`
- Registered:
  - `afl_lag_enabled` (default 0.0)
  - `se_density_cadence` (default 0.0)
  - `se_density_alpha` (default 0.15)
  - `se_density_hysteresis` (default 0.35)
  - `se_density_min_dwell_ms` (default 3000.0)
  - `calm_require_bass` (default 0.0)
  - `calm_fast_bass` (default 0.0)
  - `hgs_fire_lead_ms` (default 0.0)

### 5. Tests
- `test/audio/pulse_state_test.dart`: Added test for `calm_require_bass`.
- `test/audio/host_grid_steer_test.dart`: Added test for `hgs_fire_lead_ms` and reset.
- `test/features/visualizer/swap_stride_cap_test.dart`: Added tests for `gridStride` with `OnsetDensityCadence` and `isDropEdge` immediate swap.

## Verification
- `flutter analyze --no-pub`: 0 issues found.
- `flutter test test/features/visualizer/swap_stride_cap_test.dart`: 9/9 passed.
- `flutter test test/audio`: 1,276 passed (0 failures).

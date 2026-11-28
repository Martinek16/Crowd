# MS-08 — Local Un-Bypassable WCAG Photosensitivity & Safety Seam

> **Status:** `APPROVED (2026-11-28) — Queued Next After MS-06`  
> **Stage & Domain:** Stage 3 (Music & Visual Effects Quality) · Visual Experience & Viewer Safety

---

## 1. Current State & Exact Code Locations (Facts)

1. **`FlashLimiter` can currently be turned OFF remotely (`lib/features/visualizer/flash_limiter.dart:199-206`):**
   - `FlashLimiter.applyRemoteConfig` parses `cfg['fl_enabled']` (`:200-201`) and sets `_enabled = en >= 0.5`.
   - `tools/eval/config/1.7.3.json` (`merged`) ships `fl_enabled: 0`, which disables `FlashLimiter` across the entire live fleet (`admit()` becomes a pass-through at `:101-104`).
   - D4 & `06-approved-decisions-and-gates.md` explicitly forbid remote disabling of local photosensitivity protection.
2. **`FlashLimiter` protects only `SwapEffect` (`Basic`), NOT `Pulse` or `Flow` (`visualizer_screen.dart:4571`):**
   - Only `SwapEffect.drawGate` passes through `_flashLimiter.admit(...)` (`:4572`).
   - `PulseEffectV2` (`visualizer_effects.dart:4168-4169`) relies only on `VisualStateMachine(minHoldMs: 220)` (permitting up to `~4.5 Hz` blooms/rings) with zero luminance-step rate cap.
   - `BarsEffect` (`Flow`) drop punch (`:4680, :4715`) blends unguarded `Colors.white` up to `45–55%` across the full screen without checking luminance delta rate or ceiling.
3. **Runtime saturated-red gap (`ColorSafety` / `PulseEffectV2._luminousShade`):**
   - Custom palette picks reject `FlashLimiter.isSaturatedRed(c)` (`R/(R+G+B) >= 0.80`) inside `CustomColorPickerSheet`, **but** runtime boosts (`_luminousShade` at `visualizer_effects.dart:4328` or `ColorSafety.brightenPreservingSaturation`) can push boosted channels at paint time without a final saturated-red verification at the seam.
4. **Hardware torch strobe ceiling lacks client-side local clamp:**
   - When `MS-07` synchronizes rear camera LED (`FlashEffect`) via `syncTick` byte `75` bit `1`, a naive follower applying incoming packet bits directly could toggle above safe physical limits (`>= 334 ms` floor / `<= 3` transitions/s) under packet bursts or clock jumps.
5. **WCAG 2.3.1 / 2.3.2 clarification (Approved Decision D4):**
   - Frequency (`<= 3 Hz`) alone is NOT full compliance: flashing **area** (phone full-screen / blooms cover `> 25%` of a `10°` visual field at arm's length in dark venues), **relative luminance contrast** (`ΔL >= 0.10` with darker luminance `< 0.80`), and **saturated red flash threshold** (`R/(R+G+B) >= 0.80` prohibited) must all be enforced locally on every device.

---

## 2. Desired Final Behavior & Safety Architecture

1. **Make `FlashLimiter` / `VisualSafetySeam` Locally Un-Bypassable:**
   - Remove `_enabled = false` bypass from `FlashLimiter`:
     - Remote config may **tighten** bounds (`fl_max_per_s` clamped `1..3`, `fl_delta_l` clamped `0.02..0.10`), **NEVER** set `fl_max_per_s > 3`, `fl_delta_l > 0.10`, or turn off the limiter.
     - Keep parsing `fl_enabled` only for config-key compatibility / diagnostics (`AppLogger` warning if `fl_enabled == 0` is received), while viewer safety stays **always armed (`true`)**.
2. **Extend Unified `VisualSafetySeam` Across ALL Screen Effects (`Basic`, `Pulse`, `Flow`):**
   - Create/upgrade a clean pure-Dart safety seam (`lib/features/visualizer/visual_safety_seam.dart` or directly extending `FlashLimiter`) covering:
     - **Full-Screen Color & Background Modulation Guard (`Basic` `drawGate` + `Pulse` background + `Flow` ambient wash):** tracks actual rendered peak/dominant luminance against staircase-safe `_refL`; caps qualifying transitions (`|L - _refL| >= _deltaLThreshold && min(L, _refL) < 0.80`) to **`<= 3` transitions in any sliding `1000 ms` window**. On block, **hold the previously admitted safe color/luminance** (NEVER black, preserving Never-Freeze).
     - **High-Coverage Overlay Flash Guard (`Pulse` center bloom / large rings + `Flow` bright wave surges covering >25% of frame):** gates sudden brightness jumps / large radial blooms against the same sliding `1000 ms` budget so combined background + bloom flashes cannot exceed `<= 3 Hz` in any `1 s` window.
     - **Runtime Saturated-Red Seam Clamp:** expose `FlashLimiter.clampSafeRed(Color c)` at the final color seam before painting: if `isSaturatedRed(c)` (`R/(R+G+B) >= 0.80`), gently lift G/B minimally until `R/(R+G+B) < 0.78` while preserving brightness/safety (acting as defense-in-depth behind the picker guard).
     - **Local Torch Toggle Floor (`Flash`):** enforce a strict minimum `>= 334 ms` (default `700 ms` from `fe_min_toggle_gap_ms`, clamped `334..5000 ms`) locally inside `FlashEffect` and client torch sync consumption, guaranteeing no network burst or clock jump can strobe a phone LED past safe limits.
3. **Zero False Blocks on Legal Musical Cadences:**
   - Standard legal strides at typical concert tempos (`<= 180 BPM` = `<= 3.0 Hz` max on every-beat swaps) pass 100% transparently with **0 latency added** and **0 blocked beats**, preserving exact R4 behavior on `Basic`.

---

## 3. Rules We Must Not Violate (Invariants)

- **Hard Viewer-Safety Non-Bypassability:** No remote `dsp_config` flag (`fl_enabled=0` or otherwise) may disable or relax `maxFlashesPerSecond > 3`, `deltaLThreshold > 0.10`, `saturatedRedRatio < 0.80`, or torch gap `< 334 ms`.
- **Never-Freeze Mandate:** Blocked transitions hold the last admitted safe color/level—never blacking out or darkening the screen during music.
- **`Basic` R4 & Eval Non-Regression:** `VisualSafetySeam` must produce 0 blocked events and `0` eval score regression on any legal stride `1/2/4` track in `make eval` (note: verified even when `fl_enabled = 0` in baseline eval configs).
- Pure Dart only (`dart:ui` `Color`, injected `nowMs` integers — zero `DateTime.now()`, zero platform code).

---

## 4. Android & iOS Impact (D2 Check)

- **100% Shared Pure-Dart Seam:** Identical enforcement on Android and iOS across all screen painters and `Flash` torch commands, with zero native dependencies or Xcode build risks.

---

## 5. Acceptance Criteria & Testing Method

- **Exit Criteria (PASS requires ALL):**
  1. Adversarial pure-Dart unit tests (`test/features/visualizer/flash_limiter_test.dart` + `visual_safety_seam_test.dart`):
     - Applying `{'fl_enabled': 0, 'fl_max_per_s': 10, 'fl_delta_l': 0.90}` does **not** disable the limiter or relax `maxFlashesPerSecond` above `3` or `deltaLThreshold` above `0.10`.
     - Feeding a `10 Hz` alternating black↔white or dark↔bright sequence into `Basic`, `Pulse` (bloom/background), `Flow` (drop/wash surges), and `Flash` (client `syncTick` bursts) yields **`<= 3` qualifying flashes in every sliding `1000 ms` window** and **`<= 1` torch toggle per `334 ms`**.
     - Staircase attack (small sub-`0.10` steps trying to accumulate `>= 0.10` rapidly) stays bounded against `_refL`.
     - Runtime boosted pure red (`#FF0000`) passed through `clampSafeRed` exits with `R/(R+G+B) < 0.80` (`FlashLimiter.isSaturatedRed(out) == false`).
     - Blocked frames preserve non-black safe output (Never-Freeze invariant).
  2. `make eval-compare` on `Basic` confirms **0 regressions** with the always-armed safety seam enabled.
  3. `python .claude/hooks/verify.py` exits `0` (`flutter analyze --no-pub`: `No issues found!`, full `test/features/visualizer` green).

---

## 6. Explicitly Out of Scope

- Changing curated preset matte palette RGBs (`paletteColors` in `models.dart`).
- Relaxing `FlashLimiter.saturatedRedRatio = 0.8`.
- Modifying Visualizer UI overlays or Setup cards (completed in Stage 2).

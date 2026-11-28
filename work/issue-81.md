# Issue 81 — MS-08: Local Un-Bypassable WCAG Photosensitivity & Safety Seam

- **Branch:** `feat/ms-08-local-wcag-safety-seam`
- **Spec:** [`docs/design-blueprint/stage-3/ms-08-local-wcag-safety-seam.md`](../docs/design-blueprint/stage-3/ms-08-local-wcag-safety-seam.md)
- **Stage 3 Sequence:** `MS-06` (`dd87964`, merged) -> **`MS-08` (active)** -> `MS-07`

## 1. Safety Invariants (Locally Un-Bypassable)
1. **Remote config cannot disable viewer safety:** `fl_enabled = 0` logs a warning diagnostic (`onSafetyNotice` -> `AppLogger.w`) and is kept in `FlashLimiter.configKeys` for `missingConfigKeys` / telemetry schema parity, while viewer protection stays permanently armed (`enabled == true`).
2. **Tightened remote clamps:** `fl_max_per_s` is clamped `1..3` and `fl_delta_l` is clamped `0.02..0.10` in both constructor and `applyRemoteConfig` (remote may tighten, never loosen past WCAG ceilings `3/s` or `0.10`).
3. **Runtime saturated-red seam clamp (`FlashLimiter.clampSafeRed`):** Any colour entering the render seam with `R / (R + G + B) >= 0.80` has G and B minimally lifted equally to `< 0.78` (`0.77` target), preventing runtime boosts (`_luminousShade`, white/color blends) from painting saturated red flashes while leaving safe palette colours byte-identical.
4. **Cross-effect unified protection (`VisualSafetySeam`):**
   - `Basic` (`SwapEffect.drawGate`): `admitScreenColor`
   - `Pulse` (`PulseEffectV2`): background via `admitScreenColor`, center bloom / drop shockwaves via `admitOverlaySurge`, bloom & ring peak colours via `clampSafeRed`
   - `Flow` (`BarsEffect`): direction-aware `admitAmbientWash` (zero stutter on smooth cosine tides, blocks rapid alternation / staircase attacks), drop surge via `admitOverlaySurge`, ribbon peak highlights via `clampSafeRed`
   - `Flash` (`FlashEffect`): local `>= 334 ms` hard torch toggle floor (default `700 ms`) across local beat scheduling AND incoming `applyExternalTorchState` group sync ticks
5. **Never-Freeze Mandate:** Blocked frames always hold the previously admitted non-black safe colour or decaying envelope — never blacking out during music.

## 2. Verification Plan
- `python .claude/hooks/verify.py` (clean `flutter analyze --no-pub`, all owning suites green)
- `flutter test test/features/visualizer test/core/missing_config_keys_test.dart test/core/grid_config_keys_test.dart`
- Offline `eval.py` comparison against MS-06 baseline (`total = 64.77`, zero track regressions > 2 pts, `deterministic = true`)
- Independent QA & Visual Safety review (`PASS`)

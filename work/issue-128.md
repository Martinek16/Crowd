# issue-128 — Flash redesign: ShowClock + Accent-driven Attack–Hold–ExpDecay punch + torch telemetry

Status: **Phase 1+3 + dual-band accent selection + passive torch telemetry implemented on working tree (`main`), dark (`fe_punch=0`), QA PASS, `verify.py` OK (2610 tests green). Ready for next APK update & field A/B.**

Supersedes / evolves: `issue-104` (`fe_tempo_stride`), `issue-119` (`fe_fade`), `issue-126` (`fe_stride_bar_lock`).
Depends on: `issue-123` (`ShowClock` / `shc_enabled`).

## Problem & motivation
- Current live Flash (`fe_tempo_stride=1`, `fe_screen_black=1`, `mc_enabled=1`, `fe_no_pulse_off=1`, `fe_no_pulse_grace_ms=8000`) holds ON/OFF for 0.8–1.6 s like a switch rather than a concert blinder/punch, receives raw `a.isBeat` when `shc_enabled=0`, and runs 8 s of blind 1.5 s keep-alive toggling on NO PULSE.
- Existing dark `FlashFade` (`issue-119`) lacks a Broca–Sulzer hold phase, uses a long quadratic tail (1.5 beats, 450–1600 ms) that blurs consecutive hits, updates only at audio-frame rate (~30 Hz), has no section hierarchy, and has no guard against rapid native torch calls (iOS 18.1+ stuck-torch issue / HAL latency).

## Locked decisions (owner, 2026-12-14)
1. **Screen:** stays solid black (`fe_screen_black = 1`). No tungsten color shift, no persistent background glow.
2. **Non-dimmable torches (`torchLevelSteps == 1`):** short punch, **ON = 150 ms** (not 90–120 ms) to absorb torch turn-off latency and HAL jitter.
3. **Strict phased rollout (measure before adding complexity):**
   - **Phase 0 (alone):** measure `shc_enabled = 1` with existing Flash + separately measure hardware torch latency vs. screen (**torch lead**).
   - **Phase 1 + 3:** new punch envelope + precomputed step schedule + safety + group sync + telemetry (all dark-launched).
   - **Phase 2:** section hierarchy (`SectionLevel` `quiet / normal / drop` via `MusicalConductor` → `MusicalFrame`).

## Detailed specification

### Phase 0 — Grid baseline + torch latency measurement
- **Live config check (2026-12-14):** `dsp_config` active `row=36` (`min_app_version=1.0.0`) already has `shc_enabled=1`, `shc_lead_auto=1`, `egb_enabled=1`, `mc_enabled=1`, `fe_tempo_stride=1`, `fe_stride_bar_lock=0`, `fe_screen_black=1`, `fe_no_pulse_off=1`, `fe_no_pulse_grace_ms=8000`, `fe_torch_sync=1` (`fe_fade` absent / 0).
- **Grid baseline:** evaluate `shc_enabled=1` alone on existing Flash (off-beat %, uneven %, `hoffr50` p50) before adding Phase 1+3 changes, so we isolate what `ShowClock` alone fixes.
- **Torch lead measurement method** (single phone, no 240 fps camera):
  1. *Programmatic:* measure wall-clock delta from `setTorch(true)` / `setTorchLevel(...)` call to native callback (`CameraManager.TorchCallback.onTorchModeChanged` on Android; `AVCaptureDevice` KVO / `unlockForConfiguration` completion on iOS), averaged over ~100 toggles.
  2. *Optical (optional cross-check):* point rear LED + screen (or audio click) at the laptop webcam and average onset-to-bright-frame delta over ~100 hits (averaging sub-frame jitter over 100 samples at 30/60 fps gives ~3–5 ms precision).
  3. *Fallback:* if neither method yields a reliable number, set `fe_torch_lead_ms` equal to the screen `leadMs`, record the unmeasured HAL-to-LED offset as an **open risk**, and proceed — this does **not** block Phase 1.

### Phase 1 + 3 — Punch envelope, step schedule, safety & group sync (dark)
- **Dimmable torch (`torchLevelSteps > 1`):**
  - **Attack:** `0 ms` (on predicted beat edge from `ShowClock`, using Flash's torch lead if configured).
  - **Hold:** `70 ms` normal beat, `120 ms` on downbeat / drop.
  - **Decay:** tempo-scaled exponential decay to ~10 % in `fade_ms = clamp(fe_fade_frac * gap_ms, fe_fade_min_ms, fe_fade_max_ms)` where `gap_ms = stride * beatMs` and `τ = fade_ms / 2.3` (defaults: `fe_fade_frac = 0.45`, `fe_fade_min_ms = 250`, `fe_fade_max_ms = 900`).
  - **Precomputed step schedule (no per-frame `setLevel`):** on each attack, compute a short schedule of at most **4–6 steps** (capped by device `torchLevelSteps`) with absolute clock timestamps. Execute from the render ticker **only when crossing into the next step** — avoids iOS 18.1+ bright-ambient torch stuck bug and HAL flooding.
- **Non-dimmable torch (`torchLevelSteps == 1`):**
  - Single scheduled **150 ms ON** pulse, then OFF (via the same timestamped step schedule).
- **Safety & NO PULSE:**
  - Hard minimum gap between leading edges: **360 ms** (ITU-R BT.1702 / jitter margin above 334 ms).
  - **NO PULSE:** `1–2 s` grace **without blind keep-alive toggling**, then clean OFF.
- **Group sync (`fe_torch_sync`):**
  - Host broadcasts one unified hit event; dimmable clients render the envelope with tail, ON/OFF clients render the 150 ms pulse.
  - Half-audience inversion switches by **whole bars** only (never interleaving half-beats that could double perceived crowd flash rate past 3 Hz).
- **Telemetry:**
  - Torch native calls per minute (`torch_calls_per_min`).
  - Detected "stuck" torch events / non-ok platform statuses.

### Phase 2 — Section hierarchy (after Phase 1 + 3 verified)
- Expose `SectionLevel` (`DynRate`: `quiet`, `normal`, `drop`) in `MusicalConductor` → `MusicalFrame`.
- **QUIET:** downbeat only (every 4 beats) — dimmable ~55 % peak, non-dimmable full 150 ms punch.
- **NORMAL:** every 2nd beat (downbeat stronger, ~85 % vs ~60–65 %).
- **DROP:** every beat (when BPM ≤ 150 / IBI ≥ 400 ms, else every 2nd) for **at most 2 bars**, then automatically step down to **half-time** (every 2nd beat) — keeps musical momentum without long continuous bursts.

## Verification gates
- Pure Dart unit tests for the step scheduler, envelope timing (70/120 ms hold, τ 110/150 ms), 150 ms ON/OFF fallback, 360 ms hard floor, 2-bar DROP half-time step-down, NO PULSE grace-to-OFF, and whole-bar group inversion.
- `flutter analyze --no-pub` clean, touched suites green, `make eval` non-regression before any merge.
- Field A/B per phase: Phase 0 (`shc_enabled=1` baseline + torch lead) → Phase 1+3 (`fe_punch_tau_ms` 150 vs 110, `torch_calls_per_min`, stuck = 0) → Phase 2 (section hierarchy).

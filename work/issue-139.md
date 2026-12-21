# Issue 139 — Ableton Link clock-stability upgrades (`ts2_skew_enabled`, `native_ts_lpf_enabled`)

## Motivation
From the 2026-12-20 comparative architecture review (Ableton Link design):
1. **Group clock drift (`TimeSync`):** `TimeSync` (`lib/audio/time_sync.dart`) currently estimates only a flat offset (`hostTime = localMs - _offsetMs`). Crystal frequency mismatch between phones (typically 20–100 ppm = 1.2–6 ms/min) causes client grids to drift linearly during Wi-Fi/NAN pong outages or long low-rate sync intervals.
2. **Android capture-latency jitter (`AudioReactivePlugin.kt`):** `updateCaptureLatency()` (~1 Hz) currently overwrites `captureLatencyMs` with a single raw `AudioTimestamp` measurement. One-sided OS thread scheduling wobble at the moment `System.nanoTime()` is read shifts all emitted audio frame timestamps for the next second by 5–20 ms.

## Design (dark-launched, zero duplication)
1. **`lib/audio/time_sync.dart` (`ts2_skew_enabled = 0`, `ts2_max_skew_ppm = 300`):**
   - Extends `TimeSync` in place (no parallel clock class).
   - When `ts2_skew_enabled >= 0.5`:
     - Estimates linear clock skew `skewMsPerMs` via O(n) linear regression (OLS) over low-RTT samples (`rtt <= bestRtt + max(4, 0.5 * bestRtt)`) in the sliding window (requires ≥ 4 clean samples spanning ≥ 2000 ms; unbiased under 1 ms integer timestamp quantization).
     - Clamps skew to `±ts2_max_skew_ppm` (clamped `10..1000` ppm, default `300` ppm) and smooths updates (EMA α = 0.25).
     - Advances the anchor `_offsetMs` by `_skewMsPerMs * dtMs` before slew-limiting so the slew limiter tracks residuals instead of fighting crystal drift.
     - On OS clock steps (`|err| > ts2_jump_ms`, or a clean incoming pong with `rtt <= ts2_jump_ms` and `|offset - _offsetMs| > ts2_jump_ms`), snaps immediately, drops stale pre-step samples and zeroes skew so a step never biases the slope.
     - `hostTime(localMs)` extrapolates `localMs - (_offsetMs + _skewMsPerMs * dt)` with `dt` clamped to `[-60 s, +300 s]`.
   - When `ts2_skew_enabled < 0.5` (default): byte-identical to previous behavior.
2. **`android/.../AudioReactivePlugin.kt` + `lib/core/dsp_params.dart` (`native_ts_lpf_enabled = 0`):**
   - Pre-allocated 16-sample ring + scratch buffer (zero allocations on audio thread, reset in `resetDspState()`).
   - When `native_ts_lpf_enabled >= 0.5`, replaces the raw single-sample `captureLatencyMs` write with the lower-quartile (25th percentile) of the last up to 16 readings — rejecting both positive OS scheduling spikes and single negative HAL glitches.
   - iOS (`AudioReactivePlugin.swift`) is out of scope in this change.

## A/B expectation
- `ts2_skew_enabled = 1` (alongside `ts2_enabled = 1`): reduced inter-device drift during pong gaps in `sync_sum` telemetry and `tools/sync_clicks.py` (target: < 2 ms error after 60 s outage at 80 ppm drift vs ~5 ms without skew).
- `native_ts_lpf_enabled = 1`: tighter `goff` IQR and reduced 1 Hz sawtooth in emitted audio timestamps (`se_audio_clock = 1`).

## Revert
- Remote kill switch: `ts2_skew_enabled = 0`, `native_ts_lpf_enabled = 0`.
- Code revert: `git revert <commit>`.

---

# Legal compliance pack (PR #34, 2026-12-20)

Scope (owner OK 2026-12-20): PrivacyInfo.xcprivacy, iOS Info.plist cleanup, safety risk doc,
telemetry retention, consent proof. NOT in scope: stronger photosensitivity/flash warning
(goes to the intro screens later), terms/privacy web copy, store forms, trademark.

- iOS `PrivacyInfo.xcprivacy` added + wired into Runner Resources. Declares opt-in diagnostics
  (not linked, no tracking) and required-reason APIs CA92.1, C617.1, 35F9.1, E174.1.
  Unverified: no Xcode run here — check "Generate Privacy Report" on the Mac/CI build.
- Removed deprecated `NSBluetoothPeripheralUsageDescription`. `UIBackgroundModes`
  (bluetooth-central/peripheral) deliberately KEPT: removal changes BLE behaviour and needs a phone test.
- `ConsentRecord`: local proof (policy version, UTC time, app version, state); wiped by Delete my data.
- `supabase/20261220_telemetry_retention.sql`: `purge_old_telemetry(days, dry_run)`; NOT applied/scheduled.
- `docs/SAFETY_RISK_ASSESSMENT.md`.

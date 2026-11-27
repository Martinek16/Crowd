# Issue 72 — Fast Multi-Transport Group Discovery, Honest Host Radio Warnings & `BlePlugin.kt` Hardening

**Status:** VERIFIED (pending commit / APK build)
**Date:** 2026-11-25
**Scope:** `lib/core/app_health_diagnostics.dart`, `lib/features/home/home_nearby_controller.dart`, `lib/features/home/home_screen.dart`, `lib/features/group_mode/group_controller.dart`, `lib/features/group_mode/group_repository.dart`, `lib/features/settings/setup_screen.dart`, `lib/features/visualizer/visualizer_screen.dart`, `android/app/src/main/kotlin/com/crowd/lightshow/BlePlugin.kt`

---

## Symptom & Evidence

1. **Slow peer discovery recovery (Home green card stuck on "Searching…"):**
   - Z Fold (`RFCT81MLD2L`) logcat (`1.7.3+149`) confirmed Wi-Fi + Bluetooth radios were down on that device (`cmd wifi status` = `Wifi is disabled`, `bluetooth_on = 0`, `eventErrNanWifiOff`, `LocalOnlyHotspot failed: 2`, UDP `errno = 101`), so peers could not discover it over any radio.
   - Across normal phones, [HomeScreen](lib/features/home/home_screen.dart) only retried discovery every `20 s` (`_rescanEvery`), ran full `startDiscovery()` teardown/rebuild on each rescan, ignored taps while in `Searching`/`No network`, and [GroupRepository](lib/features/group_mode/group_repository.dart) broadcast `roomAnnounce` every `2 s` instead of `1 s`.
2. **Host radio warnings hidden on `SetupScreen`:**
   - [GroupRepository.networkWarnings](lib/features/group_mode/group_repository.dart) (`eventErrNanWifiOff`, `eventErrHotspotUnavailable`) was listened to only on `GroupModeScreen`, not on `SetupScreen` where hosting begins, leaving offline/radio-broken hosts showing a QR code without explaining that no transport came up.
3. **`BlePlugin.kt` `LocalOnlyHotspot` & scanner hardening (Android-only native):**
   - Z Fold logcat showed `startLocalOnlyHotspot failed: IllegalStateException Caller already has an active LocalOnlyHotspot request` when a new attempt raced a pending request.
   - `scannedDevices` in `BlePlugin.kt` cached BLE peripheral addresses for the entire scan lifetime without retry expiry, and `onScanFailed` left stale `unifiedScanner`/`unifiedScanCallback` non-null so subsequent `startScanning()` calls were no-ops.

---

## Changes

1. **Kill switch `net_fast_discovery_enabled`** (`AppHealthDiagnostics.fastDiscoveryEnabled`, default ON `1`, logged as `remote_cfg.nfd` in `VisualizerScreen`).
2. **Pure-Dart `DiscoveryRescanSchedule`** (`lib/features/home/home_nearby_controller.dart`):
   - Bursts every `4 s` for `32 s`, then relaxes to `12 s`, while limiting full NAN resubscribe to every `16 s` (falls back to `20 s` when `net_fast_discovery_enabled = 0`).
3. **Host beacon & non-destructive `refreshDiscovery`**:
   - `_announceInterval` tightened from `2 s` to `1 s` in `GroupRepository`.
   - `GroupRepository.refreshDiscovery({bool resubscribeNan = false})` and `GroupController.refreshDiscovery` refresh subnet broadcasts, ensure UDP client socket + BLE scanning stay active, and re-stamp/re-subscribe NAN without tearing down the room stream.
4. **Adaptive Home discovery & tap-to-refresh** (`lib/features/home/home_screen.dart`):
   - Drives discovery retries via `DiscoveryRescanSchedule`, preserves `RadioCircuitBreaker` protection, and triggers immediate refresh when tapping the card in `searching` / `noNetwork`.
5. **Host radio warnings on `SetupScreen`** (`lib/features/settings/setup_screen.dart`):
   - Subscribes to `GroupRepository.networkWarnings` and renders localized `eventErrNanWifiOff` / `eventErrHotspotUnavailable` inside the show card footer until link recovers or hosting restarts.
6. **Android `BlePlugin.kt` guards** (Android-only; iOS BLE plugin out of scope — verified only during Android APK build):
   - Serialize `startLocalOnlyHotspot` with `hotspotRequestInFlight` (`HOTSPOT_IN_FLIGHT`).
   - Replace unbounded `scannedDevices` set with `scannedDevicesAtMs` (`GATT_RETRY_COOLDOWN_MS = 10_000 ms`).
   - Reset `unifiedScanner`/`unifiedScanCallback`/scan flags on `workerHandler` in `onScanFailed`.

---

## Result

- **`python .claude/hooks/verify.py`:** `OK` (`105 s`)
  - `flutter analyze --no-pub`: `No issues found!` (`19.2 s`)
  - `flutter test` (`12` owning targets): `+1117: All tests passed!` (`62 s`)
  - **Android build:** `BlePlugin.kt` compiled cleanly inside `1.7.3+150` release APK (`GIT_SHA=f250cf1-dirty`, `75.8 MB`, `280.9 s`; iOS BLE remains out of scope).
- Round 1 `adversarial-reviewer` fixes applied (`GroupController.startDiscovery` cleanup & `isClientDiscovering`, `GroupRepository.refreshDiscovery`/`_startClientNan` post-await checks, `BlePlugin.kt` `completedDevices` + `unifiedGattClients` + generation-gated `hotspotRequestInFlight` & `onScanFailed` check, `HomeScreen` `fastDiscoveryEnabled` gating + 1 s tap throttle, plus recovery/reset unit tests).
- **`adversarial-reviewer` (Round 2):** **`VERDICT: PASS`**.

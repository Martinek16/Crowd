# Issue 70 — Non-Blocking Radio HAL Protection & Full App Health Diagnostics

**Date:** 2026-11-24
**Scope:** Android native radio plugins + Dart startup/Home/session diagnostics + Webapp App Health view

---

## Problem

1. **Main-thread stalls on devices with damaged/degraded Wi-Fi/BT hardware (e.g. Samsung Z Fold4):**
   - Opening Crowd lands on `HomeScreen`, which immediately triggers `NetworkLockService.acquire()` and `GroupRepository.startDiscovery()` — and retries every 20 s via `_rescanTimer`.
   - `MainActivity.kt` called `WifiManager` (`createMulticastLock`, `acquire`, `setWifiLocks`, `release`, `isWifiEnabled`, `currentSsid`) synchronously on the Android UI main thread.
   - `WifiAwarePlugin.kt` (`isAvailable`, `startSession`, `getState`, `stop`) and `BlePlugin.kt` (`startScanning`, `startScanningForIosHost`, `startAdvertising`, `startHotspot`, `cleanup`) called `WifiAwareManager` and `BluetoothAdapter` / `BluetoothLeScanner` on the UI thread, and several `BluetoothLeScanner.startScan` / `adapter.isEnabled` calls lacked `Throwable` guards and Dart-side `ble_channel.dart` had no timeouts.
   - `HeroBackground` ran a continuous 12 s linear-gradient `AnimationController.repeat()` repaint loop over the entire screen even when the UI was dropping frames or janking.
2. **Zero non-visualizer diagnostics in telemetry:**
   - Frame timing (`frame_p95_ms`, `frame_drop_pct`) only ran inside `VisualizerScreen`. Cold startup duration, first frame latency, Home/UI frame jank, native radio IPC stalls/errors/timeouts, and circuit-breaker trips were completely invisible in `app_sessions` and the webapp.

---

## Design

### 1. Native Android Single-Thread Offload & `Throwable` Guards
- **`MainActivity.kt`**: Dedicated `HandlerThread("CrowdWifiLock")` serializes all `WifiManager` lock/SSID/enabled calls and lifecycle state updates (`resumed`, `wifiLocksWanted`), wrapping every HAL call in `try/catch(Throwable)` and posting replies to `mainHandler`.
- **`WifiAwarePlugin.kt`**: Dedicated `HandlerThread("CrowdWifiAware")` handles `isSupported`, `isAvailable`, `getState`, `start`, and `stop` off the UI thread with `Throwable` protection, posting `MethodChannel.Result` replies via `mainHandler`.
- **`BlePlugin.kt`**: Dedicated `HandlerThread("CrowdBle")` handles scanner/advertiser/hotspot/legacy-join method calls off the UI thread, guarding `BluetoothAdapter`/`BluetoothLeScanner` and GATT setup with `try/catch(Throwable)` so broken BT HALs never stall or crash the main thread.

### 2. Pure-Dart `RadioCircuitBreaker` & `AppHealthDiagnostics` (`lib/core/app_health_diagnostics.dart`)
- **Pure Dart, deterministic (`clockMs` injected), `reset()`:**
  - `RadioCircuitBreaker`: tracks per-subsystem (`wifi_lock`, `nan`, `ble`) latency, error counts, timeouts, stalls (`>= 400 ms` by default), and circuit-breaker trips. Trips immediately on timeout or after 2 consecutive stalls/errors; holds breaker open for 60 s (`cooldownMs`) so `_rescanTimer` stops hammering a dead HAL.
  - Kill switches & clamped config via `applyRemoteConfig`:
    - `app_radio_breaker_enabled` (default ON = `1.0`; set `< 0.5` to disable breaker)
    - `app_home_anim_jank_guard` (default ON = `1.0`; set `< 0.5` to disable automatic pause of `HeroBackground` on UI jank)
    - `app_radio_stall_ms` (clamped `100..5000`, default `400`)
    - `app_radio_breaker_cooldown_ms` (clamped `5000..300000`, default `60000`)
  - `AppHealthDiagnostics`: captures `cold_start_ms`, `bootstrap_ms`, `first_frame_ms`, Home/non-visualizer `ui_p95_ms`, `ui_jank_pct`, `ui_severe_jank_frames`, `ui_max_ms`, `ui_degraded`, `anim_paused_jank`, `radio_degraded`, and per-probe snapshots (`wifi_lock`, `nan`, `ble`).
- **Telemetry Embedding (`app_sessions.report.app_health`):**
  - Embedded into `SessionReport.compute(..., appHealth: ...)` so it automatically flows into both online Supabase uploads and offline `SupabaseOutbox` / `tools/device/usb_sync.py` dumps with zero DB schema changes.
  - Upgrades `report.checks` (`system` card) to `warn` / `fail` when `radio_degraded`, `ui_jank_pct >= 15%`, or `cold_start_ms >= 4000 ms`.

### 3. Webapp Surfacing (`C:\Crowd\webapp`)
- Added `AppHealthReport` / `AppHealthProbe` types in `lib/types.ts`.
- Surfaced startup, UI jank, and radio degradation warnings in `plainDiagnostics.ts` (`system` check).
- Added section **5. Zagon, UI in radio zdravje (App Health)** inside `PlainDiagnosisBanner.tsx`.

# MS-10 — Play Store Release Guard, SDK-Accurate JIT Permissions & Calm Error Surface

> **Status:** `APPROVED (2026-11-28) — Queued After MS-09 · Sentry (EU)`  
> **Stage & Domain:** Stage 4 (Stability, Privacy & Store Compliance) · Release Engineering & Diagnostics

---

## 1. Current State & Exact Code Locations (Verified Facts)

1. **`release` build type falls back silently to debug signing (`android/app/build.gradle.kts:55-62`):**
   - When `android/key.properties` is missing, both `assembleRelease` and `bundleRelease` fall back to `signingConfigs.getByName("debug")`. A Play Store release `.aab` (`bundleRelease`) could accidentally compile with debug signing or ship un-signable.
2. **Android 13+ requests unnecessary Location permission in Group Mode (`lib/core/permissions_service.dart:168-186`):**
   - `AndroidManifest.xml:25-29` already scopes `ACCESS_FINE_LOCATION` to `android:maxSdkVersion="32"` and `NEARBY_WIFI_DEVICES` to `android:minSdkVersion="33"`.
   - However, `PermissionsService.ensureNanBle()` pushes both `Permission.nearbyWifiDevices` AND `Permission.location` (plus BLE permissions) into `toRequest` regardless of OS API level, risking confusing system prompts or Play Console permission review scrutiny on Android 13+.
3. **Raw prototype crash screen in `ErrorWidget.builder` (`lib/main.dart:117-143`):**
   - Widget build failures paint `Colors.red.shade900`, hardcoded English `'An error occurred'`, and raw `details.exception.toString()`, violating Brand v2 (`CrowdTokens`), 9-locale coverage, and production calm UX.
4. **No native Kotlin/NDK crash or ANR signal (`pubspec.yaml`):**
   - `_reportCrash` (`lib/main.dart:34-55`) captures Dart `FlutterError` / `PlatformDispatcher` / zone errors cleanly, but native JNI/audio-thread crashes and Android ANRs go unreported.

---

## 2. Target Architecture

1. **Hard Release Signing Guard (`android/app/build.gradle.kts`):**
   - Fail loudly in `gradle.taskGraph.whenReady` whenever any `*Release` `bundle` task (`bundleRelease`) runs without `android/key.properties` (while keeping `assembleRelease` usable for local Founder debug-signed sideload APKs unless `REQUIRE_RELEASE_SIGNING=true` is set, OR failing all `bundleRelease` tasks outright without `key.properties` so Play Store `.aab` artifacts can never build with debug keys).
   - Add deterministic release proguard keep rules (`android/app/proguard-rules.pro`) for native plugin classes (`AudioReactivePlugin`, `AudioCaptureService`, `WifiAwarePlugin`, crash SDK JNI symbols) so R8 minification (`isMinifyEnabled = true`) cannot strip reflection targets.
2. **SDK-Accurate Just-In-Time Permissions (`lib/core/permissions_service.dart`):**
   - Inject platform/Android SDK version provider (`int Function()? androidSdkIntProvider`) for pure-Dart unit testability.
   - On Android API `>= 33`: `ensureNanBle()` requests `NEARBY_WIFI_DEVICES` + BLE (`BLUETOOTH_ADVERTISE/CONNECT/SCAN`), **never `ACCESS_FINE_LOCATION`**.
   - On Android API `<= 32`: requests `ACCESS_FINE_LOCATION` (+ BLE on API `31–32`).
   - Verify **Solo mode** triggers zero calls to `ensureCamera()`, `ensureNanBle()`, or Bluetooth/Nearby dialogs.
3. **Warm Signal Calm Error Surface (`lib/common/crowd_error_surface.dart` + `lib/main.dart`):**
   - Extract reusable `CrowdErrorSurface` replacing `Colors.red.shade900`:
     - Matte Warm Charcoal / Warm Sand card (`CrowdTokens.surface`, 1 px `hairline` border, concise Warm Terracotta indicator icon — zero gradients, zero neon glow, zero stacked pills).
     - Localized copy across all 9 ARB files (`errorSurfaceTitle`, `errorSurfaceBody` — short, plain reassuring text; zero raw stack trace in release mode, compact optional error code only in `kDebugMode`).
     - Supports light/dark themes cleanly and renders safely without assuming ancestor `Scaffold` or `Theme` (standalone fallback tokens when built above `MaterialApp`).
4. **Opt-In Native Crash & ANR Capture (`MS-10` SDK Choice Pending Founder Sign-Off):**
   - Initialize chosen SDK (Sentry EU or Firebase Crashlytics) strictly when `analytics_opt_in == true` and `!kDebugMode`, attaching `app_version`, `app_build`, `git_sha`, `role`, and `session_id` without PII.
   - Expose dynamic opt-out toggle parity so disabling telemetry disables native crash uploads immediately.

---

## 3. Android & iOS Impact (D2 Check)

- **Android:** `proguard-rules.pro` and Gradle `bundleRelease` guard lock Play Store `.aab` integrity; API 33+ permission gating keeps Google Play Data Safety & Permissions declaration clean.
- **iOS:** Shared `CrowdErrorSurface` and opt-in-gated crash hook (e.g. Sentry Cocoa) stay 100% compatible with iOS builds and Stage 6 Xcode validation; Android SDK version branch no-ops cleanly under `Platform.isIOS`.

---

## 4. Invariants & Acceptance Criteria

- **Invariants:**
  - Solo mode never invokes camera, location, Bluetooth, or Nearby Wi-Fi permission prompts.
  - Release `ErrorWidget.builder` never exposes raw `StackTrace` or `Colors.red.shade900` to end users.
  - Native crash/ANR collection respects `analytics_opt_in == false` (`0` reports uploaded when opted out).
- **Exit Criteria:**
  1. Pure-Dart/Flutter tests in `test/core/permissions_sdk_test.dart` verify Android API 34 (`>= 33`) requests `NEARBY_WIFI_DEVICES` without `location`, API 30 (`<= 32`) requests `location`, and Solo mode requests neither.
  2. Widget test in `test/app/crowd_error_surface_test.dart` renders `CrowdErrorSurface` in Light & Dark modes, `320 px` width & `2.0×` text scale with `0` overflows, all 9 locales resolved, and zero raw exception details shown in release simulation.
  3. Gradle dry-run / unit check confirms `bundleRelease` fails loudly without `key.properties` while local debug workflows remain unaffected.
  4. Founder physical build of signed Release `.aab` uploads cleanly and logs one synthetic test error/ANR cleanly under opt-in.

# Issue 62: Build 1.7.1+145 — Wi-Fi Aware Alignments (iOS WiFiAwareServices Dictionary, Apple Entitlements & Android 14+ Aware Pairing Detection)

## 1. Problem Description & Background
Following updated official documentation releases from Apple and Google for Wi-Fi Aware (Neighbor Awareness Networking / NAN) and local P2P networking:
1. **iOS Service Schema Invalidation:**
   - Apple's official documentation defines `WiFiAwareServices` in `Info.plist` strictly as a dictionary mapping service names to their capabilities (`Publishable` and `Subscribable`), whereas Crowd previously declared it as a flat `<array>` of strings.
2. **Missing Apple Entitlements:**
   - Official iOS 26+ / Wi-Fi Aware adoption requires declaring the `com.apple.developer.wifi-aware` entitlement with `Publish` and `Subscribe` values in `Runner.entitlements` and referencing `CODE_SIGN_ENTITLEMENTS` in `project.pbxproj`.
3. **Android 14+ (API 34) Aware Pairing Capability Visibility:**
   - Android 14 introduced Wi-Fi Aware Pairing (NAN 4.0 / `AwarePairingConfig`), but chipset support varies widely across Qualcomm/MediaTek hardware. Crowd lacked detection for `mgr.characteristics?.isAwarePairingSupported`, preventing telemetry and network state from knowing whether the host device supports NAN 4.0 pairing.
4. **Version Bump:**
   - Upgraded version to 1.7.1+145 in `pubspec.yaml`.

## 2. Solutions Applied
1. **iOS `Info.plist` Dictionary Schema:**
   - Replaced flat array with the required dictionary format containing `<key>_crowd-sync._udp</key>` with `<dict><key>Publishable</key><dict/><key>Subscribable</key><dict/></dict>`.
2. **Apple Capability Entitlements:**
   - Created `ios/Runner/Runner.entitlements` declaring `com.apple.developer.wifi-aware` array with `Publish` and `Subscribe`.
   - Wired `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;` into Debug, Profile, and Release configurations in `ios/Runner.xcodeproj/project.pbxproj`.
3. **Native Aware Pairing Support Detection:**
   - In `WifiAwarePlugin.kt`, added `isAwarePairingSupported()` checking `mgr.characteristics?.isAwarePairingSupported` on API 34+ (`Build.VERSION_CODES.UPSIDE_DOWN_CAKE`), caught defensively against `Throwable` to safeguard against OEM driver anomalies.
   - Wired `isAwarePairingSupported` through `buildStateMap()` in both Android and iOS (`WifiAwareStub.swift`).
   - Extended Dart model `WifiAwareState` with `isAwarePairingSupported` (defaulting to `false`, non-breaking).
4. **Regression & Compatibility Verification:**
   - Added unit test in `test/domain/models/wifi_aware_state_test.dart` for default state and `fromMap` parsing of `isAwarePairingSupported`.
   - Verified `dsp_config` row 10 compatibility for version 1.7.1 via `tools/cfg_write.sh check`.

## 3. Verification & Results
- `flutter test test/domain/models/wifi_aware_state_test.dart`: 9 tests passed.
- `tools/cfg_write.sh check`: Verified complete row 10 (224 keys) for version 1.7.1.
- `flutter analyze --no-pub`: 0 issues found.

# Issue 90 — Cross-Platform & Legacy-Device Networking Resilience

Branch: `feat/networking-cross-platform-resilience`
Base: `main` (`f017cf0`)
Date: 2026-12-06

## Problem
1. **Android 10+ (API 29+) devices without Wi-Fi Aware hardware** could not auto-join another Android host's `LocalOnlyHotspot` (`BlePlugin.kt` returned `false` on `Build.VERSION_CODES.Q+`), blocking offline group sync for mid-range/older Android phones without NAN chips or when NAN fails.
2. **Mixed Android ↔ iOS offline joins without Bluetooth** lacked a visual fallback: `Invite QR` only carried the 6-character code, so if Bluetooth was OFF or BLE permissions were denied, guests on `LocalOnlyHotspot` had no automated way to join the host's hotspot.
3. **Direct-code joins under router AP / Client Isolation** waited 30 s silently even if a reachable NAN peer surfaced mid-attempt, and telemetry did not distinguish zero incoming UDP traffic on Wi-Fi (`wifi_isolated_suspect`).

## Design & Dark Launch Flags (Default OFF in Dart)
- `net_android_hotspot_join_enabled` (default `false`): enables Android API 29+ `ConnectivityManager.requestNetwork` + `WifiNetworkSpecifier` in `BlePlugin.kt` strictly on explicit user-initiated joins (`joinHotspotNetwork`), never from passive Home BLE scanning. Includes 20 s native / 25 s Dart timeout, `workerHandler` serialization, input UTF-8 byte validation, and `leaveNetwork()` teardown on `GroupRepository.stop()` (not on `stopScanning()`).
- `net_qr_hotspot_enabled` (default `false`): embeds validated offline `LocalOnlyHotspot` credentials inside the `Invite QR` URL fragment (`https://crowdapp.live/join/<CODE>#s=<ssid>&p=<passphrase>` — never sent over HTTP per RFC 3986, omitted from `SharePlus` text links, ignored by external deep links in `app.dart`, and parsed safely by `parseCrowdJoinPayload` with strict UTF-8 / control-char bounds). When present, `QRScannerScreen` skips the 3 s local-discovery grace wait and `EventInfoScreen` connects to the hotspot before joining.
- Always-on low-risk improvements:
  - `GroupRepository.udpRxCount` resets per discovery/session and logs `wifi_isolated_suspect` on Wi-Fi 30 s join timeouts when 0 UDP packets arrived.
  - `EventInfoScreen` promotes matching discovered rooms (including NAN peers) on the 6 s and 15 s resend attempts.
  - `BleChannel.joinNetwork` timeout raised to 25 s (exceeding native 20 s) so both Android `WifiNetworkSpecifier` and iOS `NEHotspotConfiguration` system dialogs never time out prematurely.
  - `BlePlugin.swift` guards empty SSIDs before `NEHotspotConfiguration`.

## Verification
- Pure-Dart unit & widget tests:
  - `test/features/group_mode/group_repository_hotspot_qr_test.dart` (QR payload fragment codec, `udpRxCount`, unconditional UDP rebind in `joinHotspotNetwork`, `leaveHotspotNetwork` + `startDiscovery` teardown)
  - `test/core/app_health_diagnostics_test.dart` (`net_android_hotspot_join_enabled`, `net_qr_hotspot_enabled` default OFF, numeric & string parsing, reset)
  - `test/features/group_mode/ms03_solo_and_join_test.dart` (`EventInfoScreen` QR hotspot pre-connect gating, Cancel race abort & `leaveHotspotNetwork`, deterministic NAN resend promotion)
- `python .claude/hooks/verify.py`: `flutter analyze --no-pub` (`No issues found!`), `flutter test` across 9 scoped targets (`1223` tests passed).
- `qa-specialist` review (`04b20b5b-6e4d-4c9d-8707-e4fe8ed3da48`): `VERDICT: PASS` (note: `VisualizerScreen._exitVisualizer` only calls `leaveHotspotNetwork()` on client exit — zero audio/DSP/visual changes).
- **UNVERIFIED (requires Android APK & iOS Xcode build):** `android/app/src/main/kotlin/com/crowd/lightshow/BlePlugin.kt` and `ios/Runner/BlePlugin.swift` do not compile inside `verify.py` (audited by reading).

## Owner Real-Radio Field Test Plan
Enable on a B-arm config row (`net_android_hotspot_join_enabled=1`, `net_qr_hotspot_enabled=1`):
1. Android host (Wi-Fi OFF) -> `Your show` -> open `Invite QR`.
2. iOS guest (BLE OFF) scans QR -> verify snackbar + `NEHotspotConfiguration` prompt -> Connect -> UDP `JOIN_ACK` + live sync ticks.
3. Android 10–15 guest (BLE OFF) scans QR -> verify snackbar + Android `WifiNetworkSpecifier` picker -> Connect -> UDP `JOIN_ACK` + live sync ticks; also test cancelling picker returns cleanly without hang.
4. Exit show -> verify `leaveNetwork` unbinds process network and internet resumes cleanly.
5. Scan QR with normal phone camera -> verify only `/join/<CODE>` is opened in browser (no credentials sent to server).

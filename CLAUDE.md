# CLAUDE.md — Crowd App

## Project Summary
Flutter audio-reactive visualizer app (Android + iOS). Phones display real-time light shows synced to music via Wi-Fi Aware (NAN) P2P — **no internet, no router, no hotspot required**.

---

## Development Commands

```bash
# Run (debug)
flutter run

# Analyze (must stay 0 errors, 0 warnings)
flutter analyze

# Build APK (release)
flutter build apk --release

# Build iOS (release)
flutter build ios --release

# Run tests
flutter test
```

---

## Architecture

```
lib/
├── main.dart                   # Entry: error handlers, SharedPreferences, Riverpod
├── app/
│   ├── app.dart                # MaterialApp, theme (#F7F4EE surface, #1FA2AD accent), portrait lock
│   └── di.dart                 # Riverpod providers (all singletons)
├── audio/                      # DSP pipeline (BPM, bands, FFT bridge)
│   ├── audio_analyzer.dart     # Main orchestrator: BPM, bands, centroid, energy
│   ├── audio_features.dart     # Wire format: 44 bytes (11 floats)
│   ├── beat_detector.dart      # IOI histogram BPM + phase
│   └── auto_gain.dart          # Dual-window RMS AGC
├── common/
│   ├── models.dart             # Enums: EffectStyle, VisualizerRole, ColorPalette
│   ├── app_state.dart          # AppStateNotifier (SharedPreferences, 500ms debounce)
│   └── responsive.dart         # context.dp() / context.sp() scaling
├── core/
│   ├── binary_protocol.dart    # Packet: [Type:1][Seq:4][Len:2][Payload:N]
│   └── udp_transport.dart      # UDP socket isolate, port 4444
├── features/
│   ├── visualizer/             # Main UI + effects
│   │   ├── visualizer_screen.dart    # 1200-line main widget
│   │   └── visualizer_effects.dart   # SwapEffect, PulseEffectV2, BarsEffect, FlashEffect
│   ├── group_mode/
│   │   └── group_repository.dart     # UDP join/ACK + Wi-Fi Aware, 451 lines
│   └── settings/               # User preferences
├── platform/
│   └── channels/
│       ├── device_state_channel.dart
│       └── wifi_aware_channel.dart
└── styles/                     # Preview-only style system (separate from visualizer_effects)
```

**Native layers:**
- `android/…/WifiAwarePlugin.kt` — NAN discovery + data path + UDP socket
- `ios/Runner/WifiAwareStub.swift` — NAN via NWListener/NWBrowser (iOS 26+)
- `android/…/AudioReactivePlugin.kt` — FFT, 512-pt + 2048-pt sub-bass ring buffer
- `ios/Runner/AudioReactivePlugin.swift` — Same, pre-allocated arrays

---

## Key Conventions

### State Management
- **Riverpod** with `StateNotifier` — all providers in `lib/app/di.dart`
- `AppStateNotifier` handles all persisted settings (SharedPreferences)
- Group state via `GroupController` (StateNotifier)

### Networking
- UDP port **4444** for both host and client sockets
- Host broadcasts to `255.255.255.255`; clients **bind** to port 4444 (not ephemeral)
- Wi-Fi Aware (NAN) is the **only** transport — no internet/router/hotspot
- Packets: `[Type:U8][Seq:U32LE][Len:U16LE][Payload:N]`
- SyncTick = 61 bytes: AudioFeatures(44) + BPM(F32) + BeatPhase(F32) + Conf(F32) + Energy(F32) + IsBeat(U8)

### Responsive UI
- Always use `context.dp(size)` for dimensions, `context.sp(size)` for fonts
- Design baseline: 390 px (iPhone 14 Pro); clamp 80–130%
- Remove `const` from widgets that use responsive helpers

### Effect System
- `VisualizerEffect.paint(canvas, size, features, deltaTimeMs)` — always pass `deltaTimeMs`
- Time-based smoothing: `exp(-k * dt)` not fixed lerp
- `VisualizerStyle` (lib/styles/) is preview-only; `VisualizerEffect` (lib/features/visualizer/) is runtime

### Logging
- Use `AppLogger.d/i/w/e('Tag', 'message')` — never `print()`
- Log level set to warning in production

---

## Wire Formats

| Format | Size | Layout |
|--------|------|--------|
| AudioFeatures | 44 bytes | Env(F32) Onset(F32) Band0–5(F32×6) RMS(F32) Peak(F32) Centroid(F32) |
| SyncTick payload | 61 bytes | AudioFeatures(44) BPM(F32) BeatPhase(F32) Conf(F32) Energy(F32) IsBeat(U8) |
| BinaryPacket header | 7 bytes | Type(U8) Seq(U32LE) Len(U16LE) |

---

## Critical Constraints

1. **NAN-only**: App must work with no internet, no WiFi router, no hotspot — only Wi-Fi Aware P2P
2. **NAN data path limit**: ~4–8 simultaneous connections per device; clients >8 need NAN message fallback (Sprint 1)
3. **iOS 26+ only** for NAN; requires entitlement `com.apple.developer.wifi-aware`
4. **Android ↔ iOS NAN incompatibility**: Android uses NAN SDF, iOS uses Bonjour/mDNS — cross-platform planned Sprint 5
5. **Client must bind port 4444** (not 0) to receive broadcast sync ticks
6. **NAN data path requires both sides** to register NetworkRequest — client must call `connect(peerId)` after JOIN_ACK
7. **UDP transport is an isolate** — killed on app pause, must restart on resume

---

## Known Issues / Pre-existing Lints

These 3 info-level lint messages are pre-existing (not regressions):
- `group_repository.dart:340` — `use_null_aware_elements`
- `group_repository.dart:364` — `use_null_aware_elements`
- `debug_overlay.dart:137` — `prefer_interpolation_to_compose_strings`

Do **not** attempt to fix these with `?'pin': pin` — the `invalid_null_aware_operator` error will result.

---

## Android Native Notes

- `AudioCaptureService.kt` must be started BEFORE `audioRecord.startRecording()` (foreground service)
- Manifest requires: `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE` (API 34+), `foregroundServiceType="microphone"`
- Sub-bass: 2048-sample ring buffer, FFT run on unrolled ring buffer with Hann window; binHz=23.44 Hz resolves 20–60 Hz
- NAN PSK: `"crowd_nan_sync_2026"`, port `4446`

## iOS Native Notes

- All FFT arrays pre-allocated in `init()`: `windowedSamples`, `fftRealPart`, etc. (512-pt + 2048-pt sub-bass)
- `AVAudioSession.interruptionNotification` observer handles calls/Siri; `restartAfterInterruption()` re-activates on `.shouldResume`
- NAN via `NWParameters.dtls` + `requiredInterfaceType = .wifiAware` (iOS 26+)
- Peer ID stored as `endpoint.debugDescription` (not real IPv6)

---

## Testing

```
test/
└── (add unit tests for: BeatDetector, AudioAnalyzer, BinaryProtocol, GroupRepository)
```

Run `flutter analyze` before every commit — must be 0 errors, 0 warnings.

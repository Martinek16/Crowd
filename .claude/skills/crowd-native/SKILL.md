---
name: crowd-native
description: Android (Kotlin) and iOS (Swift) platform-layer rules for Crowd — audio capture lifecycle, FFT buffer setup, audio-session interruption handling, and mid-session native config push. Use when editing android/app/src/main/kotlin/** or ios/Runner/**, especially AudioReactivePlugin, AudioCaptureService or WifiAwarePlugin.
---

# Crowd — Native Notes

## Android

- `AudioCaptureService.kt` must start **BEFORE** `audioRecord.startRecording()`.
- Foreground service requirements: `FOREGROUND_SERVICE_MICROPHONE` permission, `foregroundServiceType="microphone"` on API 34+.
- `AudioReactivePlugin.kt`: 512-pt FFT + 2048-pt sub-bass ring, `binHz = 23.44`.
- `WifiAwarePlugin.kt` handles NAN discovery/data path.

## iOS

- FFT arrays are pre-allocated in `init()` — do not allocate in the audio callback.
- `AVAudioSession.interruptionNotification` → call `restartAfterInterruption()` on `.shouldResume`.
- NAN via `NWParameters.dtls` + `.wifiAware`; iOS 26+ only.

## Native config

The native config subset is pushed mid-session via `pushNativeConfig(DspParams.nativeConfigMap())` — no restart needed for threshold changes.

## Change procedure

1. Kotlin DSP files (`AudioReactivePlugin`, `WavFileSource`, `OctaveDemotion`, `AudioTrace`)
   also run on the JVM in `tools/jvm-harness` for `make eval`. Keep the file-capture path free of
   new Android runtime calls. `python .claude/hooks/verify.py` compiles them (~10 s, needs the
   Android Studio JBR, found automatically).
2. Any other `.kt` and every `.swift` file compiles only in an app build — verify.py reports
   them UNVERIFIED. Say so in the report; the owner builds.
3. A native behaviour change must be mirrored Kotlin <-> Swift with identical config key names,
   clamps and defaults, or the report must state that iOS is out of scope.
4. New native tuning goes through `DspParams.nativeConfigMap()` -> `pushNativeConfig`, default off.
5. Audio-path change = eval gate (CLAUDE.md): `make eval-compare BRANCH=<branch>` after commit.
6. Owner device test: list the exact steps (phone model, source, what to watch in the show log).

Also: `ios/Runner/WifiAwareStub.swift` is the real iOS `WifiAwarePlugin` despite its name.

# issue-103 — iOS: mic permission in the cloud IPA + mic resumes after an interruption

## Situation (owner, 2026-12-11)
An earlier iOS build opened, the show started, nothing reacted: the mic was off and the app
behaved as if another app held it. The owner fixed it on the Mac but the fix never reached
git. Nothing iOS-related was uncommitted in `C:\Crowd\crowd` either. Owner OK to fix and merge.

## 1. `ios/Podfile` was never in the repo
`permission_handler_apple` 9.4.7 compiles each permission out unless the Podfile defines its
macro. Without `PERMISSION_MICROPHONE=1`, `Permission.microphone.request()` returns
`permanentlyDenied` with no system prompt, so `ensureMic` fails and `_startAudio` never runs.
Flutter regenerates a plain Podfile on a fresh checkout, so every cloud build (`ios-ipa.yml`)
had this. Fix: commit Flutter's Podfile template + `PERMISSION_MICROPHONE=1`,
`PERMISSION_CAMERA=1` (QR join). Location/Bluetooth stay off: their paths are Android-only.
`Debug/Release.xcconfig` get the `#include?` lines Flutter adds when it writes a Podfile.

## 2. Mic stayed off after an audio interruption
`AudioReactivePlugin.swift`: on `.began` the engine stops but `isRunning` stays true; it only
restarted on `.ended` with `.shouldResume`, which iOS often omits. Then every watchdog
`start` answered "already running" without capture. Fix: `.ended` always restarts (guarded
against a double tap if a route change already restarted it), and `start` tears down and
restarts when `isRunning` is true but the engine is not.

No kill switch: native capture recovery, no show/DSP behaviour changes; Android untouched.
Not compiled here (no Mac); verified by the `ios-ipa` workflow on the branch.
Revert: `git revert <merge sha>`.

## Not done (needs a paid account or out of scope)
Wi-Fi Aware entitlements; `mediaServicesWereReset` / `AVAudioEngineConfigurationChange`
handling (the Dart audio watchdog already restarts capture).

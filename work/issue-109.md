# issue-109 — iOS: mic stops right after a show starts (2nd round after issue-103)

## Field (owner, 2026-12-12, 1.0.0+154 on iPhone via Mac)
issue-103 did not fix it. The owner's diagnosis on the Mac:
1. right after the start iOS calls `onCancel` on the event channel and the engine stops;
2. every start itself posts an `AVAudioSession` `categoryChange` route change, which
   restarted capture and wiped the DSP state;
3. the first mic start takes over 2 s, so Dart gives up and falls back to simulated audio.

## Fix
1. `AudioReactivePlugin.swift` `onCancel` only drops the sink, as Android's does. Capture
   stops on the explicit `stop` call (Flutter's EventChannel also sends a cancel before a
   re-listen). `AudioReactiveController.dispose` now stops native capture explicitly.
2. `handleRouteChange`: `.categoryChange` restarts only when the category is no longer
   `.playAndRecord`, i.e. someone else changed it. Headphone/BT in/out still restart.
3. `AudioReactiveBridge` start timeout 2 s -> 8 s (`defaultStartTimeout`); on a timeout it
   sends `stop` so a late native start does not keep running behind the fallback.

Tests: `test/audio/audio_reactive_bridge_test.dart` (slow start succeeds, timeout stops
native, a start error is no timeout). analyze clean, full suite green. Swift checked by the
`ios-ipa` workflow. No kill switch: native capture lifecycle only, no show behaviour.
Revert: `git revert <merge sha>`.

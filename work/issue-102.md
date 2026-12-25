# issue-102 — 1.0.0+153: octave hold + an iPhone build without a Mac

## Situation (owner, 2026-12-11)
No Mac at hand, free Apple account for now. 1.0.0+152 (issue-92) was never installed: the
iPhone still runs 151. The owner wants the next install to be the one that lasts until the
official release: every lever in it dark, checked as far as possible before it reaches the phone.

## 1. Octave hold (`tjh_oct_hold_ms`, `tjh_oct_stable_ms`, dark)
**Evidence.** iPhone session 96533e53 (151): 18 of 20 tempo jumps in 3.5 min were
88 <-> 174 BPM every 5-10 s. The live row's TempoJumpHold (scope 1, hold 2 s, stable 20 s)
cannot touch it: neither side ever stands 20 s, so no jump is a candidate, and a 2 s hold
could not outlast a 5-10 s half-cycle anyway (issue-92, "First iPhone A/B session").

**Change.** `TempoJumpHold`: octave candidates (scope >= 1) use their own stability
requirement and hold. `tjh_oct_hold_ms` 0 = inherit `tjh_hold_ms`, else clamp 500-20000;
`tjh_oct_stable_ms` < 0 = inherit `tjh_stable_ms`, else clamp 0-60000. Same 2 x hold ceiling:
a real octave change is late by at most 2 x `tjh_oct_hold_ms`, never lost. Defaults inherit,
so the build behaves exactly as 152 until the row sets them. `remote_cfg.tjho` logs the hold.

**Tests.** `test/audio/tempo_jump_hold_test.dart` group "octave hold": the field ping-pong
is published with the field row alone (the defect, reproduced) and never with the octave keys;
a real octave change is adopted after the octave hold; a wandering excursion is released at
2 x hold; scope 0 ignores the keys; 3:2 / 4:3 keep the general values; clamps.

**Eval — phone traces** (`tools/eval/sweep.py`, 7 real-music traces, 214 min; base = live row 15:
nsj + bank_veto_cooldown 10000 + tjh scope 1, hold 2 s, stable 20 s):
| arm (oct hold / oct stable) | jumps | returns <= 10 s | octave | 3:2/4:3 | swaps/min | on-grid | holds > 5 s |
|---|---|---|---|---|---|---|---|
| live row 15 | 282 | 90 | 43 | 98 | 64.6 | 0.9929 | 0 |
| 6 s / 3 s | 262 | 77 | 21 | 98 | 64.5 | 0.9932 | 0 |
| **8 s / 3 s** | 258 | 75 | 16 | 99 | 64.4 | 0.9932 | 0 |
| 12 s / 3 s | 254 | 74 | 11 | 98 | 64.3 | 0.9929 | 0 |
| 8 s / 0 s | 257 | 75 | 15 | 99 | 64.4 | 0.9930 | 0 |
| 8 s / 8 s | 264 | 81 | 24 | 98 | 64.5 | 0.9930 | 0 |
Octave jumps -63 % (8 s) to -74 % (12 s); swaps, on-grid and holds unchanged. (Sweep ran before
the review fix below, which only changes excursions that switch class.)

**Eval — corpus** (78 tracks, runs 1, deterministic, base = live row 15 on this branch = **65.35**,
identical to the issue-92 sweep on 152 code: the dark default changes nothing):
- 8 s / 3 s: 65.14; synth_gs_x1_100_busy8 -6.73, synth_mus_accel_90_120 -2.60 -> fails the gate.
- 12 s / 3 s: 65.09; busy8 -8.31, song_11 -5.43, accel -3.24, guitar -2.53 -> fails.
- Subset of the six moving tracks (base 61.81): 4 s / 3 s 58.90 (busy8 -2.20); 6 s / 3 s 58.47;
  6 s / 8 s 62.10 (song_23 +5.88, busy8 -3.59); 8 s / 8 s 62.09 (song_23 +9.33, busy8 -6.73).
busy8 (100 BPM, busy eighths) loses on the tempo component in every arm: the hold also delays the
pipeline's own octave CORRECTION there. That is the price of the lever; no value passes the strict
gate on busy8. Decision: ship dark (default = 152 behaviour, gate passes trivially); the iPhone
in-session A/B with 6 s / 8 s decides, field evidence over synthetic (feedback: synthetic eval is
not enough). Not promoted live.

**Eval gate** (`make eval-compare BRANCH=feat/v153`, default config): 64.77 -> 64.77, every
track +0.00, PASS — the dark default is identical to main. `verify.py`: analyze clean, 1866 tests.

**Review (qa-specialist).** MAJOR fixed: the 2 x hold ceiling was taken from the current
candidate's class but measured from the excursion start, so an alias blip late in an octave
excursion was adopted at once. Now one ceiling per excursion (longest hold asked for); break-it
test `QA: an alias blip late in an octave excursion still has to hold`. MINOR fixed:
`remote_cfg.tjhs` logs `tjh_oct_stable_ms`.

**Before an in-session A/B:** `alt_b` keys must be numbers in the row, so the live row carries
the inherit values `tjh_oct_hold_ms=0`, `tjh_oct_stable_ms=-1`.

**A/B expectation (iPhone, in-session `alt_period_min=5`, `alt_b={"tjh_oct_hold_ms":…, "tjh_oct_stable_ms":…}`):**
octave `bpm_jump` per hour down, `tjh` events with `k`=s up; wrong-tempo time must not rise.

**Revert.** `tools/cfg_write.sh set tjh_oct_hold_ms=0 tjh_oct_stable_ms=-1` (config).

## 2. iPhone build without a Mac (`.github/workflows/ios-ipa.yml`)
Run by hand on a GitHub macOS runner: `flutter build ios --release --no-codesign`, packed as an
unsigned `.ipa` artifact. Sideloadly on Windows signs it with the free Apple ID and installs it
over USB; the free signature lasts 7 days (re-sign from Sideloadly, no rebuild).
Since 2026-12-25 `ci.yml` (analyze, all tests, Linux) runs first and a failure builds nothing;
tried with a test that fails on purpose (run 51736319403: `ipa` skipped, no artifact).
Needs the repository secret `DART_DEFINES_PROD_JSON` (contents of the gitignored
`dart_defines/prod.json`), set by the owner.
Not available in this install: Wi-Fi Aware / multicast / hotspot entitlements (a free Apple
ID cannot carry them; an unsigned build embeds none), so group mode over Wi-Fi Aware is off;
the solo show is not affected. Untested until the first install.

## 3. The iOS sources never compiled (found by the first cloud build, 2026-12-11)
Xcode 26.3 on the macos-15 runner: `FlutterMethodChannel.setMethodCallDelegate` (since the initial
commit), `NWListener.advertisedTXTRecord`, optional-style `flatMap` on `NWBrowser.Result.Metadata`,
`NWInterface.InterfaceType.wifiAware`, and `BlePlugin.swift` missing from the Xcode project. So
1.0.0+151 was built on a Mac from a copy with local fixes that never reached the repository; what
those fixes were is unknown. Fixed in the repository: `setMethodCallHandler` -> `handle`; TXT record
through `NWListener.Service` (iOS 16+, name only before); `txtInfo` helper; BlePlugin added to the
project; the iOS 26 `.wifiAware` branch removed (DTLS on every version — the API it used does not exist).
Third build green: `Crowd-1.0.0_153-98e3f95.ipa` (com.crowd.lightshow 1.0.0 (153), min iOS 13.0).
Untested on a device: the native group-mode paths (NAN, BLE) changed in ways the owner's 151 build may
not share; solo show paths (AudioReactivePlugin) changed only in the method-channel registration.

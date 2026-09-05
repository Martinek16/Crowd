# Cold Start & Per-Device Learning Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Recover the session start after two failed attempts at fixing it, and make per-device learning survivable — a device whose learning was reset should converge in ~3 sessions instead of ~10, and "cold device" should be visible in telemetry instead of looking like a broken one.

**Architecture:** Delete two mechanisms that measurement proved wrong, then make the learner honest about being cold. No new runtime gating is added: the one candidate signal was simulated against six real sessions and rejected before a line was written.

**Tech Stack:** Flutter/Dart, pure-Dart DSP modules with offline unit tests (`flutter test`), remote config via Supabase `dsp_version_config`.

---

## REVISION 2026-07-31 — what simulation killed, and why

The first draft of this plan proposed a `TempoSettle` module: hold the palette until
the Dart IOI estimator and the grid **agree** for N seconds, on the theory that
"locked" is not "settled". It sounded right. It was simulated against six real
sessions before implementation, using `bpm` / `dart_bpm` straight out of
`beta_dsp_log`, and it failed:

| session | agreement gate | + reject-when-railed |
|---|---|---|
| 73fa85dd | 14.0 s — safety valve | 14.0 s — safety valve |
| e02aa44e | **6.0 s "agreed"** — on dart = 192.0, the clamp | 14.0 s — safety valve |
| 5ab6f403 | **6.0 s "agreed"** — dart = 192.0 | 14.0 s — safety valve |
| bbe6a74b | 14.0 s — safety valve | 14.0 s — safety valve |
| ec89809d | **6.0 s "agreed"** — dart = 192.0 | 14.0 s — safety valve |
| 51db82d0 | 14.0 s — safety valve | 14.0 s — safety valve |

Two failure modes, no middle ground:

* **Without a rail guard** it "settles" at 6 s in three sessions — because both
  estimators sit at 192.0, which is the *clamp*, not a tempo. Agreement on a
  wrong number is not evidence. This is the exact trap documented on 07-30
  ("a value equal to the clamp is not an estimate"), reappearing in a new costume.
* **With a rail guard** genuine agreement never arrives inside the window, so
  every session falls through to the safety valve. The module would be an
  elaborate way to write `if (elapsed > 12 s)`.

A fixed 12-second delay is also the one outcome the user explicitly rejected
("stands still for half a minute"). So the whole gating idea is dropped rather
than shipped in a weaker form.

**Consequence:** the warm-up hold has no correct release signal. It was released
by `locked`, which fires ~2 s in while the tempo is still wrong; the alternative
signal does not exist in the data we have. Both the hold and the settle-stride
are therefore removed, returning the session start to the behaviour the user
described as "everything worked fairly well". The first 10 s may be imperfect —
that is accepted explicitly ("since we don't have enough data at the start it
will probably be a bit odd, just make it work as well as it can").

**Already applied in prod as immediate mitigation** (no build needed):
`se_warmup_settle_ms = 0`, `se_warmup_hold_color = 0`.

---

## Background — the field data

Session `73fa85dd` (2026-07-31 13:18, new build, learning freshly reset):

```
 1,9 s  drifting, bpm 183.7
 9,5 s  bpm_jump 183.7 -> 129.7        <- the real tempo only arrives here
10,0 s  window: uc 5 swaps, 14 pulses  <- ~1 colour change per 2 s  (the regression)
20,0 s  window: uc 4 swaps, 15 pulses
30,0 s  window: uc 15 swaps, 4 pulses  <- normal cadence resumes
```

The 5-swaps-per-10-s stretch is `se_warmup_stride = 4` behaving exactly as
designed. The design was wrong, not the implementation.

Learning: `DspLearner` moves `native_osf_beat_thresh` and its siblings by
`_stepOsf = 0.015` per session, and its own header states "~10 sessions to
converge on a venue". Nothing in telemetry records whether a device has learned
values, so a freshly reset device is indistinguishable from a faulty one — which
is precisely the confusion this session started with.

**Non-goal:** swap-timing *spread* (~1 % of swaps land within ±25 ms). That is an
onset-signal problem needing percussive-only detection (NINOS²/HPSS), native-side,
separate project.

---

## File Structure

| File | Responsibility | Change |
|---|---|---|
| `lib/features/visualizer/visualizer_effects.dart` | Remove warm-up hold + settle-stride. | Modify |
| `test/features/visualizer/swap_low_snr_test.dart` | Remove the tests for the deleted mechanisms. | Modify |
| `lib/core/device_param_store.dart` | Expose count of learned overrides. | Modify |
| `lib/core/session_event_logger.dart` | Log that count once per session. | Modify |
| `lib/features/visualizer/visualizer_screen.dart` | Call the new logger. | Modify |
| `lib/core/dsp_learner.dart` | Cold-device step scaling. | Modify |
| `test/core/dsp_learner_test.dart` | Tests for the scaling. | Modify/Create |
| `supabase/dsp_config_2026_07_31_warmup_retire_migration.sql` | Record the retirement. | Create |

---

## Task 1: Remove the warm-up hold and settle-stride

Both are dead: the hold has no correct release signal (see REVISION above), and
the stride caused the reported regression. Removing them restores the start-of-
session behaviour that was working before 07-30.

**Files:**
- Modify: `lib/features/visualizer/visualizer_effects.dart`
- Modify: `test/features/visualizer/swap_low_snr_test.dart`

- [ ] **Step 1: Delete the fields and getters**

In `lib/features/visualizer/visualizer_effects.dart`, delete the block starting
`bool _warmupHoldColor = false;` through `int _sessionStartMs = -1;` including its
doc comments, and the getters:

```dart
  bool get warmupHoldColor => _warmupHoldColor;
  bool get everLocked => _everLocked;
  double get warmupSettleMs => _warmupSettleMs;
  int get warmupStride => _warmupStride;
  int get sessionStartMs => _sessionStartMs;
```

- [ ] **Step 2: Delete the runtime uses**

Delete the session-clock line in `onAnalyzedAudio`:

```dart
    if (_sessionStartMs < 0) _sessionStartMs = nowMs;
```

Delete the lock latch:

```dart
    // Latch the first lock of the session — releases the warm-up colour hold.
    if (a.beatClockState == BeatConfidence.locked) _everLocked = true;
```

Delete the hold branch in the colour-commit chain:

```dart
          if (_warmupHoldColor && !_everLocked) {
            _logBlock('wu');
            _commitUnifiedPulse(nowMs, a);
          } else
```

Restore the stride computation to its pre-07-30 form:

```dart
        final baseStride = _colorStrideEnabled ? _colorStrideBeats : 1;
        final effStride = foldStride > baseStride ? foldStride : baseStride;
```

Delete the `_everLocked = false;` and `_sessionStartMs = -1;` lines from `reset()`.

- [ ] **Step 3: Delete the config parsing**

Delete from `applyRemoteConfig`:

```dart
    // Warm-up colour hold 2026-07-30. Kill: se_warmup_hold_color=0.
    final warmupHold      = (cfg['se_warmup_hold_color']      as num?)?.toDouble();
    if (warmupHold != null) _warmupHoldColor = warmupHold >= 0.5;
    // Settle window 2026-07-31. 0 = off; clamped so it can never park the
    // palette for a large part of a set, nor stride past the fold ceiling.
    _warmupSettleMs =
        ((cfg['se_warmup_settle_ms'] as num?)?.toDouble() ?? _warmupSettleMs)
            .clamp(0.0, 60000.0);
    final warmupStride = (cfg['se_warmup_stride'] as num?)?.toDouble();
    if (warmupStride != null) _warmupStride = warmupStride.clamp(1.0, 8.0).round();
```

- [ ] **Step 4: Delete the tests for the removed mechanisms**

In `test/features/visualizer/swap_low_snr_test.dart`, delete the entire
`group('warm-up colour hold (se_warmup_hold_color)', ...)` and
`group('warm-up settle window (se_warmup_settle_ms)', ...)` blocks. Leave the
`frame()` helper and every other group untouched.

- [ ] **Step 5: Verify**

Run: `flutter analyze --no-pub`
Expected: `No issues found!`

Run: `flutter test --no-pub`
Expected: all pass (count drops by 8 — the deleted tests)

- [ ] **Step 6: Commit**

```bash
git add lib/features/visualizer/visualizer_effects.dart test/features/visualizer/swap_low_snr_test.dart
git commit -m "revert(effects): drop warm-up hold and settle-stride — no correct release signal"
```

---

## Task 2: Make cold devices visible in telemetry

Independent of everything above, and the reason this session began with a wrong
hypothesis: nothing records whether a device has learned values.

**Files:**
- Modify: `lib/core/device_param_store.dart`
- Modify: `lib/core/session_event_logger.dart`
- Modify: `lib/features/visualizer/visualizer_screen.dart`

- [ ] **Step 1: Expose the count**

In `lib/core/device_param_store.dart`, add below the `_prefsStatsKey` constant:

```dart
  /// Number of learned overrides applied by the last [load]. 0 = cold device
  /// (fresh install, or the user reset learning). Logged once per session: the
  /// learner needs several sessions to converge, and while cold the detection
  /// thresholds are fleet defaults, so behaviour is genuinely worse. Without
  /// this, a cold device is indistinguishable from a broken one — which is
  /// exactly the confusion that cost a full debugging session on 2026-07-31.
  static int get lastLoadedCount => _lastLoadedCount;
  static int _lastLoadedCount = 0;
```

In `load()`, set it at both exits:

```dart
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) {
        _lastLoadedCount = 0;
        return 0;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _lastLoadedCount = 0;
        return 0;
      }
      final applied = DspParams.applyMap(Map<String, dynamic>.from(decoded));
      _lastLoadedCount = applied;
      return applied;
```

- [ ] **Step 2: Add the logger method**

In `lib/core/session_event_logger.dart`, immediately after `logRemoteConfig`, add:

```dart
  /// One-shot: how many per-device learned overrides were active this session.
  /// 0 means the device is cold and running fleet-default thresholds.
  void logLearnedState(int overrideCount) {
    if (!isStarted) return;
    _log({'e': 'learned_state', 'n': overrideCount});
  }
```

- [ ] **Step 3: Call it**

In `lib/features/visualizer/visualizer_screen.dart`, directly after the existing
`_sessionEventLogger.logRemoteConfig(` call, add:

```dart
        _sessionEventLogger.logLearnedState(DeviceParamStore.lastLoadedCount);
```

Add the import if it is not already present:

```dart
import '../../core/device_param_store.dart';
```

- [ ] **Step 4: Verify**

Run: `flutter analyze --no-pub`
Expected: `No issues found!`

Run: `flutter test --no-pub`
Expected: all pass

- [ ] **Step 5: Commit**

```bash
git add lib/core/device_param_store.dart lib/core/session_event_logger.dart lib/features/visualizer/visualizer_screen.dart
git commit -m "feat(telemetry): log learned-override count so cold devices are visible"
```

---

## Task 3: Faster convergence while the device is cold

Justified rather than guessed: the step-size literature holds that the best fixed
step is the largest that does not diverge, and this learner already has a regret
brake that reverts a nudge whose session score got worse. That brake is the
divergence detector, so a larger early step is bounded by an existing safeguard
rather than by hope. Capped at 3x regardless.

**Files:**
- Modify: `lib/core/dsp_learner.dart`
- Modify/Create: `test/core/dsp_learner_test.dart`

- [ ] **Step 1: Write the failing test**

Append to `test/core/dsp_learner_test.dart` (if the file does not exist, create it
with `import 'package:flutter_test/flutter_test.dart';` and
`import 'package:crowd/core/dsp_learner.dart';` plus a `void main() { ... }`):

```dart
  group('cold-start step scaling', () {
    test('cold device takes larger steps, converged device does not', () {
      expect(DspLearner.stepScaleForSessions(0), 3.0);
      expect(DspLearner.stepScaleForSessions(1), 3.0);
      expect(DspLearner.stepScaleForSessions(2), 2.0);
      expect(DspLearner.stepScaleForSessions(3), 2.0);
      expect(DspLearner.stepScaleForSessions(4), 1.0);
      expect(DspLearner.stepScaleForSessions(50), 1.0);
    });

    test('scale stays within [1, 3] for any input, including nonsense', () {
      // Breaking attempt: a corrupted prefs entry must not produce a runaway
      // multiplier. An overshooting learner is worse than a slow one.
      for (final n in [-100, -1, 0, 5, 1000, 999999]) {
        final s = DspLearner.stepScaleForSessions(n);
        expect(s, greaterThanOrEqualTo(1.0));
        expect(s, lessThanOrEqualTo(3.0));
      }
    });
  });
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/core/dsp_learner_test.dart --no-pub`
Expected: FAIL — `The method 'stepScaleForSessions' isn't defined`

- [ ] **Step 3: Implement the scale**

In `lib/core/dsp_learner.dart`, add directly below the `_stepRefractory` constant:

```dart
  /// Step multiplier as a function of completed learning sessions on this
  /// device. The base steps target a ~10-session convergence, which suits a
  /// venue residency and badly fails a device that was just reset — field
  /// report 2026-07-31 was "it works badly for the first sessions after I reset
  /// learning". Larger early steps reach roughly the right place in ~3 sessions
  /// and then hand back to the slow régime. Capped at 3x: the regret brake
  /// reverts a nudge that made the score worse, so this is bounded by an
  /// existing safeguard, but an unbounded multiplier would still be reckless.
  static double stepScaleForSessions(int sessions) {
    if (sessions < 2) return 3.0;
    if (sessions < 4) return 2.0;
    return 1.0;
  }
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/core/dsp_learner_test.dart --no-pub`
Expected: PASS

- [ ] **Step 5: Apply the scale in `consume()`**

In `consume()`, after the `final stored = await DeviceParamStore.loadStats();`
line, add:

```dart
    final sessionsSeen = (stored['learn_sessions'] as num?)?.toInt() ?? 0;
    final stepScale = stepScaleForSessions(sessionsSeen);
```

Multiply each use of `_stepOsf`, `_stepBassVeto`, `_stepStrongOsf` and
`_stepRefractory` by `stepScale` at its use site — do not change the constants
themselves, so the converged régime stays exactly as it is today.

In the `DeviceParamStore.saveStats({...})` call, add the counter:

```dart
      'learn_sessions': sessionsSeen + 1,
```

- [ ] **Step 6: Verify the whole suite**

Run: `flutter analyze --no-pub`
Expected: `No issues found!`

Run: `flutter test --no-pub`
Expected: all pass

- [ ] **Step 7: Commit**

```bash
git add lib/core/dsp_learner.dart test/core/dsp_learner_test.dart
git commit -m "feat(learner): larger steps while the device is cold"
```

---

## Task 4: Record the retirement in config and docs

**Files:**
- Create: `supabase/dsp_config_2026_07_31_warmup_retire_migration.sql`
- Modify: `docs/CHANGELOG.md`

- [ ] **Step 1: Write the migration**

```sql
-- Warm-up hold + settle window retired — 2026-07-31
--
-- Both were added on 07-30/31 to fix "it changes shades before it starts
-- working", and both made things worse. Already applied to prod as mitigation;
-- this file is the record.
--
-- se_warmup_hold_color: held the palette until the beat clock first locked.
--   The lock fires ~2 s in, while the tempo is still wrong (session 73fa85dd:
--   locked on 183.7 at ~2 s, true tempo 129.7 arrived at 9.5 s), so the hold
--   released at the wrong moment.
--
-- se_warmup_settle_ms / se_warmup_stride: thinned the colour to one per 4 fires
--   for the first 20 s. At 130 BPM that is ~1.9 s between colours — the
--   reported "stands still, then changes every couple of seconds". Behaved as
--   designed; the design was wrong.
--
-- A replacement gate (hold until both tempo estimators agree) was simulated
-- against six field sessions before implementation and rejected: without a rail
-- guard it "agrees" at 6 s on dart_bpm = 192.0, which is the clamp and not a
-- tempo; with one, agreement never arrives and every session falls through to
-- the safety valve, making the module an elaborate fixed 12 s delay — the one
-- outcome explicitly rejected. Simulation notes live in the plan document.
--
-- Net: session start returns to its pre-07-30 behaviour. The first ~10 s are
-- imperfect and that is accepted; a dead screen is worse.
--
-- Revert: se_warmup_hold_color = 1 (not advised without a new release signal).

update public.dsp_version_config
  set se_warmup_hold_color = 0,
      se_warmup_settle_ms = 0,
      se_warmup_stride = null
  where app_version = '1.4.3';
```

- [ ] **Step 2: Apply and verify**

Apply via Supabase MCP `apply_migration` (project `imnamasuyayjhpnujrdj`), then:

```sql
select app_version, se_warmup_hold_color, se_warmup_settle_ms
from public.dsp_version_config where app_version = '1.4.3';
```

Expected: `0 | 0`

- [ ] **Step 3: Add the changelog entry**

Add a dated entry to `docs/CHANGELOG.md` following the existing format, covering:
what was retired, the simulation table that rejected the replacement, the learner
step scaling, and the new `learned_state` telemetry event.

- [ ] **Step 4: Commit**

```bash
git add supabase/dsp_config_2026_07_31_warmup_retire_migration.sql docs/CHANGELOG.md
git commit -m "config: retire warm-up hold and settle window"
```

---

## What to check in the next field session

| Signal | Expected |
|---|---|
| Start of session | Colour changes from the first beats again — no dead half-minute, no ~2 s gaps |
| `wu` blocks | Gone (mechanism removed) |
| `learned_state` event | Present; `n` = learned overrides, 0 while cold |
| Learning convergence | Compare `learned_state.n` and swap quality across the next 3–4 sessions |

**Explicitly NOT expected to improve:** the first ~10 s may still track the wrong
tempo, and swap-timing spread stays where it is. Both are known, both are out of
scope, and neither is fixable by configuration.

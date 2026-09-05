// DspLearner v1.3.0 guardrails — "adapt the ear, never the brain".
//
// These tests attack the three guardrails directly:
//   * allow-list — nudging a class-2 ("brain") param must be a hard no-op;
//   * inner band — learned values may never leave ±20% of the clamp span
//     around the Dart default (device-divergence ceiling);
//   * regret brake — two consecutive score drops after a nudge revert it
//     and pause the offending rule for 3 sessions.
// consume() is exercised end-to-end with mocked SharedPreferences so the
// full persist/load round-trip is covered, not just the pure helpers.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/core/device_param_store.dart';
import 'package:crowd/core/dsp_learner.dart';
import 'package:crowd/core/dsp_params.dart';

/// Builds a session of [n] 2-s snapshots (n ≥ 20 passes the min-frames gate).
List<Map<String, dynamic>> session({
  int n = 30,
  double freezePct = 0.0,
  double searchingPct = 0.0,
  double isBeatPct = 0.10,
  int swapCount = 2,
}) =>
    List.generate(
        n,
        (_) => {
              'freeze_pct': freezePct,
              'searching_pct': searchingPct,
              'is_beat_pct': isBeatPct,
              'swap_count': swapCount,
              'force_swaps': 1,
              'kick_refractories': 0,
            });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DspParams.resetAll();
  });

  tearDown(DspParams.resetAll);

  group('allow-list (class-1 only)', () {
    test('nudging a class-2 param is a hard no-op', () {
      final p = DspParams.bdSnapConfFloor; // bd_* = brain, not in allow-list
      final before = p.value;
      final applied = DspLearner.nudgeGuarded(p, 0.05);
      expect(applied, 0.0);
      expect(p.value, before);
    });

    test('all class-1 keys exist in the registry', () {
      for (final key in DspLearner.class1Keys) {
        expect(DspParams.byKey(key), isNotNull, reason: 'missing $key');
      }
    });

    test('class-1 param accepts a small nudge', () {
      final p = DspParams.nativeOsfBeatThresh;
      final applied = DspLearner.nudgeGuarded(p, -0.015);
      expect(applied, closeTo(-0.015, 1e-9));
      expect(p.value, closeTo(p.defaultValue - 0.015, 1e-9));
    });
  });

  group('inner band', () {
    test('bounds are default ± 20% of the hard span, clamped to hard range',
        () {
      // Derived from the param, not hard-coded: this test asserts the FORMULA.
      // It previously pinned 0.70 and broke when that default was corrected to
      // the fleet value on 2026-07-31 — a test that fails when a tuning value
      // legitimately changes is testing the wrong thing.
      final p = DspParams.nativeOsfBeatThresh; // hard 0.45–0.90
      final span = p.max - p.min; // 0.45
      expect(DspLearner.innerMin(p),
          closeTo(p.defaultValue - span * DspLearner.innerBandFrac, 1e-9));
      expect(DspLearner.innerMax(p),
          closeTo(p.defaultValue + span * DspLearner.innerBandFrac, 1e-9));
      // Param whose default sits near the hard edge: inner band must not
      // escape the hard range.
      final lat = DspParams.systemLatencyMs; // 40.0, hard 0.0–120.0
      expect(DspLearner.innerMin(lat), closeTo(16.0, 1e-9));
      expect(DspLearner.innerMax(lat), closeTo(64.0, 1e-9));
    });

    test('a huge nudge clamps to the inner band, never the hard clamp', () {
      final p = DspParams.nativeOsfBeatThresh;
      DspLearner.nudgeGuarded(p, -10.0);
      expect(p.value, closeTo(DspLearner.innerMin(p), 1e-9));
      expect(p.value, greaterThan(p.min)); // strictly inside hard range
      DspParams.resetAll();
      DspLearner.nudgeGuarded(p, 10.0);
      expect(p.value, closeTo(DspLearner.innerMax(p), 1e-9));
      expect(p.value, lessThan(p.max));
    });

    test('repeated nudges cannot creep past the inner band', () {
      final p = DspParams.nativeBassVetoMin;
      for (int i = 0; i < 100; i++) {
        DspLearner.nudgeGuarded(p, -0.01);
      }
      expect(p.value, closeTo(DspLearner.innerMin(p), 1e-9));
      // Once pinned at the band edge, further nudges report 0.0.
      expect(DspLearner.nudgeGuarded(p, -0.01), 0.0);
    });
  });

  group('learnedOverrides()', () {
    test('fleet config is never persisted, learner nudges are', () {
      // A retired A/B arm (native_mic_src = 1) used to survive the DB revert
      // because applyMap marked it as a learned override.
      DspParams.applyMap({'native_mic_src': 1});
      expect(DspParams.nativeMicSrc.value, 1);
      expect(DspParams.learnedOverrides(), isEmpty);

      DspParams.nativeBassVetoMin.nudge(0.01);
      expect(DspParams.learnedOverrides().keys, ['native_bass_veto_min']);
    });
  });

  group('sessionScore', () {
    test('perfect session = 100, degrades with searching and freeze', () {
      expect(DspLearner.sessionScore(freezePct: 0, searchingPct: 0), 100.0);
      expect(DspLearner.sessionScore(freezePct: 0, searchingPct: 0.5),
          closeTo(70.0, 1e-9));
      expect(DspLearner.sessionScore(freezePct: 1.0, searchingPct: 1.0), 0.0);
    });
  });

  group('consume()', () {
    test('short session (< min frames) learns nothing', () async {
      await DspLearner.consume(session(n: 5, searchingPct: 0.9));
      expect(DspParams.learnedOverrides(), isEmpty);
      expect(await DeviceParamStore.loadStats(), isEmpty);
    });

    test('clean session nudges nothing but records the score', () async {
      await DspLearner.consume(session());
      expect(DspParams.learnedOverrides(), isEmpty);
      final stats = await DeviceParamStore.loadStats();
      expect(stats['learn_score'], 100.0);
      expect(stats['last_nudge'], isEmpty);
      expect(stats['session_count'], 1);
    });

    test('high searching fires r2 (bass veto down) within the inner band',
        () async {
      await DspLearner.consume(session(searchingPct: 0.5));
      final p = DspParams.nativeBassVetoMin;
      // 3x the base 0.01 step: this is session 0 on a store with no history,
      // i.e. a cold device, where stepScaleForSessions returns 3.0. The nudge
      // is still clamped to the inner band by nudgeGuarded, so a larger step
      // only reaches the band's edge sooner — it cannot leave it.
      expect(p.value, closeTo(p.defaultValue - 0.03, 1e-9));
      final stats = await DeviceParamStore.loadStats();
      expect((stats['last_nudge'] as Map).keys, ['native_bass_veto_min']);
      expect(stats['last_nudge_rules'], ['r2']);
    });

    test('regret brake: two score drops revert the nudge and pause the rule',
        () async {
      // Session A — searching 0.40 → r2 nudges bassVeto down. Score = 76.
      await DspLearner.consume(session(searchingPct: 0.40));
      final p = DspParams.nativeBassVetoMin;
      final nudged = p.value;
      expect(nudged, lessThan(p.defaultValue));

      // Session B — worse (0.60 → score 64 < 76-1): drop #1. r2 fires again
      // (not yet paused), pending nudge is replaced but drops accumulate.
      await DspLearner.consume(session(searchingPct: 0.60));
      var stats = await DeviceParamStore.loadStats();
      expect(stats['drops_since_nudge'], 1);

      // Session C — worse again (0.80 → score 52): drop #2 ⇒ revert + pause.
      await DspLearner.consume(session(searchingPct: 0.80));
      stats = await DeviceParamStore.loadStats();
      final pauses = Map<String, dynamic>.from(stats['rule_pause'] as Map);
      expect(pauses.containsKey('r2'), isTrue,
          reason: 'r2 must be paused after the brake');
      // The brake reverted the pending nudge AND the pause prevented r2 from
      // re-firing this session — value stepped back up.
      expect(p.value, greaterThan(DspLearner.innerMin(p)));
      expect(stats['drops_since_nudge'], 0);
      expect(stats['last_nudge'], isEmpty);
    });

    test('paused rule stays silent for the pause duration', () async {
      // Force r2 into pause via the brake (as above).
      await DspLearner.consume(session(searchingPct: 0.40));
      await DspLearner.consume(session(searchingPct: 0.60));
      await DspLearner.consume(session(searchingPct: 0.80));
      final afterBrake = DspParams.nativeBassVetoMin.value;

      // Next session with high searching — r2 paused, value must not move
      // down again.
      await DspLearner.consume(session(searchingPct: 0.80));
      expect(DspParams.nativeBassVetoMin.value,
          greaterThanOrEqualTo(afterBrake));
    });

    test('score recovery validates the nudge and clears the pending record',
        () async {
      await DspLearner.consume(session(searchingPct: 0.40)); // nudge, 76
      await DspLearner.consume(session(searchingPct: 0.10)); // 94 → validated
      final stats = await DeviceParamStore.loadStats();
      expect(stats['drops_since_nudge'], 0);
      // r2 did not fire this session (searching 0.10 < 0.35) and the old
      // pending nudge was cleared by validation.
      expect(stats['last_nudge'], isEmpty);
    });

    test('learned overrides persist and survive a reload round-trip',
        () async {
      await DspLearner.consume(session(searchingPct: 0.5));
      final learned = DspParams.learnedOverrides();
      expect(learned, isNotEmpty);
      DspParams.resetAll();
      expect(DspParams.learnedOverrides(), isEmpty);
      final applied = await DeviceParamStore.load();
      expect(applied, learned.length);
      expect(DspParams.learnedOverrides(), learned);
    });
  });

  group('cold-start step scaling', () {
    // Field report 2026-07-31: "I reset audio learning and now it works really
    // badly". The base steps target ~10 sessions to converge, which is far too
    // slow to recover from a reset the user can trigger from a settings screen.
    test('cold device takes larger steps, converged device does not', () {
      expect(DspLearner.stepScaleForSessions(0), 3.0);
      expect(DspLearner.stepScaleForSessions(1), 3.0);
      expect(DspLearner.stepScaleForSessions(2), 2.0);
      expect(DspLearner.stepScaleForSessions(3), 2.0);
      expect(DspLearner.stepScaleForSessions(4), 1.0);
      expect(DspLearner.stepScaleForSessions(50), 1.0);
    });

    test('scale stays within [1, 3] for any input, including nonsense', () {
      // Breaking attempt: a corrupted prefs entry must not yield a runaway
      // multiplier. An overshooting learner is worse than a slow one.
      for (final n in [-100, -1, 0, 5, 1000, 999999]) {
        final scale = DspLearner.stepScaleForSessions(n);
        expect(scale, greaterThanOrEqualTo(1.0));
        expect(scale, lessThanOrEqualTo(3.0));
      }
    });

    test('scaling is monotonic — more sessions never means a bigger step', () {
      var prev = DspLearner.stepScaleForSessions(0);
      for (var n = 1; n <= 12; n++) {
        final cur = DspLearner.stepScaleForSessions(n);
        expect(cur, lessThanOrEqualTo(prev));
        prev = cur;
      }
    });
  });
}

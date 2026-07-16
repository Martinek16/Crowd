// bd_* remote-config keys on BeatDetector (v1.3.0 — Faza 2).
//
// Eight previously hardcoded constants became remote-tunable. These tests
// drive the full BeatDetector black-box (no @visibleForTesting accessors)
// and verify:
//   * dark launch — empty / unrelated config changes nothing;
//   * bd_env_gate actually gates onsets (behavioral, not a getter check);
//   * hostile values clamp instead of crashing, detector still locks;
//   * NaN values are ignored (Dart clamp() would propagate NaN silently);
//   * disarm ≥ arm hysteresis incoherence is auto-corrected.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/beat_detector.dart';

void main() {
  late BeatDetector detector;

  setUp(() {
    detector = BeatDetector();
  });

  /// Clean click track: onsets every [intervalMs].
  void feedClean(int count, int intervalMs,
      {int startMs = 0, double onset = 0.8, double env = 0.3}) {
    for (int i = 0; i < count; i++) {
      final t = startMs + i * intervalMs;
      detector.process(0.05, 0.05, t - 2);
      detector.process(onset, env, t);
    }
  }

  group('Dark launch', () {
    test('empty config — detector locks a 120 BPM click as before', () {
      detector.applyRemoteConfig(const {});
      feedClean(20, 500);
      expect(detector.bpm, closeTo(120.0, 4.0));
    });

    test('unrelated keys leave behavior untouched', () {
      detector.applyRemoteConfig(const {'zz_unknown': 3.0, 'foo': 'bar'});
      feedClean(20, 500);
      expect(detector.bpm, closeTo(120.0, 4.0));
    });
  });

  group('bd_env_gate — behavioral', () {
    test('default gate (0.30): onset at 40% of env passes and locks', () {
      // onset 0.4 > env 1.0 * 0.30 → onsets accepted.
      feedClean(20, 500, onset: 0.4, env: 1.0);
      expect(detector.bpm, closeTo(120.0, 4.0));
    });

    test('raised gate (0.60): the same onsets are rejected — no lock', () {
      detector.applyRemoteConfig(const {'bd_env_gate': 0.60});
      // onset 0.4 < env 1.0 * 0.60 → gated out, histogram stays empty.
      feedClean(20, 500, onset: 0.4, env: 1.0);
      expect(detector.bpm, 0.0,
          reason: 'gated onsets must not build a tempo, got ${detector.bpm}');
    });

    test('raised gate still passes genuinely strong onsets', () {
      detector.applyRemoteConfig(const {'bd_env_gate': 0.60});
      feedClean(20, 500, onset: 0.8, env: 0.3); // 0.8 > 0.3*0.60
      expect(detector.bpm, closeTo(120.0, 4.0));
    });
  });

  group('Config clamping', () {
    test('hostile values clamp without crashing, detector stays sane', () {
      detector.applyRemoteConfig(const {
        'bd_snap_conf_floor': 99.0, //   → 0.80
        'bd_snap_confirm_windows': -5.0, // → 2
        'bd_emit_arm_conf': 7.0, //      → 0.60
        'bd_emit_disarm_conf': -1.0, //  → 0.10
        'bd_env_gate': 100.0, //         → 0.60
        'bd_adaptive_ceiling': 0.0, //   → 0.40
        'bd_onset_gap_frac': 5.0, //     → 0.60
        'bd_mem_match_tol': -9.0, //     → 0.06
      });
      // env gate clamped to 0.60, not 100 — strong clean clicks still lock.
      feedClean(20, 500);
      expect(detector.bpm, closeTo(120.0, 4.0));
    });

    test('NaN values are ignored, defaults stay active', () {
      detector.applyRemoteConfig(const {
        'bd_env_gate': double.nan,
        'bd_emit_arm_conf': double.nan,
        'bd_onset_gap_frac': double.infinity,
      });
      // With defaults intact the 40%-of-env onset must still pass (gate 0.30).
      feedClean(20, 500, onset: 0.4, env: 1.0);
      expect(detector.bpm, closeTo(120.0, 4.0),
          reason: 'NaN must not poison the env gate');
    });

    test('non-numeric / null values are ignored', () {
      detector.applyRemoteConfig(const {
        'bd_env_gate': null,
        'bd_mem_match_tol': 'garbage',
      });
      feedClean(20, 500, onset: 0.4, env: 1.0);
      expect(detector.bpm, closeTo(120.0, 4.0));
    });

    test('disarm ≥ arm incoherence is auto-corrected (no dead hysteresis)',
        () {
      detector.applyRemoteConfig(const {
        'bd_emit_arm_conf': 0.30,
        'bd_emit_disarm_conf': 0.40, // above arm → coherence guard kicks in
      });
      // A long clean click must still produce beat emission (armed state
      // reachable); a broken hysteresis would disarm immediately every frame.
      var beats = 0;
      for (int i = 0; i < 40; i++) {
        final t = i * 500;
        detector.process(0.05, 0.05, t - 2);
        detector.process(0.8, 0.3, t);
        if (detector.isBeat) beats++;
        // Advance phase between onsets so predicted beats can fire.
        detector.process(0.05, 0.05, t + 250);
        if (detector.isBeat) beats++;
      }
      expect(detector.bpm, closeTo(120.0, 4.0));
      expect(beats, greaterThan(0),
          reason: 'hysteresis must stay functional after coherence fix');
    });
  });

  group('bd_onset_gap_frac — behavioral', () {
    test('config survives reset()', () {
      detector.applyRemoteConfig(const {'bd_env_gate': 0.60});
      feedClean(20, 500, onset: 0.4, env: 1.0);
      expect(detector.bpm, 0.0);
      detector.reset();
      // Config kept: still gated after reset.
      feedClean(20, 500, onset: 0.4, env: 1.0, startMs: 100000);
      expect(detector.bpm, 0.0);
    });
  });
}

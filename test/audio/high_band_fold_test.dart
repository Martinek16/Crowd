// High-band octave fold (hb_fold_*) — dark-launched half-tempo fold for the
// v1.2.7 "BPM pinned at 185/192" doubling bug (sessions 8afe1241, 3cc07561).
//
// The tests drive the full BeatDetector black-box, the same way real onsets
// do, and try to break the fold:
//   * dark launch — default OFF must change nothing;
//   * doubled material (8th-note onsets with quarter-note support) must fold;
//   * genuinely fast clean material must NOT fold (EVERY-BEAT mandate);
//   * the half-tempo band gate must be able to veto the fold;
//   * hostile config values must clamp, not crash;
//   * an established wrong 2x lock must escape after the flag turns on;
//   * reset() clears evidence counters but keeps config.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/beat_detector.dart';

void main() {
  late BeatDetector detector;

  setUp(() {
    detector = BeatDetector();
  });

  /// Clean click track: onsets every [intervalMs].
  void feedClean(int count, int intervalMs, {int startMs = 0}) {
    for (int i = 0; i < count; i++) {
      final t = startMs + i * intervalMs;
      detector.process(0.05, 0.05, t - 2);
      detector.process(0.8, 0.3, t); // onset spike
    }
  }

  /// Doubled-tempo material: onsets on the 8th-note grid of a ~96 BPM song
  /// (312 ms apart), with every 4th 8th missing so the quarter-note interval
  /// (624 ms) also gets direct histogram votes — like real music where the
  /// kick lands on quarters but hi-hats dominate the onset stream.
  void feedDoubled(int count, {int gridMs = 312, int startMs = 0}) {
    int fed = 0;
    int k = 0;
    while (fed < count) {
      if (k % 4 != 3) {
        final t = startMs + k * gridMs;
        detector.process(0.05, 0.05, t - 2);
        detector.process(0.8, 0.3, t);
        fed++;
      }
      k++;
    }
  }

  group('Dark launch', () {
    test('flag OFF by default — doubled material still locks the high octave',
        () {
      feedDoubled(24);
      expect(detector.bpm, closeTo(192.0, 8.0),
          reason: 'without the fold the 8th-note grid must win as before, '
              'got ${detector.bpm}');
      expect(detector.highBandFoldCount, 0);
    });

    test('empty config map does not enable the fold', () {
      detector.applyRemoteConfig(const {});
      feedDoubled(24);
      expect(detector.bpm, closeTo(192.0, 8.0));
      expect(detector.highBandFoldCount, 0);
    });
  });

  group('Fold on doubled material', () {
    test('enabled fold commits the half tempo at bootstrap', () {
      detector.applyRemoteConfig(const {'hb_fold_enabled': 1.0});
      feedDoubled(24);
      expect(detector.bpm, closeTo(96.0, 5.0),
          reason: 'doubled 8th-note material must fold to ~96 BPM, '
              'got ${detector.bpm}');
      expect(detector.highBandFoldCount, greaterThan(0));
    });

    test('fold stays stable across many windows (no 96↔192 ping-pong)', () {
      detector.applyRemoteConfig(const {'hb_fold_enabled': 1.0});
      feedDoubled(60);
      expect(detector.bpm, closeTo(96.0, 5.0));
    });
  });

  group('EVERY-BEAT protection — genuinely fast music', () {
    test('clean 180 BPM click does NOT fold to 90', () {
      detector.applyRemoteConfig(const {'hb_fold_enabled': 1.0});
      feedClean(24, 333); // 180 BPM, clean — only the weak 0.15 double echo
      expect(detector.bpm, closeTo(180.0, 8.0),
          reason: 'clean fast material must keep firing on every beat, '
              'got ${detector.bpm}');
      expect(detector.highBandFoldCount, 0);
    });

    test('clean 174 BPM (D&B) click does NOT fold to 87', () {
      detector.applyRemoteConfig(const {'hb_fold_enabled': 1.0});
      feedClean(24, 345); // ~174 BPM
      expect(detector.bpm, closeTo(174.0, 8.0),
          reason: 'got ${detector.bpm}');
      expect(detector.highBandFoldCount, 0);
    });
  });

  group('Half-band gate', () {
    test('half tempo outside [half_min, half_max] vetoes the fold', () {
      detector.applyRemoteConfig(const {
        'hb_fold_enabled': 1.0,
        'hb_fold_half_min': 100.0, // band becomes [100, 130] — 96 excluded
      });
      feedDoubled(24);
      expect(detector.bpm, closeTo(192.0, 8.0),
          reason: 'half tempo 96 sits below half_min=100, must not fold, '
              'got ${detector.bpm}');
      expect(detector.highBandFoldCount, 0);
    });
  });

  group('Config clamping', () {
    test('hostile values clamp without crashing and keep the detector sane',
        () {
      detector.applyRemoteConfig(const {
        'hb_fold_enabled': 1.0,
        'hb_fold_min_bpm': 500.0, // → clamps to 200
        'hb_fold_min_frac': -3.0, // → clamps to 0.15
        'hb_fold_half_min': 999.0, // → clamps to 100
        'hb_fold_half_max': 0.0, // → clamps to 100, then ordering guard
      });
      // min_bpm clamped to 200 > any candidate (max 192) — fold can never arm.
      feedDoubled(24);
      expect(detector.highBandFoldCount, 0);
      // Detector still locks normally on clean material.
      detector.reset();
      feedClean(20, 500);
      expect(detector.bpm, closeTo(120.0, 4.0));
    });

    test('non-numeric / missing keys leave defaults untouched', () {
      detector.applyRemoteConfig(const {
        'hb_fold_enabled': 1.0,
        'hb_fold_min_bpm': null,
        'unrelated_key': 42.0,
      });
      feedDoubled(24);
      expect(detector.bpm, closeTo(96.0, 5.0)); // defaults still active
    });
  });

  group('Escape from an established wrong lock', () {
    test('lock at 192 with fold OFF, then enable — detector snaps to ~96', () {
      feedDoubled(24); // commits the wrong 2x octave
      expect(detector.bpm, closeTo(192.0, 8.0));

      detector.applyRemoteConfig(const {'hb_fold_enabled': 1.0});
      // Continue the same material; the fold now reports 96 every window and
      // the snap debounce (3 agreeing windows, conf > 0.62) must commit it.
      feedDoubled(40, startMs: 24 * 312 + 312);
      expect(detector.bpm, closeTo(96.0, 5.0),
          reason: 'fold must escape the wrong 2x lock, got ${detector.bpm}');
    });
  });

  group('reset()', () {
    test('clears the fold counter but keeps remote config', () {
      detector.applyRemoteConfig(const {'hb_fold_enabled': 1.0});
      feedDoubled(24);
      expect(detector.highBandFoldCount, greaterThan(0));

      detector.reset();
      expect(detector.highBandFoldCount, 0);

      // Config survives reset — fold arms again on the same material.
      feedDoubled(24);
      expect(detector.bpm, closeTo(96.0, 5.0));
      expect(detector.highBandFoldCount, greaterThan(0));
    });
  });
}

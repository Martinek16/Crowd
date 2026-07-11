import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/tempo_octave_arbiter.dart';

TempoOctaveArbiter _enabled({Map<String, dynamic> extra = const {}}) {
  final a = TempoOctaveArbiter();
  a.applyRemoteConfig({'toa_enabled': 1, ...extra});
  return a;
}

void main() {
  group('TempoOctaveArbiter', () {
    test('disabled by default — passthrough even for 2x candidates', () {
      final a = TempoOctaveArbiter();
      expect(a.enabled, isFalse);
      expect(a.process(192.0, 0.9, 1000, 96.0), 192.0);
    });

    test('same-tempo candidate passes through unchanged', () {
      final a = _enabled();
      expect(a.process(97.0, 0.8, 1000, 96.0), 97.0);
    });

    test('bootstrap (currentBpm == 0) passes through', () {
      final a = _enabled();
      expect(a.process(192.0, 0.8, 1000, 0.0), 192.0);
    });

    test('2x hi-hat candidate folds back to the current octave', () {
      final a = _enabled();
      expect(a.process(192.0, 0.9, 1000, 96.0), closeTo(96.0, 0.01));
    });

    test('0.5x half-time candidate folds up', () {
      final a = _enabled();
      expect(a.process(64.0, 0.9, 1000, 128.0), closeTo(128.0, 0.01));
    });

    test('1.5x family (128 -> 192) folds — the gap the old stickiness missed', () {
      final a = _enabled();
      expect(a.process(192.0, 0.9, 1000, 128.0), closeTo(128.0, 0.01));
    });

    test('2/3 family (192 -> 129) folds', () {
      final a = _enabled();
      expect(a.process(129.0, 0.9, 1000, 193.5), closeTo(193.5, 2.0));
    });

    test('non-family change (100 -> 120) passes through untouched', () {
      final a = _enabled();
      expect(a.process(120.0, 0.9, 1000, 100.0), 120.0);
    });

    test('sustained 2x challenger switches after hold time', () {
      final a = _enabled(extra: {'toa_hold_ms': 8000});
      var t = 0;
      double out = 0;
      // 0..7.5 s: folded every time
      for (; t <= 7500; t += 500) {
        out = a.process(192.0, 0.9, t, 96.0);
        expect(out, closeTo(96.0, 0.01), reason: 't=$t should still fold');
      }
      // past 8 s of continuous dominance: released
      out = a.process(192.0, 0.9, 8100, 96.0);
      expect(out, 192.0);
    });

    test('interrupted challenger run restarts the clock', () {
      final a = _enabled(extra: {'toa_hold_ms': 8000, 'toa_gap_ms': 2500});
      // 6 s of 2x evidence...
      for (var t = 0; t <= 6000; t += 500) {
        a.process(192.0, 0.9, t, 96.0);
      }
      // ...then a same-tempo frame kills the run...
      a.process(96.0, 0.9, 6500, 96.0);
      // ...so 2x at 9 s is still folded (run restarted at 9 s).
      expect(a.process(192.0, 0.9, 9000, 96.0), closeTo(96.0, 0.01));
      expect(a.process(192.0, 0.9, 13000, 96.0), closeTo(96.0, 0.01));
    });

    test('gap longer than toa_gap_ms restarts the run', () {
      final a = _enabled(extra: {'toa_hold_ms': 8000, 'toa_gap_ms': 2500});
      for (var t = 0; t <= 6000; t += 500) {
        a.process(192.0, 0.9, t, 96.0);
      }
      // 3 s silence gap > 2.5 s allowed — run restarts at 9.1 s
      expect(a.process(192.0, 0.9, 9100, 96.0), closeTo(96.0, 0.01));
      // Evidence kept alive with <=2.5 s spacing; hold counts from 9.1 s.
      for (var t = 11100; t <= 15100; t += 2000) {
        expect(a.process(192.0, 0.9, t, 96.0), closeTo(96.0, 0.01),
            reason: 't=$t inside hold from restart');
      }
      expect(a.process(192.0, 0.9, 17200, 96.0), 192.0);
    });

    test('refractory: switching back needs 2x hold (anti ping-pong)', () {
      final a = _enabled(
          extra: {'toa_hold_ms': 8000, 'toa_refractory_ms': 30000});
      // First switch 96 -> 192 completes at ~8 s.
      for (var t = 0; t <= 8100; t += 500) {
        a.process(192.0, 0.9, t, 96.0);
      }
      expect(a.process(192.0, 0.9, 8200, 96.0), 192.0);
      // Detector has now committed 192; half-time evidence (96) starts at 9 s.
      // Normal hold would release at ~17 s — refractory demands 16 s (25 s).
      double out = 0;
      for (var t = 9000; t <= 24500; t += 500) {
        out = a.process(96.0, 0.9, t, 192.0);
        expect(out, closeTo(192.0, 0.01), reason: 't=$t inside 2x hold');
      }
      out = a.process(96.0, 0.9, 25100, 192.0);
      expect(out, 96.0);
    });

    test('low-confidence family candidates fold but never accumulate', () {
      final a = _enabled(extra: {'toa_hold_ms': 8000, 'toa_min_conf': 0.30});
      // 20 s of low-conf 2x — folded forever, no switch.
      for (var t = 0; t <= 20000; t += 500) {
        expect(a.process(192.0, 0.2, t, 96.0), closeTo(96.0, 0.01));
      }
    });

    test('reset clears challenger evidence', () {
      final a = _enabled(extra: {'toa_hold_ms': 8000});
      for (var t = 0; t <= 7000; t += 500) {
        a.process(192.0, 0.9, t, 96.0);
      }
      a.reset();
      // Run restarts — 8.5 s wall time is only 1.5 s of post-reset evidence.
      expect(a.process(192.0, 0.9, 7500, 96.0), closeTo(96.0, 0.01));
      expect(a.process(192.0, 0.9, 8500, 96.0), closeTo(96.0, 0.01));
    });
  });
}

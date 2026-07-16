import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/swap_quality_monitor.dart';

SwapQualityMonitor _enabled({Map<String, dynamic> extra = const {}}) {
  final m = SwapQualityMonitor();
  m.applyRemoteConfig({'swq_enabled': 1, ...extra});
  return m;
}

/// Records a locked, high-confidence swap at [phase] and [bpm] at [nowMs].
void _swap(SwapQualityMonitor m,
    {required double phase, double bpm = 120, int nowMs = 0, double conf = 0.9, bool locked = true}) {
  m.recordSwap(phase: phase, bpm: bpm, conf: conf, locked: locked, nowMs: nowMs);
}

void main() {
  group('dark launch & config', () {
    test('disabled by default: records nothing, no telemetry', () {
      final m = SwapQualityMonitor();
      expect(m.enabled, isFalse);
      _swap(m, phase: 0.0);
      expect(m.toTelemetry(), isNull);
    });

    test('enable flag is numeric >= 0.5', () {
      final m = SwapQualityMonitor();
      m.applyRemoteConfig({'swq_enabled': 0.4});
      expect(m.enabled, isFalse);
      m.applyRemoteConfig({'swq_enabled': 0.5});
      expect(m.enabled, isTrue);
    });

    test('tol clamps to 100 ms upper bound', () {
      final m = _enabled(extra: {'swq_tol_ms': 9999});
      // 120 bpm → beatMs 500. phase 0.15 → +75 ms. tol clamped to 100 ⇒ ontime.
      _swap(m, phase: 0.15, bpm: 120);
      expect(m.toTelemetry()!['ontime'], 1);
      // phase 0.25 → +125 ms > 100 ⇒ late.
      _swap(m, phase: 0.25, bpm: 120, nowMs: 500);
      expect(m.toTelemetry()!['late'], 1);
    });

    test('non-numeric config ignored', () {
      final m = _enabled(extra: {'swq_tol_ms': 'x', 'swq_min_conf': null});
      _swap(m, phase: 0.0);
      expect(m.toTelemetry()!['ontime'], 1);
    });
  });

  group('gating', () {
    test('unlocked swap is ignored', () {
      final m = _enabled();
      _swap(m, phase: 0.0, locked: false);
      expect(m.toTelemetry(), isNull);
    });

    test('low-confidence swap is ignored', () {
      final m = _enabled(extra: {'swq_min_conf': 0.6});
      _swap(m, phase: 0.0, conf: 0.5);
      expect(m.toTelemetry(), isNull);
    });

    test('missing tempo (bpm<=0) is ignored', () {
      final m = _enabled();
      _swap(m, phase: 0.0, bpm: 0);
      expect(m.toTelemetry(), isNull);
    });
  });

  group('timing sign & classification', () {
    test('phase just after the beat = late (positive ms)', () {
      final m = _enabled();
      _swap(m, phase: 0.1, bpm: 120); // +0.1 beat × 500 = +50 ms
      final t = m.toTelemetry()!;
      expect(t['late'], 1);
      expect(t['early'], 0);
      expect(t['off_mean'], 50.0);
    });

    test('phase just before the next beat = early (negative ms)', () {
      final m = _enabled();
      _swap(m, phase: 0.9, bpm: 120); // -0.1 beat × 500 = -50 ms
      final t = m.toTelemetry()!;
      expect(t['early'], 1);
      expect(t['late'], 0);
      expect(t['off_mean'], -50.0);
    });

    test('within tolerance = on time', () {
      final m = _enabled(); // default tol 25 ms
      _swap(m, phase: 0.02, bpm: 120); // +10 ms
      final t = m.toTelemetry()!;
      expect(t['ontime'], 1);
      expect(t['early'], 0);
      expect(t['late'], 0);
    });

    test('offset histogram places samples in the right bucket', () {
      final m = _enabled();
      // 120 bpm, beatMs 500. Bucket edges (ms): <-60|-60..-30|-30..-15|-15..15|15..30|30..60|>60
      _swap(m, phase: 0.02, bpm: 120, nowMs: 0);   // +10 ms → bin 3
      _swap(m, phase: 0.10, bpm: 120, nowMs: 500); // +50 ms → bin 5
      _swap(m, phase: 0.20, bpm: 120, nowMs: 1000);// +100 ms → bin 6
      _swap(m, phase: 0.90, bpm: 120, nowMs: 1500);// -50 ms → bin 1
      final hist = m.toTelemetry()!['hist'] as List<int>;
      expect(hist, [0, 1, 0, 1, 0, 1, 1]);
    });
  });

  group('coverage (gap in beats)', () {
    test('first swap is excluded from gaps', () {
      final m = _enabled();
      _swap(m, phase: 0.0, bpm: 120, nowMs: 1000);
      expect(m.toTelemetry()!.containsKey('gaps'), isFalse);
    });

    test('gap measured in whole beats', () {
      final m = _enabled();
      _swap(m, phase: 0.0, bpm: 120, nowMs: 0);    // beatMs 500
      _swap(m, phase: 0.0, bpm: 120, nowMs: 1000); // 1000/500 = 2 beats
      _swap(m, phase: 0.0, bpm: 120, nowMs: 2000); // 2 beats
      final t = m.toTelemetry()!;
      expect(t['gaps'], {'2': 2});
      expect(t['cov_mode'], 2);
      expect(t['cov_reg'], 1.0); // both gaps at the dominant cadence
    });

    test('irregular cadence lowers regularity', () {
      final m = _enabled();
      _swap(m, phase: 0.0, bpm: 120, nowMs: 0);
      _swap(m, phase: 0.0, bpm: 120, nowMs: 1000); // 2 beats
      _swap(m, phase: 0.0, bpm: 120, nowMs: 2000); // 2 beats
      _swap(m, phase: 0.0, bpm: 120, nowMs: 4000); // 4 beats (a skipped swap)
      final t = m.toTelemetry()!;
      expect(t['cov_mode'], 2);
      expect(t['cov_reg'], 0.67); // 2 of 3 gaps at the mode
      expect(t['gaps'], {'2': 2, '4': 1});
    });

    test('tempo change keeps gaps in beats, not ms', () {
      final m = _enabled();
      _swap(m, phase: 0.0, bpm: 120, nowMs: 0);    // beatMs 500
      _swap(m, phase: 0.0, bpm: 120, nowMs: 1000); // 2 beats
      // Tempo doubles to 240 → beatMs 250; 500 ms later is again 2 beats.
      _swap(m, phase: 0.0, bpm: 240, nowMs: 1500); // 500/250 = 2 beats
      expect(m.toTelemetry()!['gaps'], {'2': 2});
    });

    test('long silence folds into the 16+ tail bucket', () {
      final m = _enabled();
      _swap(m, phase: 0.0, bpm: 120, nowMs: 0);
      _swap(m, phase: 0.0, bpm: 120, nowMs: 20000); // 40 beats → clamped to 16
      expect(m.toTelemetry()!['gaps'], {'16': 1});
    });

    test('unlocked swap does not anchor a gap', () {
      final m = _enabled();
      _swap(m, phase: 0.0, bpm: 120, nowMs: 0);
      _swap(m, phase: 0.0, bpm: 120, nowMs: 1000, locked: false); // ignored
      _swap(m, phase: 0.0, bpm: 120, nowMs: 2000); // gap vs the first = 4 beats
      final t = m.toTelemetry()!;
      expect(t['n'], 2);
      expect(t['gaps'], {'4': 1});
    });
  });

  group('reset', () {
    test('clears all evidence', () {
      final m = _enabled();
      _swap(m, phase: 0.1, bpm: 120, nowMs: 0);
      _swap(m, phase: 0.0, bpm: 120, nowMs: 500);
      expect(m.toTelemetry(), isNotNull);
      m.reset();
      expect(m.toTelemetry(), isNull);
      // Still enabled after reset; next swap starts a fresh count.
      _swap(m, phase: 0.0, bpm: 120, nowMs: 0);
      expect(m.toTelemetry()!['n'], 1);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/no_sub_bass.dart';

/// The exact weight mapping used in AudioAnalyzer — replicated here so the
/// tests can assert end-to-end kick-weight recovery, not just ratio shifts.
double _kickWeight(double ratio) =>
    ((ratio - 0.18) / 0.12 * 0.55 + 0.45).clamp(0.45, 1.0);

void main() {
  group('nsbDeficit — continuous, no flip', () {
    test('healthy device (at/above baseline) = 0', () {
      expect(nsbDeficit(ratioEma: 0.22, healthyBaseline: 0.18), 0.0);
      expect(nsbDeficit(ratioEma: 0.18, healthyBaseline: 0.18), 0.0);
    });

    test('no sub-bass at all = 1, half baseline = 0.5', () {
      expect(nsbDeficit(ratioEma: 0.0, healthyBaseline: 0.18), 1.0);
      expect(nsbDeficit(ratioEma: 0.09, healthyBaseline: 0.18),
          closeTo(0.5, 1e-9));
    });

    test('continuous around the baseline — no thresholded jump', () {
      final justBelow = nsbDeficit(ratioEma: 0.1799, healthyBaseline: 0.18);
      expect(justBelow, greaterThan(0.0));
      expect(justBelow, lessThan(0.001));
      // Monotonic as the ratio degrades.
      var prev = -1.0;
      for (var ema = 0.18; ema >= 0.0; ema -= 0.01) {
        final d = nsbDeficit(ratioEma: ema, healthyBaseline: 0.18);
        expect(d, greaterThanOrEqualTo(prev));
        prev = d;
      }
    });

    test('degenerate baseline <= 0 yields 0 (never divides by zero)', () {
      expect(nsbDeficit(ratioEma: 0.1, healthyBaseline: 0.0), 0.0);
    });
  });

  group('nsbKickBassRatio', () {
    test('k = 0 returns legacyRatio bit-exact (flag-off identity)', () {
      expect(
          nsbKickBassRatio(
              legacyRatio: 0.1234, band1: 0.5, totalE: 1.0, flux: 0.9, k: 0.0),
          0.1234);
      expect(
          nsbKickBassRatio(
              legacyRatio: 0.1234, band1: 0.5, totalE: 1.0, flux: 0.9, k: -1),
          0.1234);
    });

    test('small-speaker case: pinned 0.45 kick weight recovers with k', () {
      // No sub-bass: b0=0.01, b1=0.06, four upper bands 0.10 each.
      const b0 = 0.01, b1 = 0.06;
      const totalE = b0 + b1 + 0.40;
      const legacy = (b0 + b1) / totalE; // ≈ 0.149 → weight pinned at 0.45
      expect(_kickWeight(legacy), 0.45);
      final relieved = nsbKickBassRatio(
          legacyRatio: legacy, band1: b1, totalE: totalE, flux: 0.5, k: 1.0);
      // alt = 0.12/0.47 + 0.05 ≈ 0.305 → full kick weight restored.
      expect(_kickWeight(relieved), closeTo(1.0, 1e-9));
    });

    test('ratio shift is monotonic in k (continuous reweighting)', () {
      var prev = -1.0;
      for (var k = 0.0; k <= 1.0; k += 0.1) {
        final r = nsbKickBassRatio(
            legacyRatio: 0.10, band1: 0.10, totalE: 0.50, flux: 0.3, k: k);
        expect(r, greaterThanOrEqualTo(prev));
        prev = r;
      }
    });

    test('flux contributes only its bounded 0.10 share', () {
      final noFlux = nsbKickBassRatio(
          legacyRatio: 0.10, band1: 0.10, totalE: 0.50, flux: 0.0, k: 1.0);
      final fullFlux = nsbKickBassRatio(
          legacyRatio: 0.10, band1: 0.10, totalE: 0.50, flux: 1.0, k: 1.0);
      expect(fullFlux - noFlux, closeTo(0.10, 1e-9));
      // Garbage flux beyond 1 is clamped, not amplified.
      final insaneFlux = nsbKickBassRatio(
          legacyRatio: 0.10, band1: 0.10, totalE: 0.50, flux: 99.0, k: 1.0);
      expect(insaneFlux, fullFlux);
    });

    test('alt evidence clamped to 1 — a bass-only frame cannot overshoot', () {
      final r = nsbKickBassRatio(
          legacyRatio: 0.9, band1: 5.0, totalE: 1.0, flux: 1.0, k: 1.0);
      expect(r, lessThanOrEqualTo(1.0));
    });

    test('zero total energy falls back to legacy (no NaN/Inf)', () {
      final r = nsbKickBassRatio(
          legacyRatio: 0.2, band1: 0.1, totalE: 0.0, flux: 0.5, k: 1.0);
      expect(r, 0.2);
    });
  });

  group('nsbDownbeatAccent', () {
    test('k = 0 returns band0 bit-exact', () {
      expect(nsbDownbeatAccent(band0: 0.37, band1: 0.9, k: 0.0), 0.37);
    });

    test('k = 1 returns band1; midpoint blends linearly', () {
      expect(nsbDownbeatAccent(band0: 0.0, band1: 0.4, k: 1.0), 0.4);
      expect(nsbDownbeatAccent(band0: 0.0, band1: 0.4, k: 0.5),
          closeTo(0.2, 1e-9));
    });

    test('k beyond 1 is clamped — cannot extrapolate past band1', () {
      expect(nsbDownbeatAccent(band0: 0.0, band1: 0.4, k: 5.0), 0.4);
    });
  });
}

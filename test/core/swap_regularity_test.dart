import 'package:crowd/core/session_event_logger.dart';
import 'package:flutter_test/flutter_test.dart';

/// Baseline metric for the metronome rework: how EVEN the colour cadence is
/// inside one 10 s window. Targets after `GridEngine`: cv < 0.03,
/// jitter p95 < 25 ms, drought 0.
///
/// Written to break the metric, not to confirm it — the cases below are the
/// ones where a naive implementation reports the wrong thing.
void main() {
  group('guards', () {
    test('returns null below the sample floor', () {
      expect(swapRegularity(<int>[]), isNull);
      expect(swapRegularity(<int>[1000, 1000, 1000, 1000]), isNull);
      expect(swapRegularity(<int>[1000, 1000, 1000, 1000, 1000]), isNotNull);
    });

    test('honours a caller-supplied floor', () {
      expect(swapRegularity(<int>[1000, 1000], minSamples: 2), isNotNull);
      expect(swapRegularity(<int>[1000, 1000], minSamples: 3), isNull);
    });

    test('degenerate all-zero gaps return null instead of NaN', () {
      final r = swapRegularity(<int>[0, 0, 0, 0, 0, 0]);
      expect(r, isNull);
    });

    test('does not mutate the caller list', () {
      final gaps = <int>[2000, 1000, 1500, 1000, 1000, 1000];
      final copy = List<int>.from(gaps);
      swapRegularity(gaps);
      expect(gaps, copy);
    });
  });

  group('cv — the headline number', () {
    test('a perfect metronome reports zero', () {
      final r = swapRegularity(List<int>.filled(8, 1000))!;
      expect(r.cv, closeTo(0.0, 1e-12));
      expect(r.jitterP95, closeTo(0.0, 1e-12));
      expect(r.drought, 0);
      expect(r.n, 8);
    });

    test('matches a hand-computed sigma/mu', () {
      // mean 1000, population sigma 100 → cv 0.10
      final r = swapRegularity(<int>[900, 1100, 900, 1100, 900, 1100])!;
      expect(r.cv, closeTo(0.10, 1e-9));
    });

    test('scale-free: doubling every gap leaves cv unchanged', () {
      final slow = swapRegularity(<int>[900, 1100, 900, 1100, 900, 1100])!;
      final fast = swapRegularity(<int>[450, 550, 450, 550, 450, 550])!;
      expect(fast.cv, closeTo(slow.cv, 1e-9));
    });

    test('a uniformly WRONG but even cadence still reports cv 0', () {
      // Every gap twice as long as it should be, but perfectly even. Evenness
      // is what this measures; rate is ev_s / sgap's job. Documented, not a bug.
      final r = swapRegularity(List<int>.filled(8, 2000))!;
      expect(r.cv, closeTo(0.0, 1e-12));
    });

    test('the 1.5.1 field shape lands far above the 3 % target', () {
      // Measured cadence: ~0.83 swaps/s with the stride flipping between one
      // and two beats — the "hits, skips two, hits" the owner reported.
      final r = swapRegularity(<int>[
        1205, 1205, 2410, 1205, 1205, 2410, 1205, 1205,
      ])!;
      expect(r.cv, greaterThan(0.03));
      expect(r.cv, closeTo(0.346, 0.01));
    });
  });

  group('drought — a dropout, not a rhythm', () {
    test('counts gaps past 1.25x the window median', () {
      final r = swapRegularity(<int>[1000, 1000, 1000, 1000, 1000, 3000])!;
      expect(r.drought, 1);
    });

    test('is exclusive at exactly 1.25x', () {
      final r = swapRegularity(<int>[1000, 1000, 1000, 1000, 1000, 1250])!;
      expect(r.drought, 0);
      final r2 = swapRegularity(<int>[1000, 1000, 1000, 1000, 1000, 1251])!;
      expect(r2.drought, 1);
    });

    test('a clean bimodal window is a cv failure, NOT a drought', () {
      // Half the gaps at one beat, half at two. The median sits inside the
      // upper hump, so nothing exceeds 1.25x it — and that is the correct
      // reading: the cadence is irregular, not dropping out.
      final r = swapRegularity(<int>[1000, 1000, 1000, 2000, 2000, 2000])!;
      expect(r.drought, 0);
      expect(r.cv, greaterThan(0.3));
    });

    test('a long silence inside an otherwise clean window is caught', () {
      final r = swapRegularity(<int>[
        1000, 1000, 1000, 1000, 1000, 1000, 1000, 8000,
      ])!;
      expect(r.drought, 1);
      expect(r.cv, greaterThan(0.03));
    });
  });

  group('jitterP95 — deviation from the window nominal', () {
    test('is measured against the median, not the mean', () {
      // One huge outlier drags the mean but not the median; the remaining gaps
      // must still read as tight.
      final r = swapRegularity(<int>[
        1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000, 9000,
      ])!;
      // Nearest-rank p95 of 10 samples is the last one — the outlier itself.
      expect(r.jitterP95, closeTo(8000.0, 1.0));
      // …but nine of ten deviations are zero, which the median guarantees.
      final tight = swapRegularity(List<int>.filled(9, 1000))!;
      expect(tight.jitterP95, closeTo(0.0, 1e-12));
    });

    test('a 20 ms wobble reports about 20 ms', () {
      final r = swapRegularity(<int>[
        980, 1000, 1020, 1000, 980, 1020, 1000, 1000,
      ])!;
      expect(r.jitterP95, closeTo(20.0, 0.1));
      expect(r.cv, lessThan(0.03), reason: 'a 2 % wobble passes the target');
    });

    test('never negative, whatever the ordering', () {
      for (final gaps in <List<int>>[
        <int>[3000, 1000, 1000, 1000, 1000],
        <int>[1000, 1000, 1000, 1000, 3000],
        <int>[1, 1, 1, 1, 100000],
      ]) {
        expect(swapRegularity(gaps)!.jitterP95, greaterThanOrEqualTo(0.0));
      }
    });
  });

  group('jitterMax — the companion p95 needs', () {
    test('equals p95 at small n, which is the point of reporting both', () {
      // Nearest-rank p95 of 7 samples IS the maximum. A "< 25 ms" target read
      // off a 7-gap window is therefore a different statistic from the same
      // target read off a 50-gap window; publishing max makes that visible
      // instead of leaving it to be discovered later.
      final small = swapRegularity(<int>[
        1000, 1000, 1000, 1000, 1000, 1000, 1400,
      ])!;
      expect(small.n, 7);
      expect(small.jitterP95, closeTo(small.jitterMax, 1e-12));
    });

    test('separates from p95 once the window is big enough', () {
      // 40 tight gaps plus one outlier: p95 lands inside the tight cluster,
      // max is the outlier.
      final gaps = <int>[...List<int>.filled(40, 1000), 5000];
      final r = swapRegularity(gaps)!;
      expect(r.n, 41);
      expect(r.jitterMax, closeTo(4000.0, 1.0));
      expect(r.jitterP95, lessThan(r.jitterMax));
      expect(r.jitterP95, closeTo(0.0, 1e-12));
    });

    test('is never below p95', () {
      for (final gaps in <List<int>>[
        <int>[1000, 1000, 1000, 1000, 1000],
        <int>[500, 1000, 1500, 2000, 2500, 3000, 3500],
        <int>[1, 1, 1, 1, 1, 999999],
      ]) {
        final r = swapRegularity(gaps)!;
        expect(r.jitterMax, greaterThanOrEqualTo(r.jitterP95));
      }
    });
  });

  test('order of the input never changes the result', () {
    final a = swapRegularity(<int>[1000, 2000, 1000, 1500, 1000, 1200])!;
    final b = swapRegularity(<int>[1500, 1000, 1200, 1000, 2000, 1000])!;
    expect(b.cv, closeTo(a.cv, 1e-12));
    expect(b.jitterP95, closeTo(a.jitterP95, 1e-12));
    expect(b.jitterMax, closeTo(a.jitterMax, 1e-12));
    expect(b.drought, a.drought);
  });
}

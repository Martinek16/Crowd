import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/textural_novelty.dart';

void main() {
  group('texturalFeatureVector', () {
    test('produces a 7-dim clamped vector', () {
      final v = texturalFeatureVector([0.1, 0.2, 0.3, 0.4, 0.5, 0.6], 0.7);
      expect(v.length, 7);
      expect(v[0], closeTo(0.1, 1e-9));
      expect(v[6], closeTo(0.7, 1e-9));
    });

    test('null/NaN centroid falls back to neutral 0.5', () {
      final v = texturalFeatureVector([0, 0, 0, 0, 0, 0], null);
      expect(v[6], 0.5);
      final v2 = texturalFeatureVector([0, 0, 0, 0, 0, 0], double.nan);
      expect(v2[6], 0.5);
    });

    test('short bands pad with 0, out-of-range clamps', () {
      final v = texturalFeatureVector([2.0, -1.0], 5.0);
      expect(v[0], 1.0); // clamped high
      expect(v[1], 0.0); // clamped low
      expect(v[2], 0.0); // padded
      expect(v[6], 1.0); // centroid clamped
    });
  });

  group('cosineDistance', () {
    test('identical vectors → 0', () {
      final a = [0.2, 0.4, 0.1, 0.0, 0.3, 0.5, 0.6];
      expect(cosineDistance(a, List<double>.of(a)), closeTo(0.0, 1e-9));
    });

    test('disjoint spectral shape → clearly positive', () {
      final bass = [1.0, 0.8, 0.0, 0.0, 0.0, 0.0, 0.1];
      final treble = [0.0, 0.0, 0.0, 0.0, 0.8, 1.0, 0.9];
      expect(cosineDistance(bass, treble), greaterThan(0.5));
    });

    test('zero vector → 0 (no novelty from silence-ish frame)', () {
      final z = List<double>.filled(7, 0.0);
      final a = [0.2, 0.4, 0.1, 0.0, 0.3, 0.5, 0.6];
      expect(cosineDistance(z, a), 0.0);
    });
  });

  group('halfWindowNovelty', () {
    List<List<double>> fill(List<double> vec, int n) =>
        List<List<double>>.generate(n, (_) => List<double>.of(vec));

    test('constant texture → ~0', () {
      final ring = fill([0.5, 0.4, 0.3, 0.2, 0.1, 0.0, 0.5], 16);
      expect(halfWindowNovelty(ring), closeTo(0.0, 1e-9));
    });

    test('abrupt change in the recent half → positive', () {
      final older = fill([1.0, 0.8, 0.0, 0.0, 0.0, 0.0, 0.1], 8);
      final recent = fill([0.0, 0.0, 0.0, 0.0, 0.8, 1.0, 0.9], 8);
      final ring = <List<double>>[...older, ...recent];
      expect(halfWindowNovelty(ring), greaterThan(0.3));
    });
  });

  group('adaptiveThreshold', () {
    test('median + k·MAD ignores a lone spike', () {
      final vals = <double>[0.1, 0.1, 0.1, 0.1, 0.9]; // 0.9 is the spike
      final thr = adaptiveThreshold(vals, 2.0);
      // median 0.1, MAD 0 → threshold 0.1; the spike does not raise its own bar
      expect(thr, closeTo(0.1, 1e-9));
      expect(0.9 > thr, isTrue);
    });
  });

  group('TexturalNovelty coordinator', () {
    // Small holds so the time-driven paths are reachable in a fast test.
    TexturalNovelty make() => TexturalNovelty(
          minFramesForNovelty: 4,
          minNoveltyWindow: 8,
          minHoldMs: 1000,
          maxHoldMs: 5000,
          absoluteMinGapMs: 250,
        );

    const bassFrame = [1.0, 0.8, 0.0, 0.0, 0.0, 0.0]; // bands only
    const trebleFrame = [0.0, 0.0, 0.0, 0.0, 0.8, 1.0];

    test('constant texture never fires until the max-hold forces a change',
        () {
      final tn = make();
      var t = 0.0;
      var fires = 0;
      double? firstFireAt;
      var allFiresMaxHoldForced = true;
      // 6 s of identical frames at 20 ms steps.
      for (int i = 0; i < 300; i++) {
        final r = tn.step(
          bands: bassFrame,
          spectralCentroid: 0.2,
          nowMs: t,
          isSilent: false,
        );
        if (r.decision == TexturalDecision.fire) {
          fires++;
          firstFireAt ??= t;
          if (!r.maxHoldForced) allFiresMaxHoldForced = false;
        }
        t += 20;
      }
      // Only the max-hold path should have fired (~every 5 s), and every such
      // fire must be flagged maxHoldForced (no real boundary in flat input).
      expect(fires, greaterThanOrEqualTo(1));
      expect(firstFireAt, isNotNull);
      expect(firstFireAt!, greaterThanOrEqualTo(5000.0));
      expect(allFiresMaxHoldForced, isTrue);
    });

    test('an abrupt timbre switch (past min-hold) fires exactly one boundary',
        () {
      final tn = make();
      var t = 0.0;
      // Warm up on bass texture well past min-hold (no boundary expected:
      // the texture is stable, novelty ~0).
      for (int i = 0; i < 120; i++) {
        final r = tn.step(
          bands: bassFrame,
          spectralCentroid: 0.2,
          nowMs: t,
          isSilent: false,
        );
        expect(r.decision, TexturalDecision.hold);
        t += 20;
      }
      // Switch to treble texture; within a ring-length the recent half diverges.
      var fires = 0;
      var boundaryFireWasMaxHold = false;
      for (int i = 0; i < 80; i++) {
        final r = tn.step(
          bands: trebleFrame,
          spectralCentroid: 0.9,
          nowMs: t,
          isSilent: false,
        );
        if (r.decision == TexturalDecision.fire) {
          fires++;
          if (r.maxHoldForced) boundaryFireWasMaxHold = true;
        }
        t += 20;
      }
      // One boundary for the switch; min-hold prevents a burst of re-fires. The
      // fire is a real timbral boundary, not a max-hold timeout (the switch
      // happens well within the 5 s max-hold window).
      expect(fires, 1);
      expect(boundaryFireWasMaxHold, isFalse);
    });

    test('min-hold blocks a rapid second boundary', () {
      final tn = make();
      var t = 0.0;
      // Warm up.
      for (int i = 0; i < 60; i++) {
        tn.step(bands: bassFrame, spectralCentroid: 0.2, nowMs: t, isSilent: false);
        t += 20;
      }
      // Two switches only 200 ms apart (< 1000 ms min-hold).
      int fires = 0;
      for (int i = 0; i < 5; i++) {
        final r = tn.step(bands: trebleFrame, spectralCentroid: 0.9, nowMs: t, isSilent: false);
        if (r.decision == TexturalDecision.fire) fires++;
        t += 20;
      }
      for (int i = 0; i < 5; i++) {
        final r = tn.step(bands: bassFrame, spectralCentroid: 0.2, nowMs: t, isSilent: false);
        if (r.decision == TexturalDecision.fire) fires++;
        t += 20;
      }
      expect(fires, lessThanOrEqualTo(1));
    });

    test('takeover: first boundary may fire after takeoverHoldMs, not minHold',
        () {
      final tn = TexturalNovelty(
        minFramesForNovelty: 4,
        minNoveltyWindow: 8,
        minHoldMs: 4000,
        takeoverHoldMs: 1000,
        maxHoldMs: 20000,
        absoluteMinGapMs: 250,
      );
      // Simulate takeover: the beat path swapped at t=0, textural takes over.
      tn.notePriorFire(0);
      var t = 100.0;
      // Warm up on bass texture (stable → no boundary).
      for (int i = 0; i < 55; i++) {
        tn.step(bands: bassFrame, spectralCentroid: 0.2, nowMs: t, isSilent: false);
        t += 20;
      }
      // t ≈ 1200 > takeoverHold 1000 but ≪ minHold 4000. Switch texture.
      double? firstFireAt;
      for (int i = 0; i < 60; i++) {
        final r = tn.step(
            bands: trebleFrame, spectralCentroid: 0.9, nowMs: t, isSilent: false);
        if (r.decision == TexturalDecision.fire) {
          firstFireAt ??= t;
        }
        t += 20;
      }
      expect(firstFireAt, isNotNull);
      expect(firstFireAt!, greaterThanOrEqualTo(1000.0)); // takeover floor holds
      expect(firstFireAt, lessThan(4000.0)); // but NOT the full min-hold
      // A second boundary right after must honour the FULL min-hold.
      var secondFires = 0;
      final secondSwitchStart = t;
      for (int i = 0; i < 60; i++) {
        final r = tn.step(
            bands: bassFrame, spectralCentroid: 0.2, nowMs: t, isSilent: false);
        if (r.decision == TexturalDecision.fire &&
            t - firstFireAt < 4000.0) {
          secondFires++;
        }
        t += 20;
        if (t - secondSwitchStart > 1500) break; // stay inside the min-hold
      }
      expect(secondFires, 0);
    });

    test('notePriorFire seeds the hold clock; isFresh tracks arming', () {
      final tn = make();
      expect(tn.isFresh, isTrue);
      tn.notePriorFire(500);
      expect(tn.isFresh, isFalse);
      tn.reset();
      expect(tn.isFresh, isTrue);
    });

    test('silence holds and resets state', () {
      final tn = make();
      var t = 0.0;
      for (int i = 0; i < 60; i++) {
        tn.step(bands: bassFrame, spectralCentroid: 0.2, nowMs: t, isSilent: false);
        t += 20;
      }
      final r = tn.step(
        bands: bassFrame,
        spectralCentroid: 0.2,
        nowMs: t,
        isSilent: true,
      );
      expect(r.decision, TexturalDecision.hold);
      expect(r.novelty, 0.0);
      expect(tn.novelty, 0.0);
    });
  });
}

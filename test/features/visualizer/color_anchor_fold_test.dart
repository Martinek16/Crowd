// test/features/visualizer/color_anchor_fold_test.dart
//
// Tempo-dependent downbeat-anchor floor (se_color_anchor_fold_ms).
//
// The fixed min-stride-2 floor held the measured colour rate at 0.45-0.54
// swaps/beat in every 1.4.4-1.4.7 session — the colour changed on every OTHER
// tempo beat at every tempo, which reads as skipping at normal tempi. The fold
// makes the floor tempo-dependent: still 2 while a beat is shorter than the
// configured length, 1 otherwise. These tests try to break it: the default must
// be byte-identical to the old fixed floor, the boundary must not be off by one
// beat, out-of-range config must clamp, and strideForBpm (shared grid) must
// agree with the floor the solo chain uses.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:crowd/audio/swap_color_gate.dart';

void main() {
  group('anchorMinStrideFor', () {
    test('default (fold off) keeps the fixed floor at every tempo', () {
      final eff = SwapEffect();
      for (var bpm = 40.0; bpm <= 240.0; bpm += 5.0) {
        expect(eff.anchorMinStrideFor(bpm), 2, reason: 'bpm=$bpm');
      }
    });

    test('explicit 0 is identical to the default', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': 0.0});
      expect(eff.anchorMinStrideFor(120), 2);
      expect(eff.anchorMinStrideFor(192), 2);
    });

    test('fold 320 releases the floor at normal tempi', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': 320.0});
      expect(eff.anchorMinStrideFor(90), 1); // 667 ms
      expect(eff.anchorMinStrideFor(120), 1); // 500 ms
      expect(eff.anchorMinStrideFor(174), 1); // 345 ms
    });

    test('fold 320 still folds a double-tempo octave lock', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': 320.0});
      expect(eff.anchorMinStrideFor(192), 2); // 312 ms
      expect(eff.anchorMinStrideFor(240), 2); // 250 ms
    });

    test('boundary is exclusive — a beat exactly as long as the fold passes',
        () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': 320.0});
      expect(eff.anchorMinStrideFor(60000.0 / 320.0), 1); // exactly 320 ms
      expect(eff.anchorMinStrideFor(60000.0 / 319.0), 2); // 319 ms
    });

    test('unknown tempo falls back to the safe floor', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': 320.0});
      expect(eff.anchorMinStrideFor(0), 2);
      expect(eff.anchorMinStrideFor(-1), 2);
    });

    test('out-of-range config clamps', () {
      final hi = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': 5000.0});
      // Clamped to 600 ms = 100 BPM: slower than that still swaps every beat.
      expect(hi.anchorMinStrideFor(90), 1);
      expect(hi.anchorMinStrideFor(120), 2);

      final lo = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': -50.0});
      expect(lo.anchorMinStrideFor(120), 2); // clamped to 0 = inert
    });

    test('turning the fold off mid-session restores the fixed floor', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': 320.0});
      expect(eff.anchorMinStrideFor(120), 1);
      eff.applyRemoteConfig({'se_color_anchor_fold_ms': 0.0});
      expect(eff.anchorMinStrideFor(120), 2);
    });
  });

  // The shipped pairing: se_color_fold_min_ms == se_color_anchor_fold_ms. The
  // fold sets the rate in milliseconds (octave-immune) and the floor releases at
  // the same beat length, so the two limiters cannot stack into a silent 2x.
  group('fold and anchor floor at the same threshold', () {
    const target = 380.0;
    int effStride(SwapEffect eff, double bpm) {
      final fold = colorFoldStride(bpm: bpm, foldMinMs: target);
      final floor = eff.anchorMinStrideFor(bpm);
      return fold > floor ? fold : floor;
    }

    test('neither limiter ever doubles the other', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': target});
      for (var bpm = 60.0; bpm <= 240.0; bpm += 1.0) {
        expect(effStride(eff, bpm), colorFoldStride(bpm: bpm, foldMinMs: target),
            reason: 'bpm=$bpm — floor must not exceed the fold');
      }
    });

    test('the colour interval stays in one band across the octave', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_fold_ms': target});
      // 96 and its double 192 must land within a few ms of each other — the
      // 625 vs 1250 ms swing is exactly the reported "sometimes too often,
      // sometimes too rarely".
      double interval(double bpm) => (60000.0 / bpm) * effStride(eff, bpm);
      expect(interval(192), closeTo(interval(96), 1.0));
      expect(interval(180), closeTo(interval(90), 1.0));
      // The fold can only ever raise an interval, never cap one: below the
      // threshold the interval is the beat itself. The tight bound is therefore
      // target + one beat, which is what forbids a silent extra doubling.
      for (var bpm = 60.0; bpm <= 240.0; bpm += 1.0) {
        final beatMs = 60000.0 / bpm;
        expect(interval(bpm), greaterThanOrEqualTo(target - 0.001),
            reason: 'bpm=$bpm');
        expect(interval(bpm), lessThan(target + beatMs), reason: 'bpm=$bpm');
      }
    });
  });

  group('strideForBpm carries the same floor', () {
    test('fold releases the shared grid at normal tempi', () {
      final eff = SwapEffect()..applyRemoteConfig({
          'se_color_anchor_downbeat': 1.0,
          'se_color_anchor_fold_ms': 320.0,
        });
      // Without the fold these were floored to 2 (see grid_stride_anchor_test).
      expect(eff.strideForBpm(70, 1), 1);
      expect(eff.strideForBpm(100, 1), 1);
      // Band still governs above the floor.
      expect(eff.strideForBpm(130, 1), 2);
      expect(eff.strideForBpm(240, 1), 4);
    });

    test('shared grid and solo floor never disagree', () {
      final eff = SwapEffect()..applyRemoteConfig({
          'se_color_anchor_downbeat': 1.0,
          'se_color_anchor_fold_ms': 320.0,
        });
      for (var bpm = 60.0; bpm <= 240.0; bpm += 5.0) {
        expect(eff.strideForBpm(bpm, 1) >= eff.anchorMinStrideFor(bpm), isTrue,
            reason: 'bpm=$bpm');
      }
    });
  });
}

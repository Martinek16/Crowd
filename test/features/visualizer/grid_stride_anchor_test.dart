// test/features/visualizer/grid_stride_anchor_test.dart
//
// Downbeat-anchor parity for the shared grid (se_color_anchor_downbeat).
//
// The solo colour path swaps at min every-other-beat when anchored, so
// SwapEffect.strideForBpm — which feeds the host's GridDescriptor stride —
// must carry the same floor or a group show flips 2x faster than the same
// phone solo. These tests try to break the floor: hysteresis undercutting it,
// the flag-off path drifting from byte-identical, and fast tempi where the
// band already exceeds the floor.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

void main() {
  group('strideForBpm anchor floor', () {
    test('flag off (default) is unchanged across the tempo range', () {
      final eff = SwapEffect();
      // Defaults: band 560 ms ± 40 ms → boundary near 115 BPM.
      expect(eff.strideForBpm(70, 1), 1);
      expect(eff.strideForBpm(100, 1), 1);
      expect(eff.strideForBpm(110, 1), 1);
      expect(eff.strideForBpm(130, 1), 2);
      expect(eff.strideForBpm(240, 1), 4);
    });

    test('explicit flag 0 stays byte-identical to the default path', () {
      final ref = SwapEffect();
      final off = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_downbeat': 0.0});
      for (var bpm = 60.0; bpm <= 200.0; bpm += 5.0) {
        for (final current in [1, 2, 4]) {
          expect(off.strideForBpm(bpm, current), ref.strideForBpm(bpm, current),
              reason: 'bpm=$bpm current=$current');
        }
      }
    });

    test('flag on floors mid/slow tempo at every-other-beat', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_downbeat': 1.0});
      expect(eff.strideForBpm(70, 1), 2); // slow: band says 1, floor wins
      expect(eff.strideForBpm(100, 1), 2);
      expect(eff.strideForBpm(110, 1), 2);
    });

    test('flag on leaves fast-tempo band strides alone', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_downbeat': 1.0});
      expect(eff.strideForBpm(130, 1), 2); // band already >= floor
      expect(eff.strideForBpm(240, 1), 4);
    });

    test('hysteresis cannot pull a floored stride back below the floor', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_downbeat': 1.0});
      // Slow tempo with current=2: the lower loop would drop to 1
      // (beat*(2/2)=857 >= 600), the floor must re-assert 2 — a stable
      // fixed point, not a 1↔2 oscillation across successive calls.
      var stride = 2;
      for (var i = 0; i < 5; i++) {
        stride = eff.strideForBpm(70, stride);
        expect(stride, 2, reason: 'iteration $i');
      }
    });

    test('turning the flag off mid-session releases the floor', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'se_color_anchor_downbeat': 1.0});
      expect(eff.strideForBpm(100, 1), 2);
      eff.applyRemoteConfig({'se_color_anchor_downbeat': 0.0});
      expect(eff.strideForBpm(100, 2), 1); // band takes it back down
    });
  });
}

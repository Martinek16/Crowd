import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/noise_floor_gate.dart';

void main() {
  group('NoiseFloorGate', () {
    test('floor falls fast when rms drops', () {
      final g = NoiseFloorGate();
      g.update(0.02, 0);
      expect(g.floor, closeTo(0.02, 1e-9));
      g.update(0.002, 20);
      // fallAlpha 0.5 -> floor moves halfway down per sample.
      expect(g.floor, closeTo(0.011, 1e-6));
      g.update(0.002, 40);
      expect(g.floor, closeTo(0.0065, 1e-6));
    });

    test('floor rises slowly (riseTauMs)', () {
      final g = NoiseFloorGate();
      g.update(0.002, 0);
      g.update(0.02, 20);
      // alpha = 20/10000 = 0.002 -> tiny rise.
      expect(g.floor, closeTo(0.002 + (0.02 - 0.002) * 0.002, 1e-9));
      expect(g.floor, lessThan(0.0025));
    });

    test('opens on 1m distance profile and stays open through troughs', () {
      final g = NoiseFloorGate();
      // Alternate troughs 0.003 and peaks 0.008 every 100ms.
      var t = 0.0;
      g.update(0.003, t);
      var open = false;
      for (var i = 0; i < 100; i++) {
        t += 100;
        open = g.update(i.isEven ? 0.008 : 0.003, t);
      }
      expect(open, isTrue);
      // Floor stays near the troughs.
      expect(g.floor, lessThan(0.005));
      // A single trough must not close the gate (hysteresis).
      expect(g.update(0.003, t + 100), isTrue);
    });

    test('never opens in true silence', () {
      final g = NoiseFloorGate();
      var t = 0.0;
      var open = false;
      for (var i = 0; i < 200; i++) {
        open = g.update(0.0008, t);
        t += 100;
      }
      expect(open, isFalse);
    });

    test('steady mid-level noise never opens (floor tracks it)', () {
      final g = NoiseFloorGate();
      var t = 0.0;
      var open = false;
      for (var i = 0; i < 600; i++) {
        open = g.update(0.004, t);
        t += 100;
      }
      // rms == floor -> never >= openK x floor.
      expect(open, isFalse);
      expect(g.floor, closeTo(0.004, 1e-4));
    });

    test('hysteresis + hold: closes only after holdMs below closeK x floor',
        () {
      final g = NoiseFloorGate();
      g.update(0.002, 0);
      // Open: 0.008 >= max(0.0012, 0.002*2.2=0.0044).
      expect(g.update(0.008, 100), isTrue);
      // Floor barely moved; 0.004 > closeK*floor (~0.0026) -> stays open.
      expect(g.update(0.004, 200), isTrue);
      // Deep trough inside the hold window: still open (hangover).
      expect(g.update(0.001, 300), isTrue);
      // Sustained silence past the hold -> closes.
      var t = 300.0;
      var open = true;
      while (t < 2200) {
        t += 100;
        open = g.update(0.001, t);
      }
      expect(open, isFalse);
    });

    test('floor is clamped to [floorMin, floorMax]', () {
      final g = NoiseFloorGate();
      g.update(0.5, 0);
      expect(g.floor, 0.05);
      final g2 = NoiseFloorGate();
      g2.update(0.0, 0);
      for (var i = 1; i < 10; i++) {
        g2.update(0.0, i * 100.0);
      }
      expect(g2.floor, 0.0003);
    });

    test('reset clears state', () {
      final g = NoiseFloorGate();
      g.update(0.002, 0);
      g.update(0.02, 100);
      expect(g.isOpen, isTrue);
      g.reset();
      expect(g.isOpen, isFalse);
      // Next sample re-seeds floor.
      g.update(0.01, 200);
      expect(g.floor, closeTo(0.01, 1e-9));
    });
  });
}

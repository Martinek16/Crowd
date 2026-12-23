import 'package:crowd/features/visualizer/start_breath.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('untouched while nothing is held', () {
    final b = StartBreath();
    for (var i = 0; i < 100; i++) {
      expect(b.step(holding: false, dtMs: 16), 1.0);
    }
    expect(b.active, isFalse);
  });

  test('breathes slowly and never goes dark', () {
    final b = StartBreath();
    var prev = 1.0, turns = 0, dir = 0;
    var low = 1.0;
    for (var t = 0; t < 6400; t += 16) {
      final g = b.step(holding: true, dtMs: 16);
      expect((g - prev).abs(), lessThan(0.006), reason: 'no step');
      final d = g > prev ? 1 : -1;
      if (dir != 0 && d != dir) turns++;
      dir = d;
      prev = g;
      if (g < low) low = g;
    }
    expect(low, closeTo(1 - StartBreath.depth, 0.01));
    expect(turns, lessThanOrEqualTo(4), reason: 'far under 3 flashes/s');
  });

  test('the takeover glides back to full', () {
    final b = StartBreath();
    for (var t = 0; t < 1600; t += 16) {
      b.step(holding: true, dtMs: 16);
    }
    var prev = b.gain;
    expect(prev, lessThan(0.75));
    for (var t = 0; t < 3000; t += 16) {
      final g = b.step(holding: false, dtMs: 16);
      expect(g, inInclusiveRange(prev, prev + 0.011));
      prev = g;
    }
    expect(b.gain, 1.0);
    expect(b.active, isFalse);
  });
}

// test/features/visualizer/brightness_env_test.dart — brt_env.
import 'package:crowd/features/visualizer/brightness_env.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('range: 0.65–1.0 of the ceiling, never below the floor', () {
    double t(double i, double p) =>
        brtEnvTarget(intensity: i, presence: p, floor: 0.2, ceiling: 0.8);
    expect(t(0, 0), closeTo(0.65 * 0.8, 1e-9));
    expect(t(1, 1), closeTo(0.8, 1e-9));
    expect(t(0.5, 1), greaterThan(t(0.5, 0)), reason: 'drums brighten');
    expect(t(0.8, 1), greaterThan(t(0.5, 1)), reason: 'loud brightens');
    expect(
      brtEnvTarget(intensity: 0, presence: 0, floor: 0.7, ceiling: 0.8),
      0.7,
    );
  });

  test('up fast (~0.4 s), down slow (~4 s)', () {
    var b = 0.5;
    for (var t = 0; t < 400; t += 100) {
      b = brtEnvStep(b, 1.0, 100);
    }
    expect(b, closeTo(0.5 + 0.5 * 0.632, 0.02), reason: '63 % in one τ up');
    var d = 1.0;
    for (var t = 0; t < 400; t += 100) {
      d = brtEnvStep(d, 0.5, 100);
    }
    expect(d, greaterThan(0.94), reason: 'a dip for one beat barely shows');
    for (var t = 400; t < 4000; t += 100) {
      d = brtEnvStep(d, 0.5, 100);
    }
    expect(d, closeTo(1.0 - 0.5 * 0.632, 0.02), reason: '63 % in 4 s down');
  });

  test('a target that flips every beat (a pulse) is flattened', () {
    var b = 0.8;
    final seen = <double>[];
    for (var t = 0; t < 20000; t += 50) {
      final target = (t ~/ 470).isEven ? 0.8 : 0.6;
      b = brtEnvStep(b, target, 50);
      if (t > 10000) seen.add(b);
    }
    final span =
        seen.reduce((a, c) => a > c ? a : c) -
        seen.reduce((a, c) => a < c ? a : c);
    expect(span, lessThan(0.1));
  });
}

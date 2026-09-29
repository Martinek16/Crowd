import 'package:crowd/audio/pulse_periodicity.dart';
import 'package:flutter_test/flutter_test.dart';

double kick(double t, double beatMs) {
  final since = t % beatMs;
  return since < 60 ? 1 - since / 60 : 0.0;
}

void main() {
  test('a kick at 125 BPM: best lag 480 ms, folded 125', () {
    final p = PulsePeriodicity(400);
    for (var t = 0.0; t < 5000; t += 20) {
      p.onFrame(nowMs: t, osf: kick(t, 480));
    }
    final (c, lag) = p.measure(400);
    expect(c, greaterThan(0.6));
    expect(lag, closeTo(480, 10));
    expect(PulsePeriodicity.foldedBpm(lag), closeTo(125, 3));
  });

  test('folding: 62.5 → 125, 200 → 100, 0 → 0', () {
    expect(PulsePeriodicity.foldedBpm(960), closeTo(125, 0.1));
    expect(PulsePeriodicity.foldedBpm(300), closeTo(100, 0.1));
    expect(PulsePeriodicity.foldedBpm(0), 0);
  });

  test('silence measures (0, 0)', () {
    final p = PulsePeriodicity(400);
    for (var t = 0.0; t < 5000; t += 20) {
      p.onFrame(nowMs: t, osf: 0);
    }
    expect(p.measure(400), (0.0, 0.0));
  });

  test('filled counts up to capacity; reset empties it', () {
    final p = PulsePeriodicity(400);
    for (var t = 0.0; t < 2000; t += 20) {
      p.onFrame(nowMs: t, osf: 0.5);
    }
    expect(p.filled, inInclusiveRange(195, 205));
    p.reset();
    expect(p.filled, 0);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/quiet_auto_close.dart';

void main() {
  const stepMs = 20;

  /// Runs [ms] of quiet or sound from [from]; the time it closed, or null.
  int? run(QuietAutoClose c, int from, int ms, {required bool quiet}) {
    for (var t = from; t < from + ms; t += stepMs) {
      if (c.update(t, quiet: quiet)) return t;
    }
    return null;
  }

  test('two minutes of quiet end the show, not a moment sooner', () {
    final c = QuietAutoClose();
    expect(run(c, 0, 60000, quiet: false), isNull);
    expect(run(c, 60000, 200000, quiet: true), 180000);
  });

  test('a knock does not start the two minutes again', () {
    final c = QuietAutoClose();
    expect(run(c, 0, 100000, quiet: true), isNull);
    expect(run(c, 100000, 100, quiet: false), isNull);
    expect(run(c, 100100, 100000, quiet: true), 120000);
  });

  test('knocks far apart never add up to music', () {
    final c = QuietAutoClose();
    for (var i = 0; i < 11; i++) {
      expect(run(c, i * 10000, 300, quiet: false), isNull);
      expect(run(c, i * 10000 + 300, 9700, quiet: true), isNull);
    }
    expect(run(c, 110000, 60000, quiet: true), isNotNull);
  });

  test('music that comes back starts the two minutes again', () {
    final c = QuietAutoClose();
    run(c, 0, 110000, quiet: true);
    expect(run(c, 110000, 3000, quiet: false), isNull);
    expect(run(c, 113000, 119000, quiet: true), isNull);
    expect(run(c, 232000, 10000, quiet: true), 233000);
  });

  test('sparse playing is music: half a second of sound every three', () {
    final c = QuietAutoClose();
    for (var t = 0; t < 600000; t += 3000) {
      expect(run(c, t, 500, quiet: false), isNull);
      expect(run(c, t + 500, 2500, quiet: true), isNull);
    }
  });

  test('never closes on a frame with sound', () {
    final c = QuietAutoClose();
    run(c, 0, 119980, quiet: true);
    expect(run(c, 119980, 400, quiet: false), isNull);
    expect(c.update(120400, quiet: true), isTrue);
  });

  test('a late frame does not count as sound', () {
    final c = QuietAutoClose();
    run(c, 0, 60000, quiet: true);
    expect(c.update(61500, quiet: false), isFalse);
    expect(run(c, 61520, 60000, quiet: true), 120000);
  });

  test('back from the background the two minutes start again', () {
    final c = QuietAutoClose();
    run(c, 0, 60000, quiet: true);
    expect(run(c, 240000, 600, quiet: false), isNull);
    expect(run(c, 240600, 119000, quiet: true), isNull);
    final still = QuietAutoClose();
    run(still, 0, 60000, quiet: true);
    expect(run(still, 240000, 130000, quiet: true), 360000);
  });
}

import 'package:crowd/audio/steady_pace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SteadyPace on() => SteadyPace()..applyRemoteConfig({'fe_steady_pace': 1});

  /// [secs] seconds at 50 Hz; returns the end time and logs the pace.
  double feed(SteadyPace p, double from, double secs, int Function(int) wanted,
      {double conf = 0.9, List<int>? log}) {
    var t = from;
    for (var i = 0; i < secs * 50; i++) {
      t += 20;
      final s = p.update(
          nowMs: t, wanted: wanted(i), bpm: 120, confidence: conf);
      log?.add(s);
    }
    return t;
  }

  int changes(List<int> log) {
    var n = 0;
    for (var i = 1; i < log.length; i++) {
      if (log[i] != log[i - 1]) n++;
    }
    return n;
  }

  test('off by default', () {
    final p = SteadyPace();
    feed(p, 0, 30, (_) => 1);
    expect(p.stride, 2);
  });

  test('a wish that lasts 4 s changes the pace, a short one does not', () {
    final p = on();
    final t = feed(p, 0, 3, (_) => 1);
    expect(p.stride, 2);
    feed(p, t, 2, (_) => 1);
    expect(p.stride, 1);
  });

  test('after a change the pace stays 8 bars (16 s at 120)', () {
    final p = on();
    var t = feed(p, 0, 5, (_) => 1);
    final log = <int>[];
    t = feed(p, t, 14, (_) => 2, log: log);
    expect(changes(log), 0);
    feed(p, t, 3, (_) => 2);
    expect(p.stride, 2);
  });

  test('a wish that flickers never changes the pace', () {
    final p = on();
    final log = <int>[];
    feed(p, 0, 60, (i) => (i ~/ 150).isEven ? 1 : 2, log: log);
    expect(changes(log), 0);
  });

  test('unsure tempo never speeds up, but does fall back after the hold', () {
    final p = on();
    feed(p, 0, 60, (_) => 1, conf: 0.4);
    expect(p.stride, 2);
    final t = feed(p, 60000, 5, (_) => 1);
    expect(p.stride, 1);
    feed(p, t, 20, (_) => 2, conf: 0.4);
    expect(p.stride, 2);
  });
}

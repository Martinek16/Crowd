import 'package:crowd/audio/gap_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  GapBridge on() => GapBridge()..applyRemoteConfig({'bml_bridge': 1});

  /// Kicks every [period] ms from [at] for [secs] seconds; returns the end.
  double play(GapBridge g, double at, double secs,
      {double period = 500,
      double bpm = 120,
      double? modelBpm,
      bool modelSure = false,
      List<double>? errors}) {
    var t = at;
    while (t < at + secs * 1000) {
      final since = (t - at) % period;
      g.onFrame(
          nowMs: t,
          bass: since < 60 ? 0.9 : 0.05,
          bpm: bpm,
          modelBpm: modelBpm,
          modelSure: modelSure);
      if (errors != null && since < 20 && g.active) {
        errors.add((g.phase - g.phase.roundToDouble()).abs());
      }
      t += 20;
    }
    return t;
  }

  double silence(GapBridge g, double at, double secs) {
    var t = at;
    while (t < at + secs * 1000) {
      g.onFrame(nowMs: t, bass: 0, bpm: 210);
      t += 20;
    }
    return t;
  }

  test('off by default', () {
    final g = GapBridge();
    var t = play(g, 0, 10);
    t = silence(g, t, 5);
    play(g, t, 1);
    expect(g.active, isFalse);
  });

  test('the first hit after a gap places the old tempo on the beat', () {
    final g = on();
    var t = play(g, 0, 10);
    t = silence(g, t, 5.13);
    final errors = <double>[];
    play(g, t, 3, bpm: 210, errors: errors);
    expect(g.active, isTrue);
    expect(g.anchors, 1);
    expect(g.bpm, 120);
    expect(errors.every((e) => e < 0.1), isTrue, reason: '$errors');
  });

  test('a model that stayed sure of the tempo is left alone', () {
    final g = on();
    var t = play(g, 0, 10);
    t = silence(g, t, 5);
    play(g, t, 3, modelBpm: 120, modelSure: true);
    expect(g.anchors, 0);
  });

  test('hands back once the model agrees', () {
    final g = on();
    var t = play(g, 0, 10);
    t = silence(g, t, 5);
    t = play(g, t, 1);
    expect(g.active, isTrue);
    play(g, t, 4, modelBpm: 120, modelSure: true);
    expect(g.active, isFalse);
  });

  test('a new song with another tempo takes the distance of its hits', () {
    final g = on();
    var t = play(g, 0, 10);
    t = silence(g, t, 5);
    play(g, t, 6, period: 432);
    expect(g.bpm, closeTo(139, 4));
  });

  test('a memory that was a double gives way to the model', () {
    final g = on();
    var t = play(g, 0, 10, period: 333, bpm: 180);
    t = silence(g, t, 5);
    play(g, t, 2, period: 667, modelBpm: 90, modelSure: true);
    expect(g.active, isFalse);
  });

  test('no bridge without a steady tempo before the gap', () {
    final g = on();
    var t = 0.0;
    for (final bpm in <double>[90, 120, 150, 100, 140, 95, 170, 110, 130, 85]) {
      t = play(g, t, 0.5, bpm: bpm);
    }
    t = silence(g, t, 5);
    play(g, t, 2);
    expect(g.active, isFalse);
  });
}

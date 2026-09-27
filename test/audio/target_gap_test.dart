// test/audio/target_gap_test.dart — sl_stride by target gap.
import 'package:crowd/audio/target_gap.dart';
import 'package:flutter_test/flutter_test.dart';

double beat(double bpm) => 60000 / bpm;

void main() {
  test('normal ~0.9 s: stride 2 at 128, 1 at 70; octave keeps the gap', () {
    final g = TargetGap();
    expect(g.strideFor(beat(128)), 2); // 938 ms
    expect(g.strideFor(beat(70)), 1); // 857 ms
    expect(
      g.strideFor(beat(87)) * beat(87),
      closeTo(g.strideFor(beat(174)) * beat(174), 1),
      reason: 'an octave flip must not change the visible rate',
    );
  });

  test('no beat → once a bar or two; loud with drums → every beat', () {
    final g = TargetGap();
    for (var i = 0; i < 40; i++) {
      g.onBar(intensity: 0.5, presence: 0.05);
    }
    expect(g.gapClass, GapClass.low);
    expect(g.strideFor(beat(128)), 4); // 1875 ms
    g.onBar(intensity: 0.8, presence: 0.9);
    expect(g.gapClass, GapClass.high, reason: 'up in one bar');
    expect(g.strideFor(beat(128)), 1); // 469 ms
  });

  test('never faster than 3 changes / s', () {
    final g = TargetGap()..onBar(intensity: 0.9, presence: 1);
    expect(g.strideFor(beat(200)) * beat(200), greaterThanOrEqualTo(333));
  });

  test('down is slow: 4 bars and 16 after the last up', () {
    final g = TargetGap();
    g.onBar(intensity: 0.8, presence: 0.9); // up to high
    var bars = 0;
    while (g.gapClass == GapClass.high && bars < 100) {
      g.onBar(intensity: 0.5, presence: 0.9);
      bars++;
    }
    expect(bars, greaterThanOrEqualTo(16));
  });

  test('a flapping presence: at most a couple of class changes a minute', () {
    final g = TargetGap();
    var last = g.gapClass;
    var changes = 0;
    // 128 BPM bars (1.875 s): 10 min, presence alternating every 3 bars.
    for (var i = 0; i < 320; i++) {
      g.onBar(intensity: 0.5, presence: (i ~/ 3).isEven ? 0.6 : 0.1);
      if (g.gapClass != last) {
        changes++;
        last = g.gapClass;
      }
    }
    expect(changes / 10, lessThanOrEqualTo(1.0));
  });
}

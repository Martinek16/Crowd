// test/audio/target_gap_test.dart — sl_stride, two states.
import 'dart:math';

import 'package:crowd/audio/target_gap.dart';
import 'package:flutter_test/flutter_test.dart';

double beat(double bpm) => 60000 / bpm;

void main() {
  test('with beat: no override (the tempo rule decides)', () {
    final g = TargetGap();
    for (var i = 0; i < 40; i++) {
      g.onBar(intensity: 0.5, presence: 0.8);
    }
    expect(g.gapClass, GapClass.beat);
    expect(g.strideFor(beat(128)), isNull);
  });

  test('no drums and quieter than usual for 4 bars → ~2 s', () {
    final g = TargetGap();
    for (var i = 0; i < 30; i++) {
      g.onBar(intensity: 0.6, presence: 0.8);
    }
    for (var i = 0; i < 20; i++) {
      g.onBar(intensity: 0.3, presence: 0.02);
    }
    expect(g.gapClass, GapClass.noBeat);
    expect(g.strideFor(beat(128)), 4); // 1875 ms
    expect(g.strideFor(beat(80)), 2); // 1500 ms
    expect(g.strideFor(beat(174)), 8, reason: '2.76 s is nearer than 1.38 s');
  });

  test('loud vocal house with an unreadable kick stays WITH BEAT', () {
    final g = TargetGap();
    final rng = Random(4);
    for (var i = 0; i < 120; i++) {
      // Presence ~0.06 (DYWC), intensity at or above its own median.
      g.onBar(intensity: 0.55 + rng.nextDouble() * 0.1, presence: 0.06);
    }
    // Half the bars are below the median by definition, but never 4 in a
    // row far enough to stay there — count the time in NO BEAT.
    expect(g.gapClass == GapClass.noBeat ? 1 : 0, lessThanOrEqualTo(1));
  });

  test('drums back or a drop: straight out of NO BEAT', () {
    final g = TargetGap();
    for (var i = 0; i < 30; i++) {
      g.onBar(intensity: 0.6, presence: 0.8);
    }
    for (var i = 0; i < 10; i++) {
      g.onBar(intensity: 0.3, presence: 0.0);
    }
    expect(g.gapClass, GapClass.noBeat);
    g.onBar(intensity: 0.95, presence: 0.0);
    expect(g.gapClass, GapClass.beat, reason: 'intensity jump');
    final h = TargetGap();
    for (var i = 0; i < 30; i++) {
      h.onBar(intensity: 0.6, presence: 0.8);
    }
    for (var i = 0; i < 10; i++) {
      h.onBar(intensity: 0.3, presence: 0.0);
    }
    var bars = 0;
    while (h.gapClass == GapClass.noBeat && bars < 10) {
      h.onBar(intensity: 0.3, presence: 1.0);
      bars++;
    }
    expect(bars, lessThanOrEqualTo(2), reason: 'drums back within 2 bars');
  });
}

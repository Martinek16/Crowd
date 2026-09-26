import 'dart:math';

import 'package:crowd/audio/antiphase_guard.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feeds [g] 10 ms frames at 120 BPM (500 ms beat) for [beats] beats. The
/// grid phase is the true phase + [gridOffset]; [energyAt] gives bands 0+1 as
/// a function of the TRUE phase. Returns the last corrected phase error vs
/// the truth (beats, wrapped).
double feed(
  AntiphaseGuard g, {
  required double gridOffset,
  required double Function(double truePhase, int beat) energyAt,
  int beats = 12,
  double? flywheelPhaseTrue,
}) {
  var last = 0.0;
  for (var t = 0.0; t < beats * 500; t += 10) {
    final tp = (t / 500) % 1.0;
    final grid = (tp + gridOffset) % 1.0;
    final fly = flywheelPhaseTrue == null
        ? null
        : (flywheelPhaseTrue + gridOffset) % 1.0;
    final out = g.onFrame(
      phase: grid,
      bpm: 120,
      energy: energyAt(tp, (t / 500).floor()),
      flywheelPhase: fly,
    );
    var e = (out - tp) % 1.0;
    if (e > 0.5) e -= 1;
    last = e;
  }
  return last;
}

/// A kick: sharp attack at the true beat, exponential decay.
double kick(double tp) => tp < 0.4 ? exp(-tp * 500 / 85) : 0.0;

/// Off-beat bass: attack at 0.5, weaker and slower than the kick.
double bass(double tp) {
  final d = tp - 0.5;
  return d >= 0 && d < 0.4 ? 0.6 * exp(-d * 500 / 55) : 0.0;
}

void main() {
  test('off: the phase passes through untouched', () {
    final g = AntiphaseGuard()..arm();
    expect(g.onFrame(phase: 0.3, bpm: 120, energy: 1), 0.3);
    expect(g.offset, 0);
  });

  test('a grid on the "and" of a kick track is flipped onto the kick', () {
    final g = AntiphaseGuard()
      ..enabled = true
      ..arm();
    final err = feed(g, gridOffset: 0.5, energyAt: (tp, _) => kick(tp));
    expect(g.offset, 0.5);
    expect(err.abs(), lessThan(0.02));
  });

  test('a grid already on the kick is kept', () {
    final g = AntiphaseGuard()
      ..enabled = true
      ..arm();
    feed(g, gridOffset: 0, energyAt: (tp, _) => kick(tp));
    expect(g.offset, 0);
  });

  test('house: kick on the beat, longer bass on the "and" — kept, not flipped',
      () {
    // The level of the 200 ms bass beats the kick; its onset does not. A
    // level test flipped exactly this grid (golden t4).
    final g = AntiphaseGuard()
      ..enabled = true
      ..arm();
    feed(g, gridOffset: 0, energyAt: (tp, _) => kick(tp) + bass(tp));
    expect(g.offset, 0);
  });

  test('random onsets (speech) never flip', () {
    final r = Random(3);
    var flips = 0;
    for (var trial = 0; trial < 40; trial++) {
      final bursts = <int, double>{};
      final g = AntiphaseGuard()
        ..enabled = true
        ..arm();
      feed(g, gridOffset: 0, energyAt: (tp, beat) {
        final at = bursts.putIfAbsent(beat, () => r.nextDouble());
        final d = tp - at;
        return d >= 0 && d < 0.2 ? exp(-d * 500 / 40) * r.nextDouble() : 0.0;
      });
      if (g.offset != 0) flips++;
    }
    expect(flips, lessThanOrEqualTo(2));
  });

  test('undecided lean to the "and": the coasted flywheel breaks the tie', () {
    // Equal-strength trains on both halves: no ratio verdict.
    double both(double tp, int _) => kick(tp) + kick((tp + 0.5) % 1.0) * 1.1;
    final withFly = AntiphaseGuard()
      ..enabled = true
      ..arm();
    feed(withFly,
        gridOffset: 0.5, energyAt: both, flywheelPhaseTrue: 0.0);
    expect(withFly.offset, 0.5, reason: 'flywheel says the beat is at 0');
    final noFly = AntiphaseGuard()
      ..enabled = true
      ..arm();
    feed(noFly, gridOffset: 0.5, energyAt: both);
    expect(noFly.offset, 0, reason: 'no flywheel: keep the grid');
  });

  test('decides once per arm, reset clears the offset', () {
    final g = AntiphaseGuard()
      ..enabled = true
      ..arm();
    feed(g, gridOffset: 0.5, energyAt: (tp, _) => kick(tp));
    expect(g.armed, isFalse);
    expect(g.offset, 0.5);
    g.reset();
    expect(g.offset, 0);
  });

  group('bc_antiphase_rolling', () {
    test('locked on the "and" with nothing to re-arm: flips after 16 beats',
        () {
      final g = AntiphaseGuard()
        ..enabled = true
        ..rolling = true;
      // Never armed — a hard cut that keeps the lock.
      feed(g, gridOffset: 0.5, energyAt: (tp, _) => kick(tp), beats: 10);
      expect(g.offset, 0, reason: 'one window is not enough');
      final err = feed(g, gridOffset: 0.5, energyAt: (tp, _) => kick(tp),
          beats: 12);
      expect(g.offset, 0.5);
      expect(g.lastWasRolling, isTrue);
      expect(g.lastVotes, greaterThanOrEqualTo(6));
      expect(err.abs(), lessThan(0.02));
    });

    test('off: never flips without an arm', () {
      final g = AntiphaseGuard()..enabled = true;
      feed(g, gridOffset: 0.5, energyAt: (tp, _) => kick(tp), beats: 40);
      expect(g.offset, 0);
    });

    test('house (kick + off-beat bass) on the beat: never flips', () {
      final g = AntiphaseGuard()
        ..enabled = true
        ..rolling = true;
      feed(g, gridOffset: 0, energyAt: (tp, _) => kick(tp) + bass(tp),
          beats: 80);
      expect(g.flips, 0);
    });

    test('speech-like random onsets over 80 beats: no flip', () {
      final r = Random(11);
      final bursts = <int, double>{};
      final g = AntiphaseGuard()
        ..enabled = true
        ..rolling = true;
      feed(g, gridOffset: 0, beats: 80, energyAt: (tp, beat) {
        final at = bursts.putIfAbsent(beat, () => r.nextDouble());
        final d = tp - at;
        return d >= 0 && d < 0.2 ? exp(-d * 500 / 40) * r.nextDouble() : 0.0;
      });
      expect(g.flips, 0);
    });
  });

  test('config is clamped', () {
    final g = AntiphaseGuard()
      ..applyRemoteConfig({
        'bc_antiphase': 1,
        'bc_antiphase_ratio': 9,
        'bc_antiphase_rolling': 1,
      });
    expect(g.enabled, isTrue);
    expect(g.rolling, isTrue);
    expect(g.ratio, 3.0);
    g.applyRemoteConfig({'bc_antiphase_ratio': 0});
    expect(g.ratio, 1.05);
  });
}

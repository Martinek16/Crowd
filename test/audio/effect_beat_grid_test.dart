// issue-117: EffectBeatGrid — one steady beat for Pulse / Flash.
import 'dart:math';

import 'package:crowd/audio/effect_beat_grid.dart';
import 'package:flutter_test/flutter_test.dart';

/// Coefficient of variation of the gaps between [ts].
double _cv(List<double> ts) {
  final g = [for (var i = 1; i < ts.length; i++) ts[i] - ts[i - 1]];
  final m = g.reduce((a, b) => a + b) / g.length;
  final v = g.map((x) => (x - m) * (x - m)).reduce((a, b) => a + b) / g.length;
  return sqrt(v) / m;
}

/// Drive [grid] at 60 fps for [ms] from [startMs]. [phaseAt] is the grid
/// phase the analyzer publishes, [tickAt] whether this frame carries a heard
/// beat tick. Returns the beat instants.
List<double> _run(
  EffectBeatGrid grid, {
  required double startMs,
  required double ms,
  required double bpm,
  required double Function(double t) phaseAt,
  bool Function(double t, double prevT)? tickAt,
  bool Function(double t)? trustedAt,
  int Function(double t)? beatInBarAt,
}) {
  final out = <double>[];
  var prev = startMs - 16.7;
  for (var t = startMs; t < startMs + ms; t += 1000 / 60) {
    if (grid.onFrame(
      nowMs: t,
      trusted: trustedAt?.call(t) ?? true,
      phase: phaseAt(t),
      bpm: bpm,
      bpmConfidence: 0.85,
      leadMs: 0,
      beatInBar: beatInBarAt?.call(t) ?? -1,
      beatsPerBar: 4,
      tick: tickAt?.call(t, prev) ?? false,
    )) {
      out.add(t);
    }
    prev = t;
  }
  return out;
}

EffectBeatGrid _on() =>
    EffectBeatGrid()..applyRemoteConfig(const {'egb_enabled': 1});

void main() {
  test('off by default: no beats, no state', () {
    final g = EffectBeatGrid();
    expect(g.enabled, isFalse);
    final beats = _run(
      g,
      startMs: 0,
      ms: 5000,
      bpm: 120,
      phaseAt: (t) => (t / 500) % 1.0,
    );
    expect(beats, isEmpty);
    expect(g.pos, -1);
  });

  test('flag below 0.5 stays off; a non-number is ignored', () {
    final g = EffectBeatGrid()..applyRemoteConfig(const {'egb_enabled': 0.4});
    expect(g.enabled, isFalse);
    g.applyRemoteConfig(const {'egb_enabled': 'yes'});
    expect(g.enabled, isFalse);
    g.applyRemoteConfig(const {'egb_enabled': 1});
    expect(g.enabled, isTrue);
  });

  test('clean grid: one beat per period, even', () {
    final g = _on();
    final beats = _run(
      g,
      startMs: 0,
      ms: 20000,
      bpm: 120,
      phaseAt: (t) => (t / 500) % 1.0,
    );
    expect(beats.length, inInclusiveRange(38, 41));
    expect(_cv(beats.skip(4).toList()), lessThan(0.05));
  });

  test('a grid that re-phases ±0.3 beat every beat still gives even beats', () {
    // golden b1_128 style wobble: the published phase jumps back and forth.
    final g = _on();
    final rnd = Random(7);
    final jitter = <int, double>{};
    final beats = _run(
      g,
      startMs: 0,
      ms: 30000,
      bpm: 120,
      phaseAt: (t) {
        final k = (t / 500).floor();
        final j = jitter.putIfAbsent(k, () => (rnd.nextDouble() - 0.5) * 0.6);
        return ((t / 500) + j) % 1.0;
      },
    );
    final raw = <double>[];
    var prevQ = -1.0;
    for (var t = 0.0; t < 30000; t += 1000 / 60) {
      final k = (t / 500).floor();
      final q = ((t / 500) + jitter[k]!) % 1.0;
      if (prevQ > 0.75 && q < 0.25) raw.add(t);
      prevQ = q;
    }
    expect(_cv(raw), greaterThan(0.2), reason: 'the input is uneven');
    expect(_cv(beats.skip(8).toList()), lessThan(0.1));
  });

  test('ticks from a PLL at 2/3 tempo: beats stay at the published tempo', () {
    // 3d92231d at 30 s: native PLL at 80 BPM while 120 is published. Its
    // ticks land on real onsets, but only on every 1.5th beat.
    final g = _on();
    final beats = _run(
      g,
      startMs: 0,
      ms: 30000,
      bpm: 120,
      phaseAt: (t) => (t / 750) % 1.0,
      tickAt: (t, p) => (t / 750).floor() != (p / 750).floor(),
      // srcConsistency off (live default): nothing to say it is wrong.
    );
    final tail = beats.skip(8).toList();
    final gaps = [for (var i = 1; i < tail.length; i++) tail[i] - tail[i - 1]];
    final mean = gaps.reduce((a, b) => a + b) / gaps.length;
    expect(mean, closeTo(500, 25));
    expect(_cv(tail), lessThan(0.15));
  });

  test('beats sit on the heard ticks, not on a PLL phase a quarter off', () {
    // Published phase is 0.25 beat late; ticks are on the true beat.
    final g = _on();
    final beats = _run(
      g,
      startMs: 0,
      ms: 20000,
      bpm: 120,
      phaseAt: (t) => ((t / 500) - 0.25) % 1.0,
      tickAt: (t, p) => (t / 500).floor() != (p / 500).floor(),
    );
    final tail = beats.skip(10);
    for (final b in tail) {
      final off = b % 500;
      final d = min(off, 500 - off);
      expect(d, lessThan(60), reason: 'beat at $b');
    }
  });

  test('an untrusted stretch: no beats, and no catch-up burst after it', () {
    final g = _on();
    final beats = _run(
      g,
      startMs: 0,
      ms: 20000,
      bpm: 120,
      phaseAt: (t) => (t / 500) % 1.0,
      trustedAt: (t) => t < 8000 || t > 11000,
    );
    expect(beats.where((b) => b > 8000 && b < 11000), isEmpty);
    final after = beats.where((b) => b > 11000).toList();
    for (var i = 1; i < after.length; i++) {
      expect(after[i] - after[i - 1], greaterThan(400));
    }
  });

  test('pos anchors on the first downbeat and is never realigned', () {
    final g = _on();
    final seen = <int>[];
    final anchored = <bool>[];
    var flip = false;
    for (var t = 0.0; t < 20000; t += 1000 / 60) {
      final beat = (t / 500).floor();
      // After 10 s the bar position is reported one beat shifted.
      if (t > 10000) flip = true;
      final bib = (beat + (flip ? 1 : 0)) % 4;
      if (g.onFrame(
        nowMs: t,
        trusted: true,
        phase: (t / 500) % 1.0,
        bpm: 120,
        bpmConfidence: 0.85,
        leadMs: 0,
        beatInBar: bib,
        beatsPerBar: 4,
      )) {
        seen.add(g.pos);
        anchored.add(g.anchored);
      }
    }
    // Once anchored the count only ever steps by one.
    final anchoredFrom = anchored.indexOf(true);
    expect(seen[anchoredFrom], 0);
    expect(anchoredFrom, greaterThanOrEqualTo(0));
    for (var i = anchoredFrom + 1; i < seen.length; i++) {
      expect(seen[i], seen[i - 1] + 1);
    }
  });

  test('reset clears evidence; toggling the flag resets', () {
    final g = _on();
    _run(g, startMs: 0, ms: 5000, bpm: 120, phaseAt: (t) => (t / 500) % 1.0);
    expect(g.bpm, greaterThan(0));
    g.applyRemoteConfig(const {'egb_enabled': 0});
    expect(g.bpm, 0);
    expect(g.pos, -1);
    g.applyRemoteConfig(const {'egb_enabled': 1});
    // No spurious beat on the first frame after a reset.
    expect(
      g.onFrame(
        nowMs: 6000,
        trusted: true,
        phase: 0.5,
        bpm: 120,
        bpmConfidence: 0.85,
        leadMs: 0,
        beatInBar: -1,
        beatsPerBar: 4,
      ),
      isFalse,
    );
  });

  test('time going backwards is ignored, not a beat', () {
    final g = _on();
    _run(g, startMs: 0, ms: 3000, bpm: 120, phaseAt: (t) => (t / 500) % 1.0);
    expect(
      g.onFrame(
        nowMs: 100,
        trusted: true,
        phase: 0.99,
        bpm: 120,
        bpmConfidence: 0.85,
        leadMs: 0,
        beatInBar: -1,
        beatsPerBar: 4,
      ),
      isFalse,
    );
  });

  test('ticks from a PLL at 2x tempo still steer the phase onto the beat', () {
    // Published phase a quarter late; ticks every half beat, on the beat
    // and on the "and". The beats must land on a tick, at the published tempo.
    final g = _on();
    final beats = _run(
      g,
      startMs: 0,
      ms: 20000,
      bpm: 120,
      phaseAt: (t) => ((t / 500) - 0.25) % 1.0,
      tickAt: (t, p) => (t / 250).floor() != (p / 250).floor(),
    );
    final tail = beats.skip(10).toList();
    expect(_cv(tail), lessThan(0.1));
    for (final b in tail) {
      final off = b % 250;
      expect(min(off, 250 - off), lessThan(60), reason: 'beat at $b');
    }
  });

  test('a clock that jumps back > 1 s restarts instead of freezing', () {
    final g = _on();
    _run(
      g,
      startMs: 50000,
      ms: 5000,
      bpm: 120,
      phaseAt: (t) => (t / 500) % 1.0,
    );
    final after = _run(
      g,
      startMs: 1000,
      ms: 10000,
      bpm: 120,
      phaseAt: (t) => (t / 500) % 1.0,
    );
    expect(after.length, greaterThan(15));
  });

  test(
    'after an untrusted gap the bar is re-anchored on the true downbeat',
    () {
      final g = _on();
      final downAt = <double>[];
      for (var t = 0.0; t < 30000; t += 1000 / 60) {
        final trusted = t < 10000 || t > 13100;
        if (g.onFrame(
              nowMs: t,
              trusted: trusted,
              phase: (t / 500) % 1.0,
              bpm: 120,
              bpmConfidence: 0.85,
              leadMs: 0,
              beatInBar: (t ~/ 500) % 4,
              beatsPerBar: 4,
            ) &&
            g.onDownbeat) {
          downAt.add(t);
        }
      }
      // Every downbeat after the gap sits at the start of a true bar (2 s).
      for (final t in downAt.where((t) => t > 16000)) {
        final off = t % 2000;
        expect(min(off, 2000 - off), lessThan(100), reason: 'downbeat at $t');
      }
    },
  );

  test('3/4: a downbeat every 3rd beat', () {
    final g = _on();
    final down = <int>[];
    var n = 0;
    for (var t = 0.0; t < 20000; t += 1000 / 60) {
      if (g.onFrame(
        nowMs: t,
        trusted: true,
        phase: (t / 500) % 1.0,
        bpm: 120,
        bpmConfidence: 0.85,
        leadMs: 0,
        beatInBar: (t ~/ 500) % 3,
        beatsPerBar: 3,
      )) {
        if (g.onDownbeat) down.add(n);
        n++;
      }
    }
    expect(down.length, greaterThan(5));
    for (var i = 1; i < down.length; i++) {
      expect(down[i] - down[i - 1], 3);
    }
  });
}

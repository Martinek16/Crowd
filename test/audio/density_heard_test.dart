import 'dart:math';

import 'package:crowd/audio/density_heard.dart';
import 'package:flutter_test/flutter_test.dart';

DensityHeard on() => DensityHeard()..applyRemoteConfig({'bl_dh_rate': 1});

/// Feeds 20 ms frames of [osfAt] for [seconds] (continuing from [fromMs]).
/// Returns every measurement: (time, shadow level).
List<(double, DhLevel?)> feed(
  DensityHeard d,
  double seconds,
  double Function(double t) osfAt, {
  double fromMs = 0,
  double frameMs = 20,
}) {
  final out = <(double, DhLevel?)>[];
  for (var t = fromMs; t < fromMs + seconds * 1000; t += frameMs) {
    if (d.onFrame(nowMs: t, osf: osfAt(t))) out.add((t, d.shadowLevel));
  }
  return out;
}

/// A kick every [beatMs]: the OSF spikes and decays over ~60 ms.
double Function(double t) kick(double beatMs, {double gain = 1.0}) =>
    (t) {
      final since = t % beatMs;
      return since < 60 ? gain * (1 - since / 60) : 0.0;
    };

/// Onsets at random times (Poisson, [perSec]) — speech, a crowd, noise.
double Function(double t) randomOnsets(double perSec, int seed) {
  final r = Random(seed);
  final hits = <double>[];
  var t = 0.0;
  while (t < 400000) {
    t += -log(1 - r.nextDouble()) / perSec * 1000;
    hits.add(t);
  }
  return (t) {
    var v = 0.0;
    for (final h in hits) {
      if (h > t) break;
      final since = t - h;
      if (since < 80) v = max(v, 1 - since / 80);
    }
    return v;
  };
}

int changes(List<(double, DhLevel?)> m) {
  var n = 0;
  for (var i = 1; i < m.length; i++) {
    if (m[i].$2 != m[i - 1].$2) n++;
  }
  return n;
}

void main() {
  test('off: the level is measured, never handed out', () {
    final d = DensityHeard();
    final m = feed(d, 12, kick(500));
    expect(m, isNotEmpty);
    expect(d.level, isNull);
    expect(d.strideFor(), isNull);
    expect(d.shadowLevel, DhLevel.tempo);
  });

  test('a steady kick stays at the tempo rate for minutes', () {
    final d = on();
    final m = feed(d, 180, kick(500));
    expect(m.every((x) => x.$2 == DhLevel.tempo), isTrue);
    expect(d.strideFor(), isNull, reason: 'null = the tempo rule');
  });

  test('random onsets: mostly a bar or two, never a hold, few changes', () {
    for (final seed in [1, 2, 3, 4, 5]) {
      final d = on();
      final m = feed(d, 240, randomOnsets(4, seed));
      final late = m.where((x) => x.$1 > 30000).toList();
      final slow = late.where((x) => x.$2 != DhLevel.tempo).length / late.length;
      // c8 crosses `lo` by chance on Poisson onsets (8 s window, p90 0.22):
      // a stretch of 4 s brings the tempo rate back for one hold. Calibrated
      // on phone no_pulse: tempo 35 % of the time (work/issue-18.md).
      expect(slow, greaterThanOrEqualTo(0.8), reason: 'seed $seed: slow $slow');
      expect(changes(late), lessThanOrEqualTo(210000 ~/ d.holdMs * 2 + 1),
          reason: 'seed $seed');
    }
  });

  test('a slower level waits the hold: alternating 3 s pulse / 3 s noise', () {
    final d = on();
    final noise = randomOnsets(4, 7);
    final k = kick(500);
    final m = feed(d, 240, (t) => (t ~/ 3000).isEven ? k(t) : noise(t));
    final perHold = changes(m) / (240000 / d.holdMs);
    expect(perHold, lessThanOrEqualTo(2.0),
        reason: '${changes(m)} level changes in 240 s');
  });

  test('a calm start slows down once the release runs out, not a hold later',
      () {
    final d = on();
    final m = feed(d, 30, (_) => 0.0);
    final slowAt = m.firstWhere((x) => x.$2 != DhLevel.tempo,
        orElse: () => (1e12, null)).$1;
    // 8 s to fill the window + 8 s release (+ one 0.5 s hop).
    expect(slowAt, lessThanOrEqualTo(17000), reason: 'slow from $slowAt ms');
  });

  // Cold start (work/issue-21.md): the first full window used to count as
  // strong, so every calm clip swapped at the tempo rate for 8 + 8 s.
  test('cold start: the first full window is judged, not assumed strong', () {
    for (final seed in [1, 2, 3]) {
      for (final rel in [8000.0, 30000.0]) {
        for (final t0 in [0.0, 1.7e12]) {
          final d = on()..applyRemoteConfig({'bl_dh_release_ms': rel});
          final m = feed(d, 9, randomOnsets(4, seed), fromMs: t0);
          expect(m.first.$2, isNot(DhLevel.tempo),
              reason: 'seed $seed release $rel t0 $t0: first answer '
                  '${m.first.$2} (c8 ${d.c8})');
          expect(d.strideFor(), 4, reason: 'every bar from the first window');
        }
      }
    }
    final silent = on();
    final s = feed(silent, 9, (_) => 0.0);
    expect(s.first.$2, DhLevel.twoBars);
  });

  test('cold start: a kick from the start is at the tempo rate at once', () {
    for (final beat in [400.0, 500.0, 750.0]) {
      final d = on();
      final m = feed(d, 30, kick(beat));
      expect(m.every((x) => x.$2 == DhLevel.tempo), isTrue,
          reason: 'beat $beat ms: ${m.map((x) => x.$2).toSet()}');
    }
  });

  test('a middling pulse (half-strength kicks under noise) is every 2nd beat',
      () {
    final d = on();
    final k = kick(500, gain: 0.5);
    final noise = randomOnsets(6, 9);
    final m = feed(d, 120, (t) => k(t) + noise(t));
    expect(d.c8, inInclusiveRange(d.lo2, d.hi),
        reason: 'the fixture must sit between the levels: c8 ${d.c8}');
    final late = m.where((x) => x.$1 > 60000).map((x) => x.$2).toList();
    final half = late.where((l) => l == DhLevel.half).length / late.length;
    final tempo = late.where((l) => l == DhLevel.tempo).length / late.length;
    // The fixture wanders around lo; what matters: mostly not the tempo rate
    // and the in-between level is used.
    expect(half, greaterThanOrEqualTo(0.3), reason: 'half share $half');
    expect(tempo, lessThan(0.5), reason: 'tempo share $tempo');
    expect(d.strideFor(), anyOf(2, 4));
  });

  test('the beat comes back: tempo rate again within 8 s', () {
    final d = on();
    feed(d, 90, (_) => 0.0); // nothing heard
    expect(d.level, isNot(DhLevel.tempo));
    final back = feed(d, 20, kick(500), fromMs: 90000);
    final at = back.firstWhere((x) => x.$2 == DhLevel.tempo,
        orElse: () => (1e12, null)).$1;
    // Both short windows light at once: up after upMs (4 s) + ~2 s of fill,
    // not after the 8 s window catches up.
    expect(at - 90000, lessThanOrEqualTo(6500),
        reason: 'back at the tempo rate after ${(at - 90000) / 1000} s');
  });

  test('strideFor: half 2, bar and two bars 4 (the cap is BarCadence\'s)', () {
    final d = on();
    var t = 0.0;
    while (d.level == null || d.level == DhLevel.tempo) {
      feed(d, 1, randomOnsets(4, 5), fromMs: t);
      t += 1000;
      expect(t, lessThan(300000));
    }
    for (final bpm in [50.0, 60.0, 85.0, 100.0, 128.0, 175.0]) {
      final s = d.strideFor()!;
      expect([2, 4], contains(s), reason: 'SPEC R1: $s at $bpm BPM');
    }
    final two = on();
    for (var u = 0.0; two.level != DhLevel.twoBars; u += 1000) {
      feed(two, 1, (_) => 0.0, fromMs: u); // nothing heard: clarity 0
      expect(u, lessThan(300000));
    }
    expect(two.strideFor(), 4, reason: 'two bars is a telemetry level');
  });

  test('a stall (frames stop, then resume): a slower level, never a hold', () {
    final d = on();
    feed(d, 30, kick(500));
    final after = feed(d, 30, kick(500), fromMs: 40000); // 10 s gap
    for (final (_, l) in after) {
      expect(l, isNotNull);
    }
    expect([null, 2, 4], contains(d.strideFor()));
  });

  test('one 0.5 s spike does not bring a faster level back', () {
    final d = on();
    final noise = randomOnsets(4, 11);
    feed(d, 60, noise);
    final before = d.level;
    expect(before, isNot(DhLevel.tempo));
    // A regular 2.5 s burst inside the noise: long enough to light the short
    // windows, shorter than upMs.
    final burst = kick(250);
    var crossed = false;
    final m = <(double, DhLevel?)>[];
    for (var t = 60000.0; t < 90000; t += 20) {
      final osf = noise(t) + (t >= 60000 && t < 62500 ? burst(t) : 0.0);
      if (d.onFrame(nowMs: t, osf: osf)) {
        m.add((t, d.shadowLevel));
        if (d.c2 >= d.evC2 || d.c3 >= d.evC3 || d.c8 >= d.evC8) crossed = true;
      }
    }
    expect(crossed, isTrue, reason: 'the burst must reach the evidence once');
    // Slower is allowed (the noise decides), faster is not.
    for (final (t, l) in m) {
      expect(l!.index, greaterThanOrEqualTo(before!.index),
          reason: 'a 1 s burst brought $l back at $t ms');
    }
  });

  test('reset clears the level and the evidence', () {
    final d = on();
    feed(d, 60, randomOnsets(4, 1));
    d.reset();
    expect(d.level, isNull);
    expect(d.clarity, 0);
    expect(d.takeChanged(), isFalse);
  });

  test('config: clamped, typed, NULL keeps the default', () {
    final d = DensityHeard()
      ..applyRemoteConfig({
        'bl_dh_rate': null,
        'bl_dh_rate_hold_ms': 1,
        'bl_dh_rate_cap_ms': 9999,
        'bl_dh_rate_lo': 'x',
        'bl_dh_rate_lo2': 0.9,
      });
    expect(d.rateEnabled, isFalse);
    expect(d.holdMs, 4000);
    expect(d.capMs, 4400);
    expect(d.lo, 0.30);
    expect(d.lo2, 0.8, reason: 'stored clamped; used as min(lo2, lo)');
    d.applyRemoteConfig({'bl_dh_rate': 0.4});
    expect(d.rateEnabled, isFalse);
    d.applyRemoteConfig({'bl_dh_rate': 0.5});
    expect(d.rateEnabled, isTrue);
  });
}

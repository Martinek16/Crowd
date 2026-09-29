import 'dart:math';

import 'package:crowd/audio/density_heard.dart';
import 'package:flutter_test/flutter_test.dart';

DensityHeard on() => DensityHeard()..applyRemoteConfig({'bl_density_heard': 1});

/// Feeds 20 ms frames of [osfAt] for [seconds] (continuing from [fromMs]).
/// Returns every measurement: (time, clarity, stride).
List<(double, double, int?)> feed(
  DensityHeard d,
  double seconds,
  double Function(double t) osfAt, {
  double fromMs = 0,
  double frameMs = 20,
}) {
  final out = <(double, double, int?)>[];
  for (var t = fromMs; t < fromMs + seconds * 1000; t += frameMs) {
    if (d.onFrame(nowMs: t, osf: osfAt(t))) {
      out.add((t, d.clarity, d.stride));
    }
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
  while (t < 120000) {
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

void main() {
  test('off: the clarity is measured, the stride is not handed out', () {
    final d = DensityHeard();
    final m = feed(d, 12, kick(500));
    expect(m, isNotEmpty);
    expect(d.stride, isNull);
    expect(d.shadowStride, 1);
    expect(d.holds, isFalse);
  });

  test('nothing is decided before a full window', () {
    final d = on();
    final m = feed(d, 7.9, kick(500));
    expect(m, isEmpty);
    expect(d.stride, isNull, reason: 'the tempo rule owns the first 8 s');
  });

  test('a steady kick at 120 BPM: every beat', () {
    final d = on();
    final m = feed(d, 20, kick(500));
    expect(m.first.$2, greaterThan(0.8));
    expect(m.every((x) => x.$3 == 1), isTrue);
    expect(d.bestLagMs, closeTo(500, 20));
  });

  test('tempo-free: 75 and 170 BPM kicks are every beat too', () {
    for (final bpm in [75.0, 170.0]) {
      final d = on();
      feed(d, 20, kick(60000 / bpm));
      expect(d.stride, 1, reason: '$bpm BPM');
      expect(d.clarity, greaterThan(0.6), reason: '$bpm BPM');
    }
  });

  test('four-on-the-floor with an off-beat hat is still every beat', () {
    final d = on();
    feed(d, 20, (t) => max(kick(500)(t), kick(500, gain: 0.6)(t + 250)));
    expect(d.stride, 1);
  });

  test('random onsets never swap on every beat or every 2nd; mostly hold',
      () {
    // Sharp Poisson spikes are the worst case for a best-of-71-lags peak:
    // they reach 0.2–0.3 (every bar) where recorded speech and pink noise
    // stay under 0.20.
    for (final seed in [1, 2, 3, 4, 5]) {
      final d = on();
      final m = feed(d, 30, randomOnsets(3, seed));
      final held = m.where((x) => x.$3 == 0).length / m.length;
      expect(held, greaterThan(0.6), reason: 'seed $seed');
      expect(m.where((x) => x.$3 == 1 || x.$3 == 2), isEmpty,
          reason: 'seed $seed: ${m.map((x) => x.$2.toStringAsFixed(2)).toSet()}');
    }
  });

  test('silence: clarity 0, hold', () {
    final d = on();
    feed(d, 12, (_) => 0.0);
    expect(d.clarity, 0);
    expect(d.stride, 0);
    expect(d.holds, isTrue);
  });

  test('drums stop: every beat walks down to hold, never back up', () {
    final d = on();
    final noise = randomOnsets(3, 7);
    feed(d, 20, kick(500));
    expect(d.stride, 1);
    final m = feed(d, 30, noise, fromMs: 20000);
    final strides = [1, ...m.map((x) => x.$3!)];
    var ups = 0;
    const order = {0: 0, 4: 1, 2: 2, 1: 3};
    for (var i = 1; i < strides.length; i++) {
      if (order[strides[i]]! > order[strides[i - 1]]!) ups++;
    }
    expect(ups, 0, reason: 'hysteresis: no flicker on the way down');
    expect(strides.last, 0);
  });

  test('drums return: every beat within one window', () {
    final d = on();
    feed(d, 20, randomOnsets(3, 9));
    expect(d.stride, 0);
    final m = feed(d, 12, kick(500), fromMs: 20000);
    final back = m.firstWhere((x) => x.$3 == 1);
    expect(back.$1 - 20000, lessThanOrEqualTo(8000));
  });

  test('a weak pulse under noise sits between hold and every beat', () {
    final d = on();
    final noise = randomOnsets(4, 11);
    final m = feed(d, 30, (t) => max(kick(500, gain: 0.7)(t), noise(t) * 0.8));
    final mid = m.where((x) => x.$3 == 2 || x.$3 == 4).length;
    expect(mid / m.length, greaterThan(0.5),
        reason: 'clarity ${m.map((x) => x.$2.toStringAsFixed(2)).toSet()}');
  });

  test('frame gaps are silence, not a ramp; a long stall does not crash', () {
    final d = on();
    feed(d, 10, kick(500));
    expect(d.stride, 1);
    // The rms gate drops frames: 10 s without one, then quiet frames.
    d.onFrame(nowMs: 20000, osf: 0.9);
    feed(d, 1, (_) => 0.0, fromMs: 20020);
    expect(d.clarity, lessThan(0.05), reason: 'the window is the gap');
    expect(d.stride, 0);
    // A kick after the gap is heard as soon as it repeats: the zeros carry
    // no energy, so 3 s of kick in an 8 s window is already a clear pulse.
    feed(d, 3, kick(500), fromMs: 21020);
    expect(d.stride, 1);
    d.onFrame(nowMs: 60000, osf: 0);
    feed(d, 10, kick(500), fromMs: 60020);
    expect(d.stride, 1);
  });

  test('irregular frame intervals (10–23 ms) measure the same pulse', () {
    final d = on();
    final r = Random(5);
    var t = 0.0;
    while (t < 20000) {
      d.onFrame(nowMs: t, osf: kick(500)(t));
      t += 10 + r.nextDouble() * 13;
    }
    expect(d.stride, 1);
    expect(d.bestLagMs, closeTo(500, 20));
  });

  test('non-finite OSF is read as 0', () {
    final d = on();
    feed(d, 12, (_) => double.nan);
    expect(d.clarity, 0);
  });

  test('remote config is clamped; beat never under hold; window change resets',
      () {
    final d = DensityHeard()
      ..applyRemoteConfig({
        'bl_density_heard': 1,
        'bl_dh_hold': 5,
        'bl_dh_beat': 0.1,
        'bl_dh_hyst': 1,
        'bl_dh_window_ms': 100,
      });
    expect(d.enabled, isTrue);
    expect(d.holdBelow, 0.8);
    expect(d.beatAbove, 0.8);
    expect(d.hyst, 0.15);
    expect(d.windowMs, 4000);
    feed(d, 5, kick(500));
    expect(d.stride, isNotNull, reason: 'a 4 s window is full after 5 s');
    d.applyRemoteConfig({'bl_dh_window_ms': 12000});
    expect(d.stride, isNull, reason: 'a new window starts empty');
    d.applyRemoteConfig({'bl_density_heard': 0});
    expect(d.enabled, isFalse);
  });
}

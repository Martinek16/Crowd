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
  double presence = 0,
}) {
  final out = <(double, double, int?)>[];
  for (var t = fromMs; t < fromMs + seconds * 1000; t += frameMs) {
    if (d.onFrame(nowMs: t, osf: osfAt(t), presence: presence)) {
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
  test('off: the answer is measured, not handed out', () {
    final d = DensityHeard();
    final m = feed(d, 12, kick(500));
    expect(m, isNotEmpty);
    expect(d.stride, isNull);
    expect(d.shadowStride, 1);
    expect(d.holds, isFalse);
  });

  test('nothing is decided before a full 8 s window', () {
    final d = on();
    expect(feed(d, 7.9, kick(500)), isEmpty);
    expect(d.stride, isNull, reason: 'the tempo rule owns the first 8 s');
  });

  test('a steady kick at 120 BPM: every beat, all three windows clear', () {
    final d = on();
    final m = feed(d, 20, kick(500));
    expect(m.every((x) => x.$3 == 1), isTrue);
    expect(d.c8, greaterThan(0.8));
    expect(d.c3, greaterThan(0.6));
    expect(d.c2, greaterThan(0.5));
    expect(d.bestLagMs, closeTo(500, 20));
  });

  test('tempo-free: 75 and 170 BPM kicks are every beat too', () {
    for (final bpm in [75.0, 170.0]) {
      final d = on();
      feed(d, 20, kick(60000 / bpm));
      expect(d.stride, 1, reason: '$bpm BPM');
    }
  });

  test('four-on-the-floor with an off-beat hat is every beat', () {
    final d = on();
    feed(d, 20, (t) => max(kick(500)(t), kick(500, gain: 0.6)(t + 250)));
    expect(d.stride, 1);
  });

  test('silence: every beat for the release, then hold', () {
    final d = on();
    final m = feed(d, 20, (_) => 0.0);
    expect(d.c8, 0);
    expect(m.first.$3, 1, reason: 'the first window starts on every beat');
    expect(m.where((x) => x.$1 >= 8000 + d.releaseMs).every((x) => x.$3 == 0),
        isTrue);
    expect(d.holds, isTrue);
  });

  test('no pulse but BeatPresence says a beat: every bar, never hold', () {
    final d = on();
    feed(d, 20, (_) => 0.0, presence: 0.3);
    expect(d.stride, 4);
  });

  test('random sharp onsets: the known ceiling — never stuck on every beat',
      () {
    // Sharp Poisson spikes are the worst case for a best-of-71-lags peak: a
    // window reads "pulse" in 3–7 % of the steps (recorded speech and pink
    // noise: 0–1.4 %), and each buys [releaseMs] of every beat. Requiring two
    // steps in a row cut that here but cost the recorded drums more (Highway
    // 0.62 -> 0.56 swaps/beat, re-entry 2.5 -> 26 s) — so the colour still
    // comes to rest, just not always.
    for (final seed in [1, 2, 3, 4, 5]) {
      final d = on();
      final m = feed(d, 60, randomOnsets(3, seed))
          .where((x) => x.$1 >= 8000 + d.releaseMs)
          .toList();
      final held = m.where((x) => x.$3 == 0).length / m.length;
      final beat = m.where((x) => x.$3 == 1).length / m.length;
      expect(held, greaterThan(0.15), reason: 'seed $seed');
      expect(beat, lessThan(0.85), reason: 'seed $seed');
      expect(m.where((x) => x.$3 == 1 || x.$3 == 0 || x.$3 == 4).length,
          m.length);
    }
  });

  test('the previous song leaving the 8 s window is not evidence', () {
    // A kick, then 4 s of silence: the 8 s window still reads a clear pulse,
    // the 3 s one is empty — so the release runs from when the kick stopped.
    final d = on();
    feed(d, 20, kick(500));
    final m = feed(d, 12, (_) => 0.0, fromMs: 20000);
    final down = m.firstWhere((x) => x.$3 == 0).$1 - 20000;
    expect(d.c8, lessThan(0.05));
    expect(down, lessThan(3000 + d.releaseMs + 1000),
        reason: 'released ~3 s (3 s window empties) + release after the kick');
  });

  test('drums stop: every beat holds for the release, then hold', () {
    final d = on();
    feed(d, 20, kick(500));
    final m = feed(d, 30, randomOnsets(3, 7), fromMs: 20000);
    final firstDown = m.firstWhere((x) => x.$3 != 1).$1;
    expect(firstDown - 20000, greaterThanOrEqualTo(d.releaseMs),
        reason: 'a fill or a one-bar hole must not thin the cadence');
    expect(m.last.$3, 0);
  });

  test('drums return after a calm stretch: every beat within 2.5 s', () {
    final d = on();
    feed(d, 30, randomOnsets(3, 9));
    expect(d.stride, 0);
    final m = feed(d, 10, kick(500), fromMs: 30000);
    final back = m.firstWhere((x) => x.$3 == 1);
    expect(back.$1 - 30000, lessThanOrEqualTo(2500));
  });

  test('frame gaps are silence, not a ramp; a long stall does not crash', () {
    final d = on();
    feed(d, 10, kick(500));
    expect(d.stride, 1);
    // The rms gate drops frames: 10 s without one, then quiet frames.
    d.onFrame(nowMs: 20000, osf: 0.9);
    feed(d, 1, (_) => 0.0, fromMs: 20020);
    expect(d.c8, lessThan(0.05), reason: 'the window is the gap');
    // The kick is back: the short windows see it within a couple of seconds.
    final m = feed(d, 3, kick(500), fromMs: 21020);
    expect(m.last.$3, 1);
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

  test('non-finite inputs are read as 0', () {
    final d = on();
    feed(d, 20, (_) => double.nan, presence: double.nan);
    expect(d.c8, 0);
    expect(d.stride, 0);
  });

  test('reset clears the evidence', () {
    final d = on();
    feed(d, 12, kick(500));
    d.reset();
    expect(d.stride, isNull);
    expect(d.c8, 0);
  });

  test('remote config is clamped', () {
    final d = DensityHeard()
      ..applyRemoteConfig({
        'bl_density_heard': 1,
        'bl_dh_ev': 0,
        'bl_dh_ev3': 9,
        'bl_dh_ev2': -1,
        'bl_dh_fresh': 3,
        'bl_dh_release_ms': 1e9,
        'bl_dh_hold': 5,
        'bl_dh_hold_bp': -1,
      });
    expect(d.enabled, isTrue);
    expect(d.evC8, 0.1);
    expect(d.evC3, 2.0);
    expect(d.evC2, 0.1);
    expect(d.freshC3, 1.0);
    expect(d.releaseMs, 30000);
    expect(d.holdBelow, 0.8);
    expect(d.holdBp, 0.0);
    d.applyRemoteConfig({'bl_density_heard': 0});
    expect(d.enabled, isFalse);
  });
}

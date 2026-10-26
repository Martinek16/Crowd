import 'package:crowd/audio/heard_gate.dart';
import 'package:flutter_test/flutter_test.dart';

HeardGate on() => HeardGate()..applyRemoteConfig({'bl_heard': 1});

/// 120 BPM (500 ms beats), 20 ms frames, lead 80 ms. [onsetAt] marks the
/// frames that carry an onset; a grid edge fires 80 ms before every beat.
/// Returns the times that swapped and how (edge / hit).
List<(double, String)> run(HeardGate g, double seconds,
    bool Function(double t) onsetAt) {
  final out = <(double, String)>[];
  for (var t = 0.0; t < seconds * 1000; t += 20) {
    final o = onsetAt(t);
    g.onFrame(nowMs: t, onset: o);
    if (g.takeHit(nowMs: t, onset: o, bpm: 120)) out.add((t, 'hit'));
    if ((t + 80) % 500 == 0 && g.allowEdge(nowMs: t, bpm: 120)) {
      out.add((t, 'edge'));
    }
  }
  return out;
}

void main() {
  test('off: every edge passes, no hits, no dimming', () {
    final g = HeardGate();
    final r = run(g, 10, (_) => false);
    expect(r.where((x) => x.$2 == 'edge').length, 20);
    expect(g.brightnessScale(nowMs: 10000, bpm: 120), 1.0);
  });

  test('steady kick on every beat: every edge swaps', () {
    final g = on();
    final r = run(g, 20, (t) => t % 500 == 0);
    expect(r.where((x) => x.$2 == 'edge').length, greaterThanOrEqualTo(39));
    expect(r.where((x) => x.$2 == 'hit' && x.$1 > 0), isEmpty,
        reason: 'only the first sound of the session is a hit');
  });

  test('pop with a detector that misses half the beats still swaps on every beat',
      () {
    // 52-53 % per-beat hit rate on the field traces: every other kick heard.
    final g = on();
    final r = run(g, 20, (t) => t % 1000 == 0);
    final edges = r.where((x) => x.$2 == 'edge').length;
    expect(edges, greaterThanOrEqualTo(38), reason: '2-beat window');
    expect(r.where((x) => x.$2 == 'hit' && x.$1 > 0), isEmpty,
        reason: 'only the first sound of the session is a hit');
    // And the brightness never dips: nothing is ever 2 beats quiet.
    for (var t = 1000.0; t < 20000; t += 20) {
      expect(g.quietMs(t) <= 1000, isTrue);
    }
  });

  test('Highway to Hell: a chord every 2 bars, silence between', () {
    // Chord at 0, 4000, 8000 ... ; 8 beats of silence between.
    final g = on();
    final r = run(g, 24, (t) => t % 4000 == 0 && t > 0);
    for (final (t, how) in r) {
      final sinceChord = t % 4000;
      if (how == 'edge') {
        expect(sinceChord, lessThanOrEqualTo(1000),
            reason: 'no swap later than 2 beats after the chord (t=$t)');
      }
    }
    // Every chord gets a swap, at the chord itself.
    for (var c = 4000.0; c < 24000; c += 4000) {
      expect(r.any((x) => (x.$1 - c).abs() <= 20), isTrue, reason: 'chord $c');
    }
    expect(g.inGap, isTrue);
    expect(g.brightnessScale(nowMs: 23900, bpm: 120), 0.7);
    expect(g.brightnessScale(nowMs: 20500, bpm: 120), 1.0,
        reason: 'half a beat after a chord is not quiet yet');
  });

  test('a hit is not followed by a grid swap within 0.6 beat', () {
    final g = on();
    // Silence, then an onset 100 ms before an edge frame.
    final r = run(g, 6, (t) => t == 3320);
    final hit = r.firstWhere((x) => x.$2 == 'hit');
    expect(hit.$1, 3320);
    expect(r.where((x) => x.$2 == 'edge' && x.$1 > 3320 && x.$1 - 3320 < 300),
        isEmpty);
  });

  test('silence from the start: nothing swaps, the watchdog must stay quiet', () {
    final g = on();
    final r = run(g, 10, (_) => false);
    expect(r, isEmpty);
    expect(g.quietMs(10000), double.infinity);
  });

  test('drums entering: the first onset swaps at once', () {
    final g = on();
    final r = run(g, 12, (t) => t >= 6000 && t % 500 == 0);
    expect(r.first, (6000.0, 'hit'));
    expect(r.where((x) => x.$1 > 6600 && x.$2 == 'edge').length,
        greaterThanOrEqualTo(10));
  });

  test('clock never locks: a chord after 2 beats of nothing still swaps', () {
    // No grid edges at all (searching) — only onsets.
    final g = on();
    var hits = 0;
    for (var t = 0.0; t < 24000; t += 20) {
      final o = t % 4000 == 0 && t > 0;
      g.onFrame(nowMs: t, onset: o);
      if (g.takeHit(nowMs: t, onset: o, bpm: 120)) hits++;
    }
    expect(hits, 5);
  });

  test('an onset inside running music is not a hit', () {
    final g = on();
    var hits = 0;
    for (var t = 0.0; t < 10000; t += 20) {
      final o = t % 500 == 0;
      g.onFrame(nowMs: t, onset: o);
      if (g.takeHit(nowMs: t, onset: o, bpm: 120)) hits++;
    }
    expect(hits, 1, reason: 'only the very first onset of the session');
  });

  test('config clamps; reset forgets', () {
    final g = HeardGate()
      ..applyRemoteConfig({'bl_heard': 1, 'bl_heard_beats': 99, 'bl_heard_dim': 0});
    expect(g.windowBeats, 4.0);
    expect(g.dim, 0.3);
    g.onFrame(nowMs: 0, onset: true);
    g.reset();
    expect(g.quietMs(100), double.infinity);
    expect(g.inGap, isFalse);
  });

  test('gapBeforeMs preserves quiet duration on the onset frame itself', () {
    final g = on();
    g.onFrame(nowMs: 1000, onset: true);
    expect(g.gapBeforeMs, double.infinity);
    expect(g.quietMs(1000), 0);

    // 1500 ms of quiet, then an onset at t = 2500 ms.
    g.onFrame(nowMs: 2500, onset: true);
    // quietMs(2500) is already 0 on the onset frame, while gapBeforeMs is 1500.
    expect(g.quietMs(2500), 0);
    expect(g.gapBeforeMs, 1500);
  });
}

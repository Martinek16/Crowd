// test/audio/beat_presence_test.dart — written to break it: random onsets
// (speech, noise) must stay low, a steady beat high, a half-time beat about
// half, and the value must follow a breakdown down and a drop back up.
import 'dart:math';

import 'package:crowd/audio/beat_presence.dart';
import 'package:flutter_test/flutter_test.dart';

/// 20 ms frames; an OSF spike on beat k when [on] says so (and random extra
/// spikes with probability [junk] per frame).
List<double> _run(
  BeatPresence p, {
  required double fromMs,
  required double toMs,
  double bpm = 128,
  bool Function(int beat)? on,
  double junk = 0,
  int seed = 1,
}) {
  final rng = Random(seed);
  final beatMs = 60000 / bpm;
  final out = <double>[];
  for (var t = fromMs; t < toMs; t += 20) {
    final beat = (t / beatMs).floor();
    final inBeat = t - beat * beatMs;
    final spike =
        ((on?.call(beat) ?? true) && inBeat < 20) || rng.nextDouble() < junk;
    if (p.onFrame(nowMs: t, osf: spike ? 1.0 : 0.1, silent: false)) {
      out.add(p.presence);
    }
  }
  return out;
}

void main() {
  test('a steady beat reads ~1 and finds its period', () {
    final p = BeatPresence();
    final v = _run(p, fromMs: 0, toMs: 30000);
    expect(v.last, greaterThan(0.85));
    expect(p.periodMs, closeTo(60000 / 128, 20));
  });

  test('a half-time beat is still a regular beat (tempo-free)', () {
    final p = BeatPresence();
    final v = _run(p, fromMs: 0, toMs: 40000, on: (b) => b.isEven);
    expect(v.last, greaterThan(0.8));
    expect(p.periodMs, closeTo(2 * 60000 / 128, 25));
  });

  test('random onsets (speech-like) stay low', () {
    final p = BeatPresence();
    final v = _run(p, fromMs: 0, toMs: 60000, on: (_) => false, junk: 0.04);
    final late = v.skip(v.length ~/ 2).toList()..sort();
    expect(late[late.length ~/ 2], lessThan(0.3));
  });

  test('breakdown down, drop back up', () {
    final p = BeatPresence();
    _run(p, fromMs: 0, toMs: 20000);
    final down = _run(p, fromMs: 20000, toMs: 36000, on: (_) => false);
    expect(down.skip(2).first, lessThan(0.3));
    final up = _run(p, fromMs: 36000, toMs: 50000);
    expect(up.last, greaterThan(0.7));
  });

  test('silence: no onsets, no presence; reset clears', () {
    final p = BeatPresence();
    for (var t = 0.0; t < 10000; t += 20) {
      p.onFrame(nowMs: t, osf: 1.0, silent: true);
    }
    expect(p.presence, 0);
    _run(p, fromMs: 10000, toMs: 20000);
    p.reset();
    expect(p.presence, 0);
    expect(p.bars, 0);
    expect(p.periodMs, 0);
  });
}

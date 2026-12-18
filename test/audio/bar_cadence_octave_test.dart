import 'package:crowd/audio/bar_cadence.dart';
import 'package:flutter_test/flutter_test.dart';

/// `bl_octave_stride` (issue-137): the published tempo flips by an octave
/// while the music does not change (field session 003b105e, build 166, Basic
/// 7.6/10: bpm_jump 200 -> 100 -> 200 seven times in 6 min, every one
/// followed by a stride change). The visual period must not change with it.
///
/// The cadence is configured as ShowClock runs it live (strideCap +
/// symmetryGuard in code, the bl_* keys of live row 39).
BarCadence _live({bool octave = false}) => BarCadence()
  ..strideCap = true
  ..symmetryGuard = true
  ..applyRemoteConfig({
    'bl_prefer_stride_2': 1,
    'bl_prefer_stride_2_min_bpm': 55,
    'bl_very_slow_bpm': 85,
    'bl_coast_ms': 8000,
    'bl_steady_gain': 1,
    'bl_symmetry_guard': 1,
    if (octave) 'bl_octave_stride': 1,
  });

/// 10 ms frames of music whose real beat is 100 BPM. The published tempo is
/// [pubAt] (100 or 200); at 200 the published phase runs twice per real beat,
/// so its beats are the real beats plus the "and" between them.
List<double> _swaps(BarCadence c, double Function(double t) pubAt,
    {double seconds = 80}) {
  final out = <double>[];
  const realBeatMs = 600.0;
  for (var t = 0.0; t < seconds * 1000; t += 10) {
    final pub = pubAt(t);
    final mul = pub / 100.0;
    final realPos = t / realBeatMs;
    final pos = realPos * mul;
    if (c.onFrame(
      nowMs: t,
      phase: pos % 1.0,
      bpm: pub,
      leadMs: 0,
      beatInBar: pos.floor() % 4,
    )) {
      out.add(t);
    }
  }
  return out;
}

double _flip(double t) {
  // 200 for the first 12 s (the session started there), then 100 / 200
  // alternating every 10 s.
  if (t < 12000) return 200;
  return ((t - 12000) ~/ 10000).isEven ? 100 : 200;
}

List<double> _gaps(List<double> s, {double from = 0}) => [
  for (var i = 1; i < s.length; i++)
    if (s[i - 1] >= from) s[i] - s[i - 1],
];

/// Real beat 100 BPM, published 200 for 12 s, then 100 / 200 alternating
/// every 10 s; the slower grid is shifted by [shift] of a real beat.
List<double> _offPhase(BarCadence c, double shift, {double seconds = 80}) {
  final out = <double>[];
  for (var t = 0.0; t < seconds * 1000; t += 10) {
    final fast = _flip(t) == 200;
    final pos = fast ? t / 300.0 : t / 600.0 + shift;
    if (c.onFrame(
      nowMs: t,
      phase: pos % 1.0,
      bpm: fast ? 200.0 : 100.0,
      leadMs: 0,
      beatInBar: pos.floor() % 4,
    )) {
      out.add(t);
    }
  }
  return out;
}

double _min(List<double> v) => v.reduce((a, b) => a < b ? a : b);

void main() {
  test('default off: an octave flip changes the visual period (the bug)', () {
    final gaps = _gaps(_swaps(_live(), _flip), from: 3000);
    final short = gaps.where((g) => g < 900).length;
    final long = gaps.where((g) => g > 900).length;
    // Both rates appear: 600 ms (stride 2 @200 / 1 @100) and 1200 ms
    // (stride 2 @100 after the 8 s hold).
    expect(short, greaterThan(0));
    expect(long, greaterThan(0));
  });

  test('on: 200 -> 100 -> 200 keeps one visual period, every gap even', () {
    final c = _live(octave: true);
    final gaps = _gaps(_swaps(c, _flip), from: 3000);
    expect(gaps.length, greaterThan(100));
    for (var i = 0; i < gaps.length; i++) {
      expect(gaps[i], closeTo(600, 60), reason: 'gap $i = ${gaps[i]} ms');
    }
  });

  test('on: seeded at 100, flips to 200 run stride 4, never 600 ms', () {
    final c = _live(octave: true);
    double pub(double t) =>
        t < 12000 ? 100 : (((t - 12000) ~/ 10000).isEven ? 200 : 100);
    final gaps = _gaps(_swaps(c, pub), from: 3000);
    expect(gaps.length, greaterThan(50));
    for (var i = 0; i < gaps.length; i++) {
      expect(gaps[i], closeTo(1200, 60), reason: 'gap $i = ${gaps[i]} ms');
    }
  });

  test('on: stride 4 at the doubled tempo, back to 2 when it halves', () {
    final c = _live(octave: true);
    double pub(double t) => t < 12000 ? 100 : (t < 22000 ? 200 : 100);
    var sawFour = false;
    for (var t = 0.0; t < 32000; t += 10) {
      final p = pub(t);
      final pos = t / 600.0 * (p / 100);
      c.onFrame(nowMs: t, phase: pos % 1.0, bpm: p, leadMs: 0,
          beatInBar: pos.floor() % 4);
      if (t > 13000 && t < 22000 && c.stride == 4) sawFour = true;
    }
    expect(sawFour, isTrue);
    expect(c.stride, 2);
    expect(c.anchorBpm, closeTo(100, 3));
  });

  test('on: a real tempo change (100 -> 128) still re-chooses as before', () {
    final on = _live(octave: true);
    final off = _live();
    double pub(double t) => t < 15000 ? 100 : 128;
    for (final c in [on, off]) {
      for (var t = 0.0; t < 30000; t += 10) {
        final p = pub(t);
        final pos = t < 15000 ? t / 600 : 25 + (t - 15000) / (60000 / 128);
        c.onFrame(nowMs: t, phase: pos % 1.0, bpm: p, leadMs: 0,
            beatInBar: pos.floor() % 4);
      }
    }
    expect(on.stride, off.stride);
    expect(on.anchorBpm, closeTo(off.anchorBpm, 0.5));
  });

  test('on: reset() and a re-seed forget the octave', () {
    final c = _live(octave: true);
    double pub(double t) => t < 12000 ? 100 : 200;
    _swaps(c, pub, seconds: 20);
    expect(c.stride, 4);
    c.reset();
    _swaps(c, (_) => 200, seconds: 15);
    expect(c.stride, 2, reason: 'a fresh 200 BPM song is every 2nd beat');
  });

  for (final shift in [0.25, 0.5, 0.75]) {
    test('on: 2x -> 1x with the slower grid off by $shift beat: no gap '
        'shorter than with the flag off', () {
      final offMin = _min(_gaps(_offPhase(_live(), shift), from: 3000));
      final onGaps = _gaps(_offPhase(_live(octave: true), shift), from: 3000);
      expect(_min(onGaps), greaterThanOrEqualTo(offMin - 20),
          reason: 'gaps $onGaps');
      expect(_min(onGaps), greaterThanOrEqualTo(450));
    });
  }

  test('on: 1x -> 2x with the grid bar saying the old beats are odd moves '
      'the pattern one fast beat later, never earlier', () {
    final c = _live(octave: true);
    final out = <double>[];
    for (var t = 0.0; t < 25000; t += 10) {
      final fast = t >= 12000;
      final pos = fast ? t / 300.0 : t / 600.0;
      // At 2x the grid's bar index is off by one fast beat.
      final bar = fast ? (pos.floor() + 1) % 4 : pos.floor() % 4;
      if (c.onFrame(
        nowMs: t,
        phase: pos % 1.0,
        bpm: fast ? 200.0 : 100.0,
        leadMs: 0,
        beatInBar: bar,
      )) {
        out.add(t);
      }
    }
    final gaps = _gaps(out, from: 3000);
    expect(_min(gaps), greaterThanOrEqualTo(1150));
    expect(gaps.where((g) => g > 1250 && g < 1550).length, 1,
        reason: 'exactly one 1.25x gap at the flip: $gaps');
  });

  test('on: reset() clears a held octave (no stale stride hold)', () {
    final c = _live(octave: true);
    _swaps(c, (t) => t < 12000 ? 100 : 200, seconds: 20);
    expect(c.stride, 4);
    c.reset();
    _swaps(c, (_) => 200, seconds: 3);
    expect(c.stride, 2);
    expect(c.strideWhy, isNot('oct'));
  });

  test('config: bl_octave_stride parses numeric, default off', () {
    final c = BarCadence();
    expect(c.octaveStride, isFalse);
    c.applyRemoteConfig({'bl_octave_stride': 1});
    expect(c.octaveStride, isTrue);
    c.applyRemoteConfig({'bl_octave_stride': 0.2});
    expect(c.octaveStride, isFalse);
  });
}

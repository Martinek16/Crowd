import 'package:crowd/audio/octave_release.dart';
import 'package:crowd/audio/tempo_dwell.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feeds [r] frames every 20 ms for [ms]; returns the first release (or null)
/// and the time it came.
(double?, double) feed(
  OctaveRelease r, {
  required double held,
  required double bex,
  required double ioi,
  double ms = 10000,
}) {
  for (var t = 0.0; t < ms; t += 20) {
    final v = r.onFrame(nowMs: t, heldBpm: held, bexLiveBpm: bex, ioiBpm: ioi);
    if (v != null) return (v, t);
  }
  return (null, ms);
}

void main() {
  test('off: never releases', () {
    final (v, _) = feed(OctaveRelease(), held: 200, bex: 100, ioi: 101);
    expect(v, isNull);
  });

  test('held 2x, BEX and IOI agree on half: releases to BEX after 8 beats',
      () {
    final r = OctaveRelease()..enabled = true;
    final (v, t) = feed(r, held: 205.7, bex: 102.0, ioi: 104.0);
    expect(v, 102.0, reason: 'one value, the measure — never an average');
    expect(t, closeTo(8 * 60000 / 102, 25));
    expect(r.releases, 1);
  });

  test('held half, both say double: releases up', () {
    final r = OctaveRelease()..enabled = true;
    final (v, _) = feed(r, held: 64, bex: 128, ioi: 126);
    expect(v, 128);
  });

  test('BEX and IOI disagree with each other: no release', () {
    final r = OctaveRelease()..enabled = true;
    final (v, _) = feed(r, held: 200, bex: 100, ioi: 110);
    expect(v, isNull);
  });

  test('3:2 is not an octave (205.7 vs 128, session d5b04e8a minute 1)', () {
    final r = OctaveRelease()..enabled = true;
    final (v, _) = feed(r, held: 205.7, bex: 128, ioi: 127);
    expect(v, isNull);
  });

  test('agreement broken halfway restarts the count', () {
    final r = OctaveRelease()..enabled = true;
    for (var t = 0.0; t < 3000; t += 20) {
      expect(r.onFrame(nowMs: t, heldBpm: 200, bexLiveBpm: 100, ioiBpm: 100),
          isNull);
    }
    r.onFrame(nowMs: 3020, heldBpm: 200, bexLiveBpm: 100, ioiBpm: 130);
    double? v;
    var at = 0.0;
    for (var t = 3040.0; t < 12000 && v == null; t += 20) {
      v = r.onFrame(nowMs: t, heldBpm: 200, bexLiveBpm: 100, ioiBpm: 100);
      at = t;
    }
    expect(v, 100);
    expect(at - 3040, closeTo(4800, 30));
  });

  test('config clamped', () {
    final r = OctaveRelease()
      ..applyRemoteConfig({'bex_oct_release': 1, 'bex_oct_beats': 99});
    expect(r.enabled, isTrue);
    expect(r.beats, 32);
  });

  test('TempoDwell.adopt makes the value the committed one at once', () {
    final d = TempoDwell()..enabled = true;
    // Commit 200 first.
    for (var t = 0; t < 3000; t += 20) {
      d.decide(candidateBpm: 200, conf: 0.9, nowMs: t, floorGuardHolds: false);
    }
    expect(d.committedBpm, 200);
    d.adopt(100);
    expect(d.committedBpm, 100);
    // The adopted value is simply passed on — no pending dwell to wait out.
    final out = d.decide(
        candidateBpm: 100, conf: 0.9, nowMs: 3100, floorGuardHolds: false);
    expect(out, 100);
    d.adopt(0);
    expect(d.committedBpm, 100, reason: 'a non-positive adopt is ignored');
  });
}

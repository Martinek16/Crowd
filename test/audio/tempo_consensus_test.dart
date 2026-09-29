import 'package:crowd/audio/tempo_consensus.dart';
import 'package:flutter_test/flutter_test.dart';

TempoConsensus on() => TempoConsensus()..applyRemoteConfig({'tc_consensus': 1});

/// Runs [seconds] of 20 ms frames with constant detector readings. Returns
/// the published tempo of the last frame and the first frame that changed.
(double, double?) run(
  TempoConsensus c, {
  required double published,
  double bank = 0,
  double ioi = 0,
  bool railed = false,
  double bex = 0,
  bool bexStable = false,
  double seconds = 10,
  double fromMs = 0,
}) {
  var out = published;
  double? first;
  for (var t = fromMs; t < fromMs + seconds * 1000; t += 20) {
    final r = c.onFrame(
      nowMs: t,
      published: published,
      bankBpm: bank,
      ioiBpm: ioi,
      ioiRailed: railed,
      bexBpm: bex,
      bexStable: bexStable,
    );
    out = r ?? published;
    if (r != null) first ??= t - fromMs;
  }
  return (out, first);
}

void main() {
  test('off: never touches the tempo', () {
    final (out, first) =
        run(TempoConsensus(), published: 100.5, bank: 126, ioi: 125);
    expect(out, 100.5);
    expect(first, isNull);
  });

  test('run A: bank and IOI agree on 125 for 4 s — the held 100.5 goes', () {
    final c = on();
    final (out, first) = run(c, published: 100.5, bank: 126, ioi: 124.4);
    expect(out, closeTo(125.2, 0.1));
    expect(first, closeTo(4000, 40));
    expect(c.overrides, greaterThan(0));
  });

  test('3.9 s of agreement is not enough', () {
    final (_, first) =
        run(on(), published: 100.5, bank: 126, ioi: 124.4, seconds: 3.9);
    expect(first, isNull);
  });

  test('already published: nothing to do', () {
    final c = on();
    run(c, published: 125, bank: 126, ioi: 124.4);
    expect(c.overrides, 0);
  });

  test('a single voter never overrides, however long', () {
    expect(run(on(), published: 100.5, ioi: 124.4, seconds: 60).$2, isNull);
    expect(run(on(), published: 100.5, bank: 126, seconds: 60).$2, isNull);
  });

  test('an unstable BEX does not vote', () {
    final (_, first) =
        run(on(), published: 117, ioi: 98.5, bex: 98.1, seconds: 20);
    expect(first, isNull, reason: 'run 2 Highway outro: IOI + unstable BEX');
  });

  test('a stable BEX votes with one other detector', () {
    final (out, _) = run(on(),
        published: 85, ioi: 128.4, bex: 128.2, bexStable: true);
    expect(out, closeTo(128.3, 0.1));
  });

  test('a railed IOI does not vote', () {
    final (_, first) = run(on(),
        published: 100, bank: 199.5, ioi: 199.5, railed: true, seconds: 20);
    expect(first, isNull);
  });

  test('bank + IOI on an alias of a stable BEX: BEX wins (run 2 Believer)',
      () {
    final (out, first) = run(on(),
        published: 125, bank: 94, ioi: 93.4, bex: 125, bexStable: true);
    expect(out, 125);
    expect(first, isNull);
  });

  test('the alias guard remembers a stable BEX for 2 s through a flicker', () {
    final c = on();
    run(c, published: 125, bank: 94, ioi: 93.4, bex: 125, bexStable: true,
        seconds: 5);
    // BEX loses its stable flag for 1.5 s while bank + IOI hold the alias.
    final (_, first) = run(c,
        published: 125, bank: 94, ioi: 93.4, bex: 125, seconds: 1.5,
        fromMs: 5000);
    expect(first, isNull);
  });

  test('a pair that drops out for less than 0.5 s keeps its count', () {
    final c = on();
    run(c, published: 100.5, bank: 126, ioi: 124.4, seconds: 2);
    run(c, published: 100.5, ioi: 124.4, seconds: 0.4, fromMs: 2000);
    final (_, first) =
        run(c, published: 100.5, bank: 126, ioi: 124.4, seconds: 3, fromMs: 2400);
    expect(first, isNotNull);
    expect(first!, lessThan(2000), reason: 'counted from 0 s, not 2.4 s');
  });

  test('a pair that drops out for 1 s starts over', () {
    final c = on();
    run(c, published: 100.5, bank: 126, ioi: 124.4, seconds: 3);
    run(c, published: 100.5, ioi: 124.4, seconds: 1, fromMs: 3000);
    final (_, first) =
        run(c, published: 100.5, bank: 126, ioi: 124.4, seconds: 5, fromMs: 4000);
    expect(first, closeTo(4000, 40));
  });

  test('reset clears the evidence', () {
    final c = on();
    run(c, published: 100.5, bank: 126, ioi: 124.4, seconds: 3);
    c.reset();
    final (_, first) =
        run(c, published: 100.5, bank: 126, ioi: 124.4, seconds: 3.5, fromMs: 3000);
    expect(first, isNull);
  });

  test('config is clamped', () {
    final c = TempoConsensus()
      ..applyRemoteConfig({'tc_consensus': 1, 'tc_tol': 1, 'tc_agree_ms': 1});
    expect(c.enabled, isTrue);
    expect(c.tol, 0.1);
    expect(c.agreeMs, 1000);
  });
}

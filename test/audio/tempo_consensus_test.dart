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
  double per = 0,
  double perClar = 0,
  double bexHeld = 0,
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
      periodBpm: per,
      periodClarity: perClar,
      bexHeldBpm: bexHeld,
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

  test('alias guard protects bexHeldBpm even after 2 s during verses', () {
    final c = on();
    run(c, published: 125, bank: 94, ioi: 93.4, bex: 125, bexStable: true,
        seconds: 5);
    // BEX loses its stable flag for 6.0 s (longer than 2s flicker), but heldBpm is preserved:
    final (_, first) = run(c,
        published: 125, bank: 94, ioi: 93.4, bex: 0, bexStable: false,
        bexHeld: 125, seconds: 6.0, fromMs: 5000);
    expect(first, isNull, reason: 'held BEX protects against alias hijack during verse');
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
      ..applyRemoteConfig({'tc_consensus': 1, 'tc_tol': 1, 'tc_alias_tol': 0.5, 'tc_agree_ms': 1});
    expect(c.enabled, isTrue);
    expect(c.tol, 0.1);
    expect(c.aliasTol, 0.1);
    expect(c.agreeMs, 1000);
  });

  test('aliasTol catches a 3:2 alias with 4.8% estimator wobble and refuses override', () {
    final c = on(); // aliasTol is 0.06
    // BEX held is 86.5. Consensus candidate is 136.0 (ratio 1.572 = +4.8% from 1.5x).
    // Voters: bank 136.0 and period 136.0 agree tightly (diff 0%).
    final (out, first) = run(c,
        published: 86.5,
        bank: 136.0,
        per: 136.0,
        perClar: 0.9,
        bexHeld: 86.5,
        seconds: 5);
    expect(out, 86.5, reason: 'aliasTol=0.06 must block consensus override on 3:2 alias');
    expect(first, isNull);
  });

  group('tc_period (the OSF periodicity votes)', () {
    TempoConsensus onP() => TempoConsensus()
      ..applyRemoteConfig({'tc_consensus': 1, 'tc_period': 1});

    test('off by default: the periodicity does not vote', () {
      final (_, first) =
          run(on(), published: 188, bank: 126, per: 125, perClar: 0.9);
      expect(first, isNull);
    });

    test('a clear periodicity + one detector: confirmed in 1 s, not 4', () {
      final (out, first) =
          run(onP(), published: 188, bank: 126, per: 125, perClar: 0.7);
      expect(out, closeTo(125.5, 0.1));
      expect(first, closeTo(1000, 40));
    });

    test('a weak periodicity (0.35) does not vote', () {
      final (_, first) = run(onP(),
          published: 125, bank: 94, per: 96.8, perClar: 0.35, seconds: 20);
      expect(first, isNull, reason: 'run 1 Believer: ¾ of 125');
    });

    test('a voting periodicity (>= 0.5) hurries the pair to 1 s', () {
      final (_, first) =
          run(onP(), published: 188, bank: 126, per: 125, perClar: 0.55);
      expect(first, closeTo(1000, 40));
    });

    test('with tc_fast_clar raised, a 0.55 periodicity votes but waits 4 s',
        () {
      final c = onP()..applyRemoteConfig({'tc_fast_clar': 0.6});
      final (_, first) =
          run(c, published: 188, bank: 126, per: 125, perClar: 0.55);
      expect(first, closeTo(4000, 40));
    });

    test('once confirmed it stays confirmed when the pair changes members',
        () {
      final c = onP();
      run(c, published: 188, bank: 126, per: 125, perClar: 0.7, seconds: 1.5);
      // The periodicity drops out; bank + a stable BEX carry the same tempo.
      final (out, first) = run(c,
          published: 188, bank: 126, bex: 125.4, bexStable: true,
          seconds: 1, fromMs: 1500);
      expect(first, 0, reason: 'no new 4 s wait');
      expect(out, closeTo(125.7, 0.1));
    });

    test('config: keys clamped', () {
      final c = TempoConsensus()
        ..applyRemoteConfig({
          'tc_period': 1,
          'tc_period_min_clar': 5,
          'tc_fast_ms': 1,
          'tc_fast_clar': -1,
        });
      expect(c.periodVoter, isTrue);
      expect(c.periodMinClarity, 1.0);
      expect(c.fastMs, 250);
      expect(c.fastClarity, 0.0);
    });
  });
}

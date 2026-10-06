// test/audio/bank_fifth_guard_test.dart — issue-27: Entertainer in the far
// room, bank 138 (3:2), periodicity 92 (truth), published 138.
import 'package:crowd/audio/bank_fifth_guard.dart';
import 'package:flutter_test/flutter_test.dart';

BankFifthGuard _on() =>
    BankFifthGuard()..applyRemoteConfig({'bfg_enabled': 1, 'nb_v2': 1});

/// Feeds 50 Hz frames; returns the first override and its time.
(double?, double?) _run(
  BankFifthGuard g, {
  double Function(double t)? published,
  double Function(double t)? bank,
  required double Function(double t) period,
  double fromMs = 0,
  double toMs = 20000,
}) {
  double? got;
  double? at;
  for (var t = fromMs; t < toMs; t += 20) {
    final r = g.onFrame(
      nowMs: t,
      publishedBpm: published?.call(t) ?? 138,
      bankBpm: bank?.call(t) ?? 138,
      periodBpm: period(t),
    );
    if (r != null && got == null) {
      got = r;
      at = t;
    }
  }
  return (got, at);
}

void main() {
  test(
    'far Entertainer: bank 138, periodicity 92 -> publish 92 after 4 samples',
    () {
      final (r, at) = _run(_on(), period: (_) => 92);
      expect(r, closeTo(92, 1e-9));
      // Samples at 0, 1, 2, 3 s: the 4th hit lands at 3 s.
      expect(at, closeTo(3000, 20));
    },
  );

  test('flag off, or nb_v2 off: never, whatever the evidence', () {
    expect(_run(BankFifthGuard(), period: (_) => 92).$1, isNull);
    final noV2 = BankFifthGuard()..applyRemoteConfig({'bfg_enabled': 1});
    expect(_run(noV2, period: (_) => 92).$1, isNull);
    final v2Off = BankFifthGuard()
      ..applyRemoteConfig({'bfg_enabled': 1, 'nb_v2': 0});
    expect(_run(v2Off, period: (_) => 92).$1, isNull);
  });

  test('periodicity on the bank, its octave, 4:3 or 3:4: never', () {
    for (final p in [138.0, 69.0, 103.5, 184.0, 115.0, 96.6]) {
      expect(_run(_on(), period: (_) => p).$1, isNull, reason: 'period $p');
    }
    expect(_run(_on(), period: (_) => 0).$1, isNull, reason: 'no periodicity');
  });

  test('±4 % edge of bank × 2/3', () {
    expect(_run(_on(), period: (_) => 92 * 1.039).$1, isNotNull);
    expect(_run(_on(), period: (_) => 92 * 1.041).$1, isNull);
    expect(_run(_on(), period: (_) => 92 * 0.961).$1, isNotNull);
    expect(_run(_on(), period: (_) => 92 * 0.959).$1, isNull);
  });

  test('3 of 8 seconds is noise, 4 of 8 latches', () {
    // Hit on seconds where (s % 8) < n, otherwise a wrong reading.
    double p(int n, double t) => ((t ~/ 1000) % 8) < n ? 92 : 115;
    expect(_run(_on(), period: (t) => p(3, t), toMs: 60000).$1, isNull);
    expect(_run(_on(), period: (t) => p(4, t), toMs: 60000).$1, isNotNull);
  });

  test('published is not the bank (IOI 110): no override and no latch', () {
    final g = _on();
    expect(_run(g, published: (_) => 110, period: (_) => 92).$1, isNull);
    expect(g.latchedBank, 0);
  });

  test('latched: the chain reverting to the bank is caught at once', () {
    final g = _on();
    _run(g, period: (_) => 92, toMs: 5000);
    expect(g.latchedBank, 138);
    // The chain followed the override (BEX held 92): nothing to do.
    expect(
      g.onFrame(nowMs: 5000, publishedBpm: 92, bankBpm: 138, periodBpm: 115),
      isNull,
    );
    // The dwell lets 138 back in a few seconds later: replaced in that frame,
    // even though the periodicity now misses (4 hits still in the window).
    expect(
      g.onFrame(nowMs: 5020, publishedBpm: 138, bankBpm: 138, periodBpm: 115),
      closeTo(92, 1e-9),
    );
  });

  test(
    'closed loop: the published tempo never returns to 138 while latched',
    () {
      // Chain model: publishes the bank unless an override was taken, then holds
      // the override for 2.5 s (dwell) before the bank wins again.
      final g = _on();
      var held = 0.0;
      var heldUntil = -1.0;
      final out = <double>[];
      for (var t = 0.0; t < 60000; t += 20) {
        final chain = t < heldUntil ? held : 138.0;
        // Periodicity right on 5 of every 8 s (phone far cells: 44–53 %).
        final per = ((t ~/ 1000) % 8) < 5 ? 92.0 : 123.7;
        final r = g.onFrame(
          nowMs: t,
          publishedBpm: chain,
          bankBpm: 138,
          periodBpm: per,
        );
        final pub = r ?? chain;
        if (r != null) {
          held = r;
          heldUntil = t + 2500;
        }
        if (t >= 5000) out.add(pub);
      }
      expect(out.every((v) => (v - 92).abs() < 1e-9), isTrue);
    },
  );

  test('the bank moves: latch and history are dropped', () {
    final g = _on();
    _run(g, period: (_) => 92, toMs: 5000);
    expect(g.latchedBank, 138);
    // Bank to 92 (now right), published 92, periodicity 92: no override.
    final (r, _) = _run(
      g,
      published: (_) => 92,
      bank: (_) => 92,
      period: (_) => 92,
      fromMs: 5000,
      toMs: 20000,
    );
    expect(r, isNull);
    expect(g.latchedBank, 0);
    // Back to 138: the 4 hits must be earned again (from 20 s).
    final (r2, at2) = _run(g, period: (_) => 92, fromMs: 20000, toMs: 30000);
    expect(r2, isNotNull);
    expect(at2, greaterThanOrEqualTo(23000));
  });

  test('bank within ±1.5 % keeps the history, beyond it restarts', () {
    final (r, at) = _run(
      _on(),
      bank: (t) => t < 2500 ? 138 : 136.5, // −1.1 %: same bank
      published: (t) => t < 2500 ? 138 : 136.5,
      period: (_) => 92,
    );
    expect(r, isNotNull);
    expect(at, closeTo(3000, 20));
    final (r2, at2) = _run(
      _on(),
      bank: (t) => t < 2500 ? 138 : 135, // −2.2 %: new bank
      published: (t) => t < 2500 ? 138 : 135,
      period: (_) => 90,
    );
    expect(r2, isNotNull);
    expect(at2, greaterThan(5000));
  });

  test('evidence gone for 8 s: released, 138 stands again', () {
    final g = _on();
    _run(g, period: (_) => 92, toMs: 5000);
    final (r, _) = _run(g, period: (_) => 115, fromMs: 5000, toMs: 14000);
    expect(r, isNotNull, reason: 'still latched for the first seconds');
    expect(g.latchedBank, 0);
    expect(
      g.onFrame(nowMs: 14000, publishedBpm: 138, bankBpm: 138, periodBpm: 115),
      isNull,
    );
  });

  test('bank lost (0) or reset(): everything cleared', () {
    final g = _on();
    _run(g, period: (_) => 92, toMs: 5000);
    g.onFrame(nowMs: 5000, publishedBpm: 138, bankBpm: 0, periodBpm: 92);
    expect(g.latchedBank, 0);
    _run(g, period: (_) => 92, fromMs: 6000, toMs: 11000);
    expect(g.latchedBank, 138);
    g.reset();
    expect(g.latchedBank, 0);
    expect(
      g.onFrame(nowMs: 11000, publishedBpm: 138, bankBpm: 138, periodBpm: 92),
      isNull,
      reason: 'one hit after reset is not four',
    );
  });

  test('config: threshold, clamps, NULL / missing leave the value', () {
    final g = BankFifthGuard();
    g.applyRemoteConfig({'bfg_enabled': 0.49, 'nb_v2': 1});
    expect(g.enabled, isFalse);
    g.applyRemoteConfig({'bfg_enabled': 0.5});
    expect(g.enabled, isTrue);
    g.applyRemoteConfig({'bfg_enabled': null});
    expect(g.enabled, isTrue);
    g.applyRemoteConfig({'bfg_min_hits': 0});
    expect(g.minHits, 2);
    g.applyRemoteConfig({'bfg_min_hits': 99});
    expect(g.minHits, BankFifthGuard.windowS);
    g.applyRemoteConfig({'bfg_min_hits': double.nan});
    expect(g.minHits, BankFifthGuard.windowS);
    g.applyRemoteConfig({'bfg_min_hits': 5.4});
    expect(g.minHits, 5);
    g.applyRemoteConfig(<String, dynamic>{});
    expect(g.minHits, 5);
    expect(g.enabled, isTrue);
  });

  test('min_hits 8: needs every second of the window', () {
    final g = _on()..applyRemoteConfig({'bfg_min_hits': 8});
    final (r, at) = _run(g, period: (_) => 92);
    expect(r, isNotNull);
    expect(at, closeTo(7000, 20));
  });

  test('a second detector on the bank blocks entry (synth_song_4, x3_96)', () {
    // song_4 drop: bank 146 right, IOI 147, periodicity 95 -> never 97.
    final g = _on();
    for (var t = 0.0; t < 20000; t += 20) {
      expect(
        g.onFrame(
          nowMs: t,
          publishedBpm: 146,
          bankBpm: 146,
          periodBpm: 95.2,
          ioiBpm: 147.2,
        ),
        isNull,
      );
    }
    // x3_96_rolls: bank + BEX 192, periodicity 127.7 -> never 128.
    final h = _on();
    for (var t = 0.0; t < 20000; t += 20) {
      expect(
        h.onFrame(
          nowMs: t,
          publishedBpm: 192,
          bankBpm: 192,
          periodBpm: 127.7,
          ioiBpm: 186,
          bexBpm: 192,
        ),
        isNull,
      );
    }
  });

  test(
    'IOI / BEX off the bank (far Entertainer: 103-125, 55-110) do not block',
    () {
      final g = _on();
      double? got;
      for (var t = 0.0; t < 10000; t += 20) {
        got ??= g.onFrame(
          nowMs: t,
          publishedBpm: 138,
          bankBpm: 138,
          periodBpm: 92,
          ioiBpm: 120,
          bexBpm: 56,
        );
      }
      expect(got, closeTo(92, 1e-9));
    },
  );

  test('latched, then the IOI joins the bank (±4 %): released at once', () {
    final g = _on();
    _run(g, period: (_) => 92, toMs: 5000);
    expect(g.latchedBank, 138);
    expect(
      g.onFrame(
        nowMs: 5020,
        publishedBpm: 138,
        bankBpm: 138,
        periodBpm: 92,
        ioiBpm: 135,
      ),
      isNull,
    );
    expect(g.latchedBank, 0);
    // IOI leaves again: the hits are still in the window, re-latch.
    expect(
      g.onFrame(
        nowMs: 5040,
        publishedBpm: 138,
        bankBpm: 138,
        periodBpm: 92,
        ioiBpm: 110,
      ),
      closeTo(92, 1e-9),
    );
  });
}

// test/audio/bank_veto_test.dart — 63f72239: bank 128 steady, published 192.
import 'package:crowd/audio/bank_veto.dart';
import 'package:crowd/audio/tempo_consensus.dart';
import 'package:flutter_test/flutter_test.dart';

BankVeto _on() => BankVeto()..applyRemoteConfig({'bank_veto': 1, 'nb_v2': 1});

double? _feed(
  BankVeto v,
  double published,
  double Function(double t) bank, {
  double conf = 0.12,
  double fromMs = 0,
  double toMs = 20000,
}) {
  double? got;
  for (var t = fromMs; t < toMs; t += 20) {
    final r = v.onFrame(
      nowMs: t,
      publishedBpm: published,
      bankBpm: bank(t),
      bankConf: conf,
    );
    if (r != null) got ??= r;
  }
  return got;
}

void main() {
  test('3:2 with a steady bank: after the stable time, publish the bank', () {
    final v = _on();
    double? firstAt;
    for (var t = 0.0; t < 20000; t += 20) {
      final r = v.onFrame(
        nowMs: t,
        publishedBpm: 191.8,
        bankBpm: 128,
        bankConf: 0.12,
      );
      if (r != null && firstAt == null) {
        firstAt = t;
        expect(r, 128);
      }
    }
    expect(firstAt, closeTo(8000, 40));
  });

  test('every harmonic ratio, not an unrelated one', () {
    for (final pub in [256.0, 64.0, 192.0, 85.3, 170.7, 96.0]) {
      expect(_feed(_on(), pub, (_) => 128), 128, reason: 'published $pub');
    }
    expect(_feed(_on(), 110, (_) => 128), isNull);
    expect(_feed(_on(), 128, (_) => 128), isNull, reason: 'already agrees');
  });

  test('a wandering bank never vetoes (field: 108-137)', () {
    // Steps every 3 s between values > 1.5 % apart.
    final steps = [118.0, 128.0, 108.0, 137.0, 124.0, 131.0, 112.0];
    expect(
      _feed(_on(), 192, (t) => steps[(t ~/ 3000) % steps.length], toMs: 21000),
      isNull,
    );
  });

  test('confidence floor, flag off, v1 bank', () {
    final v = _on()..minConf = 0.5;
    expect(_feed(v, 192, (_) => 128, conf: 0.2), isNull);
    expect(
      _feed(BankVeto()..applyRemoteConfig({'nb_v2': 1}), 192, (_) => 128),
      isNull,
    );
    expect(
      _feed(BankVeto()..applyRemoteConfig({'bank_veto': 1}), 192, (_) => 128),
      isNull,
      reason: 'the 5-BPM bank is not trusted',
    );
  });

  test('remote config clamps', () {
    final v = BankVeto()
      ..applyRemoteConfig({'bank_veto_min_conf': 3, 'bank_veto_stable_ms': 1});
    expect(v.minConf, 1.0);
    expect(v.stableMs, 2000);
  });

  group('bank_veto_oct (issue-19): octaves only', () {
    BankVeto oct() => _on()..applyRemoteConfig({'bank_veto_oct': 1});

    test('x2 and 1/2 still hand the tempo to the bank', () {
      expect(_feed(oct(), 256, (_) => 128), 128);
      expect(_feed(oct(), 64, (_) => 128), 128);
      // Entertainer: BEX on the eighths, bank on the beat.
      expect(_feed(oct(), 187.4, (_) => 93.7), 93.7);
      // Edges of the ±4 % ratio tolerance.
      expect(_feed(oct(), 128 * 2 * 1.039, (_) => 128), 128);
      expect(_feed(oct(), 128 * 2 * 1.041, (_) => 128), isNull);
    });

    test('3:2, 2:3, 4:3, 3:4 aliases are never adopted', () {
      // edm_detection crowd (3:4), strum far (3:2), songwriter far (4:3).
      for (final pub in [192.0, 85.3, 170.7, 96.0]) {
        final v = oct();
        expect(
          _feed(v, pub, (_) => 128, toMs: 60000),
          isNull,
          reason: 'published $pub',
        );
        expect(v.vetoes, 0);
      }
    });

    test('3:2 inside the ratio tolerance, with a high-confidence bank', () {
      for (final f in [0.97, 1.0, 1.03]) {
        expect(_feed(oct(), 192 * f, (_) => 128, conf: 1.0), isNull);
      }
    });

    test('flag off keeps the full ratio set (3:2 adopted)', () {
      expect(_feed(_on(), 192, (_) => 128), 128);
      final v = oct()..applyRemoteConfig({'bank_veto_oct': 0});
      expect(_feed(v, 192, (_) => 128), 128);
    });

    test('octaves-only alone does nothing without bank_veto / nb_v2', () {
      expect(
        _feed(
          BankVeto()..applyRemoteConfig({'bank_veto_oct': 1, 'nb_v2': 1}),
          256,
          (_) => 128,
        ),
        isNull,
      );
      expect(
        _feed(
          BankVeto()..applyRemoteConfig({'bank_veto_oct': 1, 'bank_veto': 1}),
          256,
          (_) => 128,
        ),
        isNull,
      );
    });

    test('key parsing: threshold 0.5, out-of-range values, NULL, missing', () {
      BankVeto v(Object? x) => _on()..applyRemoteConfig({'bank_veto_oct': x});
      expect(BankVeto().octaveOnly, isFalse, reason: 'Dart default off');
      expect(v(0.49).octaveOnly, isFalse);
      expect(v(0.5).octaveOnly, isTrue);
      expect(v(1e9).octaveOnly, isTrue);
      expect(v(-5).octaveOnly, isFalse);
      expect(v(null).octaveOnly, isFalse, reason: 'NULL is not on');
      expect(_on().octaveOnly, isFalse, reason: 'missing key');
      // A later config without the key or with NULL leaves the value alone.
      final w = oct()
        ..applyRemoteConfig({'bank_veto': 1})
        ..applyRemoteConfig({'bank_veto_oct': null});
      expect(w.octaveOnly, isTrue);
    });

    test('reset() clears the stability evidence, not the flag', () {
      final v = oct();
      _feed(v, 256, (_) => 128, toMs: 7000);
      v.reset();
      expect(v.octaveOnly, isTrue);
      // Stability restarts at 7000: no veto before 15000.
      expect(_feed(v, 256, (_) => 128, fromMs: 7000, toMs: 14900), isNull);
      expect(_feed(v, 256, (_) => 128, fromMs: 14900, toMs: 16000), 128);
    });

    test('bank wandering between octave-related values never vetoes', () {
      // 64 <-> 128 every 3 s: each step breaks the 1.5 % stability.
      expect(
        _feed(
          oct(),
          256,
          (t) => (t ~/ 3000).isEven ? 128.0 : 64.0,
          toMs: 30000,
        ),
        isNull,
      );
    });
  });

  group('bank_veto_down (issue-19): the bank may only pull down an octave', () {
    BankVeto down() =>
        _on()..applyRemoteConfig({'bank_veto_oct': 1, 'bank_veto_down': 1});

    test('published x2 of the bank is pulled down', () {
      // Entertainer: BEX on the eighths, bank on the beat.
      expect(_feed(down(), 187.4, (_) => 93.7), 93.7);
      expect(_feed(down(), 128 * 2 * 1.039, (_) => 128), 128);
      expect(_feed(down(), 128 * 2 * 1.041, (_) => 128), isNull);
    });

    test('a right published tempo is never pushed up to the bank', () {
      // songwriter far / crowd: published 66.7 right, bank on 133.4.
      final v = down();
      expect(_feed(v, 66.7, (_) => 133.4, conf: 1.0, toMs: 60000), isNull);
      expect(v.vetoes, 0);
      expect(_feed(down(), 64, (_) => 128), isNull);
    });

    test('no 3:2 / 4:3 aliases either', () {
      for (final pub in [192.0, 85.3, 170.7, 96.0]) {
        expect(
          _feed(down(), pub, (_) => 128, toMs: 60000),
          isNull,
          reason: 'published $pub',
        );
      }
    });

    test(
      'down without bank_veto_oct is still down-only (never the full set)',
      () {
        BankVeto alone() => _on()..applyRemoteConfig({'bank_veto_down': 1});
        expect(alone().downOnly, isTrue);
        expect(_feed(alone(), 64, (_) => 128), isNull, reason: 'no push up');
        expect(_feed(alone(), 192, (_) => 128), isNull, reason: 'no 3:2');
        expect(_feed(alone(), 256, (_) => 128), 128);
      },
    );

    test('key parsing: threshold 0.5, NULL, missing', () {
      BankVeto v(Object? x) => _on()..applyRemoteConfig({'bank_veto_down': x});
      expect(BankVeto().downOnly, isFalse, reason: 'Dart default off');
      expect(v(0.49).downOnly, isFalse);
      expect(v(0.5).downOnly, isTrue);
      expect(v(null).downOnly, isFalse);
      final w = down()..applyRemoteConfig({'bank_veto_down': null});
      expect(w.downOnly, isTrue, reason: 'NULL leaves the value alone');
    });
  });

  group('issue-71: bank_veto_cooldown_ms conflict backoff', () {
    test('flag OFF keeps repeated ping-pong vs TempoConsensus (400428de)', () {
      final veto = BankVeto()
        ..applyRemoteConfig({
          'bank_veto': 1,
          'nb_v2': 1,
          'bank_veto_down': 1,
        });
      final tc = TempoConsensus()
        ..applyRemoteConfig({
          'tc_consensus': 1,
          'tc_period': 1,
          'tc_agree_ms': 1000,
        });

      var swapsBetween160And80 = 0;
      var effectiveBpm = 159.9;
      for (var t = 0.0; t < 20000; t += 20) {
        final bexHeld = (t >= 8000 && ((t ~/ 40) % 2 == 1)) ? 0.0 : 159.9;
        if (bexHeld > 0) effectiveBpm = bexHeld;
        final v = veto.onFrame(
          nowMs: t,
          publishedBpm: effectiveBpm,
          bankBpm: 80.0,
          bankConf: 0.4,
        );
        if (v != null) {
          effectiveBpm = v;
        }
        final c = tc.onFrame(
          nowMs: t,
          published: effectiveBpm,
          bankBpm: 80.0,
          ioiBpm: 158.1,
          ioiRailed: false,
          bexBpm: 159.9,
          bexStable: false,
          periodBpm: 159.6,
          periodClarity: 0.6,
          bexHeldBpm: v ?? bexHeld,
        );
        if (c != null) {
          effectiveBpm = c;
          veto.notifyOverridden(t);
          swapsBetween160And80++;
        }
      }
      expect(veto.vetoes, greaterThan(100));
      expect(swapsBetween160And80, greaterThan(50));
    });

    test('flag ON backs off after TempoConsensus overrides, ending 25 Hz ping-pong', () {
      final veto = BankVeto()
        ..applyRemoteConfig({
          'bank_veto': 1,
          'nb_v2': 1,
          'bank_veto_down': 1,
          'bank_veto_cooldown_ms': 10000,
        });
      final tc = TempoConsensus()
        ..applyRemoteConfig({
          'tc_consensus': 1,
          'tc_period': 1,
          'tc_agree_ms': 1000,
        });

      var overrides = 0;
      var effectiveBpm = 159.9;
      for (var t = 0.0; t < 25000; t += 20) {
        final bexHeld = (t >= 8000 && ((t ~/ 40) % 2 == 1)) ? 0.0 : 159.9;
        if (bexHeld > 0) effectiveBpm = bexHeld;
        final v = veto.onFrame(
          nowMs: t,
          publishedBpm: effectiveBpm,
          bankBpm: 80.0,
          bankConf: 0.4,
        );
        if (v != null) {
          effectiveBpm = v;
        }
        final c = tc.onFrame(
          nowMs: t,
          published: effectiveBpm,
          bankBpm: 80.0,
          ioiBpm: 158.1,
          ioiRailed: false,
          bexBpm: 159.9,
          bexStable: false,
          periodBpm: 159.6,
          periodClarity: 0.6,
          bexHeldBpm: v ?? bexHeld,
        );
        if (c != null) {
          effectiveBpm = c;
          veto.notifyOverridden(t);
          overrides++;
        }
      }
      expect(veto.vetoes, lessThanOrEqualTo(3),
          reason: 'fires on t=8000/8020, backs off 10s when overridden, never 25 Hz');
      expect(overrides, lessThanOrEqualTo(2));
    });

    test('without TempoConsensus override, BankVeto still pulls down every frame', () {
      final veto = BankVeto()
        ..applyRemoteConfig({
          'bank_veto': 1,
          'nb_v2': 1,
          'bank_veto_down': 1,
          'bank_veto_cooldown_ms': 10000,
        });
      var fired = 0;
      for (var t = 0.0; t < 10000; t += 20) {
        if (veto.onFrame(
              nowMs: t,
              publishedBpm: 208.0,
              bankBpm: 104.0,
              bankConf: 0.4,
            ) !=
            null) {
          fired++;
        }
      }
      expect(fired, greaterThan(50),
          reason: 'legitimate pull-down stays continuous when consensus does not conflict');
    });

    test('clamps cooldownMs and reset clears backoff state', () {
      final v = BankVeto()
        ..applyRemoteConfig({
          'bank_veto': 1,
          'nb_v2': 1,
          'bank_veto_cooldown_ms': 999999,
        });
      expect(v.cooldownMs, 60000.0);

      v.applyRemoteConfig({'bank_veto_cooldown_ms': -10});
      expect(v.cooldownMs, 0.0);

      v.applyRemoteConfig({'bank_veto_cooldown_ms': 10000});
      expect(_feed(v, 256, (_) => 128, toMs: 9000), 128);
      v.notifyOverridden(5000); // before _lastVetoMs (9000): must ignore negative delta
      expect(
        v.onFrame(nowMs: 9040, publishedBpm: 256, bankBpm: 128, bankConf: 0.4),
        128,
        reason: 'negative clock delta does not re-arm backoff',
      );
      v.notifyOverridden(9050);
      expect(
        v.onFrame(nowMs: 9060, publishedBpm: 256, bankBpm: 128, bankConf: 0.4),
        isNull,
        reason: 'in backoff window after valid override',
      );
      v.reset();
      expect(_feed(v, 256, (_) => 128, fromMs: 10000, toMs: 18500), 128);
    });
  });

  // issue-124: TempoConsensus confirms 1-4 s after the veto, so a 200 ms
  // window never sees its override and the cooldown never starts.
  group('issue-124: bank_veto_override_ms', () {
    /// iPhone 5b10ff3b shape: the chain publishes 168, the bank holds 84.
    /// The consensus outvotes a published 84 once it has stood for
    /// [confirmMs] (its candidate confirms that late). Returns the number of
    /// published-tempo changes in 60 s.
    int run(Map<String, dynamic> extra, {double confirmMs = 2000}) {
      final veto = BankVeto()
        ..applyRemoteConfig({
          'bank_veto': 1,
          'nb_v2': 1,
          'bank_veto_down': 1,
          'bank_veto_cooldown_ms': 10000,
          ...extra,
        });
      var adopted = 168.0; // the dwell follows every adoption
      var published = 168.0;
      var since84 = -1.0;
      var changes = 0;
      for (var t = 0.0; t < 68000; t += 20) {
        var eff = adopted;
        final v = veto.onFrame(
            nowMs: t, publishedBpm: eff, bankBpm: 84, bankConf: 0.3);
        if (v != null) {
          eff = v;
          adopted = v;
        }
        if (eff < 100) {
          if (since84 < 0) since84 = t;
          if (t - since84 >= confirmMs) {
            eff = 168;
            adopted = 168;
            veto.notifyOverridden(t, agreedBpm: 168, overriddenBpm: 84);
            // Its candidate is not confirmed for the next veto (field:
            // 2659.54 s override, 2659.56 s veto again on 2026-09-29_runA2,
            // the consensus silent until 2680.82 s).
            since84 = -1;
          }
        } else {
          since84 = -1;
        }
        if (t >= 8000 && eff != published) changes++;
        published = eff;
      }
      return changes;
    }

    test('legacy 200 ms: the cooldown never starts, 82 <-> 168 every 2 s', () {
      expect(run(const {}), greaterThanOrEqualTo(50));
    });

    test('window over the confirmation time: one cooldown per override', () {
      final legacy = run(const {});
      final fixed = run(const {'bank_veto_override_ms': 5000});
      expect(fixed, lessThanOrEqualTo(10), reason: '2 changes per ~12 s');
      expect(fixed * 5, lessThan(legacy));
      // Confirmation slower than the window: legacy behaviour.
      expect(
          run(const {'bank_veto_override_ms': 1000}, confirmMs: 2000), legacy);
    });

    test('an override that keeps the vetoed tempo is no conflict', () {
      final v = BankVeto()
        ..applyRemoteConfig({
          'bank_veto': 1,
          'nb_v2': 1,
          'bank_veto_cooldown_ms': 10000,
          'bank_veto_override_ms': 5000,
        });
      expect(_feed(v, 256, (_) => 128, toMs: 9000), 128);
      v.notifyOverridden(9500, agreedBpm: 129, overriddenBpm: 128);
      expect(v.backoffs, 0);
      expect(_feed(v, 256, (_) => 128, fromMs: 9500, toMs: 9600), 128);
      // A later override of some other tempo (a new song): no conflict.
      v.notifyOverridden(9600, agreedBpm: 256, overriddenBpm: 100);
      expect(v.backoffs, 0);
      v.notifyOverridden(9700, agreedBpm: 256, overriddenBpm: 128);
      expect(v.backoffs, 1);
      expect(_feed(v, 256, (_) => 128, fromMs: 9700, toMs: 19000), isNull,
          reason: 'cooling down');
      // A consensus overriding every frame does not extend the cooldown.
      v.notifyOverridden(12000, agreedBpm: 256, overriddenBpm: 128);
      expect(v.backoffs, 1);
    });

    test('key: clamped 200-20000, NaN / null / missing keep the value', () {
      final v = BankVeto();
      expect(v.overrideWindowMs, 200);
      v.applyRemoteConfig({'bank_veto_override_ms': 1e9});
      expect(v.overrideWindowMs, 20000);
      v.applyRemoteConfig({'bank_veto_override_ms': -5});
      expect(v.overrideWindowMs, 200);
      v.applyRemoteConfig({'bank_veto_override_ms': 4000});
      v.applyRemoteConfig({'bank_veto_override_ms': double.nan});
      v.applyRemoteConfig({'bank_veto_override_ms': null});
      v.applyRemoteConfig({});
      expect(v.overrideWindowMs, 4000);
    });
  });
}

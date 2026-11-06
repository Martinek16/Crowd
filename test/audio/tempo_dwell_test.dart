// test/audio/tempo_dwell_test.dart
//
// The guard that held session ecdfe899 at 180.8 BPM for 200 seconds while the
// measure was answering 130.0 with the best scores of the session.
//
// Three faults, three switches, and a test for each that was confirmed to fall
// when the thing it names is broken (§14.-1).
import 'package:crowd/audio/tempo_dwell.dart';
import 'package:flutter_test/flutter_test.dart';

const int _frameMs = 21;

/// Feeds [bpm] for [seconds] and returns the ms at which a commit first landed
/// within 5 % of it, or null.
int? _feed(TempoDwell d, double bpm, {int seconds = 20, int fromMs = 0}) {
  int? at;
  for (var t = fromMs; t < fromMs + seconds * 1000; t += _frameMs) {
    final before = d.commits;
    d.decide(candidateBpm: bpm, conf: 0.2, nowMs: t, floorGuardHolds: false);
    if (d.commits > before &&
        at == null &&
        (d.committedBpm - bpm).abs() / bpm < 0.05) {
      at = t - fromMs;
    }
  }
  return at;
}

void main() {
  group('leg A — the alias bands must not overlap', () {
    test('the bound is DERIVED from the target list, not typed in', () {
      // If someone adds a target that narrows the spacing, this fails rather
      // than silently re-creating the overlap.
      expect(TempoDwell.separationBound(),
          closeTo(TempoDwell.kAliasSeparationBound, 0.0005));
    });

    test('the shipped 8 % really does make one ratio two aliases at once', () {
      // Not a theory: 0.719 is inside the band of 2/3 AND of 3/4 at 8 %. This
      // is the state of the code before the fix, asserted so the fix has
      // something to be a fix OF.
      const r = 0.719;
      final both = TempoDwell.aliasTargets
          .where((g) => (r - g).abs() / g < TempoDwell.kDefaultAliasTol)
          .toList();
      expect(both.length, greaterThan(1),
          reason: 'the overlap this leg exists for is not there: $both');
    });

    test('a tolerance under the bound gives every ratio at most one target',
        () {
      final d = TempoDwell()..aliasTol = 0.04;
      for (var r = 0.40; r <= 2.20; r += 0.001) {
        final hits = TempoDwell.aliasTargets
            .where((g) => (r - g).abs() / g < d.aliasTol)
            .length;
        expect(hits, lessThanOrEqualTo(1),
            reason: 'ratio ${r.toStringAsFixed(3)} matched $hits targets');
      }
    });

    test('an EXACT alias is still caught by the tight band', () {
      // The band absorbs estimator noise; it is not what identifies an alias.
      // A real 4:3 sits on 1.3333, not 8 % away from it.
      final d = TempoDwell()..aliasTol = 0.04;
      for (final g in TempoDwell.aliasTargets) {
        expect(d.aliasFor(g), g, reason: 'exact $g was not an alias');
        expect(d.aliasFor(g * 1.02), g, reason: '2 % off $g was not an alias');
      }
    });

    test('the nearest target wins, never the first in the list', () {
      final d = TempoDwell()..aliasTol = TempoDwell.kDefaultAliasTol;
      // 0.719 is nearer 0.75 (4.1 %) than 2/3 (7.8 %).
      expect(d.aliasFor(0.719), 0.75);
    });

    test('a remote value can reach the shipped 8 % again — the revert works',
        () {
      final d = TempoDwell()
        ..applyRemoteConfig(<String, dynamic>{'tdw_alias_tol': 0.08});
      expect(d.aliasTol, TempoDwell.kDefaultAliasTol);
      final clamped = TempoDwell()
        ..applyRemoteConfig(<String, dynamic>{'tdw_alias_tol': 5.0});
      expect(clamped.aliasTol, TempoDwell.kDefaultAliasTol);
    });
  });

  group('leg B — the guard must not protect its own first guess', () {
    test('the bootstrap commit is not earned', () {
      final d = TempoDwell()..earnedOnly = true;
      d.decide(candidateBpm: 181, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      expect(d.committedBpm, 181);
      // 130 against an unearned 181 gets the SHORT dwell, so it lands at
      // ~2.5 s rather than ~6 s.
      final at = _feed(d, 130, fromMs: _frameMs);
      expect(at, isNotNull);
      expect(at!, lessThan(3000), reason: 'the bootstrap kept alias cover');
    });

    test('a value that earned its place keeps the long dwell', () {
      // The protection is not removed, only withheld from a value that never
      // proved anything. This is the half that must NOT change.
      final d = TempoDwell()..earnedOnly = true;
      d.decide(candidateBpm: 90, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      _feed(d, 128, seconds: 20, fromMs: _frameMs); // 128 earns its place
      final at = _feed(d, 187, seconds: 20, fromMs: 21000); // 1.46x alias
      expect(at, isNotNull);
      expect(at!, greaterThanOrEqualTo(TempoDwell.kAliasDwellMs),
          reason: 'an earned commit lost its alias cover: $at ms');
    });

    test('with the flag off the bootstrap is protected, as today', () {
      final d = TempoDwell(); // earnedOnly false
      d.decide(candidateBpm: 181, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      final at = _feed(d, 130, fromMs: _frameMs);
      expect(at, isNotNull);
      expect(at!, greaterThanOrEqualTo(TempoDwell.kAliasDwellMs),
          reason: 'the flag changed nothing, or changed the wrong thing');
    });
  });

  group('leg C — the evidence must accumulate, not reset', () {
    /// One frame of 110 every [periodMs], 130 otherwise — the shape of the
    /// measure's own wobble in ecdfe899.
    int? wobbly(TempoDwell d, int periodMs, {int seconds = 60}) {
      int? at;
      d.decide(candidateBpm: 181, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      for (var t = _frameMs; t < seconds * 1000; t += _frameMs) {
        final phase = t % periodMs;
        final before = d.commits;
        d.decide(
            candidateBpm: phase < _frameMs ? 110.0 : 130.0,
            conf: 0.2,
            nowMs: t,
            floorGuardHolds: false);
        if (d.commits > before &&
            at == null &&
            (d.committedBpm - 130).abs() / 130 < 0.05) {
          at = t;
        }
      }
      return at;
    }

    test('today: one wobble inside the window and the window never closes', () {
      expect(wobbly(TempoDwell(), 2000), isNull,
          reason: 'the unbroken rule survived a wobble — then leg C has no '
              'fault to fix');
    });

    test('accumulating: the same stream commits, and at the same time '
        'whatever the wobble rate', () {
      // The point of the leg: the answer must not depend on how often the
      // estimator twitches, because that is the one thing we cannot measure.
      final times = <int?>[
        for (final p in <int>[500, 1000, 2000, 5000])
          wobbly(TempoDwell()..accumulate = true, p),
      ];
      expect(times.every((t) => t != null), isTrue, reason: '$times');
      final span = times.map((t) => t!).reduce((a, b) => a > b ? a : b) -
          times.map((t) => t!).reduce((a, b) => a < b ? a : b);
      expect(span, lessThan(200),
          reason: 'the commit time still depends on the wobble rate: $times');
    });

    test('the value committed is the MEDIAN, not the newest sample', () {
      // A RAMP, so the two answers always differ: over the window the newest
      // sample is the top of the ramp and the median is its middle. The first
      // version of this test sprinkled outliers instead, the commit happened to
      // land on a clean frame, median and newest agreed, and the test fell from
      // nothing (§14.-1).
      final d = TempoDwell()..accumulate = true;
      d.decide(candidateBpm: 181, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      var committedOn = 0.0;
      var newestAtCommit = 0.0;
      for (var t = _frameMs; t < 20000; t += _frameMs) {
        final before = d.commits;
        // 118 -> 132 over 6 s. The band stays clear of 181 * 0.75 = 135.75:
        // above that the change is under 25 % and the free-track branch takes
        // the frame and clears the window, so the ramp would never accumulate.
        final c = 118.0 + 14.0 * ((t % 6000) / 6000.0);
        d.decide(candidateBpm: c, conf: 0.2, nowMs: t, floorGuardHolds: false);
        if (d.commits > before && committedOn == 0.0) {
          committedOn = d.committedBpm;
          newestAtCommit = c;
        }
      }
      expect(committedOn, greaterThan(0), reason: 'nothing committed at all');
      expect((committedOn - newestAtCommit).abs(), greaterThan(4),
          reason: 'committed ${committedOn.toStringAsFixed(1)}, newest was '
              '${newestAtCommit.toStringAsFixed(1)} — the newest sample was '
              'written in');
      expect(committedOn, closeTo(125, 3),
          reason: 'the window median is ~125, committed '
              '${committedOn.toStringAsFixed(1)}');
    });

    test('a window that is two tempi, not one noisy one, does not commit', () {
      // BOTH candidates far from what is committed, or the free-track branch
      // takes every second frame and the window never fills — which is how the
      // first version of this test passed without testing anything.
      // 130 and 100 against a committed 181: neither is within 25 %, they are
      // 30 % apart from each other, and the median between them (~115) is a
      // tempo nothing played.
      final d = TempoDwell()..accumulate = true;
      d.decide(candidateBpm: 181, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      var committed = 0;
      for (var t = _frameMs; t < 30000; t += _frameMs) {
        final c = (t ~/ _frameMs).isEven ? 130.0 : 100.0;
        final before = d.commits;
        d.decide(candidateBpm: c, conf: 0.2, nowMs: t, floorGuardHolds: false);
        if (d.commits > before) committed++;
      }
      expect(committed, 0,
          reason: 'a window holding two tempi was read as evidence for the '
              'value halfway between them');
    });

    test('a wobbling stream cannot commit SOONER than a clean one', () {
      // The first version of the accumulating branch decided the window length
      // from the instantaneous candidate, so a wobble frame shortened it and
      // noisier material committed faster. Backwards, and this is the test.
      final clean = TempoDwell()..accumulate = true;
      clean.decide(
          candidateBpm: 181, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      final cleanAt = _feed(clean, 130, seconds: 30, fromMs: _frameMs);
      final noisyAt = wobbly(TempoDwell()..accumulate = true, 500);
      expect(cleanAt, isNotNull);
      expect(noisyAt, isNotNull);
      expect(noisyAt!, greaterThanOrEqualTo(cleanAt! - 100),
          reason: 'noisy $noisyAt committed before clean $cleanAt');
    });
  });

  group('what must not change', () {
    test('all flags off is the shipped rule, on the shipped material', () {
      // A clean 130 against a committed 181 commits after the 6 s alias dwell —
      // exactly as today. The legs are dark; this is the arm the field is on.
      final d = TempoDwell();
      d.decide(candidateBpm: 181, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      final at = _feed(d, 130, fromMs: _frameMs);
      expect(at, closeTo(TempoDwell.kAliasDwellMs, 60));
      expect(d.aliasTol, TempoDwell.kDefaultAliasTol);
      expect(d.earnedOnly, isFalse);
      expect(d.accumulate, isFalse);
    });

    test('a small change still tracks freely — pitch-bends stay live', () {
      final d = TempoDwell();
      d.decide(candidateBpm: 128, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      d.decide(candidateBpm: 132, conf: 0.2, nowMs: 21, floorGuardHolds: false);
      expect(d.committedBpm, 132);
      expect(d.holdFrames, 0);
    });

    test('a confident change bypasses the dwell in every arm', () {
      for (final d in <TempoDwell>[
        TempoDwell(),
        TempoDwell()
          ..aliasTol = 0.04
          ..earnedOnly = true
          ..accumulate = true,
      ]) {
        d.decide(candidateBpm: 181, conf: 0.9, nowMs: 0, floorGuardHolds: false);
        for (var t = 21; t < 60000; t += 21) {
          d.decide(
              candidateBpm: 130, conf: 0.9, nowMs: t, floorGuardHolds: false);
        }
        expect(d.bypasses, greaterThan(0));
        expect(d.committedBpm, 130);
      }
    });

    test('the floor guard still wins over everything', () {
      final d = TempoDwell()
        ..aliasTol = 0.04
        ..earnedOnly = true
        ..accumulate = true;
      d.decide(candidateBpm: 128, conf: 0.2, nowMs: 0, floorGuardHolds: false);
      for (var t = 21; t < 30000; t += 21) {
        d.decide(
            candidateBpm: 60, conf: 0.2, nowMs: t, floorGuardHolds: true);
      }
      expect(d.committedBpm, 128);
      expect(d.commits, 0);
    });
  });

  group('leg D — the committed value must keep its support', () {
    // Leg D only matters where the CHALLENGER cannot win: a steady challenger
    // commits after the ordinary dwell and there is nothing to back-stop. The
    // sessions that hold for minutes are exactly the ones where the candidate
    // wobbles, so every case here wobbles — 72..164, which is the range the
    // measure actually produced in c00fd771.
    /// A challenger that can never win: every value is more than 25 % from
    /// [committed] (so the free-track branch cannot take it) and consecutive
    /// values are more than 8 % apart (so the pending run cannot chain). That
    /// is the condition of every session that held for minutes — a steady
    /// challenger commits after the ordinary dwell and needs no back-stop.
    double wobble(int tMs, double committed, {bool above = false}) {
      const below = <double>[0.45, 0.70, 0.50, 0.65];
      const over = <double>[1.35, 1.62, 1.40, 1.55];
      final f = above ? over : below;
      return committed * f[(tMs ~/ 500) % f.length];
    }

    /// Runs with [committed] already in place and returns the ms of the first
    /// release, or null.
    int? release(
      TempoDwell d, {
      required double committed,
      required List<double> Function(int tMs) sources,
      int seconds = 60,
      bool above = false,
    }) {
      d.decide(
          candidateBpm: committed,
          conf: 0.2,
          nowMs: 0,
          floorGuardHolds: false,
          support: <double>[committed]);
      for (var t = _frameMs; t < seconds * 1000; t += _frameMs) {
        final before = d.releases;
        d.decide(
            candidateBpm: wobble(t, committed, above: above),
            conf: 0.2,
            nowMs: t,
            floorGuardHolds: false,
            support: sources(t));
        if (d.releases > before) return t;
      }
      return null;
    }

    test('off by default — today holds forever and says nothing', () {
      final d = TempoDwell();
      expect(d.releaseMs, 0);
      expect(
          release(d,
              committed: 208.1, sources: (_) => <double>[110, 107, 156.5]),
          isNull);
      expect(d.committedBpm, 208.1, reason: 'it let go with the flag off');
      expect(d.commits, 0, reason: 'the wobble was supposed to be unwinnable');
    });

    test('c00fd771 shape: nothing says 208, so 208 is let go', () {
      // 991 seconds of 208.1 BPM while the Dart detector said 106-133, the
      // native bank 156.5 and the measure 72-164. At 208 a beat is 288 ms,
      // under the 334 ms floor, so half the swaps were discarded as well.
      final d = TempoDwell()..releaseMs = 20000;
      final at = release(d,
          committed: 208.1, sources: (_) => <double>[72, 133, 156.5]);
      expect(at, isNotNull, reason: 'held a tempo nobody named');
      expect(at!, closeTo(20000, 100));
      expect(d.committedBpm, isNot(208.1));
    });

    test('56e1b34a shape: one source aliases, the others hold — NO release',
        () {
      // The regression the guard exists to prevent. The native bank sits on a
      // 1.46x alias while the measure and the Dart detector still say 128, so
      // the committed 128 keeps its backing. This is the case that forced the
      // support test to read the SOURCES: on the fused candidate alone these
      // two shapes are the same reading.
      final d = TempoDwell()..releaseMs = 20000;
      final at = release(d,
          committed: 128,
          sources: (_) => <double>[128, 127.5, 187],
          seconds: 120,
          above: true);
      expect(at, isNull, reason: 'released a value two sources still backed');
      expect(d.releases, 0);
    });

    test('274d1f9e shape: every held window supported — nothing happens', () {
      // 30 held windows, all 30 supported. The guard doing its job has to look
      // like a no-op, or the rule does not discriminate.
      final d = TempoDwell()..releaseMs = 20000;
      expect(
          release(d,
              committed: 128,
              sources: (_) => <double>[129, 127, 128.5],
              seconds: 120,
              above: true),
          isNull);
      expect(d.releases, 0);
    });

    test('a release clears the commitment, it does not crown the candidate',
        () {
      // Committing whatever was on screen when the timer expired would hand the
      // show to an accident of timing. After a release the next frame
      // BOOTSTRAPS — it is taken immediately, however far away it is — and the
      // first version of this test could not see the difference because the
      // value it fed was close enough to the crowned candidate to free-track
      // in anyway.
      final d = TempoDwell()..releaseMs = 20000;
      release(d, committed: 208.1, sources: (_) => <double>[95, 99, 101]);
      expect(d.releases, 1);
      expect(d.committedBpm, 0.0, reason: 'something was crowned on the way out');
      d.decide(
          candidateBpm: 60,
          conf: 0.2,
          nowMs: 60000,
          floorGuardHolds: false,
          support: <double>[60]);
      expect(d.committedBpm, 60,
          reason: 'a bootstrap had to dwell — then the commitment was not '
              'cleared, only replaced');
    });

    test('support that comes back resets the clock', () {
      // One agreeing frame means the value is not dead.
      final d = TempoDwell()..releaseMs = 20000;
      expect(
          release(d,
              committed: 128,
              sources: (t) =>
                  t % 15000 < _frameMs ? <double>[128] : <double>[187, 190],
              seconds: 60,
              above: true),
          isNull,
          reason: 'a living value was declared dead');
    });

    test('the fused candidate alone keeps a value alive while the sources are '
        'still silent', () {
      // The measure answers nothing for the first seconds of every session, and
      // the sources arrive as zeros. If backing were read from the sources
      // ONLY, every session would release at start-up. The candidate counts as
      // backing for exactly that reason.
      //
      // (The `v > 0` filter on the sources is NOT what saves this, and the
      // first version of this test claimed it was: a 0 is never within 8 % of a
      // positive committed value, so it cannot vote either way. The filter
      // stays as a guard against a negative sentinel, not as a mechanism.)
      final d = TempoDwell()..releaseMs = 20000;
      for (var t = 0; t < 60000; t += _frameMs) {
        d.decide(
            candidateBpm: 128,
            conf: 0.2,
            nowMs: t,
            floorGuardHolds: false,
            support: <double>[0, 0, 0]);
      }
      expect(d.releases, 0);
      expect(d.committedBpm, 128);
    });

    test('the window is clamped away from the dwell windows it backstops', () {
      final d = TempoDwell()
        ..applyRemoteConfig(<String, dynamic>{'tdw_release_ms': 100});
      expect(d.releaseMs, 5000,
          reason: 'a release shorter than a dwell would fight the dwell '
              'instead of backstopping it');
      final off = TempoDwell()
        ..applyRemoteConfig(<String, dynamic>{'tdw_release_ms': 0});
      expect(off.releaseMs, 0);
    });
  });

  group('Issue 36 — independent support and low clarity guards', () {
    test('tdw_support_sources_only: candidate does not back itself when support diverges', () {
      final d = TempoDwell()
        ..releaseMs = 20000
        ..supportSourcesOnly = true;

      // Until t < 20000, no release
      for (var t = 0; t < 20000; t += _frameMs) {
        d.decide(
          candidateBpm: 128,
          conf: 0.2,
          nowMs: t,
          floorGuardHolds: false,
          support: <double>[180, 180, 180],
        );
      }
      expect(d.releases, 0);

      // At t = 20000, 20s have elapsed without support -> release fires
      d.decide(
        candidateBpm: 128,
        conf: 0.2,
        nowMs: 20000,
        floorGuardHolds: false,
        support: <double>[180, 180, 180],
      );
      expect(d.releases, 1);
      expect(d.committedBpm, 0.0);
    });

    test('tdw_support_sources_only: floorGuardHolds prevents Leg D release even after timeout', () {
      final d = TempoDwell()
        ..releaseMs = 20000
        ..supportSourcesOnly = true;

      // 30 seconds of quiet breakdown where floorGuardHolds is true
      for (var t = 0; t < 30000; t += _frameMs) {
        d.decide(
          candidateBpm: 128,
          conf: 0.2,
          nowMs: t,
          floorGuardHolds: true,
          support: <double>[0, 0, 0],
        );
      }
      expect(d.releases, 0);
      expect(d.committedBpm, 128);
    });

    test('tdw_low_clar_mult: scales dwell time when clarity < 0.40', () {
      final d = TempoDwell()..lowClarMult = 2.0;

      // Bootstrap 128
      d.decide(candidateBpm: 128, conf: 0.2, nowMs: 0, floorGuardHolds: false);

      // Candidate 75 is a non-alias change (>25% shift: (128-75)/128 = 41.4%)
      // Plain dwell is 2500 ms. At low clarity (< 0.40) and mult = 2.0, dwell is 5000 ms.
      var committedAtMs = -1;
      for (var t = _frameMs; t <= 6000; t += _frameMs) {
        final out = d.decide(
          candidateBpm: 75,
          conf: 0.2,
          nowMs: t,
          floorGuardHolds: false,
          clarity: 0.30,
        );
        if (out == 75 && committedAtMs == -1) {
          committedAtMs = t;
        }
      }
      expect(committedAtMs, greaterThanOrEqualTo(5000));
    });

    test('remote config parses tdw_support_sources_only and tdw_low_clar_mult', () {
      final d = TempoDwell()
        ..applyRemoteConfig(<String, dynamic>{
          'tdw_support_sources_only': 1,
          'tdw_low_clar_mult': 2.5,
          'tdw_alias_require_dwell': 1,
        });
      expect(d.supportSourcesOnly, isTrue);
      expect(d.lowClarMult, 2.5);
      expect(d.aliasRequireDwell, isTrue);
    });

    test('aliasRequireDwell: off allows high-conf alias bypass; on enforces alias dwell', () {
      // 1. Off (default): high conf candidate at 3:2 alias immediately bypasses
      final off = TempoDwell();
      off.decide(candidateBpm: 120, conf: 0.8, nowMs: 0, floorGuardHolds: false);
      // Fused confidence is high (> 0.45)
      for (var t = 20; t <= 600; t += 20) {
        off.decide(candidateBpm: 120, conf: 0.8, nowMs: t, floorGuardHolds: false);
      }
      expect(off.confEma, greaterThanOrEqualTo(0.45));
      // Propose 3:2 alias (180 BPM, +50% jump)
      final outOff = off.decide(candidateBpm: 180, conf: 0.8, nowMs: 620, floorGuardHolds: false);
      expect(outOff, equals(180), reason: 'Bypass commits immediately when flag is off');
      expect(off.bypasses, equals(1));

      // 2. On: high conf candidate at 3:2 alias is held and must dwell
      final on = TempoDwell()..aliasRequireDwell = true;
      on.decide(candidateBpm: 120, conf: 0.8, nowMs: 0, floorGuardHolds: false);
      for (var t = 20; t <= 600; t += 20) {
        on.decide(candidateBpm: 120, conf: 0.8, nowMs: t, floorGuardHolds: false);
      }
      expect(on.confEma, greaterThanOrEqualTo(0.45));
      final outOn = on.decide(candidateBpm: 180, conf: 0.8, nowMs: 620, floorGuardHolds: false);
      expect(outOn, equals(120), reason: 'Alias is held at committed BPM despite high confidence');
      expect(on.bypasses, equals(0));
    });
  });
}

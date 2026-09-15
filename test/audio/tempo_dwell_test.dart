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
}

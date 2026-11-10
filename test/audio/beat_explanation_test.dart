import 'dart:math';

import 'package:crowd/audio/beat_explanation.dart';
import 'package:flutter_test/flutter_test.dart';

/// §6.5 in a module. Written to break it, not to confirm it.
BeatExplanation _on({Map<String, dynamic> cfg = const <String, dynamic>{}}) =>
    BeatExplanation()
      ..applyRemoteConfig(<String, dynamic>{'bex_enabled': 1, ...cfg});

List<int> _kick(double bpm, int seconds, {int fromUs = 0}) {
  final beat = (60000000 / bpm).round();
  return <int>[
    for (var k = 0; k * beat < seconds * 1000000; k++) fromUs + k * beat,
  ];
}

/// Kick on the beat, hat on the offbeat, with the strengths the real detector
/// reported on the golden trace: kick 0.833, hat 0.498. Equal counts, half a
/// period apart — position alone cannot say which is the beat, and the loudness
/// is what breaks the tie.
List<(int, double)> _kickAndHat(double bpm, int seconds) {
  final beat = (60000000 / bpm).round();
  final out = <(int, double)>[];
  for (var k = 0; k * beat < seconds * 1000000; k++) {
    out.add((k * beat, 0.833));
    out.add((k * beat + beat ~/ 2, 0.498));
  }
  return out;
}

BeatExplanationResult? _run(BeatExplanation e, List<int> ts) {
  for (final t in ts) {
    e.addAttack(t);
  }
  return e.best(ts.last);
}

BeatExplanationResult? _runW(BeatExplanation e, List<(int, double)> ts) {
  for (final (t, s) in ts) {
    e.addAttack(t, strength: s);
  }
  return e.best(ts.last.$1);
}

void main() {
  group('beat explanation', () {
    test('dark by default: it answers nothing until it is switched on', () {
      final e = BeatExplanation();
      for (final t in _kick(120, 10)) {
        e.addAttack(t);
      }
      expect(e.best(10000000), isNull);
      expect(e.enabled, isFalse);
      e.applyRemoteConfig(<String, dynamic>{'bex_enabled': 1});
      expect(e.best(10000000), isNotNull);
    });

    test('a clean kick at 120: the period is the beat and it explains all of it',
        () {
      final r = _run(_on(), _kick(120, 20))!;
      expect(r.bpm, closeTo(120, 2));
      expect(r.precision, 1.0);
      expect(r.score, greaterThan(0.9));
    });

    test('hi-hats on eighths: the SAME period, and half the attacks explained',
        () {
      // The whole point. Nothing here measures timbre; the hats end up between
      // the beats because that is where they are.
      final r = _runW(_on(), _kickAndHat(120, 20))!;
      expect(r.bpm, closeTo(120, 2),
          reason: '${r.bpm.toStringAsFixed(1)} bpm — the hats won');
      // 0.61, not 0.50: precision is weighted by strength since §6.5-h, and
      // the kicks carry more energy than the hats. The claim is unchanged —
      // the hats are NOT explained — only the unit is now energy rather than
      // event count.
      expect(r.precision, closeTo(0.61, 0.06),
          reason: 'precision ${r.precision}');
      // And the two materials are not told apart by score alone: 0.68 against
      // 1.00 is a difference, but the number that carries the meaning is
      // precision.
      expect(r.score, greaterThan(0.6));
    });

    test('the phase points at the kicks, not between them', () {
      final r = _runW(_on(), _kickAndHat(120, 20))!;
      // Kicks sit at multiples of 500 ms, hats at 250 ms offsets.
      final phase = r.phaseUs % 500000;
      final off = min(phase, 500000 - phase);
      expect(off, lessThan(40000),
          reason: 'phase ${r.phaseUs} us is ${off ~/ 1000} ms off the kick');
    });

    test('a held tone and applause score BELOW gridded music — and a rate '
        'cannot tell them apart', () {
      final rng = Random(3);
      List<int> poisson(double perSecond, int seconds) {
        final out = <int>[];
        for (var t = 0; t < seconds * 1000000; t += 10000) {
          if (rng.nextDouble() < perSecond / 100.0) out.add(t);
        }
        return out;
      }

      final held = _run(_on(), poisson(5.9, 20))!;
      final applause = _run(_on(), poisson(12, 20))!;
      final hats = _runW(_on(), _kickAndHat(120, 20))!;

      // 4 attacks/s is a grid, 12/s is not, and 5.9/s is not either. The
      // density guard sees 4 > 3 > 5.9 as one ordering and gets it exactly
      // backwards.
      // Measured: hats 0.640, held tone ~0.49, applause ~0.41. The ordering is
      // the claim; the MARGIN is the warning — 0.15 between gridded hats and a
      // held tone is what a trust threshold has to live inside, and it is not
      // much. Whoever sets that threshold sets it here, with hysteresis.
      expect(hats.score, greaterThan(held.score + 0.10),
          reason: 'hats ${hats.score}, held ${held.score}');
      expect(hats.score, greaterThan(applause.score + 0.15),
          reason: 'hats ${hats.score}, applause ${applause.score}');
      expect(held.score, lessThan(0.55));
      expect(applause.score, lessThan(0.5));
    });

    test('on the hi-hat case the RANGE decides, not the prior — every sigma '
        'picks the same tempo', () {
      // §6.5-a. This test exists because the first analysis of the prior was
      // wrong in an instructive way: it evaluated 240 BPM, which is outside
      // 40-220 and therefore is not a candidate the mechanism can pick. The
      // octave escape on this material is blocked by the RANGE.
      //
      // Measured: 0.55 through 2.0 all pick 120.25 BPM with score 0.640.
      final picks = <double>[];
      for (final sigma in <double>[0.55, 0.80, 1.10, 1.50, 2.00]) {
        final r = _runW(
          _on(cfg: <String, dynamic>{'bex_sigma': sigma}),
          _kickAndHat(120, 20),
        )!;
        picks.add(r.bpm);
      }
      for (final p in picks) {
        expect(p, closeTo(120, 2), reason: 'picks: $picks');
      }
    });

    test('the period is REFINED inside the candidate step — the grid is not '
        'the answer', () {
      // 128 log-spaced candidates over 40-220 BPM are 1.35 % apart, so the
      // nearest candidate is up to 0.67 % away from the truth and stays there:
      // a standing bias, exactly the kind we just took OUT of the tolerance
      // band. Measured before the fix: 120 read as 120.25 (+0.21 %), 140 as
      // 139.38 (-0.44 %).
      for (final bpm in <double>[120.0, 140.0, 137.0, 174.0]) {
        final r = _run(_on(), _kick(bpm, 20))!;
        final err = (r.bpm - bpm).abs() / bpm;
        expect(err, lessThan(0.001),
            reason: '$bpm read as ${r.bpm.toStringAsFixed(2)} '
                '(${(100 * (r.bpm - bpm) / bpm).toStringAsFixed(2)} %)');
      }
    });

    test('a refined period survives hi-hats: the offbeats do not drag it', () {
      final r = _runW(_on(), _kickAndHat(140, 20))!;
      expect((r.bpm - 140).abs() / 140, lessThan(0.001),
          reason: '${r.bpm.toStringAsFixed(2)} bpm');
      expect(r.precision, closeTo(0.62, 0.06));
    });

    test('a 3:2 error: weighting precision by strength is what catches it', () {
      // Session 59518c62 held 187.2 BPM for fifteen minutes against a real
      // ~125 — a 1.5x error, which no octave guard folds. The faster grid lives
      // on weak events, so judging a grid by the ENERGY it explains rather than
      // by the number of timestamps it touches is what refuses it.
      const span = 30000000;
      List<(int, double)> material(double weak) {
        final out = <(int, double)>[];
        const kickUs = 480000; // 125 BPM
        const fastUs = 320000; // 187.5 BPM
        for (var t = 0; t < span; t += kickUs) {
          out.add((t, 0.90));
        }
        for (var t = 0; t < span; t += fastUs) {
          final nearKick =
              (t % kickUs) < 40000 || (kickUs - (t % kickUs)) < 40000;
          if (!nearKick) out.add((t, weak));
        }
        out.sort((a, b) => a.$1.compareTo(b.$1));
        return out;
      }

      double pick(double weak, {required bool weighted}) {
        final e = _on(cfg: <String, dynamic>{'bex_weighted': weighted ? 1 : 0});
        for (final (t, s) in material(weak)) {
          e.addAttack(t, strength: s);
        }
        return e.best(span - 1)!.bpm;
      }

      // Weak off-beats: unweighted takes the 1.5x grid, weighted refuses it.
      expect(pick(0.30, weighted: false), closeTo(187.5, 3));
      expect(pick(0.30, weighted: true), closeTo(125, 3));
      expect(pick(0.45, weighted: true), closeTo(125, 3));
      // And the boundary, stated rather than hidden: when the off-beats carry
      // two thirds of the kick's energy, the faster grid explains most of the
      // music and the measure says so.
      expect(pick(0.60, weighted: true), closeTo(187.5, 3));
    });

    test('takeover: music takes it, a held tone and applause never do', () {
      // §6.5-f. The numbers in this test are the ones that chose the rule, and
      // the rule is stability PLUS a floor — stability alone lets a held tone
      // take over on 27 % of decisions, because decisions 250 ms apart inside
      // an 8 s window share 97 % of their events and are not independent.
      const decideUs = 250000;
      const spanUs = 30000000;

      ({int first, int share, double bpm}) run(List<(int, double)> ev) {
        final e = _on();
        var i = 0;
        var decisions = 0;
        var taken = 0;
        var first = -1;
        var bpm = 0.0;
        for (var t = 0; t < spanUs; t += decideUs) {
          while (i < ev.length && ev[i].$1 <= t) {
            e.addAttack(ev[i].$1, strength: ev[i].$2);
            i++;
          }
          final r = e.best(t);
          decisions++;
          if (r == null || !r.stable) continue;
          taken++;
          if (first < 0) first = decisions;
          bpm = r.bpm;
        }
        return (
          first: first,
          share: (100 * taken / decisions).round(),
          bpm: bpm
        );
      }

      List<(int, double)> kick(double bpm, {bool hats = false}) {
        final beat = (60000000 / bpm).round();
        return <(int, double)>[
          for (var k = 0; k * beat < spanUs; k++) ...<(int, double)>[
            (k * beat, 0.833),
            if (hats) (k * beat + beat ~/ 2, 0.498),
          ],
        ];
      }

      List<(int, double)> poisson(double perSec, int seed) {
        final rng = Random(seed);
        final out = <(int, double)>[];
        for (var t = 0; t < spanUs; t += 10000) {
          if (rng.nextDouble() < perSec / 100.0) {
            out.add((t, 0.3 + rng.nextDouble() * 0.5));
          }
        }
        return out;
      }

      final music = <String, ({int first, int share, double bpm})>{
        'click 120': run(kick(120)),
        'click 120 + hat': run(kick(120, hats: true)),
        'song 97.5': run(kick(97.5)),
        'song 160 + hat': run(kick(160, hats: true)),
      };
      music.forEach((name, r) {
        expect(r.first, greaterThan(0), reason: '$name never took over');
        // Within 5 s of decisions, and holding for most of the run.
        expect(r.first, lessThanOrEqualTo(20), reason: '$name took $r.first');
        expect(r.share, greaterThanOrEqualTo(75), reason: '$name share');
      });
      expect(music['song 97.5']!.bpm, closeTo(97.5, 1));
      expect(music['song 160 + hat']!.bpm, closeTo(160, 2));

      for (final seed in <int>[3, 9]) {
        final held = run(poisson(5.9, seed));
        expect(held.first, -1,
            reason: 'a held tone took over at decision ${held.first} '
                '(${held.bpm.toStringAsFixed(1)} bpm)');
      }
      final applause = run(poisson(12, 4));
      expect(applause.first, -1, reason: 'applause took over');
    });

    test('a tempo change inside the window: the newer material wins as it '
        'fills', () {
      final e = _on();
      for (final t in _kick(120, 12)) {
        e.addAttack(t);
      }
      expect(e.best(12000000)!.bpm, closeTo(120, 3));
      // 140 BPM from 12 s on. The window is 8 s, so by 20 s nothing of the old
      // tempo is left in it.
      for (final t in _kick(140, 9, fromUs: 12000000)) {
        e.addAttack(t);
      }
      expect(e.best(21000000)!.bpm, closeTo(140, 3));
    });

    test('too few events: silence, not a guess', () {
      final e = _on();
      e.addAttack(0);
      e.addAttack(500000);
      expect(e.best(500000), isNull);
      e.addAttack(1000000);
      e.addAttack(1500000);
      expect(e.best(1500000), isNotNull);
    });

    test('the window forgets, and reset forgets faster', () {
      final e = _on();
      for (final t in _kick(120, 20)) {
        e.addAttack(t);
      }
      expect(e.best(20000000), isNotNull);
      // Without new attacks, best(nowUs) evicts events older than the 8s window.
      expect(e.best(29000000), isNull,
          reason: 'stale events older than the window must be evicted by best(nowUs)');
      for (final t in _kick(120, 10, fromUs: 30000000)) {
        e.addAttack(t);
      }
      expect(e.best(39500000), isNotNull);
      e.reset();
      expect(e.best(39500000), isNull);
    });

    test('every remote key is clamped, and out-of-range values do not crash it',
        () {
      final e = _on(cfg: <String, dynamic>{
        'bex_window_ms': 999999,
        'bex_sigma': 99.0,
        'bex_tol_div': 1,
        'bex_min_events': 1,
      });
      for (final t in _kick(120, 30)) {
        e.addAttack(t);
      }
      final r = e.best(30000000);
      expect(r, isNotNull);
      // A tolerance divisor clamped to 6 is a wide gate, so the period may be
      // coarse — but it must still be a tempo, not a crash or a zero.
      expect(r!.bpm, greaterThan(BeatExplanation.kMinBpm - 1));
      expect(r.bpm, lessThan(BeatExplanation.kMaxBpm + 1));
    });

    test('the tempo range is a wall: nothing outside 40-220 can be picked', () {
      // 300 BPM material. The measure may explain it at 150, but it may never
      // report 300 — that is the range doing its job (§6.5-a).
      final r = _run(_on(), _kick(300, 20))!;
      expect(r.bpm, lessThanOrEqualTo(BeatExplanation.kMaxBpm));
      expect(r.bpm, greaterThanOrEqualTo(BeatExplanation.kMinBpm));
    });
  });
}

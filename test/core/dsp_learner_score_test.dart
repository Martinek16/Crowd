import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/core/dsp_learner.dart';

/// Builds a window list. [bpms] drives tempo stability; [yield_] sets
/// is_beat_pct so the beat yield lands on the requested value.
List<Map<String, dynamic>> _windows(List<double> bpms, {double yield_ = 1.0}) =>
    [
      for (final b in bpms)
        {'bpm': b, 'is_beat_pct': b <= 20 ? 0.0 : yield_ * b / 3600.0},
    ];

void main() {
  group('tempoStability', () {
    test('a rock-steady tempo scores 1.0', () {
      expect(tempoStabilityOf([124, 124, 124.5, 123.8, 124]), 1.0);
    });

    test('the field pathology — 186 <-> 110 flapping — scores near 0', () {
      final s = tempoStabilityOf([186, 110, 186, 110, 186, 110]);
      expect(s, lessThan(0.1));
    });

    test('one jump in a long steady run barely dents it', () {
      final s = tempoStabilityOf(
          [for (var i = 0; i < 20; i++) 124.0] + [186.0] + [186.0, 186.0]);
      expect(s, greaterThan(0.85));
    });

    test('windows without a tempo are skipped, not counted as jumps', () {
      // A silent gap in the middle must not be scored as two huge jumps.
      expect(tempoStabilityOf([124, 124, 0, 0, 124, 124]), 1.0);
    });

    test('no usable pairs is treated as stable, never as a failure', () {
      expect(tempoStabilityOf([]), 1.0);
      expect(tempoStabilityOf([124]), 1.0);
      expect(tempoStabilityOf([0, 0]), 1.0);
    });
  });

  group('beatYield', () {
    test('one beat event per real beat reads 1.0 at any tempo', () {
      for (final bpm in [80.0, 124.0, 186.0]) {
        expect(DspLearner.beatYield(_windows([bpm, bpm], yield_: 1.0)),
            closeTo(1.0, 1e-9));
      }
    });

    test('half the beats missed reads 0.5; a doubled grid reads 2.0', () {
      expect(DspLearner.beatYield(_windows([124, 124], yield_: 0.5)),
          closeTo(0.5, 1e-9));
      expect(DspLearner.beatYield(_windows([124, 124], yield_: 2.0)),
          closeTo(2.0, 1e-9));
    });

    test('no usable window is treated as nominal', () {
      expect(DspLearner.beatYield(const []), 1.0);
      expect(DspLearner.beatYield(_windows([0, 0])), 1.0);
    });
  });

  group('legacy sessionScore is blind — the reason for v2', () {
    test('a doubled, flapping session scores the same as a perfect one', () {
      // Both sessions: searching 2 %, freeze 0 — which is what the field
      // actually produces. The legacy score cannot separate them.
      final good = DspLearner.sessionScore(freezePct: 0.0, searchingPct: 0.02);
      final bad = DspLearner.sessionScore(freezePct: 0.002, searchingPct: 0.03);
      expect(good, greaterThan(97));
      expect(bad, greaterThan(97));
      expect((good - bad).abs(), lessThan(1.5),
          reason: 'legacy score has almost no dynamic range in the field');
    });
  });

  group('consistencyScore discriminates', () {
    double score({
      required double stability,
      required double yield_,
      double freeze = 0.0,
      double searching = 0.02,
    }) =>
        DspLearner.consistencyScore(
          freezePct: freeze,
          searchingPct: searching,
          tempoStability: stability,
          beatYield: yield_,
        );

    test('steady grid firing once per beat scores near 100', () {
      expect(score(stability: 1.0, yield_: 1.0), greaterThan(98));
    });

    test('the flapping doubled grid scores far lower', () {
      // stability ~0.05 and yield 2.0 — the measured field pathology.
      final bad = score(stability: 0.05, yield_: 2.0);
      final good = score(stability: 1.0, yield_: 1.0);
      expect(bad, lessThan(50));
      expect(good - bad, greaterThan(45),
          reason: 'v2 must have the dynamic range v1 lacks');
    });

    test('missing half the beats is penalised as much as doubling', () {
      expect(score(stability: 1.0, yield_: 0.5),
          closeTo(score(stability: 1.0, yield_: 1.5), 1e-9));
    });

    test('freeze and searching still count', () {
      expect(score(stability: 1.0, yield_: 1.0, freeze: 0.5, searching: 0.5),
          lessThan(score(stability: 1.0, yield_: 1.0)));
    });

    test('never leaves 0..100 even on garbage input', () {
      expect(score(stability: 5, yield_: -9, freeze: 9, searching: 9),
          inInclusiveRange(0.0, 100.0));
      expect(score(stability: -1, yield_: 99), inInclusiveRange(0.0, 100.0));
    });
  });

  group('phaseSpreadFrac', () {
    List<Map<String, dynamic>> win(
            List<(double bpm, double? sd, int n)> rows) =>
        [
          for (final r in rows)
            {'bpm': r.$1, 'goff_sd_ms': r.$2, 'goff_n': r.$3},
        ];

    test('spread is normalised to the beat, so the octave cannot game it', () {
      // 155 BPM -> 387 ms beat; 93 ms spread is 0.24 of a beat. The same
      // physical wander at half tempo must NOT read as half as bad.
      final fast = DspLearner.phaseSpreadFrac(win([(155.0, 96.8, 30)]));
      final slow = DspLearner.phaseSpreadFrac(win([(77.5, 193.5, 30)]));
      expect(fast, closeTo(0.25, 0.01));
      expect(slow, closeTo(0.25, 0.01));
    });

    test('weighted by sample count, not by window', () {
      // One busy clean window must outweigh one thin dirty one.
      final v = DspLearner.phaseSpreadFrac(
          win([(120.0, 25.0, 90), (120.0, 250.0, 3)]));
      expect(v, lessThan(0.1));
    });

    test('windows with too few samples or no tempo are skipped', () {
      expect(
          DspLearner.phaseSpreadFrac(
              win([(120.0, 250.0, 2), (0.0, 250.0, 50), (120.0, null, 50)])),
          isNull);
    });

    test('null when there is nothing to measure — never a made-up value', () {
      expect(DspLearner.phaseSpreadFrac(const []), isNull);
    });
  });

  group('consistencyScore phase term (v3)', () {
    double score({double? spread}) => DspLearner.consistencyScore(
          freezePct: 0.0,
          searchingPct: 0.02,
          tempoStability: 1.0,
          beatYield: 1.0,
          phaseSpreadFrac: spread,
        );

    test('omitting the term reproduces v2 exactly', () {
      expect(
          score(),
          closeTo(
              DspLearner.consistencyScore(
                freezePct: 0.0,
                searchingPct: 0.02,
                tempoStability: 1.0,
                beatYield: 1.0,
              ),
              1e-9));
    });

    test('a wandering swap phase is what v2 could not see', () {
      // Identical tempo stability, identical beat yield — only the phase
      // differs. This pair is the whole point of v3.
      final tight = score(spread: 0.02);
      final wandering = score(spread: 0.25);
      expect(tight, greaterThan(97));
      expect(tight - wandering, greaterThan(15));
    });

    test('spread beyond a quarter beat cannot score below zero', () {
      expect(score(spread: 5.0), score(spread: 0.25));
      expect(score(spread: 5.0), inInclusiveRange(0.0, 100.0));
    });

    test('a negative spread cannot buy extra points', () {
      expect(score(spread: -1.0), score(spread: 0.0));
    });

    test('the phase term is monotone', () {
      var prev = 101.0;
      for (var f = 0.0; f <= 0.30; f += 0.01) {
        final v = score(spread: f);
        expect(v, lessThanOrEqualTo(prev + 1e-9), reason: 'frac=$f');
        prev = v;
      }
    });
  });
}

double tempoStabilityOf(List<double> bpms) =>
    DspLearner.tempoStability(_windows(bpms));

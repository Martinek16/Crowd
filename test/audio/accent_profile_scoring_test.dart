import 'dart:math';

import 'package:crowd/audio/accent_profile.dart';
import 'package:flutter_test/flutter_test.dart';

// Preregistered before changing scoring: independent trials (not overlapping
// EMA frames), 6000 x 96 iid U[0,1) beats, seed 0xacc3, max-min <= 0.02.
// Count EVERY candidate's real gate before winner selection and holdMs.
// A constant input alone would give four zeros and miss the existing defect.
const trials = 6000;
const beatsPerTrial = 96;
const rateTolerance = 0.02;

/// Feeds [pattern] repeatedly and returns the verdict.
AccentProfile _run(List<double> pattern,
    {bool comparable = true, int beats = 96, double jitter = 0.0}) {
  final rng = Random(0x1234);
  final p = AccentProfile()
    ..applyRemoteConfig(<String, dynamic>{
      'ap_enabled': 1,
      if (comparable) 'ap_comparable': 1,
    });
  for (var b = 0; b < beats; b++) {
    final v = pattern[b % pattern.length] +
        (jitter == 0 ? 0 : (rng.nextDouble() - 0.5) * 2 * jitter);
    p.onBeat(accent: v < 0 ? 0 : v, nowMs: b * 500.0);
  }
  return p;
}

void main() {
  test('patternless input gives every cycle the same gate pass rate', () {
    final random = Random(0xacc3);
    final passes = {for (final n in kAccentCycles) n: 0};
    for (var trial = 0; trial < trials; trial++) {
      final profile = AccentProfile()
        ..applyRemoteConfig({'ap_enabled': 1, 'ap_comparable': 1})
        ..minBeats = beatsPerTrial;
      for (var beat = 0; beat < beatsPerTrial; beat++) {
        profile.onBeat(accent: random.nextDouble(), nowMs: beat * 500.0);
      }
      for (final n in kAccentCycles) {
        if (profile.candidatePasses(n)) passes[n] = passes[n]! + 1;
      }
    }
    final rates = {for (final n in kAccentCycles) n: passes[n]! / trials};
    // These rates are the measurement, not a claim about annotated music.
    // ignore: avoid_print
    print('iid uniform gate pass rates ($trials independent trials): $rates');
    expect(rates.values.reduce(max) - rates.values.reduce(min),
        lessThanOrEqualTo(rateTolerance), reason: '$rates');
  });

  // Removing the bias is only half the job. A gate that rejects noise evenly
  // AND rejects real music evenly is a module that says nothing, and the
  // patternless test alone cannot tell those apart.
  group('it still hears a real pattern', () {
    test('a kick on every third beat is found, and called 3 rather than 6', () {
      // 6 describes this material exactly as well as 3 does — it is 3 stated
      // twice — and the shorter description is the one the ear hears.
      final p = _run(<double>[1.0, 0.3, 0.3]);
      expect(p.cycle, 3, reason: 'contrast ${p.contrast}');
      expect(p.candidatePasses(3), isTrue);
    });

    test('a backbeat every other beat is found', () {
      final p = _run(<double>[1.0, 0.35]);
      expect(p.cycle, 2);
    });

    test('a bar-length pattern is found', () {
      // 1.0, 0.3, 0.3, 0.3 — unambiguously four. The first version of this
      // test used 1.0, 0.3, 0.6, 0.3, which is a real TWO as well (strong-weak
      // strong-weak at half the depth), and the module correctly refused to
      // settle on either. The material was ambiguous, not the module, and the
      // test was asserting my reading of it rather than a property.
      final p = _run(<double>[1.0, 0.3, 0.3, 0.3]);
      expect(p.cycle, 4, reason: 'contrast ${p.contrast}');
    });

    test('genuinely ambiguous material yields no verdict rather than a guess',
        () {
      // 1.0, 0.3, 0.6, 0.3 describes a two and a four equally well. A module
      // that picks one anyway would be inventing a downbeat, and a wrong
      // "which beat" is worse than none.
      final p = _run(<double>[1.0, 0.3, 0.6, 0.3]);
      expect(p.cycle, anyOf(0, 2), reason: 'contrast ${p.contrast}');
    });

    test('it survives real jitter on the accents', () {
      // A drummer is not a metronome and the mic is not a DI box.
      final p = _run(<double>[1.0, 0.3, 0.3], jitter: 0.15);
      expect(p.cycle, 3, reason: 'contrast ${p.contrast}');
    });

    test('flat material still yields no verdict at all', () {
      final p = _run(<double>[0.5, 0.5, 0.5, 0.5]);
      expect(p.cycle, 0);
    });

    test('the same pattern is found with the flag OFF too — the correction '
        'changes what counts as evidence, not what a pattern is', () {
      expect(_run(<double>[1.0, 0.3, 0.3], comparable: false).cycle, 3);
      expect(_run(<double>[1.0, 0.35], comparable: false).cycle, 2);
    });
  });

  // The cycle LENGTH is only half the verdict, and the half nobody notices
  // being wrong. If the slot labels rotate, the module reports the right cycle
  // and the wrong beat — the colour lands on the off-beat and looks exactly
  // like the failure this module exists to remove. A mutation that rotated the
  // grouping passed every other test in this file.
  group('and it names the RIGHT beat, not just the right cycle', () {
    test('phase is 0 on the loud beat and non-zero on the quiet ones', () {
      const pattern = <double>[1.0, 0.3, 0.3];
      final p = AccentProfile()
        ..applyRemoteConfig(<String, dynamic>{
          'ap_enabled': 1,
          'ap_comparable': 1,
        });
      var t = 0.0;
      for (var b = 0; b < 96; b++) {
        p.onBeat(accent: pattern[b % 3], nowMs: t);
        t += 500;
      }
      expect(p.cycle, 3, reason: 'no verdict to check the phase of');

      // Keep feeding, and check the phase reported right after each beat.
      final phaseAfter = <int, List<int>>{0: [], 1: [], 2: []};
      for (var b = 96; b < 96 + 30; b++) {
        p.onBeat(accent: pattern[b % 3], nowMs: t);
        t += 500;
        phaseAfter[b % 3]!.add(p.phase);
      }
      expect(phaseAfter[0]!.toSet(), <int>{0},
          reason: 'the loud beat did not report phase 0: ${phaseAfter[0]}');
      expect(phaseAfter[1]!.toSet().contains(0), isFalse,
          reason: 'a quiet beat reported itself as the accent');
      expect(phaseAfter[2]!.toSet().contains(0), isFalse);
    });

    test('and it finds the beat when the pattern arrives MID-SESSION', () {
      // From a cold start the retained window and the beat index happen to
      // agree, so a grouping bug is invisible: the verdict is adopted while
      // the two agree and the dwell then refuses every later, wrong one. The
      // window only disagrees once it is full, which is what a song change
      // looks like — and that is the case a light show is actually in.
      const pattern = <double>[1.0, 0.3, 0.3];
      final p = AccentProfile()
        ..applyRemoteConfig(<String, dynamic>{
          'ap_enabled': 1,
          'ap_comparable': 1,
        });
      var t = 0.0;
      for (var b = 0; b < 80; b++) {
        p.onBeat(accent: 0.5, nowMs: t);
        t += 500;
      }
      expect(p.cycle, 0, reason: 'flat material produced a verdict');
      for (var b = 0; b < 120; b++) {
        p.onBeat(accent: pattern[b % 3], nowMs: t);
        t += 500;
      }
      expect(p.cycle, 3, reason: 'the pattern was never found after the change');

      final phaseAfter = <int, List<int>>{0: [], 1: [], 2: []};
      for (var b = 120; b < 120 + 30; b++) {
        p.onBeat(accent: pattern[b % 3], nowMs: t);
        t += 500;
        phaseAfter[b % 3]!.add(p.phase);
      }
      expect(phaseAfter[0]!.toSet(), <int>{0},
          reason: 'the loud beat did not report phase 0: ${phaseAfter[0]}');
      expect(phaseAfter[1]!.toSet().contains(0), isFalse);
      expect(phaseAfter[2]!.toSet().contains(0), isFalse);
    });
  });
}

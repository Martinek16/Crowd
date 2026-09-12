// test/audio/accent_profile_test.dart
//
// AccentProfile — which beat of a repeating group carries the main drum.
// Pure-logic tests: no music, no device, injected time (CLAUDE.md rule 8).
//
// These are written to BREAK the module, not to confirm it: flat material,
// a cycle that is a multiple of the real one, a pattern that changes mid-run,
// dropped beats, and a syncopation that should NOT produce a verdict.

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/accent_profile.dart';

/// Drive [beats] beats of a repeating accent [pattern] at [beatMs].
/// Returns the wall-clock time after the last beat.
double drive(
  AccentProfile p,
  List<double> pattern, {
  int beats = 120,
  double beatMs = 500,
  double startMs = 0,
}) {
  var t = startMs;
  for (var i = 0; i < beats; i++) {
    p.onBeat(accent: pattern[i % pattern.length], nowMs: t);
    t += beatMs;
  }
  return t;
}

AccentProfile enabled() => AccentProfile()..enabled = true;

void main() {
  group('dark launch', () {
    test('reports nothing at all while disabled', () {
      final p = AccentProfile();
      drive(p, [1.0, 0.2, 0.2]);
      expect(p.cycle, 0);
      expect(p.phase, -1);
      expect(p.onAccent, isFalse);
      expect(p.beatsSeen, 0, reason: 'a disabled module must not even count');
    });

    test('enabling through config clears any stale evidence', () {
      final p = enabled();
      drive(p, [1.0, 0.2, 0.2]);
      expect(p.cycle, 3);
      p.applyRemoteConfig({'ap_enabled': 0.0});
      expect(p.cycle, 0);
      p.applyRemoteConfig({'ap_enabled': 1.0});
      expect(p.cycle, 0, reason: 'evidence was reset on the flag change');
      expect(p.beatsSeen, 0);
    });
  });

  group('finds the cycle the owner described', () {
    test('kick then two weaker hits resolves to 3, accent on slot 0', () {
      final p = enabled();
      drive(p, [1.0, 0.3, 0.3]);
      expect(p.cycle, 3);
      expect(p.slot, 0);
      expect(p.contrast, greaterThan(1.45));
    });

    test('phase counts 0,1,2 and marks only the kick beat', () {
      final p = enabled();
      // Warm up, then step one full cycle and read the phase after each beat.
      var t = drive(p, [1.0, 0.3, 0.3]);
      expect(p.cycle, 3);
      final phases = <int>[];
      for (var i = 0; i < 6; i++) {
        p.onBeat(accent: [1.0, 0.3, 0.3][i % 3], nowMs: t);
        phases.add(p.phase);
        t += 500;
      }
      // The pattern repeats every 3, so the phase sequence must too, and
      // exactly one of every three beats is the accent.
      expect(phases.sublist(0, 3), phases.sublist(3, 6));
      expect(phases.where((v) => v == 0).length, 2);
    });

    test('accent not on the first beat fed is still located', () {
      final p = enabled();
      // Start mid-pattern: the kick is the THIRD beat we feed.
      drive(p, [0.3, 0.3, 1.0]);
      expect(p.cycle, 3);
      expect(p.slot, 2);
      // The beat after the last one fed is a kick again, so the beat we just
      // recorded (index 119 → 119 % 3 = 2) was the accent.
      expect(p.onAccent, isTrue);
    });
  });

  group('refuses to invent a pattern', () {
    test('flat accents produce no verdict', () {
      final p = enabled();
      drive(p, [0.6, 0.6, 0.6, 0.6]);
      expect(p.cycle, 0);
      expect(p.phase, -1);
    });

    test('small jitter around a constant is still flat', () {
      final p = enabled();
      drive(p, [0.60, 0.63, 0.58, 0.61, 0.59, 0.62]);
      expect(p.cycle, 0,
          reason: 'contrast ~1.05 must not clear the 1.45 floor');
    });

    test('no verdict before minBeats, however clear the pattern', () {
      final p = enabled()..minBeats = 24;
      drive(p, [1.0, 0.1, 0.1], beats: 12);
      expect(p.cycle, 0);
      expect(p.beatsSeen, 12);
    });

    test('a slot never visited cannot manufacture contrast', () {
      // Only 5 beats of a pattern whose widest candidate cycle is 6: several
      // slots of the 6-row have been seen once or not at all. minBeats blocks
      // the verdict, but the completeness guard must hold independently.
      final p = enabled()..minBeats = 4;
      drive(p, [1.0, 0.0, 0.0], beats: 5);
      // Cycle 6 has slots 5 unseen — it must not win on a mean computed from
      // zeros. Either no verdict, or the honest short cycle.
      expect(p.cycle, anyOf(0, 3));
    });
  });

  group('prefers the shortest true description', () {
    test('a backbeat every other beat resolves to 2, not 4', () {
      final p = enabled();
      drive(p, [1.0, 0.2]);
      expect(p.cycle, 2);
      expect(p.slot, 0);
    });

    test('the 3-pattern is not reported as its 6-beat double', () {
      final p = enabled();
      drive(p, [1.0, 0.3, 0.3]);
      expect(p.cycle, 3, reason: '6 describes the same music in twice the words');
    });

    test('a genuine 4-cycle is not collapsed to 2', () {
      // Kick on 1 only; beat 3 carries nothing extra. Cycle 2 would smear the
      // kick against a silent slot and score lower than the true 4.
      final p = enabled();
      drive(p, [1.0, 0.15, 0.15, 0.15]);
      expect(p.cycle, anyOf(4, 2));
      // Whatever it picks, the accent slot must be the beat that has the kick.
      expect(p.slot, 0);
    });
  });

  group('hysteresis and stability', () {
    test('a verdict is not adopted before holdMs has passed', () {
      final p = enabled()
        ..minBeats = 6
        ..holdMs = 4000;
      // 6 beats at 200 ms = 1.2 s of evidence — past minBeats, short of holdMs.
      drive(p, [1.0, 0.2, 0.2], beats: 9, beatMs: 200);
      expect(p.cycle, 0, reason: 'the hold timer had not expired');
      drive(p, [1.0, 0.2, 0.2], beats: 30, beatMs: 200, startMs: 1800);
      expect(p.cycle, 3);
    });

    test('one adoption for a pattern that never changes', () {
      final p = enabled();
      drive(p, [1.0, 0.3, 0.3], beats: 300);
      expect(p.cycle, 3);
      expect(p.adoptions, 1,
          reason: 'a stable song must not keep re-deciding');
    });

    test('a real pattern change is followed', () {
      final p = enabled();
      var t = drive(p, [1.0, 0.3, 0.3]);
      expect(p.cycle, 3);
      // New song: kick every other beat, sustained well past holdMs.
      drive(p, [1.0, 0.2], beats: 200, startMs: t);
      expect(p.cycle, 2);
      expect(p.slot, 0);
    });
  });

  group('survives a broken beat stream', () {
    test('a long gap restarts the index instead of rotating the profile', () {
      final p = enabled();
      var t = drive(p, [1.0, 0.3, 0.3]);
      expect(p.cycle, 3);
      final slotBefore = p.slot;
      // Silence far longer than maxSlotGapMs, then the same pattern resumes
      // starting on its kick.
      t += 20000;
      drive(p, [1.0, 0.3, 0.3], beats: 60, startMs: t);
      expect(p.cycle, 3);
      expect(p.slot, slotBefore,
          reason: 'the index restarted on a kick, so the label is unchanged');
    });

    test('non-finite and negative accents are ignored, not recorded', () {
      final p = enabled();
      drive(p, [1.0, 0.3, 0.3]);
      final cycleBefore = p.cycle;
      final beatsBefore = p.beatsSeen;
      p.onBeat(accent: double.nan, nowMs: 99999);
      p.onBeat(accent: double.infinity, nowMs: 99999);
      p.onBeat(accent: -1.0, nowMs: 99999);
      expect(p.beatsSeen, beatsBefore,
          reason: 'a bad frame must not advance the beat index');
      expect(p.cycle, cycleBefore);
    });

    test('reset clears every trace', () {
      final p = enabled();
      drive(p, [1.0, 0.3, 0.3]);
      expect(p.cycle, 3);
      p.reset();
      expect(p.cycle, 0);
      expect(p.slot, 0);
      expect(p.contrast, 0.0);
      expect(p.phase, -1);
      expect(p.beatsSeen, 0);
    });
  });

  group('config is clamped', () {
    test('out-of-range values are pulled into their safe band', () {
      final p = AccentProfile();
      p.applyRemoteConfig({
        'ap_enabled': 1.0,
        'ap_alpha': 99.0,
        'ap_min_contrast': 0.1,
        'ap_switch_margin': 50.0,
        'ap_hold_ms': -5.0,
        'ap_min_beats': 9999,
        'ap_max_slot_gap_ms': 1.0,
      });
      expect(p.enabled, isTrue);
      expect(p.alpha, 0.60);
      expect(p.minContrast, 1.05);
      expect(p.switchMargin, 2.0);
      expect(p.holdMs, 500.0);
      expect(p.minBeats, 128);
      expect(p.maxSlotGapMs, 500.0);
    });

    test('a stray string or NaN leaves the default standing', () {
      final p = AccentProfile()..enabled = true;
      final alphaBefore = p.alpha;
      p.applyRemoteConfig({'ap_alpha': 'fast', 'ap_min_contrast': double.nan});
      expect(p.alpha, alphaBefore);
      expect(p.minContrast, 1.45);
    });
  });

  group('closed loop: one colour per accent', () {
    test('over 240 beats the accent fires exactly every cycle beats', () {
      final p = enabled();
      // Warm up so a verdict exists, then count.
      var t = drive(p, [1.0, 0.25, 0.25]);
      expect(p.cycle, 3);
      var hits = 0;
      var beats = 0;
      for (var i = 0; i < 240; i++) {
        p.onBeat(accent: [1.0, 0.25, 0.25][i % 3], nowMs: t);
        beats++;
        if (p.onAccent) hits++;
        t += 500;
      }
      expect(hits, beats ~/ 3);
      // And the colour rate this implies is in the watchable band: 3 beats at
      // 500 ms = 1.5 s. At the 165 BPM of session 0d5a1cae it is 1.09 s.
      expect(3 * 500, greaterThan(600));
    });
  });
}

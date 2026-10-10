import os

with open('test/audio/beat_clock_test.dart', 'r', encoding='utf-8') as f:
    text = f.read()

# Append before the last brace
insertion_point = text.rfind('}')

test_code = """
  group('bc_phase_anchor', () {
    test('legacy allows half-beat to drift the clock', () {
      final clock = BeatClock()..applyRemoteConfig({'bc_phase_anchor': 0.0});
      
      // First lock the clock at 120 bpm
      for (var i = 0; i < 200; i++) {
        final onBeat = (i % 25) == 0;
        clock.update(
          dtMs: 20,
          onsetStrength: onBeat ? 0.9 : 0.0,
          nativeIsBeat: onBeat,
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: i * 20,
        );
      }
      expect(clock.confidence, BeatConfidence.locked);
      
      final phaseAtLock = clock.phase;
      
      // Now feed strong onsets exactly at the half-beat (phase ~0.5)
      for (var i = 200; i < 400; i++) {
        final halfBeat = (i % 25) == 12; // halfway
        clock.update(
          dtMs: 20,
          onsetStrength: halfBeat ? 0.9 : 0.0,
          nativeIsBeat: false, // native does NOT agree it's a beat
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: i * 20,
        );
      }
      
      // In legacy, the phase should have drifted away from the original lock.
      // E.g. off by at least 0.2
      final phaseDrift = (clock.phase - phaseAtLock).abs();
      expect(phaseDrift, greaterThan(0.2));
    });

    test('anchor heavily penalizes half-beat shift', () {
      final clock = BeatClock()..applyRemoteConfig({'bc_phase_anchor': 1.0});
      
      // First lock the clock at 120 bpm
      for (var i = 0; i < 200; i++) {
        final onBeat = (i % 25) == 0;
        clock.update(
          dtMs: 20,
          onsetStrength: onBeat ? 0.9 : 0.0,
          nativeIsBeat: onBeat,
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: i * 20,
        );
      }
      expect(clock.confidence, BeatConfidence.locked);
      
      final phaseAtLock = clock.phase;
      
      // Now feed strong onsets exactly at the half-beat, but NOT enough to 
      // trigger the transient guard promotion. E.g. 2 times. Or just 
      // observe that it doesn't drift immediately.
      for (var i = 200; i < 240; i++) {
        final halfBeat = (i % 25) == 12; // halfway
        clock.update(
          dtMs: 20,
          onsetStrength: halfBeat ? 0.9 : 0.0,
          nativeIsBeat: false,
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: i * 20,
        );
      }
      
      // The anchor should prevent it from moving much
      final phaseDrift = (clock.phase - phaseAtLock).abs();
      expect(phaseDrift, lessThan(0.05));
    });
  });
"""

text = text[:insertion_point] + test_code + text[insertion_point:]

with open('test/audio/beat_clock_test.dart', 'w', encoding='utf-8') as f:
    f.write(text)
print("Done appending test!")

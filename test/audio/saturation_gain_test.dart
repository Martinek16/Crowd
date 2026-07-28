import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';

double _mult({
  bool enabled = true,
  bool saturating = true,
  double msSinceOnset = 0,
  double maxHoldMs = 4000,
  double mult = 0.5,
}) =>
    AudioAnalyzer.saturationGainMult(
      enabled: enabled,
      saturating: saturating,
      msSinceOnset: msSinceOnset,
      maxHoldMs: maxHoldMs,
      mult: mult,
    );

void main() {
  group('saturationGainMult — flag off / not saturating', () {
    test('disabled is always 1.0 no matter how saturated', () {
      expect(_mult(enabled: false, msSinceOnset: 0), 1.0);
      expect(_mult(enabled: false, msSinceOnset: 999999), 1.0);
    });

    test('not saturating is always 1.0', () {
      expect(_mult(saturating: false), 1.0);
    });
  });

  group('saturationGainMult — time bound', () {
    test('applies the reduced gain right after onset', () {
      expect(_mult(msSinceOnset: 0), 0.5);
      expect(_mult(msSinceOnset: 3999), 0.5);
    });

    test('RELEASES at the bound even while still saturating', () {
      // Regression 2026-07-28. With a speaker close to the phone AutoGain sits
      // at its floor for the WHOLE session, so saturation is chronic, not
      // transient. An unbounded cut left BeatClock permanently unable to
      // correct its phase and the grid drifted late/early — the exact "lags or
      // rushes" symptom. A flattened peak is still better evidence than none.
      expect(_mult(msSinceOnset: 4000), 1.0);
      expect(_mult(msSinceOnset: 60000), 1.0);
      expect(_mult(msSinceOnset: 3600000), 1.0);
    });

    test('a longer bound holds the cut longer', () {
      expect(_mult(msSinceOnset: 8000, maxHoldMs: 20000), 0.5);
      expect(_mult(msSinceOnset: 20000, maxHoldMs: 20000), 1.0);
    });

    test('maxHoldMs 0 disables the bound (unbounded legacy behaviour)', () {
      expect(_mult(msSinceOnset: 999999, maxHoldMs: 0), 0.5);
    });

    test('the multiplier value is passed through untouched', () {
      expect(_mult(mult: 0.2), 0.2);
      expect(_mult(mult: 1.0), 1.0);
    });
  });
}

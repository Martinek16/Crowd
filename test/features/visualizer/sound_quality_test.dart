import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/sound_quality.dart';

void main() {
  group('soundQualityTier', () {
    test('classifies clear good / mid / bad with default thresholds', () {
      expect(soundQualityTier(0.9), SoundQualityTier.good);
      expect(soundQualityTier(0.45), SoundQualityTier.mid);
      expect(soundQualityTier(0.1), SoundQualityTier.bad);
    });

    test('good boundary is inclusive, bad boundary is exclusive', () {
      // q == good -> good; just below -> mid.
      expect(soundQualityTier(0.6), SoundQualityTier.good);
      expect(soundQualityTier(0.599), SoundQualityTier.mid);
      // q == bad -> mid; just below -> bad.
      expect(soundQualityTier(0.3), SoundQualityTier.mid);
      expect(soundQualityTier(0.299), SoundQualityTier.bad);
    });

    test('extremes clamp to the end tiers', () {
      expect(soundQualityTier(0.0), SoundQualityTier.bad);
      expect(soundQualityTier(1.0), SoundQualityTier.good);
    });

    test('honours custom thresholds', () {
      expect(soundQualityTier(0.5, good: 0.8, bad: 0.4), SoundQualityTier.mid);
      expect(soundQualityTier(0.85, good: 0.8, bad: 0.4), SoundQualityTier.good);
      expect(soundQualityTier(0.3, good: 0.8, bad: 0.4), SoundQualityTier.bad);
    });

    test('degenerate thresholds (good == bad) collapse the mid tier', () {
      expect(soundQualityTier(0.5, good: 0.5, bad: 0.5), SoundQualityTier.good);
      expect(soundQualityTier(0.49, good: 0.5, bad: 0.5), SoundQualityTier.bad);
    });
  });

  group('soundQuality (rms loudness fold)', () {
    test('loud signal passes base through (health saturates)', () {
      // rms 0.15 >> rmsHigh 0.09 -> health 1.0 -> base unchanged.
      expect(soundQuality(0.85, 0.15), closeTo(0.85, 1e-9));
    });

    test('signal at/below rmsLow starves the verdict to ~0', () {
      expect(soundQuality(0.85, 0.04), closeTo(0.0, 1e-9));
      expect(soundQuality(0.85, 0.01), closeTo(0.0, 1e-9));
    });

    test('mid-range loudness scales the base down proportionally', () {
      // rms 0.065 -> health 0.5 -> 0.85 * 0.5 = 0.425 (field: 50% vol @ 2 m).
      expect(soundQuality(0.85, 0.065), closeTo(0.425, 1e-9));
    });

    test('the frozen 50%-volume case drops out of the good tier', () {
      // Clarity pinned high but quiet -> icon must NOT read good.
      final q = soundQuality(0.85, 0.05);
      expect(q, lessThan(0.6));
      expect(soundQualityTier(q), isNot(SoundQualityTier.good));
    });

    test('base is clamped before folding', () {
      expect(soundQuality(1.5, 0.15), closeTo(1.0, 1e-9));
      expect(soundQuality(-0.2, 0.15), closeTo(0.0, 1e-9));
    });

    test('degenerate range disables the fold', () {
      expect(soundQuality(0.7, 0.0, rmsLow: 0.05, rmsHigh: 0.05),
          closeTo(0.7, 1e-9));
    });
  });
}

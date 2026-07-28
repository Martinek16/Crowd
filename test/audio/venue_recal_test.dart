import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/venue_calibrator.dart';

const _dt = 33.0;

/// Feeds [frames] frames of [rms] (alternating with [rms2] when given),
/// starting at frame index [t0]. Returns the next frame index.
int _feed(VenueCalibrator c, int t0, int frames, double rms, {double? rms2}) {
  for (var i = 0; i < frames; i++) {
    final v = (rms2 != null && i.isOdd) ? rms2 : rms;
    c.process(v, nowMs: (t0 + i) * _dt);
  }
  return t0 + frames;
}

/// Startup with music already playing → unreliable calibration.
VenueCalibrator _unreliableStart({Map<String, dynamic>? cfg}) {
  final c = VenueCalibrator();
  if (cfg != null) c.applyRemoteConfig(cfg);
  _feed(c, 0, 150, 0.20);
  expect(c.isCalibrated, isTrue);
  expect(c.isCalibrationReliable, isFalse);
  return c;
}

void main() {
  group('VenueCalibrator quiet-window recal — dark launch', () {
    test('flag off: recalNoiseFloor stays null through a real break', () {
      final c = _unreliableStart();
      var t = 150;
      t = _feed(c, t, 600, 0.20, rms2: 0.15); // music
      _feed(c, t, 400, 0.003, rms2: 0.005);   // 13 s true break
      expect(c.recalNoiseFloor, isNull);
    });

    test('reliable startup: recal path inert even when enabled', () {
      final c = VenueCalibrator()
        ..applyRemoteConfig({'vcal_recal_enabled': 1});
      var t = _feed(c, 0, 150, 0.005); // quiet startup → reliable calibration
      expect(c.isCalibrationReliable, isTrue);
      _feed(c, t, 400, 0.003);
      expect(c.recalNoiseFloor, isNull);
    });
  });

  group('VenueCalibrator quiet-window recal — convergence', () {
    test('app started mid-music, break later → nf converges to true ambient',
        () {
      final c = _unreliableStart(cfg: {'vcal_recal_enabled': 1});
      var t = 150;
      // ~1 min of music. rms stays above the quiet threshold the whole time.
      t = _feed(c, t, 2000, 0.20, rms2: 0.15);
      expect(c.recalNoiseFloor, isNull, reason: 'music must never qualify');

      // A real break: ambient rms 0.003/0.005. Track the floor per frame so
      // each completed window's step is bounded and monotonic.
      double? prev;
      var maxStep = 0.0;
      for (var i = 0; i < 400; i++) {
        c.process(i.isOdd ? 0.005 : 0.003, nowMs: (t + i) * _dt);
        final f = c.recalNoiseFloor;
        if (f != null && prev != null) {
          final d = (f - prev).abs();
          if (d > maxStep) maxStep = d;
          expect(f, lessThanOrEqualTo(prev),
              reason: 'floor must fall monotonically toward quiet ambient');
        }
        if (f != null) prev = f;
      }
      // p80 of {0.003, 0.005} = 0.005 → target 0.005·1.25 = 0.00625.
      expect(prev, isNotNull);
      expect(prev, closeTo(0.00625, 1e-9));
      // Default max step 0.005 per completed window.
      expect(maxStep, lessThanOrEqualTo(0.005 + 1e-12));
      // First landed value must be one bounded step from the 0.015 seed the
      // session was running on — not a jump to the target.
      // (0.015 − 0.005 = 0.010 first, then 0.00625.)
    });

    test('first window steps from the 0.015 fallback seed, bounded', () {
      final c = _unreliableStart(cfg: {
        'vcal_recal_enabled': 1,
        'vcal_recal_max_step': 0.0001, // clamps up to 0.0005
      });
      _feed(c, 150, 120, 0.004); // ~4 s quiet → at least one window
      final f = c.recalNoiseFloor;
      expect(f, isNotNull);
      // Seed 0.015, max step clamped to 0.0005 → after n windows the floor is
      // 0.015 − n·0.0005; a single window can never exceed the clamp.
      expect(f, greaterThanOrEqualTo(0.015 - 2 * 0.0005 - 1e-12));
      expect(f, lessThan(0.015));
    });
  });

  group('VenueCalibrator quiet-window recal — guards', () {
    test('brief dips below the min-silence window never trigger', () {
      final c = _unreliableStart(cfg: {'vcal_recal_enabled': 1});
      var t = 150;
      // 1.5 s dips (< 2000 ms default) separated by music.
      for (var burst = 0; burst < 6; burst++) {
        t = _feed(c, t, 45, 0.004); // 1.485 s quiet
        t = _feed(c, t, 60, 0.20);  // music resets the streak
      }
      expect(c.recalNoiseFloor, isNull);
    });

    test('a single loud frame restarts the quiet streak', () {
      final c = _unreliableStart(cfg: {'vcal_recal_enabled': 1});
      var t = 150;
      t = _feed(c, t, 57, 0.004);  // 1.88 s quiet
      t = _feed(c, t, 1, 0.30);    // clap
      _feed(c, t, 57, 0.004);      // 1.88 s quiet again
      expect(c.recalNoiseFloor, isNull);
    });

    test('vcal_recal_min_silence_ms clamps at 500 ms', () {
      final c = _unreliableStart(cfg: {
        'vcal_recal_enabled': 1,
        'vcal_recal_min_silence_ms': 1, // → 500
      });
      // 400 ms quiet: below even the clamped minimum → nothing.
      var t = _feed(c, 150, 12, 0.004);
      expect(c.recalNoiseFloor, isNull);
      t = _feed(c, t, 30, 0.20); // reset streak
      // 700 ms quiet (21 samples ≥ the 20-sample floor) → window completes.
      _feed(c, t, 22, 0.004);
      expect(c.recalNoiseFloor, isNotNull);
    });

    test('reset clears the recal state', () {
      final c = _unreliableStart(cfg: {'vcal_recal_enabled': 1});
      _feed(c, 150, 200, 0.004);
      expect(c.recalNoiseFloor, isNotNull);
      c.reset();
      expect(c.recalNoiseFloor, isNull);
    });
  });
}

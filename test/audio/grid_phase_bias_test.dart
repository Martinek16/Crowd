import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/grid_phase_bias.dart';

GridPhaseBias _enabled({Map<String, dynamic> extra = const {}}) {
  final b = GridPhaseBias();
  b.applyRemoteConfig({'bc_bias_enabled': 1, ...extra});
  return b;
}

/// Feeds [n] identical samples so the EMA converges onto [goff].
void _feed(GridPhaseBias b, double goff, {int n = 30}) {
  for (var i = 0; i < n; i++) {
    b.addSample(goff);
  }
}

void main() {
  group('GridPhaseBias', () {
    test('disabled by default — zero step even with samples', () {
      final b = GridPhaseBias();
      _feed(b, -80.0);
      expect(b.enabled, isFalse);
      expect(
          b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 1000, locked: true), 0.0);
    });

    test('below min samples — zero step', () {
      final b = _enabled(extra: {'bc_bias_min_samples': 4});
      b.addSample(-80.0);
      b.addSample(-80.0);
      expect(
          b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 1000, locked: true), 0.0);
    });

    test('not locked — zero step', () {
      final b = _enabled();
      _feed(b, -80.0);
      expect(b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 1000, locked: false),
          0.0);
    });

    test('grid-early (negative goff) retards phase, clamped per beat', () {
      // alpha 0.5 + 30 identical samples -> ema ~= -80 exactly.
      final b = _enabled(extra: {'bc_bias_ema_alpha': 0.5});
      _feed(b, -80.0);
      // gain 0.1 * -80 = -8 ms -> clamped to max step -6 ms/beat.
      final step =
          b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 1000, locked: true);
      expect(step, closeTo(-6.0 / 500.0 * (50.0 / 500.0), 1e-9));
    });

    test('grid-late (positive goff) advances phase proportionally', () {
      final b = _enabled(extra: {'bc_bias_ema_alpha': 0.5});
      _feed(b, 30.0);
      // gain 0.1 * 30 = 3 ms/beat, under the 6 ms clamp.
      final step =
          b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 1000, locked: true);
      expect(step, closeTo(3.0 / 500.0 * (50.0 / 500.0), 1e-9));
    });

    test('ema magnitude clamped to bc_bias_max_ms', () {
      final b = _enabled(
          extra: {'bc_bias_ema_alpha': 0.5, 'bc_bias_max_ms': 50.0});
      _feed(b, -300.0);
      expect(b.emaGoff, closeTo(-50.0, 1e-9));
    });

    test('non-finite and >400 ms samples rejected', () {
      final b = _enabled();
      b.addSample(double.nan);
      b.addSample(double.infinity);
      b.addSample(500.0);
      b.addSample(-401.0);
      expect(b.sampleCount, 0);
      expect(b.emaGoff, isNull);
    });

    test('stale samples freeze the correction; a new sample revives it', () {
      final b = _enabled(
          extra: {'bc_bias_ema_alpha': 0.5, 'bc_bias_stale_ms': 4000.0});
      _feed(b, -30.0);
      // First step stamps the pending samples at t=1000.
      expect(b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 1000, locked: true),
          isNot(0.0));
      // Within the window: still active.
      expect(b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 4900, locked: true),
          isNot(0.0));
      // Beyond it: frozen.
      expect(b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 5100, locked: true),
          0.0);
      // Fresh sample stamps at the next step and reactivates.
      b.addSample(-30.0);
      expect(b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 5200, locked: true),
          isNot(0.0));
    });

    test('reset clears evidence', () {
      final b = _enabled(extra: {'bc_bias_ema_alpha': 0.5});
      _feed(b, -30.0);
      b.reset();
      expect(b.emaGoff, isNull);
      expect(b.sampleCount, 0);
      expect(
          b.phaseStep(dtMs: 50, periodMs: 500, nowMs: 1000, locked: true), 0.0);
    });

    test('closed loop converges a -80 ms grid-early bias without overshoot',
        () {
      final b = _enabled(); // defaults: gain 0.1, alpha 0.05, max step 6
      const periodMs = 500.0;
      var goff = -80.0;
      var t = 0.0;
      for (var beat = 0; beat < 150; beat++) {
        b.addSample(goff);
        // One whole beat in one step call: fraction * period = ms shift.
        final frac = b.phaseStep(
            dtMs: periodMs, periodMs: periodMs, nowMs: t, locked: true);
        final perBeatMs = frac * periodMs;
        // Phase advance moves the beat earlier -> reduces a positive goff,
        // so the measured offset evolves as goff -= perBeatMs.
        goff -= perBeatMs;
        expect(goff, lessThanOrEqualTo(2.0),
            reason: 'no overshoot past the target (beat $beat)');
        t += periodMs;
      }
      expect(goff.abs(), lessThan(5.0),
          reason: 'converged near zero after 150 beats');
    });
  });
}

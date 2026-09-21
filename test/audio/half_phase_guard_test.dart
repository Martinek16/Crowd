import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/half_phase_guard.dart';

/// Drives the guard for [beats] beats at [periodMs], placing an onset of
/// [onGrid] at phase 0.0 and [offGrid] at phase 0.5. Returns the number of
/// flips requested.
int run(
  HalfPhaseGuard g, {
  required double onGrid,
  required double offGrid,
  int beats = 80,
  double periodMs = 500,
  bool locked = true,
  double startMs = 0,
}) {
  var flips = 0;
  var t = startMs;
  const steps = 10; // phase resolution inside one beat
  for (var b = 0; b < beats; b++) {
    for (var s = 0; s < steps; s++) {
      final phase = s / steps;
      final onset = s == 0 ? onGrid : (s == steps ~/ 2 ? offGrid : 0.0);
      if (g.update(
        locked: locked,
        phase: phase,
        kickOnset: onset,
        periodMs: periodMs,
        nowMs: t,
      )) {
        flips++;
      }
      t += periodMs / steps;
    }
  }
  return flips;
}

void main() {
  group('HalfPhaseGuard', () {
    test('off by default — strongest possible evidence never flips', () {
      final g = HalfPhaseGuard();
      expect(g.enabled, isFalse);
      expect(run(g, onGrid: 0.0, offGrid: 1.0), 0);
    });

    test('flips when the off-grid bucket persistently wins', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0});
      // 16-beat windows: first arms the window boundary, then two windows of
      // evidence are needed, so 80 beats allows at most a couple of flips.
      expect(run(g, onGrid: 0.1, offGrid: 1.0), greaterThanOrEqualTo(1));
    });

    test('one window of evidence is not enough', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0});
      // 1 warm-up window + 1 evidence window = 32 beats.
      expect(run(g, onGrid: 0.1, offGrid: 1.0, beats: 32), 0);
    });

    test('kick on the grid never flips', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0});
      expect(run(g, onGrid: 1.0, offGrid: 0.1, beats: 200), 0);
    });

    test('a tie does not flip — needs 1.5x', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0});
      expect(run(g, onGrid: 1.0, offGrid: 1.4, beats: 200), 0);
    });

    test('a silent window casts no vote', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0});
      expect(run(g, onGrid: 0.0, offGrid: 0.0, beats: 200), 0);
    });

    test('refractory blocks a second flip inside 8 s', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0});
      // 16-beat window at 100 ms/beat = 1.6 s, so evidence re-arms well inside
      // the refractory period. 200 beats = 20 s spans it exactly twice.
      final flips = run(g, onGrid: 0.0, offGrid: 1.0, beats: 200, periodMs: 100);
      expect(flips, lessThanOrEqualTo(3));
      expect(flips, greaterThanOrEqualTo(1));
    });

    test('unlocked frames clear the evidence', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0});
      // Two full windows of evidence, but every other window is unlocked.
      var flips = 0;
      for (var i = 0; i < 6; i++) {
        flips += run(g, onGrid: 0.0, offGrid: 1.0, beats: 17, startMs: i * 8500);
        flips += run(g, onGrid: 0.0, offGrid: 1.0, beats: 2, locked: false);
      }
      expect(flips, 0);
    });

    test('reset clears the flip counter and the evidence', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0});
      run(g, onGrid: 0.0, offGrid: 1.0);
      expect(g.flips, greaterThanOrEqualTo(1));
      g.reset();
      expect(g.flips, 0);
      expect(run(g, onGrid: 0.0, offGrid: 1.0, beats: 32), 0);
    });

    test('config 0 turns it back off', () {
      final g = HalfPhaseGuard()
        ..applyRemoteConfig({'bc_half_phase_guard': 1.0})
        ..applyRemoteConfig({'bc_half_phase_guard': 0.0});
      expect(g.enabled, isFalse);
      expect(run(g, onGrid: 0.0, offGrid: 1.0), 0);
    });
  });
}

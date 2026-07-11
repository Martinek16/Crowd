import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/beat_clock.dart';
import 'package:crowd/audio/clarity_estimator.dart';

void main() {
  late ClarityEstimator est;
  setUp(() => est = ClarityEstimator());

  void drive(int frames, {required double snr, required double bpmConf, required BeatConfidence state}) {
    for (var i = 0; i < frames; i++) {
      est.update(snr: snr, bpmConfidence: bpmConf, state: state, dtMs: 22.0);
    }
  }

  // The estimator is a pure EMA (clarityAlpha=0.08) plus a linear gridTrust
  // decay (gridDecayMs=6000, dtMs=22). That makes every steady state below
  // analytically exact, so we assert the *computed* value rather than a loose
  // inequality a broken alpha or decay constant could still satisfy.
  //   clarity_N = instant · (1 − 0.92^N),  instant = snr·bpmConf
  //   gridTrust = (1 − msSinceLock/6000).clamp(0,1)

  test('loud + locked -> clarity converges to snr·bpmConf, gridTrust pinned to 1', () {
    drive(60, snr: 0.9, bpmConf: 0.8, state: BeatConfidence.locked);
    // instant = 0.72; 0.92^60 ≈ 0.00672 → 0.72·0.99328 ≈ 0.7152
    expect(est.clarity, closeTo(0.7152, 0.005));
    // locked every frame → msSinceLock=0 → gridTrust clamps to exactly 1.0
    expect(est.gridTrust, closeTo(1.0, 1e-9));
  });

  test('quiet shortly after a lock -> clarity bleeds down, gridTrust barely dips', () {
    drive(60, snr: 0.9, bpmConf: 0.8, state: BeatConfidence.locked);
    drive(20, snr: 0.15, bpmConf: 0.2, state: BeatConfidence.drifting);
    // from 0.7152 toward instant=0.03 over 20 frames: 0.03+(0.7152-0.03)·0.92^20 ≈ 0.1593
    expect(est.clarity, closeTo(0.1593, 0.005));
    // 20 frames · 22 ms = 440 ms unlocked → 1 − 440/6000 ≈ 0.9267
    expect(est.gridTrust, closeTo(0.9267, 0.002));
  });

  test('never locked + quiet -> clarity tiny, gridTrust exactly 0', () {
    drive(60, snr: 0.15, bpmConf: 0.15, state: BeatConfidence.searching);
    // instant = 0.0225 → ≈ 0.0223 after 60 frames
    expect(est.clarity, closeTo(0.0223, 0.002));
    // msSinceLock stays infinite → decay infinite → gridTrust clamps to 0.0
    expect(est.gridTrust, 0.0);
  });

  test('gridTrust hits exactly 0 once unlock exceeds the full decay window', () {
    drive(60, snr: 0.9, bpmConf: 0.8, state: BeatConfidence.locked);
    drive(600, snr: 0.15, bpmConf: 0.2, state: BeatConfidence.searching);
    // 600·22 = 13200 ms ≫ 6000 ms window → decay 2.2 → clamps to 0.0
    expect(est.gridTrust, 0.0);
  });

  test('high bpmConf resets lock timer even while searching (mirrors high tier)', () {
    drive(60, snr: 0.9, bpmConf: 0.8, state: BeatConfidence.locked);
    // searching state but bpmConf 0.6 > 0.52 → counted as locked every frame →
    // msSinceLock pinned to 0 → gridTrust stays exactly 1.0
    drive(100, snr: 0.2, bpmConf: 0.6, state: BeatConfidence.searching);
    expect(est.gridTrust, closeTo(1.0, 1e-9));
  });

  test('moderate flywheel-locked confidence (0.28<conf≤0.52) still counts as locked', () {
    // Boundary of the lock predicate: conf 0.4 only counts when the flywheel
    // itself is locked. This pins the exact OR-branch in the predicate.
    drive(40, snr: 0.5, bpmConf: 0.4, state: BeatConfidence.locked);
    expect(est.gridTrust, closeTo(1.0, 1e-9));

    final est2 = ClarityEstimator();
    // First earn a lock so msSinceLock is finite…
    for (var i = 0; i < 40; i++) {
      est2.update(snr: 0.9, bpmConfidence: 0.8, state: BeatConfidence.locked, dtMs: 22.0);
    }
    // …then same 0.4 conf but only drifting → NOT locked → timer runs → trust decays
    for (var i = 0; i < 40; i++) {
      est2.update(snr: 0.5, bpmConfidence: 0.4, state: BeatConfidence.drifting, dtMs: 22.0);
    }
    // 40·22 = 880 ms → 1 − 880/6000 ≈ 0.8533
    expect(est2.gridTrust, closeTo(0.8533, 0.002));
  });

  test('reset clears all state', () {
    drive(60, snr: 0.9, bpmConf: 0.8, state: BeatConfidence.locked);
    est.reset();
    expect(est.clarity, 0.0);
    expect(est.gridTrust, 0.0);
  });
}

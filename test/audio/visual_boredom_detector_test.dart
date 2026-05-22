import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart' show EnergyProfile;
import 'package:crowd/audio/visual_boredom_detector.dart';

void main() {
  // ── Phase 7 boredom detector regression coverage ────────────────────────
  //
  // The detector watches for "music changed but the visual didn't" — the
  // single most visible failure mode in venues. It is stateless-per-tick
  // (cooldown + accumulators across ticks, but no integration with audio
  // signals beyond the input snapshot). The consumer is responsible for
  // calling [notifyRotation] when it actually rotates.

  BoredomInput baseSteady(int t,
          {bool drop = false,
          double intensity = 0.3,
          EnergyProfile profile = EnergyProfile.moderate}) =>
      BoredomInput(
        nowMs: t,
        beatIntensity: intensity,
        profile: profile,
        isDropEdge: drop,
      );

  test('healthy steady stream emits no rotation hint', () {
    final d = VisualBoredomDetector();
    var t = 0;
    for (var i = 0; i < 100; i++) {
      final v = d.tick(baseSteady(t));
      // Within the first ~3 s no force / soft signal should fire.
      if (i < 90) {
        expect(v.urgency, RotateUrgency.none,
            reason: 'steady stream must not request rotation early');
      }
      t += 33;
    }
  });

  test('drop edge forces a rotation when no recent rotation', () {
    final d = VisualBoredomDetector();
    // Warm up.
    var t = 0;
    for (var i = 0; i < 30; i++) {
      d.tick(baseSteady(t));
      t += 33;
    }
    final v = d.tick(baseSteady(t, drop: true));
    expect(v.urgency, RotateUrgency.force,
        reason: 'drop with no recent rotation must force');
    expect(v.reason, contains('drop'));
  });

  test('drop edge inside cooldown does NOT force', () {
    final d = VisualBoredomDetector();
    d.notifyRotation(0);
    // 2 s later — well inside the 8 s cooldown.
    final v = d.tick(baseSteady(2000, drop: true));
    expect(v.urgency, isNot(RotateUrgency.force),
        reason: 'fresh rotation cooldown must swallow drop force');
  });

  test('sustained high beatIntensity forces rotation after 30s gap', () {
    final d = VisualBoredomDetector();
    d.notifyRotation(0);
    var t = 0;
    BoredomVerdict? finalV;
    // Feed >35s of sustained high intensity. The detector should request
    // a force somewhere past the 30 s + 10 s sustained window.
    while (t < 45000) {
      finalV = d.tick(baseSteady(t, intensity: 0.8));
      t += 33;
    }
    expect(finalV!.urgency, RotateUrgency.force,
        reason: 'long stretch of high energy on the same visual must force');
  });

  test('EnergyProfile change emits a soft hint after 5s gap', () {
    final d = VisualBoredomDetector();
    d.notifyRotation(0);
    var t = 0;
    // 6 s of calm.
    while (t < 6000) {
      d.tick(baseSteady(t,
          profile: EnergyProfile.calm, intensity: 0.2));
      t += 33;
    }
    // Now music transitions to intense — detector should suggest rotation.
    final v = d.tick(baseSteady(t,
        profile: EnergyProfile.intense, intensity: 0.4));
    expect(v.urgency, RotateUrgency.soft,
        reason: 'profile transition is a hint, not a force');
  });

  test('60s of any state hits the hard ceiling and forces rotation', () {
    final d = VisualBoredomDetector();
    d.notifyRotation(0);
    var t = 0;
    BoredomVerdict? finalV;
    while (t < 65000) {
      finalV = d.tick(baseSteady(t)); // moderate steady, nothing exciting
      t += 33;
    }
    expect(finalV!.urgency, RotateUrgency.force,
        reason: 'unconditional 60s ceiling must trigger eventually');
  });

  test('notifyRotation resets stale-state triggers', () {
    final d = VisualBoredomDetector();
    d.notifyRotation(0);
    // 35 s of high intensity → would normally force.
    var t = 0;
    while (t < 35000) {
      d.tick(baseSteady(t, intensity: 0.8));
      t += 33;
    }
    // Confirm the would-be-force.
    final preForce = d.tick(baseSteady(t, intensity: 0.8));
    expect(preForce.urgency, RotateUrgency.force);
    // Consumer rotates and tells the detector. Next tick must be calm again.
    d.notifyRotation(t);
    final after = d.tick(baseSteady(t + 33, intensity: 0.8));
    expect(after.urgency, RotateUrgency.none,
        reason: 'a real rotation must clear the stale-force flag');
  });

  test('profile flapping does not produce a soft hint storm', () {
    // If the music genuinely waffles between calm and moderate every frame,
    // we should not emit soft hints faster than the cooldown — otherwise the
    // rotator gets nagged dozens of times per second.
    final d = VisualBoredomDetector();
    d.notifyRotation(0);
    var t = 0;
    // Warm past the 5 s profile-change gap.
    while (t < 6000) {
      d.tick(baseSteady(t, profile: EnergyProfile.calm));
      t += 33;
    }
    var softCount = 0;
    for (var i = 0; i < 30; i++) {
      final p = i.isEven ? EnergyProfile.calm : EnergyProfile.moderate;
      final v = d.tick(baseSteady(t, profile: p));
      if (v.urgency == RotateUrgency.soft) softCount++;
      t += 33;
    }
    // Allowing one or two soft hints across 30 frames; not a flood.
    expect(softCount, lessThanOrEqualTo(2),
        reason: 'soft hints must rate-limit themselves');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/pulse_detector.dart';

void main() {
  // ── Phase 2 regression coverage ────────────────────────────────────────

  test('prefers the slower beat when a 2× peak has comparable score', () {
    // Layered rhythm: hi-hats at 250ms, kick at 500ms. Feed both cadences
    // into the detector and verify the dominant interval locks onto the
    // slower (500ms) spacing rather than the faster subdivision.
    final pd = PulseDetector();
    var now = 0;
    const dt = 250; // one hit every 250ms (hi-hat rate)

    // Alternate a strong kick-like hit (500ms spacing) with a softer hat
    // (at the off-250ms step).
    for (var i = 0; i < 60; i++) {
      final onKick = i.isEven;
      final low = onKick ? 0.85 : 0.25; // kicks dominate sub-bass
      final flux = onKick ? 0.8 : 0.45;
      pd.detect(
        low,
        flux,
        now,
        subBassDominance: onKick ? 1.6 : 0.5,
      );
      now += dt;
    }

    // After settling, the dominant interval should be closer to 500ms than
    // to 250ms.
    final result = pd.detect(0.1, 0.1, now, subBassDominance: 1.0);
    expect(result.medianIntervalMs, greaterThan(380),
        reason: 'dominant should prefer 500ms over 250ms subdivision');
  });

  test('sub-bass dominance < 0.8 rejects non-strong pulses', () {
    // Warm up with a steady beat so Layer 2/3 gates are active.
    final pd = PulseDetector();
    var now = 0;
    for (var i = 0; i < 12; i++) {
      pd.detect(0.9, 0.8, now, subBassDominance: 1.5);
      now += 500;
    }

    // Now feed a cymbal-style hit: moderate energy delta but sub-bass is
    // clearly subordinate to mids/highs. The sub-bass gate must block it.
    final hat = pd.detect(0.55, 0.7, now + 120, subBassDominance: 0.3);
    expect(hat.isPulse, isFalse,
        reason: 'hat-dominated frame must not fire');
  });

  test('strong sub-bass spike bypasses the dominance gate', () {
    // Even if the dominance ratio is <0.8 (e.g. a loud fill), an
    // unambiguously strong low-band delta should still fire — strongEnergy
    // path overrides the gate.
    final pd = PulseDetector();
    var now = 0;
    for (var i = 0; i < 8; i++) {
      pd.detect(0.4, 0.3, now, subBassDominance: 1.2);
      now += 500;
    }
    // Very strong spike, but report low dominance (unusual mix).
    final hit = pd.detect(0.99, 0.95, now + 520, subBassDominance: 0.5);
    expect(hit.isPulse, isTrue,
        reason: 'strong energy must bypass the sub-bass gate');
  });

  test('tighter refractory when beatFlywheelLocked blocks 2× subdivisions',
      () {
    // Seed ~120 BPM (500ms period) with the flywheel flag unset.
    final pd = PulseDetector();
    var now = 0;
    for (var i = 0; i < 10; i++) {
      pd.detect(0.85, 0.75, now, subBassDominance: 1.4);
      now += 500;
    }

    // With locked=true the refractory is 0.55×500 = 275ms. A candidate at
    // +230ms after the previous pulse falls inside the refractory and must
    // be rejected, even when energy/flux look like a candidate.
    final early = pd.detect(
      0.7,
      0.65,
      now + 230,
      subBassDominance: 1.2,
      beatFlywheelLocked: true,
    );
    expect(early.isPulse, isFalse,
        reason: 'locked refractory must block the 2× subdivision');
  });
}

// test/features/visualizer/pure_two_color_test.dart
//
// Asserts that SwapEffect in EffectStyle.basic produces strictly pure Color A
// and Color B without shades, tints, whitening lerp or momentary brightening.
import 'dart:ui' as ui;
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/acoustic_evidence.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const colorA = Color(0xFFFF0055); // Pure Magenta/Red
  const colorB = Color(0xFF00E5FF); // Pure Cyan
  final settings = VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

  test('SwapEffect paints only pure Color A or Color B with a sure beat (Issue 47)', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        // Sharp path: with a sure beat. Soft blends: basic_blend_rule_test.
        'se_textural_novelty_enabled': 0,
        'cm_enabled': 1,
        'cm_bar_lock': 1,
        'se_pulse_gain': 0.0,
        'se_pulse_saturate': 0,
      });

    final recorder = Canvas(ui.PictureRecorder());
    const size = Size(100, 100);

    // Initial paint: must be pure Color A
    eff.paint(recorder, size, colorA, colorB, settings, 16.67);
    expect(eff.debugFillColour.toARGB32(), colorA.toARGB32(), reason: 'must start on exact Color A with no whitening or tint');

    // Simulate swap to Color B
    eff.debugForceSwap();
    eff.paint(recorder, size, colorA, colorB, settings, 16.67);
    expect(eff.debugFillColour.toARGB32(), colorB.toARGB32(), reason: 'must swap to exact Color B with no intermediate tint');

    // Advance VSM pulse with intensity 1.0; pulseGain is 0.0 so color must remain pure Color B
    eff.debugTriggerPulse();
    eff.paint(recorder, size, colorA, colorB, settings, 16.67);
    expect(eff.debugFillColour.toARGB32(), colorB.toARGB32(), reason: 'mid-beat pulse must not lighten or tint Color B');
  });

  test('AcousticEvidence remote config silence threshold (0.008) does not starve quiet sessions', () {
    final ae = AcousticEvidence()..applyRemoteConfig({
      'ae_silence_thresh': 0.008,
      'ae_presence_thresh': 0.025,
    });

    // Feed quiet audio with energyLevel 0.015 (above 0.008, below legacy 0.02)
    const audio = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.1,
        onset: 0.1,
        bands: [0.1, 0.1],
        rms: 0.003,
        peak: 0.1,
        timestamp: 100,
      ),
      normalizedEnv: 0.1,
      normalizedOnset: 0.1,
      normalizedRms: 0.1,
      bpm: 100,
      bpmConfidence: 0.7,
      beatPhase: 0.0,
      isBeat: false,
      spectralCentroid: 0.3,
      energyLevel: 0.015,
      energyProfile: EnergyProfile.calm,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
    );

    for (var t = 0; t < 1000; t += 20) {
      ae.update(audio, t, 20.0);
    }

    expect(ae.isSilent, isFalse, reason: 'energyLevel 0.015 must be treated as playing, not silence');
  });
}

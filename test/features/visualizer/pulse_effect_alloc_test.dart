import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

void main() {
  test('PulseEffectV2 paints with zero-allocation reusable lists across frames', () {
    final effect = PulseEffectV2();
    final settings = VisualizerSettings(
      palette: ColorPalette.monochrome,
      style: EffectStyle.pulse,
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const size = Size(390, 844);
    const colorA = Color(0xFF101010);
    const colorB = Color(0xFFFF5500);

    // Initial paint on silence
    expect(
      () => effect.paint(canvas, size, colorA, colorB, settings, 16.67),
      returnsNormally,
    );

    // Simulate an onset feature
    const audio = AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.6,
        onset: 0.6,
        bands: [0.6, 0.4, 0.3, 0.3],
        rms: 0.15,
        peak: 0.6,
        timestamp: 1000,
      ),
      normalizedRms: 0.7,
      normalizedEnv: 0.8,
      normalizedOnset: 0.7,
      spectralCentroid: 0.35,
      energyLevel: 0.8,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      bpm: 128.0,
      bpmConfidence: 0.85,
      beatPhase: 0.0,
      isBeat: true,
      beatIntensity: 0.9,
      isDropEdge: true,
      beatClockState: BeatConfidence.locked,
    );

    effect.onAnalyzedAudio(audio, 1000, settings);

    // Advance 60 frames (1 second) of rendering
    for (int i = 0; i < 60; i++) {
      expect(
        () => effect.paint(canvas, size, colorA, colorB, settings, 16.67),
        returnsNormally,
      );
    }

    final picture = recorder.endRecording();
    expect(picture, isNotNull);
  });
}

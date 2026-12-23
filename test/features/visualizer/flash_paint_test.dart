// test/features/visualizer/flash_paint_test.dart
//
// The Flash screen is pure black (owner, 2026-12-22): the torch is the light
// and nothing on the panel changes, whether the torch is on or off.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

AnalyzedAudio beat(int t) => AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.5,
        onset: 0.5,
        bands: const [0.5, 0.3, 0.3, 0.3],
        rms: 0.05,
        peak: 0.5,
        timestamp: t,
      ),
      normalizedEnv: 0.5,
      normalizedOnset: 0.5,
      normalizedRms: 0.5,
      bpm: 120,
      bpmConfidence: 0.6,
      beatPhase: 0.0,
      isBeat: true,
      spectralCentroid: 0.5,
      energyLevel: 0.5,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      clarity: 0.7,
    );

/// Paints one frame and returns the centre pixel as (r, g, b, a).
Future<List<int>> paintCentre(FlashEffect flash, Color colourA) async {
  const size = Size(8, 8);
  final recorder = ui.PictureRecorder();
  flash.paint(
    Canvas(recorder),
    size,
    colourA,
    const Color(0xFF00FF00),
    VisualizerSettings(palette: ColorPalette.custom, style: EffectStyle.flash),
    16.0,
  );
  final image = await recorder.endRecording().toImage(8, 8);
  final data =
      await image.toByteData(format: ui.ImageByteFormat.rawRgba) as ByteData;
  final bytes = Uint8List.view(data.buffer);
  const i = (4 * 8 + 4) * 4; // centre pixel, row-major RGBA
  return [bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]];
}

void main() {
  final settings =
      VisualizerSettings(palette: ColorPalette.custom, style: EffectStyle.flash);

  /// Two trusted beats at 120 BPM turn the flash ON (stride 2, 700 ms floor).
  FlashEffect litFlash() {
    final flash = FlashEffect();
    flash.onAnalyzedAudio(beat(500), 500, settings);
    flash.onAnalyzedAudio(beat(1000), 1000, settings);
    expect(flash.active, isTrue, reason: 'two trusted beats should light it');
    return flash;
  }

  test('a frame with the torch ON is pure black', () async {
    for (final colourA in const [Color(0xFFFF0000), Color(0xFF0000FF)]) {
      expect(await paintCentre(litFlash(), colourA), [0, 0, 0, 255]);
    }
  });

  test('a frame with the torch off is pure black', () async {
    final px = await paintCentre(FlashEffect(), const Color(0xFFFF0000));
    expect(px, [0, 0, 0, 255]);
  });
}

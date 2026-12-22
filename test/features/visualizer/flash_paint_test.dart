// test/features/visualizer/flash_paint_test.dart
//
// FlashEffect paints onto a screen the app has pinned to OS brightness 0
// (visualizer_screen._updateActiveEffect): the phone is meant to look switched
// off and the torch is the light. Two things used to be drawn there for the
// eye and were invisible by construction — a 0.15-alpha CROWD wordmark and a
// 12 % tint of colour A mixed into the white. Both are gone.
//
// The tint is the one that could come back by accident, so it is asserted on
// the rasterised pixel rather than on the source: a lerp toward colour A is
// only visible as an unequal R/G/B in the drawn frame.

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
    // the white screen flash is opt-in: by default the screen stays black
    final flash = FlashEffect()..applyRemoteConfig({'fe_screen_black': 0});
    flash.onAnalyzedAudio(beat(500), 500, settings);
    flash.onAnalyzedAudio(beat(1000), 1000, settings);
    expect(flash.active, isTrue, reason: 'two trusted beats should light it');
    return flash;
  }

  test('the flash is untinted white — colour A does not bleed into it',
      () async {
    // Pure red as colour A. The old paint lerped the white 12 % toward it,
    // which shows up as red > green in the drawn pixel; pure white cannot.
    final px = await paintCentre(litFlash(), const Color(0xFFFF0000));
    expect(px[3], 255, reason: 'opaque');
    expect(px[0], greaterThan(0), reason: 'something was actually drawn');
    expect((px[0] - px[1]).abs(), lessThanOrEqualTo(1),
        reason: 'red channel ${px[0]} vs green ${px[1]} — colour A is tinting '
            'the flash again');
    expect((px[1] - px[2]).abs(), lessThanOrEqualTo(1));
  });

  test('the drawn colour does not depend on the palette at all', () async {
    final red = await paintCentre(litFlash(), const Color(0xFFFF0000));
    final blue = await paintCentre(litFlash(), const Color(0xFF0000FF));
    expect(red, blue,
        reason: 'two different palettes must paint the same white');
  });

  test('a dark frame stays black — no wordmark is drawn between flashes',
      () async {
    // Never lit: _lum is 0, so the only thing on the canvas is the black base.
    // The wordmark used to be painted here at 0.15 alpha.
    final px = await paintCentre(FlashEffect(), const Color(0xFFFF0000));
    expect(px[0], 0);
    expect(px[1], 0);
    expect(px[2], 0);
  });
}

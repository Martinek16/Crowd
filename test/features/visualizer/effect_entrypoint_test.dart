// test/features/visualizer/effect_entrypoint_test.dart
//
// VisualizerEffect used to declare two audio entry points: onAnalyzedAudio,
// and a legacy `onAudio(AudioFeatures ...)` that onAnalyzedAudio "defaulted
// to for backwards compatibility". Nothing ever called it — every effect
// overrides onAnalyzedAudio, so the default body was unreachable and the four
// implementations behind it were dead, including a whole second swap gauntlet
// in SwapEffect that no longer resembled the live one.
//
// Deleting unreachable code is only safe if it was unreachable. This asserts
// the part a compiler cannot: that each effect still delivers its visual event
// when driven through the one remaining entry point.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/beta_telemetry_service.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

AnalyzedAudio beat(int t, {bool isBeat = false, int beatInBar = 0}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.6,
        onset: 0.6,
        bands: const [0.6, 0.4, 0.3, 0.3],
        rms: 0.05,
        peak: 0.6,
        timestamp: t,
      ),
      normalizedEnv: 0.6,
      normalizedOnset: 0.6,
      normalizedRms: 0.6,
      bpm: 120,
      bpmConfidence: 0.6,
      beatPhase: isBeat ? 0.0 : 0.5,
      isBeat: isBeat,
      spectralCentroid: 0.5,
      energyLevel: 0.6,
      energyProfile: EnergyProfile.moderate,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      beatInBar: beatInBar,
      beatsPerBar: 4,
      beatIntensity: 0.7,
      clarity: 0.7,
    );

Canvas _canvas() => Canvas(ui.PictureRecorder());

void main() {
  final settings = VisualizerSettings(
      palette: ColorPalette.monochrome, style: EffectStyle.basic);

  /// 16 beats at 120 BPM through onAnalyzedAudio, painting every frame.
  int visualEvents(VisualizerEffect e) {
    BetaTelemetryService.debugArmCounters('entrypoint-test');
    var t = 0;
    for (var i = 0; i < 64; i++) {
      t += 125; // 4 frames per beat
      e.onAnalyzedAudio(beat(t, isBeat: i % 4 == 0, beatInBar: (i ~/ 4) % 4), t,
          settings);
      e.paint(_canvas(), const Size(100, 200), const Color(0xFF102030),
          const Color(0xFF405060), settings, 125.0);
    }
    return BetaTelemetryService.winSwapCount;
  }

  test('PulseEffectV2 still spawns rings from onAnalyzedAudio alone', () {
    // Pulse's removed onAudio had its own trigger on raw onset/env. If the
    // live path had ever depended on it, this would now be 0.
    expect(visualEvents(PulseEffectV2()), greaterThan(0));
  });

  test('BarsEffect still runs its tide from onAnalyzedAudio alone', () {
    // Bars' onAudio was an empty body, so this only guards the plumbing.
    expect(visualEvents(BarsEffect()), greaterThan(0));
  });

  test('FlashEffect still toggles from onAnalyzedAudio alone', () {
    final flash = FlashEffect();
    expect(visualEvents(flash), greaterThan(0));
  });

  test('SwapEffect still swaps from onAnalyzedAudio alone', () {
    // The biggest deletion: onAudio held a complete parallel swap gauntlet
    // (onset/env trigger, _dynamicMinGap, absolute floor, VSM). The live
    // chain must be untouched by its removal.
    expect(visualEvents(SwapEffect()), greaterThan(0));
  });
}

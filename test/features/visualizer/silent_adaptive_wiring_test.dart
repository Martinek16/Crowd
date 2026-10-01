// se_silent_adaptive: whether a quiet onset counts as "heard" must follow the
// room's own noise floor (the adaptive rms gate), not raw rms < 0.004.
//
// Measured 2026-10-01 (work/issue-7.md): at −26 dB the d1 groove reads raw rms
// 0.0014 with the native OSF crossing 0.55 as often as at full level, yet every
// edge was dropped as silent and the colour held 13–30 s.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

SwapEffect _effect({required bool adaptive, Map<String, dynamic> extra = const {}}) =>
    SwapEffect()
      ..applyRemoteConfig({'se_silent_adaptive': adaptive ? 1.0 : 0.0, ...extra});

/// Plays [seconds] of 120 BPM frames: on each beat one frame at [peakRms] with
/// a native OSF spike, otherwise [troughRms] and a low OSF. Returns the heard
/// OSF edges per second over the last [tailS] seconds.
double _heardPerS(
  SwapEffect eff, {
  required double peakRms,
  required double troughRms,
  double seconds = 20,
  double tailS = 8,
  double beatMs = 500,
}) {
  final heard = <int>[];
  eff.onHeardOnset = (osfEdge, nb, regular, osf) {
    if (osfEdge) heard.add(0);
  };
  const frameMs = 1000.0 / 60.0;
  var t = 0.0;
  var nextBeat = beatMs;
  var countFrom = -1;
  while (t < seconds * 1000) {
    final onBeat = t >= nextBeat;
    if (onBeat) nextBeat += beatMs;
    if (countFrom < 0 && t >= (seconds - tailS) * 1000) countFrom = heard.length;
    final rms = onBeat ? peakRms : troughRms;
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.3,
          onset: onBeat ? 0.9 : 0.0,
          bands: const [0.3, 0.2, 0.1, 0.1, 0.1, 0.1],
          rms: rms,
          peak: rms * 3,
          timestamp: t.round(),
          nativeOsf: onBeat ? 0.9 : 0.05,
        ),
        normalizedEnv: 0.5,
        normalizedOnset: onBeat ? 0.9 : 0.0,
        normalizedRms: 0.5,
        bpm: 60000 / beatMs,
        bpmConfidence: 0.85,
        beatPhase: (t % beatMs) / beatMs,
        isBeat: onBeat,
        spectralCentroid: 0.5,
        energyLevel: 0.5,
        energyProfile: EnergyProfile.moderate,
        gainFactor: 1.0,
        beatClockState: BeatConfidence.locked,
        clarity: 0.9,
      ),
      t.round(),
      _settings,
    );
    t += frameMs;
  }
  return (heard.length - countFrom) / tailS;
}

void main() {
  group('se_silent_adaptive', () {
    test('off: a quiet groove (peaks 0.003) is all "silent", nothing is heard', () {
      expect(_heardPerS(_effect(adaptive: false), peakRms: 0.003, troughRms: 0.0008), 0);
    });

    test('on: the same quiet groove is heard on every beat', () {
      expect(_heardPerS(_effect(adaptive: true), peakRms: 0.003, troughRms: 0.0008),
          closeTo(2.0, 0.3));
    });

    test('on: a loud groove is heard exactly as with the flag off', () {
      final off = _heardPerS(_effect(adaptive: false), peakRms: 0.08, troughRms: 0.02);
      final on = _heardPerS(_effect(adaptive: true), peakRms: 0.08, troughRms: 0.02);
      expect(off, closeTo(2.0, 0.3));
      expect(on, off);
    });

    test('on: a near-silent room (rms 0.0001) with OSF spikes is not heard', () {
      expect(_heardPerS(_effect(adaptive: true), peakRms: 0.0002, troughRms: 0.0001), 0);
    });

    test('on: a steady hum with no dynamics stops being heard', () {
      // The floor rises to the hum (10 s time constant); the gate needs
      // 2.2 x floor to open, which a flat level never reaches again.
      expect(
          _heardPerS(_effect(adaptive: true),
              peakRms: 0.003, troughRms: 0.003, seconds: 60, tailS: 10),
          0);
    });

    test('on: hits after a gap longer than the gate hold are still heard', () {
      // 2 s between hits: the 1.5 s hold has run out, so a gate read before
      // this frame's update would still be shut on the hit itself.
      final off = _heardPerS(_effect(adaptive: false),
          peakRms: 0.08, troughRms: 0.02, beatMs: 2000, seconds: 30, tailS: 16);
      final on = _heardPerS(_effect(adaptive: true),
          peakRms: 0.08, troughRms: 0.02, beatMs: 2000, seconds: 30, tailS: 16);
      expect(off, closeTo(0.5, 0.1));
      expect(on, off);
    });

    test('on: basic show (returns before the rms gate) still hears a quiet groove', () {
      expect(
          _heardPerS(_effect(adaptive: true, extra: {'basic_show_enabled': 1.0}),
              peakRms: 0.003, troughRms: 0.0008),
          closeTo(2.0, 0.3));
    });
  });
}

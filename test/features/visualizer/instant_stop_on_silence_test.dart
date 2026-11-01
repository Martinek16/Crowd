// test/features/visualizer/instant_stop_on_silence_test.dart
//
// Verification of instant freeze on music stop:
// - When music stops playing (RMS drops to room noise), swaps stop immediately.
// - Zero extra phantom swaps on momentum.

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings =
    VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

AnalyzedAudio _frame(
  int t, {
  required double bpm,
  required double rms,
  required bool kick,
  BeatConfidence state = BeatConfidence.locked,
}) {
  final beatMs = 60000.0 / bpm;
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: rms * 2,
      onset: kick ? 1.0 : 0.0,
      bands: [rms * 8, rms * 4, 0.2, 0.2],
      rms: rms,
      peak: rms * 2,
      timestamp: t,
      nativeOsf: kick ? 1.0 : 0.0,
    ),
    normalizedEnv: rms * 2,
    normalizedOnset: kick ? 1.0 : 0.0,
    normalizedRms: rms * 2,
    gatedOnset: kick ? 1.0 : 0.0,
    gatedOsf: kick ? 1.0 : 0.0,
    bpm: bpm,
    bpmConfidence: 0.95,
    beatPhase: (t / beatMs) % 1.0,
    isBeat: kick,
    spectralCentroid: 0.5,
    energyLevel: rms > 0.01 ? 0.4 : 0.001,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: state,
    beatInBar: (t / beatMs).floor() % 4,
    beatsPerBar: 4,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Swaps freeze promptly when music stops without phantom flywheel swaps', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'bl_symmetry_guard': 1,
        'bl_prefer_stride_2': 1,
        'bl_heard': 1,
        'bl_heard_beats': 1.5,
        'se_rms_gate_enabled': 1,
        'se_rms_gate_hold_ms': 1000.0,
        'se_silent_adaptive': 1,
        'fast_start': 0,
      });

    final swaps = <Map<String, dynamic>>[];
    int t = 0;
    eff.onSwapPath = (p) => swaps.add({'t': t, 'p': p});

    const bpm = 120.0;
    const beatMs = 60000.0 / bpm; // 500 ms
    const frameMs = 20;

    // 1. Play active music for 5 seconds (5000 ms)
    for (; t < 5000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, rms: kick ? 0.15 : 0.03, kick: kick), t, _settings);
    }

    final swapsDuringMusic = swaps.length;
    expect(swapsDuringMusic, greaterThanOrEqualTo(4));

    // 2. Music stops abruptly at t = 5000 ms. Run 3 seconds of silence (t = 5000 to 8000 ms)
    for (; t < 8000; t += frameMs) {
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, rms: 0.001, kick: false, state: BeatConfidence.drifting), t, _settings);
    }

    final swapsAfterStop = swaps.length - swapsDuringMusic;
    expect(swapsAfterStop, equals(0),
        reason: 'Zero phantom swaps allowed once music has stopped');
  });

  test('Drumless breakdown with sound pauses colour swaps and resumes on drop', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'bl_symmetry_guard': 1,
        'bl_prefer_stride_2': 1,
        'bl_heard': 1,
        'bl_heard_beats': 1.5,
        'se_rms_gate_enabled': 1,
        'se_rms_gate_hold_ms': 1000.0,
        'se_silent_adaptive': 1,
        'fast_start': 0,
      });

    final swaps = <Map<String, dynamic>>[];
    int t = 0;
    eff.onSwapPath = (p) => swaps.add({'t': t, 'p': p});

    const bpm = 120.0;
    const beatMs = 60000.0 / bpm; // 500 ms
    const frameMs = 20;

    // 1. Play active music for 5 seconds
    for (; t < 5000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, rms: kick ? 0.15 : 0.03, kick: kick), t, _settings);
    }
    final swapsBeforeBreakdown = swaps.length;
    expect(swapsBeforeBreakdown, greaterThanOrEqualTo(4));

    // 2. Track enters drumless breakdown for 4 seconds (t = 5000 to 9000 ms)
    // Sound is present (rms = 0.05, ambient synth/pad), but NO kick or beat onset.
    for (; t < 9000; t += frameMs) {
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, rms: 0.05, kick: false, state: BeatConfidence.locked), t, _settings);
    }
    final swapsDuringBreakdown = swaps.length - swapsBeforeBreakdown;
    // At most 1 swap allowed in the initial windowBeats (1000 ms) before HeardGate closes, then zero swaps for remaining 3000 ms.
    expect(swapsDuringBreakdown, lessThanOrEqualTo(1),
        reason: 'Swaps must pause during beatless breakdown/ambient sound');

    final swapsBeforeDrop = swaps.length;
    // 3. Beat drops back in (t = 9000 to 12000 ms)
    for (; t < 12000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, rms: kick ? 0.15 : 0.03, kick: kick), t, _settings);
    }
    final swapsAfterDrop = swaps.length - swapsBeforeDrop;
    expect(swapsAfterDrop, greaterThanOrEqualTo(2),
        reason: 'Swaps resume when beats return');
  });
}

// test/features/visualizer/swap_stride_cap_test.dart
//
// Verification of bl_stride_cap in SwapEffect (Issue 37):
// - Default ON in SwapEffect (stride 1 for normal music up to 170 BPM)
// - Fast music (> 170 BPM) swaps on every second beat (stride 2)
// - Kill switch bl_stride_cap = 0 cleanly restores legacy dead-band behavior.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings =
    VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

AnalyzedAudio _frame(int t, {required double bpm, required bool kick}) {
  final beatMs = 60000.0 / bpm;
  final rms = kick ? 0.15 : 0.02;
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: 0.5,
      onset: kick ? 1.0 : 0.0,
      bands: [rms * 8, rms * 4, 0.2, 0.2],
      rms: rms,
      peak: 0.5,
      timestamp: t,
    ),
    normalizedEnv: 0.5,
    normalizedOnset: kick ? 1.0 : 0.0,
    normalizedRms: 0.5,
    bpm: bpm,
    bpmConfidence: 0.95,
    beatPhase: (t / beatMs) % 1.0,
    isBeat: kick,
    spectralCentroid: 0.5,
    energyLevel: 0.6,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: BeatConfidence.locked,
    beatInBar: (t / beatMs).floor() % 4,
    beatsPerBar: 4,
  );
}

void main() {
  test('SwapEffect defaults to strideCap: true (stride 1 at 128 BPM)', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
      });

    final swaps = <int>[];
    eff.onRotation = (t) => swaps.add(t);

    const bpm = 128.0;
    const beatMs = 60000.0 / bpm; // ~468.75 ms
    const frameMs = 20;

    // Run for 10 seconds (~21 beats)
    for (int t = 0; t < 10000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    // At 128 BPM for 10 s, there are ~21 beats.
    // Stride 1 gives ~18-21 swaps, whereas Stride 2 would give only ~10 swaps.
    expect(swaps.length, greaterThanOrEqualTo(18),
        reason: '128 BPM must swap on every beat (stride 1), got ${swaps.length}');
  });

  test('SwapEffect strideCap folds fast music (>170 BPM) to stride 2', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
      });

    final swaps = <int>[];
    eff.onRotation = (t) => swaps.add(t);

    const bpm = 180.0;
    const beatMs = 60000.0 / bpm; // 333.3 ms
    const frameMs = 20;

    // Run for 10 seconds (~30 beats)
    for (int t = 0; t < 10000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    // At 180 BPM for 10 s, there are ~30 beats.
    // With stride 2, swaps must be around 13-16 swaps.
    expect(swaps.length, inInclusiveRange(12, 17),
        reason: '180 BPM must fold to stride 2, got ${swaps.length}');
  });

  test('Kill switch bl_stride_cap: 0 restores legacy dead-band behavior', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
        'bl_stride_cap': 0,
      });

    final swaps = <int>[];
    eff.onRotation = (t) => swaps.add(t);

    const bpm = 135.0; // Inside dead band [120, 140], > 130 midpoint -> legacy picks stride 2
    const beatMs = 60000.0 / bpm; // 444.4 ms
    const frameMs = 20;

    // Run for 10 seconds (~22 beats)
    for (int t = 0; t < 10000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    // Legacy band0 picks stride 2 for 135 BPM -> ~10-12 swaps
    expect(swaps.length, inInclusiveRange(9, 13),
        reason: 'bl_stride_cap: 0 must restore legacy stride 2 for 135 BPM, got ${swaps.length}');
  });
}

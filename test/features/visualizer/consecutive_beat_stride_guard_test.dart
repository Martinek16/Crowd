// test/features/visualizer/consecutive_beat_stride_guard_test.dart
//
// Verification of Issue 47 consecutive-beat swap guard:
// - When BarCadence is at stride >= 2, swaps separated by only 1 beat (< 1.35 * beatPeriodMs)
//   are strictly blocked by the symmetry guard ('sg') to prevent stuttering double swaps.
// - Swaps on the true stride period (>= 1.35 * beatPeriodMs) proceed normally.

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
  required bool kick,
  bool isDrop = false,
  BeatConfidence state = BeatConfidence.locked,
  double osf = 0.0,
}) {
  final beatMs = 60000.0 / bpm;
  final rms = kick ? 0.20 : (osf > 0 ? 0.15 : 0.05);
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: 0.5,
      onset: kick || osf > 0 ? 1.0 : 0.0,
      bands: [rms * 8, rms * 4, 0.2, 0.2],
      rms: rms,
      peak: 0.5,
      timestamp: t,
      nativeOsf: osf > 0 ? osf : (kick ? 1.0 : 0.0),
    ),
    normalizedEnv: 0.5,
    normalizedOnset: kick || osf > 0 ? 1.0 : 0.0,
    normalizedRms: 0.5,
    gatedOnset: kick || osf > 0 ? 1.0 : 0.0,
    gatedOsf: osf > 0 ? osf : (kick ? 1.0 : 0.0),
    bpm: bpm,
    bpmConfidence: 0.95,
    beatPhase: (t / beatMs) % 1.0,
    isBeat: kick,
    isDropEdge: isDrop,
    spectralCentroid: 0.5,
    energyLevel: 0.6,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: state,
    beatInBar: (t / beatMs).floor() % 4,
    beatsPerBar: 4,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SymmetryGuard strictly blocks consecutive-beat swaps when stride >= 2', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'bl_symmetry_guard': 1,
        'bl_prefer_stride_2': 1,
        'bl_heard_grid_lock': 1,
        'fast_start': 0,
        'se_silent_adaptive': 0,
        'se_rms_gate_enabled': 0,
      });

    final swaps = <Map<String, dynamic>>[];
    final blocked = <String>[];
    int t = 0;
    eff.onSwapPath = (p) => swaps.add({'t': t, 'p': p, 'stride': eff.debugBarCadence.stride});
    eff.onSwapBlocked = (r) => blocked.add(r);

    const bpm = 120.0;
    const beatMs = 60000.0 / bpm; // 500 ms
    const frameMs = 20;

    // Run for 10 seconds of steady 120 BPM
    for (; t < 10000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    // Verify swaps occurred
    final blSwaps = swaps.where((s) => s['p'] == 'bl').toList();
    expect(blSwaps.length, greaterThan(3));

    // Verify NO two bl swaps occurred within 1 beat (< 650 ms at 120 BPM with stride 2)
    for (int i = 1; i < blSwaps.length; i++) {
      final dt = (blSwaps[i]['t'] as int) - (blSwaps[i - 1]['t'] as int);
      expect(dt, greaterThanOrEqualTo(650),
          reason: 'Consecutive beat swap detected: dt=$dt ms (must be >= 650 ms for stride 2)');
    }
  });

  test('SwapEffect logs b_gap block when consecutive-beat candidate arrives within minColorGap', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_bar_lock': 1,
        'cm_enabled': 1,
        'bl_symmetry_guard': 1,
        'bl_prefer_stride_2': 1,
        'fast_start': 0,
        'se_silent_adaptive': 0,
        'se_rms_gate_enabled': 0,
      });

    final blocked = <String>[];
    eff.onSwapBlocked = (r) => blocked.add(r);

    const bpm = 120.0;
    const beatMs = 60000.0 / bpm; // 500 ms
    const frameMs = 20;

    // Run for 5 seconds of steady audio to establish lock and stride 2
    int t = 0;
    for (; t < 5000; t += frameMs) {
      final kick = (t % beatMs.round()) < frameMs;
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
    }

    // After a swap, fire an extra drop edge on the next beat (500 ms gap < 675 ms minColorGap)
    blocked.clear();
    final lastSwap = eff.lastColorSwapMs;
    final testT = lastSwap + 500;
    eff.onAnalyzedAudio(_frame(testT, bpm: bpm, kick: true, isDrop: true), testT, _settings);

    expect(blocked, contains('b_gap'),
        reason: 'Candidate within minColorGap must be logged as b_gap');
  });
}

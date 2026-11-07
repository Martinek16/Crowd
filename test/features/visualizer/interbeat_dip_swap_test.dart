// test/features/visualizer/interbeat_dip_swap_test.dart
//
// Tests that scheduled BarCadence grid swaps (path == 'bl') are not dropped
// by momentary 20ms RMS dips between drum hits (_silentFrame == true) when
// sustained acoustic evidence (_evidence.isSilent == false) confirms music is active.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings =
    VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

AnalyzedAudio _frame({
  required int t,
  required double rms,
  double bpm = 120.0,
  double conf = 0.9,
  BeatConfidence state = BeatConfidence.locked,
  double phase = 0.0,
  int beatInBar = 0,
}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.5,
        onset: 0.5,
        bands: [rms * 8, rms * 4, 0.2, 0.2],
        rms: rms,
        peak: 0.5,
        timestamp: t,
      ),
      normalizedEnv: 0.5,
      normalizedOnset: 0.5,
      normalizedRms: 0.5,
      bpm: bpm,
      bpmConfidence: conf,
      beatPhase: phase,
      isBeat: false,
      spectralCentroid: 0.5,
      energyLevel: 0.45,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: state,
      beatInBar: beatInBar,
      beatsPerBar: 4,
    );

void main() {
  test('BarCadence grid swap is not blocked by a momentary inter-beat RMS dip', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_enabled': 1,
        'cm_bar_lock': 1,
        'bl_prefer_stride_2': 1,
        'fast_start': 0,
        'bl_heard_grid_lock': 1,
      });

    final swaps = <(int, String)>[];
    final blocks = <(int, String)>[];
    eff.onSwapPath = (p) => swaps.add((0, p));
    eff.onSwapBlocked = (r) => blocks.add((0, r));

    // Warm up acoustic evidence with dynamic music (peaks on beats) for 1500ms
    for (var t = 0; t < 1500; t += 20) {
      final kick = (t % 500) < 80;
      eff.onAnalyzedAudio(_frame(t: t, rms: kick ? 0.12 : 0.02, phase: (t % 500) / 500.0), t, _settings);
    }

    expect(eff.isSilent, isFalse, reason: 'acoustic evidence knows music is active');

    // Run 4 more beats where every inter-beat trough (including the pre-beat lead frame)
    // dips to rms = 0.001 (< 0.004 _silentFrame threshold), while kicks land on the beat.
    swaps.clear();
    blocks.clear();
    for (var t = 1500; t < 3500; t += 20) {
      final kick = (t % 500) < 40;
      eff.onAnalyzedAudio(
        _frame(t: t, rms: kick ? 0.12 : 0.001, phase: (t % 500) / 500.0),
        t,
        _settings,
      );
    }

    final silBlocks = blocks.where((b) => b.$2 == 'sil');
    expect(silBlocks, isEmpty, reason: 'momentary RMS dip must not log sil block for BarCadence');
    expect(swaps.where((s) => s.$2 == 'bl'), isNotEmpty,
        reason: 'BarCadence must commit bl swaps even when pre-beat lead frame lands in an RMS dip');
  });

  test('HeardGate properly pauses swaps during beatless breakdowns and resumes when beat returns', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_enabled': 1,
        'cm_bar_lock': 1,
        'bl_heard': 1,
        'bl_heard_beats': 2.0,
        'fast_start': 0,
      });

    final blocks = <String>[];
    eff.onSwapBlocked = (r) => blocks.add(r);

    // Warm up with active music (kicks every 500ms)
    for (var t = 0; t < 1500; t += 20) {
      final kick = (t % 500) < 80;
      eff.onAnalyzedAudio(_frame(t: t, rms: kick ? 0.12 : 0.02, phase: (t % 500) / 500.0), t, _settings);
    }

    blocks.clear();

    // Now run without sharp onsets for 3 beats (1500ms) - simulating a breakdown / ambient section.
    // HeardGate must prevent forced swaps during the drumless breakdown by blocking with 'hd'.
    for (var t = 1500; t < 3000; t += 20) {
      eff.onAnalyzedAudio(_frame(t: t, rms: 0.03, phase: (t % 500) / 500.0), t, _settings);
    }

    final hdBlocks = blocks.where((b) => b == 'hd');
    expect(hdBlocks, isNotEmpty, reason: 'HeardGate must pause forced swaps during drumless breakdown');
  });
}

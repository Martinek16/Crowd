// test/features/visualizer/swap_silence_freeze_test.dart
//
// Verifies that SwapEffect completely stops color swaps during silence / when
// music is stopped, preventing runaway phantom swaps on the flywheel or calm grid.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

AnalyzedAudio _frame(
  int t, {
  required double bpm,
  required bool kick,
  bool silence = false,
}) {
  final beatMs = 60000.0 / bpm;
  final rms = silence ? 0.001 : (kick ? 0.15 : 0.02);
  final onset = silence ? 0.0 : (kick ? 1.0 : 0.0);
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: silence ? 0.001 : 0.5,
      onset: onset,
      bands: silence ? [0.001, 0.001, 0.001, 0.001] : [rms * 8, rms * 4, 0.2, 0.2],
      rms: rms,
      peak: silence ? 0.001 : 0.5,
      timestamp: t,
      nativeOsf: onset,
      nativeIsBeat: kick && !silence,
    ),
    normalizedEnv: silence ? 0.001 : 0.5,
    normalizedOnset: onset,
    normalizedRms: silence ? 0.001 : 0.5,
    bpm: bpm,
    bpmConfidence: silence ? 0.4 : 0.95,
    beatPhase: (t / beatMs) % 1.0,
    isBeat: kick && !silence,
    spectralCentroid: silence ? 0.1 : 0.5,
    energyLevel: silence ? 0.002 : 0.6,
    energyProfile: silence ? EnergyProfile.calm : EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: silence ? BeatConfidence.searching : BeatConfidence.locked,
    beatInBar: (t / beatMs).floor() % 4,
    beatsPerBar: 4,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SwapEffect silence freeze', () {
    test('color swaps freeze completely when music stops and resume when music returns', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'cm_bar_lock': 1,
          'cm_enabled': 1,
          'cm_drifting': 1,
          'pulse_cap': 1,
          'fast_start': 1,
          'bl_stride_cap': 1,
          'bl_heard': 1,
          'calm_enabled': 1,
          'se_wd_gap_hold': 1,
        });

      final swaps = <int>[];
      eff.onRotation = (t) => swaps.add(t);

      const bpm = 128.0;
      const beatMs = 60000.0 / bpm; // ~468.75 ms
      const frameMs = 20;

      // 1. Play music for 6 seconds (~12 beats)
      for (int t = 0; t < 6000; t += frameMs) {
        final kick = (t % beatMs.round()) < frameMs;
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
      }

      final swapsInMusic = swaps.length;
      expect(swapsInMusic, greaterThanOrEqualTo(3),
          reason: 'Swaps must occur while music is playing, got $swapsInMusic');

      // 2. Music stops: 10 seconds of silence (t = 6000 .. 16000)
      final swapsBeforeSilence = swaps.length;
      for (int t = 6000; t < 16000; t += frameMs) {
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: false, silence: true), t, _settings);
      }

      final swapsInSilence = swaps.length - swapsBeforeSilence;
      expect(swapsInSilence, equals(0),
          reason: 'No color swaps allowed in silence! Got $swapsInSilence swaps at: ${swaps.sublist(swapsBeforeSilence)}');

      // 3. Music resumes for 4 seconds (t = 16000 .. 20000)
      for (int t = 16000; t < 20000; t += frameMs) {
        final kick = (t % beatMs.round()) < frameMs;
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
      }

      final swapsAfterResume = swaps.length - (swapsBeforeSilence + swapsInSilence);
      expect(swapsAfterResume, greaterThanOrEqualTo(2),
          reason: 'Swaps must resume when music resumes, got $swapsAfterResume');
    });

    test('coasting grid in room gone silent produces zero swaps', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'cm_bar_lock': 1,
          'cm_enabled': 1,
          'cm_drifting': 1,
          'pulse_cap': 1,
          'bl_stride_cap': 1,
          'bl_heard': 1,
          'calm_enabled': 1,
          'bl_coast_ms': 8000,
        });

      final swaps = <int>[];
      eff.onRotation = (t) => swaps.add(t);

      const bpm = 120.0;
      const beatMs = 60000.0 / bpm; // 500 ms
      const frameMs = 20;

      // 1. Play music for 4 seconds
      for (int t = 0; t < 4000; t += frameMs) {
        final kick = (t % beatMs.round()) < frameMs;
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
      }
      expect(swaps.length, greaterThanOrEqualTo(2));

      // 2. Turn off music, enter coasting silence (t = 4000 .. 12000)
      // Even while coasting is active for 8 seconds, zero swaps must fire in silence.
      final swapsBeforeCoast = swaps.length;
      for (int t = 4000; t < 12000; t += frameMs) {
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: false, silence: true), t, _settings);
      }

      final swapsInCoast = swaps.length - swapsBeforeCoast;
      expect(swapsInCoast, equals(0),
          reason: 'Coasting flywheel in silence must NOT fire phantom swaps');
    });

    test('followerMode updates AcousticEvidence so isSilent never deadlocks after quiet start', () {
      final eff = SwapEffect()..applyRemoteConfig({'se_rms_gate_enabled': 0});
      const bpm = 128.0;
      const frameMs = 20;

      // 1. Quiet room before lock (rms 0.008 passes rms floor 0.005, but
      // energyLevel 0.002 < silenceThresh 0.02 -> _evidence.isSilent becomes true).
      for (int t = 200; t < 800; t += frameMs) {
        final quietFrame = AnalyzedAudio(
          raw: AudioFeatures(
            env: 0.005,
            onset: 0.0,
            bands: const [0.002, 0.002, 0.002, 0.002],
            rms: 0.008,
            peak: 0.01,
            timestamp: t,
          ),
          normalizedEnv: 0.01,
          normalizedOnset: 0.0,
          normalizedRms: 0.01,
          bpm: 0,
          bpmConfidence: 0.0,
          beatPhase: 0.0,
          isBeat: false,
          spectralCentroid: 0.2,
          energyLevel: 0.002,
          energyProfile: EnergyProfile.calm,
          gainFactor: 1.0,
          beatClockState: BeatConfidence.searching,
        );
        eff.onAnalyzedAudio(quietFrame, t, _settings);
      }
      expect(eff.isSilent, isTrue,
          reason: 'Quiet room must enter AcousticEvidence.isSilent');

      // 2. Music starts and followerMode engages on the same frame.
      eff.followerMode = true;
      for (int t = 800; t < 1800; t += frameMs) {
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: t % 500 == 0), t, _settings);
      }

      // AcousticEvidence must have updated while in followerMode and exited silence.
      expect(eff.isSilent, isFalse,
          reason: 'eff.isSilent must not stay frozen at true in followerMode');
      final before = eff.isShowingA;
      eff.applyHostSwap(!before, nowMs: 1800);
      expect(eff.isShowingA, !before,
          reason: 'applyHostSwap must flip colour once music is playing');
    });
  });
}

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

AnalyzedAudio _makeAudio({
  required double nowMs,
  required double energyLevel,
  required bool onBeat,
  required double bpm,
  required double bpmConfidence,
  required List<double> bands,
  required double rms,
  int beatInBar = 0,
}) {
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: energyLevel,
      onset: onBeat ? 0.8 : 0.0,
      bands: bands,
      rms: rms,
      peak: rms * 2,
      timestamp: nowMs.round(),
      nativeOsf: onBeat ? 0.8 : 0.05,
      nativeIsBeat: onBeat,
    ),
    normalizedEnv: energyLevel,
    normalizedOnset: onBeat ? 0.8 : 0.0,
    normalizedRms: rms,
    bpm: bpm,
    bpmConfidence: bpmConfidence,
    beatPhase: (nowMs % (60000.0 / bpm)) / (60000.0 / bpm),
    isBeat: onBeat,
    spectralCentroid: 0.5,
    energyLevel: energyLevel,
    energyProfile: EnergyProfile.moderate,
    gainFactor: 1.0,
    beatClockState: BeatConfidence.locked,
    beatInBar: beatInBar,
    beatsPerBar: 4,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('calm_energy_thresh (Issue 59)', () {
    test('defaults to disabled (0.0)', () {
      final eff = SwapEffect();
      expect(eff.calmEnergyThresh, 0.0);
    });

    test('remote config parses and clamps threshold', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({'calm_energy_thresh': 0.35});
      expect(eff.calmEnergyThresh, 0.35);

      eff.applyRemoteConfig({'calm_energy_thresh': 0.95});
      expect(eff.calmEnergyThresh, 0.80);

      eff.applyRemoteConfig({'calm_energy_thresh': -0.1});
      expect(eff.calmEnergyThresh, 0.0);
    });

    test('low energy in acoustic passage engages calm stride 4, blocks flurries and survives inter-note rests', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'cm_enabled': 1.0,
          'cm_bar_lock': 1.0,
          'bl_prefer_stride_2': 1.0,
          'calm_energy_thresh': 0.35,
        });

      const beatMs = 500.0;
      var t = 0.0;
      var beat = 0;

      // 1. Play 2 seconds of loud energetic music (energyLevel 0.6)
      for (var i = 0; i < 120; i++) {
        t += 16.6;
        final onBeat = (t / beatMs).floor() > beat;
        if (onBeat) beat++;
        eff.onAnalyzedAudio(
          _makeAudio(
            nowMs: t,
            energyLevel: 0.6,
            onBeat: onBeat,
            bpm: 120,
            bpmConfidence: 0.85,
            bands: const [0.3, 0.3, 0.2, 0.1, 0.1, 0.1],
            rms: 0.15,
            beatInBar: beat % 4,
          ),
          t.round(),
          _settings,
        );
      }
      expect(eff.isCalmNow, isFalse);
      expect(eff.debugBarCadenceStride, 2,
          reason: 'Energetic passage must maintain stride 2 with preferStride2');

      // 2. Play quiet acoustic piano music (energyLevel 0.20, low bass) for ~4.0s (8 beats)
      // to cross bar boundary and allow BarCadence to transition stride from 2 to 4.
      // Dynamic RMS (peaks on note attacks, troughs between) keeps NoiseFloorGate open.
      for (var i = 0; i < 240; i++) {
        t += 16.6;
        final onBeat = (t / beatMs).floor() > beat;
        if (onBeat) beat++;
        eff.onAnalyzedAudio(
          _makeAudio(
            nowMs: t,
            energyLevel: 0.20,
            onBeat: onBeat,
            bpm: 120,
            bpmConfidence: 0.65,
            bands: const [0.05, 0.05, 0.3, 0.2, 0.1, 0.1],
            rms: onBeat ? 0.04 : 0.015,
            beatInBar: beat % 4,
          ),
          t.round(),
          _settings,
        );
      }
      expect(eff.isCalmNow, isTrue,
          reason: 'Acoustic passage with energy 0.20 < 0.35 must engage calm mode');

      // Behavioral assertions during calm mode:
      expect(eff.debugBarCadenceStride, 4,
          reason: 'Cadence stride must widen to 4 (calmStride) during quiet acoustic passage');
      expect(eff.debugCalmBlocks(t.round(), 'blh'), isTrue,
          reason: 'Off-grid candidate swaps must be suppressed by _calmBlocks');
      expect(eff.debugCalmBlocks(t.round(), 'uc'), isTrue,
          reason: 'Unanchored chain swaps must be suppressed by _calmBlocks');

      // Inter-note musical rest / silence between piano phrases (RMS < 0.004):
      // Must NOT exit calm mode!
      for (var i = 0; i < 5; i++) {
        t += 16.6;
        eff.onAnalyzedAudio(
          _makeAudio(
            nowMs: t,
            energyLevel: 0.05,
            onBeat: false,
            bpm: 120,
            bpmConfidence: 0.65,
            bands: const [0.001, 0.001, 0.001, 0.001, 0.001, 0.001],
            rms: 0.002, // silentFrame true!
            beatInBar: 0,
          ),
          t.round(),
          _settings,
        );
      }
      expect(eff.isCalmNow, isTrue,
          reason: 'Inter-note rests / silence must not flap out of calm mode');
      expect(eff.debugBarCadenceStride, 4,
          reason: 'Stride must remain 4 across inter-note rests');

      // 3. Energy returns above threshold + 0.12 (energy 0.52) -> exits calm mode
      for (var i = 0; i < 120; i++) {
        t += 16.6;
        final onBeat = (t / beatMs).floor() > beat;
        if (onBeat) beat++;
        eff.onAnalyzedAudio(
          _makeAudio(
            nowMs: t,
            energyLevel: 0.52,
            onBeat: onBeat,
            bpm: 120,
            bpmConfidence: 0.85,
            bands: const [0.4, 0.4, 0.2, 0.1, 0.1, 0.1],
            rms: onBeat ? 0.20 : 0.08,
            beatInBar: beat % 4,
          ),
          t.round(),
          _settings,
        );
      }
      expect(eff.isCalmNow, isFalse,
          reason: 'Energy return to 0.52 must exit calm mode');
      expect(eff.debugBarCadenceStride, 2,
          reason: 'Stride must return to stride 2 when energetic music resumes');
    });
  });
}

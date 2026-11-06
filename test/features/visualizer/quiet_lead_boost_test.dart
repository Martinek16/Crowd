import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

AnalyzedAudio _frame(int t, {required double rms, int? beatInBar}) {
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: 0.5,
      onset: 0.0,
      bands: [rms * 2, rms * 2, 0.1, 0.1],
      rms: rms,
      peak: rms * 2,
      timestamp: t,
    ),
    normalizedEnv: 0.5,
    normalizedOnset: 0.0,
    normalizedRms: rms,
    bpm: 120.0,
    bpmConfidence: 0.8,
    beatPhase: 0.0,
    isBeat: false,
    beatInBar: beatInBar ?? ((t ~/ 500) % 4),
    beatsPerBar: 4,
    spectralCentroid: 0.5,
    energyLevel: 0.5,
    energyProfile: EnergyProfile.moderate,
    gainFactor: 1.0,
    onsetBufferCount: 10,
    gatedOnset: 0.0,
    phaseIntensity: 0.0,
    energyDelta: 0.0,
    pulseConfidence: 0.5,
    isPulse: false,
    isFallbackPulse: false,
    medianPulseIntervalMs: 500.0,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Quiet lead boost & afl_min_lead_ms ceiling', () {
    test('afl_min_lead_ms can be clamped up to 120 ms', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'afl_min_lead_ms': 85.0,
        });
      expect(swap.debugMinLeadMs, 85.0);
    });

    test('quiet lead boost scales with quietness when enabled', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_fire_lead_ms': 85.0,
          'se_lead_auto_enabled': 0.0,
          'afl_quiet_boost': 1.0,
          'afl_quiet_boost_ms': 30.0,
          'afl_quiet_rms_thresh': 0.20,
        });

      // No audio received yet -> base lead unchanged
      expect(swap.sharedFireLeadMs, 85.0);

      // Loud frame (rms = 0.25 >= 0.20) -> no boost
      swap.onAnalyzedAudio(_frame(100, rms: 0.25), 100, _settings);
      expect(swap.sharedFireLeadMs, 85.0);

      // Quiet frame (rms = 0.05, 75% quiet) -> boost = 0.75 * 30 = 22.5 ms
      swap.onAnalyzedAudio(_frame(200, rms: 0.05), 200, _settings);
      expect(swap.sharedFireLeadMs, closeTo(85.0 + 22.5, 0.1));
    });

    test('kill switch afl_quiet_boost=0 drops the quiet boost term', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_fire_lead_ms': 85.0,
          'se_lead_auto_enabled': 0.0,
          'afl_quiet_boost': 0.0,
          'afl_quiet_boost_ms': 30.0,
          'afl_quiet_rms_thresh': 0.20,
        });

      swap.onAnalyzedAudio(_frame(100, rms: 0.05), 100, _settings);
      expect(swap.sharedFireLeadMs, 85.0);
    });

    test('bl_soft_attack_lead_ms adds to lead when tracker source is non-bass', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_fire_lead_ms': 70.0,
          'se_lead_auto_enabled': 0.0,
          'bl_soft_attack_lead_ms': 25.0,
        });

      // Default phase source is 'pll' (non-bass) -> gets soft attack lead
      expect(swap.sharedFireLeadMs, 70.0 + 25.0);
    });

    test('sectionStrideOverride returns stride 2 during decrescendo', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'sl_dyn': 1,
          'sl_dyn_decrescendo': 1,
          'sl_dyn_decrescendo_lvl': 0.75,
        });

      // Seed baseline with loud frames for 30s
      for (var t = 0; t < 30000; t += 20) {
        swap.onAnalyzedAudio(_frame(t, rms: 0.20), t, _settings);
      }
      expect(swap.sectionLevel.isDecrescendo, isFalse);

      // Decrescendo to 0.08 for 6s
      for (var t = 30000; t < 36000; t += 20) {
        swap.onAnalyzedAudio(_frame(t, rms: 0.08), t, _settings);
      }
      expect(swap.sectionLevel.isDecrescendo, isTrue);
      expect(swap.sectionStrideEnabled, isTrue);
      expect(swap.sectionStrideOverride, 2);
    });
  });
}

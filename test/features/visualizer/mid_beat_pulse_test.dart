import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('pulseCapAllows (Issue 47: Saturated Mid-Beat Breathing)', () {
    test('disabled pulseCap allows all pulses', () {
      expect(pulseCapAllows(enabled: false, saturate: false), isTrue);
      expect(pulseCapAllows(enabled: false, saturate: true), isTrue);
    });

    test('enabled pulseCap blocks white strobe flashes (saturate = false)', () {
      expect(pulseCapAllows(enabled: true, saturate: false), isFalse);
    });

    test('enabled pulseCap allows chroma-preserving saturation pulses (saturate = true)', () {
      expect(pulseCapAllows(enabled: true, saturate: true), isTrue);
    });
  });

  group('SwapEffect Mid-Beat Pulse Hierarchy (Issue 47)', () {
    final settings = VisualizerSettings(
      palette: ColorPalette.monochrome,
      style: EffectStyle.basic,
    );

    AnalyzedAudio makeFrame({
      required int nowMs,
      required double bpm,
      required double phase,
      required bool isBeat,
      required double rms,
      required double onset,
      int accentCycle = 3,
      int accentPhase = 1,
    }) {
      final beatMs = 60000.0 / bpm;
      return AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.5,
          onset: onset,
          bands: [rms * 8, rms * 4, 0.2, 0.2],
          rms: rms,
          peak: 0.5,
          timestamp: nowMs,
        ),
        normalizedEnv: 0.5,
        normalizedOnset: onset,
        normalizedRms: 0.5,
        gatedOnset: onset,
        bpm: bpm,
        bpmConfidence: 0.85,
        beatPhase: phase,
        isBeat: isBeat,
        spectralCentroid: 0.5,
        energyLevel: 0.6,
        energyProfile: EnergyProfile.intense,
        gainFactor: 1.0,
        beatClockState: BeatConfidence.locked,
        beatInBar: (nowMs / beatMs).floor() % 4,
        beatsPerBar: 4,
        accentCycle: accentCycle,
        accentPhase: accentPhase,
        accentContrast: 1.8,
      );
    }

    test('intermediate beat (edge = false) triggers mid-beat pulse when se_pulse_saturate = 1', () {
      var pulseCount = 0;
      final blockedReasons = <String>[];

      final eff = SwapEffect();
      eff.onBeatPulse = () => pulseCount++;
      eff.onSwapBlocked = (reason) => blockedReasons.add(reason);

      // Configure saturation breathing + pulse cap enabled
      eff.applyRemoteConfig({
        'pulse_cap': 1.0,
        'se_pulse_saturate': 1.0,
        'se_pulse_gain': 0.20,
        'cm_bar_lock': 1.0,
        'bl_heard': 0.0,
      });

      // 1. First beat: main beat (accentPhase = 0, isBeat = true)
      eff.onAnalyzedAudio(
        makeFrame(
          nowMs: 1000,
          bpm: 120,
          phase: 0.0,
          isBeat: true,
          rms: 0.08,
          onset: 0.5,
          accentCycle: 3,
          accentPhase: 0,
        ),
        1000,
        settings,
      );

      // 2. Second beat: intermediate mid-beat (accentPhase = 1, phase = 0.5)
      // At stride 2/3, BarCadence edge is false.
      eff.onAnalyzedAudio(
        makeFrame(
          nowMs: 1500,
          bpm: 120,
          phase: 0.5,
          isBeat: true,
          rms: 0.08,
          onset: 0.4,
          accentCycle: 3,
          accentPhase: 1,
        ),
        1500,
        settings,
      );

      // Saturated breathing pulse must NOT be blocked with 'pc'!
      expect(blockedReasons.contains('pc'), isFalse,
          reason: 'pc must NOT block saturated breathing pulse on mid-beats');
    });
  });
}

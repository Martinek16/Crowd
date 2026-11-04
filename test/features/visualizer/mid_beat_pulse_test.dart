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
        'cm_enabled': 1.0,
        'bl_heard': 0.0,
      });

      const beatMs = 500.0;
      for (var rel = 0; rel < 4000; rel += 20) {
        final now = 1000 + rel;
        final beats = rel / beatMs;
        final kick = rel % beatMs < 60;
        final beatIdx = beats.floor();
        eff.onAnalyzedAudio(
          makeFrame(
            nowMs: now,
            bpm: 120,
            phase: (beats + 0.1) % 1.0,
            isBeat: kick,
            rms: kick ? 0.12 : 0.02,
            onset: kick ? 0.6 : 0.0,
            accentCycle: 3,
            accentPhase: beatIdx % 3,
          ),
          now,
          settings,
        );
      }

      // Saturated breathing pulse must NOT be blocked with 'pc'!
      expect(blockedReasons.contains('pc'), isFalse,
          reason: 'pc must NOT block saturated breathing pulse on mid-beats');
      expect(pulseCount, greaterThanOrEqualTo(1),
          reason: 'intermediate mid-beat must trigger breathing pulse');
    });

    test('pulse within 0.45 beat period of recent color swap is blocked with swp_rf', () {
      final blockedReasons = <String>[];
      final eff = SwapEffect();
      eff.onSwapBlocked = (reason) => blockedReasons.add(reason);
      eff.debugLastColorSwapMs = 1000;

      // 120 BPM => beatPeriodMs = 500ms; 0.45 * 500ms = 225ms.
      // At t=1100 (100ms after swap), pulse should be blocked with swp_rf:
      final frame1 = makeFrame(nowMs: 1100, bpm: 120, phase: 0.20, isBeat: false, rms: 0.1, onset: 0.5);
      eff.debugCommitPulse(1100, frame1);

      expect(blockedReasons.contains('swp_rf'), isTrue,
          reason: 'pulse immediately after color swap is blocked by refractory');

      // At t=1300 (300ms after swap, > 225ms), pulse should NOT be blocked by swp_rf:
      blockedReasons.clear();
      final frame2 = makeFrame(nowMs: 1300, bpm: 120, phase: 0.60, isBeat: false, rms: 0.1, onset: 0.5);
      eff.debugCommitPulse(1300, frame2);

      expect(blockedReasons.contains('swp_rf'), isFalse,
          reason: 'pulse after 0.45 beat period refractory window is allowed');
    });
  });
}

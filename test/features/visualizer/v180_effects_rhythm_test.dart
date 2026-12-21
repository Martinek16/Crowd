import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/unified_musical_state.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

UnifiedMusicalState _ums(
  UnifiedSection section, {
  required double nowMs,
  double bpm = 128.0,
  double energy = 0.75,
  bool isRhythmic = true,
  bool isDropEdge = false,
}) {
  return UnifiedMusicalState(
    section: section,
    previousSection: UnifiedSection.groove,
    nowMs: nowMs,
    sectionEnteredMs: nowMs,
    dropEnteredMs: isDropEdge ? nowMs : -1.0,
    isDropEdge: isDropEdge,
    isSectionChange: false,
    energy: energy,
    subBass: energy,
    tension: section == UnifiedSection.buildup ? 0.75 : 0.1,
    tensionMemory: section == UnifiedSection.preDropBreath ? 0.85 : 0.1,
    pulseConfidence: isRhythmic ? 0.90 : 0.15,
    isRhythmic: isRhythmic,
    bpm: bpm,
    beatPeriodSec: 60.0 / bpm,
  );
}

MusicalFrame _frame({
  required int nowMs,
  required UnifiedMusicalState ums,
  bool beatEdge = false,
  bool torchBeatEdge = false,
  bool dropEdge = false,
}) {
  return MusicalFrame(
    nowMs: nowMs,
    isSilent: ums.section == UnifiedSection.silence,
    isConfidentPulse: ums.isRhythmic,
    beatEdge: beatEdge,
    downbeatEdge: false,
    dropEdge: dropEdge,
    bpm: ums.bpm,
    barPhase: 0.0,
    energy: ums.energy,
    subBass: ums.subBass,
    lowBand: ums.subBass,
    highBand: 0.3,
    spectralCentroid: 0.5,
    brightnessEnv: 0.7,
    leadMs: 0.0,
    unifiedState: ums,
    smcActive: true,
    torchBeatEdge: torchBeatEdge,
    torchPhase: 0.0,
  );
}

AnalyzedAudio _analyzed({
  required int nowMs,
  required UnifiedMusicalState ums,
  bool screenBeatEdge = false,
}) {
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: ums.energy,
      onset: screenBeatEdge ? 0.8 : 0.05,
      bands: const [0.5, 0.4, 0.3, 0.2, 0.1, 0.1],
      rms: ums.energy * 0.2,
      peak: ums.energy * 0.3,
      timestamp: nowMs,
    ),
    normalizedEnv: ums.energy,
    normalizedOnset: screenBeatEdge ? 0.8 : 0.05,
    normalizedRms: ums.energy,
    bpm: ums.bpm,
    bpmConfidence: ums.pulseConfidence,
    beatPhase: 0.0,
    isBeat: screenBeatEdge,
    spectralCentroid: 0.5,
    isDropEdge: ums.isDropEdge,
    energyLevel: ums.energy,
    energyProfile: ums.isRhythmic ? EnergyProfile.intense : EnergyProfile.calm,
    gainFactor: 1.0,
    unifiedState: ums,
    smcActive: true,
    smcScreenBeatEdge: screenBeatEdge,
    smcTorchBeatEdge: screenBeatEdge,
  );
}

void main() {
  final settings = VisualizerSettings(
    style: EffectStyle.basic,
    palette: ColorPalette.energy,
  );

  group('v180 FlashEffect main-beat ON/OFF', () {
    test('Starts OFF, waits for first confirmed main beat, toggles cleanly ON/OFF with no mid-beat release', () {
      final flash = FlashEffect();
      flash.applyRemoteConfig({'bl_prefer_stride_2': 1.0});

      expect(flash.active, isFalse);

      // Non-rhythmic introCalm -> stays OFF even if a stray beat edge arrives.
      flash.onMusicalFrame(
        _frame(
          nowMs: 1000,
          ums: _ums(UnifiedSection.introCalm, nowMs: 1000, isRhythmic: false),
          torchBeatEdge: true,
        ),
        settings,
      );
      expect(flash.active, isFalse);
      expect(flash.unifiedTorchLevel, equals(0.0));

      // Groove starts with no beat yet -> still OFF.
      flash.onMusicalFrame(
        _frame(
          nowMs: 1200,
          ums: _ums(UnifiedSection.groove, nowMs: 1200),
          torchBeatEdge: false,
        ),
        settings,
      );
      expect(flash.active, isFalse);

      // Beat 1 (confirmed main beat) -> turns ON.
      flash.onMusicalFrame(
        _frame(
          nowMs: 1500,
          ums: _ums(UnifiedSection.groove, nowMs: 1500),
          torchBeatEdge: true,
        ),
        settings,
      );
      expect(flash.active, isTrue);
      expect(flash.unifiedTorchLevel, equals(1.0));

      // Mid-beat frames (200 ms, 350 ms later) -> MUST stay ON (no timed punch release).
      flash.onMusicalFrame(
        _frame(
          nowMs: 1700,
          ums: _ums(UnifiedSection.groove, nowMs: 1700),
          torchBeatEdge: false,
        ),
        settings,
      );
      expect(flash.active, isTrue);

      // Beat 2 (intermediate beat with stride 2) -> stays ON.
      flash.onMusicalFrame(
        _frame(
          nowMs: 1969,
          ums: _ums(UnifiedSection.groove, nowMs: 1969),
          torchBeatEdge: true,
        ),
        settings,
      );
      expect(flash.active, isTrue);

      // Beat 3 (next main stride beat) -> toggles OFF cleanly.
      flash.onMusicalFrame(
        _frame(
          nowMs: 2438,
          ums: _ums(UnifiedSection.groove, nowMs: 2438),
          torchBeatEdge: true,
        ),
        settings,
      );
      expect(flash.active, isFalse);
      expect(flash.unifiedTorchLevel, equals(0.0));

      // Pre-drop breath -> strictly OFF, then Drop -> strictly ON.
      flash.onMusicalFrame(
        _frame(
          nowMs: 3000,
          ums: _ums(UnifiedSection.preDropBreath, nowMs: 3000),
          torchBeatEdge: true,
        ),
        settings,
      );
      expect(flash.active, isFalse);

      flash.onMusicalFrame(
        _frame(
          nowMs: 3500,
          ums: _ums(UnifiedSection.drop, nowMs: 3500, isDropEdge: true),
          dropEdge: true,
        ),
        settings,
      );
      expect(flash.active, isTrue);
      expect(flash.unifiedTorchLevel, equals(1.0));
    });
  });

  group('v180 SwapEffect (Basic) even rhythm', () {
    test('Swaps A<->B evenly on shared stride without legacy gate drops and holds in outro/preDropBreath', () {
      final swap = SwapEffect();
      swap.applyRemoteConfig({'bl_prefer_stride_2': 1.0, 'calm_enabled': 1.0});

      final states = <bool>[];
      var nowMs = 1000;
      for (var beat = 1; beat <= 8; beat++) {
        nowMs += 469; // 128 BPM
        swap.onAnalyzedAudio(
          _analyzed(
            nowMs: nowMs,
            ums: _ums(UnifiedSection.groove, nowMs: nowMs.toDouble()),
            screenBeatEdge: true,
          ),
          nowMs,
          settings,
        );
        states.add(swap.isShowingA);
      }

      // With stride=2: swaps on beats 2, 4, 6, 8 -> exact alternating pairs.
      expect(states, equals([true, false, false, true, true, false, false, true]));

      // Outro holds colour steady (no false swaps).
      final beforeOutro = swap.isShowingA;
      swap.onAnalyzedAudio(
        _analyzed(
          nowMs: nowMs + 500,
          ums: _ums(UnifiedSection.outro, nowMs: (nowMs + 500).toDouble(), isRhythmic: false),
          screenBeatEdge: true,
        ),
        nowMs + 500,
        settings,
      );
      expect(swap.isShowingA, equals(beforeOutro));
    });
  });
}

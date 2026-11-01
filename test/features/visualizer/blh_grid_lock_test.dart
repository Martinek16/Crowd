// test/features/visualizer/blh_grid_lock_test.dart
//
// Verification of bl_heard_grid_lock & bl_prefer_stride_2 forwarding (Issue 47):
// - When bl_heard_grid_lock = 1 and BarCadence actively leads, heard hits (blh)
//   are forbidden from triggering off-grid forced swaps.
// - Drop edges (isDropEdge) still bypass the lock and trigger.
// - When the grid does not lead (searching), heard hits can trigger.
// - When bl_heard_grid_lock = 0 (legacy), heard hits trigger on gap drought.
// - Remote config forwards bl_prefer_stride_2 to BarCadence.preferStride2.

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
  final rms = kick ? 0.20 : (osf > 0 ? 0.15 : 0.02);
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

  group('bl_heard_grid_lock configuration & wiring', () {
    test('defaults to false', () {
      final eff = SwapEffect();
      expect(eff.debugBlhGridLock, isFalse);
    });

    test('remote config toggles bl_heard_grid_lock', () {
      final eff = SwapEffect();
      eff.applyRemoteConfig({'bl_heard_grid_lock': 1.0});
      expect(eff.debugBlhGridLock, isTrue);

      eff.applyRemoteConfig({'bl_heard_grid_lock': 0.0});
      expect(eff.debugBlhGridLock, isFalse);
    });

    test('remote config forwards bl_prefer_stride_2 to BarCadence', () {
      final eff = SwapEffect();
      expect(eff.debugBarCadence.preferStride2, isFalse);

      eff.applyRemoteConfig({'bl_prefer_stride_2': 1.0});
      expect(eff.debugBarCadence.preferStride2, isTrue);

      eff.applyRemoteConfig({'bl_prefer_stride_2': 0.0});
      expect(eff.debugBarCadence.preferStride2, isFalse);
    });
  });

  group('bl_heard_grid_lock swap behavior', () {
    test('when bl_heard_grid_lock = 1 and barCadence leads, transient after pause does NOT trigger blh', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'cm_bar_lock': 1,
          'cm_enabled': 1,
          'cm_drifting': 1,
          'pulse_cap': 1,
          'bl_heard_grid_lock': 1,
        });

      final paths = <String>[];
      eff.onSwapPath = (p) => paths.add(p);

      const bpm = 120.0;
      const beatMs = 60000.0 / bpm; // 500 ms
      const frameMs = 20;

      // 1. Establish steady locked grid for 4 seconds so barCadenceLeads(t) is true
      int t = 0;
      for (; t < 4000; t += frameMs) {
        final kick = (t % beatMs.round()) < frameMs;
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
      }
      expect(eff.barCadenceLeads(t), isTrue);

      // 2. Pause / quiet period for 2.5 seconds (drought > 4 beats = 2000 ms, gapBeforeMs > 1000 ms)
      final droughtEnd = t + 2500;
      for (; t < droughtEnd; t += frameMs) {
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: false, osf: 0.0), t, _settings);
      }

      // 3. Mid-beat sudden acoustic transient (e.g. guitar strum or vocal hit, not a grid beat)
      paths.clear();
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: false, osf: 0.95), t, _settings);

      // blh MUST be blocked because bl_heard_grid_lock is active while barCadence leads
      expect(paths.contains('blh'), isFalse,
          reason: 'blh forced swap must be locked out while barCadenceLeads');
    });

    test('when bl_heard_grid_lock = 0, transient after pause triggers blh (legacy)', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'cm_bar_lock': 1,
          'cm_enabled': 1,
          'cm_drifting': 1,
          'pulse_cap': 1,
          'bl_heard': 1,
          'bl_heard_grid_lock': 0, // legacy
        });

      final paths = <String>[];
      eff.onSwapPath = (p) => paths.add(p);

      const bpm = 120.0;
      const beatMs = 60000.0 / bpm;
      const frameMs = 20;

      // 1. Run for 4 seconds to establish rhythm
      int t = 0;
      for (; t < 4000; t += frameMs) {
        final kick = (t % beatMs.round()) < frameMs;
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
      }

      // 2. Pause for 2.5 seconds
      final droughtEnd = t + 2500;
      for (; t < droughtEnd; t += frameMs) {
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: false, osf: 0.0), t, _settings);
      }

      // 3. Transient arrives
      paths.clear();
      eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: false, osf: 0.95), t, _settings);

      // With lock disabled, blh path triggers
      expect(paths.contains('blh'), isTrue,
          reason: 'blh allowed when bl_heard_grid_lock = 0');
    });

    test('when barCadence does not lead (searching), transient can trigger blh even if bl_heard_grid_lock = 1', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'cm_bar_lock': 1,
          'cm_enabled': 1,
          'pulse_cap': 1,
          'bl_heard_grid_lock': 1,
        });

      final paths = <String>[];
      eff.onSwapPath = (p) => paths.add(p);

      const bpm = 120.0;
      const frameMs = 20;

      // Run in searching state
      int t = 0;
      for (; t < 3000; t += frameMs) {
        eff.onAnalyzedAudio(
          _frame(t, bpm: bpm, kick: false, state: BeatConfidence.searching, osf: 0.0),
          t,
          _settings,
        );
      }
      expect(eff.barCadenceLeads(t), isFalse);

      // Transient arrives
      paths.clear();
      eff.onAnalyzedAudio(
        _frame(t, bpm: bpm, kick: false, state: BeatConfidence.searching, osf: 0.95),
        t,
        _settings,
      );

      expect(paths.contains('blh'), isTrue,
          reason: 'blh is allowed during searching state when no grid leads');
    });

    test('drop edge (isDropEdge) triggers even if bl_heard_grid_lock = 1 and barCadence leads', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'cm_bar_lock': 1,
          'cm_enabled': 1,
          'cm_drifting': 1,
          'pulse_cap': 1,
          'bl_heard_grid_lock': 1,
        });

      final paths = <String>[];
      eff.onSwapPath = (p) => paths.add(p);

      const bpm = 120.0;
      const beatMs = 60000.0 / bpm;
      const frameMs = 20;

      // 1. Establish steady locked grid
      int t = 0;
      for (; t < 4000; t += frameMs) {
        final kick = (t % beatMs.round()) < frameMs;
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: kick), t, _settings);
      }

      // 2. Pause for 2.5 seconds
      final droughtEnd = t + 2500;
      for (; t < droughtEnd; t += frameMs) {
        eff.onAnalyzedAudio(_frame(t, bpm: bpm, kick: false, osf: 0.0), t, _settings);
      }

      // 3. Drop arrives with isDrop = true
      paths.clear();
      eff.onAnalyzedAudio(
        _frame(t, bpm: bpm, kick: true, isDrop: true, osf: 0.95),
        t,
        _settings,
      );

      expect(paths.contains('blh'), isTrue,
          reason: 'isDropEdge bypasses bl_heard_grid_lock');
    });
  });
}

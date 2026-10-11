// test/features/visualizer/wd_gap_hold_test.dart
//
// Verifies se_wd_gap_hold: suppressing the 7s watchdog rescue swap during
// deliberate musical pauses, breakdowns, and silence before a drop.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

AnalyzedAudio _frame({
  required int nowMs,
  required double rms,
  required double onset,
  bool isBeat = false,
  MusicalSection section = MusicalSection.steady,
  double bpm = 120.0,
}) {
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: rms * 2,
      onset: onset,
      bands: [rms, rms, rms * 0.5, rms * 0.2, 0.05, 0.05],
      rms: rms,
      peak: rms * 1.5,
      timestamp: nowMs,
      nativeOsf: onset,
      nativeIsBeat: isBeat,
    ),
    normalizedEnv: rms * 2,
    normalizedOnset: onset,
    normalizedRms: rms * 2,
    bpm: bpm,
    bpmConfidence: 0.85,
    beatPhase: (nowMs % 500) / 500.0,
    isBeat: isBeat,
    musicalSection: section,
    spectralCentroid: 0.5,
    energyLevel: rms * 2,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    gatedOnset: onset,
    msToNextBeat: 500.0 - (nowMs % 500),
    beatClockState: BeatConfidence.locked,
    clarity: 0.8,
    gridTrust: 0.8,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('se_wd_gap_hold watchdog silence/gap suppression', () {
    test('flag parsing and defaults', () {
      final eff = SwapEffect();
      expect(eff.debugWdGapHold, isFalse, reason: 'Dark-launch default must be OFF');

      eff.applyRemoteConfig({'se_wd_gap_hold': 1.0});
      expect(eff.debugWdGapHold, isTrue);

      eff.applyRemoteConfig({'se_wd_gap_hold': 0.0});
      expect(eff.debugWdGapHold, isFalse);
    });

    test('legacy (flag OFF): 7s silence fires a watchdog swap', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'se_wd_gap_hold': 0.0,
          'se_watchdog_max_hold_ms': 5000.0,
        });

      final paths = <String>[];
      eff.onSwapPath = paths.add;

      var nowMs = 1000;
      // Startup frame: watchdog fires initial swap so screen is alive
      eff.onAnalyzedAudio(_frame(nowMs: nowMs, rms: 0.08, onset: 0.9, isBeat: true), nowMs, _settings);
      expect(paths, contains('wd'));
      paths.clear();

      // Active beat at t = 2000ms
      nowMs = 2000;
      eff.onAnalyzedAudio(_frame(nowMs: nowMs, rms: 0.08, onset: 0.9, isBeat: true), nowMs, _settings);

      // Now 6 seconds of silence (t = 2000 -> 8000ms)
      for (var t = 2033; t <= 8000; t += 33) {
        eff.onAnalyzedAudio(_frame(nowMs: t, rms: 0.001, onset: 0.0), t, _settings);
      }

      // With flag OFF, watchdog fires after 5000ms hold during silence
      expect(paths.contains('wd'), isTrue,
          reason: 'Legacy behavior fires watchdog during silence after timeout');
    });

    test('flag ON: silence/breakdown holds color steady through pre-drop gap', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'se_wd_gap_hold': 1.0,
          'se_watchdog_max_hold_ms': 5000.0,
          'bl_heard': 1.0,
        });

      final paths = <String>[];
      eff.onSwapPath = paths.add;

      var nowMs = 1000;
      // Startup frame
      eff.onAnalyzedAudio(_frame(nowMs: nowMs, rms: 0.08, onset: 0.9, isBeat: true), nowMs, _settings);
      paths.clear();

      // Normal beat
      nowMs = 2000;
      eff.onAnalyzedAudio(_frame(nowMs: nowMs, rms: 0.08, onset: 0.9, isBeat: true), nowMs, _settings);

      // 8 seconds of pre-drop silence (t = 2000 -> 10000ms)
      for (var t = 2033; t <= 10000; t += 33) {
        eff.onAnalyzedAudio(_frame(nowMs: t, rms: 0.001, onset: 0.0), t, _settings);
      }

      // With flag ON, watchdog swap is suppressed during silence/gap!
      expect(paths.contains('wd'), isFalse,
          reason: 'Watchdog must NOT fire during pre-drop silence when se_wd_gap_hold is ON');

      // Now the DROP hits at t = 10100ms with a strong onset!
      paths.clear();
      eff.onAnalyzedAudio(_frame(nowMs: 10100, rms: 0.12, onset: 0.95, isBeat: true), 10100, _settings);

      // Drop beat swaps immediately!
      expect(paths.isNotEmpty, isTrue,
          reason: 'Drop hit must immediately trigger a swap');
    });

    test('flag ON: breakdown section (breakSection) holds color', () {
      final eff = SwapEffect()
        ..applyRemoteConfig({
          'se_wd_gap_hold': 1.0,
          'se_watchdog_max_hold_ms': 5000.0,
        });

      final paths = <String>[];
      eff.onSwapPath = paths.add;

      var nowMs = 1000;
      eff.onAnalyzedAudio(_frame(nowMs: nowMs, rms: 0.08, onset: 0.9, isBeat: true), nowMs, _settings);
      paths.clear();

      // 6 seconds of breakSection with low energy
      for (var t = 1033; t <= 7000; t += 33) {
        eff.onAnalyzedAudio(
          _frame(nowMs: t, rms: 0.02, onset: 0.0, section: MusicalSection.breakSection),
          t,
          _settings,
        );
      }

      expect(paths.contains('wd'), isFalse,
          reason: 'Breakdown section must suppress watchdog rescue swaps');
    });
  });
}

// test/features/visualizer/swap_source_test.dart
//
// Owner rule after +82 (db56b7f2, 2026-09-26): while BarCadence leads, the
// colour changes ONLY on its tick. The wake swap after a break, the
// beat-less (textural) path and a swap parked by the old path used to be
// able to put an extra change between two ticks. The watchdog stays as the
// never-freeze net. The broad check is `CHECK_SRC=1 flutter test
// tools/replay_show.dart` over every golden and field trace.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings =
    VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

AnalyzedAudio _frame(int t, {required bool music}) {
  const beatMs = 500.0;
  final kick = music && t % beatMs < 80;
  final rms = !music ? 0.0005 : (kick ? 0.12 : 0.02);
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: music ? 0.5 : 0.0,
      onset: kick ? 1.0 : 0.0,
      bands: [rms * 8, rms * 4, 0.2, 0.2],
      rms: rms,
      peak: 0.5,
      timestamp: t,
    ),
    normalizedEnv: 0.5,
    normalizedOnset: kick ? 1.0 : 0.0,
    normalizedRms: music ? 0.5 : 0.0,
    bpm: 120,
    bpmConfidence: 0.9,
    beatPhase: (t / beatMs) % 1.0,
    isBeat: kick,
    spectralCentroid: 0.5,
    energyLevel: music ? 0.6 : 0.0,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    beatClockState: BeatConfidence.locked,
    beatInBar: (t / beatMs).floor() % 4,
    beatsPerBar: 4,
  );
}

void main() {
  test('a short break inside a song: no wake swap, only BarCadence ticks', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_enabled': 1,
        'cm_bar_lock': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'bl_coast_ms': 8000,
        'se_watchdog_max_hold_ms': 4500,
      });
    final swaps = <(int, String)>[];
    var now = 0;
    eff.onSwapPath = (p) => swaps.add((now, p));
    for (now = 0; now < 16000; now += 20) {
      // Music, a 1.5 s break at 6.0–7.5 s, music again.
      final music = now < 6000 || now >= 7500;
      eff.onAnalyzedAudio(_frame(now, music: music), now, _settings);
    }
    final started = swaps.indexWhere((s) => s.$2 == 'bl');
    expect(started, greaterThanOrEqualTo(0), reason: 'BarCadence ran');
    final after = swaps.skip(started).map((s) => s.$2).toSet();
    expect(after, {'bl'},
        reason: 'once BarCadence leads, nothing else may swap: $swaps');
  });

  test('clock in scope from the start: the first swap is a BarCadence tick',
      () {
    // cfbc0eb9 (+85): the clock was ready at 0.65 s, the fast start handed
    // over at once, and the watchdog's start-up swap still came first.
    final eff = SwapEffect()
      ..applyRemoteConfig({
        'cm_enabled': 1,
        'cm_bar_lock': 1,
        'cm_drifting': 1,
        'pulse_cap': 1,
        'fast_start': 1,
        'se_watchdog_max_hold_ms': 4500,
      });
    final swaps = <(int, String)>[];
    var now = 0;
    eff.onSwapPath = (p) => swaps.add((now, p));
    for (now = 0; now < 6000; now += 20) {
      eff.onAnalyzedAudio(_frame(now, music: true), now, _settings);
    }
    expect(swaps, isNotEmpty);
    expect(swaps.first.$2, 'bl', reason: '$swaps');
    expect(swaps.where((s) => s.$2 == 'wd'), isEmpty);
  });

  test('barCadenceLeads is false before BarCadence ever ran', () {
    final eff = SwapEffect()..applyRemoteConfig({'cm_bar_lock': 1});
    expect(eff.barCadenceLeads(1000), isFalse);
  });
}

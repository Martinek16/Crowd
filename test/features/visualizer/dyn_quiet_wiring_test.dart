// sl_dyn QUIET through SwapEffect: a quiet part of music must slow the colour
// down, never stop it (CLAUDE.md rule 7). Review of 60679c1: QUIET held the
// watchdog, so a clock that lost lock in the breakdown froze the colour.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

/// 64 s of loud music, then [quietS] of a quiet part (rms ×0.15–0.3, bass ×0.15,
/// a soft onset on every beat, 3× over the trough) at 120 BPM. [clockInQuiet] is the beat clock's
/// state during the quiet part. Returns swap times (ms) and dyn events.
(List<int>, List<String>) _play({
  required bool? dyn,
  required BeatConfidence clockInQuiet,
  double quietS = 40,
}) {
  // The live 1.6.7 row's colour keys: BarCadence leads, bl_heard on.
  final eff = SwapEffect()
    ..applyRemoteConfig({
      'cm_enabled': 1.0,
      'cm_bar_lock': 1.0,
      'cm_drifting': 1.0,
      'cm_target_ms': 1100.0,
      'bl_heard': 1.0,
      'bl_coast_ms': 8000.0,
      'bl_phase_live': 1.0,
      'se_watchdog_max_hold_ms': 4500.0,
      if (dyn != null) 'sl_dyn': dyn ? 1.0 : 0.0,
    });
  final swaps = <int>[];
  final events = <String>[];
  eff.onSwapPath = (_) => swaps.add(-1);
  eff.onBarEvent = (e, f) {
    if (e == 'dyn') events.add('${f['r']}');
  };
  const beatMs = 500.0;
  const frameMs = 1000.0 / 60.0;
  final end = 64000 + quietS * 1000;
  var t = 0.0;
  var nextBeat = 0.0;
  var beat = 0;
  while (t < end) {
    final quiet = t >= 64000;
    final onBeat = t >= nextBeat;
    if (onBeat) {
      nextBeat += beatMs;
      beat++;
    }
    final rms = quiet ? (onBeat ? 0.09 : 0.03) : (onBeat ? 0.32 : 0.2);
    final bass = quiet ? 0.12 : 0.8;
    final n = swaps.length;
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.4,
          onset: onBeat ? 0.9 : 0.0,
          bands: [bass / 2, bass / 2, 0.2, 0.1, 0.1, 0.1],
          rms: rms,
          peak: rms * 2,
          timestamp: t.round(),
          nativeOsf: onBeat ? 0.9 : 0.05,
          nativeIsBeat: onBeat,
        ),
        normalizedEnv: 0.5,
        normalizedOnset: onBeat ? 0.9 : 0.0,
        normalizedRms: 0.5,
        bpm: 120,
        bpmConfidence: quiet && clockInQuiet == BeatConfidence.searching ? 0.2 : 0.85,
        beatPhase: (t % beatMs) / beatMs,
        isBeat: onBeat,
        spectralCentroid: 0.5,
        energyLevel: 0.5,
        energyProfile: EnergyProfile.moderate,
        gainFactor: 1.0,
        beatClockState: quiet ? clockInQuiet : BeatConfidence.locked,
        beatInBar: (beat - 1) % 4,
        beatsPerBar: 4,
        clarity: 0.8,
      ),
      t.round(),
      _settings,
    );
    if (swaps.length > n) swaps[swaps.length - 1] = t.round();
    t += frameMs;
  }
  return (swaps, events);
}

/// Longest colour hold from [fromMs] to [endMs], the open tail included.
int _longestGap(List<int> swaps, int fromMs, int endMs) {
  final s = [fromMs, ...swaps.where((t) => t >= fromMs), endMs];
  var g = 0;
  for (var i = 1; i < s.length; i++) {
    if (s[i] - s[i - 1] > g) g = s[i] - s[i - 1];
  }
  return g;
}

void main() {
  test('QUIET is entered on the quiet part and slows the colour down', () {
    final (on, ev) = _play(dyn: true, clockInQuiet: BeatConfidence.locked);
    final (off, _) = _play(dyn: false, clockInQuiet: BeatConfidence.locked);
    expect(ev, contains('quiet'));
    final onQ = on.where((t) => t >= 74000).length;
    final offQ = off.where((t) => t >= 74000).length;
    expect(onQ, lessThan(offQ), reason: 'on $onQ vs off $offQ swaps in the quiet part');
    expect(onQ, greaterThan(0));
  });

  test('QUIET with the clock lost: the colour never stands longer than the watchdog', () {
    final (on, ev) = _play(dyn: true, clockInQuiet: BeatConfidence.searching);
    expect(ev, contains('quiet'));
    // The watchdog (4.5 s) fires on the next heard onset: + one beat.
    expect(_longestGap(on, 66000, 104000), lessThanOrEqualTo(4500 + 500 + 20));
  });

  test('flag off: the same swaps as without the key, and no dyn events', () {
    final (off, ev) = _play(dyn: false, clockInQuiet: BeatConfidence.searching);
    final (none, _) = _play(dyn: null, clockInQuiet: BeatConfidence.searching);
    expect(ev, isEmpty);
    expect(off, none);
  });
}

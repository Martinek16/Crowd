// bl_dh_rate through SwapEffect (work/issue-18.md, review of a68af90..4c0eec2):
// a heard pulse that is weak slows the colour onto every bar of the same grid,
// heard hits never closer than 4 beats, and no hold; a strong pulse keeps the tempo
// rule; the flag off changes nothing.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/density_heard.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

/// [seconds] of music at 120 BPM with the clock locked. [kicks]: a kick on
/// every beat (strong pulse); otherwise onsets at random times (4/s, seeded) —
/// speech or ambient that the clock still locks on. Returns (time, path) of
/// every swap and the stride reason of every BarCadence swap.
(List<(int, String)>, List<String>) _play({
  required bool? rate,
  required bool kicks,
  double seconds = 120,
  double bpm = 120,
  Map<String, dynamic> extra = const {},
  void Function(SwapEffect eff)? atEnd,
}) {
  final eff = SwapEffect()
    ..applyRemoteConfig({
      // The live 1.6.7 row's colour keys: BarCadence leads, bl_heard on.
      'cm_enabled': 1.0,
      'cm_bar_lock': 1.0,
      'cm_drifting': 1.0,
      'cm_target_ms': 1100.0,
      'bl_heard': 1.0,
      'bl_coast_ms': 8000.0,
      'bl_phase_live': 1.0,
      'se_watchdog_max_hold_ms': 4500.0,
      if (rate != null) 'bl_dh_rate': rate ? 1.0 : 0.0,
      ...extra,
    });
  final swaps = <(int, String)>[];
  final why = <String>[];
  var now = 0;
  eff.onSwapPath = (p) => swaps.add((now, p));
  eff.onBlSwap = (_, w, _) => why.add(w);
  final r = Random(3);
  final hits = <double>[];
  for (var h = 0.0; h < seconds * 1000;) {
    h += -log(1 - r.nextDouble()) / 4 * 1000;
    hits.add(h);
  }
  final beatMs = 60000.0 / bpm;
  const frameMs = 1000.0 / 60.0;
  var t = 0.0;
  var nextBeat = 0.0;
  var beat = 0;
  var hi = 0;
  while (t < seconds * 1000) {
    final onBeat = t >= nextBeat;
    if (onBeat) {
      nextBeat += beatMs;
      beat++;
    }
    while (hi < hits.length && hits[hi] < t - 80) {
      hi++;
    }
    final noiseHit = hi < hits.length && hits[hi] <= t;
    final hit = kicks ? onBeat : noiseHit;
    now = t.round();
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.4,
          onset: hit ? 0.9 : 0.0,
          bands: [0.4, 0.4, 0.2, 0.1, 0.1, 0.1],
          rms: hit ? 0.3 : 0.2,
          peak: 0.6,
          timestamp: now,
          nativeOsf: hit ? 0.9 : 0.05,
          nativeIsBeat: hit,
        ),
        normalizedEnv: 0.5,
        normalizedOnset: hit ? 0.9 : 0.0,
        normalizedRms: 0.5,
        bpm: bpm,
        bpmConfidence: 0.85,
        beatPhase: (t % beatMs) / beatMs,
        isBeat: onBeat,
        spectralCentroid: 0.5,
        energyLevel: 0.5,
        energyProfile: EnergyProfile.moderate,
        gainFactor: 1.0,
        beatClockState: BeatConfidence.locked,
        beatInBar: (beat - 1) % 4,
        beatsPerBar: 4,
        clarity: 0.8,
      ),
      now,
      _settings,
    );
    t += frameMs;
  }
  atEnd?.call(eff);
  return (swaps, why);
}

int _longestGap(List<(int, String)> swaps, int fromMs, int endMs) {
  final s = [fromMs, ...swaps.map((x) => x.$1).where((t) => t >= fromMs), endMs];
  var g = 0;
  for (var i = 1; i < s.length; i++) {
    g = max(g, s[i] - s[i - 1]);
  }
  return g;
}

void main() {
  test('weak pulse: fewer swaps on the grid, hits >= 4 beats apart, no hold', () {
    final (on, whyOn) = _play(rate: true, kicks: false);
    final (off, _) = _play(rate: false, kicks: false);
    final lateOn = on.where((x) => x.$1 >= 40000).toList();
    final lateOff = off.where((x) => x.$1 >= 40000).toList();
    expect(lateOn.length, lessThan(lateOff.length * 0.8),
        reason: 'on ${lateOn.length} vs off ${lateOff.length} swaps after 40 s');
    // Heard hits may still change the colour, never closer than 4 beats.
    for (var i = 1; i < lateOn.length; i++) {
      if (lateOn[i].$2 == 'blh') {
        expect(lateOn[i].$1 - lateOn[i - 1].$1, greaterThanOrEqualTo(2000 - 20),
            reason: 'blh ${lateOn[i - 1].$1} -> ${lateOn[i].$1}');
      }
    }
    expect(whyOn, contains('ovr'), reason: 'the level reached BarCadence');
    expect(_longestGap(on, 40000, 120000), lessThanOrEqualTo(4500),
        reason: 'never a hold');
  });

  test('strong pulse: the tempo rule, as with the flag off', () {
    final (on, _) = _play(rate: true, kicks: true);
    final (off, _) = _play(rate: false, kicks: true);
    final a = on.where((x) => x.$1 >= 20000).length;
    final b = off.where((x) => x.$1 >= 20000).length;
    expect((a - b).abs(), lessThanOrEqualTo(max(2, b ~/ 20)),
        reason: 'on $a vs off $b swaps');
  });

  test('flag off: the same swaps as without the key', () {
    final (off, _) = _play(rate: false, kicks: false, seconds: 60);
    final (none, _) = _play(rate: null, kicks: false, seconds: 60);
    expect(off, none);
  });

  // 2026-10-06 (corpus songwriter, ×2 reading of a 66.7 BPM song): `half` on a
  // grid the tempo rule already runs at every 2nd beat is not slower, so the
  // heard-onset hits stay as at the tempo level. `bl_dh_rate_lo` 0 pins the
  // level at `half` on a weak pulse.
  List<int> blhGaps(List<(int, String)> s) => [
        for (var i = 1; i < s.length; i++)
          if (s[i].$2 == 'blh' && s[i].$1 >= 40000) s[i].$1 - s[i - 1].$1,
      ];

  test('half at 132 BPM (tempo rule every 2nd beat): heard hits as at tempo',
      () {
    DhLevel? level;
    int? tempoStride;
    final (on, _) = _play(
        rate: true,
        kicks: false,
        bpm: 132,
        extra: {'bl_dh_rate_lo': 0.0},
        atEnd: (e) {
          level = e.densityHeard.level;
          tempoStride = e.barCadenceTempoStride;
        });
    expect(level, DhLevel.half);
    expect(tempoStride, 2);
    final gaps = blhGaps(on);
    final beat = 60000 / 132;
    expect(gaps.where((g) => g < 4 * beat - 20), isNotEmpty,
        reason: 'hits are not held to 4 beats at a level that is not slower');
    expect(_longestGap(on, 40000, 120000), lessThanOrEqualTo(4500));
  });

  test('half at 90 BPM (tempo rule every beat) is slower: hits >= 4 beats', () {
    DhLevel? level;
    final (on, _) = _play(
        rate: true,
        kicks: false,
        bpm: 90,
        extra: {'bl_dh_rate_lo': 0.0},
        atEnd: (e) => level = e.densityHeard.level);
    final (off, _) = _play(rate: false, kicks: false, bpm: 90);
    expect(level, DhLevel.half);
    final beat = 60000 / 90;
    for (final g in blhGaps(on)) {
      expect(g, greaterThanOrEqualTo(4 * beat - 20));
    }
    expect(on.where((x) => x.$1 >= 40000).length,
        lessThan(off.where((x) => x.$1 >= 40000).length));
    expect(_longestGap(on, 40000, 120000), lessThanOrEqualTo(4500));
  });
}

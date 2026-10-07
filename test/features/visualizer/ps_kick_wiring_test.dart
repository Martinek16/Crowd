// bl_ps_kick through SwapEffect (work/issue-31.md): the native kick onset takes
// PhaseSourceSelector's b01 slot. Written to break it: the bands-0+1 rise sits
// on the "and" (what b0's lag and an off-beat bass do on the phone) while the
// kick sits on the beat — with the flag the swaps must follow the kick; a frame
// without a kick (iOS, older builds) must behave exactly as today, and so must
// the flag off.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

const _beatMs = 500.0;

/// 60 s at 120 BPM, clock locked. bands 0+1 rise [bandsAt] beats after each
/// beat; the kick (if [kick]) rises on the beat, [kickAmp] high. Returns the
/// swap times (ms).
List<int> _play({
  required bool? flag,
  required bool kick,
  double bandsAt = 0.5,
  double kickAmp = 1.0,
  String kickAt = 'beat',
  double seconds = 60,
}) {
  final rnd = Random(7);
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
      if (flag != null) 'bl_ps_kick': flag ? 1.0 : 0.0,
    });
  final swaps = <int>[];
  var now = 0;
  eff.onSwapPath = (_) => swaps.add(now);
  const frameMs = 1000.0 / 60.0;
  var beat = 0;
  var nextBeat = 0.0;
  var nextAnd = _beatMs / 2;
  for (var t = 0.0; t < seconds * 1000; t += frameMs) {
    final onBeat = t >= nextBeat;
    if (onBeat) {
      nextBeat += _beatMs;
      beat++;
    }
    final onAnd = t >= nextAnd;
    if (onAnd) nextAnd += _beatMs;
    // Broadband onsets on the beat AND on the "and", equally strong: the
    // show hears music (bl_heard), and osf / nb cannot tell the two apart.
    final heard = onBeat || onAnd;
    final ph = (t % _beatMs) / _beatMs;
    // A 40 ms bump of bands 0+1 at [bandsAt]; the kick: one frame at the beat.
    final d = (ph - bandsAt + 1.5) % 1.0 - 0.5;
    final bump = d >= 0 && d * _beatMs < 40;
    final hit = kickAt == 'beat' ? onBeat : rnd.nextDouble() < 0.12;
    now = t.round();
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.4,
          onset: heard ? 0.9 : 0.05,
          bands: [bump ? 0.9 : 0.2, bump ? 0.9 : 0.2, 0.2, 0.1, 0.1, 0.1],
          rms: heard ? 0.3 : 0.2,
          peak: 0.6,
          timestamp: now,
          // No native beats and no bassRaw: nb / bass never confident; osf
          // is (two peaks) but ranks under b01.
          nativeOsf: heard ? 0.9 : 0.05,
          nativeIsBeat: false,
          nativeKick: kick ? (hit ? kickAmp : 0.0) : null,
        ),
        normalizedEnv: 0.5,
        normalizedOnset: heard ? 0.9 : 0.05,
        normalizedRms: 0.5,
        bpm: 120,
        bpmConfidence: 0.85,
        beatPhase: ph,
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
  }
  return swaps;
}

/// Circular mean beat phase of the swaps after [fromMs] (0–1) and its R.
(double, double) _phase(List<int> swaps, {int fromMs = 20000}) {
  var c = 0.0, s = 0.0, n = 0;
  for (final t in swaps.where((t) => t >= fromMs)) {
    final a = 2 * pi * (t % _beatMs) / _beatMs;
    c += cos(a);
    s += sin(a);
    n++;
  }
  expect(n, greaterThan(20), reason: 'too few swaps ($n) to read a phase');
  var p = atan2(s, c) / (2 * pi);
  if (p < 0) p += 1;
  return (p, sqrt(c * c + s * s) / n);
}

double _dist(double a, double b) {
  final d = (a - b).abs() % 1.0;
  return min(d, 1 - d);
}

void main() {
  test('flag on: swaps follow the kick, not the off-beat bands rise', () {
    final (control, rc) = _phase(_play(flag: false, kick: false, bandsAt: 0));
    final (offPh, _) = _phase(_play(flag: false, kick: true, bandsAt: 0.5));
    final (onPh, rOn) = _phase(_play(flag: true, kick: true, bandsAt: 0.5));
    expect(rc, greaterThan(0.8), reason: 'control is not phase-stable');
    // Without the flag the b01 slot hears the "and": half a beat from control.
    expect(_dist(offPh, control), greaterThan(0.35),
        reason: 'off $offPh vs control $control');
    // With it, the kick on the beat leads: where the control sits.
    expect(rOn, greaterThan(0.8));
    expect(_dist(onPh, control), lessThan(0.08),
        reason: 'on $onPh vs control $control');
  });

  test('no kick on the frame (iOS, older builds): flag on == flag off', () {
    final on = _play(flag: true, kick: false);
    final off = _play(flag: false, kick: false);
    expect(on, off);
  });

  test('flag off: a kick on the frame changes nothing', () {
    final withKick = _play(flag: false, kick: true);
    final without = _play(flag: null, kick: false);
    expect(withKick, without);
  });

  test('a weak kick still leads: the tracker is amplitude-free (peak/mean)', () {
    final (control, _) = _phase(_play(flag: false, kick: false, bandsAt: 0));
    final (onPh, _) =
        _phase(_play(flag: true, kick: true, bandsAt: 0.5, kickAmp: 0.05));
    expect(_dist(onPh, control), lessThan(0.08));
  });

  test('kick at random times: the slot is not confident, the show never stops',
      () {
    final swaps = _play(flag: true, kick: true, kickAt: 'random');
    final late = [20000, ...swaps.where((t) => t >= 20000), 60000];
    var gap = 0;
    for (var i = 1; i < late.length; i++) {
      gap = max(gap, late[i] - late[i - 1]);
    }
    expect(gap, lessThanOrEqualTo(4500), reason: 'longest gap $gap ms');
  });
}

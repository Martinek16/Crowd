// issue-114: fe_no_pulse_grace_ms. With fe_no_pulse_off on, a short NO PULSE
// right after trusted beats must not turn the torch off (slow keep-alive
// instead); one that outlasts the grace must; silence must still go dark at
// once; grace 0 must be today's behaviour exactly.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

MusicalFrame _f(int t,
        {bool pulse = true, bool beat = false, bool down = false, bool silent = false}) =>
    MusicalFrame(
        nowMs: t, isSilent: silent, isConfidentPulse: pulse, beatEdge: beat,
        downbeatEdge: down, dropEdge: false, bpm: 120, barPhase: 0, energy: 0.7,
        subBass: 0.3, spectralCentroid: 0.5, brightnessEnv: 0.8);

final _s =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);

FlashEffect _fx(int graceMs) => FlashEffect()
  ..applyRemoteConfig({
    'fe_no_pulse_off': 1,
    'fe_tempo_stride': 1,
    if (graceMs >= 0) 'fe_no_pulse_grace_ms': graceMs,
  });

/// 10 s of trusted beats from t = 1000, then NO PULSE frames every 50 ms for
/// [noPulseMs]. Returns (on-time during no pulse, toggles during no pulse,
/// state at the end).
(int, int, bool) _run(FlashEffect fx, int noPulseMs, {bool silent = false}) {
  var t = 1000;
  for (var i = 0; i < 20; i++) {
    fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0), _s);
    t += 500;
  }
  var onMs = 0;
  var toggles = 0;
  var prev = fx.active;
  final end = t + noPulseMs;
  for (; t < end; t += 50) {
    fx.onMusicalFrame(_f(t, pulse: false, silent: silent), _s);
    if (fx.active) onMs += 50;
    if (fx.active != prev) toggles++;
    prev = fx.active;
  }
  return (onMs, toggles, fx.active);
}

void main() {
  test('grace 0 / absent: NO PULSE turns the torch off at once (legacy)', () {
    for (final g in [0, -1]) {
      final (on, toggles, end) = _run(_fx(g), 6000);
      expect(on, 0, reason: 'grace=$g');
      expect(toggles, lessThanOrEqualTo(1));
      expect(end, isFalse);
    }
  });

  test('grace 8 s: a 6 s uncertainty keeps the slow keep-alive, not dark', () {
    final (on, toggles, _) = _run(_fx(8000), 6000);
    expect(on, greaterThan(1500));
    expect(toggles, greaterThanOrEqualTo(2));
  });

  test('grace 4 s: a 12 s NO PULSE goes dark after the grace and stays dark',
      () {
    final fx = _fx(4000);
    var t = 1000;
    for (var i = 0; i < 20; i++) {
      fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0), _s);
      t += 500;
    }
    final lastBeat = t - 500;
    var onAfterGrace = 0;
    for (final end = t + 12000; t < end; t += 50) {
      fx.onMusicalFrame(_f(t, pulse: false), _s);
      if (t - lastBeat >= 4000 && fx.active) onAfterGrace += 50;
    }
    expect(onAfterGrace, 0);
    expect(fx.active, isFalse);
  });

  test('keep-alive inside the grace respects the 1.5 s toggle gap', () {
    final fx = _fx(8000);
    var t = 1000;
    for (var i = 0; i < 20; i++) {
      fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0), _s);
      t += 500;
    }
    final changes = <int>[];
    var prev = fx.active;
    for (final end = t + 7000; t < end; t += 50) {
      fx.onMusicalFrame(_f(t, pulse: false), _s);
      if (fx.active != prev) changes.add(t);
      prev = fx.active;
    }
    for (var i = 1; i < changes.length; i++) {
      expect(changes[i] - changes[i - 1], greaterThanOrEqualTo(1500));
    }
  });

  test('silence still turns the torch off at once, grace or not', () {
    final (on, _, end) = _run(_fx(8000), 3000, silent: true);
    expect(on, 0);
    expect(end, isFalse);
  });

  test('no trusted beat yet: grace does not apply (no keep-alive from cold)', () {
    final fx = _fx(8000);
    var on = 0;
    for (var t = 1000; t < 6000; t += 50) {
      fx.onMusicalFrame(_f(t, pulse: false), _s);
      if (fx.active) on += 50;
    }
    expect(on, 0);
  });

  test('reset clears the last trusted beat', () {
    final fx = _fx(8000);
    for (var i = 0; i < 8; i++) {
      fx.onMusicalFrame(_f(1000 + i * 500, beat: true, down: i % 4 == 0), _s);
    }
    fx.reset();
    var on = 0;
    for (var t = 6000; t < 9000; t += 50) {
      fx.onMusicalFrame(_f(t, pulse: false), _s);
      if (fx.active) on += 50;
    }
    expect(on, 0);
  });

  test('config clamps: negative -> 0, huge -> 20 s, NaN ignored', () {
    final fx = _fx(-1)..applyRemoteConfig({'fe_no_pulse_grace_ms': -500});
    expect(_run(fx, 3000).$1, 0);
    final fx2 = _fx(-1)
      ..applyRemoteConfig({'fe_no_pulse_grace_ms': double.nan});
    expect(_run(fx2, 3000).$1, 0);
    final fx3 = _fx(-1)..applyRemoteConfig({'fe_no_pulse_grace_ms': 1e9});
    final (on, _, _) = _run(fx3, 6000);
    expect(on, greaterThan(1500));
  });

  test('analyzed path: an untrusted grid inside the grace keeps breathing', () {
    AnalyzedAudio a(int t, {required bool trusted, bool beat = false}) =>
        AnalyzedAudio(
          raw: AudioFeatures(
              env: 0.6, onset: beat ? 0.9 : 0, bands: const [0.4, 0.3, 0.2, 0.1, 0.1, 0.1],
              rms: 0.08, peak: 0.3, timestamp: t),
          normalizedEnv: 0.6, normalizedOnset: beat ? 0.9 : 0, normalizedRms: 0.5,
          bpm: 120, bpmConfidence: trusted ? 0.85 : 0.1, beatPhase: 0, isBeat: beat,
          spectralCentroid: 0.5, energyLevel: 0.6, energyProfile: EnergyProfile.intense,
          gainFactor: 1.0, gatedOnset: beat ? 0.9 : 0, msToNextBeat: 0,
          beatClockState: trusted ? BeatConfidence.locked : BeatConfidence.searching,
          clarity: 0.9, gridTrust: 0.9,
        );
    int runOn(int grace) {
      final fx = _fx(grace)..applyRemoteConfig({'fe_tempo_stride': 0});
      var t = 1000;
      for (var i = 0; i < 20; i++) {
        fx.onAnalyzedAudio(a(t, trusted: true, beat: true), t, _s);
        t += 500;
      }
      var on = 0;
      for (final end = t + 5000; t < end; t += 50) {
        fx.onAnalyzedAudio(a(t, trusted: false), t, _s);
        if (fx.active) on += 50;
      }
      return on;
    }
    expect(runOn(0), 0);
    expect(runOn(8000), greaterThan(1500));
  });

  test('issue-116: 2 s silence then speech (NO PULSE) inside 8 s goes dark', () {
    final fx = _fx(8000);
    var t = 1000;
    for (var i = 0; i < 20; i++) {
      fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0), _s);
      t += 500;
    }
    for (final end = t + 2000; t < end; t += 50) {
      fx.onMusicalFrame(_f(t, pulse: false, silent: true), _s);
    }
    var onMs = 0;
    for (final end = t + 4000; t < end; t += 50) {
      fx.onMusicalFrame(_f(t, pulse: false), _s);
      if (fx.active) onMs += 50;
    }
    expect(onMs, 0);
  });

  test('issue-116: a sub-1.5 s dip keeps the grace', () {
    final fx = _fx(8000);
    var t = 1000;
    for (var i = 0; i < 20; i++) {
      fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0), _s);
      t += 500;
    }
    for (final end = t + 1000; t < end; t += 50) {
      fx.onMusicalFrame(_f(t, pulse: false, silent: true), _s);
    }
    var onMs = 0;
    for (final end = t + 4000; t < end; t += 50) {
      fx.onMusicalFrame(_f(t, pulse: false), _s);
      if (fx.active) onMs += 50;
    }
    expect(onMs, greaterThan(1000));
  });
}

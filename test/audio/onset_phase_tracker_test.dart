import 'dart:math';

import 'package:crowd/audio/onset_phase_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

/// Kick: sharp attack at the beat, exponential decay (bands 0+1 energy).
double kick(double tp, double beatMs) => exp(-tp * beatMs / 85);

/// Runs [t] at [bpm] with 17 ms frames for [seconds]; energy from [energyAt]
/// (true phase → energy). Returns the phase error vs the truth at the end
/// (beats, wrapped) and the final confidence.
(double, double) run(
  OnsetPhaseTracker t, {
  required double bpm,
  double seconds = 15,
  double trueOffset = 0,
  double Function(double tp)? energyAt,
}) {
  final beatMs = 60000 / bpm;
  var err = 0.0;
  for (var ms = 0.0; ms < seconds * 1000; ms += 17) {
    final tp = (ms / beatMs + trueOffset) % 1.0;
    final p = t.onFrame(
        nowMs: ms, bpm: bpm, energy: (energyAt ?? (x) => kick(x, beatMs))(tp));
    var e = p - tp;
    e -= e.roundToDouble();
    err = e;
  }
  return (err, t.confidence);
}

void main() {
  test('finds the kick phase at any offset, confidently', () {
    // Confidence above the default gate (4).
    for (final off in [0.0, 0.23, 0.5, 0.81]) {
      final (err, conf) =
          run(OnsetPhaseTracker(), bpm: 128, trueOffset: off);
      expect(err.abs(), lessThan(0.04), reason: 'offset $off');
      expect(conf, greaterThan(4.0));
    }
  });

  test('house: kick on the beat, 200 ms bass on the "and" -> the kick', () {
    const beatMs = 60000 / 124;
    double house(double tp) {
      final d = (tp - 0.5) % 1.0;
      final bass = d < 0.4 ? 0.6 * exp(-d * beatMs / 55) : 0.0;
      return kick(tp, beatMs) + bass;
    }

    final (err, _) = run(OnsetPhaseTracker(), bpm: 124, energyAt: house);
    expect(err.abs(), lessThan(0.05));
  });

  test('noise: confidence stays under the default gate', () {
    final r = Random(5);
    final t = OnsetPhaseTracker();
    final (_, conf) = run(t, bpm: 120, seconds: 30, energyAt: (_) => r.nextDouble());
    expect(conf, lessThan(t.confMin));
    expect(t.trusted, isFalse);
  });

  test('no confidence before 4 beats of history', () {
    final t = OnsetPhaseTracker();
    final (_, conf) = run(t, bpm: 120, seconds: 1.5);
    expect(conf, 0);
  });

  test('a >3 % tempo change clears the histogram', () {
    final t = OnsetPhaseTracker();
    run(t, bpm: 120);
    expect(t.confidence, greaterThan(3));
    t.onFrame(nowMs: 20000, bpm: 130, energy: 0);
    expect(t.confidence, 0);
  });

  test('follows a phase move within ~10 beats', () {
    final t = OnsetPhaseTracker();
    run(t, bpm: 120, trueOffset: 0);
    final (err, _) = run(t, bpm: 120, seconds: 6, trueOffset: 0.4);
    expect(err.abs(), lessThan(0.06));
  });

  test('steering: takes over at confMin, hands back once the peak flattens', () {
    const bpm = 120.0;
    const beatMs = 500.0;
    final t = OnsetPhaseTracker();
    var ms = 0.0;
    void feed(double beats, double Function(double tp) e) {
      final end = ms + beats * beatMs;
      for (; ms < end; ms += 17) {
        t.onFrame(nowMs: ms, bpm: bpm, energy: e((ms / beatMs) % 1.0));
      }
    }

    feed(12, (tp) => kick(tp, beatMs));
    expect(t.steering, isTrue);
    // Silence: the histogram decays, confidence holds (peak/mean is a
    // ratio), so feed noise to flatten it — steering must end.
    var seed = 1;
    double noise(double _) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    feed(40, noise);
    expect(t.steering, isFalse);
  });

  test('bandMode 1 (bands[0] only) and 3 (b0 + 0.5 b1) read from onBands', () {
    for (final mode in [0, 1, 2, 3]) {
      final t = OnsetPhaseTracker()..bandMode = mode;
      const beatMs = 500.0;
      var err = 0.0;
      for (var ms = 0.0; ms < 15000; ms += 17) {
        final tp = (ms / beatMs) % 1.0;
        final k = kick(tp, beatMs);
        final p = t.onBands(nowMs: ms, bpm: 120, bands: [k, 0.5 * k, 0.1]);
        var e = p - tp;
        e -= e.roundToDouble();
        err = e;
      }
      expect(err.abs(), lessThan(0.05), reason: 'mode $mode');
    }
  });

  test('useRise false: an impulse train (native isBeat) is taken as is', () {
    final t = OnsetPhaseTracker()..useRise = false;
    const beatMs = 500.0;
    var err = 0.0;
    for (var ms = 0.0; ms < 15000; ms += 17) {
      final tp = (ms / beatMs + 0.3) % 1.0;
      final impulse = tp < 17 / beatMs ? 1.0 : 0.0;
      final p = t.onFrame(nowMs: ms, bpm: 120, energy: impulse);
      var e = p - tp;
      e -= e.roundToDouble();
      err = e;
    }
    expect(err.abs(), lessThan(0.05));
    expect(t.confidence, greaterThan(4));
  });

  test('config is clamped', () {
    final t = OnsetPhaseTracker()
      ..applyRemoteConfig({
        'bl_onset_phase': 1,
        'bl_onset_conf_min': 99,
        'bl_onset_mem_beats': 1,
        'bl_onset_band': 9,
      });
    expect(t.enabled, isTrue);
    expect(t.confMin, 10);
    expect(t.memBeats, 4);
    expect(t.bandMode, 3);
  });
}

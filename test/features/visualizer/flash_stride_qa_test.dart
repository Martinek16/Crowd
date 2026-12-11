// QA break-it probes for fe_tempo_stride (uncommitted, issue-104 review).
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

MusicalFrame _f(int t,
        {bool silent = false,
        bool pulse = true,
        bool beat = false,
        bool down = false,
        bool drop = false,
        double bpm = 120}) =>
    MusicalFrame(
      nowMs: t, isSilent: silent, isConfidentPulse: pulse, beatEdge: beat,
      downbeatEdge: down, dropEdge: drop, bpm: bpm, barPhase: 0, energy: 0.7,
      subBass: 0.3, spectralCentroid: 0.5, brightnessEnv: 0.8);

final _s =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);

FlashEffect _fx() => FlashEffect()
  ..applyRemoteConfig({'fe_tempo_stride': 1, 'fe_no_pulse_off': 0});

/// Beat-edge-only driver. [bpmAt] gives tempo per beat; [barLen] beats/bar.
List<int> _run(FlashEffect fx, int beats,
    {double Function(int i)? bpmAt,
    int barLen = 4,
    int jitter = 0,
    Set<int> missed = const {},
    Set<int> drops = const {},
    int seed = 1}) {
  final rnd = Random(seed);
  final edges = <int>[];
  var prev = fx.active;
  var t = 1000.0;
  for (var i = 0; i < beats; i++) {
    final bpm = bpmAt?.call(i) ?? 120;
    final tm = t.round() + (jitter == 0 ? 0 : rnd.nextInt(2 * jitter + 1) - jitter);
    if (!missed.contains(i)) {
      fx.onMusicalFrame(
          _f(tm, beat: true, down: i % barLen == 0, drop: drops.contains(i), bpm: bpm),
          _s);
      if (fx.active != prev) edges.add(tm);
      prev = fx.active;
    }
    t += 60000 / bpm;
  }
  return [for (var i = 1; i < edges.length; i++) edges[i] - edges[i - 1]];
}

int _min(List<int> h) => h.reduce(min);

void main() {
  test('probe: tempo flapping 146..154 BPM', () {
    final h = _run(_fx(), 200, bpmAt: (i) => i.isEven ? 146 : 154);
    // ignore: avoid_print
    expect(_min(h), greaterThanOrEqualTo(700));
  });
  test('probe: 3/4 bar at 120', () {
    final h = _run(_fx(), 120, barLen: 3);
    expect(_min(h), greaterThanOrEqualTo(700));
  });
  test('probe: jitter 40 ms at 150', () {
    final h = _run(_fx(), 200, bpmAt: (_) => 150, jitter: 40);
    expect(_min(h), greaterThanOrEqualTo(700));
  });
  test('probe: drop mid-bar at 180', () {
    final h = _run(_fx(), 200, bpmAt: (_) => 180, drops: {10, 22, 35});
    expect(_min(h), greaterThanOrEqualTo(700));
  });
  test('probe: missed beats at 128', () {
    final h = _run(_fx(), 200, bpmAt: (_) => 128, missed: {5, 6, 21, 40});
    expect(_min(h), greaterThanOrEqualTo(700));
  });
  test('probe: tempo ramp 70..160', () {
    final h = _run(_fx(), 300, bpmAt: (i) => 70 + i * 0.3);
    expect(_min(h), greaterThanOrEqualTo(700));
  });
  test('probe: time jumping backwards does not freeze toggling', () {
    final fx = _fx();
    var t = 100000;
    for (var i = 0; i < 8; i++) {
      fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0), _s);
      t += 500;
    }
    // clock restarts (new session / audio clock switch)
    var changes = 0;
    var prev = fx.active;
    t = 1000;
    for (var i = 0; i < 40; i++) {
      fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0), _s);
      if (fx.active != prev) changes++;
      prev = fx.active;
      t += 500;
    }
    expect(changes, greaterThan(0));
  });
  test('probe: no-pulse hold with noPulseOff=0 is never frozen/lit forever', () {
    final fx = _fx();
    var t = 1000;
    var changes = 0;
    var prev = fx.active;
    for (var i = 0; i < 1000; i++) {
      fx.onMusicalFrame(_f(t, pulse: false), _s);
      if (fx.active != prev) changes++;
      prev = fx.active;
      t += 10;
    }
    expect(changes, greaterThan(0));
  });
}

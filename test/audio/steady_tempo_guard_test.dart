import 'package:crowd/audio/bar_cadence.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:flutter_test/flutter_test.dart';

/// `fe_steady_tempo_guard` (issue-170): under `fe_steady_pace` the published
/// tempo halving must not double the time between changes.
List<double> _gaps({
  required bool guard,
  required double from,
  required double to,
}) {
  final c = BarCadence()
    ..strideCap = true
    ..symmetryGuard = true
    ..applyRemoteConfig({'bl_prefer_stride_2': 1, 'bl_symmetry_guard': 1})
    ..sectionStride = true
    ..strideOverride = 2
    ..guardInSection = guard;
  final out = <double>[];
  var last = 0.0, pos = 0.0;
  for (var t = 0.0; t < 30000; t += 10) {
    final bpm = t < 12000 ? from : to;
    pos += 10 / (60000 / bpm);
    if (c.onFrame(
      nowMs: t,
      phase: pos % 1.0,
      bpm: bpm,
      leadMs: 0,
      beatInBar: pos.floor() % 4,
    )) {
      if (t > 15000) out.add(t - last);
      last = t;
    }
  }
  return out;
}

void main() {
  test('off: a halved tempo doubles the time between changes', () {
    for (final g in _gaps(guard: false, from: 200, to: 100)) {
      expect(g, closeTo(1200, 60));
    }
  });

  test('on: a halved tempo keeps the time between changes', () {
    final gaps = _gaps(guard: true, from: 200, to: 100);
    expect(gaps.length, greaterThan(20));
    for (final g in gaps) {
      expect(g, closeTo(600, 60));
    }
  });

  test('on: a doubled tempo is as without the guard', () {
    expect(
      _gaps(guard: true, from: 100, to: 200),
      _gaps(guard: false, from: 100, to: 200),
    );
  });

  test('a reset or the flag going off forgets the held step', () {
    for (final forget in <void Function(BarCadence)>[
      (c) => c.reset(),
      (c) => c
        ..guardInSection = false
        ..guardInSection = true,
    ]) {
      final c = BarCadence()
        ..strideCap = true
        ..symmetryGuard = true
        ..applyRemoteConfig({'bl_prefer_stride_2': 1, 'bl_symmetry_guard': 1})
        ..sectionStride = true
        ..strideOverride = 2
        ..guardInSection = true;
      var pos = 0.0;
      void run(double fromMs, double toMs, double bpm) {
        for (var t = fromMs; t < toMs; t += 10) {
          pos += 10 / (60000 / bpm);
          c.onFrame(
            nowMs: t,
            phase: pos % 1.0,
            bpm: bpm,
            leadMs: 0,
            beatInBar: pos.floor() % 4,
          );
        }
      }

      run(0, 12000, 200);
      run(12000, 20000, 100);
      expect(c.stride, 1);
      forget(c);
      run(20000, 30000, 100);
      expect(c.stride, 2);
    }
  });

  test('the flag acts only together with fe_steady_pace', () {
    bool on(Map<String, dynamic> cfg) =>
        (ShowClock()..applyRemoteConfig(cfg)).barCadence.guardInSection;
    expect(on({'fe_steady_pace': 1}), isFalse);
    expect(on({'fe_steady_tempo_guard': 1}), isFalse);
    expect(on({'fe_steady_pace': 1, 'fe_steady_tempo_guard': 1}), isTrue);
  });
}

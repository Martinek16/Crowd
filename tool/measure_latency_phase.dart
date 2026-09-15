// Does `captureLatencyUs` move the shadow grid's TICKS?
//
// The question the session of 15. 9. 2026 raised: shadow and live sit ~200-260 ms
// apart, constant in ms across a 2.4x span of tempi, and `_gridShadow.captureLatencyUs`
// was wired from the loopback calibration store with no gate while the live path
// had `se_lat_cal_enabled = 0` and applied nothing. If that value moves the
// shadow's ticks, the session's phase-bound fields are shifted by it.
//
// A grep for readers of `GridEngine.leadUs` does NOT answer this: a quantity can
// enter under one name and act under another (the anchor), which is §15.37's own
// family. So the answer comes from tick times, bisected by `replayTrace`, never
// read off a frame (§14.-1e rule 2).
//
//   dart run tool/measure_latency_phase.dart
//
// Four arms on the same golden trace:
//   A  lat = 0 throughout                        baseline
//   B  lat = 252000 from the first frame         value present from the start
//   C  lat = 0, then 252000 at t = 15 s          the shape the real app had:
//                                                the value arrives async, after
//                                                the grid is already ticking
//   D  lat = 0, then 100000 at t = 15 s          same instant, different value
//
// The pair that decides it is C vs D: same arrival instant, different magnitude.
// If the ticks differ, the magnitude enters the phase. If they are identical,
// it does not, whatever the arrival does.
import 'dart:io';

import 'package:crowd/audio/grid_trace.dart';

GridTrace _relatency(GridTrace t, int latUs, {int fromUs = 0}) => GridTrace(
      name: t.name,
      capture: t.capture,
      frames: <GridTraceFrame>[
        for (final f in t.frames)
          GridTraceFrame(
            tUs: f.tUs,
            bpm: f.bpm,
            bpmConfidence: f.bpmConfidence,
            gateSnr: f.gateSnr,
            energyLevel: f.energyLevel,
            gatingMask: f.gatingMask,
            isBeat: f.isBeat,
            beatIntensity: f.beatIntensity,
            osfTrigger: f.osfTrigger,
            onsetThreshold: f.onsetThreshold,
            nativeOsf: f.nativeOsf,
            beatInBar: f.beatInBar,
            beatsPerBar: f.beatsPerBar,
            section: f.section,
            isDropEdge: f.isDropEdge,
            captureLatencyUs: f.tUs >= fromUs ? latUs : 0,
          ),
      ],
    );

String _cmp(String name, List<int> a, List<int> b) {
  final n = a.length < b.length ? a.length : b.length;
  var maxDiff = 0;
  var firstDiffAt = -1;
  for (var i = 0; i < n; i++) {
    final d = (a[i] - b[i]).abs();
    if (d > maxDiff) maxDiff = d;
    if (d > 0 && firstDiffAt < 0) firstDiffAt = a[i];
  }
  final tail = a.length == b.length
      ? ''
      : '  COUNTS DIFFER ${a.length} vs ${b.length}';
  final where = firstDiffAt < 0
      ? ''
      : '  first at ${(firstDiffAt / 1000000).toStringAsFixed(3)} s';
  return '$name  max |dt| = ${(maxDiff / 1000).toStringAsFixed(3)} ms'
      '$where$tail';
}

void main() {
  final path = Platform.environment['TRACE'] ??
      (throw StateError('set TRACE to a GridTrace json built by '
          'tool/capture_trace.dart from the golden'));
  final trace = GridTrace.fromJsonString(File(path).readAsStringSync());
  stdout.writeln('trace $path  ${trace.frames.length} frames  '
      '${(trace.frames.last.tUs / 1000000).toStringAsFixed(1)} s');

  const switchAtUs = 15000000;
  final arms = <String, GridTrace>{
    'A lat=0': _relatency(trace, 0),
    'B lat=252000 from 0': _relatency(trace, 252000),
    'C lat=252000 from 15s': _relatency(trace, 252000, fromUs: switchAtUs),
    'D lat=100000 from 15s': _relatency(trace, 100000, fromUs: switchAtUs),
  };

  final ticks = <String, List<int>>{};
  for (final e in arms.entries) {
    final r = replayTrace(e.value);
    ticks[e.key] = r.swapUs;
    stdout.writeln('${e.key.padRight(24)} swaps ${r.swapUs.length}  '
        'epochs ${r.epochIds.toSet().length}  '
        'first ${(r.swapUs.first / 1000).toStringAsFixed(1)} ms  '
        'last ${(r.swapUs.last / 1000000).toStringAsFixed(3)} s');
    if (r.substitutes.isNotEmpty) {
      stdout.writeln('  STAND-INS: ${r.substitutes}  (not a replica, §14.1b)');
    }
  }

  stdout.writeln('');
  stdout.writeln(_cmp('A vs B (value from frame 0)      ',
      ticks['A lat=0']!, ticks['B lat=252000 from 0']!));
  stdout.writeln(_cmp('A vs C (value arrives at 15 s)   ',
      ticks['A lat=0']!, ticks['C lat=252000 from 15s']!));
  stdout.writeln(_cmp('C vs D (same instant, 252 vs 100)',
      ticks['C lat=252000 from 15s']!, ticks['D lat=100000 from 15s']!));

  // The shift after the arrival, tick by tick, so a constant offset is visible
  // as a constant rather than as a maximum.
  final a = ticks['A lat=0']!;
  final c = ticks['C lat=252000 from 15s']!;
  final n = a.length < c.length ? a.length : c.length;
  final after = <int>[
    for (var i = 0; i < n; i++)
      if (a[i] >= switchAtUs) c[i] - a[i],
  ];
  if (after.isNotEmpty) {
    after.sort();
    stdout.writeln('shift after 15 s (C - A), signed: '
        'min ${(after.first / 1000).toStringAsFixed(1)} ms  '
        'median ${(after[after.length ~/ 2] / 1000).toStringAsFixed(1)} ms  '
        'max ${(after.last / 1000).toStringAsFixed(1)} ms  '
        'n ${after.length}');
  }
}

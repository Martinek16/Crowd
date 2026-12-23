// The long stretches of real shows against the engine (issue-157): each show
// log's loudness and tempo go through the real ShowStateEngine; bass and
// sureness are not logged, so every stretch is judged in the worst case of
// four made-up ones. A change is asked for once a beat.
//
//   STUCK=logs.json flutter test tools/bench/stuck.dart
// logs: [{"id", "ticks": [[t, rms, bpm]], "gaps": [[from, to, kind, …]]}]
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crowd/audio/show_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Longest time without a change inside each gap.
List<double> _longest(
  Map<String, dynamic> log,
  bool flow,
  bool bass,
  double sure,
) {
  final ticks = (log['ticks'] as List).cast<List<dynamic>>();
  final gaps = (log['gaps'] as List).cast<List<dynamic>>();
  final engine = ShowStateEngine()
    ..applyRemoteConfig({'sst_enabled': 1, 'sst_flow_enabled': flow ? 1 : 0});
  final worst = List<double>.filled(gaps.length, 0);
  final levels = [for (final r in ticks) (r[1] as num).toDouble()]..sort();
  final usual = levels[(levels.length * 0.6).floor()];
  var last = 0.0, asked = 0.0, i = 0;
  for (var t = 0.0; i < ticks.length; t += 20) {
    while (i + 1 < ticks.length && (ticks[i + 1][0] as num) <= t) {
      i++;
    }
    if (i == ticks.length - 1) break;
    final rms = (ticks[i][1] as num).toDouble();
    final bpm = max((ticks[i][2] as num).toDouble(), 60.0);
    final s = engine.update(
      nowMs: t,
      rms: rms,
      silent: rms < 0.004,
      // Bass present: it follows the loudness. Absent: a trace of it.
      low: bass ? rms * 500 : usual * 25,
      breath: false,
      bpm: bpm,
      sureness: sure,
    );
    if (s.hit || t - asked >= 60000 / bpm) {
      asked = t;
      if (s.allowsChange(t, last)) {
        for (var g = 0; g < gaps.length; g++) {
          final from = (gaps[g][0] as num).toDouble();
          final to = (gaps[g][1] as num).toDouble();
          final d = min(t, to) - max(last, from);
          if (d > worst[g]) worst[g] = d;
        }
        last = t;
      }
    }
  }
  return worst;
}

void main() {
  test('long stretches, sst_flow_enabled off and on', () {
    final path = Platform.environment['STUCK'];
    if (path == null) {
      stdout.writeln('STUCK not set — nothing to do');
      return;
    }
    final logs = (jsonDecode(File(path).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    for (final flow in [false, true]) {
      final left = <String, int>{}, all = <String, int>{};
      for (final log in logs) {
        final runs = [
          for (final bass in [true, false])
            for (final sure in [0.0, 1.0]) _longest(log, flow, bass, sure),
        ];
        final gaps = (log['gaps'] as List).cast<List<dynamic>>();
        for (var g = 0; g < gaps.length; g++) {
          final kind = gaps[g][2] as String;
          all[kind] = (all[kind] ?? 0) + 1;
          final worst = runs.map((r) => r[g]).reduce(max);
          if (worst >= 6000) left[kind] = (left[kind] ?? 0) + 1;
        }
      }
      stdout.writeln('STUCK flow=$flow all=$all left=$left');
    }
  });
}

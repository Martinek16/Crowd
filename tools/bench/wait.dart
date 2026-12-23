// How long the shared engine makes the lights wait (issue-156): recorded
// native feature traces through the REAL TempoSureness + ShowStateEngine. An
// effect asks for a change once a second; every answer is the engine's, so
// Basic, Flash and Pulse share the result.
//
//   WAIT_DIR=<traces dir> flutter test tools/bench/wait.dart
import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/show_state.dart';
import 'package:crowd/audio/tempo_sureness.dart';
import 'package:flutter_test/flutter_test.dart';

const double _askMs = 1000;

/// (extra waiting s, changes, seconds with sound); [why] collects the waiting
/// by what held it at its end.
(double, int, double) _run(
  List<Map<String, dynamic>> rows,
  bool flow,
  Map<String, double> why,
) {
  final sure = TempoSureness()..applyRemoteConfig({'tempo_sure_enabled': 1});
  final engine = ShowStateEngine()
    ..applyRemoteConfig({
      'sst_enabled': 1,
      'sst_flow_enabled': flow ? 1 : 0,
      'sst_wait_ms': double.parse(Platform.environment['WAIT_MS'] ?? '8000'),
    });
  final levels = [for (final r in rows) (r['rms'] as num).toDouble()]..sort();
  final usual = levels[(levels.length * 0.6).floor()];
  var last = 0.0, extra = 0.0, sound = 0.0, prev = 0.0;
  var changes = 0;
  var held = '';
  for (final r in rows) {
    final t = (r['t'] as num).toDouble();
    final rms = (r['rms'] as num).toDouble();
    final bands = [for (final b in r['bands'] as List) (b as num).toDouble()];
    final s = sure.onFrame(
      nowMs: t,
      bands: bands,
      nativeOsf: (r['nativeOsf'] as num).toDouble(),
    );
    final show = engine.update(
      nowMs: t,
      rms: rms,
      silent: rms < 0.004,
      low: (r['bassRaw'] as num?)?.toDouble() ?? bands[0] + bands[1],
      breath: false,
      bpm: 120,
      sureness: s,
    );
    final on = rms > 0.5 * usual;
    if (on) sound += (t - prev) / 1000;
    prev = t;
    if (t - last >= _askMs && !show.allowsChange(t, last)) {
      held = show.holds
          ? 'waiting for the beat'
          : show.calm
          ? 'calm'
          : 'unsure tempo';
    }
    if ((show.hit || t - last >= _askMs) && show.allowsChange(t, last)) {
      // Waiting counts only while the sound is on.
      if (on && last > 0 && t - last > 1.5 * _askMs) {
        extra += (t - last - _askMs) / 1000;
        final k = 'flow=$flow $held';
        why[k] = (why[k] ?? 0) + (t - last - _askMs) / 1000;
      }
      last = t;
      changes++;
    }
  }
  return (extra, changes, sound);
}

void main() {
  test('waiting and changes per minute, sst_flow_enabled off / on', () {
    final dir = Platform.environment['WAIT_DIR'];
    if (dir == null) {
      stdout.writeln('WAIT_DIR not set — nothing to do');
      return;
    }
    final files =
        Directory(dir)
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.jsonl'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    final sum = <String, List<double>>{};
    final why = <String, double>{};
    for (final f in files) {
      final name = f.uri.pathSegments.last.replaceAll('.jsonl', '');
      final rows = [
        for (final l in f.readAsLinesSync())
          if (l.isNotEmpty) jsonDecode(l) as Map<String, dynamic>,
      ].where((r) => r['type'] == 'features').toList();
      if (rows.isEmpty) continue;
      final group = name.contains('speech') ? 'speech' : 'music';
      final minutes = (rows.last['t'] as num) / 60000;
      for (final flow in [false, true]) {
        final (extra, changes, sound) = _run(rows, flow, why);
        final g = sum.putIfAbsent('$group flow=$flow', () => [0, 0, 0, 0]);
        g[0] += extra;
        g[1] += changes;
        g[2] += sound / 60;
        g[3] += minutes;
        if (extra > 3 || group == 'speech') {
          stdout.writeln(
            '$name flow=$flow wait ${extra.toStringAsFixed(0)} s '
            'changes $changes',
          );
        }
      }
    }
    final causes = why.entries
        .map((e) => '${e.key} ${e.value.toStringAsFixed(0)}')
        .join('; ');
    stdout.writeln('BY CAUSE (s): $causes');
    for (final e in sum.entries) {
      final g = e.value;
      stdout.writeln(
        'TOTAL ${e.key}: waiting '
        '${(g[0] / g[2]).toStringAsFixed(2)} s/min of sound, '
        '${(g[1] / g[3]).toStringAsFixed(1)} changes/min '
        '(${g[3].toStringAsFixed(0)} min)',
      );
    }
  });
}

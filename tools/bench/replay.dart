// A phone's show log through the real ShowStateEngine (issue-161). The log has
// loudness, tempo and whether the tempo was sure at 10 Hz; logs before
// issue-161 have no low end, which is then taken to follow the loudness. The effect is an ideal one: it
// asks for a change every second beat.
//
//   SHOWLOGS=a.jsonl,b.jsonl CFG='{"sst_flow_enabled":1}' \
//     flutter test tools/bench/replay.dart
//
// Prints per log: gaps over 4.2 s with sound per 10 min of sound, seconds per
// minute in gaps of 6 s and more, brightness level changes, the share of ticks
// whose engine mode matches the phone's (`sm`), and with GAPS=1 every gap.
import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/show_state.dart';
import 'package:flutter_test/flutter_test.dart';

String _clock(int epochMs) =>
    DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true)
        .add(const Duration(hours: 1))
        .toIso8601String()
        .substring(11, 19);

void main() {
  test('replay show logs', () {
    final paths = Platform.environment['SHOWLOGS'];
    if (paths == null) {
      stdout.writeln('SHOWLOGS not set — nothing to do');
      return;
    }
    final cfg =
        jsonDecode(Platform.environment['CFG'] ?? '{"sst_flow_enabled":1}')
            as Map<String, dynamic>;
    // OUT: a directory for each log's change times and levels. SURE: what an
    // older log without `su` is assumed to have had (0 or 1).
    final out = Platform.environment['OUT'];
    final assumed = int.parse(Platform.environment['SURE'] ?? '1');
    for (final path in paths.split(',')) {
      final rows = [
        for (final l in File(path).readAsLinesSync())
          if (l.isNotEmpty) jsonDecode(l) as Map<String, dynamic>,
      ];
      final t0 = rows.firstWhere((r) => r['why'] == 'header')['t0'] as int;
      final ticks = [
        for (final r in rows)
          if (r['why'] == 'tick') r,
      ];
      final engine = ShowStateEngine()
        ..applyRemoteConfig({'sst_enabled': 1, ...cfg});
      var last = 0.0, asked = 0.0, i = 0, showingA = true, rested = false;
      final changes = <double>[];
      var same = 0, compared = 0;
      // Brightness: a level counts once it has stood for a second.
      var level = 0.0, levelSince = 0.0, plateau = -1.0, levelChanges = 0;
      final levels = <List<num>>[];
      final end = (ticks.last['t'] as int).toDouble();
      for (var t = 0.0; t <= end; t += 20) {
        var newTick = false;
        while (i + 1 < ticks.length && (ticks[i + 1]['t'] as int) <= t) {
          i++;
          newTick = true;
        }
        final r = ticks[i];
        final rms = (r['rms'] as num).toDouble();
        var bpm = (r['bpm'] as num).toDouble();
        if (bpm < 60) bpm = 120;
        final s = engine.update(
          nowMs: t,
          rms: rms,
          silent: rms < 0.004,
          low: (r['lo'] as num?)?.toDouble() ?? rms * 500,
          breath: false,
          bpm: bpm,
          sureness: ((r['sr'] ?? r['su'] ?? assumed) as num).toDouble(),
        );
        if (newTick && r['sm'] != null) {
          compared++;
          if (s.mode.index == r['sm']) same++;
        }
        void change() {
          changes.add(t);
          last = t;
          showingA = !showingA;
        }

        if (!s.holds && !s.over) {
          rested = false;
        } else if (!rested) {
          rested = true;
          if (showingA) change();
        }
        if (s.hit && !showingA) change();
        if (t - asked >= 2 * 60000 / bpm - 10) {
          asked = t;
          if (s.allowsChange(t, last)) change();
        }
        if ((s.level - level).abs() > 0.003) {
          level = s.level;
          levelSince = t;
        } else if (t - levelSince >= 1000 && (level - plateau).abs() > 0.05) {
          if (plateau >= 0) levelChanges++;
          plateau = level;
          levels.add([t.round(), level]);
        }
      }
      if (out != null) {
        File('$out/${path.split('/').last}.json').writeAsStringSync(
          jsonEncode({
            'ev': [for (final c in changes) c.round()],
            'levels': levels,
          }),
        );
      }
      final sound =
          ticks.where((r) => (r['rms'] as num) > 0.02).length / 600.0;
      var over4 = 0, stuckS = 0.0;
      final list = <String>[];
      final pts = [0.0, ...changes, end];
      var k = 0;
      for (var g = 0; g + 1 < pts.length; g++) {
        final from = pts[g], to = pts[g + 1];
        if (to - from < 4200) continue;
        while (k < ticks.length && (ticks[k]['t'] as int) <= from) {
          k++;
        }
        var n = 0, loud = 0;
        for (var j = k; j < ticks.length && (ticks[j]['t'] as int) <= to; j++) {
          n++;
          if ((ticks[j]['rms'] as num) > 0.02) loud++;
        }
        if (n == 0 || loud / n < 0.7) continue;
        over4++;
        if (to - from >= 6000) stuckS += (to - from) / 1000;
        list.add('${_clock(t0 + from.round())} ${((to - from) / 1000).toStringAsFixed(1)}');
      }
      stdout.writeln(
        'REPLAY ${path.split('/').last} sound=${sound.toStringAsFixed(1)}min '
        'over4/10min=${(over4 / sound * 10).toStringAsFixed(1)} '
        'stuck6=${(stuckS / sound).toStringAsFixed(2)}s/min '
        'levels=$levelChanges changes/min=${(changes.length / (end / 60000)).toStringAsFixed(1)} '
        'modeMatch=${compared == 0 ? '-' : (same * 100 / compared).toStringAsFixed(0)}%',
      );
      if (Platform.environment['GAPS'] == '1') stdout.writeln(list.join(', '));
    }
  });
}

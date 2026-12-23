// When would fe_fast_pace (with fe_steady_pace) have run every beat on a show
// log? Real FastPace and SteadyPace, fed from the tick rows (about 9 Hz).
//
//     dart run tools/bench/pace.dart LOG [LOG...]
import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/fast_pace.dart';
import 'package:crowd/audio/steady_pace.dart';

void main(List<String> args) {
  String at(num ms) =>
      '${ms ~/ 60000}:${((ms ~/ 1000) % 60).toString().padLeft(2, '0')}';
  for (final path in args) {
    // Extra keys, e.g. PACE_CFG='{"fe_fast_out_s":30}'.
    final extra = jsonDecode(Platform.environment['PACE_CFG'] ?? '{}')
        as Map<String, dynamic>;
    final fast = FastPace()..applyRemoteConfig({'fe_fast_pace': 1, ...extra});
    final steady = SteadyPace()
      ..applyRemoteConfig({'fe_steady_pace': 1, ...extra});
    var stride = 2, total = 0.0, inFast = 0.0, last = -1.0, from = 0.0;
    var bpms = <double>[];
    final spans = <String>[];
    for (final line in File(path).readAsLinesSync()) {
      if (!line.startsWith('{')) continue;
      final r = jsonDecode(line) as Map<String, dynamic>;
      if (r['why'] != 'tick') continue;
      final t = (r['t'] as num).toDouble();
      final bpm = (r['bpm'] as num).toDouble();
      final conf = (r['conf'] as num).toDouble();
      fast.update(
          nowMs: t,
          rms: (r['rms'] as num).toDouble(),
          bpm: bpm,
          confidence: conf);
      final s = steady.update(
          nowMs: t, wanted: fast.active ? 1 : 2, bpm: bpm, confidence: conf);
      final dt = last < 0 ? 0.0 : (t - last).clamp(0.0, 500.0);
      last = t;
      total += dt;
      if (s == 1) {
        inFast += dt;
        bpms.add(bpm);
      }
      if (s != stride) {
        if (s == 1) {
          from = t;
          bpms = [bpm];
        } else {
          bpms.sort();
          spans.add('${at(from)}-${at(t)} (${bpms[bpms.length ~/ 2].round()})');
        }
        stride = s;
      }
    }
    if (stride == 1) spans.add('${at(from)}-end');
    stdout.writeln(
        '${path.split('/').last.substring(0, 8)}: every beat ${(inFast / 1000).round()} s '
        'of ${(total / 1000).round()} s, ${spans.length} spans: ${spans.join(', ')}');
  }
}

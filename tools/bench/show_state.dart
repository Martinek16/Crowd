// issue-148: what the shared show state does on recorded feature traces.
//
//   SHOW_JOB=job.json flutter test tools/bench/show_state.dart
// job: {"config": "<json>", "traces": "<dir with *.jsonl>"}
// Android traces without Beat This!, so this shows the state's behaviour, not
// the phone's beat timing.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('show state over the traces', () {
    final jobPath = Platform.environment['SHOW_JOB'];
    if (jobPath == null) return;
    final job =
        jsonDecode(File(jobPath).readAsStringSync()) as Map<String, dynamic>;
    final cfg = DspConfigV2.canonicalKeys(Map<String, dynamic>.from(
        jsonDecode(File(job['config'] as String).readAsStringSync()) as Map));
    final files = Directory(job['traces'] as String)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    stdout.writeln('track sec level_p05 level_p50 level_p95 max_per_s '
        'fast_per_min drops_raw drops_sure drops_unsure quiet_pct calm_pct');
    for (final f in files) {
      DspParams.resetAll();
      DspParams.applyMap(cfg);
      final analyzer = AudioAnalyzer()..applyRemoteConfig(cfg);
      final engine = ShowStateEngine()..applyRemoteConfig({'sst_enabled': 1});
      var fast = 0, raw = 0, sureD = 0, unsure = 0, frames = 0;
      var quiet = 0, calm = 0, first = -1, last = 0;
      var prevDrop = false;
      var prevSince = -1.0;
      var maxRate = 0.0;
      double? prevLevel;
      engine.chargeFast = (_) {
        fast++;
        return true;
      };
      final levels = <double>[];
      for (final line in f.readAsLinesSync()) {
        if (line.trim().isEmpty) continue;
        final map = jsonDecode(line) as Map<String, dynamic>;
        if (map['type'] != 'features') continue;
        final t = (map['t'] as num).toInt();
        final a = analyzer.analyze(AudioFeatures.fromMap(map));
        if (a.isDropEdge && !prevDrop) raw++;
        prevDrop = a.isDropEdge;
        final s = engine.update(
          nowMs: t.toDouble(),
          rms: a.raw.rms,
          silent: a.raw.rms < 0.004,
          low: a.raw.nativeBassRaw ?? 0,
          breath: a.isPreDropBreath,
          bpm: a.bpm,
        );
        frames++;
        if (first < 0) first = t;
        if (prevLevel != null && t > last) {
          maxRate = max(maxRate, (s.level - prevLevel).abs() * 1000 / (t - last));
        }
        prevLevel = s.level;
        last = t;
        levels.add(s.level);
        if (s.mode == ShowMode.drop && s.sinceMs != prevSince) {
          s.sure >= 0.5 ? sureD++ : unsure++;
          prevSince = s.sinceMs;
        }
        if (s.holds) quiet++;
        if (s.calm) calm++;
      }
      levels.sort();
      String q(double p) =>
          levels[(p * (levels.length - 1)).round()].toStringAsFixed(2);
      final sec = (last - first) / 1000;
      stdout.writeln([
        f.uri.pathSegments.last.replaceAll('.jsonl', ''),
        sec.round(),
        q(0.05),
        q(0.5),
        q(0.95),
        maxRate.toStringAsFixed(2),
        (fast * 60 / sec).toStringAsFixed(1),
        raw,
        sureD,
        unsure,
        (100 * quiet / frames).round(),
        (100 * calm / frames).round(),
      ].join(' '));
    }
    DspParams.resetAll();
  }, timeout: const Timeout(Duration(minutes: 30)));
}

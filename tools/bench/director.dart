// What the shared engine could know per 100 ms, against the reference labels
// (issue-177): input for the calm / speech gate. Job as bench.dart.
//
//   BENCH_JOB=job.json flutter test tools/bench/director.dart
import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/audio/tempo_sureness.dart';
import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/unified_brightness_envelope.dart';
import 'package:flutter_test/flutter_test.dart';

import 'beat_ml_replay.dart';

void main() {
  test('director inputs', () {
    final job = jsonDecode(File(Platform.environment['BENCH_JOB']!).readAsStringSync()) as Map;
    final cfg = DspConfigV2.canonicalKeys({
      ...jsonDecode(File(job['config'] as String).readAsStringSync()) as Map,
      ...(job['set'] as Map? ?? {}),
    }.cast<String, dynamic>());
    final out = Directory(job['out'] as String)..createSync(recursive: true);
    for (final t in job['tracks'] as List) {
      DspParams.resetAll();
      DspParams.applyMap(cfg);
      final an = AudioAnalyzer()..applyRemoteConfig(cfg);
      final sure = TempoSureness()..applyRemoteConfig(cfg);
      final engine = ShowStateEngine()..applyRemoteConfig(cfg);
      final light = UnifiedBrightnessEnvelope()..applyRemoteConfig(cfg);
      var lastMs = -1, hit = false;
      final bml = t['bml'] == null ? null : BmlReplay(t['bml'] as String);
      final rows = <List<num>>[];
      var next = 0;
      for (final l in File(t['trace'] as String).readAsLinesSync()) {
        if (!l.contains('"features"')) continue;
        final m = jsonDecode(l) as Map<String, dynamic>;
        final ms = (m['t'] as num).toInt();
        bml?.inject(m, ms);
        final f = AudioFeatures.fromMap(m);
        final a = an.analyze(f);
        final s = sure.onFrame(
            nowMs: ms.toDouble(), bands: f.bands, nativeOsf: f.nativeOsf ?? a.gatedOsf);
        final show = engine.update(
            nowMs: ms.toDouble(),
            rms: f.rms,
            silent: f.rms < 0.004,
            low: f.nativeBassRaw ??
                (f.bands.length > 1 ? f.bands[0] + f.bands[1] : 0.0),
            breath: a.isPreDropBreath,
            bpm: a.bpm,
            sureness: s,
            beatConf: f.bmlConf,
            lowBand: f.bands.firstOrNull);
        hit |= show.hit;
        light.stepShow(
            show: show,
            dtSec: lastMs < 0 ? 0 : (ms - lastMs) / 1000,
            autoBrightnessEnabled: true);
        lastMs = ms;
        if (ms < next) continue;
        next = ms + 100;
        final u = a.unifiedState;
        double r(double v) => (v * 1000).roundToDouble() / 1000;
        rows.add([
          ms, r(f.rms), r(f.bmlConf ?? 0), r(f.bmlBpm ?? 0), a.smcLocked ? 1 : 0,
          r(an.masterClock.phaseVariance), r(f.nativeSalience ?? 0), r(s),
          r(f.nativeBassRaw ?? 0), for (final b in f.bands) r(b),
          u?.section.index ?? -1, r(u?.pulseConfidence ?? 0), r(u?.energy ?? 0),
          r(u?.tensionMemory ?? 0), a.isDropEdge ? 1 : 0, (u?.isDropEdge ?? false) ? 1 : 0,
          r(f.nativeOsf ?? 0), r(a.bpm),
          show.pace.index, show.mode.index, hit ? 1 : 0, show.light.index,
          r(show.level), r(light.brightness), r(engine.calmGate.score),
        ]);
        hit = false;
      }
      File('${out.path}/${t['name']}.json').writeAsStringSync(jsonEncode(rows));
    }
  }, timeout: Timeout.none);
}

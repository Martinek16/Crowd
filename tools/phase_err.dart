// Measures where each candidate grid sits against the KNOWN true beat of a
// generated signal. Two grids are compared, because they are not the same one:
//
//   bc  — BeatClock's flywheel (`analyzer.clockPhase`)
//   nat — the native PLL phase carried in the trace (`features.nativeBeatPhase`)
//
// The true beat is not detected, it is known: gen_signals.dart puts the kick
// exactly at k*60000/bpm, so the reference has no estimator error in it.
//
//   flutter test tools/phase_err.dart
//
// Reports the MEDIAN signed offset in beats, folded to [-0.5, 0.5), over locked
// frames only — a mean over an unlocked grid measures the search, not the lock.

import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:flutter_test/flutter_test.dart';

const _results = 'tools/results';

const _bpm = <String, double>{
  'a3_128_plain': 128,
  'b1_128_openhat': 128,
  'b3_124_house': 124,
  'c1_140_plain': 140,
  'c2_174_plain': 174,
};

Map<String, dynamic> _liveCfg() {
  final f = File(Platform.environment['CFG'] ?? '$_results/live_cfg.txt');
  if (!f.existsSync()) return {};
  final out = <String, dynamic>{};
  for (final line in f.readAsLinesSync()) {
    final i = line.indexOf('=');
    if (i <= 0) continue;
    final v = double.tryParse(line.substring(i + 1).trim());
    if (v != null) out[line.substring(0, i).trim()] = v;
  }
  return out;
}

/// Folds a phase into [-0.5, 0.5): "how far from the nearest beat, and which
/// side". Without the fold a grid sitting a hair early reads as ~1.0.
double _fold(double p) {
  var x = p % 1.0;
  if (x >= 0.5) x -= 1.0;
  return x;
}

double _r(List<double> xs) {
  if (xs.isEmpty) return 0.0;
  var c = 0.0, s = 0.0;
  for (final x in xs) {
    c += math.cos(2 * math.pi * x);
    s += math.sin(2 * math.pi * x);
  }
  return math.sqrt(c * c + s * s) / xs.length;
}

double _median(List<double> xs) {
  if (xs.isEmpty) return double.nan;
  xs.sort();
  return xs[xs.length ~/ 2];
}

void main() {
  test('flywheel vs native phase against the true beat', () {
    final window = double.parse(Platform.environment['W'] ?? '0.25');
    final extra = <String, dynamic>{
      for (final kv in (Platform.environment['EXTRA'] ?? '').split(','))
        if (kv.contains('=')) ...{
          kv.split('=')[0].trim(): double.parse(kv.split('=')[1].trim()),
        },
    };

    for (final name in _bpm.keys) {
      final trace = File('$_results/$name.golden.jsonl');
      if (!trace.existsSync()) continue;
      final beatMs = 60000.0 / _bpm[name]!;

      final analyzer = AudioAnalyzer()
        ..applyRemoteConfig({
          ..._liveCfg(),
          'bc_confirm_window_frac': window,
          ...extra,
        });

      final bcErr = <double>[];
      final natErr = <double>[];
      var lockedFrames = 0;
      var frames = 0;
      var lastBpm = 0.0;

      for (final line in trace.readAsLinesSync()) {
        final text = line.trim();
        if (text.isEmpty) continue;
        final map = jsonDecode(text) as Map<String, dynamic>;
        if (map['type'] != 'features') continue;
        final t = (map['t'] as num).toDouble();
        final f = AudioFeatures.fromMap(map);
        final a = analyzer.analyze(f);
        frames++;
        if (a.beatClockState != BeatConfidence.locked) continue;
        lockedFrames++;
        lastBpm = a.bpm;
        // Phase the true grid is at right now. A grid that is correct reports
        // the same number, so the difference is the error.
        final truePhase = (t % beatMs) / beatMs;
        bcErr.add(_fold(analyzer.clockPhase - truePhase));
        final nat = f.nativeBeatPhase;
        if (nat != null) natErr.add(_fold(nat - truePhase));
      }

      String ms(double beats) => (beats * beatMs).toStringAsFixed(0);
      // R is the resultant length of the errors read as angles. Near 1 the
      // offset is a CONSTANT lead/lag; near 0 the error walks the whole beat,
      // which means the tempo is wrong and any median of it is an artifact.
      final bc = _median(bcErr);
      final nat = _median(natErr);
      stdout.writeln('$name  locked=${(100 * lockedFrames / frames).toStringAsFixed(0)}%'
          '  bpm=${lastBpm.toStringAsFixed(1)}/${_bpm[name]!.toStringAsFixed(0)}'
          '  bc=${bc.toStringAsFixed(3)}b (${ms(bc)} ms) R=${_r(bcErr).toStringAsFixed(2)}'
          '  nat=${natErr.isEmpty ? "n/a" : "${nat.toStringAsFixed(3)}b (${ms(nat)} ms) R=${_r(natErr).toStringAsFixed(2)}"}');
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}

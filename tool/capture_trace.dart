// Turns a recording of the native pipeline into a golden feature trace (§14.1).
//
// Run:
//   dart run tool/capture_trace.dart --in raw.jsonl --out test/audio/goldens/x.json \
//       --name club_128 --capture nativeFile --device SM-G780G --app 1.5.1
//   dart run tool/capture_trace.dart --replay test/audio/goldens/x.json
//
// THE CHAIN, AND WHY IT HAS THREE LINKS
//
//   1. device   WAV -> AudioReactivePlugin.kt -> event channel -> raw.jsonl
//   2. here     raw.jsonl -> the real AudioAnalyzer -> GridTrace JSON
//   3. tests    GridTrace -> GridEngine -> compare epochs and swaps
//
// Link 1 has to happen on a device and this tool does not do it. The reason is
// the rule in §14.1: no Dart extractor. A ~250-line Dart copy of
// `computeMelWeightedOsf` would drift from the Kotlin original, and the golden
// would then measure the copy — worse than no golden, because it looks like
// coverage. So the OSF, the FFT, the mel weights and the native PLL come from
// the device or they do not come at all.
//
// Link 2 is offline and deterministic. `AudioAnalyzer` is pure Dart with no
// Flutter imports and no clock of its own, so replaying the recorded frames
// through it reproduces the real analysis exactly, on a laptop, in a second.
//
// HOW TO PRODUCE raw.jsonl
//
// Every line is one `type: "features"` map from `crowd/audio_reactive_stream`,
// exactly as the plugin sends it, in order. A `type: "telemetry"` line is read
// for `dspCaptureLatencyMs` and otherwise ignored; any other line is skipped.
// Two ways to get one, and they are NOT the same signal:
//
//   nativeFile     the plugin reads the WAV itself. No room, no microphone.
//                  The clean path, and the one to use for timeline goldens.
//   speakerToMic   play the WAV through a speaker into the phone. Carries the
//                  room and the microphone, which is the point for §14.2's
//                  first row and useless for everything else.
//
// Which one was used is written into the trace, because a trace that does not
// say cannot be compared with one that does.

import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/attack_detector.dart';
import 'package:crowd/audio/grid_engine.dart' show GridEngine, GridMode;
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/grid_trace.dart';

void main(List<String> args) {
  final opts = _parse(args);

  final fromS = double.tryParse(opts['from'] ?? '');
  final bex = opts['bex'] != null;
  final replay = opts['replay'];
  if (replay != null) {
    _replay(replay,
        expectBpm: double.tryParse(opts['expect-bpm'] ?? ''),
        fromS: fromS,
        bex: bex);
    return;
  }

  final inPath = opts['in'];
  final outPath = opts['out'];
  if (inPath == null || outPath == null) {
    stderr.writeln(_usage);
    exitCode = 2;
    return;
  }

  final capture = TraceCapture.values.firstWhere(
    (c) => c.name == (opts['capture'] ?? 'nativeFile'),
    orElse: () {
      stderr.writeln('unknown --capture; expected one of '
          '${TraceCapture.values.map((c) => c.name).join(", ")}');
      exit(2);
    },
  );

  final analyzer = AudioAnalyzer();
  final frames = <GridTraceFrame>[];
  var captureLatencyUs = 0;
  var skipped = 0;
  var lineNo = 0;

  for (final line in _readLines(inPath)) {
    lineNo++;
    final text = line.trim();
    if (text.isEmpty) continue;
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(text) as Map<String, dynamic>;
    } on FormatException catch (e) {
      stderr.writeln('$inPath:$lineNo: not JSON — $e');
      exitCode = 1;
      return;
    }
    switch (map['type']) {
      case 'telemetry':
        final ms = (map['dspCaptureLatencyMs'] as num?)?.toDouble();
        if (ms != null && ms > 0) captureLatencyUs = (ms * 1000).round();
      case 'features':
        final analyzed = analyzer.analyze(AudioFeatures.fromMap(map));
        frames.add(GridTraceFrame.fromAnalyzed(
          analyzed,
          captureLatencyUs: captureLatencyUs,
        ));
      default:
        skipped++;
    }
  }

  if (frames.isEmpty) {
    stderr.writeln('$inPath holds no "features" lines — nothing to capture.');
    exitCode = 1;
    return;
  }

  final expectBpm = double.tryParse(opts['expect-bpm'] ?? '');
  final trace = GridTrace(
    name: opts['name'] ?? _baseName(inPath),
    capture: capture,
    device: opts['device'] ?? 'unknown',
    appVersion: opts['app'] ?? 'unknown',
    micSource: opts['mic'] ?? 'unknown',
    notes: opts['notes'] ?? '',
    frames: frames,
  );

  File(outPath).writeAsStringSync(trace.toJsonString());

  final spanUs = frames.last.tUs - frames.first.tUs;
  stdout.writeln('${frames.length} frames, ${_s(spanUs)} s, '
      'capture=${capture.name}, latency=${captureLatencyUs ~/ 1000} ms'
      '${skipped > 0 ? ", $skipped other lines skipped" : ""}');
  stdout.writeln('-> $outPath');
  _report(trace, expectBpm: expectBpm, fromS: fromS, bex: bex);
}

/// The stored form of a dump is gzipped: a raw JSONL runs to ~2 MB and
/// compresses about 16x, and it is the output of a DEVICE, so it cannot be
/// regenerated by a script when a test wants it (§14.1). Both forms read here,
/// chosen by the extension, so the documented command works on either.
List<String> _readLines(String path) {
  final bytes = File(path).readAsBytesSync();
  final text = path.endsWith('.gz')
      ? utf8.decode(gzip.decode(bytes))
      : utf8.decode(bytes);
  return const LineSplitter().convert(text);
}

void _replay(String path,
    {double? expectBpm, double? fromS, bool bex = false}) {
  final trace = GridTrace.fromJsonString(File(path).readAsStringSync());
  stdout.writeln('${trace.name}: ${trace.frames.length} frames, '
      'capture=${trace.capture.name}, device=${trace.device}, '
      'app=${trace.appVersion}, mic=${trace.micSource}');
  _report(trace, expectBpm: expectBpm, fromS: fromS, bex: bex);
}

/// §14.-1c — a number without an EXPECTED VALUE is not a measurement.
///
/// "swaps 6" is a datum: it cannot be wrong, because nothing says what it
/// should have been. "swaps 6 / expected ~120 (5 %)" is a measurement, and a
/// 95 % shortfall cannot then survive a report unnoticed. One did, which is
/// why this exists.
String _vs(num actual, num? expected) {
  if (expected == null || expected <= 0) return '$actual';
  final pct = (100 * actual / expected).round();
  return '$actual / expected ~${expected.toStringAsFixed(0)}  ($pct %)';
}

void _report(GridTrace trace,
    {double? expectBpm, double? fromS, bool bex = false}) {
  // `--bex` switches the explanatory measure on for the PARALLEL numbers only;
  // it changes nothing the engine does with the picture (§6.5-e).
  final engine = GridEngine();
  if (bex) {
    engine.applyRemoteConfig(<String, dynamic>{'bex_enabled': 1});
  }
  final r = replayTrace(trace, into: engine);
  // `--from` reports on the part of the run after some instant. The start-up is
  // a different regime — ATTACK swaps on events, at about twice the grid rate —
  // and averaging it together with the locked grid gives a cv that describes
  // neither. Both numbers matter; they are not the same number.
  final cutUs = fromS == null ? null : (fromS * 1000000).round();
  final swapUs = cutUs == null
      ? r.swapUs
      : r.swapUs.where((t) => t >= cutUs).toList();
  final ivals = <int>[
    for (var i = 1; i < swapUs.length; i++) swapUs[i] - swapUs[i - 1],
  ];
  // §14.1b: a replay that substitutes any clause of the rule says so FIRST,
  // before any number it produces, because every number below is then about
  // the substitute rather than about the rule.
  if (r.substitutes.isEmpty) {
    stdout.writeln('rule            §4.3 applied in full (AttackDetector)');
  } else {
    stdout.writeln('!! NOT A CONFORMANCE RUN — ${r.substitutes.length} '
        'clause(s) served by an approximation:');
    for (final sub in r.substitutes) {
      stdout.writeln('!!   $sub');
    }
  }
  // §4.3 diagnostics: density is what the guard measures, PERIODICITY is what
  // it is trying to approximate. Both printed so the two can be compared on
  // the same material before anything is changed.
  final det = AttackDetector()
    ..applyRemoteConfig(<String, dynamic>{'atk_enabled': 1});
  final atk = <int>[];
  for (final f in trace.frames) {
    final hit = det.ingest(tUs: f.tUs, osf: f.nativeOsf);
    if (hit != null) atk.add(hit.tUs);
  }
  final spanS = trace.frames.isEmpty
      ? 0.0
      : (trace.frames.last.tUs - trace.frames.first.tUs) / 1000000.0;
  final gaps = <int>[
    for (var i = 1; i < atk.length; i++) atk[i] - atk[i - 1],
  ];
  var gcv = 0.0;
  if (gaps.length > 1) {
    final m = gaps.reduce((a, b) => a + b) / gaps.length;
    var sq = 0.0;
    for (final x in gaps) {
      sq += (x - m) * (x - m);
    }
    gcv = m > 0 ? _sqrt(sq / gaps.length) / m : 0.0;
  }
  final beatsS = expectBpm != null ? expectBpm / 60.0 : null;
  stdout.writeln('attacks         '
      '${_vs(atk.length, beatsS != null ? beatsS * spanS : null)}  '
      '${spanS > 0 ? (atk.length / spanS).toStringAsFixed(2) : "-"}/s, '
      'gap cv ${_f(gcv)}');
  // Mode residency — the first line of any "where did the swaps go" ledger.
  if (r.modeChanges.isNotEmpty) {
    final dwell = <GridMode, int>{};
    var prevT = trace.frames.first.tUs;
    var prevM = GridMode.hold;
    for (final (t, m) in r.modeChanges) {
      dwell[prevM] = (dwell[prevM] ?? 0) + (t - prevT);
      prevT = t;
      prevM = m;
    }
    dwell[prevM] = (dwell[prevM] ?? 0) + (trace.frames.last.tUs - prevT);
    final total = dwell.values.fold(0, (a, b) => a + b);
    stdout.writeln('mode            ${dwell.entries.map((e) =>
        '${e.key.name} ${(100 * e.value / total).round()} %').join('  ')}');
  }
  // Null when the run ended on an epoch that does not tick, and then there is
  // no expected swap count to compare against (§15.34).
  final finalInterval = r.finalEpoch.intervalUs;
  if (cutUs != null) {
    stdout.writeln('window          from ${_s(cutUs)} s, '
        '${r.swapUs.length - swapUs.length} earlier swaps not counted');
  }
  stdout.writeln('swaps           ${_vs(swapUs.length,
      finalInterval != null && finalInterval > 0
          ? (cutUs == null ? spanS : (trace.frames.last.tUs - cutUs) / 1000000.0) /
              (finalInterval / 1000000.0)
          : null)}');
  if (ivals.isNotEmpty) {
    final sorted = List<int>.from(ivals)..sort();
    final mean = ivals.reduce((a, b) => a + b) / ivals.length;
    var sq = 0.0;
    for (final i in ivals) {
      sq += (i - mean) * (i - mean);
    }
    final cv = mean > 0 ? (sq / ivals.length) / mean / mean : 0.0;
    stdout.writeln('interval  median ${_s(sorted[sorted.length ~/ 2])} s  '
        'min ${_s(sorted.first)} s  max ${_s(sorted.last)} s');
    stdout.writeln('cv              ${_f(cv > 0 ? _sqrt(cv) : 0)}');
    final under = ivals.where((i) => i < 334000).length;
    stdout.writeln('under 334 ms    $under'
        '${under > 0 ? "   <-- INVARIANT 2 BROKEN" : ""}');
  }
  stdout.writeln('epochs          ${r.epochIds.length}');
  final err = expectBpm != null && expectBpm > 0
      ? '  (${(100 * (r.finalEpoch.bpm - expectBpm) / expectBpm).toStringAsFixed(1)} % vs $expectBpm)'
      : '';
  stdout.writeln('final           interval '
      '${finalInterval == null ? "none (does not tick)" : _s(finalInterval)} s, '
      'stride ${r.finalEpoch.strideBeats}, '
      'bpm ${_f(r.finalEpoch.bpm)}$err');
  _parallel(r);
  _startup(trace, r, expectBpm);
  for (final (tUs, mode) in r.modeChanges) {
    stdout.writeln('  ${_s(tUs).padLeft(8)} s  ${mode.name}');
  }
}

/// §6.5-e — the two verdicts side by side, neither of them moving the picture.
///
/// The density guard answers "is this too dense to trust" with a RATE; the
/// measure answers it with periodicity. They disagree on exactly the material
/// that matters, and this prints how often, on the same frames.
void _parallel(GridTraceResult r) {
  final s = r.parallel.where((p) => p.bpm > 0).toList();
  if (s.isEmpty) {
    stdout.writeln('parallel        the measure never spoke '
        '(bex_enabled = 0 is the default)');
    return;
  }
  final held = s.where((p) => p.densityHolding).length;
  final scores = <double>[for (final p in s) p.score]..sort();
  final precs = <double>[for (final p in s) p.precision]..sort();
  final bpms = <double>[for (final p in s) p.bpm]..sort();
  stdout.writeln('parallel  n=${s.length} s   density holding $held s '
      '(${(100 * held / s.length).round()} %)');
  stdout.writeln('parallel  score     p10=${_f(scores[scores.length ~/ 10])} '
      'p50=${_f(scores[scores.length ~/ 2])} '
      'p90=${_f(scores[scores.length * 9 ~/ 10])}');
  stdout.writeln('parallel  precision p10=${_f(precs[precs.length ~/ 10])} '
      'p50=${_f(precs[precs.length ~/ 2])} '
      'p90=${_f(precs[precs.length * 9 ~/ 10])}');
  stdout.writeln('parallel  bpm       p10=${_f(bpms[bpms.length ~/ 10])} '
      'p50=${_f(bpms[bpms.length ~/ 2])} '
      'p90=${_f(bpms[bpms.length * 9 ~/ 10])}');
  // Where they disagree: the guard holding while the measure sees a grid.
  final guardHoldsGridded =
      s.where((p) => p.densityHolding && p.score >= 0.55).length;
  final guardFreeUngridded =
      s.where((p) => !p.densityHolding && p.score < 0.55).length;
  stdout.writeln('parallel  disagree  guard holds a GRIDDED second: '
      '$guardHoldsGridded   guard free on an UNGRIDDED second: '
      '$guardFreeUngridded   (threshold 0.55)');
}

/// Criterion 2b — the START-UP, measured on its own.
///
/// Never averaged together with the locked grid: ATTACK swaps on EVENTS and the
/// grid swaps on TICKS, and one number across two deliberately different
/// behaviours describes neither (owner's rule, 14. 9. 2026). The same reason
/// the locked-grid window exists.
///
/// Time to the grid is in BEATS as well as seconds: "how long was the room
/// without a grid" is a musical quantity, and five seconds is ten beats of
/// house and three of a ballad.
void _startup(GridTrace trace, GridTraceResult r, double? expectBpm) {
  final lock = r.modeChanges
      .where((m) => m.$2 == GridMode.gridLock)
      .map((m) => m.$1)
      .firstOrNull;
  if (lock == null) {
    stdout.writeln('startup         never reached the grid');
    return;
  }
  final t0 = trace.frames.first.tUs;
  final bpm = r.finalEpoch.bpm > 0 ? r.finalEpoch.bpm : (expectBpm ?? 0);
  final beatUs = bpm > 0 ? 60000000 / bpm : 0;
  final before = r.swapUs.where((t) => t < lock).toList();
  final after = r.swapUs.where((t) => t >= lock).toList();
  final afterS = (trace.frames.last.tUs - lock) / 1000000.0;
  // The rate is measured from the FIRST swap, not from the first frame: the
  // silence before anything happened is time to the grid, not a slow rate.
  final beforeS =
      before.isEmpty ? 0.0 : (lock - before.first) / 1000000.0;
  final rateAttack = beforeS > 0 ? before.length / beforeS : 0.0;
  final rateGrid = afterS > 0 ? after.length / afterS : 0.0;
  final ivals = <int>[
    for (var i = 1; i < before.length; i++) before[i] - before[i - 1],
  ];
  final minIval = ivals.isEmpty ? null : ivals.reduce((a, b) => a < b ? a : b);
  stdout.writeln('startup   grid  ${_s(lock - t0)} s'
      '${beatUs > 0 ? " = ${((lock - t0) / beatUs).toStringAsFixed(1)} beats" : ""}'
      '  (${before.length} swaps before it)');
  stdout.writeln('startup   rate  attack ${rateAttack.toStringAsFixed(2)}/s  '
      'vs grid ${rateGrid.toStringAsFixed(2)}/s  '
      '= ${rateGrid > 0 ? (rateAttack / rateGrid).toStringAsFixed(2) : "-"}x');
  stdout.writeln('startup   floor '
      '${minIval == null ? "-" : "${_s(minIval)} s min interval"}'
      '${minIval != null && minIval < 334000 ? "   <-- INVARIANT 2 BROKEN" : ""}');
}

double _sqrt(double x) {
  var g = x;
  for (var i = 0; i < 24; i++) {
    g = 0.5 * (g + x / g);
  }
  return g;
}

String _s(int us) => (us / 1000000).toStringAsFixed(3);
String _f(double v) => v.toStringAsFixed(3);
String _baseName(String p) =>
    p.split(Platform.pathSeparator).last.split('/').last.split('.').first;

Map<String, String> _parse(List<String> args) {
  final out = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (!a.startsWith('--')) continue;
    final key = a.substring(2);
    final eq = key.indexOf('=');
    if (eq >= 0) {
      out[key.substring(0, eq)] = key.substring(eq + 1);
    } else if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
      out[key] = args[++i];
    } else {
      out[key] = 'true';
    }
  }
  return out;
}

const _usage = '''
capture a golden feature trace (§14.1)

  --in <raw.jsonl[.gz]>  native event dump, one JSON map per line
  --out <trace.json>   where to write the trace
  --name <id>          trace name (default: the input's base name)
  --capture <how>      nativeFile | speakerToMic | synthetic  (default nativeFile)
  --device <model>     e.g. SM-G780G
  --app <version>      the APK that produced the dump
  --mic <source>       what getMicSource reported
  --notes <text>       anything a reader of the golden needs to know

  --replay <trace.json>   run an existing trace through GridEngine and report
  --bex                   switch the explanatory measure on for the parallel
                          numbers (it still moves nothing)
  --from <seconds>        report only on swaps after this instant (the locked
                          grid, without the ATTACK start-up mixed in)
''';

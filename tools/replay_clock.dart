// Replays a native golden trace through the real AudioAnalyzer and reports the
// BeatClock confirmation split.
//
//   dart run tools/replay_clock.dart golden_out.jsonl --bpm 128
//   dart run tools/replay_clock.dart golden_out.jsonl --bpm 128 \
//       --cfg bc_kick_weight_prelock=0.45
//
// WHY THIS EXISTS. The question "why does the clock never lock" has exactly two
// candidate answers — no native beat, or onset strength under the confirm
// threshold (beat_clock.dart:668) — and only the split between
// `confirmsByNative` and `confirmsByOnset` says which. On a device that split
// is invisible: it is on AudioAnalyzer, not on AnalyzedAudio, so nothing that
// draws or logs can see it.
//
// It cannot be answered by the on-device golden run either. A file run never
// posts to Dart (AudioReactivePlugin.kt:1368-1374, "the screen stays dark on
// purpose"), so the golden JSONL is a recording of the NATIVE stage only.
// Replaying it here is what puts the Dart stage back on top of it — offline,
// deterministic, no room, no speaker, no microphone.
//
// The native stage is NOT recomputed here. OSF, FFT, mel weights and the PLL
// come from the recording or they do not come at all; a Dart reimplementation
// would measure the copy instead of the pipeline.

import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';

const _usage = 'usage: dart run tools/replay_clock.dart <golden_out.jsonl> '
    '--bpm <n> [--cfg k=v,k=v]';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln(_usage);
    exit(2);
  }
  final path = args.first;
  double? playedBpm;
  final cfg = <String, dynamic>{};
  for (var i = 1; i < args.length - 1; i++) {
    if (args[i] == '--bpm') playedBpm = double.tryParse(args[i + 1]);
    if (args[i] == '--cfg') {
      for (final pair in args[i + 1].split(',')) {
        final kv = pair.split('=');
        if (kv.length == 2) cfg[kv[0]] = double.tryParse(kv[1]) ?? kv[1];
      }
    }
  }

  final analyzer = AudioAnalyzer();
  if (cfg.isNotEmpty) analyzer.applyRemoteConfig(cfg);

  var frames = 0;
  var firstT = -1;
  var lastT = 0;
  // Frames per state, and the confirm counters sampled once a second so a
  // stalled counter is visible as a flat run rather than as one end total.
  final stateFrames = <String, int>{};
  final bpms = <double>[];
  final osf = <double>[];
  var lastSampleT = -1;
  final samples = <String>[];

  for (final line in File(path).readAsLinesSync()) {
    final text = line.trim();
    if (text.isEmpty) continue;
    final map = jsonDecode(text) as Map<String, dynamic>;
    if (map['type'] != 'features') continue;
    final a = analyzer.analyze(AudioFeatures.fromMap(map));
    frames++;
    final t = (map['t'] as num).toInt();
    if (firstT < 0) firstT = t;
    lastT = t;

    osf.add(a.gatedOsf);
    final st = a.beatClockState.name;
    stateFrames[st] = (stateFrames[st] ?? 0) + 1;
    if (a.bpm > 0) bpms.add(a.bpm);

    if (lastSampleT < 0 || t - lastSampleT >= 1000) {
      lastSampleT = t;
      samples.add('${((t - firstT) / 1000).toStringAsFixed(0).padLeft(3)}s  '
          '${st.padRight(9)} bpm ${a.bpm.toStringAsFixed(1).padLeft(5)} '
          'conf ${a.bpmConfidence.toStringAsFixed(2)}  '
          'nat ${analyzer.clockConfirmsNative.toString().padLeft(4)} '
          'ons ${analyzer.clockConfirmsOnset.toString().padLeft(4)} '
          'mis ${analyzer.clockMisses.toString().padLeft(4)}');
    }
  }

  if (frames == 0) {
    stderr.writeln('$path holds no "features" lines');
    exit(1);
  }

  final span = (lastT - firstT) / 1000.0;
  stdout.writeln('log            $path');
  if (cfg.isNotEmpty) stdout.writeln('config         $cfg');
  stdout.writeln('frames         $frames over ${span.toStringAsFixed(1)} s '
      'of audio');
  if (bpms.isNotEmpty) {
    bpms.sort();
    stdout.writeln('bpm median     '
        '${bpms[bpms.length ~/ 2].toStringAsFixed(1)}'
        '${playedBpm != null ? "  (played ${playedBpm.toStringAsFixed(0)})" : ""}');
  }
  stdout.writeln('');
  stdout.writeln('CLOCK STATE');
  for (final k in ['locked', 'drifting', 'searching']) {
    final v = stateFrames[k] ?? 0;
    stdout.writeln('  ${k.padRight(11)}'
        '${(100.0 * v / frames).toStringAsFixed(1).padLeft(6)} %');
  }
  stdout.writeln('');
  final nat = analyzer.clockConfirmsNative;
  final ons = analyzer.clockConfirmsOnset;
  final tot = analyzer.clockConfirms;
  stdout.writeln('CONFIRMATIONS (beat_clock.dart:668)');
  stdout.writeln('  by nativeIsBeat  $nat');
  stdout.writeln('  by onsetStrength $ons');
  stdout.writeln('  total            $tot');
  stdout.writeln('  missed           ${analyzer.clockMisses}');
  if (tot == 0) {
    stdout.writeln('  -> BOTH branches dead: no crossing was ever confirmed.');
  } else if (nat == 0) {
    stdout.writeln('  -> the nativeIsBeat branch is dead.');
  } else if (ons == 0) {
    stdout.writeln('  -> the onsetStrength branch is dead.');
  }
  // What the onset branch is actually fed. `confirmThresh` is clamped to
  // [0.28, 0.55], so a run whose gatedOsf never reaches 0.28 has an onset
  // branch that cannot fire no matter how the threshold is tuned.
  osf.sort();
  double q(double f) => osf[(osf.length * f).clamp(0, osf.length - 1).floor()];
  var over28 = 0;
  var over55 = 0;
  for (final v in osf) {
    if (v > 0.28) over28++;
    if (v > 0.55) over55++;
  }
  stdout.writeln('');
  stdout.writeln('gatedOsf (what the onset branch is fed)');
  stdout.writeln('  p50 ${q(0.5).toStringAsFixed(3)}  '
      'p90 ${q(0.9).toStringAsFixed(3)}  '
      'p99 ${q(0.99).toStringAsFixed(3)}  '
      'max ${osf.last.toStringAsFixed(3)}');
  stdout.writeln('  frames > 0.28  '
      '${(100.0 * over28 / osf.length).toStringAsFixed(2)} %   '
      '> 0.55  ${(100.0 * over55 / osf.length).toStringAsFixed(2)} %');
  stdout.writeln('');
  stdout.writeln('PER SECOND');
  for (final s in samples) {
    stdout.writeln('  $s');
  }
}

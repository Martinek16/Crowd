// Replays a native golden trace through the real AudioAnalyzer AND the real
// SwapEffect, and writes a probe log that analyze_probe.dart cannot tell apart
// from a device one.
//
//   flutter test tools/replay_show.dart
//   ARMS=0,0.12,0.25 SIGNALS=b1,b3 flutter test tools/replay_show.dart
//
// WHY IT EXISTS. replay_clock.dart answers "did the clock lock", which is the
// cause. This answers the effect: how many colour swaps happened, why each
// withheld one was withheld, how long the longest hole was, and where the swap
// landed against the audio. An on-device golden run cannot answer any of that —
// a file run never posts features to Dart (AudioReactivePlugin.kt:1368-1374),
// so it produces no swaps at all — and a microphone run cannot isolate the arm
// from the room.
//
// It is a `flutter test` file rather than a `dart run` one only because
// visualizer_effects.dart imports package:flutter/material.dart. Nothing here
// asserts; the assertions live in analyze_probe.dart.

import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/beat_probe.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

const _results = 'tools/results';

/// CHECK_SRC=1: swaps that broke the "only the BarCadence tick" rule.
final srcViolations = <String>[];

void main() {
  test('replay golden traces through analyzer + SwapEffect', () {
    final arms = (Platform.environment['ARMS'] ?? '0,0.12,0.25').split(',');
    final filters = (Platform.environment['SIGNALS'] ?? '').split(',')
      ..removeWhere((s) => s.isEmpty);

    final traces = Directory(_results)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.golden.jsonl'))
        .where((f) =>
            filters.isEmpty || filters.any((s) => f.path.contains(s)))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    for (final trace in traces) {
      final name = trace.uri.pathSegments.last.replaceAll('.golden.jsonl', '');
      for (final arm in arms) {
        final tag = Platform.environment['TAG'] ?? '';
        final out = File('$_results/$name.show.w$arm$tag.jsonl');
        out.writeAsStringSync(_replay(trace, double.parse(arm)));
        stdout.writeln('${out.path}  ${out.lengthSync()} bytes');
      }
    }
    if (Platform.environment['CHECK_SRC'] == '1') {
      for (final v in srcViolations.take(20)) {
        stdout.writeln('VIOLATION $v');
      }
      expect(srcViolations, isEmpty);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}

/// The live per-version row, dumped as numeric `k=v` lines
/// (`tools/pull_live_cfg.sh`). Without it the
/// replay runs on Dart defaults — ColorMetronome off, every grid tick a swap —
/// which is NOT what the fleet runs and makes the cadence numbers unreadable
/// against a microphone sweep. Same file the probe marker is built from, so
/// both paths see one config.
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

String _replay(File trace, double window) {
  final analyzer = AudioAnalyzer();
  final effect = SwapEffect();
  final cfg = <String, dynamic>{
    ..._liveCfg(),
    'bc_confirm_window_frac': window,
    // EXTRA=k=v,k=v — one more arm on top of the window, so a matrix cell is a
    // single run rather than a second harness.
    for (final kv in (Platform.environment['EXTRA'] ?? '').split(','))
      if (kv.contains('=')) ...{
        kv.split('=')[0].trim(): double.parse(kv.split('=')[1].trim()),
      },
  };
  // The app applies the central registry first (visualizer_screen), then the
  // module fan-out. Without it every DspParams-read key (ms_break_strict,
  // bpm_range_*, …) ran on its Dart default offline while the phone ran the
  // row — found 2026-09-26. NO_REGISTRY=1 reproduces the old behaviour.
  if (Platform.environment['NO_REGISTRY'] != '1') {
    DspParams.resetAll();
    DspParams.applyMap(cfg);
  }
  analyzer.applyRemoteConfig(cfg);
  // LATECFG=<ms>: the effect gets the config only after this much trace
  // time, as on the phone (the row is fetched after capture starts).
  final lateCfgMs = int.tryParse(Platform.environment['LATECFG'] ?? '');
  var effectCfgApplied = lateCfgMs == null;
  if (effectCfgApplied) effect.applyRemoteConfig(cfg);

  final settings = VisualizerSettings(
    palette: ColorPalette.values.first,
    style: EffectStyle.basic,
  );

  final lines = <String>[];
  // The probe is normally armed by a marker file on the device; offline it
  // writes into this buffer instead, line for line.
  BeatProbe.instance.armToSink(lines.add);
  // Brightness pulses are not probe events; log them here so pulse counts
  // (pulse_cap) can be read offline: {"t":…,"e":"pulse"}.
  var curT = 0;
  effect.onBeatPulse = () => lines.add('{"t":$curT,"e":"pulse"}');
  effect.onBeatPresence =
      (v) => lines.add('{"t":$curT,"e":"bp","v":${v.toStringAsFixed(2)}}');
  // Owner rule (2026-09-26): while BarCadence leads, only its tick (bl, fs)
  // changes the colour; the watchdog only after a 4.5 s hold. CHECK_SRC=1
  // fails the run on any other swap.
  var lastSwapT = -1;
  var curPh = 0.0; // published grid phase of the frame being processed
  var leadBefore = false;
  effect.onSwapPath = (p) {
    final gap = lastSwapT < 0 ? 1 << 30 : curT - lastSwapT;
    final ok = p == 'bl' || p == 'fs' || !leadBefore ||
        (p == 'wd' && gap >= 4500);
    lines.add('{"t":$curT,"e":"src","p":"$p","lead":$leadBefore,"ok":$ok,'
        '"ph":${curPh.toStringAsFixed(3)}}');
    if (!ok) srcViolations.add('${trace.path} t=$curT path=$p gap=$gap');
    lastSwapT = curT;
  };
  // SectionLevel, one line per closed bar: intensity, trend, jump size.
  effect.onSectionBar = (i, tr, sz) => lines.add('{"t":$curT,"e":"sl",'
      '"i":${i.toStringAsFixed(3)},"tr":${tr.toStringAsFixed(3)},'
      '"sz":${sz.index},'
      '"si":${effect.sectionLevel.slowIntensity.toStringAsFixed(3)},'
      '"dr":${effect.sectionLevel.drop}}');
  effect.onStrideBar = (st, lvl) =>
      lines.add('{"t":$curT,"e":"sst","st":$st,"lvl":${lvl.index},'
          '"gc":${effect.egState.index}}');
  effect.onStrideChange = (f, to, lvl) =>
      lines.add('{"t":$curT,"e":"sstc","from":$f,"to":$to}');
  // evidence_gate: one line per resolved beat (state + confirmation) plus the
  // state transitions.
  effect.onEgBeat = (st, confirmed, missOff, reason) => lines.add(
      '{"t":$curT,"e":"eg","s":${st.index},"c":${confirmed ? 1 : 0},'
      '"moff":${missOff.isFinite ? missOff.toStringAsFixed(1) : 'null'},'
      '"why":"$reason"}');
  // Heard-onset telemetry: every BarCadence swap resolved against the onsets
  // around its beat, and what drove it.
  effect.onSwapHeard = (h) => lines.add(
      '{"t":$curT,"e":"hear","p":"${h.path}","o":${h.onset ? 1 : 0},'
      '"r":${h.regular ? 1 : 0},'
      '"off":${h.offsetMs.isFinite ? h.offsetMs.toStringAsFixed(1) : 'null'},'
      '"roff":${h.regularOffsetMs.isFinite ? h.regularOffsetMs.toStringAsFixed(1) : 'null'}}');
  // The lead comes with the callback: effectiveFireLeadMs has a side effect
  // (the adaptive lead's deadband), so reading it here would change the run.
  effect.onBlSwap = (ps, why, lead) => lines.add('{"t":$curT,"e":"blsw",'
      '"ps":"$ps","why":"$why","lead":${lead.toStringAsFixed(1)}}');
  // Onset-phase candidates' confidence (peak/mean) at every bl edge.
  effect.onOnsetCandidates = (m) => lines.add('{"t":$curT,"e":"opx",'
      '${m.entries.map((e) => '"${e.key}":${e.value.toStringAsFixed(2)}').join(',')}}');
  // bl_density_heard inputs: flywheel beats and heard onsets.
  effect.onBarBeat =
      (b) => lines.add('{"t":$curT,"e":"bt","b":${b.toStringAsFixed(1)}}');
  effect.onHeardOnset = (o, n, r, osf) => lines.add('{"t":$curT,"e":"on",'
      '"o":${o ? 1 : 0},"n":${n ? 1 : 0},"r":${r ? 1 : 0},'
      '"osf":${osf.toStringAsFixed(3)}}');
  effect.onDensity = (c, lag, st) => lines.add('{"t":$curT,"e":"clar",'
      '"c":${c.toStringAsFixed(3)},"lag":${lag.toStringAsFixed(0)},'
      '"s":${st ?? 'null'}}');
  effect.onEgState = (from, to) => lines.add(
      '{"t":$curT,"e":"eg_state","from":${from.index},"to":${to.index}}');
  effect.onJumpSwap = (_, hard) =>
      lines.add('{"t":$curT,"e":"jump","hard":$hard}');

  int? firstT;
  var lastTmp = -1 << 30;
  for (final line in trace.readAsLinesSync()) {
    final text = line.trim();
    if (text.isEmpty) continue;
    final map = jsonDecode(text) as Map<String, dynamic>;
    if (map['type'] != 'features') continue;
    final t = (map['t'] as num).toInt();
    curT = t;
    firstT ??= t;
    if (!effectCfgApplied && t - firstT >= lateCfgMs!) {
      effect.applyRemoteConfig(cfg);
      effectCfgApplied = true;
    }
    final a = analyzer.analyze(AudioFeatures.fromMap(map));
    BeatProbe.instance.onFrame(a, t);
    BeatProbe.instance.noteClock(analyzer.clockConfirmsNative,
        analyzer.clockConfirmsOnset, analyzer.clockConfirms,
        analyzer.clockMisses);
    leadBefore = effect.barCadenceLeads(t);
    curPh = a.beatPhase;
    effect.onAnalyzedAudio(a, t, settings);
    // Tempo detectors once a second: published vs every candidate, and who
    // is the source (tempo-accuracy study, 2026-09-29).
    if (t - lastTmp >= 1000) {
      lastTmp = t;
      String f(double? v) => (v ?? 0).toStringAsFixed(1);
      lines.add('{"t":$t,"e":"tmp","pub":${f(a.bpm)},'
          '"conf":${a.bpmConfidence.toStringAsFixed(2)},'
          '"clk":"${a.beatClockState.name}",'
          '"nat":${f(a.raw.nativeTempoBpm)},'
          '"natc":${(a.raw.nativeTempoConf ?? 0).toStringAsFixed(2)},'
          '"natraw":${f(a.nativeBpmRaw)},'
          '"pll":${f(a.raw.nativePllBpm)},'
          '"bank":${f(a.raw.nativeBankBpm)},'
          '"bankc":${(a.raw.nativeBankConf ?? 0).toStringAsFixed(2)},'
          '"dart":${f(a.dartBpm)},'
          '"dartc":${analyzer.dartBpmConfidence.toStringAsFixed(2)},'
          '"bex":${f(analyzer.bexBpm)},"bexst":${analyzer.bexStable},'
          '"srcN":${analyzer.bpmSourceIsNative},'
          '"srcBex":${analyzer.bexIsTempoSource},'
          '"bph":${analyzer.bpHolding},'
          '"tc":${analyzer.consensusOverrides},'
          '"per":${analyzer.periodBpm.toStringAsFixed(1)},'
          '"perc":${analyzer.periodClarity.toStringAsFixed(2)}}');
    }
  }
  return '${lines.join('\n')}\n';
}

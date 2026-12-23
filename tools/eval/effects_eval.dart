// issue-134: Flash / Pulse cadence on recorded feature traces, arm A (the
// config as given) vs arm B (A + the job's `b` keys, e.g. fe_basic_cadence=1,
// pe_clean_rings=1). Same chain as the screen: AudioAnalyzer -> noise gate ->
// MusicalConductor (ticks the ShowClock, Basic not on screen) -> effect.
// Flash and Pulse run in separate passes (one effect on screen at a time).
//
// Metrics, music frames only (a gap that spans silence is dropped):
//   flash: torch toggles, share of 1/2/3/4+-beat gaps (beat = frame bpm at
//          the toggle), CV of the gaps in ms
//   pulse: rings spawned ('pu' visual events) per minute, share of spawn
//          intervals that are a whole stride (1 or 2 beats ±15 %), CV;
//          with pe_clean_rings also the share of a 390x844 screen in colour B
//          per music frame (issue-138): b_mean, b_sd, b_swing = mean over
//          ring intervals of (max − min) inside the interval, b_p05 / b_p95
//
// It is a `flutter test` file because visualizer_effects.dart imports Flutter.
//   EFX_JOB=job.json flutter test tools/eval/effects_eval.dart
// job: {"config": "<path to config json or map>", "b": {...},
//       "traces": ["…/trace.run1.jsonl", …], "out": "…/effects.json"}
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:crowd/audio/analyzed_noise_gate.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const int _cfgDelayMs = 700;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('effects eval: Flash / Pulse A vs B', () {
    final jobPath = Platform.environment['EFX_JOB'];
    if (jobPath == null) {
      stdout.writeln('EFX_JOB not set — nothing to do');
      return;
    }
    final job =
        jsonDecode(File(jobPath).readAsStringSync()) as Map<String, dynamic>;
    final c = job['config'];
    final base = Map<String, dynamic>.from(c is String
        ? (jsonDecode(File(c).readAsStringSync()) as Map)
        : c as Map);
    // A config snapshot may nest the params.
    final cfgA = base['params'] is Map
        ? Map<String, dynamic>.from(base['params'] as Map)
        : base;
    final cfgB = {...cfgA, ...(job['b'] as Map).cast<String, dynamic>()};
    final out = <String, dynamic>{};
    final agg = <String, _Acc>{};
    for (final path in (job['traces'] as List).cast<String>()) {
      final row = <String, dynamic>{};
      for (final arm in const ['A', 'B']) {
        final cfg = DspConfigV2.canonicalKeys(arm == 'A' ? cfgA : cfgB);
        for (final fx in const ['flash', 'pulse']) {
          final acc = _run(File(path), cfg, fx);
          row['$fx.$arm'] = acc.summary(fx);
          agg.putIfAbsent('$fx.$arm', _Acc.new).add(acc);
        }
      }
      out[path] = row;
      stdout.writeln('${path.split('/').last}: ${jsonEncode(row)}');
    }
    out['ALL'] = {for (final e in agg.entries) e.key: e.value.summary(e.key.split('.').first)};
    stdout.writeln('ALL: ${jsonEncode(out['ALL'])}');
    final o = job['out'] as String?;
    if (o != null) {
      File(o).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(out));
    }
  }, timeout: const Timeout(Duration(hours: 2)));
}

class _Acc {
  final gapsBeats = <double>[]; // gap / beat interval
  final gapsMs = <double>[];
  double musicMs = 0;
  int events = 0;
  final bShare = <double>[];
  final bSwing = <double>[];
  double _bMin = 2, _bMax = -1;

  void sampleB(double v) {
    bShare.add(v);
    _bMin = min(_bMin, v);
    _bMax = max(_bMax, v);
  }

  /// A new ring interval starts: close the previous one's swing.
  void closeSwing() {
    if (_bMax >= 0) bSwing.add(_bMax - _bMin);
    _bMin = 2;
    _bMax = -1;
  }

  void add(_Acc o) {
    bShare.addAll(o.bShare);
    bSwing.addAll(o.bSwing);
    gapsBeats.addAll(o.gapsBeats);
    gapsMs.addAll(o.gapsMs);
    musicMs += o.musicMs;
    events += o.events;
  }

  Map<String, dynamic> summary(String fx) {
    double share(bool Function(double) f) => gapsBeats.isEmpty
        ? 0
        : gapsBeats.where(f).length / gapsBeats.length;
    double r3(double v) => double.parse(v.toStringAsFixed(3));
    final mean = gapsMs.isEmpty
        ? 0.0
        : gapsMs.reduce((a, b) => a + b) / gapsMs.length;
    final sd = gapsMs.length < 2
        ? 0.0
        : sqrt(gapsMs.map((g) => (g - mean) * (g - mean)).reduce((a, b) => a + b) /
            (gapsMs.length - 1));
    final m = <String, dynamic>{
      'music_min': r3(musicMs / 60000),
      'events': events,
      'per_min': musicMs > 0 ? r3(events / (musicMs / 60000)) : 0,
      'cv': mean > 0 ? r3(sd / mean) : 0,
    };
    if (fx == 'flash') {
      m['g1'] = r3(share((b) => b.round() <= 1));
      m['g2'] = r3(share((b) => b.round() == 2));
      m['g3'] = r3(share((b) => b.round() == 3));
      m['g4p'] = r3(share((b) => b.round() >= 4));
    } else {
      m['whole_stride'] = r3(share((b) =>
          (b - 1).abs() <= 0.15 || (b - 2).abs() <= 0.3));
      if (bShare.isNotEmpty) {
        final sorted = [...bShare]..sort();
        final bm = bShare.reduce((a, b) => a + b) / bShare.length;
        final bsd = sqrt(bShare
                .map((v) => (v - bm) * (v - bm))
                .reduce((a, b) => a + b) /
            bShare.length);
        m['b_mean'] = r3(bm);
        m['b_sd'] = r3(bsd);
        m['b_p05'] = r3(sorted[(0.05 * (sorted.length - 1)).round()]);
        m['b_p95'] = r3(sorted[(0.95 * (sorted.length - 1)).round()]);
        m['b_swing'] = bSwing.isEmpty
            ? 0
            : r3(bSwing.reduce((a, b) => a + b) / bSwing.length);
      }
    }
    return m;
  }
}

_Acc _run(File trace, Map<String, dynamic> cfg, String fxName) {
  DspParams.resetAll();
  final analyzer = AudioAnalyzer();
  final clock = ShowClock();
  final conductor = MusicalConductor()..showClock = clock;
  final flash = FlashEffect();
  final pulse = PulseEffectV2();
  final settings = VisualizerSettings(
      palette: ColorPalette.values.first,
      style: fxName == 'flash' ? EffectStyle.flash : EffectStyle.pulse);
  final acc = _Acc();
  var noiseFloor = kScreenNoiseFloorRms;
  var applied = false;
  var lastT = -1;
  var lastEventT = -1;
  var spanSilent = false;
  var wasOn = flash.torchOn;
  double bpmNow = 0;
  var lastPaintT = 0;

  void onEvent(int t) {
    acc.events++;
    if (lastEventT >= 0 && !spanSilent && bpmNow > 0) {
      final g = (t - lastEventT).toDouble();
      acc.gapsMs.add(g);
      acc.gapsBeats.add(g / (60000 / bpmNow));
    }
    lastEventT = t;
    spanSilent = false;
  }

  var tNow = 0;
  pulse.onVisualEvent = (p, _) {
    if (p == 'pu') {
      onEvent(tNow);
      acc.closeSwing();
    }
  };

  for (final line in trace.readAsLinesSync()) {
    final text = line.trim();
    if (text.isEmpty) continue;
    final map = jsonDecode(text) as Map<String, dynamic>;
    if (map['type'] != 'features') continue;
    final t = (map['t'] as num).toInt();
    if (!applied && t >= _cfgDelayMs) {
      DspParams.resetAll();
      DspParams.applyMap(cfg);
      analyzer.applyRemoteConfig(cfg);
      conductor.applyRemoteConfig(cfg);
      clock.applyRemoteConfig(cfg);
      flash.applyRemoteConfig(cfg);
      pulse.applyRemoteConfig(cfg);
      noiseFloor = noiseFloorFromConfig(cfg, noiseFloor);
      applied = true;
    }
    final raw = analyzer.analyze(AudioFeatures.fromMap(map));
    final a = applyAnalyzedNoiseGate(raw, noiseFloor);
    final frame = conductor.update(a, t, tickClock: true);
    if (frame == null) continue;
    tNow = t;
    if (frame.isSilent) {
      spanSilent = true;
    } else if (lastT >= 0) {
      acc.musicMs += min(250, t - lastT);
    }
    lastT = t;
    if (frame.bpm > 0) bpmNow = frame.bpm;
    if (fxName == 'flash') {
      flash.onMusicalFrame(frame, settings);
      if (flash.torchOn != wasOn) {
        wasOn = flash.torchOn;
        if (!frame.isSilent) onEvent(t);
      }
    } else {
      pulse.onMusicalFrame(frame, settings);
      // Rings age and leave in paint(), as on the screen (one paint/frame).
      final rec = ui.PictureRecorder();
      pulse.paint(Canvas(rec), const Size(390, 844), const Color(0xFF203040),
          const Color(0xFFC06F1E), settings, (t - lastPaintT).toDouble());
      rec.endRecording().dispose();
      lastPaintT = t;
      if (pulse.cleanActive && !frame.isSilent) {
        acc.sampleB(pulse.cleanBShare(const Size(390, 844)));
      }
    }
  }
  DspParams.resetAll();
  return acc;
}

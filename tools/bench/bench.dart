// Automatic test bench (issue-147): recorded native feature traces + replayed
// Beat This! Live output (tools/bench/gen_btl.py) -> the REAL AudioAnalyzer
// with BTL active -> the screen's noise gate -> Basic (SwapEffect), Flash and
// Pulse exactly as tools/eval/run_eval.dart / effects_eval.dart drive them.
// Writes raw events per track and effect; tools/bench/score.py scores them.
//
//   BENCH_JOB=job.json flutter test tools/bench/bench.dart
// job: {"config": "<json path>", "set": {key: value,…} (overlay, optional),
//       "tracks": [{"name":…, "trace":…, "btl":…}], "out": "<dir>",
//       "effects": ["basic", …] (optional, default all four)}
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crowd/audio/analyzed_noise_gate.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/audio/show_state.dart'; //SHOW
import 'package:crowd/audio/tempo_sureness.dart'; //SHOW
import 'package:crowd/common/models.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const int _cfgDelayMs = 700;

class _Btl {
  _Btl(String path) {
    for (final l in File(path).readAsLinesSync()) {
      if (l.isEmpty) continue;
      final r = jsonDecode(l) as List;
      t.add((r[0] as num).toDouble());
      bpm.add((r[1] as num).toDouble());
      conf.add((r[2] as num).toDouble());
      beatAge.add((r[3] as num).toDouble());
      downAge.add((r[4] as num).toDouble());
    }
  }
  final t = <double>[], bpm = <double>[], conf = <double>[];
  final beatAge = <double>[], downAge = <double>[];
  int _i = 0;

  /// Adds the BTL fields of the snapshot valid at [ms] to a feature map.
  void inject(Map<String, dynamic> m, int ms) {
    while (_i + 1 < t.length && t[_i + 1] <= ms) {
      _i++;
    }
    if (t.isEmpty || t[_i] > ms || bpm[_i] <= 0) return;
    final dt = ms - t[_i];
    m['btlBpm'] = bpm[_i];
    m['btlConf'] = conf[_i];
    m['btlBeatAgeMs'] = beatAge[_i] + dt;
    if (downAge[_i] >= 0) m['btlDownAgeMs'] = downAge[_i] + dt;
    m['btlRunMs'] = 24.0;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bench: corpus through the real chain, all four effects', () {
    final jobPath = Platform.environment['BENCH_JOB'];
    if (jobPath == null) {
      stdout.writeln('BENCH_JOB not set — nothing to do');
      return;
    }
    final job =
        jsonDecode(File(jobPath).readAsStringSync()) as Map<String, dynamic>;
    final base = Map<String, dynamic>.from(
        jsonDecode(File(job['config'] as String).readAsStringSync()) as Map);
    final cfg = {...base, ...((job['set'] as Map?)?.cast<String, dynamic>() ?? {})};
    final outDir = Directory(job['out'] as String)..createSync(recursive: true);
    final effects = (job['effects'] as List?)?.cast<String>() ??
        const ['basic', 'flash', 'pulse', 'flow'];
    for (final t in (job['tracks'] as List).cast<Map<String, dynamic>>()) {
      final name = t['name'] as String;
      final res = <String, dynamic>{};
      for (final fx in effects) {
        res[fx] = _run(File(t['trace'] as String),
            t['btl'] == null ? null : _Btl(t['btl'] as String), cfg, fx);
      }
      File('${outDir.path}/$name.json').writeAsStringSync(jsonEncode(res));
      stdout.writeln('bench $name');
    }
  }, timeout: const Timeout(Duration(hours: 3)));
}

Map<String, dynamic> _run(
    File trace, _Btl? btl, Map<String, dynamic> cfg, String fx) {
  DspParams.resetAll();
  final analyzer = AudioAnalyzer();
  analyzer.applyRemoteConfig(const {'bpm_range_min': 40.0, 'bpm_range_max': 192.0});
  final clock = ShowClock();
  final conductor = MusicalConductor()..showClock = clock;
  final swap = SwapEffect();
  final flash = FlashEffect();
  final pulse = PulseEffectV2();
  final flow = BarsEffect();
  final engine = ShowStateEngine(); //SHOW
  final sureness = TempoSureness(); //SHOW
  final settings = VisualizerSettings(
      palette: ColorPalette.values.first,
      style: fx == 'basic'
          ? EffectStyle.basic
          : (fx == 'flash' ? EffectStyle.flash : EffectStyle.pulse)); // Flow has no own settings
  final events = <List<num>>[]; // [t, bpm]
  final drops = <int>[];
  final silent = <List<int>>[];
  var silentFrom = -1;
  var noiseFloor = kScreenNoiseFloorRms;
  var applied = false;
  var tNow = 0;
  double bpmNow = 0;
  var wasOn = flash.torchOn;
  var lastPaintT = 0;
  var btlFrames = 0, frames = 0;
  void ev(int t) => events.add([t, double.parse(bpmNow.toStringAsFixed(2))]);
  swap.onSwapPath = (_) => ev(tNow);
  pulse.onVisualEvent = (p, _) {
    if (p == 'pu') ev(tNow);
  };
  for (final line in trace.readAsLinesSync()) {
    final text = line.trim();
    if (text.isEmpty) continue;
    final map = jsonDecode(text) as Map<String, dynamic>;
    if (map['type'] != 'features') continue;
    final t = (map['t'] as num).toInt();
    tNow = t;
    btl?.inject(map, t);
    if (!applied && t >= _cfgDelayMs) {
      DspParams.resetAll();
      DspParams.applyMap(cfg);
      analyzer.applyRemoteConfig(cfg);
      conductor.applyRemoteConfig(cfg);
      clock.applyRemoteConfig(cfg);
      swap.applyRemoteConfig(cfg);
      flash.applyRemoteConfig(cfg);
      pulse.applyRemoteConfig(cfg);
      flow.applyRemoteConfig(cfg);
      engine.applyRemoteConfig(cfg); //SHOW
      sureness.applyRemoteConfig(cfg); //SHOW
      noiseFloor = noiseFloorFromConfig(cfg, noiseFloor);
      applied = true;
    }
    final raw = analyzer.analyze(AudioFeatures.fromMap(map));
    frames++;
    if (raw.btlActive) btlFrames++;
    if (raw.isDropEdge) drops.add(t);
    final a = applyAnalyzedNoiseGate(raw, noiseFloor);
    if (a.bpm > 0) bpmNow = a.bpm;
    ShowState? show; //SHOW
    final sure = sureness.onFrame( //SHOW
        nowMs: t.toDouble(), //SHOW
        bands: raw.raw.bands, //SHOW
        nativeOsf: raw.raw.nativeOsf ?? raw.gatedOsf); //SHOW
    if (engine.enabled) { //SHOW
      show = engine.update( //SHOW
          nowMs: t.toDouble(), //SHOW
          rms: raw.raw.rms, //SHOW
          silent: a.raw.rms <= 0 || raw.raw.rms < 0.004, //SHOW
          low: raw.raw.nativeBassRaw ?? //SHOW
              (raw.raw.bands.length > 1 //SHOW
                  ? raw.raw.bands[0] + raw.raw.bands[1] //SHOW
                  : 0.0), //SHOW
          breath: raw.isPreDropBreath, //SHOW
          bpm: raw.bpm, //SHOW
          sureness: sure); //SHOW
    } //SHOW
    conductor.showState = show; //SHOW
    swap.showState = show; //SHOW
    if (fx == 'basic') {
      swap.onAnalyzedAudio(a, t, settings);
      continue;
    }
    final asBasic = show != null && fx == 'flash'; //SHOW
    var tick = true;
    tick = !asBasic; //SHOW
    final frame = conductor.update(a, t, tickClock: tick);
    if (asBasic) { //SHOW
      flash.followBasic(a, t, settings, show); //SHOW
      if (flash.torchOn != wasOn) { //SHOW
        wasOn = flash.torchOn; //SHOW
        ev(t); //SHOW
      } //SHOW
      continue; //SHOW
    } //SHOW
    if (frame == null) continue;
    if (frame.bpm > 0) bpmNow = frame.bpm;
    if (frame.isSilent) {
      if (silentFrom < 0) silentFrom = t;
    } else if (silentFrom >= 0) {
      silent.add([silentFrom, t]);
      silentFrom = -1;
    }
    if (fx == 'flash') {
      flash.onMusicalFrame(frame, settings);
      if (flash.torchOn != wasOn) {
        wasOn = flash.torchOn;
        if (!frame.isSilent) ev(t);
      }
    } else if (fx == 'flow') {
      // What Flow shows of a beat: its glow (the tide itself never jumps).
      flow.onMusicalFrame(frame, settings);
      if (frame.beatEdge && !frame.isSilent) ev(t);
    } else {
      pulse.onMusicalFrame(frame, settings);
      final rec = ui.PictureRecorder();
      pulse.paint(Canvas(rec), const Size(390, 844), const Color(0xFF203040),
          const Color(0xFFC06F1E), settings, (t - lastPaintT).toDouble());
      rec.endRecording().dispose();
      lastPaintT = t;
    }
  }
  if (silentFrom >= 0) silent.add([silentFrom, tNow]);
  DspParams.resetAll();
  return {
    'events': events,
    'drops': drops,
    'silent': silent,
    'btl_share': frames == 0 ? 0 : btlFrames / frames,
    'end': tNow,
  };
}

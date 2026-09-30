// The offline show: corpus WAV -> real native DSP (JVM harness) -> real
// AudioAnalyzer -> the screen's noise gate -> real SwapEffect, and the event log
// the metrics are computed from. Driven by tools/eval/eval.py; not run by hand.
//
//   EVAL_JOB=eval/out/job.json flutter test tools/eval/run_eval.dart
//
// It is a `flutter test` file only because visualizer_effects.dart imports
// package:flutter. Nothing here asserts; scoring lives in tools/eval/metrics.py.
//
// What is the app's code and what is modelled here — see tools/eval/README.md,
// "Fidelity". In short: the native DSP, AudioAnalyzer, the noise gate and
// SwapEffect run unchanged; the config timing, the brightness loop of
// VisualizerScreen and the clock (audio time instead of DateTime.now) are
// modelled.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crowd/audio/analyzed_noise_gate.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/brightness_env.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// VisualizerScreen._noiseFloorRms. The screen gates every analysed frame with
/// it before the effect sees it (visualizer_screen.dart `_applyNoiseGate`).
const double _screenNoiseFloorRms = 0.020;

/// Native feature rate the phone asks for (QualityProfile.balanced/high).
const int _featureHz = 60;

void main() {
  // Some telemetry singletons touch platform services; without a binding they
  // only log a warning, but the warning buries the real output.
  TestWidgetsFlutterBinding.ensureInitialized();
  test('eval: corpus through the real pipeline', () {
    final jobPath = Platform.environment['EVAL_JOB'];
    if (jobPath == null) {
      stdout.writeln('EVAL_JOB not set — nothing to do');
      return;
    }
    final job = jsonDecode(File(jobPath).readAsStringSync()) as Map<String, dynamic>;
    final cfg = Map<String, dynamic>.from(job['config'] as Map);
    final harness = job['harness'] as String;
    final cfgDelayMs = (job['cfg_delay_ms'] as num?)?.toInt() ?? 700;
    final runs = (job['runs'] as num?)?.toInt() ?? 2;
    final clock = job['clock'] as String? ?? 'audio';
    final seed = (job['seed'] as num?)?.toInt() ?? 1;

    for (final t in (job['tracks'] as List).cast<Map<String, dynamic>>()) {
      final out = Directory(t['out'] as String)..createSync(recursive: true);
      for (var run = 1; run <= runs; run++) {
        final native = _nativeConfig(cfg);
        final nativePath = '${out.path}/native_cfg.json';
        File(nativePath).writeAsStringSync(jsonEncode(native));
        final tracePath = '${out.path}/trace.run$run.jsonl';
        final r = Process.runSync(
          harness,
          ['--wav', t['wav'] as String, '--out', tracePath, '--cfg', nativePath],
          runInShell: true,
        );
        if (r.exitCode != 0) {
          throw StateError('jvm-harness failed on ${t['wav']}: ${r.stderr}');
        }
        // Seed per run: in `wall` mode two runs see different jitter, which is
        // the point — it shows what the phone's DateTime.now() does to R7.
        final events = _replay(File(tracePath), cfg, cfgDelayMs,
            clock: clock, rng: Random(seed * 1000 + run));
        File('${out.path}/events.run$run.jsonl').writeAsStringSync(events);
        stdout.writeln('${t['name']} run $run: ${out.path}');
      }
    }
  }, timeout: const Timeout(Duration(hours: 2)));
}

/// What the plugin receives: `DspParams.nativeConfigMap()` after the row has
/// been applied to the registry (visualizer_screen `pushNativeConfig`), plus
/// the feature rate. Offline it is applied before the first frame; on the
/// phone the first ~0.7 s run on the registry defaults — see README Fidelity.
Map<String, dynamic> _nativeConfig(Map<String, dynamic> cfg) {
  DspParams.resetAll();
  DspParams.applyMap(cfg);
  final m = <String, dynamic>{...DspParams.nativeConfigMap(), 'featureHz': _featureHz};
  DspParams.resetAll();
  return m;
}

String _fmt(double v, [int d = 3]) => v.isFinite ? v.toStringAsFixed(d) : 'null';

/// `clock`: `audio` hands the effect the frame's audio time (the phone with
/// `se_audio_clock` on). `wall` models the phone's default, `DateTime.now()` at
/// delivery: the audio time plus a delivery delay of 15 ms + uniform 0–20 ms per
/// frame (platform channel + UI thread; a model, not a measurement — Phase 3's
/// device log replaces it), never earlier than the previous frame.
String _replay(File trace, Map<String, dynamic> cfg, int cfgDelayMs,
    {required String clock, required Random rng}) {
  DspParams.resetAll();
  final analyzer = AudioAnalyzer();
  // BeatDetector's bpm_range_* bounds are STATIC: they outlive the analyzer, so
  // run 2 would start on run 1's row (80 BPM floor) instead of the compiled
  // 40/192 — on the phone, the second show in one process does the same
  // (SPEC G10). Put the compiled values back through the config path, which
  // every app version has. Must match beat_detector.dart `_minBpm`/`_maxBpm`;
  // a drift shows up as deterministic = false.
  analyzer.applyRemoteConfig(const {'bpm_range_min': 40.0, 'bpm_range_max': 192.0});
  final effect = SwapEffect();
  final settings = VisualizerSettings(
    palette: ColorPalette.values.first,
    style: EffectStyle.basic,
  );
  final brt = _BrightnessModel(resolveColors(settings), cfg);

  final lines = <String>[];
  var t = 0;
  var colour = 0;
  var bpm = 0.0;
  var conf = 0.0;
  var state = 'searching';
  var brightness = brt.value;

  void row(String why, {Map<String, Object?> extra = const {}}) {
    final m = <String, Object?>{
      't': t,
      'c': colour,
      'b': double.parse(_fmt(brightness)),
      'why': why,
      'bpm': double.parse(_fmt(bpm, 1)),
      'conf': double.parse(_fmt(conf, 2)),
      'st': state,
      ...extra,
    };
    lines.add(jsonEncode(m));
  }

  // Every colour commit in SwapEffect goes through one of its _commit* paths,
  // each of which toggles A/B and reports its path tag here.
  effect.onSwapPath = (path) {
    colour = 1 - colour;
    row('swap:$path');
  };
  // In-canvas white pulse. Painted only when se_pulse_gain > 0.
  effect.onBeatPulse = () => row('pulse');

  var prevPhase = 0.0;
  var lastNow = -1;
  var cfgApplied = false;
  var nextBrtMs = 0;
  row('start');
  for (final line in trace.readAsLinesSync()) {
    final text = line.trim();
    if (text.isEmpty) continue;
    final map = jsonDecode(text) as Map<String, dynamic>;
    if (map['type'] != 'features') continue;
    t = (map['t'] as num).toInt();
    // The phone applies the row to all three consumers in one go once the
    // fetch returns (visualizer_screen `_fetchAndApplyRemoteConfig`).
    if (!cfgApplied && t >= cfgDelayMs) {
      DspParams.resetAll();
      DspParams.applyMap(cfg);
      analyzer.applyRemoteConfig(cfg);
      effect.applyRemoteConfig(cfg);
      brt.configure(cfg);
      cfgApplied = true;
      row('cfg');
    }
    final a = applyAnalyzedNoiseGate(
        analyzer.analyze(AudioFeatures.fromMap(map)), _screenNoiseFloorRms);
    bpm = a.bpm;
    conf = a.bpmConfidence;
    state = a.beatClockState.name;
    // The published grid's beat: the phase wraps. This is what the swap
    // timing is built on, so it is what the beat F-measure scores.
    if (bpm > 0 && a.beatPhase < prevPhase - 0.5) row('beat');
    prevPhase = a.beatPhase;
    // VisualizerScreen: brightness first, then the effect, same frame.
    if (t >= nextBrtMs) {
      brightness = brt.step(t, effect);
      nextBrtMs = t + 100;
      row('tick');
    }
    var now = t;
    if (clock == 'wall') {
      now = max(lastNow, t + 15 + rng.nextInt(21));
      lastNow = now;
    }
    effect.onAnalyzedAudio(a, now, settings);
  }
  DspParams.resetAll();
  return '${lines.join('\n')}\n';
}

/// VisualizerScreen._updateAutoBrightness, the `brt_env` branch (live on
/// 1.6.7), on a 0–1 panel scale with the battery cap at 1.0. The legacy
/// energy-LPF and `brt_stepped` branches are not modelled: with either active
/// the value is reported as NaN so no brightness metric is computed from a
/// guess. The screen's startup SilenceDetector dim (8 %) is not modelled.
class _BrightnessModel {
  _BrightnessModel(List<Color> colours, Map<String, dynamic> _) {
    var sum = 0.0;
    for (final c in colours) {
      sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
    }
    final avgLum = (sum / colours.length).clamp(0.0, 1.0);
    floor = (0.15 + avgLum * 0.07).clamp(0.15, 0.22);
    ceiling = (0.40 + avgLum * 0.35).clamp(0.40, 0.75);
    value = (floor + ceiling) / 2.0;
  }

  late final double floor;
  late final double ceiling;
  late double value;
  // Before the config arrives the screen runs the legacy branch, which is not
  // modelled; the seed value is held until then.
  bool _env = false;
  bool _modelled = true;
  int _lastMs = -1;

  void configure(Map<String, dynamic> cfg) {
    _env = (cfgDouble(cfg, 'brt_env') ?? 0) >= 0.5;
    final stepped = (cfgDouble(cfg, 'brt_stepped') ?? 0) >= 0.5;
    _modelled = _env && !stepped;
  }

  double step(int nowMs, SwapEffect eff) {
    if (!_modelled) return double.nan;
    if (!_env) return value;
    final dt = _lastMs >= 0 ? (nowMs - _lastMs).clamp(10, 1000).toDouble() : 100.0;
    _lastMs = nowMs;
    final target = brtEnvTarget(
      intensity: eff.sectionLevel.intensity,
      presence: eff.beatPresence,
      floor: floor,
      ceiling: ceiling,
    );
    final calmed = target * eff.calmBrightnessScale;
    value = brtEnvStep(value, calmed < floor ? floor : calmed, dt)
        .clamp(floor, ceiling);
    return value;
  }
}

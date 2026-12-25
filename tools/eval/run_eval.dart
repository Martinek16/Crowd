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
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/audio/tempo_sureness.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/core/show_log.dart';
import 'package:crowd/features/visualizer/brightness_env.dart';
import 'package:crowd/features/visualizer/unified_brightness_envelope.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../bench/beat_ml_replay.dart';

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
    final baseCfg = Map<String, dynamic>.from(job['config'] as Map);
    final harness = job['harness'] as String;
    final cfgDelayMs = (job['cfg_delay_ms'] as num?)?.toInt() ?? 700;
    final runs = (job['runs'] as num?)?.toInt() ?? 2;
    final clock = job['clock'] as String? ?? 'audio';
    final seed = (job['seed'] as num?)?.toInt() ?? 1;
    final tempoLog = job['tempo_log'] == true;
    // `effects`: 'basic' writes events.run{i}.jsonl, 'flash' flash.run{i}.jsonl.
    final effects = (job['effects'] as List?)?.cast<String>() ?? const ['basic'];

    for (final t in (job['tracks'] as List).cast<Map<String, dynamic>>()) {
      final out = Directory(t['out'] as String)..createSync(recursive: true);
      // Optional per-track overrides (tools/eval/sweep.py): many arms in one process.
      final over = t['set'] as Map?;
      final cfg = DspConfigV2.canonicalKeys(
          over == null ? baseCfg : {...baseCfg, ...over.cast<String, dynamic>()});
      for (var run = 1; run <= runs; run++) {
        final native = _nativeConfig(cfg);
        final nativePath = '${out.path}/native_cfg.json';
        File(nativePath).writeAsStringSync(jsonEncode(native));
        // `trace`: a native feature trace recorded on a phone (field golden,
        // `t` relative to its first frame) is replayed as is — real music
        // through a real mic, no harness. Otherwise the harness runs the WAV.
        final given = t['trace'] as String?;
        final tracePath = given ?? '${out.path}/trace.run$run.jsonl';
        if (given == null) {
          final r = Process.runSync(
            harness,
            ['--wav', t['wav'] as String, '--out', tracePath, '--cfg', nativePath],
            runInShell: true,
          );
          if (r.exitCode != 0) {
            throw StateError('jvm-harness failed on ${t['wav']}: ${r.stderr}');
          }
        }
        // Seed per run: in `wall` mode two runs see different jitter, which is
        // the point — it shows what the phone's DateTime.now() does to R7.
        for (final fx in effects) {
          final events = _replay(File(tracePath), cfg, cfgDelayMs,
              clock: clock, rng: Random(seed * 1000 + run), tempoLog: tempoLog,
              bml: t['bml'] as String?,
              flashShow: fx == 'flash',
              show: job['show'] == true || cfgBool(cfg, 'scg_enabled') == true);
          File('${out.path}/${fx == 'flash' ? 'flash' : 'events'}.run$run.jsonl')
              .writeAsStringSync(events);
        }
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

/// `clock`: `audio` hands the effect the frame's audio time (the phone with
/// `se_audio_clock` on). `wall` models the phone's default, `DateTime.now()` at
/// delivery: the audio time plus a delivery delay of 15 ms + uniform 0–20 ms per
/// frame (platform channel + UI thread; a model, not a measurement — Phase 3's
/// device log replaces it), never earlier than the previous frame.
String _replay(File trace, Map<String, dynamic> cfg, int cfgDelayMs,
    {required String clock, required Random rng, bool tempoLog = false,
    String? bml, bool show = false, bool flashShow = false}) {
  // The beat model's recorded output (tools/bench); without it the eval runs
  // on the old trackers, as `make eval` does.
  final model = bml == null ? null : BmlReplay(bml);
  DspParams.resetAll();
  final analyzer = AudioAnalyzer();
  // Since issue-3 the bpm_range_* bounds are per detector, so a new analyzer
  // already starts on 40/192 and this line is a no-op. It stays for older refs
  // that `compare.py` runs with THIS runner: there the bounds are STATIC and
  // run 2 would start on run 1's row. Must match beat_detector.dart
  // `_minBpm`/`_maxBpm`; a drift shows up as deterministic = false.
  analyzer.applyRemoteConfig(const {'bpm_range_min': 40.0, 'bpm_range_max': 192.0});
  final effect = SwapEffect();
  // Flash as the screen drives it: with the shared state it follows Basic's
  // moments, without it the conductor's frames.
  final flash = FlashEffect();
  final showClock = ShowClock();
  final conductor = MusicalConductor()..showClock = showClock;
  var torchOn = flash.torchOn;
  final settings = VisualizerSettings(
    palette: ColorPalette.values.first,
    style: flashShow ? EffectStyle.flash : EffectStyle.basic,
  );
  final brt = _BrightnessModel(resolveColors(settings), cfg);
  // The shared state the app runs since build 186. Off unless asked for, so
  // older totals stay comparable (issue-177).
  final engine = ShowStateEngine();
  final sureness = TempoSureness();
  final wide = UnifiedBrightnessEnvelope();
  var lastShowMs = -1;

  final lines = <String>[];
  // The phone's own show-log class: same rows, same schema, same code.
  final log = ShowLog(lines.add)
    ..header(0, {
      'source': 'eval',
      'clock': clock,
      'palette': resolveColors(settings).take(2).map(colorToHex).toList(),
    });

  // Every colour commit in SwapEffect goes through one of its _commit* paths,
  // each of which toggles A/B and reports its path tag here.
  effect.onSwapPath = log.swap;
  // In-canvas white pulse. Painted only when se_pulse_gain > 0.
  effect.onBeatPulse = log.pulse;
  effect.onBarBeat = (_) => log.gridBeat();
  // Same optional rows as the phone (work/issue-95.md): withheld swaps,
  // regular onsets, and the R1 state on tick rows.
  effect.onSwapBlocked = log.held;
  effect.onHeardOnset = (_, _, regular, _) {
    if (regular) log.onset();
  };
  // Diagnostics for the analyst: which phase source and lead each BarCadence
  // swap used (rows the metrics ignore).
  effect.onBlSwap = (ps, why, lead) =>
      log.marker('blsw', {'ps': ps, 'sw': why, 'lead': double.parse(lead.toStringAsFixed(1))});
  effect.onBarEvent = (e, f) {
    if (e.startsWith('calm') || e == 'dyn' || e == 'dh_rate') log.marker(e, f);
  };
  // Heard-pulse clarity every 0.5 s (rows the metrics ignore): calibrates
  // DensityHeard on phone traces (work/issue-18.md).
  effect.onDensity = (c8, lag, stride) => log.marker('dh', {
        'c8': double.parse(c8.toStringAsFixed(3)),
        'c3': double.parse(effect.densityHeard.c3.toStringAsFixed(3)),
        'c2': double.parse(effect.densityHeard.c2.toStringAsFixed(3)),
      });

  // VisualizerScreen._noiseFloorRms: the screen gates every analysed frame
  // with it before the effect sees it; `ng_floor_rms` moves it with the config.
  var noiseFloor = kScreenNoiseFloorRms;
  var lastNow = -1;
  var cfgApplied = false;
  var nextBrtMs = 0;
  var nextTmpMs = 0;
  for (final line in trace.readAsLinesSync()) {
    final text = line.trim();
    if (text.isEmpty) continue;
    final map = jsonDecode(text) as Map<String, dynamic>;
    if (map['type'] != 'features') continue;
    final t = (map['t'] as num).toInt();
    // The phone applies the row to all three consumers in one go once the
    // fetch returns (visualizer_screen `_fetchAndApplyRemoteConfig`).
    if (!cfgApplied && t >= cfgDelayMs) {
      DspParams.resetAll();
      DspParams.applyMap(cfg);
      analyzer.applyRemoteConfig(cfg);
      effect.applyRemoteConfig(cfg);
      flash.applyRemoteConfig(cfg);
      conductor.applyRemoteConfig(cfg);
      showClock.applyRemoteConfig(cfg);
      brt.configure(cfg);
      if (show) engine.applyRemoteConfig(cfg);
      sureness.applyRemoteConfig(cfg);
      wide
        ..applyRemoteConfig(cfg)
        ..reset(initialBrightness: brt.value);
      noiseFloor = noiseFloorFromConfig(cfg, noiseFloor);
      cfgApplied = true;
      log.marker('cfg');
    }
    model?.inject(map, (map['t'] as num).toInt());
    final raw = analyzer.analyze(AudioFeatures.fromMap(map));
    // Row fields (rms especially) from the UN-gated frame, as on the phone.
    log.frame(t, raw);
    final a = applyAnalyzedNoiseGate(raw, noiseFloor);
    // job `tempo_log` (phone_eval --tempo-log): every tempo detector once a
    // second, published vs candidates (rows the metrics ignore; issue-19).
    if (tempoLog && t >= nextTmpMs) {
      nextTmpMs = t + 1000;
      double r1(double? v) => double.parse((v ?? 0).toStringAsFixed(1));
      double r2(double? v) => double.parse((v ?? 0).toStringAsFixed(2));
      log.marker('tmp', {
        'pub': r1(raw.bpm),
        'nat': r1(raw.raw.nativeTempoBpm),
        'natc': r2(raw.raw.nativeTempoConf),
        'pll': r1(raw.raw.nativePllBpm),
        'bank': r1(raw.raw.nativeBankBpm),
        'bankc': r2(raw.raw.nativeBankConf),
        'ioi': r1(raw.dartBpm),
        'ioic': r2(analyzer.dartBpmConfidence),
        'bex': r1(analyzer.bexBpm),
        'bexs': r2(analyzer.bexScore),
        'bexst': analyzer.bexStable,
        'srcBex': analyzer.bexIsTempoSource,
        'srcN': analyzer.bpmSourceIsNative,
        'bph': analyzer.bpHolding,
        'tc': analyzer.consensusOverrides,
        'per': r1(analyzer.periodBpm),
        'perc': r2(analyzer.periodClarity),
        'perl': r1(analyzer.periodLagMs),
      });
    }
    final sure = sureness.onFrame(
        nowMs: t.toDouble(),
        bands: raw.raw.bands,
        nativeOsf: raw.raw.nativeOsf ?? raw.gatedOsf);
    // As the screen: the master clock's start asks for it on the next frame.
    analyzer.heardSureness = sure;
    if (engine.enabled) {
      effect.showState = engine.update(
          nowMs: t.toDouble(),
          rms: raw.raw.rms,
          silent: a.raw.rms <= 0 || raw.raw.rms < 0.004,
          low: raw.raw.nativeBassRaw ??
              (raw.raw.bands.length > 1
                  ? raw.raw.bands[0] + raw.raw.bands[1]
                  : 0.0),
          breath: raw.isPreDropBreath,
          bpm: raw.bpm,
          sureness: sure,
          beatConf: raw.raw.bmlConf,
          modelConf: model == null ? null : raw.raw.bmlConf ?? 0,
          chromaEntropy: raw.raw.chromaEntropy);
      wide.stepShow(
          show: effect.showState!,
          dtSec: lastShowMs < 0 ? 0 : (t - lastShowMs) / 1000,
          autoBrightnessEnabled: true);
      lastShowMs = t;
    }
    // VisualizerScreen: brightness first, then the effect, same frame.
    if (t >= nextBrtMs) {
      log.noPulse = effect.isCalmNow;
      final state = effect.showState;
      log.tick(state == null
          ? brt.step(t, effect)
          : wide.enabled
              ? wide.brightness
              : brt.ofLevel(state.level));
      nextBrtMs = t + 100;
    }
    var now = t;
    if (clock == 'wall') {
      now = max(lastNow, t + 15 + rng.nextInt(21));
      lastNow = now;
    }
    if (!flashShow) {
      effect.onAnalyzedAudio(a, now, settings);
      continue;
    }
    final state = effect.showState;
    conductor.showState = state;
    final frame = conductor.update(a, now, tickClock: state == null);
    if (state != null) {
      flash.followBasic(a, now, settings, state);
    } else if (frame != null) {
      flash.onMusicalFrame(frame, settings);
    }
    if (flash.torchOn != torchOn) {
      torchOn = flash.torchOn;
      log.marker('torch', {'on': torchOn ? 1 : 0});
    }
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

  /// The shared state's level, as `_updateAutoBrightness` writes it.
  double ofLevel(double level) =>
      max(floor, level * min(ceiling + 0.12, 0.9));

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

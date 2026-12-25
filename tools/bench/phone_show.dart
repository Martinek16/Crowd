// A phone's show log through the real engine, effect and brightness, with the
// settings it had and with new ones (issue-177): watchdog changes, brightness
// steps and changes where no beat is heard.
//
//   SHOWLOGS=a.jsonl,b.jsonl SET='{"smc_enabled":1,"scg_enabled":1,"ube_enabled":1}' \
//     flutter test tools/bench/phone_show.dart
//
// The log has loudness, low end, tempo sureness and the beat model's reading
// at 10 Hz (`rms lo sr br bc`), but no sound. The beats are put on a grid at
// the tempo the model named, and onsets come from that grid and from rising
// loudness. So this judges how often and why something changes, never whether
// it was on the beat. The `phone` line is what the phone itself did.
// WHY=1 also prints the 10 s before every forced change, second by second.
// CONFIG=<json> takes these settings instead of the bundled ones (flat, or an
// eval snapshot with `merged`), OUT=<json> writes changes and tempo per second.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crowd/audio/analyzed_noise_gate.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/unified_brightness_envelope.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// Changes no beat asked for (webapp `forcedSwapPaths`).
const _forced = {'wd', 'wk', 'tx', 'txm', 'fxk'};

/// The webapp's `brightness_step`: more than this within 100 ms.
const _jump = 0.08;
const _frameMs = 20;

typedef _Span = (double from, double to);

double _num(Map<String, dynamic> r, String k, [double or = 0]) =>
    (r[k] as num?)?.toDouble() ?? or;

/// Sound where neither the tempo measure nor the model hears a beat, for 2 s
/// and more, until one of them is sure for 1 s (as phone_calm.py).
List<_Span> _noBeat(List<Map<String, dynamic>> ticks) {
  final out = <_Span>[];
  double? sure, conf;
  var bad = 0.0, good = 0.0, from = -1.0;
  for (final k in ticks) {
    if (k['sr'] == null) continue;
    final s = _num(k, 'sr'), c = _num(k, 'bc');
    sure = sure == null ? s : sure + (s - sure) * 0.1;
    conf = conf == null ? c : conf + (c - conf) * 0.1;
    final t = _num(k, 't');
    if (from < 0) {
      bad = sure < 0.6 && conf < 0.6 ? bad + 0.1 : math.max(0, bad - 0.2);
      if (bad >= 2) {
        from = t;
        good = 0;
      }
    } else {
      good = sure >= 0.8 || conf >= 0.8 ? good + 0.1 : 0;
      if (good >= 1) {
        out.add((from, t));
        from = -1;
        bad = 0;
      }
    }
  }
  if (from >= 0) out.add((from, _num(ticks.last, 't')));
  return out;
}

class _Result {
  final changes = <(double, String)>[];
  final light = <(double, double)>[];

  /// Per second: loudness, sureness, model (tempo, confidence), pace, mode.
  final seconds = <String>[];

  /// Pace of the shared state at each change.
  final paces = <String>[];

  /// The tempo shown, once a second.
  final tempo = <(double, double)>[];

  Map<String, dynamic> toJson() => {
        'changes': [for (final (t, p) in changes) [t, p]],
        'tempo': [for (final (t, b) in tempo) [t, b]],
        // Every 100 ms: does the light stand still where no colour changes?
        'light': [
          for (var i = 0; i < light.length; i += 5)
            [light[i].$1, double.parse(light[i].$2.toStringAsFixed(3))],
        ],
      };
}

void _report(String name, _Result r, List<_Span> calm, double soundMin) {
  final forced = <String, int>{};
  for (final (_, p) in r.changes) {
    if (_forced.contains(p)) forced.update(p, (n) => n + 1, ifAbsent: () => 1);
  }
  final calmMin = calm.fold(0.0, (s, x) => s + x.$2 - x.$1) / 60000;
  final there = r.changes
      .where((c) => calm.any((x) => c.$1 >= x.$1 && c.$1 < x.$2))
      .length;
  // One jump = one run of windows over the limit.
  var jumps = 0, first = 0;
  var over = false;
  final at = <int>[];
  for (var i = 0; i < r.light.length; i++) {
    while (r.light[i].$1 - r.light[first].$1 > 100) {
      first++;
    }
    var lo = r.light[i].$2, hi = lo;
    for (var j = first; j < i; j++) {
      lo = math.min(lo, r.light[j].$2);
      hi = math.max(hi, r.light[j].$2);
    }
    final now = hi - lo > _jump + 1e-9;
    if (now && !over) {
      jumps++;
      at.add(r.light[i].$1 ~/ 1000);
    }
    over = now;
  }
  stdout.writeln(
    '  ${name.padRight(7)} changes/min=${(r.changes.length / soundMin).toStringAsFixed(1)} '
    'forced=${forced.values.fold(0, (a, b) => a + b)} $forced '
    'brightness_step=$jumps no-beat changes=$there '
    '(${(there / math.max(calmMin, 0.01)).toStringAsFixed(1)}/min)'
    '${at.isEmpty ? '' : ' at ${at.take(20).join(',')} s'}',
  );
  if (r.paces.isNotEmpty) {
    final by = <String, int>{};
    for (var i = 0; i < r.changes.length; i++) {
      final t = r.changes[i].$1;
      if (calm.any((x) => t >= x.$1 && t < x.$2)) {
        by.update(r.paces[i], (n) => n + 1, ifAbsent: () => 1);
      }
    }
    stdout.writeln('          no-beat changes by pace: $by');
  }
  if (Platform.environment['WHY'] != '1' || r.seconds.isEmpty) return;
  for (final (t, p) in r.changes) {
    if (!_forced.contains(p)) continue;
    final to = t ~/ 1000;
    stdout.writeln('    $p at ${(t / 1000).toStringAsFixed(1)} s; changes before: '
        '${[for (final (u, q) in r.changes) if (u <= t && u > t - 12000) '${(u / 1000).toStringAsFixed(1)}$q'].join(' ')}');
    for (var s = math.max(0, to - 10); s <= math.min(to + 1, r.seconds.length - 1); s++) {
      stdout.writeln('      $s ${r.seconds[s]}');
    }
  }
}

_Result _replay(
    List<Map<String, dynamic>> ticks, String fx, Map<String, dynamic> cfg) {
  DspParams.resetAll();
  final res = _Result();
  final analyzer = AudioAnalyzer();
  final clock = ShowClock();
  final conductor = MusicalConductor()..showClock = clock;
  final swap = SwapEffect();
  final flash = FlashEffect();
  final pulse = PulseEffectV2();
  final flow = BarsEffect();
  final engine = ShowStateEngine();
  final wide = UnifiedBrightnessEnvelope();
  final settings = VisualizerSettings(
      palette: ColorPalette.values.first,
      style: switch (fx) {
        'basic' => EffectStyle.basic,
        'flash' => EffectStyle.flash,
        _ => EffectStyle.pulse,
      });
  var now = 0, painted = 0, i = 0, applied = false;
  var noiseFloor = kScreenNoiseFloorRms;
  ShowState? show;
  void change(String path) {
    res.changes.add((now.toDouble(), path));
    res.paces.add('${show?.pace.name}');
  }

  swap.onSwapPath = change;
  pulse.onVisualEvent = (p, _) {
    if (p == 'pu') change(p);
  };
  flash.onVisualEvent = (p, _) {
    if (_forced.contains(p)) change(p);
  };
  var on = flash.torchOn;
  double? bpm, conf;
  var beat = -1.0, rms = 0.0;
  final random = math.Random(1);
  final end = _num(ticks.last, 't');
  for (now = 0; now <= end; now += _frameMs) {
    final t = now.toDouble();
    while (i + 1 < ticks.length && _num(ticks[i + 1], 't') <= t) {
      i++;
    }
    final r = ticks[i];
    final model = (r['br'] as num?)?.toDouble(), c = (r['bc'] as num?)?.toDouble();
    if (model == null) {
      bpm = null;
    } else if (model != bpm || c != conf) {
      // The model answers about 200 ms after the sound it judged.
      final p = 60000 / model, heard = t - 200;
      beat = beat < 0 || heard - beat > 4000
          ? heard
          : beat + ((heard - beat) / p).floorToDouble() * p;
      bpm = model;
      conf = c;
    }
    final age = bpm == null ? -1.0 : t - beat;
    final sinceBeat = bpm == null ? 1000.0 : age % (60000 / bpm);
    final kick = (conf ?? 0) * math.exp(-sinceBeat / 80);
    final level = _num(r, 'rms');
    final rise = math.max(0.0, level - rms) / math.max(level, 0.02);
    rms = level;
    final osf = math.max(kick * 0.8, rise.clamp(0.0, 1.0)) + 0.03 * random.nextDouble();
    if (!applied && now >= 700) {
      DspParams.resetAll();
      DspParams.applyMap(cfg);
      analyzer.applyRemoteConfig(cfg);
      conductor.applyRemoteConfig(cfg);
      clock.applyRemoteConfig(cfg);
      swap.applyRemoteConfig(cfg);
      flash.applyRemoteConfig(cfg);
      pulse.applyRemoteConfig(cfg);
      flow.applyRemoteConfig(cfg);
      engine.applyRemoteConfig(cfg);
      wide.applyRemoteConfig(cfg);
      noiseFloor = noiseFloorFromConfig(cfg, noiseFloor);
      applied = true;
    }
    analyzer.heardSureness = _num(r, 'sr', 1);
    final raw = analyzer.analyze(AudioFeatures.fromMap({
      'type': 'features',
      't': now,
      'rms': level,
      'peak': math.min(1.0, level * 2.2),
      'onset': osf,
      'env': level,
      'nativeOsf': osf,
      'nativeBassRaw': _num(r, 'lo'),
      'bassRaw': _num(r, 'lo'),
      'spectralFlux': osf,
      'spectralCentroid': 0.4,
      'bands': [0.2 + 0.7 * kick, 0.2 + 0.5 * kick, 0.3, 0.3, 0.2, 0.2],
      if (bpm != null) ...{
        'bmlBpm': bpm,
        'bmlConf': conf ?? 0,
        'bmlBeatAgeMs': age,
        'bmlRunMs': 24.0,
      },
    }));
    final a = applyAnalyzedNoiseGate(raw, noiseFloor);
    show = engine.enabled
        ? engine.update(
            nowMs: t,
            rms: level,
            silent: a.raw.rms <= 0 || level < 0.004,
            low: _num(r, 'lo'),
            breath: raw.isPreDropBreath,
            bpm: raw.bpm,
            sureness: _num(r, 'sr', 1),
            beatConf: raw.raw.bmlConf,
            // The phone names no tempo here and still says 0.
            modelConf: r['bc'] == null ? null : raw.raw.bmlConf ?? 0)
        : null;
    if (now % 1000 == 0) {
      res.tempo.add((t, raw.bpm));
      res.seconds.add('rms=${level.toStringAsFixed(3)} lo=${r['lo']} sr=${r['sr']} '
          'br=${r['br']} bc=${r['bc']} bpm=${raw.bpm.toStringAsFixed(0)} '
          'pace=${show?.pace.name} mode=${show?.mode.name} over=${show?.over} '
          'score=${engine.calmGate.score.toStringAsFixed(2)} clock=${raw.smcLocked ? 1 : 0}');
    }
    if (applied && show != null) {
      final wideLeads = wide.enabled;
      if (wideLeads) {
        wide.stepShow(
            show: show, dtSec: _frameMs / 1000, autoBrightnessEnabled: true);
      }
      res.light.add((t, wideLeads ? wide.brightness : show.level));
    }
    conductor.showState = show;
    swap.showState = show;
    if (fx == 'basic') {
      swap.onAnalyzedAudio(a, now, settings);
      continue;
    }
    final asBasic = show != null && fx == 'flash';
    final frame = conductor.update(a, now, tickClock: !asBasic);
    if (asBasic) {
      flash.followBasic(a, now, settings, show);
    } else if (frame != null && fx == 'flow') {
      flow.onMusicalFrame(frame, settings);
      if (flow.safetySeam.lastGlowMs == now) change('glow');
    } else if (frame != null && fx == 'pulse') {
      pulse.onMusicalFrame(frame, settings);
      final rec = ui.PictureRecorder();
      pulse.paint(Canvas(rec), const Size(390, 844), const Color(0xFF203040),
          const Color(0xFFC06F1E), settings, (now - painted).toDouble());
      rec.endRecording().dispose();
      painted = now;
    }
    if (flash.torchOn != on) {
      on = flash.torchOn;
      change('fx');
    }
  }
  DspParams.resetAll();
  return res;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('phone show logs, before and after', () {
    final paths = Platform.environment['SHOWLOGS'];
    if (paths == null) {
      stdout.writeln('SHOWLOGS not set — nothing to do');
      return;
    }
    var base = (jsonDecode(File(Platform.environment['CONFIG'] ??
            'assets/dsp_config_default.json')
        .readAsStringSync()) as Map).cast<String, dynamic>();
    base = (base['merged'] as Map?)?.cast<String, dynamic>() ?? base;
    final out = <String, dynamic>{};
    final set = (jsonDecode(Platform.environment['SET'] ??
            '{"smc_enabled":1,"scg_enabled":1,"ube_enabled":1}') as Map)
        .cast<String, dynamic>();
    for (final path in paths.split(',')) {
      final rows = [
        for (final l in File(path).readAsLinesSync())
          if (l.isNotEmpty) jsonDecode(l) as Map<String, dynamic>,
      ];
      final head = rows.firstWhere((r) => r['why'] == 'header', orElse: () => {});
      final ticks = [for (final r in rows) if (r['why'] == 'tick') r];
      final fx = '${head['effect'] ?? 'basic'}'.toLowerCase();
      final calm = _noBeat(ticks);
      final soundMin =
          ticks.where((r) => _num(r, 'rms') >= 0.004).length / 600;
      final phone = _Result();
      for (final r in ticks) {
        final t = _num(r, 't');
        if (t ~/ 1000 >= phone.tempo.length) {
          phone.tempo.add((t, _num(r, 'bpm')));
        }
      }
      for (final r in rows) {
        final why = '${r['why']}';
        if (why.startsWith('swap:')) phone.changes.add((_num(r, 't'), why.substring(5)));
        if (r['b'] != null) phone.light.add((_num(r, 't'), _num(r, 'b')));
      }
      stdout.writeln('${path.split(RegExp(r'[/\\]')).last} $fx '
          'build=${head['build']} sound=${soundMin.toStringAsFixed(1)} min, no beat '
          '${(calm.fold(0.0, (s, x) => s + x.$2 - x.$1) / 60000).toStringAsFixed(1)} min in ${calm.length}');
      _report('phone', phone, calm, soundMin);
      final before = _replay(ticks, fx, DspConfigV2.canonicalKeys(base));
      _report('before', before, calm, soundMin);
      if (set.isNotEmpty) {
        _report('after', _replay(ticks, fx, DspConfigV2.canonicalKeys({...base, ...set})), calm, soundMin);
      }
      out[path.split(RegExp(r'[/\\]')).last] = {
        'effect': fx,
        'loud': [for (final r in ticks) [_num(r, 't'), _num(r, 'rms')]],
        'phone': phone.toJson(),
        'replay': before.toJson(),
      };
    }
    final file = Platform.environment['OUT'];
    if (file != null) File(file).writeAsStringSync(jsonEncode(out));
  }, timeout: const Timeout(Duration(hours: 2)));
}

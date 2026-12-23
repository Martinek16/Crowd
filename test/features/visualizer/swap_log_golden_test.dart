// test/features/visualizer/swap_log_golden_test.dart
//
// Pins Basic's (SwapEffect's) whole decision log — every colour swap with its
// path tag, every brightness pulse, every withheld swap, every BarCadence beat
// and every bar event with its fields — on the native golden traces in
// test/audio/goldens and on a scripted session that walks the clock through
// lock, silence gaps, searching, drifting, a tempo change and a drop.
//
// Why (issue-123): the beat chain moved out of SwapEffect into ShowClock. The
// move must be bit-identical, so the log was recorded on the code BEFORE the
// move and this test asserts the hash of the log after it. Doubles are
// written with full precision: a 1-ulp drift in a phase or lead fails it.
//
// A deliberate change to Basic's behaviour changes these hashes. Regenerate on
// purpose, never to make a red test green:
//   UPDATE_SWAPLOG=1 flutter test test/features/visualizer/swap_log_golden_test.dart
// SWAPLOG_DUMP=<dir> writes the full logs, for a diff between two trees.
import 'dart:convert';
import 'dart:io';

import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/audio/analyzed_noise_gate.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

// The hashes pin doubles to the last bit, and libm differs by platform: the
// Windows recording (bb8b12b) and Linux (CI, cloud) differ on click120_ph0-5
// with identical line counts. Linux has its own recording, made on
// origin/main f7ef39f's behaviour (branch and main logs byte-identical).
final _expectedPath = Platform.isLinux
    ? 'test/features/visualizer/swap_log_golden.expected.linux.json'
    : 'test/features/visualizer/swap_log_golden.expected.json';

final _settings =
    VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

/// 64-bit FNV-1a over the UTF-8 bytes, as hex. Deterministic, no package.
String _fnv(String s) {
  var h = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final b in utf8.encode(s)) {
    h = ((h ^ BigInt.from(b)) * prime) & mask;
  }
  return h.toRadixString(16).padLeft(16, '0');
}

Map<String, dynamic> _liveCfg() {
  final doc = jsonDecode(File('test/fixtures/swap_golden_config.json').readAsStringSync())
      as Map<String, dynamic>;
  final m = DspConfigV2.canonicalKeys(
      Map<String, dynamic>.from(doc['merged'] as Map));
  m.removeWhere((_, v) => v is! num);
  return m;
}

/// Hooks every observable SwapEffect output into [log].
SwapEffect _instrument(SwapEffect e, List<String> log, int Function() now) {
  e.onSwapPath = (p) => log.add('${now()} sw $p ${e.isShowingA}');
  e.onBeatPulse = () => log.add('${now()} pu');
  e.onSwapBlocked = (r) => log.add('${now()} bk $r');
  e.onBarBeat = (ms) => log.add('${now()} bb $ms');
  e.onBlSwap = (ps, why, lead) => log.add('${now()} bl $ps $why $lead');
  e.onBarEvent = (ev, f) => log.add('${now()} ev $ev ${jsonEncode(f)}');
  e.onOnsetPhase = (d, c, t) => log.add('${now()} op $d $c $t');
  e.onPllPhase = (p) => log.add('${now()} pp $p');
  e.onStrideChange = (a, b, l) => log.add('${now()} st $a $b ${l.name}');
  return e;
}

/// A native golden through the real AudioAnalyzer and the screen's noise
/// gate, the way tools/eval/run_eval.dart replays it (config at 700 ms).
String _replayGolden(File f, Map<String, dynamic> cfg) {
  DspParams.resetAll();
  final analyzer = AudioAnalyzer();
  final log = <String>[];
  var t = 0;
  final eff = _instrument(SwapEffect(), log, () => t);
  var applied = false;
  final lines = const LineSplitter()
      .convert(utf8.decode(gzip.decode(f.readAsBytesSync())));
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final map = jsonDecode(line) as Map<String, dynamic>;
    if (map['type'] != 'features') continue;
    t = (map['t'] as num).toInt();
    if (!applied && t >= 700) {
      DspParams.resetAll();
      DspParams.applyMap(cfg);
      analyzer.applyRemoteConfig(cfg);
      eff.applyRemoteConfig(cfg);
      applied = true;
    }
    final a = applyAnalyzedNoiseGate(
        analyzer.analyze(AudioFeatures.fromMap(map)), kScreenNoiseFloorRms);
    eff.onAnalyzedAudio(a, t, _settings);
    log.add('$t f ${eff.isShowingA}');
  }
  DspParams.resetAll();
  return log.join('\n');
}

/// Scripted clock walk: every branch of the moved chain (in scope, coast,
/// pause, searching reset, gap re-arm, reseed, drop snap). [fromMs]/[toMs]
/// cut a slice of it (a fresh SwapEffect joining a clock mid-walk); the
/// first [coldMs] are searching at low confidence (Basic's fast start).
String _replayScripted(Map<String, dynamic> cfg,
    {ShowClock? clock, int fromMs = 0, int toMs = 70000, int coldMs = 0}) {
  final log = <String>[];
  var t = 0;
  final eff = _instrument(
      SwapEffect(clock: clock)..applyRemoteConfig(cfg), log, () => t);
  for (t = fromMs; t < toMs; t += 21) {
    final double bpm;
    final BeatConfidence state;
    var conf = 0.9;
    var music = true;
    var phaseOff = 0.0;
    if (t < 12000) {
      bpm = 120;
      state = t < 2500 ? BeatConfidence.drifting : BeatConfidence.locked;
    } else if (t < 13500) {
      bpm = 120;
      state = BeatConfidence.locked;
      music = false; // gap > 1 s: re-arm on return
    } else if (t < 22000) {
      bpm = 120;
      state = BeatConfidence.locked;
      phaseOff = 0.5; // grid comes back on the "and"
    } else if (t < 25000) {
      bpm = 120;
      state = BeatConfidence.drifting;
      conf = 0.3; // out of scope, coasting
    } else if (t < 37000) {
      bpm = 120;
      state = BeatConfidence.searching; // coast runs out, then reset
      conf = 0.2;
    } else if (t < 52000) {
      bpm = 132;
      state = BeatConfidence.locked;
      phaseOff = 0.2;
    } else {
      bpm = 96;
      state = BeatConfidence.locked; // tempo cut: reseed
    }
    final cold = t < coldMs;
    if (cold) conf = 0.2;
    final beatMs = 60000.0 / bpm;
    final ph = ((t / beatMs) + phaseOff) % 1.0;
    final kick = music && ph < 0.08;
    final snare = music && (ph - 0.5).abs() < 0.04;
    final rms = !music ? 0.0004 : (kick ? 0.14 : (snare ? 0.08 : 0.025));
    final beatIdx = (t / beatMs + phaseOff).floor();
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: music ? 0.5 : 0.0,
          onset: kick ? 1.0 : (snare ? 0.6 : 0.05),
          bands: [
            kick ? 0.9 : 0.1,
            kick ? 0.8 : 0.1,
            snare ? 0.7 : 0.2,
            0.2,
            snare ? 0.5 : 0.1,
            0.05,
          ],
          rms: rms,
          peak: rms * 2,
          timestamp: t,
          nativeIsBeat: kick,
          nativeBassRaw: kick ? 120.0 : 10.0,
          nativePllBpm: bpm,
          nativeTempoConf: conf,
          nativeBeatPhase: ph,
        ),
        normalizedEnv: 0.5,
        normalizedOnset: kick ? 1.0 : 0.0,
        normalizedRms: music ? 0.5 : 0.0,
        bpm: bpm,
        bpmConfidence: conf,
        beatPhase: ph,
        flywheelPhase: ph,
        isBeat: kick,
        gatedOnset: kick ? 1.0 : 0.0,
        gatedOsf: kick ? 0.9 : (snare ? 0.5 : 0.05),
        msToNextBeat: (1.0 - ph) * beatMs,
        spectralCentroid: 0.5,
        energyLevel: music ? 0.6 : 0.0,
        energyProfile: EnergyProfile.intense,
        gainFactor: 1.0,
        beatClockState: cold ? BeatConfidence.searching : state,
        beatInBar: beatIdx % 4,
        beatsPerBar: 4,
        isDownbeat: kick && beatIdx % 4 == 0,
        isDropEdge: t >= 44000 && t < 44021,
        clarity: 0.6,
        gridTrust: 0.7,
        dartBpm: bpm,
        dartBeatPhase: ph,
      ),
      t,
      _settings,
    );
    log.add('$t f ${eff.isShowingA}');
  }
  return log.join('\n');
}

Map<String, String> _runAll() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final live = _liveCfg();
  final arms = <String, Map<String, dynamic>>{
    'live': live,
    // The non-live branches of the moved code: the +77 PLL path, cold
    // trackers, kick steering, no coast.
    'live_alt': {
      ...live,
      'bl_phase_live': 0,
      'bl_op_warm': 0,
      'bl_kick_gain': 0.3,
      'bl_onset_phase': 1,
      'bl_src_consistency': 1,
    },
    'live_nocoast': {...live, 'bl_coast_ms': 0, 'bl_pr': 1},
  };
  final out = <String, String>{};
  final dump = Platform.environment['SWAPLOG_DUMP'];
  void put(String name, String log) {
    out[name] = '${log.split('\n').length}:${_fnv(log)}';
    if (dump != null) {
      File('$dump/$name.log')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(log);
    }
  }

  final goldens = Directory('test/audio/goldens')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.jsonl.gz'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final arm in arms.entries) {
    for (final g in goldens) {
      final name = g.uri.pathSegments.last.replaceAll('.jsonl.gz', '');
      put('${arm.key}/$name', _replayGolden(g, arm.value));
    }
    put('${arm.key}/scripted', _replayScripted(arm.value));
    put('${arm.key}/scripted_cold', _replayScripted(arm.value, coldMs: 4000));
  }
  put('defaults/scripted', _replayScripted(const {}));
  return out;
}

void main() {
  test('SwapEffect decision log is unchanged (goldens + scripted walk)', () {
    final got = _runAll();
    final file = File(_expectedPath);
    if (Platform.environment['UPDATE_SWAPLOG'] == '1') {
      file.writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(got)}\n');
      return;
    }
    expect(file.existsSync(), isTrue,
        reason: 'no $_expectedPath — record it with UPDATE_SWAPLOG=1');
    final want = (jsonDecode(file.readAsStringSync()) as Map)
        .cast<String, String>();
    expect(got, want);
  }, timeout: const Timeout(Duration(minutes: 5)));

  // issue-123 step 2: the screen injects its shared clock and parses
  // `shc_enabled` into it. While Basic is on screen nothing else ticks it, so
  // the flag must not change one decision.
  test('shared clock, shc_enabled 0 and 1: same log as a private clock', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final live = _liveCfg();
    final private = _replayScripted(live);
    for (final on in [0, 1]) {
      final cfg = {...live, 'shc_enabled': on};
      final shared = ShowClock()..applyRemoteConfig(cfg);
      expect(shared.enabled, on == 1);
      expect(_replayScripted(cfg, clock: shared), private,
          reason: 'shc_enabled=$on');
    }
  });

  // QA (issue-123): memory-pressure eviction recreates the SwapEffect on the
  // screen's clock, which keeps its resumes and flips. The new effect must
  // report only what happens after it joined, not the clock's history.
  test('a SwapEffect recreated on a used clock reports no stale events', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final cfg = {..._liveCfg(), 'bl_pr': 1};
    final clock = ShowClock()..applyRemoteConfig(cfg);
    int count(String log, String ev) =>
        log.split('\n').where((l) => l.contains(' ev $ev ')).length;
    // The coast that starts at 22 s ends (a resume) at 37 s.
    _replayScripted(cfg, clock: clock, toMs: 45003);
    final resumes0 = clock.barCadence.resumes;
    final ap0 = clock.antiphase.flips;
    final pr0 = clock.phaseResolver.flips;
    expect(resumes0, greaterThan(0), reason: 'no history to leak');
    final log = _replayScripted(cfg, clock: clock, fromMs: 45003);
    expect(count(log, 'coast_end'), clock.barCadence.resumes - resumes0);
    expect(count(log, 'antiphase_flip'), clock.antiphase.flips - ap0);
    expect(count(log, 'pr_flip'), clock.phaseResolver.flips - pr0);
  });
}

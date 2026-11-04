// test/features/visualizer/fast_start_test.dart
//
// fast_start (2026-09-26): colour A until the first Dart IOI tempo, then
// BarCadence on that tempo, then the SAME flywheel under the grid — one
// start, no second phase. Written to break it: a restart at the hand-over
// shows up as an odd gap, an old-path swap or pulse before the first
// regular swap shows up in the path log, and a missing never-freeze net
// shows up on silence.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings =
    VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

AnalyzedAudio _frame({
  required int t,
  required double rms,
  double bpm = 0,
  double conf = 0.2,
  BeatConfidence state = BeatConfidence.searching,
  double phase = 0,
  double dartBpm = 0,
  double dartPhase = 0,
  int beatInBar = -1,
}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.5,
        onset: 0.5,
        bands: [rms * 8, rms * 4, 0.2, 0.2],
        rms: rms,
        peak: 0.5,
        timestamp: t,
      ),
      normalizedEnv: 0.5,
      normalizedOnset: 0.5,
      normalizedRms: 0.5,
      bpm: bpm,
      bpmConfidence: conf,
      beatPhase: phase,
      isBeat: false,
      spectralCentroid: 0.5,
      energyLevel: 0.5,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: state,
      beatInBar: beatInBar,
      beatsPerBar: 4,
      dartBpm: dartBpm,
      dartBeatPhase: dartPhase,
    );

class _Run {
  final swaps = <(int, String)>[];
  final pulses = <int>[];
}

/// 120 BPM music from t = 0: the Dart tempo arrives at [dartAtMs], the
/// clock drifts at [driftAtMs] and locks at [lockAtMs]. The grid phase is
/// offset from the Dart phase by [gridOffset] beats — the hand-over must
/// glide it, not restart.
_Run _music(SwapEffect eff,
    {int dartAtMs = 1000,
    int driftAtMs = 4000,
    int lockAtMs = 5000,
    double gridOffset = 0.1,
    int seconds = 12,
    int t0 = 0}) {
  final run = _Run();
  var now = 0;
  eff.onSwapPath = (p) => run.swaps.add((now, p));
  eff.onBeatPulse = () => run.pulses.add(now);
  const beatMs = 500.0;
  for (var rel = 0; rel < seconds * 1000; rel += 20) {
    now = t0 + rel;
    final beats = rel / beatMs;
    final state = rel >= lockAtMs
        ? BeatConfidence.locked
        : rel >= driftAtMs
            ? BeatConfidence.drifting
            : BeatConfidence.searching;
    final clockOn = state != BeatConfidence.searching;
    // A kick on every beat: the rms gate is floor-relative and closes on a
    // flat level.
    final kick = rel % beatMs < 80;
    eff.onAnalyzedAudio(
      _frame(
        t: now,
        rms: kick ? 0.12 : 0.02,
        bpm: clockOn ? 120 : 0,
        conf: clockOn ? 0.9 : 0.2,
        state: state,
        phase: (beats + gridOffset) % 1.0,
        dartBpm: rel >= dartAtMs ? 120 : 0,
        dartPhase: beats % 1.0,
        beatInBar: clockOn ? beats.floor() % 4 : -1,
      ),
      now,
      _settings,
    );
  }
  return run;
}

Map<String, dynamic> _cfg({bool fastStart = true}) => {
      'cm_enabled': 1,
      'cm_bar_lock': 1,
      'cm_drifting': 1,
      'pulse_cap': 1,
      'se_watchdog_max_hold_ms': 4500,
      // Live 1.6.7: the chain stays "beat-less" 1.5 s after the clock is
      // ready — the window where the old path took the colour back.
      'rgm_hyst_enabled': 1,
      'rgm_hyst_ms': 1500,
      'rgm_hyst_delta': 0.05,
      if (fastStart) 'fast_start': 1,
    };

void main() {
  test('holds colour A until the Dart tempo, then swaps on it', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg());
    final run = _music(eff);
    expect(run.swaps, isNotEmpty);
    final first = run.swaps.first;
    expect(first.$2, 'fs', reason: 'the first swap is the fast start');
    expect(first.$1, inInclusiveRange(1000, 2000),
        reason: 'within a beat or two of the Dart tempo');
    expect(run.pulses.where((t) => t < first.$1), isEmpty,
        reason: 'nothing flickers before the first swap');
  });

  test('hand-over to the grid: no restart, no odd gap, no old path', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg());
    final run = _music(eff, gridOffset: 0.1);
    final times = [for (final s in run.swaps) s.$1];
    final paths = {for (final s in run.swaps) s.$2};
    expect(paths.difference({'fs', 'bl'}), isEmpty,
        reason: 'only the fast start and BarCadence may swap: $paths');
    expect(run.swaps.any((s) => s.$2 == 'bl'), isTrue,
        reason: 'the grid took over');
    for (var i = 1; i < times.length; i++) {
      final g = times[i] - times[i - 1];
      // One beat (stride 1 at 120 BPM), within a frame plus the glide.
      expect(g, inInclusiveRange(440, 560),
          reason: 'gap $g ms at ${times[i]} ms');
    }
    expect(run.pulses, isEmpty);
  });

  test('silence: no Dart tempo ⇒ the watchdog still swaps by 5 s', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg());
    final swaps = <int>[];
    var now = 0;
    eff.onSwapPath = (_) => swaps.add(now);
    for (now = 0; now < 7000; now += 20) {
      // Sound (a pad swelling) but no beat: no Dart tempo ever arrives.
      final rms = 0.03 + 0.02 * ((now ~/ 700) % 2);
      eff.onAnalyzedAudio(_frame(t: now, rms: rms), now, _settings);
    }
    expect(swaps, isNotEmpty, reason: 'never-freeze');
    expect(swaps.first, inInclusiveRange(4900, 5100));
  });

  test('flag off: the old start (watchdog swap on the first frame)', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(fastStart: false));
    final run = _music(eff, seconds: 3);
    expect(run.swaps.first.$1, 0);
    expect(run.swaps.first.$2, isNot('fs'));
  });

  test('reset re-arms the fast start', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg());
    _music(eff, seconds: 8);
    eff.reset();
    // Time runs on after a reset (an effect switch), it never restarts.
    final run = _music(eff, seconds: 3, t0: 20000);
    expect(run.swaps.first.$2, 'fs');
  });

  test('fast start engages on native/periodicity bpm when Dart IOI bpm is 0', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg());
    final run = _Run();
    var now = 0;
    eff.onSwapPath = (p) => run.swaps.add((now, p));
    eff.onBeatPulse = () => run.pulses.add(now);
    const beatMs = 500.0;
    for (var rel = 0; rel < 3000; rel += 20) {
      now = rel;
      final beats = rel / beatMs;
      final kick = rel % beatMs < 80;
      eff.onAnalyzedAudio(
        _frame(
          t: now,
          rms: kick ? 0.12 : 0.02,
          bpm: 120,
          conf: 0.25,
          state: BeatConfidence.searching,
          phase: beats % 1.0,
          dartBpm: 0,
          dartPhase: 0,
        ),
        now,
        _settings,
      );
    }
    expect(run.swaps, isNotEmpty);
    final first = run.swaps.first;
    expect(first.$2, 'fs', reason: 'fast start triggered on native bpm fallback');
    expect(first.$1, lessThan(2000), reason: 'starts in under 2s instead of 5s holding');
  });
}

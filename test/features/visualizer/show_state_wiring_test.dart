// issue-148: the shared show state reaches the effects. Without it (null) they
// behave as before.
import 'dart:math';
import 'dart:ui';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

const _hold = ShowState(
    mode: ShowMode.quietBeforeDrop, sure: 1, level: 0.5, sinceMs: 0);
const _hit = ShowState(
    mode: ShowMode.normal, sure: 1, level: 0.6, sinceMs: 0, hit: true);
const _calm =
    ShowState(mode: ShowMode.calm, sure: 1, level: 0.4, sinceMs: 0);

ShowState _normal(double level) =>
    ShowState(mode: ShowMode.normal, sure: 1, level: level, sinceMs: 0);

MusicalFrame _f(int t,
        {int idx = 0,
        double bpm = 128,
        bool beat = false,
        bool drop = false,
        ShowState? show}) =>
    MusicalFrame(
      nowMs: t,
      isSilent: false,
      isConfidentPulse: true,
      beatEdge: beat,
      downbeatEdge: false,
      dropEdge: drop,
      bpm: bpm,
      barPhase: 0,
      energy: 0.7,
      subBass: 0.3,
      spectralCentroid: 0.5,
      brightnessEnv: 0.8,
      beatIdx: idx,
      clockBeat: beat,
      clockStrideEdge: beat && idx.isEven,
      clockLeading: true,
      show: show,
    );

final _flash =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);
final _pulse =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.pulse);

/// Torch toggle times over [seconds] at 120 BPM.
List<int> _toggles(ShowState? show, {int seconds = 30}) {
  final fx = FlashEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
  final out = <int>[];
  var was = fx.torchOn;
  for (var i = 0; i < seconds * 2; i++) {
    final t = 10000 + i * 500;
    fx.onMusicalFrame(_f(t, idx: i, bpm: 120, beat: true, show: show), _flash);
    if (fx.torchOn != was) out.add(t);
    was = fx.torchOn;
  }
  return out;
}

/// Runs Pulse clean rings through changing tempos and re-phased beats; returns the smallest gap
/// between neighbouring rings seen on any frame.
(double, int) _rings(ShowState? Function(int beat) show) {
  final fx = PulseEffectV2()
    ..applyRemoteConfig(
        {'pe_sharp': 1, 'pe_clean_rings': 1, 'pe_cr_smooth': 1});
  var minGap = 1.0;
  var most = 0;
  var t = 10000.0;
  var rng = Random(7);
  var bpm = 120.0;
  for (var i = 0; i < 300; i++) {
    if (i % 12 == 0) bpm = 75 + rng.nextInt(100).toDouble();
    final beatMs = 60000 / bpm;
    for (var at = 0.0; at < beatMs; at += 16) {
      fx.onMusicalFrame(
          // Every 17th beat the clock re-phases: one extra beat soon after.
          _f((t + at).round(),
              idx: i,
              bpm: bpm,
              beat: at == 0 || (i % 17 == 5 && at == 96),
              show: show(i)),
          _pulse);
      final rec = PictureRecorder();
      fx.paint(Canvas(rec), const Size(400, 800), const Color(0xFF000000),
          const Color(0xFFFFFFFF), _pulse, 16);
      rec.endRecording().dispose();
      final e = fx.debugCleanRingEdges; // oldest first
      most = max(most, e.length);
      for (var k = 1; k < e.length; k++) {
        minGap = min(minGap, e[k - 1].$1 - e[k].$2);
      }
    }
    t += beatMs;
  }
  return (minGap, most);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Basic holds before a drop, whatever the path', () {
    final fx = SwapEffect()..showState = _hold;
    for (final path in ['bl', 'wd', 'txm', 'blh', 'uc']) {
      expect(fx.debugCalmBlocks(20000, path), isTrue, reason: path);
    }
    fx.showState = null;
    expect(fx.debugCalmBlocks(20000, 'bl'), isFalse);
  });

  test('Basic rests on the second colour and lands the hit on the first', () {
    final fx = SwapEffect();
    final analyzer = AudioAnalyzer();
    var t = 10000;
    void frame(ShowState show, double rms) {
      t += 500;
      fx.showState = show;
      fx.onAnalyzedAudio(
          analyzer.analyze(AudioFeatures.fromMap({
            'type': 'features',
            't': t,
            'rms': rms,
            'bands': [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
          })),
          t,
          _pulse);
    }

    frame(_normal(0.7), 0.3);
    if (!fx.isShowingA) return fail('expected to start on the first colour');
    frame(_hold, 0.001);
    expect(fx.isShowingA, isFalse);
    frame(_hold, 0.001);
    expect(fx.isShowingA, isFalse);
    frame(_hit, 0.3);
    expect(fx.isShowingA, isTrue);
  });

  test('Flash: off while waiting for the beat, on at the first hit', () {
    final fx = FlashEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
    var t = 10000;
    while (!fx.torchOn && t < 30000) {
      fx.onMusicalFrame(_f(t += 500, idx: t ~/ 500, beat: true), _flash);
    }
    expect(fx.torchOn, isTrue);
    fx.onMusicalFrame(_f(t += 500, show: _hold), _flash);
    expect(fx.torchOn, isFalse);
    fx.onMusicalFrame(_f(t += 2000, show: _hit), _flash);
    expect(fx.torchOn, isTrue);
  });

  test('Flash with fe_bc_drop_grid: the steps after the hit stay on the grid',
      () {
    List<int> run(bool hit) {
      final fx = FlashEffect()
        ..applyRemoteConfig({
          'fe_basic_cadence': 1,
          'fe_bc_drop_on': 1,
          'fe_bc_drop_grid': 1
        });
      final on = <int>[];
      var was = fx.torchOn;
      for (var i = 0; i < 60; i++) {
        final t = 10000 + i * 500;
        final show = i >= 20 && i < 26 ? _hold : null;
        // The first hit falls between two grid beats.
        if (hit && i == 26) {
          fx.onMusicalFrame(_f(t - 250, idx: i, bpm: 120, show: _hit), _flash);
          expect(fx.torchOn, isTrue);
          was = true;
        }
        fx.onMusicalFrame(
            _f(t, idx: i, bpm: 120, beat: true, show: show), _flash);
        if (fx.torchOn != was && i > 36) on.add(t * (fx.torchOn ? 1 : -1));
        was = fx.torchOn;
      }
      return on;
    }

    expect(run(true), run(false));
  });

  test('Flash: still before a drop, slow but not stuck when calm', () {
    expect(_toggles(null).length, greaterThan(20));
    expect(_toggles(_hold), isEmpty);
    final calm = _toggles(_calm);
    expect(calm, isNotEmpty);
    for (var i = 1; i < calm.length; i++) {
      expect(calm[i] - calm[i - 1], greaterThanOrEqualTo(8000));
    }
  });

  test('Pulse: rings never come closer than the fixed gap', () {
    for (final level in [0.0, 0.7, 1.0]) {
      final (gap, most) = _rings((_) => _normal(level));
      expect(most, greaterThan(1), reason: 'level $level');
      expect(gap,
          greaterThanOrEqualTo(PulseEffectV2.cleanMinGapFrac - 1e-6),
          reason: 'level $level');
    }
  });

  test('Pulse: without the state nothing keeps that gap (the guard is real)',
      () {
    final (gap, _) = _rings((_) => null);
    expect(gap, lessThan(PulseEffectV2.cleanMinGapFrac));
  });

  test('Pulse: fewer rings before a drop, but never an empty screen', () {
    final (_, usual) = _rings((_) => _normal(0.7));
    final (_, held) = _rings((_) => _hold);
    expect(held, greaterThan(0));
    expect(held, lessThan(usual));
  });
}

// The colour rule for Basic (2026-12-22): a sharp switch while the beat is sure
// and the music is loud, a soft blend when it is quiet or has no sure beat.
// Synthetic kick through the real analyzer with the bundled config, which is
// what a solo or host phone runs. A phone has the beat model, so [_play] gives
// its reading too; `model: false` is the fallback (issue-178: there a loud
// 70 BPM still blends, because the old steady pace is not taken up again).
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _a = Color(0xFFFF0000);
const _b = Color(0xFF0000FF);

/// 40 s of audio; counts what was painted after the first 10 s.
({int sharp, int soft, Set<Color> sharpColours}) _play({
  required double bpm,
  required double level,
  bool kick = true,
  bool model = true,
}) {
  final cfg = jsonDecode(
          File('assets/dsp_config_default.json').readAsStringSync())
      as Map<String, dynamic>;
  final analyzer = AudioAnalyzer()..applyRemoteConfig(cfg);
  final settings = VisualizerSettings(
      palette: ColorPalette.energy, style: EffectStyle.basic);
  final effect = SwapEffect()..applyRemoteConfig(cfg);
  var sharp = 0, soft = 0, now = 0;
  final sharpColours = <Color>{};
  effect.drawGate = (c, _) {
    if (now >= 10000) {
      sharp++;
      sharpColours.add(c);
    }
    return c;
  };
  effect.washGate = (c, _) {
    if (now >= 10000) soft++;
    return c;
  };
  final random = Random(1);
  final beatMs = 60000 / bpm;
  // The first reading comes after 1.5 s; without a kick there is none.
  bool hears(int t) => model && kick && t >= 1500;
  for (now = 0; now < 40000; now += 20) {
    final onBeat = kick && (now % beatMs) < 40;
    final v =
        onBeat ? level : level * 0.15 + random.nextDouble() * level * 0.02;
    final audio = analyzer.analyze(AudioFeatures(
      env: v,
      onset: onBeat ? level : 0.0,
      bands: [v, v * .6, v * .3, v * .2],
      rms: v * .4,
      peak: v,
      timestamp: 1000 + now,
      bmlBpm: hears(now) ? bpm : 0,
      bmlConf: hears(now) ? .95 : 0,
      bmlBeatAgeMs: hears(now) ? now % beatMs : -1,
      bmlDownAgeMs: -1,
      bmlRunMs: model ? 40 : null,
    ));
    effect.onAnalyzedAudio(audio, 1000 + now, settings);
    effect.paint(Canvas(ui.PictureRecorder()), const Size(10, 10), _a, _b,
        settings, 20);
  }
  return (sharp: sharp, soft: soft, sharpColours: sharpColours);
}

void main() {
  for (final bpm in <double>[70, 128]) {
    test('a loud passage never blends ($bpm BPM)', () {
      final shown = _play(bpm: bpm, level: .8);
      expect(shown.soft, 0);
      expect(shown.sharp, greaterThan(0));
      expect(shown.sharpColours, {_a, _b},
          reason: 'both colours, pure, and it keeps switching');
    });
  }

  test('a loud passage never blends without the model (128 BPM)', () {
    final shown = _play(bpm: 128, level: .8, model: false);
    expect(shown.soft, 0);
    expect(shown.sharpColours, {_a, _b});
  });

  test('a quiet passage blends', () {
    final shown = _play(bpm: 128, level: .06);
    expect(shown.sharp, 0);
    expect(shown.soft, greaterThan(0));
  });

  test('sound without a beat blends', () {
    final shown = _play(bpm: 128, level: .5, kick: false);
    expect(shown.sharp, 0);
    expect(shown.soft, greaterThan(0));
  });
}

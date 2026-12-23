import 'dart:convert';
import 'dart:io';

import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

import 'show_clock_test.dart' show basic, frame, live;

/// `fe_start_calm_s` (issue-171): held until the model and the published
/// tempo first agree, or the cap.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Frames at [bpm]; the model says [model] with [conf] from [modelAt] ms.
  int? releasedAt(
    Map<String, dynamic> cfg, {
    double bpm = 130,
    double model = 130,
    double conf = 0.9,
    int modelAt = 2000,
  }) {
    final c = ShowClock()
      ..applyRemoteConfig({...live, 'bml_tempo_src': 1, ...cfg});
    for (var t = 0; t < 20000; t += 21) {
      final has = t >= modelAt;
      final f = frame(t, bpm: bpm);
      final a = f.copyWith(
        bmlActive: has,
        raw: AudioFeatures(
          env: f.raw.env,
          onset: f.raw.onset,
          bands: f.raw.bands,
          rms: f.raw.rms,
          peak: f.raw.peak,
          timestamp: t,
          bmlBpm: has ? model : null,
          bmlConf: has ? conf : null,
        ),
      );
      c.startFrame(a, t);
      basic(c, t, a);
      if (t > 0 && !c.startHolding) return t;
    }
    return null;
  }

  const on = {'fe_start_calm_s': 8};

  test('off by default', () {
    expect(releasedAt(const {}), 21);
  });

  test('released once sure readings have agreed for a second', () {
    expect(releasedAt(on), closeTo(3000, 60));
  });

  test('half and double of the model tempo agree', () {
    expect(releasedAt(on, model: 65), closeTo(3000, 60));
    expect(releasedAt(on, model: 260), closeTo(3000, 60));
  });

  test('one sure reading does not release', () {
    final c = ShowClock()..applyRemoteConfig({'bml_tempo_src': 1, ...on});
    for (var t = 0; t < 7000; t += 21) {
      final f = frame(t, bpm: 130);
      c.startFrame(
        f.copyWith(
          bmlActive: true,
          raw: AudioFeatures(
            env: 0,
            onset: 0,
            bands: f.raw.bands,
            rms: f.raw.rms,
            peak: f.raw.peak,
            timestamp: t,
            bmlBpm: 130,
            bmlConf: t >= 2000 && t < 2040 ? 0.9 : 0.2,
          ),
        ),
        t,
      );
      expect(c.startHolding, isTrue, reason: 't=$t');
    }
  });

  test('the cap runs without a beat ever in scope', () {
    final c = ShowClock()..applyRemoteConfig({'bml_tempo_src': 1, ...on});
    for (var t = 0; t <= 8000; t += 20) {
      c.startFrame(frame(t), t);
    }
    expect(c.startHolding, isFalse);
  });

  /// Times of the colour changes over the first 8 s of a recorded trace.
  (List<int>, List<int>) play(Map<String, dynamic> extra) {
    final doc =
        jsonDecode(
              File('test/fixtures/swap_golden_config.json').readAsStringSync(),
            )
            as Map;
    final cfg = DspConfigV2.canonicalKeys(
      Map<String, dynamic>.from(doc['merged'] as Map),
    )
      ..removeWhere((_, v) => v is! num)
      ..['bml_tempo_src'] = 1
      ..['fe_start_calm_s'] = 8
      ..addAll(extra);
    DspParams.resetAll();
    DspParams.applyMap(cfg);
    addTearDown(DspParams.resetAll);
    // A recorded native trace; it has no model readings, so the hold runs out
    // its 8 s.
    final file = Directory('test/audio/goldens')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jsonl.gz'))
        .reduce((a, b) => a.path.compareTo(b.path) < 0 ? a : b);
    final analyzer = AudioAnalyzer()..applyRemoteConfig(cfg);
    final effect = SwapEffect()..applyRemoteConfig(cfg);
    final settings = VisualizerSettings(
      palette: ColorPalette.values.first,
      style: EffectStyle.basic,
    );
    final beats = <int>[];
    final changes = <int>[];
    var second = 0, t0 = -1;
    var was = effect.isShowingA;
    for (final line in const LineSplitter().convert(
      utf8.decode(gzip.decode(file.readAsBytesSync())),
    )) {
      if (line.trim().isEmpty) continue;
      final map = jsonDecode(line) as Map<String, dynamic>;
      if (map['type'] != 'features') continue;
      final t = (map['t'] as num).toInt();
      if (t0 < 0) t0 = t;
      if (t - t0 >= 8000) break;
      effect.onAnalyzedAudio(
        analyzer.analyze(AudioFeatures.fromMap(map)),
        t,
        settings,
      );
      if (effect.isShowingA != was) changes.add(t - t0);
      was = effect.isShowingA;
      if (t - t0 >= (second + 1) * 1000) {
        second++;
        beats.add(effect.showClock.barCadence.beats);
      }
    }
    return (changes, beats);
  }

  test('the grid keeps counting and no colour changes while held', () {
    final (changes, beats) = play({'fe_start_step_ms': 0});
    expect(changes, isEmpty);
    // A refused watchdog used to end every frame and stall the grid at 6 s.
    expect(beats.last, greaterThan(beats[beats.length - 2]), reason: '$beats');
  });

  test('while the tempo is unsure the colour steps evenly', () {
    final (changes, _) = play(const {});
    expect(changes.length, greaterThanOrEqualTo(6), reason: '$changes');
    expect(changes.first, lessThan(1500), reason: '$changes');
    for (var i = 1; i < changes.length; i++) {
      final gap = changes[i] - changes[i - 1];
      expect(gap, inInclusiveRange(840, 1080), reason: '$changes');
    }
  });

  test('the grid takes over from the steps without a jump', () {
    final doc =
        jsonDecode(
              File('test/fixtures/swap_golden_config.json').readAsStringSync(),
            )
            as Map;
    final cfg = DspConfigV2.canonicalKeys(
      Map<String, dynamic>.from(doc['merged'] as Map),
    )
      ..removeWhere((_, v) => v is! num)
      ..['bml_tempo_src'] = 1
      ..['bml_phase_src'] = 1
      ..['fe_start_calm_s'] = 8;
    DspParams.resetAll();
    DspParams.applyMap(cfg);
    addTearDown(DspParams.resetAll);
    // Where the beat sits against the steps must not matter.
    for (final off in [0.0, 0.25, 0.5, 0.75]) {
      final effect = SwapEffect()..applyRemoteConfig(cfg);
      final settings = VisualizerSettings(
        palette: ColorPalette.values.first,
        style: EffectStyle.basic,
      );
      final changes = <int>[];
      var was = effect.isShowingA;
      for (var t = 0; t < 12000; t += 21) {
        final has = t >= 2000;
        // Loudness moves as in music; a flat line reads as no evidence.
        final f = frame(
          t,
          bpm: 130,
          phaseOff: off,
          kickOff: -off,
          rms: 0.08 + 0.04 * ((t ~/ 700) % 3),
        );
        final a = f.copyWith(
          bmlActive: has,
          raw: AudioFeatures(
            env: 0.5,
            onset: f.raw.onset,
            bands: f.raw.bands,
            rms: f.raw.rms,
            peak: f.raw.peak,
            timestamp: t,
            nativeIsBeat: f.raw.nativeIsBeat,
            nativeBassRaw: f.raw.nativeBassRaw,
            nativePllBpm: 130,
            nativeTempoConf: 0.9,
            nativeBeatPhase: f.raw.nativeBeatPhase,
            bmlBpm: has ? 130 : null,
            bmlConf: has ? 0.9 : null,
          ),
        );
        effect.onAnalyzedAudio(a, 100000 + t, settings);
        if (effect.isShowingA != was) changes.add(t);
        was = effect.isShowingA;
      }
      expect(effect.showClock.startHolding, isFalse);
      for (var i = 1; i < changes.length; i++) {
        expect(
          changes[i] - changes[i - 1],
          inInclusiveRange(720, 1380),
          reason: 'off $off: $changes',
        );
      }
    }
  });

  test('an unsure or different reading waits for the cap', () {
    expect(releasedAt(on, conf: 0.3), closeTo(8000, 100));
    expect(releasedAt(on, bpm: 175), closeTo(8000, 100));
    expect(releasedAt(on, modelAt: 1 << 30), closeTo(8000, 100));
  });
}

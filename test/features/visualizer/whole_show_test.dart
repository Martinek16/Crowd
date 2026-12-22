// A whole show, all three effects, with build 185's config (row 46 plus the
// switches of supabase/dsp_config_2026_12_22_sst_migration.sql,
// test/fixtures/live_dsp_config.json): steady music, then the song ends and
// only room noise is left. Real analyzer, noise gate, conductor and effects,
// driven on the audio clock. Synthetic kick (below 100 BPM it is too sparse to
// be read the way a real slow song is; the corpus bench covers those). It it cannot say how a real room or
// cannot say how a real room or song looks, only that the basic promises hold.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:crowd/audio/analyzed_noise_gate.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/audio/tempo_sureness.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _musicMs = 40000;
const _endMs = 80000;
const _stepMs = 20;

/// Times (ms) of every visible change: Basic colour swap, Flash torch flip,
/// Pulse ring; and for Flash whether the torch was lit on each frame.
({List<int> changes, List<bool> torch}) _show(EffectStyle style, double bpm,
    {bool guest = false}) {
  final cfg = jsonDecode(
          File('test/fixtures/live_dsp_config.json').readAsStringSync())
      as Map<String, dynamic>;
  DspParams.resetAll();
  DspParams.applyMap(cfg);
  final analyzer = AudioAnalyzer()..applyRemoteConfig(cfg);
  final clock = ShowClock()..applyRemoteConfig(cfg);
  final conductor = MusicalConductor()
    ..showClock = clock
    ..applyRemoteConfig(cfg);
  final basic = SwapEffect()..applyRemoteConfig(cfg);
  final flash = FlashEffect(basicClock: clock)..applyRemoteConfig(cfg);
  // A group guest runs no shared engine of its own (issue-150).
  final engine = ShowStateEngine()
    ..chargeFast = ((_) => true)
    ..applyRemoteConfig(guest ? const {'sst_enabled': 0} : cfg);
  final sure = TempoSureness()..applyRemoteConfig(cfg);
  final pulse = PulseEffectV2()..applyRemoteConfig(cfg);
  final floor = noiseFloorFromConfig(cfg, kScreenNoiseFloorRms);
  final settings =
      VisualizerSettings(palette: ColorPalette.energy, style: style);
  final random = Random(1);
  final changes = <int>[];
  final torch = <bool>[];
  var now = 0, lit = false;
  basic.onSwapPath = (_) => changes.add(now);
  pulse.onVisualEvent = (path, _) {
    if (path == 'pu') changes.add(now);
  };
  final beatMs = 60000 / bpm;
  for (now = 0; now < _endMs; now += _stepMs) {
    final playing = now < _musicMs;
    final kick = playing && (now % beatMs) < 40;
    final v = !playing
        ? random.nextDouble() * 0.01
        : (kick ? 0.8 : 0.1 + random.nextDouble() * 0.02);
    final a = applyAnalyzedNoiseGate(
        analyzer.analyze(AudioFeatures(
          env: v,
          onset: kick ? 0.8 : 0.0,
          bands: [v, v * .6, v * .3, v * .2],
          rms: v * .4,
          peak: v,
          timestamp: 1000 + now,
        )),
        floor);
    final t = 1000 + now;
    final sureness = sure.onFrame(
        nowMs: t.toDouble(),
        bands: a.raw.bands,
        nativeOsf: a.raw.nativeOsf ?? a.gatedOsf);
    final state = engine.enabled
        ? engine.update(
            nowMs: t.toDouble(),
            rms: a.raw.rms,
            silent: a.raw.rms < 0.004,
            low: a.raw.bands[0] + a.raw.bands[1],
            breath: a.isPreDropBreath,
            bpm: a.bpm,
            sureness: sureness)
        : null;
    conductor.showState = state;
    basic.showState = state;
    final asBasic = state != null && style == EffectStyle.flash;
    if (style == EffectStyle.basic) {
      basic.onAnalyzedAudio(a, t, settings);
      continue;
    }
    final frame = conductor.update(a, t, tickClock: !asBasic);
    if (asBasic) flash.followBasic(a, t, settings, state);
    if (frame != null) {
      if (style == EffectStyle.flash) {
        if (!asBasic) flash.onMusicalFrame(frame, settings);
      } else {
        pulse.onMusicalFrame(frame, settings);
        final recorder = ui.PictureRecorder();
        pulse.paint(Canvas(recorder), const Size(390, 844), Colors.blue,
            Colors.orange, settings, _stepMs.toDouble());
        recorder.endRecording().dispose();
      }
    }
    if (style == EffectStyle.flash) {
      if (flash.torchOn != lit) {
        lit = flash.torchOn;
        changes.add(now);
      }
      torch.add(lit);
    }
  }
  DspParams.resetAll();
  return (changes: changes, torch: torch);
}

int _mostInOneSecond(List<int> times) => times.fold(
    0,
    (worst, a) =>
        max(worst, times.where((b) => b >= a && b < a + 1000).length));

int _longestStill(List<int> times, int from, int to) {
  final marks = [from, ...times.where((t) => t > from && t < to), to];
  var worst = 0;
  for (var i = 1; i < marks.length; i++) {
    worst = max(worst, marks[i] - marks[i - 1]);
  }
  return worst;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final style in [EffectStyle.basic, EffectStyle.flash, EffectStyle.pulse]) {
    for (final bpm in <double>[100, 128, 170]) {
      test('${style.name} at $bpm BPM: keeps moving, never strobes, rests after',
          () {
        final show = _show(style, bpm);
        // After 10 s of steady beat the show never stands still for long.
        expect(_longestStill(show.changes, 10000, _musicMs), lessThan(3000),
            reason: 'frozen during music');
        // Photosensitivity: a torch flip is half a flash, so 3 flashes = 6.
        expect(_mostInOneSecond(show.changes),
            lessThanOrEqualTo(style == EffectStyle.flash ? 6 : 3),
            reason: 'strobing');
        // The song is over: the torch goes out and stays out.
        if (style == EffectStyle.flash) {
          expect(show.torch.skip((_musicMs + 4000) ~/ _stepMs),
              everyElement(isFalse),
              reason: 'torch lit after the music ended');
        }
      });
    }
  }
  for (final bpm in <double>[100, 128, 170]) {
    test('guest Flash at $bpm BPM stays within 3 flashes a second', () {
      final show = _show(EffectStyle.flash, bpm, guest: true);
      expect(show.changes, isNotEmpty);
      expect(_mostInOneSecond(show.changes), lessThanOrEqualTo(6));
    });
  }
}

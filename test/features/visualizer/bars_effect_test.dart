// test/features/visualizer/bars_effect_test.dart
//
// Flow (BarsEffect) is the one effect that claims to synchronise a crowd with
// no networking: every phone hears the same music, so every phone is supposed
// to compute the same colour at the same musical moment.
//
// It could not. The cycle spanned two bars and picked its half with
// `barIndex % 2`, and barIndex counts from the first confirmed beat after THIS
// phone locked (beat_clock.dart:82) — an origin that has nothing to do with
// the music and differs per device. Two phones on the same track, locked one
// bar apart, sat in opposite halves of the tide.
//
// Pure logic, no device: the accelerometer only starts in onActivated(), which
// these tests never call.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/beta_telemetry_service.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

AnalyzedAudio frame({
  required int timestampMs,
  required int barIndex,
  required int beatInBar,
  double beatPhase = 0.0,
  double bpm = 120,
  double bpmConf = 0.6,
  BeatConfidence state = BeatConfidence.locked,
  double rms = 0.05,
  bool isBeat = false,
}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.5,
        onset: 0.5,
        bands: const [0.5, 0.3, 0.3, 0.3],
        rms: rms,
        peak: 0.5,
        timestamp: timestampMs,
      ),
      normalizedEnv: 0.5,
      normalizedOnset: 0.5,
      normalizedRms: 0.5,
      bpm: bpm,
      bpmConfidence: bpmConf,
      beatPhase: beatPhase,
      isBeat: isBeat,
      spectralCentroid: 0.5,
      energyLevel: 0.5,
      energyProfile: EnergyProfile.moderate,
      gainFactor: 1.0,
      beatClockState: state,
      barIndex: barIndex,
      beatInBar: beatInBar,
      beatsPerBar: 4,
      clarity: 0.7,
    );

void main() {
  final settings =
      VisualizerSettings(palette: ColorPalette.monochrome, style: EffectStyle.flow);

  /// Drives [e] through [bars] bars of 4 beats, 4 analysed frames per beat,
  /// starting the bar counter at [barOffset]. Returns the final cycle phase.
  double run(BarsEffect e, {required int barOffset, int bars = 4}) {
    var t = 0;
    for (var bar = 0; bar < bars; bar++) {
      for (var b = 0; b < 4; b++) {
        for (var sub = 0; sub < 4; sub++) {
          t += 125; // 120 BPM → 500 ms per beat, 4 frames each
          e.onAnalyzedAudio(
            frame(
              timestampMs: t,
              barIndex: barOffset + bar,
              beatInBar: b,
              beatPhase: sub / 4.0,
            ),
            t,
            settings,
          );
          e.paint(_nullCanvas(), const Size(100, 200), const Color(0xFF102030),
              const Color(0xFF405060), settings, 125.0);
        }
      }
    }
    return e.debugCyclePhase;
  }

  test('two phones a bar apart land on the same colour', () {
    // The regression witness. With the old two-bar cycle these differed by
    // exactly half a cycle, which is colour A against colour B.
    final even = BarsEffect();
    final odd = BarsEffect();
    final a = run(even, barOffset: 0);
    final b = run(odd, barOffset: 1);
    expect((a - b).abs(), lessThan(0.01),
        reason: 'phase $a vs $b — barIndex is back in the cycle');
  });

  test('an odd bar offset changes nothing either', () {
    final a = run(BarsEffect(), barOffset: 7);
    final b = run(BarsEffect(), barOffset: 12);
    expect((a - b).abs(), lessThan(0.01));
  });

  test('the cycle is one bar: beat 0 and the next beat 0 are the same phase',
      () {
    final e = BarsEffect();
    final after1 = run(e, barOffset: 0, bars: 1);
    final after2 = run(e, barOffset: 0, bars: 1); // second bar, same object
    expect((after1 - after2).abs(), lessThan(0.02),
        reason: 'one bar must be a whole cycle, not half of one');
  });

  test('position inside the bar drives the phase', () {
    // Beat 0 and beat 2 of a 4/4 bar are half a cycle apart.
    final atBeat0 = BarsEffect()
      ..onAnalyzedAudio(frame(timestampMs: 100, barIndex: 3, beatInBar: 0), 100,
          settings);
    final atBeat2 = BarsEffect()
      ..onAnalyzedAudio(frame(timestampMs: 100, barIndex: 9, beatInBar: 2), 100,
          settings);
    expect(atBeat0.debugTargetPhase, closeTo(0.0, 0.001));
    expect(atBeat2.debugTargetPhase, closeTo(0.5, 0.001));
  });

  test('silence clears the tempo instead of free-running on a dead one', () {
    final e = BarsEffect();
    run(e, barOffset: 0, bars: 2);
    expect(e.debugBpm, greaterThan(0), reason: 'tempo was learned');
    e.onAnalyzedAudio(
        frame(timestampMs: 9000, barIndex: 0, beatInBar: 0, rms: 0.001),
        9000,
        settings);
    expect(e.debugBpm, 0.0,
        reason: 'the tide must not keep sweeping at the BPM of what stopped');
  });

  test('one visual event per cycle, not one per beat', () {
    // The old code called onColorSwap on every beatTrigger — four times a bar
    // on material where Flow shows nothing discrete at all.
    BetaTelemetryService.debugArmCounters('bars-test');
    final e = BarsEffect();
    run(e, barOffset: 0, bars: 4);
    final n = BetaTelemetryService.winSwapCount;
    expect(n, lessThanOrEqualTo(4), reason: '4 bars → at most 4 events, got $n');
    expect(n, greaterThan(0), reason: 'the tide still reports arriving at B');
  });
}

/// A [Canvas] is required by paint() but nothing here inspects pixels.
Canvas _nullCanvas() => Canvas(ui.PictureRecorder());

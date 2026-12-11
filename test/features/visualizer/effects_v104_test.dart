// issue-104: Flash short blink, Pulse sharp rings, Val wipe, Half opposite.
// Written to break the new modes: rates under WCAG 2.3.1, no-pulse stays dark
// or still, a dark host makes the follower dark, two phones on one grid
// agree on Val's colour.
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/flash_blink.dart';
import 'package:crowd/features/visualizer/val_wipe.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:crowd/features/visualizer/visualizer_painter.dart';

MusicalFrame _frame(
  int nowMs, {
  bool silent = false,
  bool pulse = true,
  bool beat = false,
  bool downbeat = false,
  bool drop = false,
  double bpm = 120,
  double barPhase = 0,
  double energy = 0.7,
}) =>
    MusicalFrame(
      nowMs: nowMs,
      isSilent: silent,
      isConfidentPulse: pulse,
      beatEdge: beat,
      downbeatEdge: downbeat,
      dropEdge: drop,
      bpm: bpm,
      barPhase: barPhase,
      energy: energy,
      subBass: 0.3,
      spectralCentroid: 0.5,
      brightnessEnv: 0.8,
    );

final _settings =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);

/// Runs [bars] bars of 4/4 at [bpm] through [onFrame] at 10 ms steps, with a
/// beat edge on each beat and a downbeat on beat 1. Returns the end time.
int _drive(
  void Function(MusicalFrame f) onFrame, {
  required double bpm,
  int startMs = 1000,
  int bars = 4,
  double energy = 0.7,
  bool dropAtStart = false,
}) {
  final beatMs = 60000 / bpm;
  final endMs = startMs + (bars * 4 * beatMs).round();
  var nextBeat = startMs.toDouble();
  var beatIdx = 0;
  for (var t = startMs; t < endMs; t += 10) {
    final isBeat = t >= nextBeat;
    final isDown = isBeat && beatIdx % 4 == 0;
    final drop = isBeat && dropAtStart && beatIdx == 0;
    final phase = ((t - startMs) / (4 * beatMs)) % 1.0;
    onFrame(_frame(t,
        beat: isBeat,
        downbeat: isDown,
        drop: drop,
        bpm: bpm,
        barPhase: phase,
        energy: energy));
    if (isBeat) {
      nextBeat += beatMs;
      beatIdx++;
    }
  }
  return endMs;
}

void main() {
  group('FlashBlink dip cadence', () {
    test('stride follows tempo, quiet music halves the rate', () {
      expect(FlashBlink.strideFor(90, 0.7), 2);
      expect(FlashBlink.strideFor(120, 0.7), 4);
      expect(FlashBlink.strideFor(170, 0.7), 4);
      expect(FlashBlink.strideFor(0, 0.7), 4);
      expect(FlashBlink.strideFor(90, 0.1), 4);
      expect(FlashBlink.strideFor(120, 0.1), 8);
    });

    test('dips are anchored to the downbeat, once a bar at 120 BPM', () {
      final b = FlashBlink();
      // Two off-grid beats before the first downbeat, then two bars.
      b.onBeat(bpm: 120, energy: 0.7, downbeat: false, drop: false);
      b.onBeat(bpm: 120, energy: 0.7, downbeat: false, drop: false);
      final bars = [
        for (var i = 0; i < 8; i++)
          b.onBeat(bpm: 120, energy: 0.7, downbeat: i % 4 == 0, drop: false),
      ];
      expect(bars, [true, false, false, false, true, false, false, false]);
    });

    test('a drop dips every 2nd beat for one bar, then back to the stride', () {
      final b = FlashBlink();
      final out = [
        for (var i = 0; i < 8; i++)
          b.onBeat(bpm: 128, energy: 0.9, downbeat: i % 4 == 0, drop: i == 0),
      ];
      expect(out, [true, false, true, false, true, false, false, false]);
    });

    test('remote config is clamped; a dip is never shorter than the floor', () {
      final b = FlashBlink()
        ..applyRemoteConfig({'fe_blink': 1, 'fe_blink_off_ms': 5});
      expect(b.enabled, isTrue);
      expect(b.offMs, FlashBlink.minOffMs);
      b.applyRemoteConfig({'fe_blink_off_ms': 9999});
      expect(b.offMs, 800);
      b.applyRemoteConfig({'fe_blink': 0.2});
      expect(b.enabled, isFalse);
    });

    test('half period sits between two dips', () {
      expect(FlashBlink.halfPeriodMs(120, 0.7), 1000); // stride 4 × 500 ms / 2
      expect(FlashBlink.halfPeriodMs(0, 0.7), 0);
    });
  });

  group('FlashEffect dip mode', () {
    FlashEffect blinkFlash() =>
        FlashEffect()..applyRemoteConfig({'fe_blink': 1, 'fe_no_pulse_off': 0});

    test('mostly ON: short dips, lit most of the time', () {
      final fx = blinkFlash();
      var onFrames = 0;
      var frames = 0;
      var dips = 0;
      var prev = false;
      _drive((f) {
        fx.onMusicalFrame(f, _settings);
        frames++;
        if (fx.active) onFrames++;
        if (prev && !fx.active) dips++;
        prev = fx.active;
      }, bpm: 120);
      // 4 bars at 120 BPM: one dip a bar, ~350 ms of 2000 ms dark.
      expect(dips, inInclusiveRange(3, 4));
      expect(onFrames / frames, greaterThan(0.75));
    });

    test('never more than 3 OFF edges in any 1 s window, drops at 200 BPM', () {
      final fx = blinkFlash();
      final offEdges = <int>[];
      final onEdges = <int>[];
      var prev = false;
      for (var bar = 0; bar < 6; bar++) {
        _drive((f) {
          fx.onMusicalFrame(f, _settings);
          if (prev && !fx.active) offEdges.add(f.nowMs);
          if (!prev && fx.active) onEdges.add(f.nowMs);
          prev = fx.active;
        }, bpm: 200, bars: 1, startMs: 1000 + bar * 1200, dropAtStart: true);
      }
      expect(offEdges.length, greaterThan(4));
      for (var i = 3; i < offEdges.length; i++) {
        expect(offEdges[i] - offEdges[i - 3], greaterThanOrEqualTo(1000),
            reason: '4 dips inside 1 s at ${offEdges[i - 3]}');
      }
      final edges = [...offEdges, ...onEdges]..sort();
      for (var i = 1; i < edges.length; i++) {
        expect(edges[i] - edges[i - 1], greaterThanOrEqualTo(334));
      }
    });

    test('no pulse: ON with a slow dip, never frozen', () {
      final fx = blinkFlash();
      var dips = 0;
      var onFrames = 0;
      var prev = fx.active;
      for (var t = 1000; t < 10000; t += 10) {
        fx.onMusicalFrame(_frame(t, pulse: false), _settings);
        if (prev && !fx.active) dips++;
        if (fx.active) onFrames++;
        prev = fx.active;
      }
      expect(dips, inInclusiveRange(2, 3));
      expect(onFrames, greaterThan(750)); // ~88 % lit
    });

    test('silence turns the torch off', () {
      final fx = blinkFlash();
      _drive((f) => fx.onMusicalFrame(f, _settings), bpm: 120, bars: 1);
      fx.onMusicalFrame(_frame(5000, silent: true), _settings);
      for (var t = 5010; t < 7000; t += 10) {
        fx.onMusicalFrame(_frame(t, silent: true), _settings);
        expect(fx.active, isFalse, reason: 'lit in silence at $t');
      }
    });

    test('follower: mirrors host ON, dips on the host dip, dark when host is', () {
      final fx = blinkFlash();
      fx.applyExternalTorchState(true, 1000);
      expect(fx.active, isTrue);
      // Host dips 350 ms.
      fx.applyExternalTorchState(false, 2000);
      expect(fx.active, isFalse);
      for (var t = 2010; t < 2350; t += 10) {
        fx.applyExternalTorchState(false, t);
      }
      fx.applyExternalTorchState(true, 2350);
      fx.applyExternalTorchState(true, 2360);
      expect(fx.active, isTrue);
      // Host goes dark (silence) for 2 s: follower goes dark too.
      fx.applyExternalTorchState(false, 4000);
      for (var t = 4010; t < 6000; t += 10) {
        fx.applyExternalTorchState(false, t);
      }
      expect(fx.active, isFalse);
    });

    test('follower in the other half dips halfway between host dips', () {
      final fx = blinkFlash();
      fx.applyExternalTorchState(true, 500, delayMs: 1000);
      expect(fx.active, isTrue);
      var firstOff = -1;
      for (var t = 1000; t < 2200; t += 10) {
        // Host dips 1000..1350.
        final hostOn = t < 1000 || t >= 1350;
        fx.applyExternalTorchState(hostOn, t, delayMs: 1000);
        if (!fx.active && firstOff < 0) firstOff = t;
      }
      expect(firstOff, inInclusiveRange(2000, 2010));
    });

    test('time going backwards ends a dip instead of holding the torch dark',
        () {
      final fx = blinkFlash();
      fx.applyExternalTorchState(true, 49000);
      fx.applyExternalTorchState(false, 50000);
      expect(fx.active, isFalse);
      // Clock switch: the next frames read much smaller timestamps.
      for (var t = 1000; t < 1400; t += 10) {
        fx.applyExternalTorchState(true, t);
      }
      expect(fx.active, isTrue);
    });

    test('legacy toggle unchanged when fe_blink is off', () {
      final fx = FlashEffect()..applyRemoteConfig({'fe_no_pulse_off': 0});
      var onFrames = 0;
      var frames = 0;
      _drive((f) {
        fx.onMusicalFrame(f, _settings);
        frames++;
        if (fx.active) onFrames++;
      }, bpm: 120);
      expect(onFrames / frames, greaterThan(0.3));
      expect(onFrames / frames, lessThan(0.7));
    });
  });

  group('Pulse sharp rings', () {
    test('never more than two rings on screen', () {
      final fx = PulseEffectV2()..applyRemoteConfig({'pe_sharp': 1});
      expect(fx.debugSharp, isTrue);
      _drive((f) {
        fx.onMusicalFrame(f, _settings);
        expect(fx.debugWaveCount, lessThanOrEqualTo(2));
      }, bpm: 160, bars: 4);
      expect(fx.debugWaveCount, greaterThan(0));
    });

    test('paints solid rings without throwing, no pulse = one slow ring', () {
      final fx = PulseEffectV2()..applyRemoteConfig({'pe_sharp': 1});
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      const size = Size(390, 844);
      _drive((f) {
        fx.onMusicalFrame(f, _settings);
        fx.paint(canvas, size, const Color(0xFF0F95B0),
            const Color(0xFFF26838), _settings, 10);
      }, bpm: 120, bars: 2);
      fx.reset();
      var rings = 0;
      for (var t = 10000; t < 14000; t += 10) {
        fx.onMusicalFrame(_frame(t, pulse: false), _settings);
        fx.paint(canvas, size, const Color(0xFF0F95B0),
            const Color(0xFFF26838), _settings, 10);
        rings = rings < fx.debugWaveCount ? fx.debugWaveCount : rings;
      }
      expect(rings, 1);
      rec.endRecording();
    });

    test('ring spawn gap stays >= 400 ms through drops at 200 BPM', () {
      final fx = PulseEffectV2()..applyRemoteConfig({'pe_sharp': 1});
      final spawnTimes = <int>[];
      var oldest = fx.debugOldestWaveAgeMs;
      var count = 0;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      _drive((f) {
        fx.onMusicalFrame(f, _settings);
        // A new ring = count grew, or the oldest was replaced (age reset).
        final age = fx.debugOldestWaveAgeMs;
        final prevOldest = oldest;
        if (fx.debugWaveCount > count ||
            (age != null && prevOldest != null && age < prevOldest - 1)) {
          spawnTimes.add(f.nowMs);
        }
        fx.paint(canvas, const Size(390, 844), const Color(0xFF000000),
            const Color(0xFFFFFFFF), _settings, 10);
        count = fx.debugWaveCount;
        oldest = fx.debugOldestWaveAgeMs;
      }, bpm: 200, bars: 2, dropAtStart: true);
      rec.endRecording();
      expect(spawnTimes.length, greaterThan(2));
      for (var i = 1; i < spawnTimes.length; i++) {
        expect(spawnTimes[i] - spawnTimes[i - 1],
            greaterThanOrEqualTo(PulseEffectV2.sharpMinSpawnGapMs));
      }
    });
  });

  group('ValWipe', () {
    test('colour is a function of the bar phase: two phones agree', () {
      final a = ValWipe()..applyRemoteConfig({'val_enabled': 1});
      final b = ValWipe()..applyRemoteConfig({'val_enabled': 1});
      // Phone b joins a bar later, with a different history.
      _drive(
          (f) => a.onFrame(
              nowMs: f.nowMs,
              confidentPulse: true,
              bpm: f.bpm,
              barPhase: f.barPhase,
              beatEdge: f.beatEdge,
              dropEdge: false),
          bpm: 120,
          bars: 1);
      for (final phase in [0.1, 0.6, 0.2, 0.7]) {
        final t = 3000 + (phase * 2000).round();
        for (final w in [a, b]) {
          w.onFrame(
              nowMs: t + 5000 * [0.1, 0.6, 0.2, 0.7].indexOf(phase),
              confidentPulse: true,
              bpm: 120,
              barPhase: phase,
              beatEdge: false,
              dropEdge: false);
        }
        expect(a.showingB, b.showingB, reason: 'phase $phase');
        expect(a.showingB, phase >= 0.5);
      }
    });

    test('no pulse holds the colour', () {
      final w = ValWipe()..applyRemoteConfig({'val_enabled': 1});
      w.onFrame(
          nowMs: 1000,
          confidentPulse: true,
          bpm: 120,
          barPhase: 0.6,
          beatEdge: false,
          dropEdge: false);
      expect(w.showingB, isTrue);
      for (var t = 2000; t < 8000; t += 100) {
        w.onFrame(
            nowMs: t,
            confidentPulse: false,
            bpm: 120,
            barPhase: (t / 2000) % 1.0,
            beatEdge: t % 500 == 0,
            dropEdge: false);
        expect(w.showingB, isTrue);
      }
    });

    test('wipe starts are >= 400 ms apart and the wipe completes', () {
      final w = ValWipe()..applyRemoteConfig({'val_enabled': 1});
      final starts = <int>[];
      var prevB = w.showingB;
      _drive((f) {
        w.onFrame(
            nowMs: f.nowMs,
            confidentPulse: true,
            bpm: f.bpm,
            barPhase: f.barPhase,
            beatEdge: f.beatEdge,
            dropEdge: f.dropEdge);
        w.advance(10);
        if (w.showingB != prevB) starts.add(f.nowMs);
        prevB = w.showingB;
      }, bpm: 200, bars: 2, dropAtStart: true);
      expect(starts.length, greaterThanOrEqualTo(4));
      for (var i = 1; i < starts.length; i++) {
        expect(starts[i] - starts[i - 1],
            greaterThanOrEqualTo(ValWipe.minWipeGapMs));
      }
      w.advance(1000);
      expect(w.coverage, 1.0);
    });

    test('BarsEffect paints the wipe without throwing', () {
      final fx = BarsEffect()..applyRemoteConfig({'val_enabled': 1});
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      _drive((f) {
        fx.onMusicalFrame(f, _settings);
        fx.paint(canvas, const Size(390, 844), const Color(0xFF0F95B0),
            const Color(0xFFF26838), _settings, 10);
      }, bpm: 120, bars: 2);
      rec.endRecording();
      expect(fx.debugVal.enabled, isTrue);
    });
  });

  test('Half opposite swaps colours A and B, keeps the rest', () {
    const a = Color(0xFF000001), b = Color(0xFF000002), c = Color(0xFF000003);
    expect(swapFirstTwoColors([a, b, c]), [b, a, c]);
    expect(swapFirstTwoColors([a]), [a]);
  });
}

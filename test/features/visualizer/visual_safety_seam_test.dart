// Adversarial unit tests for MS-08 (Local Un-Bypassable WCAG Photosensitivity
// & Safety Seam across Basic, Pulse, Flow, and Flash).

import 'dart:ui' as ui;

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:crowd/features/visualizer/visual_safety_seam.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Canvas _canvas() => Canvas(ui.PictureRecorder());
const Size _size = Size(1080, 2400);

List<int> _swingTimes(List<double> ls, List<int> ts, double dl) {
  final out = <int>[];
  if (ls.isEmpty) return out;
  var maxSeen = ls.first;
  var minSeen = ls.first;
  var rising = true;
  for (var i = 0; i < ls.length; i++) {
    final l = ls[i];
    if (rising) {
      if (l > maxSeen) {
        maxSeen = l;
      } else if (maxSeen - l >= dl) {
        out.add(ts[i]);
        rising = false;
        minSeen = l;
      }
    } else {
      if (l < minSeen) {
        minSeen = l;
      } else if (l - minSeen >= dl) {
        rising = true;
        maxSeen = l;
      }
    }
  }
  return out;
}

int _worstSlidingSecond(List<int> times) {
  var worst = 0;
  for (final a in times) {
    var n = 0;
    for (final b in times) {
      if (b >= a && b < a + 1000) n++;
    }
    if (n > worst) worst = n;
  }
  return worst;
}

AnalyzedAudio _audioFrame(
  int nowMs, {
  bool isBeat = false,
  bool isDropEdge = false,
  double bpm = 128.0,
  double bpmConf = 0.85,
  int beatInBar = 0,
}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: 0.7,
        onset: 0.7,
        bands: const [0.7, 0.4, 0.3, 0.3],
        rms: 0.12,
        peak: 0.7,
        timestamp: nowMs,
      ),
      normalizedEnv: 0.75,
      normalizedOnset: 0.75,
      normalizedRms: 0.70,
      bpm: bpm,
      bpmConfidence: bpmConf,
      beatPhase: 0.0,
      isBeat: isBeat,
      beatIntensity: 0.9,
      isDropEdge: isDropEdge,
      spectralCentroid: 0.4,
      energyLevel: 0.8,
      energyProfile: EnergyProfile.intense,
      gainFactor: 1.0,
      beatClockState: BeatConfidence.locked,
      barIndex: nowMs ~/ 2000,
      beatInBar: beatInBar,
      beatsPerBar: 4,
      clarity: 0.8,
    );

void main() {
  group('MS-08 remote non-bypassability & clampSafeRed', () {
    test(
        'remote disable / ceiling-loosening attack cannot breach local WCAG ceilings',
        () {
      final notices = <String>[];
      final seam = VisualSafetySeam()
        ..onSafetyNotice = notices.add
        ..applyRemoteConfig(<String, dynamic>{
          'fl_enabled': 0,
          'fl_max_per_s': 10,
          'fl_delta_l': 0.90,
          'fe_min_toggle_gap_ms': 50,
        });

      expect(seam.enabled, isTrue);
      expect(seam.maxFlashesPerSecond, 3);
      expect(seam.deltaLThreshold, closeTo(0.10, 1e-9));
      expect(seam.minTorchGapMs, 334);
      expect(notices.length, 4);
    });

    test('clampSafeRed neutralizes linear saturated red and seam caps iso-luminant red wash <= 3/s',
        () {
      for (final bad in const <Color>[
        Color(0xFFFF0000),
        Color(0xFFC81919),
        Color(0x800A0000),
        Color(0xFFFF1010),
      ]) {
        final safe = FlashLimiter.clampSafeRed(bad);
        expect(FlashLimiter.isSaturatedRed(safe), isFalse, reason: '$bad');
        expect(safe.a, closeTo(bad.a, 1e-6));
      }

      // Iso-luminant red <-> blue wash oscillation in Flow must be capped <= 3/s.
      const red = Color(0xFFDC142C);
      const isoBlue = Color(0xFF2070B8);
      final seam = VisualSafetySeam();
      var blocked = 0;
      seam.onBlocked = () => blocked++;
      expect(seam.admitAmbientWash(red, 0), red);
      expect(seam.admitAmbientWash(isoBlue, 100), isoBlue);
      expect(seam.admitAmbientWash(red, 200), red);
      expect(seam.admitAmbientWash(isoBlue, 300), isoBlue);
      expect(seam.admitAmbientWash(red, 400), isoBlue);
      expect(blocked, 1);

      // Adversarial bypass on ambient wash: non-red A -> close sat-red B -> iso-blue C <-> B.
      const nonRedA = Color(0xFFC25550);
      final seam2 = VisualSafetySeam();
      var blocked2 = 0;
      seam2.onBlocked = () => blocked2++;
      expect(seam2.admitAmbientWash(nonRedA, 0), nonRedA);
      expect(seam2.admitAmbientWash(red, 50), red);
      expect(seam2.admitAmbientWash(isoBlue, 100), isoBlue);
      expect(seam2.admitAmbientWash(red, 200), red);
      expect(seam2.admitAmbientWash(isoBlue, 300), isoBlue);
      expect(seam2.admitAmbientWash(red, 400), isoBlue);
      expect(blocked2, 1);
    });
  });

  group('MS-08 10 Hz attack protection across all four effects', () {
    test('Basic (SwapEffect + VisualSafetySeam) caps 10 Hz alternation <= 3/s',
        () {
      final seam = VisualSafetySeam()
        ..applyRemoteConfig(<String, dynamic>{'fl_enabled': 0});
      var now = 0;
      final swap = SwapEffect()
        ..drawGate = (c, _) => seam.admitScreenColor(c, now);
      final settings = VisualizerSettings(
        palette: ColorPalette.monochrome,
        style: EffectStyle.basic,
      );

      final ls = <double>[];
      final ts = <int>[];
      for (var i = 0; i < 30; i++) {
        now = i * 100; // 10 Hz
        swap.paint(
          _canvas(),
          _size,
          const Color(0xFF050505),
          const Color(0xFFFFFFFF),
          settings,
          16.7,
        );
        swap.debugForceSwap();
        expect(swap.debugFillColour, isNot(const Color(0xFF000000)));
        ls.add(FlashLimiter.relativeLuminance(swap.debugFillColour));
        ts.add(now);
      }

      expect(_worstSlidingSecond(_swingTimes(ls, ts, 0.10)),
          lessThanOrEqualTo(3));
    });

    test(
        'Pulse (PulseEffectV2) caps 10 Hz bg + bloom bursts <= 3/s and clamps saturated red',
        () {
      final seam = VisualSafetySeam()
        ..applyRemoteConfig(<String, dynamic>{'fl_enabled': 0});
      var now = 0;
      final pulse = PulseEffectV2(safetySeam: seam, safetyClockMs: () => now)
        ..applyRemoteConfig(<String, dynamic>{'fl_enabled': 0});
      final settings = VisualizerSettings(
        palette: ColorPalette.custom,
        style: EffectStyle.pulse,
      );

      final bgL = <double>[];
      final bgT = <int>[];
      final bloomHits = <int>[];

      for (var i = 0; i < 30; i++) {
        now = i * 100; // 10 Hz
        final a = i.isEven
            ? const Color(0xFF080808)
            : const Color(0xFFFFFFFF);
        // Feed pure saturated red as color B to test runtime boost seam clamp.
        const b = Color(0xFFFF0000);
        pulse.paint(_canvas(), _size, a, b, settings, 16.7);
        bgL.add(FlashLimiter.relativeLuminance(pulse.debugBgColor));
        bgT.add(now);

        final prevFlash = pulse.debugImpactFlash;
        pulse.onAnalyzedAudio(
          _audioFrame(now, isBeat: true, isDropEdge: true),
          now,
          settings,
        );
        pulse.paint(_canvas(), _size, a, b, settings, 16.7);
        if (pulse.debugImpactFlash > prevFlash + 0.2) {
          bloomHits.add(now);
        }
        expect(pulse.debugBgColor, isNot(const Color(0xFF000000)));
      }

      expect(_worstSlidingSecond(_swingTimes(bgL, bgT, 0.10)),
          lessThanOrEqualTo(3));
      expect(_worstSlidingSecond(bloomHits), lessThanOrEqualTo(3));
    });

    test(
        'Flow (BarsEffect) caps 10 Hz wash + drop surges <= 3/s and never blacks out',
        () {
      final seam = VisualSafetySeam()
        ..applyRemoteConfig(<String, dynamic>{'fl_enabled': 0});
      var now = 0;
      final flow = BarsEffect(safetySeam: seam, safetyClockMs: () => now)
        ..applyRemoteConfig(<String, dynamic>{'fl_enabled': 0});
      final settings = VisualizerSettings(
        palette: ColorPalette.custom,
        style: EffectStyle.flow,
      );

      final washL = <double>[];
      final washT = <int>[];
      final dropHits = <int>[];

      for (var i = 0; i < 30; i++) {
        now = i * 100; // 10 Hz
        final darkOrBright = i.isEven
            ? const Color(0xFF0A0A0A)
            : const Color(0xFFFFFFFF);
        final prevDrop = flow.debugDropPunch;
        flow.onAnalyzedAudio(
          _audioFrame(now, isBeat: true, isDropEdge: true),
          now,
          settings,
        );
        if (flow.debugDropPunch > prevDrop + 0.2) {
          dropHits.add(now);
        }
        flow.paint(
          _canvas(),
          _size,
          darkOrBright,
          const Color(0xFFFF0000),
          settings,
          16.7,
        );
        expect(flow.debugAmbientColor, isNot(const Color(0xFF000000)));
        washL.add(FlashLimiter.relativeLuminance(flow.debugAmbientColor));
        washT.add(now);
      }

      expect(_worstSlidingSecond(_swingTimes(washL, washT, 0.10)),
          lessThanOrEqualTo(3));
      expect(_worstSlidingSecond(dropHits), lessThanOrEqualTo(3));
    });

    test(
        'Flash (FlashEffect.applyExternalTorchState) enforces >= 334 ms floor under 10 Hz burst & backward jump',
        () {
      final seam = VisualSafetySeam()
        ..applyRemoteConfig(<String, dynamic>{
          'fl_enabled': 0,
          'fe_min_toggle_gap_ms': 10, // adversarial attack below 334 ms
        });
      final flash = FlashEffect(safetySeam: seam)
        ..applyRemoteConfig(<String, dynamic>{'fe_min_toggle_gap_ms': 10});

      final toggleTimes = <int>[];
      var wanted = true;
      for (var i = 0; i < 40; i++) {
        final now = i * 50; // 20 Hz toggle flood
        if (flash.applyExternalTorchState(wanted, now)) {
          toggleTimes.add(now);
          wanted = !wanted;
        }
      }

      expect(_worstSlidingSecond(toggleTimes), lessThanOrEqualTo(3));
      for (var i = 1; i < toggleTimes.length; i++) {
        expect(toggleTimes[i] - toggleTimes[i - 1], greaterThanOrEqualTo(334));
      }

      // Backward clock jump must also be rejected cleanly.
      final lastT = toggleTimes.last;
      expect(flash.applyExternalTorchState(wanted, lastT - 200), isFalse);
    });
  });

  group('MS-08 staircase attacks, Never-Freeze & legal musical cadences', () {
    test('staircase attack on ambient wash stays bounded <= 3/s', () {
      var blocked = 0;
      final seam = VisualSafetySeam()..onBlocked = () => blocked++;
      final ls = <double>[];
      final ts = <int>[];

      // Walk staircase jumps between non-black navy and white in 40 ms steps.
      for (var step = 0; step < 80; step++) {
        final now = step * 40;
        final phase = step % 10;
        final frac = phase < 5 ? phase / 4.0 : (9 - phase) / 4.0;
        final c = Color.lerp(
            const Color(0xFF102040), const Color(0xFFFFFFFF), frac)!;
        final out = seam.admitAmbientWash(c, now);
        expect(out, isNot(const Color(0xFF000000)));
        ls.add(FlashLimiter.relativeLuminance(out));
        ts.add(now);
      }

      expect(blocked, greaterThan(0));
      expect(_worstSlidingSecond(_swingTimes(ls, ts, 0.10)),
          lessThanOrEqualTo(3));
    });

    test('smooth Flow cosine tide passes with zero false blocks', () {
      var blocked = 0;
      final seam = VisualSafetySeam()..onBlocked = () => blocked++;
      final flow = BarsEffect(safetySeam: seam);
      final settings = VisualizerSettings(
        palette: ColorPalette.energy,
        style: EffectStyle.flow,
      );
      final rush = paletteColors[ColorPalette.energy]!;

      var t = 0;
      for (var frame = 0; frame < 240; frame++) {
        t += 20; // 4.8 seconds (~2.4 bars at 120 BPM)
        flow.onAnalyzedAudio(
          _audioFrame(t, bpm: 120, beatInBar: (t ~/ 500) % 4),
          t,
          settings,
        );
        flow.paint(_canvas(), _size, rush[0], rush[1], settings, 20.0);
      }

      expect(blocked, 0);
    });

    test('legal <= 180 BPM beat swaps pass with 0 false blocks', () {
      var blocked = 0;
      final seam = VisualSafetySeam()..onBlocked = () => blocked++;
      seam.applyRemoteConfig(<String, dynamic>{'fl_enabled': 0});
      final rush = paletteColors[ColorPalette.energy]!;

      // 175 BPM = 342.8 ms per beat (< 3 swaps per 1000 ms window).
      const beatMs = 343;
      for (var i = 0; i < 24; i++) {
        final wanted = i.isEven ? rush[0] : rush[1];
        final out = seam.admitScreenColor(wanted, i * beatMs);
        expect(out, wanted);
      }
      expect(blocked, 0);
    });
  });
}

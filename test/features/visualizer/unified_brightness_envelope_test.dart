import 'dart:math' as math;

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/show_state.dart';
import 'package:crowd/common/crowd_color_math.dart';
import 'package:crowd/audio/unified_musical_state.dart';
import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:crowd/features/visualizer/unified_brightness_envelope.dart';
import 'package:crowd/features/visualizer/visual_safety_seam.dart';

void main() {
  UnifiedMusicalState makeState(
    UnifiedSection section, {
    double energy = 0.7,
    double tension = 0.0,
    double tensionMemory = 0.0,
    double nowMs = 5000.0,
    double dropEnteredMs = -1.0,
  }) =>
      UnifiedMusicalState(
        section: section,
        previousSection: UnifiedSection.groove,
        nowMs: nowMs,
        sectionEnteredMs: nowMs,
        dropEnteredMs: dropEnteredMs,
        isDropEdge: section == UnifiedSection.drop && dropEnteredMs == nowMs,
        isSectionChange: false,
        energy: energy,
        subBass: energy,
        tension: tension,
        tensionMemory: tensionMemory,
        pulseConfidence: 0.9,
        isRhythmic: true,
        bpm: 128.0,
        beatPeriodSec: 60.0 / 128.0,
      );

  group('UnifiedBrightnessEnvelope', () {
    test('Brightness breathes smoothly with slew-rate cap (zero jarring jumps) and lifts cleanly on drop', () {
      final env = UnifiedBrightnessEnvelope()..reset(initialBrightness: 0.72);
      env.applyRemoteConfig({'ube_enabled': 1});

      // 1.0 s of preDropBreath with high tensionMemory -> smooth organic inhale.
      final breath = makeState(
        UnifiedSection.preDropBreath,
        energy: 0.15,
        tensionMemory: 0.95,
      );
      var prev = env.brightness;
      for (var i = 0; i < 60; i++) {
        env.step(
          state: breath,
          dtSec: 1.0 / 60.0,
        );
        // Never jumps sharply in a single 16.7 ms frame (<= 0.015/frame).
        expect((env.brightness - prev).abs(), lessThanOrEqualTo(0.015));
        prev = env.brightness;
      }
      expect(env.brightness, lessThan(0.45));

      // 0.8 s of genuine drop -> smooth, powerful lift >= 0.85 without harsh strobe.
      final drop = makeState(
        UnifiedSection.drop,
        energy: 0.95,
        nowMs: 6000.0,
        dropEnteredMs: 6000.0,
      );
      for (var i = 0; i < 48; i++) {
        env.step(
          state: drop,
          dtSec: 1.0 / 60.0,
        );
        expect((env.brightness - prev).abs(), lessThanOrEqualTo(0.02));
        prev = env.brightness;
      }
      expect(env.brightness, greaterThanOrEqualTo(0.85));
    });

    test('ThermalGuard caps the paint gain at L3 only', () {
      final drop = makeState(UnifiedSection.drop, energy: 1.0);
      double gain(ThermalGuardLevel thermal) =>
          (UnifiedBrightnessEnvelope()..reset(initialBrightness: 1.0))
              .step(state: drop, dtSec: 0.0167, thermal: thermal);
      expect(gain(ThermalGuardLevel.l0Nominal), greaterThan(0.9));
      expect(gain(ThermalGuardLevel.l3Critical), closeTo(0.35, 1e-6));
      expect(ThermalGuardLevel.l2Serious.allowRearTorch, isTrue);
      expect(ThermalGuardLevel.l3Critical.allowRearTorch, isFalse);
      expect(ThermalGuardLevel.l1Fair.allowRearTorch, isTrue);
    });

    test('Buildup lifts gradually, outro/silence glide down smoothly, and isSettlingFor tracks convergence', () {
      final env = UnifiedBrightnessEnvelope()..reset(initialBrightness: 0.50);
      env.applyRemoteConfig({'ube_enabled': 1});

      // Buildup: tension and phraseProgress climb -> brightness rises smoothly without spikes.
      var prev = env.brightness;
      for (var i = 0; i < 90; i++) {
        final frac = i / 90.0;
        final buildState = UnifiedMusicalState(
          section: UnifiedSection.buildup,
          previousSection: UnifiedSection.groove,
          nowMs: 1000.0 + i * 16.67,
          sectionEnteredMs: 1000.0,
          dropEnteredMs: -1.0,
          isDropEdge: false,
          isSectionChange: false,
          energy: 0.75,
          subBass: 0.25,
          tension: 0.35 + 0.60 * frac,
          tensionMemory: 0.35 + 0.60 * frac,
          pulseConfidence: 0.90,
          isRhythmic: true,
          bpm: 128.0,
          beatPeriodSec: 60.0 / 128.0,
          phraseProgress: frac,
          phraseConfidence: 0.85,
        );
        env.step(
          state: buildState,
          dtSec: 1.0 / 60.0,
        );
        expect((env.brightness - prev).abs(), lessThanOrEqualTo(0.01));
        prev = env.brightness;
      }
      expect(env.brightness, greaterThan(0.65));
      expect(env.brightness, lessThan(0.95));

      // Outro -> smooth gradual descent without sharp drops.
      final peakBeforeOutro = env.brightness;
      final outro = makeState(UnifiedSection.outro, energy: 0.25);
      expect(env.isSettlingFor(outro), isTrue);
      for (var i = 0; i < 120; i++) {
        env.step(state: outro, dtSec: 1.0 / 60.0);
        expect((env.brightness - prev).abs(), lessThanOrEqualTo(0.005));
        prev = env.brightness;
      }
      expect(env.brightness, lessThan(peakBeforeOutro - 0.08));

      // Silence eventually settles so render ticker can enter idle.
      final silence = makeState(UnifiedSection.silence, energy: 0.0);
      expect(env.isSettlingFor(silence), isTrue);
      for (var i = 0; i < 1200; i++) {
        env.step(state: silence, dtSec: 1.0 / 60.0);
      }
      expect(env.isSettlingFor(silence), isFalse);
      expect(env.brightness, closeTo(0.16, 0.01));
    });
  });

  group('FlashLimiter & VisualSafetySeam (WCAG 2.2 SC 2.3.1)', () {
    test('Strict 360 ms opposite-cycle cap enforces <= 2.8 Hz and blocks rapid opaque Pulse rings', () {
      final seam = VisualSafetySeam(maxFlashesPerSecond: 3);
      seam.applyRemoteConfig({'fl_min_cycle_gap_ms': 360});

      const black = Color(0xFF000000);
      const white = Color(0xFFFFFFFF);
      const satRed = Color(0xFFFF0000);

      // First opaque white ring over black admitted at t=1000 ms.
      expect(
        seam.admitOpaqueRing(
          bgColor: black,
          ringColor: white,
          coverageFrac: 0.50,
          nowMs: 1000,
        ),
        isTrue,
      );
      // 200 ms later (< 360 ms) -> MUST be blocked.
      expect(
        seam.admitOpaqueRing(
          bgColor: black,
          ringColor: satRed,
          coverageFrac: 0.50,
          nowMs: 1200,
        ),
        isFalse,
      );
      // 370 ms later (>= 360 ms) -> admitted.
      expect(
        seam.admitOpaqueRing(
          bgColor: black,
          ringColor: white,
          coverageFrac: 0.50,
          nowMs: 1370,
        ),
        isTrue,
      );
      expect(FlashLimiter.requiresHalfTimeStride(170.0), isTrue);
      expect(FlashLimiter.requiresHalfTimeStride(160.0), isFalse);
    });
  });

  group('stepShow: the shared state leads the light (issue-177)', () {
    ShowState show(ShowLight light, {bool drop = false, bool noPulse = false}) =>
        ShowState(
          mode: drop ? ShowMode.drop : ShowMode.normal,
          sure: 0.9,
          level: 0.7,
          sinceMs: 0,
          light: light,
          noPulse: noPulse,
        );
    final env = UnifiedBrightnessEnvelope();

    /// Largest change within 100 ms over [seconds] of [s].
    double play(ShowState s, double seconds) {
      final last = <double>[env.brightness];
      var most = 0.0;
      for (var t = 0.0; t < seconds; t += 1 / 60) {
        env.stepShow(show: s, dtSec: 1 / 60);
        last.add(env.brightness);
        if (last.length > 7) last.removeAt(0);
        for (final v in last) {
          final d = (env.brightness - v).abs();
          if (d > most) most = d;
        }
      }
      return most;
    }

    test('drop stands out from the groove by 0.15 and from the breath by 0.55',
        () {
      env.reset();
      play(show(ShowLight.usual), 10);
      final groove = env.brightness;
      play(show(ShowLight.breath), 4);
      final breath = env.brightness;
      play(show(ShowLight.peak, drop: true), 2);
      expect(env.brightness - groove, greaterThanOrEqualTo(0.15));
      expect(env.brightness - breath, greaterThanOrEqualTo(0.55));
    });

    test('without a pulse the light breathes on its step, never near black', () {
      for (final light in ShowLight.values) {
        if (light == ShowLight.breath) continue;
        env.reset();
        play(show(light), 12);
        final s = show(light, noPulse: true);
        play(s, 6.4);
        var lo = 1.0, hi = 0.0;
        for (var i = 0; i < 128; i++) {
          expect(play(s, 0.1), lessThanOrEqualTo(0.03), reason: '$light');
          if (env.brightness < lo) lo = env.brightness;
          if (env.brightness > hi) hi = env.brightness;
        }
        expect(hi - lo, greaterThan(0.12), reason: '$light');
        expect(lo, greaterThanOrEqualTo(0.31), reason: '$light');
        expect(env.isMovingFor(s), isTrue);
        expect(play(show(light), 12), lessThanOrEqualTo(0.08));
      }
    });

    test('no way between two steps jumps, the drop included', () {
      for (final from in ShowLight.values) {
        for (final to in ShowLight.values) {
          for (final drop in [false, true]) {
            env.reset();
            play(show(from), 12);
            expect(play(show(to, drop: drop), 12), lessThanOrEqualTo(0.08),
                reason: '$from > $to drop=$drop');
            expect(env.brightness, inInclusiveRange(0.14, 1.0));
          }
        }
      }
    });

    test('late frames (4 fps, a resumed app) make no jump either', () {
      for (final dt in [0.1, 0.25, 3.0, double.nan]) {
        env.reset();
        play(show(ShowLight.usual), 10);
        final before = env.brightness;
        env.stepShow(
            show: show(ShowLight.full, drop: true),
            dtSec: dt);
        expect(env.brightness - before, lessThanOrEqualTo(0.08), reason: '$dt');
      }
    });

    test('a guest joining or leaving glides to the group and back, no jump',
        () {
      env.reset();
      final s = show(ShowLight.full);
      play(s, 12);
      final alone = env.brightness;
      final group = UnifiedBrightnessEnvelope.forLight(0.57);
      var last = alone;
      for (final light in [0.57, null]) {
        for (var i = 0; i < 600; i++) {
          env.stepShow(
              show: s,
              dtSec: 1 / 60,
              light: light);
          expect((env.brightness - last).abs(), lessThan(0.01));
          last = env.brightness;
        }
        expect(env.brightness, closeTo(light == null ? alone : group, 0.001));
        expect(env.isMovingFor(s, light: light), isFalse);
      }
    });

    test('forLight is the inverse of what is painted', () {
      for (final share in [0.05, 0.3, 0.5, 0.9, 1.0]) {
        final b = UnifiedBrightnessEnvelope.forLight(share);
        final light = CrowdColorMath.srgbToLinear(
            UnifiedBrightnessEnvelope.stevensGain(b));
        expect(light, closeTo(share, 0.01));
      }
    });

    test('a step stands still once reached; without a beat it breathes', () {
      env.reset();
      play(show(ShowLight.usual), 10);
      final at = env.brightness;
      play(show(ShowLight.usual), 20);
      expect(env.brightness, at);
      expect(env.isMovingFor(show(ShowLight.usual)), isFalse);
      play(show(ShowLight.open), 5);
      expect(env.isMovingFor(show(ShowLight.open)), isTrue);
      var lo = 1.0, hi = 0.0;
      for (var i = 0; i < 100; i++) {
        play(show(ShowLight.open), 0.1);
        if (env.brightness < lo) lo = env.brightness;
        if (env.brightness > hi) hi = env.brightness;
      }
      expect(hi - lo, inInclusiveRange(0.10, 0.20));
    });

    test('heat caps the shared state\'s light too', () {
      play(show(ShowLight.full), 20);
      expect(
          env.stepShow(
              show: show(ShowLight.full),
              dtSec: 0.1,
              thermal: ThermalGuardLevel.l3Critical),
          closeTo(0.35, 1e-6));
    });
  });

  test('a hit glides to the top without a jump and glides back', () {
    ShowState at(bool punch, [ShowLight light = ShowLight.usual]) => ShowState(
        mode: ShowMode.normal,
        sure: 1,
        level: 0.7,
        sinceMs: 0,
        light: light,
        punch: punch);
    final usual = UnifiedBrightnessEnvelope.levels[ShowLight.usual]!;
    final env = UnifiedBrightnessEnvelope()..reset(initialBrightness: usual);
    var was = env.brightness, top = was, biggest = 0.0;
    for (var i = 0; i < 300; i++) {
      env.stepShow(show: at(i < 12), dtSec: 1 / 60);
      biggest = math.max(biggest, (env.brightness - was).abs());
      was = env.brightness;
      top = math.max(top, was);
    }
    expect(top, greaterThan(0.95));
    expect(biggest * 6, lessThan(0.08), reason: 'per 100 ms');
    expect(env.brightness, closeTo(usual, 0.01));

    for (final (bool punches, double? light, ShowLight step) in [
      (false, null, ShowLight.usual),
      (true, 0.25, ShowLight.usual),
      (true, null, ShowLight.rest),
    ]) {
      final still = UnifiedBrightnessEnvelope()
        ..reset(initialBrightness: usual);
      for (var i = 0; i < 60; i++) {
        still.stepShow(
            show: at(true, step),
            dtSec: 1 / 60,
            light: light,
            punches: punches);
      }
      expect(still.brightness, lessThanOrEqualTo(usual + 0.01), reason: '$step');
    }
  });

  test('a late first frame, a frozen hit and a full budget', () {
    final usual = UnifiedBrightnessEnvelope.levels[ShowLight.usual]!;
    const hit = ShowState(
        mode: ShowMode.normal, sure: 1, level: 0.7, sinceMs: 0, punch: true);
    final env = UnifiedBrightnessEnvelope()..reset(initialBrightness: usual);
    env.stepShow(show: hit, dtSec: 0.25);
    for (var i = 0; i < 5; i++) {
      env.stepShow(show: hit, dtSec: 1 / 60);
    }
    expect(env.brightness - usual, lessThanOrEqualTo(0.08), reason: '100 ms');
    for (var i = 0; i < 600; i++) {
      env.stepShow(show: hit, dtSec: 1 / 60);
    }
    expect(env.brightness, closeTo(usual, 0.01));

    final full = UnifiedBrightnessEnvelope()
      ..reset(initialBrightness: usual)
      ..admitPunch = () => false;
    for (var i = 0; i < 30; i++) {
      full.stepShow(show: hit, dtSec: 1 / 60);
    }
    expect(full.brightness, closeTo(usual, 0.01));
  });
}

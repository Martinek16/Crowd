import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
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
    test('Pre-drop breath dips rapidly (220 ms tau) and drop spikes instantly (25 ms tau)', () {
      final env = UnifiedBrightnessEnvelope()..reset(initialBrightness: 0.80);
      env.applyRemoteConfig({'ube_enabled': 1});

      // 350 ms of preDropBreath with high tensionMemory -> rapid inhale dip.
      final breath = makeState(
        UnifiedSection.preDropBreath,
        energy: 0.15,
        tensionMemory: 0.95,
      );
      for (var i = 0; i < 21; i++) {
        env.step(
          state: breath,
          dtSec: 1.0 / 60.0,
          autoBrightnessEnabled: true,
        );
      }
      expect(env.brightness, lessThan(0.35));

      // 80 ms of drop -> instant 25 ms impact spike >= 0.90.
      final drop = makeState(
        UnifiedSection.drop,
        energy: 0.95,
        nowMs: 6000.0,
        dropEnteredMs: 6000.0,
      );
      for (var i = 0; i < 5; i++) {
        env.step(
          state: drop,
          dtSec: 1.0 / 60.0,
          autoBrightnessEnabled: true,
        );
      }
      expect(env.brightness, greaterThanOrEqualTo(0.90));
    });

    test('Respects Brightness follows the music OFF toggle and ThermalGuard L0-L3', () {
      final env = UnifiedBrightnessEnvelope()..reset(initialBrightness: 0.30);
      final calm = makeState(UnifiedSection.silence, energy: 0.0);

      // User turned "Brightness follows the music" OFF -> gain stays 1.0 at L0.
      final g0 = env.step(
        state: calm,
        dtSec: 0.0167,
        autoBrightnessEnabled: false,
        thermal: ThermalGuardLevel.l0Nominal,
      );
      expect(g0, closeTo(1.0, 1e-6));

      // At L3 critical, APL paint gain is capped <= 0.35 even with toggle OFF.
      final g3 = env.step(
        state: calm,
        dtSec: 0.0167,
        autoBrightnessEnabled: false,
        thermal: ThermalGuardLevel.l3Critical,
      );
      expect(g3, closeTo(0.35, 1e-6));
      expect(ThermalGuardLevel.l2Serious.allowRearTorch, isFalse);
      expect(ThermalGuardLevel.l1Fair.allowRearTorch, isTrue);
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
}

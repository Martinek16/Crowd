import 'dart:ui' show Color;

import 'package:crowd/common/crowd_color_math.dart';
import 'package:crowd/common/custom_palette_guardrails.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CustomPaletteGuardrails 5-stage engine', () {
    test('Stage 1 rejects dark brown and muddy grey, accepts white zone', () {
      expect(
        CustomPaletteGuardrails.isVisibleAndPure(const Color(0xFF2B1D14)),
        isFalse,
      );
      expect(
        CustomPaletteGuardrails.isVisibleAndPure(const Color(0xFF777777)),
        isFalse,
      );
      expect(
        CustomPaletteGuardrails.isVisibleAndPure(const Color(0xFFFFECC4)),
        isTrue,
      );
      expect(
        CustomPaletteGuardrails.isVisibleAndPure(const Color(0xFF10DCEB)),
        isTrue,
      );
    });

    test('Stage 2 rejects two too-similar blues, accepts complementary pair', () {
      expect(
        CustomPaletteGuardrails.areTooSimilar(
          const Color(0xFF2060FF),
          const Color(0xFF3070FF),
        ),
        isTrue,
      );
      expect(
        CustomPaletteGuardrails.areTooSimilar(
          const Color(0xFFF5641E),
          const Color(0xFF10DCEB),
        ),
        isFalse,
      );
    });

    test('Stage 3 triggers soft CVD warning on green + light pink pair', () {
      final check = CustomPaletteGuardrails.evaluate(
        const Color(0xFF0ED67A),
        const Color(0xFFFF5E7E),
      );
      expect(check.cvdWarning, isTrue);
      // Soft warning: still valid if ΔE >= 0.22, and improveCvdContrast lifts it.
      final improved = CustomPaletteGuardrails.improveCvdContrast(
        const Color(0xFF0ED67A),
        const Color(0xFFFF5E7E),
      );
      expect(
        CrowdColorMath.minCvdDeltaE(const Color(0xFF0ED67A), improved),
        greaterThan(check.minCvdDeltaE),
      );
    });

    test('Stage 4 pulls raw pure primaries inward 5-6% while leaving calibrated colours untouched', () {
      const rawRed = Color(0xFFFF0000);
      final calRed = CustomPaletteGuardrails.offPrimaryCalibrate(rawRed);
      expect((calRed.r * 255).round(), lessThanOrEqualTo(245));
      expect((calRed.g * 255).round(), greaterThanOrEqualTo(12));
      expect((calRed.b * 255).round(), greaterThanOrEqualTo(12));

      // Calibrated concert colour stays byte-identical.
      const crimson = Color(0xFFDC142C);
      expect(CustomPaletteGuardrails.offPrimaryCalibrate(crimson), crimson);
    });

    test('Stage 5 flags WCAG 2.2 red flash on Crimson Red + Arctic Ice', () {
      final check = CustomPaletteGuardrails.evaluate(
        const Color(0xFFDC142C),
        const Color(0xFFA8D4FF),
      );
      expect(check.isValid, isTrue);
      expect(check.triggersRedFlashGuard, isTrue);
    });

    test('suggestContrastB produces valid, high-contrast partner for every curated swatch', () {
      for (final swatch in CustomPaletteGuardrails.curatedStageSwatches) {
        final partner = CustomPaletteGuardrails.suggestContrastB(swatch);
        final check = CustomPaletteGuardrails.evaluate(swatch, partner);
        expect(check.isValid, isTrue, reason: 'swatch $swatch -> $partner');
        expect(check.oklabDeltaE, greaterThanOrEqualTo(0.22));
      }
    });
  });
}

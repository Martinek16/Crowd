import 'dart:ui' show Color;

import 'package:crowd/common/crowd_color_math.dart';
import 'package:crowd/common/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WCAG 2.2 linear saturated red & CIE 1976 UCS Δu\'v\'', () {
    test('Crimson Red #DC142C is linear saturated red (~0.96) and Δu\'v\' > 0.20 vs Arctic Ice', () {
      const crimson = Color(0xFFDC142C);
      const arctic = Color(0xFFA8D4FF);
      expect(CrowdColorMath.linearRedRatio(crimson), greaterThan(0.94));
      expect(CrowdColorMath.isLinearSaturatedRed(crimson), isTrue);
      expect(CrowdColorMath.deltaUv(crimson, arctic), greaterThan(0.25));
      expect(CrowdColorMath.isWcag22RedFlash(crimson, arctic), isTrue);
    });

    test('Ember & Champagne has Δu\'v\' < 0.20 (not a WCAG 2.2 red flash)', () {
      const ember = Color(0xFFF5641E);
      const champagne = Color(0xFFFFECC4);
      expect(CrowdColorMath.linearRedRatio(ember), greaterThan(0.80));
      expect(CrowdColorMath.deltaUv(ember, champagne), lessThan(0.20));
      expect(CrowdColorMath.isWcag22RedFlash(ember, champagne), isFalse);
    });

    test('Neon Club Hot Magenta #F0209A sits below 0.80 linear red ratio', () {
      const magenta = Color(0xFFF0209A);
      expect(CrowdColorMath.linearRedRatio(magenta), lessThan(0.80));
      expect(CrowdColorMath.isLinearSaturatedRed(magenta), isFalse);
    });
  });

  group('OKLab / OKLCH & curated 7 concert palettes invariants', () {
    test('all 14 concert colours are unique with pairwise OKLab ΔE >= 0.105', () {
      final all = <Color>[
        for (final spec in curatedPaletteSpecs.values) ...spec.concert,
      ];
      expect(all, hasLength(14));
      var minDe = double.infinity;
      for (var i = 0; i < all.length; i++) {
        for (var j = i + 1; j < all.length; j++) {
          final de = CrowdColorMath.oklabDeltaE(all[i], all[j]);
          if (de < minDe) minDe = de;
        }
      }
      expect(minDe, greaterThanOrEqualTo(0.105));
    });

    test('all 7 concert pairs clear Machado 2009 CVD ΔE >= 0.17', () {
      for (final entry in curatedPaletteSpecs.entries) {
        final pair = entry.value.concert;
        final cvd = CrowdColorMath.minCvdDeltaE(pair[0], pair[1]);
        expect(cvd, greaterThanOrEqualTo(0.17), reason: entry.key.name);
      }
    });

    test('OKLCH round-trip preserves sRGB colours accurately', () {
      for (final c in const [
        Color(0xFFF5641E),
        Color(0xFF1E56FF),
        Color(0xFF10DCEB),
        Color(0xFF14D880),
        Color(0xFFFFECC4),
      ]) {
        final ok = CrowdColorMath.toOklch(c);
        final back = CrowdColorMath.fromOklch(ok.l, ok.c, ok.hRad);
        expect(CrowdColorMath.oklabDeltaE(c, back), lessThan(0.005));
      }
    });
  });

  group('APCA-W3 0.0.98G perceptual contrast', () {
    test('white on black and black on white exceed |Lc| >= 100', () {
      expect(
        CrowdColorMath.apcaContrast(
          const Color(0xFFFFFFFF),
          const Color(0xFF000000),
        ).abs(),
        greaterThan(100.0),
      );
      expect(
        CrowdColorMath.apcaContrast(
          const Color(0xFF000000),
          const Color(0xFFFFFFFF),
        ).abs(),
        greaterThan(100.0),
      );
    });

    test('identical colours yield 0', () {
      expect(
        CrowdColorMath.apcaContrast(
          const Color(0xFF808080),
          const Color(0xFF808080),
        ),
        0.0,
      );
    });
  });
}

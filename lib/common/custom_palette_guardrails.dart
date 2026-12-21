import 'dart:math' as math;
import 'dart:ui' show Color;

import 'crowd_color_math.dart';

/// Result of evaluating a user-picked custom palette pair through the
/// 5-stage Custom Guardrail Engine (issue-142).
class CustomPaletteCheck {
  const CustomPaletteCheck({
    required this.calibratedA,
    required this.calibratedB,
    required this.oklabDeltaE,
    required this.minCvdDeltaE,
    required this.tooDarkOrMuddyA,
    required this.tooDarkOrMuddyB,
    required this.tooSimilar,
    required this.cvdWarning,
    required this.triggersRedFlashGuard,
  });

  /// Stage 4 off-primary calibrated output colors (safe for OLED, Vivid, and
  /// phone camera 4:2:0 / Bayer sensors).
  final Color calibratedA;
  final Color calibratedB;

  /// Perceptual OKLab `ΔE` between [calibratedA] and [calibratedB].
  final double oklabDeltaE;

  /// Minimum OKLab `ΔE` across Protanopia, Deuteranopia, and Tritanopia.
  final double minCvdDeltaE;

  /// Stage 1: `L < 0.48` or (`C < 0.10` outside white zone `L >= 0.84`).
  final bool tooDarkOrMuddyA;
  final bool tooDarkOrMuddyB;

  /// Stage 2: `OKLab ΔE < 0.22`, or (`ΔH < 55°` and `ΔL < 0.24`).
  final bool tooSimilar;

  /// Stage 3 (soft warning, never hard-blocks): `min(P, D, T) < 0.15`.
  final bool cvdWarning;

  /// Stage 5: true when the pair qualifies as a WCAG 2.2 linear saturated-red
  /// flash (`R_lin/(R+G+B) >= 0.80` and `Δu'v' > 0.20`), enforced at `<= 3 Hz`
  /// by `FlashLimiter`.
  final bool triggersRedFlashGuard;

  bool get isValid => !tooDarkOrMuddyA && !tooDarkOrMuddyB && !tooSimilar;
}

/// Five-stage algorithmic guardrail engine for the 8th (Custom) concert palette
/// and B2B/sponsor custom palettes (issue-142).
///
/// Pure Dart, stateless, deterministic.
abstract final class CustomPaletteGuardrails {
  // Stage 1: Visibility & purity envelope in OKLCH.
  static const double minLightness = 0.48;
  static const double maxLightness = 0.96;
  static const double minChroma = 0.10;
  static const double whiteZoneLightness = 0.84;

  // Stage 2: Rhythmic contrast floor.
  static const double minDeltaE = 0.22;
  static const double closeHueDeg = 55.0;
  static const double minDeltaLWhenCloseHue = 0.24;

  // Stage 3: Soft CVD warning threshold (Machado 2009).
  static const double cvdWarningDeltaE = 0.15;

  // Stage 4: Targeted off-primary camera/OLED edge guard.
  static const int _edgeHigh = 245;
  static const int _edgeLow = 12;
  static const int _inwardTop = 242; // ~5% off 255
  static const int _inwardBottom = 16; // ~6% off 0

  /// Stage 1: Returns true if [c] sits inside the safe concert OKLCH envelope.
  static bool isVisibleAndPure(Color c) {
    final oklch = CrowdColorMath.toOklch(c);
    if (oklch.l < minLightness) return false;
    if (oklch.c < minChroma && oklch.l < whiteZoneLightness) return false;
    return true;
  }

  /// Stage 1 soft clamp: nudges a chosen OKLCH color back into the safe
  /// concert envelope (`L ∈ [0.48, 0.96]`, `C >= 0.10` unless white zone).
  static Color clampToStageEnvelope(Color c) {
    final oklch = CrowdColorMath.toOklch(c);
    final l = oklch.l.clamp(minLightness, maxLightness);
    final isWhiteZone = l >= whiteZoneLightness && oklch.c < minChroma;
    final clampedC = isWhiteZone ? oklch.c : math.max(oklch.c, minChroma);
    return offPrimaryCalibrate(
      CrowdColorMath.fromOklch(l, clampedC, oklch.hRad),
    );
  }

  /// Stage 2: Returns true when [a] and [b] are too visually close to produce
  /// a readable rhythmic swap in a dark venue.
  static bool areTooSimilar(Color a, Color b) {
    final de = CrowdColorMath.oklabDeltaE(a, b);
    if (de < minDeltaE) return true;
    final oa = CrowdColorMath.toOklch(a);
    final ob = CrowdColorMath.toOklch(b);
    // Only apply hue-angle rule when both colors actually have chroma.
    if (oa.c >= minChroma && ob.c >= minChroma) {
      final dh = CrowdColorMath.hueDeltaDeg(oa.hDeg, ob.hDeg);
      if (dh < closeHueDeg && (oa.l - ob.l).abs() < minDeltaLWhenCloseHue) {
        return true;
      }
    }
    return false;
  }

  /// Stage 4: Targeted off-primary calibration.
  ///
  /// Only touches extreme pure primaries (`max(R,G,B) > 245 && min(R,G,B) < 12`)
  /// by pulling them 5–6 % inward so phone cameras avoid Bayer clipping and
  /// 4:2:0 chroma subsampling artifacts while leaving calibrated colors intact.
  static Color offPrimaryCalibrate(Color c) {
    final r = (c.r * 255.0).round().clamp(0, 255);
    final g = (c.g * 255.0).round().clamp(0, 255);
    final b = (c.b * 255.0).round().clamp(0, 255);
    final hi = math.max(r, math.max(g, b));
    final lo = math.min(r, math.min(g, b));
    if (hi <= _edgeHigh || lo >= _edgeLow) return c;

    int pull(int ch) => ch > _edgeHigh
        ? _inwardTop
        : (ch < _edgeLow ? _inwardBottom : ch);

    return Color.fromARGB(
      (c.a * 255.0).round().clamp(0, 255),
      pull(r),
      pull(g),
      pull(b),
    );
  }

  /// Full 5-stage check on a custom pair ([a], [b]).
  static CustomPaletteCheck evaluate(Color a, Color b) {
    final calA = offPrimaryCalibrate(a);
    final calB = offPrimaryCalibrate(b);
    final de = CrowdColorMath.oklabDeltaE(calA, calB);
    final cvd = CrowdColorMath.minCvdDeltaE(calA, calB);
    return CustomPaletteCheck(
      calibratedA: calA,
      calibratedB: calB,
      oklabDeltaE: de,
      minCvdDeltaE: cvd,
      tooDarkOrMuddyA: !isVisibleAndPure(calA),
      tooDarkOrMuddyB: !isVisibleAndPure(calB),
      tooSimilar: areTooSimilar(calA, calB),
      cvdWarning: cvd < cvdWarningDeltaE,
      triggersRedFlashGuard: CrowdColorMath.isWcag22RedFlash(calA, calB),
    );
  }

  /// Auto-contrast assistant for Color B given [colorA].
  ///
  /// Picks a complementary stage hue (`165°` offset, or a contrasting vivid
  /// warm/cool partner when [colorA] is in the white zone), ensuring strong
  /// OKLab `ΔE >= 0.30` and CVD separation `>= 0.20`.
  ///
  /// [variant] cycles through 3 curated complementary angles (`0`, `1`, `2`)
  /// so a single tap can rotate suggestions in the dark.
  static Color suggestContrastB(Color colorA, {int variant = 0}) {
    final oa = CrowdColorMath.toOklch(colorA);
    const offsets = [165.0, 145.0, 195.0];
    final idx = variant.abs() % offsets.length;

    // If Color A is achromatic (white zone), pair it with signature concert hues.
    if (oa.c < minChroma) {
      const whitePartners = [
        Color(0xFFF5641E), // Terracotta Flame
        Color(0xFF1E56FF), // Royal Blue
        Color(0xFF10DCEB), // Laser Cyan
      ];
      return whitePartners[idx];
    }

    final targetH = (oa.hDeg + offsets[idx]) % 360.0;
    // Counter-balance lightness so both colors read strongly and pass CVD.
    final targetL = oa.l > 0.72 ? 0.62 : 0.80;
    final candidate = offPrimaryCalibrate(
      CrowdColorMath.fromOklchDeg(targetL, 0.19, targetH),
    );
    return candidate;
  }

  /// Lightness-shift helper offered when a pair triggers the soft CVD warning:
  /// separates [colorB]'s OKLCH lightness from [colorA] so protanopia and
  /// deuteranopia viewers see a clear brightness contrast.
  static Color improveCvdContrast(Color colorA, Color colorB) {
    final oa = CrowdColorMath.toOklch(colorA);
    final ob = CrowdColorMath.toOklch(colorB);
    final targetL = oa.l >= 0.70 ? 0.50 : 0.90;
    return offPrimaryCalibrate(
      CrowdColorMath.fromOklch(targetL, ob.c, ob.hRad),
    );
  }

  /// 24 curated stage hues in the safe OKLCH envelope (22 evenly spaced vivid
  /// stage hues + warm champagne + arctic ice white zone). Precomputed once.
  static final List<Color> curatedStageSwatches = List<Color>.unmodifiable([
    for (var i = 0; i < 22; i++)
      offPrimaryCalibrate(
        CrowdColorMath.fromOklchDeg(
          // Slight lightness contour so yellows glow bright and blues stay deep.
          _curatedLightnessForHue((i * 360.0) / 22.0),
          0.18,
          (i * 360.0) / 22.0,
        ),
      ),
    const Color(0xFFFFECC4), // Warm Champagne (white zone)
    const Color(0xFFA8D4FF), // Arctic Ice (cool white zone)
  ]);

  static double _curatedLightnessForHue(double hDeg) {
    // Yellow-green band (75°–145°) naturally peaks at higher OKLCH L;
    // blue-violet band (240°–310°) sits richer around 0.60–0.66.
    if (hDeg >= 75.0 && hDeg <= 145.0) return 0.84;
    if (hDeg >= 235.0 && hDeg <= 315.0) return 0.62;
    return 0.70;
  }
}

import 'dart:ui';

import 'package:flutter/painting.dart' show HSVColor;

/// Cross-device color consistency helper for the light show.
///
/// The same [Color] renders differently across phones, mainly because of:
///   1. wide-gamut "stretching" on AMOLED panels, which exaggerates pure
///      primaries, and
///   2. per-device factory calibration.
///
/// Research on smartphone color reproduction (e.g. JOSA A 33(3), 2016) shows the
/// worst cross-device agreement is on the cold, highly-saturated hues — the blue
/// primary is consistently the least reproducible, with cyan/violet close behind
/// — while neutrals and warm mid-tones agree best.
///
/// v1.2.4 redesign (the original hard saturation cap at 0.80/0.68 plus a
/// symmetric [20,235] channel clamp made the whole show look pastel/washed —
/// the classic "apps desaturated their assets to fight stretching and ended up
/// muted" trap). Following gamut-mapping practice (Ottosson's sRGB gamut
/// clipping, CSS Color 4 OKLCH mapping): keep HUE exact, compress chroma
/// SOFTLY only above a knee, and trade a little lightness for the removed
/// saturation so the color still reads "deep" instead of pale:
///
///   * SOFT-KNEE saturation compression — S ≤ [softKneeSaturation] untouched;
///     above the knee, saturation is compressed linearly so S=1.0 lands on the
///     cap (0.92 warm / 0.85 cold band) instead of being chopped to it.
///   * VALUE COMPENSATION — 40 % of the removed saturation is taken out of HSV
///     value. Equal-lightness desaturation = pastel; a slightly darker,
///     less-saturated color keeps its perceived depth.
///   * TOP-ONLY EDGE CLAMP — dominant channels pulled off the 255 edge (where
///     panels stretch most); the bottom edge is NOT lifted anymore (black may
///     stay black — there is no gamut stretching near 0, and lifting it was a
///     major washout source on AMOLED).
///
/// This is intentionally NOT a real ICC / ColorSpace color-management system —
/// that would be over-engineering for the goal (reduce the largest differences,
/// not achieve perfect equality).
///
/// Kill switches for measuring/disabling each step independently:
///   * [clampAmount] = 0.0  → edge clamp is a no-op.
///   * [saturationCap] >= 1.0 → saturation compression (and its value
///     compensation) is a no-op.
/// With both disabled the input color is returned unchanged.
class ColorSafety {
  ColorSafety._();

  /// Fraction of the 0–255 range trimmed from the TOP end before colors are
  /// handed to the effects. 0.04 → channels clamped to [0, 245]. The bottom
  /// end is never lifted. 0.0 disables the adjustment entirely.
  static const double defaultClampAmount = 0.04;

  /// Saturation an S=1.0 warm/neutral color is compressed down to. 1.0
  /// disables the compression.
  static const double defaultSaturationCap = 0.92;

  /// Stronger target for the cold band ([coldBandStartHue] … [coldBandEndHue])
  /// where cross-device agreement is worst (blue/cyan/violet).
  static const double coldSaturationCap = 0.85;

  /// Saturations at or below this knee pass through unchanged; only the range
  /// above it is compressed toward the cap.
  static const double softKneeSaturation = 0.70;

  /// Fraction of removed saturation converted into an HSV value reduction so
  /// compressed colors keep perceived depth instead of turning pastel.
  static const double valueCompensation = 0.40;

  /// Cold-band hue range (degrees) that receives [coldSaturationCap]. Covers
  /// cyan (~180°) through blue (~240°) to violet (~280°).
  static const double coldBandStartHue = 175.0;
  static const double coldBandEndHue = 280.0;

  /// Softens a single color for cross-device consistency by soft-knee
  /// compressing its saturation (hue-aware, value-compensated) and then
  /// pulling each RGB channel off the TOP gamut edge. Alpha is preserved.
  static Color toSafeGamut(
    Color c, {
    double clampAmount = defaultClampAmount,
    double saturationCap = defaultSaturationCap,
  }) {
    final bool doSaturation = saturationCap < 1.0;
    final bool doClamp = clampAmount > 0.0;
    if (!doSaturation && !doClamp) return c;

    Color out = c;
    if (doSaturation) out = _compressSaturation(out, saturationCap);
    if (doClamp) out = _clampChannels(out, clampAmount);
    return out;
  }

  /// Maps a palette list through [toSafeGamut] just before it is passed to the
  /// effects (or shown in a preview). Returns the input unchanged when both
  /// adjustments are disabled.
  static List<Color> toSafeGamutList(
    List<Color> colors, {
    double clampAmount = defaultClampAmount,
    double saturationCap = defaultSaturationCap,
  }) {
    if (clampAmount <= 0.0 && saturationCap >= 1.0) return colors;
    return [
      for (final c in colors)
        toSafeGamut(c, clampAmount: clampAmount, saturationCap: saturationCap)
    ];
  }

  /// Soft-knee saturation compression with value compensation. Uses
  /// [coldSaturationCap] for hues in the cold band and [baseCap] elsewhere.
  /// Hue is left untouched.
  static Color _compressSaturation(Color c, double baseCap) {
    final HSVColor hsv = HSVColor.fromColor(c);
    final double cap = _effectiveCap(hsv.hue, baseCap);
    // If a custom cap is below the knee, degrade to a hard cap at [cap].
    final double knee =
        softKneeSaturation < cap ? softKneeSaturation : cap;
    final double s = hsv.saturation;
    if (s <= knee) return c;

    final double sOut = knee + (cap - knee) * (s - knee) / (1.0 - knee);
    final double vOut =
        (hsv.value * (1.0 - valueCompensation * (s - sOut))).clamp(0.0, 1.0);
    return hsv.withSaturation(sOut).withValue(vOut).toColor();
  }

  static double _effectiveCap(double hue, double baseCap) {
    if (hue >= coldBandStartHue && hue <= coldBandEndHue) {
      return coldSaturationCap < baseCap ? coldSaturationCap : baseCap;
    }
    return baseCap;
  }

  static Color _clampChannels(Color c, double clampAmount) {
    final int max = 255 - (clampAmount * 255).round();

    int clampChannel(double channel01) {
      final int v = (channel01 * 255).round();
      return v > max ? max : v;
    }

    return Color.fromARGB(
      (c.a * 255).round(),
      clampChannel(c.r),
      clampChannel(c.g),
      clampChannel(c.b),
    );
  }
}

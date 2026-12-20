import 'dart:math' as math;
import 'dart:ui' show Color;

/// Pure-Dart color-space, contrast, and color-vision-deficiency math for Crowd.
///
/// Single source of truth for:
///   * IEC 61966-2-1 sRGB ↔ linear RGB transfer
///   * WCAG 2.x relative luminance (Y)
///   * WCAG 2.2 / ISO 9241-391 linear saturated-red ratio and CIE 1976 UCS
///     chromaticity `(u', v')` / `Δu'v'`
///   * OKLab / OKLCH (Björn Ottosson) with gamut-preserving chroma clamp
///   * APCA-W3 0.0.98G perceptual contrast (`|Lc|`)
///   * Machado (2009) 100% protanopia / deuteranopia / tritanopia simulation
///
/// Zero Flutter widget dependencies; deterministic and offline unit-testable.
abstract final class CrowdColorMath {
  /// D65 whitepoint in CIE 1976 UCS `(u', v')`, used as the achromatic fallback
  /// when linear luminance is zero (pure black).
  static const double d65UPrime = 0.1978398;
  static const double d65VPrime = 0.4683363;

  /// WCAG 2.2 / ISO 9241-391 saturated-red threshold in linear RGB.
  static const double saturatedRedRatio = 0.80;

  /// WCAG 2.2 / ISO 9241-391 saturated-red chromaticity transition threshold.
  static const double redFlashDeltaUvThreshold = 0.20;

  // ── sRGB ↔ Linear RGB (IEC 61966-2-1) ─────────────────────────────────────

  static double srgbToLinear(double c) {
    final v = c.clamp(0.0, 1.0);
    return v <= 0.04045
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  static double linearToSrgb(double v) {
    final c = v.clamp(0.0, 1.0);
    return c <= 0.0031308
        ? c * 12.92
        : 1.055 * math.pow(c, 1.0 / 2.4).toDouble() - 0.055;
  }

  /// WCAG 2.x sRGB relative luminance `Y` in `[0.0, 1.0]`.
  static double relativeLuminance(Color c) =>
      0.2126 * srgbToLinear(c.r) +
      0.7152 * srgbToLinear(c.g) +
      0.0722 * srgbToLinear(c.b);

  /// WCAG 2.x contrast ratio in `[1.0, 21.0]`.
  static double wcagContrast(Color a, Color b) {
    final la = relativeLuminance(a);
    final lb = relativeLuminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  // ── WCAG 2.2 / ISO 9241-391 Saturated Red & CIE 1976 UCS (u', v') ────────

  /// Linear-RGB red share `R_lin / (R_lin + G_lin + B_lin)`.
  static double linearRedRatio(Color c) {
    final r = srgbToLinear(c.r);
    final g = srgbToLinear(c.g);
    final b = srgbToLinear(c.b);
    final sum = r + g + b;
    if (sum <= 1e-12) return 0.0;
    return r / sum;
  }

  /// True when [c] meets WCAG 2.2 / ISO 9241-391 saturated red in linear RGB.
  static bool isLinearSaturatedRed(Color c) =>
      linearRedRatio(c) >= saturatedRedRatio;

  /// CIE 1976 UCS chromaticity coordinates `(u', v')` via D65 XYZ.
  static ({double u, double v}) toCie1976Uv(Color c) {
    final r = srgbToLinear(c.r);
    final g = srgbToLinear(c.g);
    final b = srgbToLinear(c.b);
    final x = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b;
    final y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b;
    final z = 0.0193339 * r + 0.1191920 * g + 0.9503041 * b;
    final denom = x + 15.0 * y + 3.0 * z;
    if (denom <= 1e-9) return (u: d65UPrime, v: d65VPrime);
    return (u: (4.0 * x) / denom, v: (9.0 * y) / denom);
  }

  /// Euclidean distance `Δu'v'` in CIE 1976 UCS.
  static double deltaUv(Color a, Color b) {
    final ua = toCie1976Uv(a);
    final ub = toCie1976Uv(b);
    return deltaUvCoords(ua.u, ua.v, ub.u, ub.v);
  }

  static double deltaUvCoords(double u1, double v1, double u2, double v2) {
    final du = u1 - u2;
    final dv = v1 - v2;
    return math.sqrt(du * du + dv * dv);
  }

  /// True when a transition between [a] and [b] qualifies as a WCAG 2.2
  /// saturated-red flash: at least one endpoint is linear saturated red
  /// (`R_lin / (R_lin + G_lin + B_lin) >= 0.80`) and `Δu'v' > 0.20`.
  static bool isWcag22RedFlash(Color a, Color b) {
    if (!isLinearSaturatedRed(a) && !isLinearSaturatedRed(b)) return false;
    return deltaUv(a, b) > redFlashDeltaUvThreshold;
  }

  // ── OKLab / OKLCH (Björn Ottosson) ────────────────────────────────────────

  static double _cbrt(double v) =>
      v < 0 ? -math.pow(-v, 1.0 / 3.0).toDouble() : math.pow(v, 1.0 / 3.0).toDouble();

  static ({double l, double a, double b}) toOklab(Color color) {
    final r = srgbToLinear(color.r);
    final g = srgbToLinear(color.g);
    final b = srgbToLinear(color.b);
    final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    final m = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return (
      l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    );
  }

  /// Converts [color] to OKLCH with `hRad` in `[-π, π]` and `hDeg` in `[0, 360)`.
  static ({double l, double c, double hRad, double hDeg}) toOklch(Color color) {
    final lab = toOklab(color);
    final c = math.sqrt(lab.a * lab.a + lab.b * lab.b);
    final hRad = math.atan2(lab.b, lab.a);
    final rawDeg = hRad * 180.0 / math.pi;
    final hDeg = rawDeg < 0 ? rawDeg + 360.0 : rawDeg;
    return (l: lab.l, c: c, hRad: hRad, hDeg: hDeg);
  }

  /// Shortest angular distance between two hues in degrees, in `[0, 180]`.
  static double hueDeltaDeg(double h1Deg, double h2Deg) {
    final diff = (h1Deg - h2Deg).abs() % 360.0;
    return diff > 180.0 ? 360.0 - diff : diff;
  }

  /// Euclidean distance in perceptual OKLab space.
  static double oklabDeltaE(Color a, Color b) {
    final la = toOklab(a);
    final lb = toOklab(b);
    final dl = la.l - lb.l;
    final da = la.a - lb.a;
    final db = la.b - lb.b;
    return math.sqrt(dl * dl + da * da + db * db);
  }

  static ({double r, double g, double b}) _oklchToLinearRgb(
    double lightness,
    double chroma,
    double hRad,
  ) {
    double cube(double v) => v * v * v;
    final a = chroma * math.cos(hRad);
    final b = chroma * math.sin(hRad);
    final l = cube(lightness + 0.3963377774 * a + 0.2158037573 * b);
    final m = cube(lightness - 0.1055613458 * a - 0.0638541728 * b);
    final s = cube(lightness - 0.0894841775 * a - 1.2914855480 * b);
    return (
      r: 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
      g: -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
      b: -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
    );
  }

  static bool _inUnitGamut(({double r, double g, double b}) rgb) =>
      rgb.r >= -1e-6 &&
      rgb.r <= 1.0 + 1e-6 &&
      rgb.g >= -1e-6 &&
      rgb.g <= 1.0 + 1e-6 &&
      rgb.b >= -1e-6 &&
      rgb.b <= 1.0 + 1e-6;

  /// Converts OKLCH (`hRad` in radians) to sRGB [Color], binary-searching
  /// chroma inward when out of sRGB gamut so hue and lightness stay exact.
  static Color fromOklch(double lightness, double chroma, double hRad) {
    final l = lightness.clamp(0.0, 1.0);
    final c = chroma < 0.0 ? 0.0 : chroma;
    var rgb = _oklchToLinearRgb(l, c, hRad);
    if (!_inUnitGamut(rgb) && c > 0.0) {
      var lo = 0.0;
      var hi = c;
      for (var i = 0; i < 16; i++) {
        final mid = (lo + hi) * 0.5;
        final probe = _oklchToLinearRgb(l, mid, hRad);
        if (_inUnitGamut(probe)) {
          lo = mid;
          rgb = probe;
        } else {
          hi = mid;
        }
      }
      rgb = _oklchToLinearRgb(l, lo, hRad);
    }
    return Color.from(
      alpha: 1.0,
      red: linearToSrgb(rgb.r),
      green: linearToSrgb(rgb.g),
      blue: linearToSrgb(rgb.b),
    );
  }

  /// Convenience overload accepting hue in degrees.
  static Color fromOklchDeg(double lightness, double chroma, double hDeg) =>
      fromOklch(lightness, chroma, hDeg * math.pi / 180.0);

  // ── APCA-W3 0.0.98G Perceptual Contrast ──────────────────────────────────

  static double _apcaY(Color c) {
    final r = math.pow(c.r.clamp(0.0, 1.0), 2.4).toDouble();
    final g = math.pow(c.g.clamp(0.0, 1.0), 2.4).toDouble();
    final b = math.pow(c.b.clamp(0.0, 1.0), 2.4).toDouble();
    final y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b;
    const blkThrs = 0.022;
    const blkClmp = 1.414;
    return y > blkThrs ? y : y + math.pow(blkThrs - y, blkClmp).toDouble();
  }

  /// Signed APCA-W3 (0.0.98G) lightness contrast `Lc` in `[-108, +106]`.
  /// Positive = dark text on light background; negative = light text on dark.
  /// Use `.abs() >= 60` for large bold headings / primary CTAs.
  static double apcaContrast(Color text, Color background) {
    final yTxt = _apcaY(text);
    final yBg = _apcaY(background);
    if ((yBg - yTxt).abs() < 0.0005) return 0.0;

    if (yBg > yTxt) {
      final sapc =
          (math.pow(yBg, 0.56).toDouble() - math.pow(yTxt, 0.57).toDouble()) *
          1.14;
      if (sapc < 0.1) return 0.0;
      return (sapc - 0.027) * 100.0;
    } else {
      final sapc =
          (math.pow(yBg, 0.65).toDouble() - math.pow(yTxt, 0.62).toDouble()) *
          1.14;
      if (sapc > -0.1) return 0.0;
      return (sapc + 0.027) * 100.0;
    }
  }

  // ── Machado (2009) 100% CVD Simulation Matrices (Linear RGB) ──────────────

  static Color _applyLinearMatrix(Color c, List<double> m) {
    final r = srgbToLinear(c.r);
    final g = srgbToLinear(c.g);
    final b = srgbToLinear(c.b);
    return Color.from(
      alpha: c.a,
      red: linearToSrgb(m[0] * r + m[1] * g + m[2] * b),
      green: linearToSrgb(m[3] * r + m[4] * g + m[5] * b),
      blue: linearToSrgb(m[6] * r + m[7] * g + m[8] * b),
    );
  }

  static const List<double> _protanopiaMatrix = [
    0.152286, 1.052583, -0.204868,
    0.114503, 0.786281, 0.099216,
    -0.003882, -0.048116, 1.051998,
  ];

  static const List<double> _deuteranopiaMatrix = [
    0.367322, 0.860646, -0.227968,
    0.280085, 0.672501, 0.047413,
    -0.011820, 0.042940, 0.968881,
  ];

  static const List<double> _tritanopiaMatrix = [
    1.255528, -0.076749, -0.178779,
    -0.078411, 0.930809, 0.147602,
    0.004733, 0.691367, 0.303900,
  ];

  static Color simulateProtanopia(Color c) =>
      _applyLinearMatrix(c, _protanopiaMatrix);

  static Color simulateDeuteranopia(Color c) =>
      _applyLinearMatrix(c, _deuteranopiaMatrix);

  static Color simulateTritanopia(Color c) =>
      _applyLinearMatrix(c, _tritanopiaMatrix);

  /// Minimum perceptual OKLab `ΔE` between [a] and [b] across all three
  /// 100% color-vision-deficiency types (Protanopia, Deuteranopia, Tritanopia).
  static double minCvdDeltaE(Color a, Color b) {
    final p = oklabDeltaE(simulateProtanopia(a), simulateProtanopia(b));
    final d = oklabDeltaE(simulateDeuteranopia(a), simulateDeuteranopia(b));
    final t = oklabDeltaE(simulateTritanopia(a), simulateTritanopia(b));
    return math.min(p, math.min(d, t));
  }
}

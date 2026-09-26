import 'dart:math';
import 'dart:ui';

/// OKLab (Björn Ottosson, 2020) — a perceptual colour space where a straight
/// line between two colours looks like an even blend of just those two.
///
/// Used by `sl_jump` (2026-09-26): the first version blended along the HSV
/// hue circle, so orange→blue passed through yellow and green — the "third
/// colour" the owner saw in session 2def916a. A straight line in OKLab stays
/// between A and B, and its lightness moves linearly from L(A) to L(B), so
/// the blend never dips darker than the darker of the two.
class Oklab {
  const Oklab(this.l, this.a, this.b);
  final double l, a, b;

  static double _toLinear(double c) =>
      c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4).toDouble();

  static double _toSrgb(double c) {
    final v = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055;
    return v.clamp(0.0, 1.0);
  }

  static double _cbrt(double x) =>
      x < 0 ? -pow(-x, 1 / 3).toDouble() : pow(x, 1 / 3).toDouble();

  factory Oklab.fromColor(Color c) {
    final r = _toLinear(c.r), g = _toLinear(c.g), bl = _toLinear(c.b);
    final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl);
    final m = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl);
    final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl);
    return Oklab(
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    );
  }

  Color toColor({double alpha = 1.0}) {
    final l_ = l + 0.3963377774 * a + 0.2158037573 * b;
    final m_ = l - 0.1055613458 * a - 0.0638541728 * b;
    final s_ = l - 0.0894841775 * a - 1.2914855480 * b;
    final l3 = l_ * l_ * l_, m3 = m_ * m_ * m_, s3 = s_ * s_ * s_;
    return Color.from(
      alpha: alpha,
      red: _toSrgb(4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3),
      green: _toSrgb(-1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3),
      blue: _toSrgb(-0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3),
    );
  }

  /// Straight-line blend A→B at [t] (0 = A, 1 = B). Both ends are exact.
  static Color lerp(Color a, Color b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    final x = Oklab.fromColor(a), y = Oklab.fromColor(b);
    return Oklab(
      x.l + (y.l - x.l) * t,
      x.a + (y.a - x.a) * t,
      x.b + (y.b - x.b) * t,
    ).toColor(alpha: a.a + (b.a - a.a) * t);
  }
}

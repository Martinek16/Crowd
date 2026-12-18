import 'dart:math' as math;
import 'dart:ui' show Color;

/// OKLCH <-> sRGB conversion (Björn Ottosson's OKLab, D65, sRGB transfer).
///
/// Pure Dart, no Flutter widgets: the design system (Design System v1.0 §3)
/// defines every UI surface and text level as `oklch(L, C, H)` around one
/// theme hue, so [CrowdTokens] builds its palettes from here and the tests can
/// pin them against the spec's own hex table.
class Oklch {
  const Oklch(this.l, this.c, this.h);

  /// Perceptual lightness, 0..1.
  final double l;

  /// Chroma, 0..~0.37.
  final double c;

  /// Hue in degrees, 0..360.
  final double h;

  /// The sRGB colour, gamut-clipped per channel.
  Color toColor({double alpha = 1}) {
    final hr = h * math.pi / 180;
    final a = c * math.cos(hr);
    final b = c * math.sin(hr);
    final l_ = l + 0.3963377774 * a + 0.2158037573 * b;
    final m_ = l - 0.1055613458 * a - 0.0638541728 * b;
    final s_ = l - 0.0894841775 * a - 1.2914855480 * b;
    final ll = l_ * l_ * l_;
    final mm = m_ * m_ * m_;
    final ss = s_ * s_ * s_;
    final r = 4.0767416621 * ll - 3.3077115913 * mm + 0.2309699292 * ss;
    final g = -1.2684380046 * ll + 2.6097574011 * mm - 0.3413193965 * ss;
    final bl = -0.0041960863 * ll - 0.7034186147 * mm + 1.7076147010 * ss;
    return Color.fromARGB(
      (alpha.clamp(0.0, 1.0) * 255).round(),
      _encode(r),
      _encode(g),
      _encode(bl),
    );
  }

  /// The OKLCH coordinates of [color] (alpha ignored).
  static Oklch fromColor(Color color) {
    final r = _decode(color.r);
    final g = _decode(color.g);
    final b = _decode(color.b);
    final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    final m = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    final ll = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
    final aa = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    final bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
    final c = math.sqrt(aa * aa + bb * bb);
    var h = math.atan2(bb, aa) * 180 / math.pi;
    if (h < 0) h += 360;
    return Oklch(ll, c, h);
  }

  /// Shortest distance between two hues, in degrees (0..180).
  static double hueDistance(double a, double b) {
    final d = (a - b).abs() % 360;
    return d > 180 ? 360 - d : d;
  }

  static int _encode(double x) {
    final v = x.clamp(0.0, 1.0);
    final e = v <= 0.0031308 ? 12.92 * v : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
    return (e * 255).round().clamp(0, 255);
  }

  static double _decode(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

  static double _cbrt(double x) =>
      x < 0 ? -math.pow(-x, 1 / 3).toDouble() : math.pow(x, 1 / 3).toDouble();

  @override
  String toString() =>
      'oklch(${l.toStringAsFixed(3)}, ${c.toStringAsFixed(3)}, ${h.toStringAsFixed(1)})';
}

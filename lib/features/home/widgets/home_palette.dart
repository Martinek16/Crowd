import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../../common/crowd_tokens.dart';

/// Home's colours, derived from the palette picked in "Your show".
///
/// One rule for every pair, the user's custom one included: colour A, dark and
/// quiet, is the ground and the cards; colour B is the one loud accent (Start
/// and the wordmark's dot). Lightness is fixed in OKLCH, so only hue and chroma
/// come from the palette and the copy keeps its contrast whatever is picked
/// (`home_palette_test` holds every palette to 4.5:1).
class HomePalette {
  factory HomePalette.of(List<Color> pair) {
    final (_, ca, ha) = _toOklch(pair.first);
    final (lb, cb, hb) = _toOklch(pair.length > 1 ? pair[1] : pair.first);
    // A grey ground stays grey instead of picking up a random hue.
    final k = math.min(1.0, ca / 0.08);
    Color a(double l, double c) => _fromOklch(l, c * k, ha);
    return HomePalette._(
      bg: a(0.225, 0.022),
      surface: a(0.285, 0.028),
      raised: a(0.35, 0.036),
      near: a(0.77, 0.05),
      onNear: a(0.2, 0.03),
      start: _fromOklch((lb + 0.04).clamp(0.69, 0.89), math.min(cb, 0.16), hb),
      onStart: a(0.2, 0.03),
    );
  }

  const HomePalette._({
    required this.bg,
    required this.surface,
    required this.raised,
    required this.near,
    required this.onNear,
    required this.start,
    required this.onStart,
  });

  /// Screen ground.
  final Color bg;

  /// Secondary cards.
  final Color surface;

  /// The QR card, one step above [surface].
  final Color raised;

  /// The nearby card and its ink.
  final Color near;
  final Color onNear;

  /// The Start card and its ink.
  final Color start;
  final Color onStart;

  /// Ink on [bg], [surface] and [raised].
  static const Color ink = Color(0xFFF4F1EA);

  /// The app's tokens in this palette, so every page, sheet and dialog sits on
  /// the same ground as Home instead of the old warm charcoal.
  CrowdTokens tokens() {
    Color inkAt(double alpha) =>
        Color.alphaBlend(ink.withValues(alpha: alpha), bg);
    return CrowdTokens.dark.copyWith(
      bg: bg,
      heroBg: bg,
      surface: surface,
      optionCard: surface,
      nearbyIdle: surface,
      surface1Top: surface,
      surface1Bottom: surface,
      surface2Top: raised,
      surface2Bottom: raised,
      accentQr: raised,
      accentJoin: start,
      onAccentJoin: onStart,
      nearbyActiveTop: raised,
      nearbyActiveBottom: raised,
      text: ink,
      onHero: ink,
      onAccentQr: ink,
      textMuted: inkAt(0.68),
      textSubtle: inkAt(0.58),
      accentStart: start,
      accentStartTop: start,
      accentStartBottom: start,
      onAccentStart: onStart,
    );
  }
}

double _cbrt(double v) =>
    v < 0 ? -math.pow(-v, 1 / 3).toDouble() : math.pow(v, 1 / 3).toDouble();

(double l, double c, double h) _toOklch(Color color) {
  double lin(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  final r = lin(color.r), g = lin(color.g), b = lin(color.b);
  final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  final okA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
  final okB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
  return (
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    math.sqrt(okA * okA + okB * okB),
    math.atan2(okB, okA),
  );
}

Color _fromOklch(double lightness, double chroma, double hue) {
  double cube(double v) => v * v * v;
  // Out-of-gamut channels are clipped: the rule above stays well inside sRGB
  // for the app's palettes, and a clipped custom colour is still readable.
  double channel(double v) {
    final c = v.clamp(0.0, 1.0);
    return c <= 0.0031308
        ? c * 12.92
        : 1.055 * math.pow(c, 1 / 2.4).toDouble() - 0.055;
  }

  final a = chroma * math.cos(hue), b = chroma * math.sin(hue);
  final l = cube(lightness + 0.3963377774 * a + 0.2158037573 * b);
  final m = cube(lightness - 0.1055613458 * a - 0.0638541728 * b);
  final s = cube(lightness - 0.0894841775 * a - 1.2914855480 * b);
  return Color.from(
    alpha: 1,
    red: channel(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    green: channel(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    blue: channel(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
  );
}

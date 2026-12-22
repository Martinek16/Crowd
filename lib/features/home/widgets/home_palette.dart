import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../../common/crowd_color_math.dart';
import '../../../common/crowd_tokens.dart';

/// Home's colours, derived from the palette picked in "Your show".
///
/// One rule for every pair, the user's custom one included: colour A, dark and
/// quiet, is Home's ground and cards; colour B is the one accent (Start, the
/// wordmark's dot, and Go live on Your Show), normalized in OKLCH so bright
/// yellow/lime/green accents never look fluorescent in dark venues while Stage
/// Mode colours stay untouched.
///
/// Inner screens (`Settings`, `Audio`, `Feedback`, `About`, `Your Show`) use
/// pure neutral dark grounds via [tokens], keeping only the normalized palette
/// accent for `Go live` and active controls.
class HomePalette {
  factory HomePalette.of(List<Color> pair, {Color? accentOverride}) {
    final (_, ca, ha) = _toOklch(pair.first);
    final rawAccent =
        accentOverride ?? (pair.length > 1 ? pair[1] : pair.first);
    // A grey ground stays grey instead of picking up a random hue.
    final k = math.min(1.0, ca / 0.08);
    Color a(double l, double c) => _fromOklch(l, c * k, ha);
    final darkInk = a(0.14, 0.02);
    final (startColor, onStartColor) = _normalizeUiAccent(
      rawAccent,
      darkInk: darkInk,
    );
    // The second colour of the pair, normalized like the first: the QR card.
    final rawSecondary = accentOverride != null
        ? (pair.length > 1 ? pair[1] : pair.first)
        : pair.first;
    final (secondaryColor, onSecondaryColor) = _normalizeUiAccent(
      rawSecondary,
      darkInk: darkInk,
      deep: true,
    );
    return HomePalette._(
      // Only a whisper of the palette hue, and the same on Home as on the
      // inner pages (see [tokens]), so the app reads as one.
      bg: a(0.215, 0.016),
      surface: a(0.27, 0.019),
      raised: a(0.32, 0.022),
      near: a(0.32, 0.024),
      glow: a(0.255, 0.040),
      secondary: secondaryColor,
      onSecondary: onSecondaryColor,
      onNear: ink,
      start: startColor,
      onStart: onStartColor,
    );
  }

  const HomePalette._({
    required this.bg,
    required this.surface,
    required this.raised,
    required this.near,
    required this.glow,
    required this.secondary,
    required this.onSecondary,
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

  /// The pair's second colour (QR card) and its ink.
  final Color secondary;
  final Color onSecondary;

  /// The foot of Home's ground, under the cards. Home only.
  final Color glow;

  /// The nearby card and its ink.
  final Color near;
  final Color onNear;

  /// The Start card and its ink.
  final Color start;
  final Color onStart;

  /// Ink on [bg], [surface] and [raised].
  static const Color ink = Color(0xFFF4F1EA);

  /// The app's tokens for inner pages, sheets and dialogs: pure neutral dark
  /// grounds (no palette hue tint) paired with the normalized palette accent
  /// for `Go live` and subtle active controls.
  CrowdTokens tokens() {
    // Same whisper of hue as Home's ground, so the app reads as one.
    final neutralBg = Color.lerp(const Color(0xFF171717), bg, 0.8)!;
    final neutralSurface = Color.lerp(const Color(0xFF222222), surface, 0.8)!;
    final neutralRaised = Color.lerp(const Color(0xFF2C2C2C), raised, 0.8)!;
    Color inkAt(double alpha) =>
        Color.alphaBlend(ink.withValues(alpha: alpha), neutralBg);
    return CrowdTokens.dark.copyWith(
      bg: neutralBg,
      heroBg: neutralBg,
      surface: neutralSurface,
      optionCard: neutralSurface,
      nearbyIdle: neutralSurface,
      surface1Top: neutralSurface,
      surface1Bottom: neutralSurface,
      surface2Top: neutralRaised,
      surface2Bottom: neutralRaised,
      accentQr: secondary,
      accentJoin: start,
      onAccentJoin: onStart,
      nearbyActiveTop: neutralRaised,
      nearbyActiveBottom: neutralRaised,
      text: ink,
      onHero: ink,
      onAccentQr: onSecondary,
      textMuted: inkAt(0.68),
      textSubtle: inkAt(0.58),
      accentStart: start,
      accentStartTop: start,
      accentStartBottom: start,
      onAccentStart: onStart,
    );
  }
}

/// Normalizes a UI accent in OKLCH so neon yellow/lime/green accents feel
/// grounded and matte in dark venues while guaranteeing WCAG >= 4.5:1 on both
/// dark surfaces and [darkInk] text, plus APCA |Lc| >= 60 unless [deep].
(Color, Color) _normalizeUiAccent(
  Color raw, {
  required Color darkInk,
  bool deep = false,
}) {
  final (l0, c0, h) = _toOklch(raw);
  final hueDeg = ((h * 180.0 / math.pi) % 360.0 + 360.0) % 360.0;
  final isYellowGreen = hueDeg >= 65.0 && hueDeg <= 165.0;

  final keepDepth = deep && !isYellowGreen;
  final maxChroma = isYellowGreen ? 0.125 : (keepDepth ? 0.19 : 0.145);
  final c = math.min(c0, maxChroma);
  // Tame fluorescent yellow/lime/green lightness down to a calm matte band.
  // A [deep] colour (the pair's second one: QR card and switches) keeps its own
  // depth and is lifted only as far as WCAG needs; the higher floor turned
  // royal blue into the same ice blue as Crimson's.
  final floor = keepDepth ? 0.55 : 0.68;
  double l = l0.clamp(floor, isYellowGreen ? 0.71 : 0.74);

  Color candidate = _fromOklch(l, c, h);
  double wcag(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  const neutralSurface = Color(0xFF222222);
  for (var step = 0; step < 20; step++) {
    final readable = keepDepth
        ? wcag(darkInk, candidate) >= 4.5 &&
              wcag(neutralSurface, candidate) >= 4.5
        : CrowdColorMath.apcaContrast(darkInk, candidate).abs() >= 61.0 &&
              wcag(darkInk, candidate) >= 4.6 &&
              wcag(neutralSurface, candidate) >= 4.6;
    if (readable) {
      break;
    }
    l = (l + 0.015).clamp(floor, 0.80);
    candidate = _fromOklch(l, c, h);
  }
  return (candidate, darkInk);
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

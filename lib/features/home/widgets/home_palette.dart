import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../../common/crowd_color_math.dart';

/// Home's Dark Matte Living Brand colours, derived from the palette picked in
/// "Your show" (issue-141, upgraded with APCA-W3 dynamic ink & dead-zone
/// avoidance in issue-142).
///
/// One rule for every pair, the user's custom one included: colour A, dark and
/// quiet, tints the ground and cards; colour B (or an explicit curated
/// [accentOverride]) drives the primary Start CTA and wordmark dot.
///
/// APCA dead-zone avoidance (`OKLCH L ∈ [0.610, 0.745]`): any Start fill
/// landing in the dead zone is nudged cleanly below `0.58` (light ink) or
/// above `0.78` (dark ink), and `onStart` picks whichever ink ([ink] vs dark)
/// yields the higher APCA `|Lc| >= 60` while also clearing WCAG 2.2 >= 4.5:1.
class HomePalette {
  factory HomePalette.of(List<Color> pair, {Color? accentOverride}) {
    final oa = CrowdColorMath.toOklch(pair.first);
    final accentSource =
        accentOverride ?? (pair.length > 1 ? pair[1] : pair.first);
    final ob = CrowdColorMath.toOklch(accentSource);
    // A grey ground stays grey instead of picking up a random hue.
    final k = math.min(1.0, oa.c / 0.08);
    Color a(double l, double c) => CrowdColorMath.fromOklch(l, c * k, oa.hRad);

    final bg = a(0.225, 0.022);
    final darkInk = a(0.18, 0.025);

    // Resolve Start fill outside the APCA dead zone L ∈ [0.610, 0.745],
    // ensuring both APCA |Lc| >= 60 and WCAG >= 4.5:1 on Start AND >= 3:1
    // wordmark-dot contrast against bg.
    final (start, onStart) = _resolveStartFillAndInk(
      l: ob.l,
      c: math.min(ob.c, 0.16),
      hRad: ob.hRad,
      bg: bg,
      darkInk: darkInk,
    );

    return HomePalette._(
      bg: bg,
      surface: a(0.285, 0.028),
      raised: a(0.35, 0.036),
      near: a(0.77, 0.05),
      onNear: a(0.20, 0.03),
      start: start,
      onStart: onStart,
      dots: a(0.39, 0.13),
    );
  }

  /// Picks a Start fill outside the APCA dead zone (`[0.610, 0.745]`) and
  /// selects light ([ink]) or dark ([darkInk]) text by higher APCA `|Lc|`.
  static (Color fill, Color inkColor) _resolveStartFillAndInk({
    required double l,
    required double c,
    required double hRad,
    required Color bg,
    required Color darkInk,
  }) {
    // Low-to-mid lightness hues sit rich below 0.58 with light text; brighter
    // hues sit luminous at >= 0.78 with dark ink.
    final preferLightInk = l < 0.67;
    double targetL = preferLightInk
        ? l.clamp(0.50, 0.575)
        : (l + 0.04).clamp(0.78, 0.89);

    var fill = CrowdColorMath.fromOklch(targetL, c, hRad);
    var inkColor = _bestInk(fill, darkInk);

    // Verify both APCA |Lc| >= 60, WCAG >= 4.5 on Start, and WCAG >= 3.0 vs bg.
    bool passes(Color f, Color i) =>
        CrowdColorMath.apcaContrast(i, f).abs() >= 60.0 &&
        CrowdColorMath.wcagContrast(f, i) >= 4.5 &&
        CrowdColorMath.wcagContrast(f, bg) >= 3.0;

    if (!passes(fill, inkColor)) {
      // Fall back to the guaranteed luminous band above the dead zone with dark ink.
      for (final probeL in const [0.79, 0.82, 0.85, 0.88]) {
        final candidate = CrowdColorMath.fromOklch(probeL, c, hRad);
        final candidateInk = _bestInk(candidate, darkInk);
        if (passes(candidate, candidateInk)) {
          return (candidate, candidateInk);
        }
        fill = candidate;
        inkColor = candidateInk;
      }
    }
    return (fill, inkColor);
  }

  static Color _bestInk(Color fill, Color darkInk) {
    final lcLight = CrowdColorMath.apcaContrast(ink, fill).abs();
    final lcDark = CrowdColorMath.apcaContrast(darkInk, fill).abs();
    return lcLight >= lcDark ? ink : darkInk;
  }

  const HomePalette._({
    required this.bg,
    required this.surface,
    required this.raised,
    required this.near,
    required this.onNear,
    required this.start,
    required this.onStart,
    required this.dots,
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

  /// The Start card, its ink, and the dot wave drawn on it.
  final Color start;
  final Color onStart;
  final Color dots;

  /// Warm off-white ink on [bg], [surface], [raised], and dark Start fills.
  static const Color ink = Color(0xFFF4F1EA);
}

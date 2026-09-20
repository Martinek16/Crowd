import 'package:flutter/material.dart';

/// Centralized color and shape constants used across the app.
class AppColors {
  AppColors._();

  // ── Brand ─────────────────────────────────────────────────────────────────
  /// Primary brand color — teal #0F7C85. Single source of truth; use instead of
  /// hardcoding anywhere in the codebase.
  static const Color brand = Color(0xFF0F7C85);

  /// Aurora accent — warm amber, used sparingly in gradient animations only.
  static const Color amber = Color(0xFFFF9F1C);

  /// Alias for brand teal — primary CTAs and interactive accents.
  static const Color accent = brand;

  // ── Start button / hero gradient (ink → deep teal → brand → mist) ─────────
  /// Ink — darkest brand tone, used for hero title and key labels.
  static const Color brandDark  = Color(0xFF0A2A2E);
  static const Color brandDeep  = Color(0xFF0A5D66);
  static const Color brandMid   = Color(0xFF0F7C85);
  static const Color brandLight = Color(0xFFB5D9DC); // Mist

  // ── Subtle brand-tinted muted text (e.g. home subtitle) ───────────────────
  static const Color brandMuted = Color(0xFF5F8589);

  // ── Surface / Background ──────────────────────────────────────────────────
  static const Color surface    = Color(0xFFF2EDE3); // Cream/Canvas
  static const Color surfaceAlt = Color(0xFFFBF7EC); // Paper

  // ── Text hierarchy (4 levels) ─────────────────────────────────────────────
  static const Color textPrimary   = Color(0xFF0A2A2E); // Ink — headings, titles
  static const Color textBody      = Color(0xFF25282E); // body + section labels
  static const Color textSecondary = Color(0xFF5E6B73); // supporting text
  static const Color textHint      = Color(0xFF5F6B70); // placeholder, meta, chevrons

  /// Disabled controls only — never for meta text (fails WCAG AA by design,
  /// a disabled control is not meant to read as active content).
  static const Color textDisabled  = Color(0xFFA8ADAF);

  // ── Borders ───────────────────────────────────────────────────────────────
  /// Warm hairline — matches the cream surface. A neutral grey reads dirty on it.
  static const Color border       = Color(0xFFE4DED4);
  /// Stronger warm hairline for selected / focused states.
  static const Color borderStrong = Color(0xFFD5CCBE);
  static const Color borderLight  = Color(0xFFF0F0F0);

  // ── Elevation ─────────────────────────────────────────────────────────────
  /// Ink-tinted shadows. Pure black on the warm surface turns into grey haze.
  static const Color shadowKey     = Color(0x0F0A2A2E); // 6 % ink
  static const Color shadowAmbient = Color(0x0A0A2A2E); // 4 % ink

  // ── Semantic ──────────────────────────────────────────────────────────────
  static const Color warning = Color(0xFFF59E0B);
  static const Color error   = Color(0xFFC23B3B); // Brand Alert
  static const Color success = Color(0xFF1A8745); // Brand Signal/OK
  static const Color successDark = Color(0xFF136335);

  // ── Info (replaces raw Colors.blue.* usage) ───────────────────────────────
  static const Color info        = Color(0xFF0EA5E9);
  static const Color infoSurface = Color(0xFFE0F2FE);
  static const Color infoBorder  = Color(0xFFBAE6FD);
  static const Color infoText    = Color(0xFF075985);

  // ── Controls ──────────────────────────────────────────────────────────────
  /// Toggle/switch active state — aligned with brand.
  static const Color switchActive = brand;
}

/// Standardized border radii used across the app.
///
/// Small  (8)  — chips, badges, small tags
/// Medium (12) — input fields, cards, icon containers
/// Large  (16) — buttons, bottom sheets, large cards
class AppRadius {
  AppRadius._();

  static const double small  = 8.0;
  static const double medium = 12.0;
  static const double large  = 16.0;
  static const double pill   = 999.0;
}

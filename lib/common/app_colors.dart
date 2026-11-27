import 'package:flutter/material.dart';

/// Centralized legacy light-only color and shape constants.
///
/// Harmonized with [CrowdTokens] ("Warm Signal": warm sand, warm paper, charcoal
/// ink, terracotta, deep teal, warm amber). Temporary migration shim retained
/// until `CrowdApp` and `app_input_decoration.dart` move to ThemeData +
/// `CrowdTokens` in MS-02.
class AppColors {
  AppColors._();

  // ── Brand ─────────────────────────────────────────────────────────────────
  /// Primary brand color — tactile terracotta #C4472F (matches CrowdTokens.accentStart).
  static const Color brand = Color(0xFFC4472F);

  /// Warm amber — matches CrowdTokens.accentQr.
  static const Color amber = Color(0xFFC06F1E);

  /// Primary action / CTA accent.
  static const Color accent = Color(0xFFC4472F);

  // ── Dark backdrop / Surface tones ─────────
  /// Dark charcoal hero/card surface (matches CrowdTokens.dark.heroBg).
  static const Color brandDark = Color(0xFF1E2120);
  /// Warm charcoal canvas (matches CrowdTokens.dark.bg).
  static const Color brandDeep = Color(0xFF161513);
  /// Matte charcoal card (matches CrowdTokens.dark.optionCard).
  static const Color brandMid = Color(0xFF2B2824);
  /// Warm sand mist (matches CrowdTokens.light.bg).
  static const Color brandLight = Color(0xFFEFE9D3);

  // ── Subtle brand-tinted muted text ─────────────────────────────────────────
  static const Color brandMuted = Color(0xFF5F635E);

  // ── Surface / Background (Light palette) ───────────────────────────────────
  static const Color surface = Color(0xFFEFE9D3); // Warm Sand / Canvas
  static const Color surfaceAlt = Color(0xFFFBF7EC); // Warm Paper (matches CrowdTokens.light.surface)

  // ── Text hierarchy (4 levels) ─────────────────────────────────────────────
  static const Color textPrimary = Color(0xFF161B1A); // Deep Teal-Ink — headings, titles
  static const Color textBody = Color(0xFF25282E); // Body text
  static const Color textSecondary = Color(0xFF5F635E); // Supporting text (muted)
  static const Color textHint = Color(0xFF8A8477); // Placeholder, meta, chevrons

  /// Disabled controls only — never for meta text (fails WCAG AA by design,
  /// a disabled control is not meant to read as active content).
  static const Color textDisabled = Color(0xFFA8ADAF);

  // ── Borders ───────────────────────────────────────────────────────────────
  /// Warm hairline — matches CrowdTokens.light.optionCard.
  static const Color border = Color(0xFFE0D8BE);

  /// Stronger warm hairline for selected / focused states.
  static const Color borderStrong = Color(0xFFC7BEA3);
  static const Color borderLight = Color(0xFFE8E2D0);

  // ── Elevation ─────────────────────────────────────────────────────────────
  /// Warm charcoal-tinted shadows. Pure black on warm surface turns into grey haze.
  static const Color shadowKey = Color(0x0F161B1A); // 6 % ink
  static const Color shadowAmbient = Color(0x0A161B1A); // 4 % ink

  // ── Semantic ──────────────────────────────────────────────────────────────
  static const Color warning = Color(0xFFC88A24); // Matches CrowdTokens.light.statusWarn
  static const Color error = Color(0xFFB84239); // Matches CrowdTokens.light.statusError
  static const Color success = Color(0xFF2E8555); // Matches CrowdTokens.light.statusOk
  static const Color successDark = Color(0xFF236641);

  // ── Info (matches Warm Signal Deep Teal anchor) ────────────────────────────
  static const Color info = Color(0xFF0F7C85);
  static const Color infoSurface = Color(0xFFE2EDF3);
  static const Color infoBorder = Color(0xFFB5D4E3);
  static const Color infoText = Color(0xFF1A5069);

  // ── Controls ──────────────────────────────────────────────────────────────
  /// Toggle/switch active state — Deep Teal matching CrowdTokens.light.accentJoin.
  static const Color switchActive = Color(0xFF0F7C85);
}

/// Standardized border radii used across the app.
///
/// Small  (8)  — chips, badges, small tags
/// Medium (12) — input fields, cards, icon containers
/// Large  (16) — buttons, bottom sheets, large cards
class AppRadius {
  AppRadius._();

  static const double small = 8.0;
  static const double medium = 12.0;
  static const double large = 16.0;
  static const double pill = 999.0;
}

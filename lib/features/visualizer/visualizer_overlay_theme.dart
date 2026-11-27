import 'package:flutter/material.dart';
import '../../common/crowd_tokens.dart';

/// Shared visual language for every overlay, permission prompt, status banner,
/// and guest hold screen inside `VisualizerScreen` (always dark-mode Warm
/// Charcoal + Warm Sand ink regardless of home light/dark toggle).
abstract final class VisualizerOverlayTheme {
  static final Color canvas = CrowdTokens.dark.bg;
  static final Color backdrop = CrowdTokens.dark.bg.withValues(alpha: 0.88);
  static final Color cardFill = CrowdTokens.dark.surface;
  static final Color text = CrowdTokens.dark.onHero;
  static final Color textMuted =
      CrowdTokens.dark.onHero.withValues(alpha: 0.72);
  static final Color hairline =
      CrowdTokens.dark.onHero.withValues(alpha: 0.14);
  static final Color brandTeal = CrowdTokens.dark.brandTeal;
  static final Color statusOk = CrowdTokens.dark.statusOk;
  static final Color statusWarn = CrowdTokens.dark.statusWarn;
  static final Color statusError = CrowdTokens.dark.statusError;
  static const double cardRadius = CrowdTokens.r12;
}

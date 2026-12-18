import 'package:flutter/material.dart';
import '../../common/crowd_tokens.dart';

/// The show path's own fixed inks. The Home/Setup redesign (Design System
/// v1.0, issue-139) re-themes the app around the palette hue; what draws over
/// a running show keeps the colours it always had, so a status dot or warning
/// badge never changes meaning mid-show.
class ShowInk {
  const ShowInk._();

  static const ShowInk legacy = ShowInk._();

  Color get bg => const Color(0xFF161513);
  Color get heroBg => const Color(0xFF161513);
  Color get surface => const Color(0xFF211F1C);
  Color get onHero => const Color(0xFFEFE9D3);
  Color get brandTeal => const Color(0xFF2399A3);
  Color get accentQr => const Color(0xFFC06F1E);
  Color get statusOk => const Color(0xFF49B075);
  Color get statusWarn => const Color(0xFFE3B341);
  Color get statusError => const Color(0xFFE07A64);
}

/// Shared visual language for every overlay, permission prompt, status banner,
/// and guest hold screen inside `VisualizerScreen`: [ShowInk], whatever theme
/// Home is in.
abstract final class VisualizerOverlayTheme {
  static final Color canvas = ShowInk.legacy.bg;
  static final Color backdrop = ShowInk.legacy.bg.withValues(alpha: 0.88);
  static final Color cardFill = ShowInk.legacy.surface;
  static final Color text = ShowInk.legacy.onHero;
  static final Color textMuted = ShowInk.legacy.onHero.withValues(alpha: 0.72);
  static final Color hairline = ShowInk.legacy.onHero.withValues(alpha: 0.14);
  static final Color brandTeal = ShowInk.legacy.brandTeal;
  static final Color statusOk = ShowInk.legacy.statusOk;
  static final Color statusWarn = ShowInk.legacy.statusWarn;
  static final Color statusError = ShowInk.legacy.statusError;
  static const double cardRadius = CrowdTokens.r12;
}

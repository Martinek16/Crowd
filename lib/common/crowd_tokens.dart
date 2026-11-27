import 'package:flutter/material.dart';

/// Warm Signal design tokens across the app (Light & Dark).
///
/// Unified palette ("Warm Signal": Warm Sand / Warm Charcoal canvases, Deep
/// Teal brand anchor, Terracotta Start accent, Warm Amber QR accent, and a
/// single set of semantic status tokens shared across Home, Setup, and
/// Visualizer overlays).
///
/// Two palettes: [light] and [dark], swapped app-wide by `CrowdApp` from the
/// Settings switch. Spacing, radii, motion and the touch-target floor are
/// `static const` because they are identical in light and dark.

/// Unified responsive viewport size classes for Crowd.
enum CrowdSizeClass { compact, standard, expanded }

@immutable
class CrowdTokens extends ThemeExtension<CrowdTokens> {
  const CrowdTokens({
    required this.bg,
    required this.surface,
    required this.text,
    required this.textMuted,
    required this.heroBg,
    required this.onHero,
    required this.brandTeal,
    required this.accentStart,
    required this.onAccentStart,
    required this.accentJoin,
    required this.onAccentJoin,
    required this.accentQr,
    required this.onAccentQr,
    required this.nearbyIdle,
    required this.optionCard,
    required this.statusOk,
    required this.statusWarn,
    required this.statusError,
    required this.error,
  });

  // ── Colours ───────────────────────────────────────────────────────────────
  /// Screen background.
  final Color bg;

  /// Raised neutral fill (sheets, elevated cards).
  final Color surface;
  final Color text;
  final Color textMuted;

  /// Hero backdrop. Deep Teal-Ink in light, distinct raised charcoal in dark.
  final Color heroBg;

  /// The only colour allowed for text/icons drawn on [heroBg].
  final Color onHero;

  /// Warm Signal core brand anchor (Deep Teal: #0F7C85 light / #2399A3 dark).
  final Color brandTeal;

  final Color accentStart;
  final Color onAccentStart;
  final Color accentJoin;
  final Color onAccentJoin;
  final Color accentQr;

  /// The QR glyph. Cream, matching every foreground on coloured action cards.
  final Color onAccentQr;

  /// The nearby card while discovery has found nothing — muted deep teal so
  /// cream copy stays >= 5.5:1 while lifting visibly when a show arrives.
  final Color nearbyIdle;

  /// Fill shared by secondary tiles and cards.
  final Color optionCard;

  /// Legacy aliases delegating to [optionCard] (kept until MS-02 consolidation).
  Color get optionBeta => optionCard;
  Color get tileFollow => optionCard;
  Color get tileWebsite => optionCard;
  Color get tileAudio => optionCard;
  Color get tileFeedback => optionCard;
  Color get tileSettings => optionCard;

  /// Unified semantic status tokens (single source of truth across Setup,
  /// Home, and Visualizer).
  final Color statusOk;
  final Color statusWarn;
  final Color statusError;

  /// Destructive / error token (aligned with [statusError]).
  final Color error;

  /// Whether this palette puts light ink on a dark canvas.
  bool get isDark => bg.computeLuminance() < 0.5;

  /// Card fill on subpages: matches [optionCard] in both light and dark.
  Color get cardFill => optionCard;

  /// Matte card hairline border (warm ink tint light / cream tint dark).
  Color get hairline =>
      isDark ? text.withValues(alpha: 0.08) : text.withValues(alpha: 0.10);

  /// Light palette: Warm Sand canvas, Warm Paper sheets, Deep Teal-Ink,
  /// Terracotta Start, Deep Teal Nearby/Join, Warm Amber QR.
  static const CrowdTokens light = CrowdTokens(
    bg: Color(0xFFEFE9D3),
    surface: Color(0xFFFBF7EC),
    text: Color(0xFF161B1A),
    textMuted: Color(0xFF5F635E),
    heroBg: Color(0xFF161B1A),
    onHero: Color(0xFFEFE9D3),
    brandTeal: Color(0xFF0F7C85),
    accentStart: Color(0xFFC4472F),
    onAccentStart: Color(0xFFEFE9D3),
    accentJoin: Color(0xFF0F7C85),
    onAccentJoin: Color(0xFFEFE9D3),
    accentQr: Color(0xFFC06F1E),
    onAccentQr: Color(0xFFEFE9D3),
    nearbyIdle: Color(0xFF3B5F62),
    optionCard: Color(0xFFE0D8BE),
    statusOk: Color(0xFF2E8555),
    statusWarn: Color(0xFF9E680A),
    statusError: Color(0xFFB84239),
    error: Color(0xFFB84239),
  );

  /// Dark palette: Warm Charcoal canvas (#161513), Raised Charcoal sheets,
  /// lifted Deep Teal-Charcoal hero, high-contrast teal anchor (#2399A3).
  static const CrowdTokens dark = CrowdTokens(
    bg: Color(0xFF161513),
    surface: Color(0xFF211F1C),
    text: Color(0xFFEFE9D3),
    textMuted: Color(0xFFA39D91),
    heroBg: Color(0xFF1E2120),
    onHero: Color(0xFFEFE9D3),
    brandTeal: Color(0xFF2399A3),
    accentStart: Color(0xFFC4472F),
    onAccentStart: Color(0xFFEFE9D3),
    accentJoin: Color(0xFF0F7C85),
    onAccentJoin: Color(0xFFEFE9D3),
    accentQr: Color(0xFFC06F1E),
    onAccentQr: Color(0xFFEFE9D3),
    nearbyIdle: Color(0xFF3B5F62),
    optionCard: Color(0xFF2B2824),
    statusOk: Color(0xFF49B075),
    statusWarn: Color(0xFFE3B341),
    statusError: Color(0xFFE07A64),
    error: Color(0xFFE07A64),
  );

  // ── Spacing (8pt grid) ────────────────────────────────────────────────────
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;

  /// Responsive viewport breakpoints.
  static const double compactMaxWidth = 360;
  static const double expandedMinWidth = 600;
  static const double maxExpandedWidth = 840;
  static const double shortViewportHeight = 520;

  static CrowdSizeClass sizeClassForWidth(double width) => width < compactMaxWidth
      ? CrowdSizeClass.compact
      : width >= expandedMinWidth
      ? CrowdSizeClass.expanded
      : CrowdSizeClass.standard;

  static CrowdSizeClass sizeClassOf(BuildContext context) =>
      sizeClassForWidth(MediaQuery.sizeOf(context).width);

  /// Maximum column width for Home's 3-column square grid so unfolded
  /// foldables and tablets keep phone proportions instead of inflating tiles
  /// past the hero fold.
  static const double maxContentWidth = 440;

  /// Maximum column width for subpages, Setup, Join and overlays on wide
  /// screens (foldables, tablets, landscape).
  static const double maxPageWidth = 520;

  /// Maximum width for modal bottom sheets on foldables and tablets.
  static const double maxSheetWidth = 480;

  /// Distance from a card to the screen edge. Also the wordmark's and the hero
  /// headline's inset, so all three share one left edge.
  static const double gutter = s16;

  /// Distance between two cards — deliberately tighter than [gutter] so the grid
  /// reads as one block inset from the edges rather than as loose tiles.
  ///
  /// Home has exactly these two spacing values. The only other vertical number
  /// is the fold (see `homeMetrics`), which is whatever the screen has left and
  /// therefore cannot be a constant.
  static const double gap = s8;

  /// Optical clearance above Android's gesture pill or navigation icons.
  ///
  /// The pill starts one 4 pt step inside the reported system inset, so this
  /// leaves the same visible gap used between cards. The floor also gives a
  /// device without a reported inset one normal spacing step at the edge.
  static double gestureBottomReserve(double navBarInset) {
    final insetReserve = navBarInset - s4;
    return insetReserve > gap ? insetReserve : gap;
  }

  /// Height of the pinned wordmark row, on top of the status-bar inset.
  ///
  /// [s8] of breathing room over the wordmark's own line box and nothing under
  /// it: the sheet's [gutter] is what separates the row from the first card, so
  /// padding the band as well would make that one gap twice any other on Home.
  ///
  /// Doubles as the distance the sheet travels while the wordmark crosses from
  /// [CrowdTokens.onHero] to [CrowdTokens.text] — with the status-bar inset on
  /// top, that is still a long enough ramp for the colour not to snap.
  static const double wordmarkBand = s8 + 52;

  /// Scales [wordmarkBand] dynamically with the active [TextScaler] so the
  /// 50 pt wordmark never collides with the first scrolled card on Home.
  static double wordmarkBandFor(TextScaler scaler) => s8 + scaler.scale(52);

  // ── Radii ─────────────────────────────────────────────────────────────────
  // Tight on purpose (owner, 2026-09-29): crisp edges read sharper than soft
  // pills. Cards are r12, sheets r16, small fields and banners r8.
  static const double r8 = 8;
  static const double r12 = 12;
  static const double r16 = 16;

  // ── Motion ────────────────────────────────────────────────────────────────
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 300);

  /// A page leaving. Shorter than [medium], which is the page arriving: going
  /// back should feel like letting go, not like a second wait.
  static const Duration pageOut = Duration(milliseconds: 250);

  /// Elements entering the screen.
  static const Curve enter = Cubic(0.05, 0.7, 0.1, 1);

  /// Everything else — press states, cross-fades, and every page arriving.
  static const Curve standard = Cubic(0.2, 0, 0, 1);

  /// A page leaving: starts at once and speeds up, so Back never lingers on
  /// its first frames. A reversed [standard] did the opposite — a slow
  /// start and then a snap.
  static const Curve exit = Cubic(0.3, 0, 0.8, 0.15);

  /// Smallest tappable edge, in logical pixels.
  static const double minTarget = 48;

  /// Global system text scale cap (WCAG 1.4.4 2.0x resize standard), enforced
  /// once at the root in [CrowdApp].
  static const double maxTextScale = 2.0;

  // ── Type ──────────────────────────────────────────────────────────────────
  // Geist (400-700) across UI + `Crowd.` wordmark (w700); JetBrainsMono
  // (400-500) for Event Codes, live peer counters, and technical tags.
  static const String _family = 'Geist';
  static const String monoFamily = 'JetBrainsMono';

  /// Fixed-width style for 6-character event codes (`A0IG7J`).
  static const TextStyle monoCode = TextStyle(
    fontFamily: monoFamily,
    fontSize: 18,
    height: 22 / 18,
    fontWeight: FontWeight.w500,
    letterSpacing: 3.0,
  );

  /// Technical status pills and live peer counters (`11 px`).
  static const TextStyle monoTag = TextStyle(
    fontFamily: monoFamily,
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 1.1,
  );

  /// The app's primary title. Sized above the hero headline's optical weight on
  /// purpose: it is the only element that survives the collapse, so it has to
  /// hold the top of the screen on its own.
  static const TextStyle wordmark = TextStyle(
    fontFamily: _family,
    fontSize: 50,
    height: 52 / 50,
    fontWeight: FontWeight.w700,
    letterSpacing: -2.0,
  );

  /// A sub-page's own title. Well under [wordmark]: the pages are Home's
  /// children and must not out-shout the screen they came from, and at 28 the
  /// title still clears the 1.6 text scale on a 390 px screen without wrapping
  /// past two lines.
  static const TextStyle pageTitle = TextStyle(
    fontFamily: _family,
    fontSize: 28,
    height: 32 / 28,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.5,
  );

  /// A sub-page's group heading: uppercase, tracked out, muted. It labels the
  /// rows under it and is never the loudest thing in its block.
  static const TextStyle sectionHeader = TextStyle(
    fontFamily: _family,
    fontSize: 13,
    height: 16 / 13,
    fontWeight: FontWeight.w700,
    // A small cap needs the tracking a 17 pt heading did not: at 13 the
    // uppercase letters close up without it.
    letterSpacing: 0.8,
  );

  /// Running copy on a sub-page — paragraphs, row labels, field text. One size
  /// for all of it: these pages are documents, not dashboards.
  static const TextStyle body = TextStyle(
    fontFamily: _family,
    fontSize: 15,
    height: 22 / 15,
    fontWeight: FontWeight.w500,
  );

  /// The hero headline. Under [wordmark]'s weight and close to its size: at
  /// 52 it outsized the brand and the two read as rival titles (2026-10-02).
  static const TextStyle display = TextStyle(
    fontFamily: _family,
    fontSize: 44,
    height: 46 / 44,
    fontWeight: FontWeight.w600,
    letterSpacing: -2.1,
  );

  static const TextStyle tileTitle = TextStyle(
    fontFamily: _family,
    fontSize: 24,
    height: 28 / 24,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.5,
  );

  static const TextStyle tileLabel = TextStyle(
    fontFamily: _family,
    fontSize: 17,
    height: 22 / 17,
    fontWeight: FontWeight.w600,
  );

  /// The label on a secondary card. One step under [tileLabel]: the card is a
  /// third of the screen wide and the label is a whole word, which at 17 ran
  /// out of room in several locales.
  static const TextStyle optionLabel = TextStyle(
    fontFamily: _family,
    fontSize: 15,
    height: 20 / 15,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle tileMeta = TextStyle(
    fontFamily: _family,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w500,
  );

  /// The build stamp at the bottom of the sheet. Below [tileMeta] on purpose:
  /// it is a diagnostic, and nothing on Home should compete with it less.
  static const TextStyle footnote = TextStyle(
    fontFamily: _family,
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w500,
  );

  /// The tokens for the enclosing theme.
  ///
  /// Falls back to [light] so a widget test can pump a bare `MaterialApp`
  /// without registering the extension.
  static CrowdTokens of(BuildContext context) =>
      Theme.of(context).extension<CrowdTokens>() ?? light;

  @override
  CrowdTokens copyWith({
    Color? bg,
    Color? surface,
    Color? text,
    Color? textMuted,
    Color? heroBg,
    Color? onHero,
    Color? brandTeal,
    Color? accentStart,
    Color? onAccentStart,
    Color? accentJoin,
    Color? onAccentJoin,
    Color? accentQr,
    Color? onAccentQr,
    Color? nearbyIdle,
    Color? optionCard,
    Color? statusOk,
    Color? statusWarn,
    Color? statusError,
    Color? error,
  }) {
    final resolvedError = error ?? statusError ?? this.error;
    return CrowdTokens(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      heroBg: heroBg ?? this.heroBg,
      onHero: onHero ?? this.onHero,
      brandTeal: brandTeal ?? this.brandTeal,
      accentStart: accentStart ?? this.accentStart,
      onAccentStart: onAccentStart ?? this.onAccentStart,
      accentJoin: accentJoin ?? this.accentJoin,
      onAccentJoin: onAccentJoin ?? this.onAccentJoin,
      accentQr: accentQr ?? this.accentQr,
      onAccentQr: onAccentQr ?? this.onAccentQr,
      nearbyIdle: nearbyIdle ?? this.nearbyIdle,
      optionCard: optionCard ?? this.optionCard,
      statusOk: statusOk ?? this.statusOk,
      statusWarn: statusWarn ?? this.statusWarn,
      statusError: statusError ?? error ?? this.statusError,
      error: resolvedError,
    );
  }

  @override
  CrowdTokens lerp(ThemeExtension<CrowdTokens>? other, double t) {
    if (other is! CrowdTokens) return this;
    return CrowdTokens(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      text: Color.lerp(text, other.text, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      heroBg: Color.lerp(heroBg, other.heroBg, t)!,
      onHero: Color.lerp(onHero, other.onHero, t)!,
      brandTeal: Color.lerp(brandTeal, other.brandTeal, t)!,
      accentStart: Color.lerp(accentStart, other.accentStart, t)!,
      onAccentStart: Color.lerp(onAccentStart, other.onAccentStart, t)!,
      accentJoin: Color.lerp(accentJoin, other.accentJoin, t)!,
      onAccentJoin: Color.lerp(onAccentJoin, other.onAccentJoin, t)!,
      accentQr: Color.lerp(accentQr, other.accentQr, t)!,
      onAccentQr: Color.lerp(onAccentQr, other.onAccentQr, t)!,
      nearbyIdle: Color.lerp(nearbyIdle, other.nearbyIdle, t)!,
      optionCard: Color.lerp(optionCard, other.optionCard, t)!,
      statusOk: Color.lerp(statusOk, other.statusOk, t)!,
      statusWarn: Color.lerp(statusWarn, other.statusWarn, t)!,
      statusError: Color.lerp(statusError, other.statusError, t)!,
      error: Color.lerp(error, other.error, t)!,
    );
  }
}

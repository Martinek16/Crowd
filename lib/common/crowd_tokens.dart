import 'package:flutter/material.dart';

/// Dark Matte-Glass design tokens across the app (Dark-only).
///
/// Unified Warm Espresso / Charcoal palette (`Surface 0` #161513, `Surface 1`
/// matte gradient, `Surface 2` lifted matte gradient, tonal `NearbyActive`
/// infusion, matte Terracotta `UI Accent` #C4472F, and warm off-white `Text 1`
/// #EFE9D3 — never pure #000000 or #FFFFFF).
///
/// Spacing, radii, motion and the touch-target floor are `static const`.

/// Unified responsive viewport size classes for Crowd.
enum CrowdSizeClass { compact, standard, expanded }

@immutable
class CrowdTokens extends ThemeExtension<CrowdTokens> {
  const CrowdTokens({
    required this.bg,
    required this.surface,
    required this.text,
    required this.textMuted,
    this.textSubtle = const Color(0xFF777067),
    this.surface1Top = const Color(0xFF262320),
    this.surface1Bottom = const Color(0xFF1D1B18),
    this.surface2Top = const Color(0xFF372D2B),
    this.surface2Bottom = const Color(0xFF302725),
    this.nearbyActiveTop = const Color(0xFF3A201A),
    this.nearbyActiveBottom = const Color(0xFF2F1B17),
    this.accentStartTop = const Color(0xFFCE4F36),
    this.accentStartBottom = const Color(0xFFB94029),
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

  /// Tertiary quiet ink (`Text 3`) for idle context captions (e.g. `Nearby`).
  final Color textSubtle;

  /// OKLCH-calibrated directional matte gradient (`L+0.017 → L-0.007`) for
  /// `Surface 1` tiles (`Nearby` idle, `1×1` tool tiles).
  final Color surface1Top;
  final Color surface1Bottom;

  /// Lifted matte gradient (`Surface 2`) for the `QR` scanner tile.
  final Color surface2Top;
  final Color surface2Bottom;

  /// Tonal Espresso/Terracotta infusion gradient for active `Nearby` shows.
  final Color nearbyActiveTop;
  final Color nearbyActiveBottom;

  /// Directional matte gradient for the primary `Start the show` CTA.
  final Color accentStartTop;
  final Color accentStartBottom;

  /// High-contrast dark ink for bright colour swatches and scannable QR codes.
  static const Color darkInk = Color(0xFF161B1A);

  /// Warm off-white paper surface reserved strictly for scannable invite QR
  /// codes so optical camera scanners read cleanly in dark venues.
  static const Color qrPaper = Color(0xFFFBF7EC);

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

  /// Dark Matte-Glass palette: Warm Charcoal canvas (`#161513`), Espresso
  /// matte directional gradients (`Surface 1`, `Surface 2`, `NearbyActive`),
  /// matte Terracotta `UI Accent` (`#C4472F`), and Warm Sand ink (`#EFE9D3`).
  static const CrowdTokens dark = CrowdTokens(
    bg: Color(0xFF161513),
    surface: Color(0xFF211F1C),
    text: Color(0xFFEFE9D3),
    textMuted: Color(0xFFA8A095),
    textSubtle: Color(0xFF777067),
    surface1Top: Color(0xFF262320),
    surface1Bottom: Color(0xFF1D1B18),
    surface2Top: Color(0xFF372D2B),
    surface2Bottom: Color(0xFF302725),
    nearbyActiveTop: Color(0xFF3A201A),
    nearbyActiveBottom: Color(0xFF2F1B17),
    accentStartTop: Color(0xFFCE4F36),
    accentStartBottom: Color(0xFFB94029),
    heroBg: Color(0xFF161513),
    onHero: Color(0xFFEFE9D3),
    brandTeal: Color(0xFF2399A3),
    accentStart: Color(0xFFC4472F),
    onAccentStart: Color(0xFFEFE9D3),
    accentJoin: Color(0xFF3A201A),
    onAccentJoin: Color(0xFFEFE9D3),
    accentQr: Color(0xFF372D2B),
    onAccentQr: Color(0xFFEFE9D3),
    nearbyIdle: Color(0xFF211F1C),
    optionCard: Color(0xFF24211E),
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

  static CrowdSizeClass sizeClassForWidth(double width) =>
      width < compactMaxWidth
      ? CrowdSizeClass.compact
      : width >= expandedMinWidth
      ? CrowdSizeClass.expanded
      : CrowdSizeClass.standard;

  static CrowdSizeClass sizeClassOf(BuildContext context) =>
      sizeClassForWidth(MediaQuery.sizeOf(context).width);

  /// Maximum column width for Home's 3-column square grid so unfolded
  /// foldables and tablets keep phone proportions instead of inflating tiles
  /// past the hero fold.
  static const double maxContentWidth = 430;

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

  /// Smart bottom clearance derived strictly from `MediaQuery.viewPaddingOf(context).bottom`
  /// so Home never collides with Android's 3-button nav bar, gesture pill, or
  /// iPhone's Home indicator:
  /// - `0` (iPhone SE / Android hidden nav): `16`
  /// - `1..36` (Android gesture 24–28 dp, iPhone Face ID 34 pt): `24` (or `navBarInset` when 25..29)
  /// - `> 36` (Android 3-button nav, typically 48 dp): `navBarInset + 12` (`60 dp`)
  static double smartBottomPadding(double navBarInset) {
    if (navBarInset <= 0) return s16;
    if (navBarInset <= 36) {
      return navBarInset >= 30 ? s24 : (navBarInset < s24 ? s24 : navBarInset);
    }
    return navBarInset + s12;
  }

  /// Legacy optical clearance helper used on subpages.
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
  static const double r8 = 8;
  static const double r12 = 12;
  static const double r16 = 16;
  static const double r20 = 20;
  static const double r22 = 22;
  static const double r26 = 26;

  // ── Motion ────────────────────────────────────────────────────────────────
  static const Duration press = Duration(milliseconds: 90);
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 300);
  static const Duration nearbyTransition = Duration(milliseconds: 350);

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
    fontSize: 22,
    height: 28 / 22,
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

  /// The paragraph under a page or sheet title, in the muted ink: one step
  /// under [body], so a title, its explanation and the rows below it read as
  /// three sizes rather than one (owner, 2026-12-20).
  static const TextStyle intro = TextStyle(
    fontFamily: _family,
    fontSize: 13.5,
    height: 19 / 13.5,
    fontWeight: FontWeight.w500,
  );

  /// The smallest step: a note under a paragraph (privacy, fine print).
  static const TextStyle note = TextStyle(
    fontFamily: _family,
    fontSize: 12,
    height: 16 / 12,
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
  /// Falls back to [dark] so a widget test can pump a bare `MaterialApp`
  /// without registering the extension.
  static CrowdTokens of(BuildContext context) =>
      Theme.of(context).extension<CrowdTokens>() ?? dark;

  @override
  CrowdTokens copyWith({
    Color? bg,
    Color? surface,
    Color? text,
    Color? textMuted,
    Color? textSubtle,
    Color? surface1Top,
    Color? surface1Bottom,
    Color? surface2Top,
    Color? surface2Bottom,
    Color? nearbyActiveTop,
    Color? nearbyActiveBottom,
    Color? accentStartTop,
    Color? accentStartBottom,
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
      textSubtle: textSubtle ?? this.textSubtle,
      surface1Top: surface1Top ?? this.surface1Top,
      surface1Bottom: surface1Bottom ?? this.surface1Bottom,
      surface2Top: surface2Top ?? this.surface2Top,
      surface2Bottom: surface2Bottom ?? this.surface2Bottom,
      nearbyActiveTop: nearbyActiveTop ?? this.nearbyActiveTop,
      nearbyActiveBottom: nearbyActiveBottom ?? this.nearbyActiveBottom,
      accentStartTop: accentStartTop ?? this.accentStartTop,
      accentStartBottom: accentStartBottom ?? this.accentStartBottom,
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
      textSubtle: Color.lerp(textSubtle, other.textSubtle, t)!,
      surface1Top: Color.lerp(surface1Top, other.surface1Top, t)!,
      surface1Bottom: Color.lerp(surface1Bottom, other.surface1Bottom, t)!,
      surface2Top: Color.lerp(surface2Top, other.surface2Top, t)!,
      surface2Bottom: Color.lerp(surface2Bottom, other.surface2Bottom, t)!,
      nearbyActiveTop: Color.lerp(nearbyActiveTop, other.nearbyActiveTop, t)!,
      nearbyActiveBottom: Color.lerp(
        nearbyActiveBottom,
        other.nearbyActiveBottom,
        t,
      )!,
      accentStartTop: Color.lerp(accentStartTop, other.accentStartTop, t)!,
      accentStartBottom: Color.lerp(
        accentStartBottom,
        other.accentStartBottom,
        t,
      )!,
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

import 'package:flutter/material.dart';

import 'oklch.dart';

/// Crowd design tokens — "Dark Matte" system of Design System v1.0 (§3).
///
/// Dark-only (spec §1: 90 % of use is in dark rooms). One tonal theme per hue:
/// every surface and text level is `oklch(L, C, H)` around the theme hue, so a
/// theme is a hue plus its four accents. [forPalette] picks the theme whose hue
/// is nearest the show palette's lit colour ("Living Brand"): the UI takes on
/// the colour the phones will glow in.
///
/// Spacing, radii, motion, type and the touch-target floor are `static const`
/// because they are the same in every theme.

/// Unified responsive viewport size classes for Crowd.
enum CrowdSizeClass { compact, standard, expanded }

@immutable
class CrowdTokens extends ThemeExtension<CrowdTokens> {
  const CrowdTokens({
    required this.hue,
    required this.surface0,
    required this.surface1,
    required this.surface2,
    required this.surface1Top,
    required this.surface1Bottom,
    required this.surface2Top,
    required this.surface2Bottom,
    required this.nearbyActiveTop,
    required this.nearbyActiveBottom,
    required this.text1,
    required this.text2,
    required this.text3,
    required this.stageAccent,
    required this.uiAccent,
    required this.pressedAccent,
    required this.onAccent,
    this.statusOk = const Color(0xFF49B075),
    this.statusWarn = const Color(0xFFE3B341),
    this.statusError = const Color(0xFFE07A64),
  });

  /// Builds a theme from its hue with the spec's OKLCH formula (§3).
  ///
  /// The five presets below are this formula's output written out as `const`
  /// literals (test/common/crowd_tokens_test.dart pins the two together);
  /// accents are curated per theme, so they are passed in.
  factory CrowdTokens.generate({
    required double hue,
    required Color stageAccent,
    required Color uiAccent,
    required Color pressedAccent,
    required Color nearbyActiveTop,
    required Color nearbyActiveBottom,
  }) {
    Color ok(double l, double c) => Oklch(l, c, hue).toColor();
    return CrowdTokens(
      hue: hue,
      surface0: ok(0.175, 0.009),
      surface1: ok(0.235, 0.012),
      surface2: ok(0.290, 0.014),
      surface1Top: ok(0.235 + 0.017, 0.012),
      surface1Bottom: ok(0.235 - 0.007, 0.012),
      surface2Top: ok(0.290 + 0.017, 0.014),
      surface2Bottom: ok(0.290 - 0.007, 0.014),
      nearbyActiveTop: nearbyActiveTop,
      nearbyActiveBottom: nearbyActiveBottom,
      text1: ok(0.925, 0.007),
      text2: ok(0.770, 0.011),
      text3: ok(0.580, 0.010),
      stageAccent: stageAccent,
      uiAccent: uiAccent,
      pressedAccent: pressedAccent,
      onAccent: onAccentFor(
        uiAccent,
        dark: ok(0.175, 0.009),
        light: ok(0.925, 0.007),
      ),
    );
  }

  /// APCA polarity rule (§3): OKLCH L >= 0.665 takes dark text.
  static Color onAccentFor(
    Color accent, {
    required Color dark,
    required Color light,
  }) => Oklch.fromColor(accent).l >= 0.665 ? dark : light;

  // ── Colours ───────────────────────────────────────────────────────────────
  /// Theme hue in OKLCH degrees.
  final double hue;

  /// Canvas (S0) — above the OLED black-smear threshold, never #000.
  final Color surface0;

  /// Tiles (S1).
  final Color surface1;

  /// QR tile and pressed state (S2).
  final Color surface2;

  /// S1/S2 directional gradient ends (L +0.017 top, L -0.007 bottom): soft
  /// light from above instead of borders or shadows.
  final Color surface1Top;
  final Color surface1Bottom;
  final Color surface2Top;
  final Color surface2Bottom;

  /// The Nearby tile once a show is found.
  final Color nearbyActiveTop;
  final Color nearbyActiveBottom;

  /// Primary, secondary and tertiary (overline / inactive) text.
  final Color text1;
  final Color text2;
  final Color text3;

  /// The full-strength accent the stage uses; [uiAccent] is its calmer twin
  /// (chroma -13.5..14.6 %) for buttons, [pressedAccent] its pressed state.
  final Color stageAccent;
  final Color uiAccent;
  final Color pressedAccent;

  /// Text/icons on [uiAccent], by the APCA polarity rule.
  final Color onAccent;

  /// Semantic status tokens (Setup, Home, Visualizer).
  final Color statusOk;
  final Color statusWarn;
  final Color statusError;

  LinearGradient get surface1Gradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [surface1Top, surface1Bottom],
  );

  LinearGradient get surface2Gradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [surface2Top, surface2Bottom],
  );

  LinearGradient get nearbyActiveGradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [nearbyActiveTop, nearbyActiveBottom],
  );

  /// Divider: Text 1 at 8 % over S0 (§3).
  Color get divider => text1.withValues(alpha: 0.08);

  // ── Role names used across the app (mapped onto the v1.0 levels) ─────────
  Color get bg => surface0;
  Color get surface => surface1;
  Color get text => text1;
  Color get textMuted => text2;
  Color get heroBg => surface0;
  Color get onHero => text1;
  Color get brandTeal => uiAccent;
  Color get accentStart => uiAccent;
  Color get onAccentStart => onAccent;
  Color get accentJoin => uiAccent;
  Color get onAccentJoin => onAccent;
  Color get accentQr => surface2;
  Color get onAccentQr => text1;
  Color get nearbyIdle => surface1;
  Color get optionCard => surface1;
  Color get optionBeta => surface1;
  Color get tileFollow => surface1;
  Color get tileWebsite => surface1;
  Color get tileAudio => surface1;
  Color get tileFeedback => surface1;
  Color get tileSettings => surface1;
  Color get cardFill => surface1;
  Color get error => statusError;

  /// Always true: the app is dark-only.
  bool get isDark => true;

  /// Card borders are banned (§0: no 1 px light outlines). Kept as a
  /// transparent role so existing call sites draw nothing.
  Color get hairline => const Color(0x00000000);

  // ── Fixed inks for printed / scanned surfaces ─────────────────────────────
  /// A QR code must stay dark on light to scan, whatever the theme.
  static const Color paper = Color(0xFFEFE9D3);
  static const Color paperRaised = Color(0xFFFBF7EC);
  static const Color paperInk = Color(0xFF161B1A);

  // ── The five tonal themes (§3 table) ──────────────────────────────────────
  static const CrowdTokens terracotta = CrowdTokens(
    hue: 34,
    surface0: Color(0xFF140F0E),
    surface1: Color(0xFF231C1A),
    surface2: Color(0xFF322927),
    surface1Top: Color(0xFF28201E),
    surface1Bottom: Color(0xFF221B19),
    surface2Top: Color(0xFF372D2B),
    surface2Bottom: Color(0xFF302725),
    nearbyActiveTop: Color(0xFF3A201A),
    nearbyActiveBottom: Color(0xFF2F1B17),
    text1: Color(0xFFEBE5E3),
    text2: Color(0xFFBBB2B0),
    text3: Color(0xFF807876),
    stageAccent: Color(0xFFE4583A),
    uiAccent: Color(0xFFC34E35),
    pressedAccent: Color(0xFFB2452D),
    onAccent: Color(0xFFEBE5E3),
  );

  static const CrowdTokens indigo = CrowdTokens(
    hue: 266,
    surface0: Color(0xFF0F1015),
    surface1: Color(0xFF1B1E24),
    surface2: Color(0xFF282B33),
    surface1Top: Color(0xFF1F2229),
    surface1Bottom: Color(0xFF1A1C22),
    surface2Top: Color(0xFF2C3038),
    surface2Bottom: Color(0xFF262930),
    nearbyActiveTop: Color(0xFF1F283D),
    nearbyActiveBottom: Color(0xFF1A2131),
    text1: Color(0xFFE4E6EB),
    text2: Color(0xFFB1B4BB),
    text3: Color(0xFF777A80),
    stageAccent: Color(0xFF4F7AEF),
    uiAccent: Color(0xFF496ECF),
    pressedAccent: Color(0xFF4062BD),
    onAccent: Color(0xFFE4E6EB),
  );

  static const CrowdTokens sage = CrowdTokens(
    hue: 152,
    surface0: Color(0xFF0E120F),
    surface1: Color(0xFF1A201B),
    surface2: Color(0xFF262D28),
    surface1Top: Color(0xFF1E241F),
    surface1Bottom: Color(0xFF181E1A),
    surface2Top: Color(0xFF2A322C),
    surface2Bottom: Color(0xFF242B26),
    nearbyActiveTop: Color(0xFF172E1E),
    nearbyActiveBottom: Color(0xFF15261A),
    text1: Color(0xFFE3E8E4),
    text2: Color(0xFFAFB6B1),
    text3: Color(0xFF767C77),
    stageAccent: Color(0xFF4A9D65),
    uiAccent: Color(0xFF408556),
    pressedAccent: Color(0xFF38794C),
    onAccent: Color(0xFFE3E8E4),
  );

  static const CrowdTokens amber = CrowdTokens(
    hue: 74,
    surface0: Color(0xFF13100C),
    surface1: Color(0xFF221D18),
    surface2: Color(0xFF302A24),
    surface1Top: Color(0xFF26211B),
    surface1Bottom: Color(0xFF201C16),
    surface2Top: Color(0xFF342F28),
    surface2Bottom: Color(0xFF2E2822),
    nearbyActiveTop: Color(0xFF35250F),
    nearbyActiveBottom: Color(0xFF2A1F0F),
    text1: Color(0xFFE9E6E1),
    text2: Color(0xFFB8B3AD),
    text3: Color(0xFF7E7A74),
    stageAccent: Color(0xFFFAAE32),
    uiAccent: Color(0xFFE4A342),
    pressedAccent: Color(0xFFD4973C),
    onAccent: Color(0xFF13100C),
  );

  static const CrowdTokens carmine = CrowdTokens(
    hue: 14,
    surface0: Color(0xFF140F0F),
    surface1: Color(0xFF231C1C),
    surface2: Color(0xFF322929),
    surface1Top: Color(0xFF282020),
    surface1Bottom: Color(0xFF221A1B),
    surface2Top: Color(0xFF372D2D),
    surface2Bottom: Color(0xFF302727),
    nearbyActiveTop: Color(0xFF3A1F22),
    nearbyActiveBottom: Color(0xFF2F1B1C),
    text1: Color(0xFFEBE4E5),
    text2: Color(0xFFBBB1B2),
    text3: Color(0xFF807878),
    stageAccent: Color(0xFFDB4561),
    uiAccent: Color(0xFFBF4358),
    pressedAccent: Color(0xFFAE3A4E),
    onAccent: Color(0xFFEBE4E5),
  );

  /// Every preset theme, default first.
  static const List<CrowdTokens> themes = [
    terracotta,
    indigo,
    sage,
    amber,
    carmine,
  ];

  /// The default theme (no palette chosen, tests, overlays).
  static const CrowdTokens dark = terracotta;

  /// Below this chroma a colour has no hue worth following (Mono's cream):
  /// such a palette keeps the default theme.
  static const double _minFollowChroma = 0.04;

  /// The theme whose hue is nearest [lit] — the palette colour that stands out
  /// most on the canvas (see `heroLitColor`). Grey-ish colours fall back to
  /// [dark].
  static CrowdTokens forColor(Color lit) {
    final o = Oklch.fromColor(lit);
    if (o.c < _minFollowChroma) return dark;
    var best = dark;
    var bestD = double.infinity;
    for (final t in themes) {
      final d = Oklch.hueDistance(o.h, t.hue);
      if (d < bestD) {
        bestD = d;
        best = t;
      }
    }
    return best;
  }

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

  /// Bottom clearance above the home indicator / navigation bar. Same as
  /// [smartBottomPadding]; callers pass the stable `viewPadding.bottom`.
  static double gestureBottomReserve(
    double navBarInset, {
    bool isIOS = false,
  }) => smartBottomPadding(navBarInset, isIOS: isIOS);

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

  /// Squircle radii (Design System v1.0 §3, drawn with
  /// [RoundedSuperellipseBorder]): large outer tiles, 1×1 tiles, effect cards,
  /// and the subpage back-button plate.
  static const double rTileLarge = 26;
  static const double rTile = 22;
  static const double rEffect = 20;
  static const double rControl = 12;

  /// A continuous-curve (squircle) shape with radius [r].
  static RoundedSuperellipseBorder squircle(double r) =>
      RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r));

  // ── Safe-area bottom padding (§2.2) ───────────────────────────────────────
  /// Bottom padding for Home's grid from the STABLE system inset
  /// (`MediaQuery.viewPaddingOf(context).bottom`, which does not move when the
  /// keyboard opens — unlike `viewInsets`).
  ///
  /// | platform | inset        | device                        | padding       |
  /// |----------|--------------|-------------------------------|---------------|
  /// | any      | 0            | iOS home button, hidden bar   | 16            |
  /// | iOS      | > 0          | Face ID home indicator (34)   | max(22, b-10) |
  /// | Android  | 0 < b < 36   | gesture navigation            | max(22, b+4)  |
  /// | Android  | b >= 36      | 3-button navigation (~48)     | b + 12        |
  ///
  /// Split by platform, not by inset alone: the spec's two rows overlap at
  /// 30–36 (a 32 dp Android gesture bar is not a Face ID phone), and an
  /// inset-only rule would drop the padding by 11 px as the inset grows.
  static double smartBottomPadding(
    double viewPaddingBottom, {
    bool isIOS = false,
  }) {
    final b = viewPaddingBottom;
    if (b <= 0) return 16;
    if (isIOS) return b - 10 > 22 ? b - 10 : 22;
    if (b < 36) return b + 4 > 22 ? b + 4 : 22;
    return b + 12;
  }

  /// [smartBottomPadding] for the current screen.
  static double smartBottomPaddingOf(BuildContext context) =>
      smartBottomPadding(
        MediaQuery.viewPaddingOf(context).bottom,
        isIOS: Theme.of(context).platform == TargetPlatform.iOS,
      );

  // ── Motion ────────────────────────────────────────────────────────────────
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 300);

  /// Effect / palette / switch change: the whole Living Brand colour system
  /// cross-fades (§6).
  static const Duration themeChange = Duration(milliseconds: 350);
  static const Curve themeChangeCurve = Curves.easeInOutCubic;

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
  // The one place the UI typeface is named. Geist today; Design System v1.0
  // names Switzer — to try it, bundle the TTF under that family in
  // pubspec.yaml and change this line. JetBrainsMono stays for event codes.
  static const String fontFamily = 'Geist';
  static const String _family = fontFamily;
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

  // ── Design System v1.0 type scale (§4) ────────────────────────────────────
  // Applied screen by screen as Home (F2), Your Show (F3) and the subpages
  // (F4) are rebuilt; the older roles above stay until then.
  static const TextStyle specWordmark = TextStyle(
    fontFamily: _family,
    fontSize: 40,
    height: 1.0,
    fontWeight: FontWeight.w700,
    letterSpacing: 40 * -0.035,
  );
  static const TextStyle specScreenTitle = TextStyle(
    fontFamily: _family,
    fontSize: 28,
    height: 1.15,
    fontWeight: FontWeight.w600,
    letterSpacing: 28 * -0.025,
  );
  static const TextStyle specCta = TextStyle(
    fontFamily: _family,
    fontSize: 20,
    height: 1.15,
    fontWeight: FontWeight.w600,
    letterSpacing: 20 * -0.015,
  );
  static const TextStyle specSlogan = TextStyle(
    fontFamily: _family,
    fontSize: 16,
    height: 1.30,
    fontWeight: FontWeight.w500,
    letterSpacing: 16 * -0.010,
  );
  static const TextStyle specRowTitle = TextStyle(
    fontFamily: _family,
    fontSize: 16,
    height: 1.25,
    fontWeight: FontWeight.w500,
    letterSpacing: 16 * -0.010,
  );
  static const TextStyle specBody = TextStyle(
    fontFamily: _family,
    fontSize: 15,
    height: 1.45,
    fontWeight: FontWeight.w400,
  );

  /// Status lines; tabular figures so live counters do not jitter.
  static const TextStyle specSubtitle = TextStyle(
    fontFamily: _family,
    fontSize: 13,
    height: 1.30,
    fontWeight: FontWeight.w500,
    letterSpacing: 13 * 0.005,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const TextStyle specOverline = TextStyle(
    fontFamily: _family,
    fontSize: 11,
    height: 1.20,
    fontWeight: FontWeight.w600,
    letterSpacing: 11 * 0.070,
  );

  /// The tokens for the enclosing theme.
  ///
  /// Falls back to [dark] so a widget test can pump a bare `MaterialApp`
  /// without registering the extension.
  static CrowdTokens of(BuildContext context) =>
      Theme.of(context).extension<CrowdTokens>() ?? dark;

  @override
  CrowdTokens copyWith({
    Color? surface0,
    Color? surface1,
    Color? text1,
    Color? text2,
    Color? uiAccent,
    Color? onAccent,
    Color? statusOk,
    Color? statusWarn,
    Color? statusError,
  }) {
    return CrowdTokens(
      hue: hue,
      surface0: surface0 ?? this.surface0,
      surface1: surface1 ?? this.surface1,
      surface2: surface2,
      surface1Top: surface1Top,
      surface1Bottom: surface1Bottom,
      surface2Top: surface2Top,
      surface2Bottom: surface2Bottom,
      nearbyActiveTop: nearbyActiveTop,
      nearbyActiveBottom: nearbyActiveBottom,
      text1: text1 ?? this.text1,
      text2: text2 ?? this.text2,
      text3: text3,
      stageAccent: stageAccent,
      uiAccent: uiAccent ?? this.uiAccent,
      pressedAccent: pressedAccent,
      onAccent: onAccent ?? this.onAccent,
      statusOk: statusOk ?? this.statusOk,
      statusWarn: statusWarn ?? this.statusWarn,
      statusError: statusError ?? this.statusError,
    );
  }

  /// Interpolates every colour, so a palette change cross-fades the whole UI
  /// (spec §6: 350 ms easeInOutCubic via `MaterialApp.themeAnimation*`).
  @override
  CrowdTokens lerp(ThemeExtension<CrowdTokens>? other, double t) {
    if (other is! CrowdTokens) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return CrowdTokens(
      hue: t < 0.5 ? hue : other.hue,
      surface0: c(surface0, other.surface0),
      surface1: c(surface1, other.surface1),
      surface2: c(surface2, other.surface2),
      surface1Top: c(surface1Top, other.surface1Top),
      surface1Bottom: c(surface1Bottom, other.surface1Bottom),
      surface2Top: c(surface2Top, other.surface2Top),
      surface2Bottom: c(surface2Bottom, other.surface2Bottom),
      nearbyActiveTop: c(nearbyActiveTop, other.nearbyActiveTop),
      nearbyActiveBottom: c(nearbyActiveBottom, other.nearbyActiveBottom),
      text1: c(text1, other.text1),
      text2: c(text2, other.text2),
      text3: c(text3, other.text3),
      stageAccent: c(stageAccent, other.stageAccent),
      uiAccent: c(uiAccent, other.uiAccent),
      pressedAccent: c(pressedAccent, other.pressedAccent),
      onAccent: c(onAccent, other.onAccent),
      statusOk: c(statusOk, other.statusOk),
      statusWarn: c(statusWarn, other.statusWarn),
      statusError: c(statusError, other.statusError),
    );
  }
}

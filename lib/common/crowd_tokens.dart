import 'package:flutter/material.dart';

/// Design tokens for the redesigned Home screen.
///
/// Scope: Home only. The rest of the app still reads [AppColors] directly, and
/// mixing the two systems on one screen is what this class exists to prevent —
/// a Home widget reads every colour, size and duration from here, never from a
/// literal.
///
/// Two palettes: [light] and [dark], swapped app-wide by `CrowdApp` from the
/// Settings switch. Only the palette is swapped, not the Material brightness:
/// the organiser screens and first-launch sheets still read `AppColors` and
/// stay light, and a dark [ThemeData] would flip their default ink.
///
/// Spacing, radii, motion and the touch-target floor are `static const`, not
/// instance fields: they are identical in light and dark, so making them
/// lerpable would only add noise.
@immutable
class CrowdTokens extends ThemeExtension<CrowdTokens> {
  const CrowdTokens({
    required this.bg,
    required this.surface,
    required this.text,
    required this.textMuted,
    required this.heroBg,
    required this.onHero,
    required this.accentStart,
    required this.onAccentStart,
    required this.accentJoin,
    required this.onAccentJoin,
    required this.accentQr,
    required this.onAccentQr,
    required this.nearbyIdle,
    required this.optionCard,
    required this.optionBeta,
    required this.error,
    required this.tileFollow,
    required this.tileWebsite,
    required this.tileAudio,
    required this.tileFeedback,
    required this.tileSettings,
  });

  // ── Colours ───────────────────────────────────────────────────────────────
  /// Screen background.
  final Color bg;

  /// Raised neutral fill (sheets).
  final Color surface;
  final Color text;
  final Color textMuted;

  /// Hero backdrop. A placeholder until the looping video lands; the hero's
  /// foreground colours are already chosen for a dark backdrop so swapping in
  /// video will not force a colour pass.
  final Color heroBg;

  /// The only colour allowed for text/icons drawn on [heroBg].
  final Color onHero;

  final Color accentStart;
  final Color onAccentStart;
  final Color accentJoin;
  final Color onAccentJoin;
  final Color accentQr;

  /// The QR glyph. Cream, like every other foreground on a coloured card:
  /// one rule for all three, even where the amber would carry a dark glyph at
  /// higher contrast. Owner decision — the row has to read as one row.
  final Color onAccentQr;

  /// The nearby card while discovery has found nothing. A deep, desaturated
  /// sage — the same hue family as [accentJoin], so the card reads as the same
  /// card once a show appears, but quiet enough not to look like an offer.
  ///
  /// Dark rather than pale: the copy on it is the same cream as on every other
  /// coloured card, and cream on a pale sage measured 1.4:1. At this value it
  /// is 6.0:1 and the fill still lifts visibly when a show arrives.
  final Color nearbyIdle;

  /// Fill shared by the three secondary cards.
  final Color optionCard;

  final Color optionBeta;
  final Color error;

  /// The five cards under Home's primary row, one matte hue each at about one
  /// lightness, so the grid is playful without any of them competing with the
  /// three primary cards. They carry [text] as their foreground in both
  /// palettes: pastels under dark ink in light, deep tones under cream in dark.
  final Color tileFollow;
  final Color tileWebsite;
  final Color tileAudio;
  final Color tileFeedback;
  final Color tileSettings;

  /// Whether this palette puts light ink on a dark canvas — what the system
  /// bars follow.
  bool get isDark => bg.computeLuminance() < 0.5;

  /// A card that holds settings on a page: shares [optionCard] in both light
  /// and dark so every subpage card matches the secondary tiles on Home.
  Color get cardFill => optionCard;

  /// Light palette: a warm sand canvas under three earth-toned accent tiles.
  ///
  /// The three accents are ordered by how loud they are, so the primary tile is
  /// the one the eye lands on first: terracotta, then sage, then amber. All
  /// three carry the canvas colour as their foreground, so no tile ever flips to
  /// dark copy.
  static const CrowdTokens light = CrowdTokens(
    bg: Color(0xFFEFE9D3),
    surface: Color(0xFFEAE3CC),
    text: Color(0xFF1C1B19),
    textMuted: Color(0xFF6B665C),
    heroBg: Color(0xFF1C1B19),
    onHero: Color(0xFFEFE9D3),
    // Matte but crisp, at mid lightness: the owner found the 4.5:1 versions
    // too dark (2026-09-29). Cream titles are large text, so the bar is 3:1:
    // start 4.0, join 3.5, the QR glyph 3.1 (was 1.85).
    accentStart: Color(0xFFC4472F),
    onAccentStart: Color(0xFFEFE9D3),
    accentJoin: Color(0xFF4C875A),
    onAccentJoin: Color(0xFFEFE9D3),
    accentQr: Color(0xFFC06F1E),
    onAccentQr: Color(0xFFEFE9D3),
    nearbyIdle: Color(0xFF56654F),
    // Secondary actions stay close to the canvas so they remain visibly
    // subordinate to the three coloured primary cards. A slightly deeper warm
    // sand is enough to define their edges without turning the bottom of Home
    // into a dark block.
    //
    // The two names are kept because the beta card may yet want its own tone;
    // today they are deliberately the same value.
    optionCard: Color(0xFFD9D1B8),
    optionBeta: Color(0xFFD9D1B8),
    error: Color(0xFFAC5045),
    // Secondary actions share a unified, calm sand surface so the lower
    // grid reads as one cohesive minimalist block under dark ink.
    tileFollow: Color(0xFFD9D1B8),
    tileWebsite: Color(0xFFD9D1B8),
    tileAudio: Color(0xFFD9D1B8),
    tileFeedback: Color(0xFFD9D1B8),
    tileSettings: Color(0xFFD9D1B8),
  );

  /// Dark palette: warm charcoal, never pure black and without blue tint —
  /// matching the warm sand light palette under cream copy.
  ///
  /// Crowd is used in dark rooms, so nothing large is light: the five lower
  /// cards share the calm charcoal card tone under cream copy. The three primary
  /// accents are the light palette's own. The canvas sits a step under [heroBg]
  /// so the sheet's rounded top still separates from the hero above it.
  static const CrowdTokens dark = CrowdTokens(
    bg: Color(0xFF161513),
    surface: Color(0xFF211F1C),
    text: Color(0xFFEFE9D3),
    textMuted: Color(0xFFA0998C),
    heroBg: Color(0xFF1D1B18),
    onHero: Color(0xFFEFE9D3),
    accentStart: Color(0xFFC4472F),
    onAccentStart: Color(0xFFEFE9D3),
    accentJoin: Color(0xFF4C875A),
    onAccentJoin: Color(0xFFEFE9D3),
    accentQr: Color(0xFFC06F1E),
    onAccentQr: Color(0xFFEFE9D3),
    nearbyIdle: Color(0xFF576751),
    optionCard: Color(0xFF2B2824),
    optionBeta: Color(0xFF2B2824),
    // Lifted from the light error so destructive copy still reads on the
    // charcoal canvas.
    error: Color(0xFFE07A64),
    // Secondary actions share the calm charcoal card surface so the lower
    // grid reads as one cohesive minimalist block under cream ink.
    tileFollow: Color(0xFF2B2824),
    tileWebsite: Color(0xFF2B2824),
    tileAudio: Color(0xFF2B2824),
    tileFeedback: Color(0xFF2B2824),
    tileSettings: Color(0xFF2B2824),
  );

  // ── Spacing (8pt grid) ────────────────────────────────────────────────────
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;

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

  /// Home caps the system text scale here. Past ~1.6 the fixed tile heights
  /// cannot hold two lines of copy without either scrolling (the layout has
  /// none) or clipping.
  static const double maxTextScale = 1.6;

  // ── Type ──────────────────────────────────────────────────────────────────
  // Geist, weights 500 and 600 only. Sizes are written as `size / leading` so
  // the design spec stays readable in the code.
  static const String _family = 'Geist';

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
    Color? accentStart,
    Color? onAccentStart,
    Color? accentJoin,
    Color? onAccentJoin,
    Color? accentQr,
    Color? onAccentQr,
    Color? nearbyIdle,
    Color? optionCard,
    Color? optionBeta,
    Color? error,
    Color? tileFollow,
    Color? tileWebsite,
    Color? tileAudio,
    Color? tileFeedback,
    Color? tileSettings,
  }) {
    return CrowdTokens(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      heroBg: heroBg ?? this.heroBg,
      onHero: onHero ?? this.onHero,
      accentStart: accentStart ?? this.accentStart,
      onAccentStart: onAccentStart ?? this.onAccentStart,
      accentJoin: accentJoin ?? this.accentJoin,
      onAccentJoin: onAccentJoin ?? this.onAccentJoin,
      accentQr: accentQr ?? this.accentQr,
      onAccentQr: onAccentQr ?? this.onAccentQr,
      nearbyIdle: nearbyIdle ?? this.nearbyIdle,
      optionCard: optionCard ?? this.optionCard,
      optionBeta: optionBeta ?? this.optionBeta,
      error: error ?? this.error,
      tileFollow: tileFollow ?? this.tileFollow,
      tileWebsite: tileWebsite ?? this.tileWebsite,
      tileAudio: tileAudio ?? this.tileAudio,
      tileFeedback: tileFeedback ?? this.tileFeedback,
      tileSettings: tileSettings ?? this.tileSettings,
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
      accentStart: Color.lerp(accentStart, other.accentStart, t)!,
      onAccentStart: Color.lerp(onAccentStart, other.onAccentStart, t)!,
      accentJoin: Color.lerp(accentJoin, other.accentJoin, t)!,
      onAccentJoin: Color.lerp(onAccentJoin, other.onAccentJoin, t)!,
      accentQr: Color.lerp(accentQr, other.accentQr, t)!,
      onAccentQr: Color.lerp(onAccentQr, other.onAccentQr, t)!,
      nearbyIdle: Color.lerp(nearbyIdle, other.nearbyIdle, t)!,
      optionCard: Color.lerp(optionCard, other.optionCard, t)!,
      optionBeta: Color.lerp(optionBeta, other.optionBeta, t)!,
      error: Color.lerp(error, other.error, t)!,
      tileFollow: Color.lerp(tileFollow, other.tileFollow, t)!,
      tileWebsite: Color.lerp(tileWebsite, other.tileWebsite, t)!,
      tileAudio: Color.lerp(tileAudio, other.tileAudio, t)!,
      tileFeedback: Color.lerp(tileFeedback, other.tileFeedback, t)!,
      tileSettings: Color.lerp(tileSettings, other.tileSettings, t)!,
    );
  }
}

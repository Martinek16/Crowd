import 'package:flutter/material.dart';

/// Design tokens for the redesigned Home screen.
///
/// Scope: Home only. The rest of the app still reads [AppColors] directly, and
/// mixing the two systems on one screen is what this class exists to prevent —
/// a Home widget reads every colour, size and duration from here, never from a
/// literal.
///
/// Only the light palette exists today. Dark is deliberately absent rather than
/// stubbed: the other nine screens hardcode cream surfaces and white card
/// fills, so registering a dark [ThemeData] app-wide would half-flip them.
/// When dark ships, add a `CrowdTokens.dark` instance here and a local `Theme`
/// override in `HomeScreen` — not a global `ThemeMode.system`.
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

  /// Light palette: a warm sand canvas under three earth-toned accent tiles.
  ///
  /// The three accents are ordered by how loud they are, so the primary tile is
  /// the one the eye lands on first: terracotta, then sage, then amber. All
  /// three carry the canvas colour as their foreground, so no tile ever flips to
  /// dark copy.
  static const CrowdTokens light = CrowdTokens(
    bg: Color(0xFFEFE9D3),
    surface: Color(0xFFF7F3E6),
    text: Color(0xFF1C1B19),
    textMuted: Color(0xFF6B665C),
    heroBg: Color(0xFF1C1B19),
    onHero: Color(0xFFEFE9D3),
    accentStart: Color(0xFFAC5045),
    onAccentStart: Color(0xFFEFE9D3),
    accentJoin: Color(0xFF658761),
    onAccentJoin: Color(0xFFEFE9D3),
    accentQr: Color(0xFFDFA05D),
    onAccentQr: Color(0xFFEFE9D3),
    nearbyIdle: Color(0xFF4F5A4B),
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
  );

  // ── Spacing (8pt grid) ────────────────────────────────────────────────────
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;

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

  /// Optical clearance above Android's gesture pill.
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
  static const double wordmarkBand = s8 + 44;

  // ── Radii ─────────────────────────────────────────────────────────────────
  static const double r12 = 12;
  static const double r20 = 20;
  static const double r24 = 24;

  // ── Motion ────────────────────────────────────────────────────────────────
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 300);

  /// Elements entering the screen.
  static const Curve enter = Cubic(0.05, 0.7, 0.1, 1);

  /// Everything else — press states, cross-fades.
  static const Curve standard = Cubic(0.2, 0, 0, 1);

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
    fontSize: 42,
    height: 44 / 42,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.6,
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

  static const TextStyle display = TextStyle(
    fontFamily: _family,
    fontSize: 52,
    height: 52 / 52,
    fontWeight: FontWeight.w600,
    letterSpacing: -2.5,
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
    );
  }
}

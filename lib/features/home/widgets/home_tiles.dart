import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../common/crowd_pressable.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/matte_glass.dart';
import 'hero_background.dart';
import 'home_icons.dart';
import 'home_pages.dart' show WordSafeText;
import 'home_palette.dart';
import 'home_wave.dart';

/// Corner of a Home card: 20 on a full card, less on a short one so a compact
/// bar does not turn into a pill. Small enough that four corners meeting leave
/// no hole in the grid.
double homeRadius(double height) => math.min(20.0, height * 0.28);

/// The press-and-haptics shell every Home card is built from.
///
/// Sizes, colours and content come from the caller — this widget owns only the
/// matte surface and the interaction: one selection click, or none when
/// disabled. A disabled card is not dimmed: the only one is the nearby card
/// while it searches, and at half opacity the first seconds on Home looked
/// broken.
class CrowdTile extends StatelessWidget {
  const CrowdTile({
    super.key,
    required this.color,
    required this.height,
    required this.semanticLabel,
    required this.child,
    this.onTap,
    this.padding = EdgeInsets.zero,
    this.background,
  });

  final Color color;
  final double height;
  final EdgeInsets padding;
  final String semanticLabel;
  final Widget child;

  /// Null disables the tile: no haptic, no callback.
  final VoidCallback? onTap;

  /// Painted edge to edge under [child], clipped to the tile's corners.
  final Widget? background;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: CrowdPressable(
        enabled: enabled,
        child: GestureDetector(
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onTap!();
                }
              : null,
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: MatteGlassSurface(
              topColor: color,
              bottomColor: color,
              radius: homeRadius(height),
              specularAlpha: 0,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ?background,
                  // [semanticLabel] already says it all.
                  ExcludeSemantics(
                    child: Padding(padding: padding, child: child),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A title over one line of detail, at the bottom left of a card. Shrinks as a
/// block when a large text scale outgrows the card.
class _TileCopy extends StatelessWidget {
  const _TileCopy({
    required this.title,
    this.meta,
    required this.style,
    this.switchMeta = false,
  });

  final String title;
  final String? meta;

  /// Cross-fades the second line when it changes, the title standing still.
  final bool switchMeta;

  /// Carries the ink for both lines.
  final TextStyle style;

  Widget metaLine(String meta) => Text(
    meta,
    key: ValueKey(meta),
    // A long show name stays on one line (ellipsis) so the block never
    // shrinks or jumps when the state changes.
    maxLines: switchMeta ? 1 : 2,
    overflow: TextOverflow.ellipsis,
    style: CrowdTokens.tileMeta.copyWith(
      fontSize: 14,
      height: 19 / 14,
      color: style.color,
    ),
  );

  /// The title's longest word: laid out narrower, it would break mid-word.
  double _longestWord(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.minIntrinsicWidth.ceilToDouble();
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.max(constraints.maxWidth, _longestWord(context)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
            if (meta case final meta?)
              switchMeta
                  ? AnimatedSwitcher(
                      duration: CrowdTokens.medium,
                      switchInCurve: CrowdTokens.standard,
                      switchOutCurve: CrowdTokens.standard,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: metaLine(meta),
                    )
                  : metaLine(meta),
          ],
        ),
      ),
    ),
  );
}

/// 18 px card title (nearby, events).
TextStyle _cardTitle(Color ink) => CrowdTokens.tileLabel.copyWith(
  fontSize: 18,
  height: 23 / 18,
  fontWeight: FontWeight.w500,
  letterSpacing: -0.3,
  color: ink,
);

/// At this height and below, [StartTile] lays out as a bar.
const double homeStartBarMax = 120.0;

/// The primary card: title bottom-left, a filled play disc bottom-right, an
/// audience in the card's own colour behind both. On short screens the expanded sheet
/// gives it a bar's height; there it drops the picture and the second line.
class StartTile extends StatelessWidget {
  const StartTile({
    super.key,
    required this.palette,
    required this.title,
    required this.meta,
    required this.height,
    required this.onTap,
  });

  final HomePalette palette;
  final String title;
  final String meta;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bar = height <= homeStartBarMax;
    final disc = bar
        ? (height * 0.5).clamp(38.0, 52.0)
        : math.min(64.0, height * 0.4);
    final edge = bar ? (height - disc) / 2 : 14.0;
    return CrowdTile(
      color: palette.start,
      height: height,
      semanticLabel: title,
      onTap: onTap,
      background: bar
          ? null
          : HomeWave(
              // Gone before the card is too short for a picture and a title.
              opacity: ((height - homeStartBarMax) / 40).clamp(0.0, 1.0),
            ),
      padding: EdgeInsets.fromLTRB(20, edge, edge, edge),
      child: Row(
        crossAxisAlignment: bar
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.end,
        children: [
          Expanded(
            child: _TileCopy(
              title: title,
              meta: bar ? null : meta,
              style: CrowdTokens.tileTitle.copyWith(
                fontSize: bar ? 22 : 28,
                height: 32 / 28,
                fontWeight: FontWeight.w500,
                letterSpacing: bar ? -0.3 : -0.9,
                color: HomePalette.ink,
              ),
            ),
          ),
          const SizedBox(width: CrowdTokens.s8),
          Container(
            width: disc,
            height: disc,
            decoration: const BoxDecoration(
              color: HomePalette.ink,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.play_arrow_rounded,
              size: disc * 0.66,
              color: palette.start,
            ),
          ),
        ],
      ),
    );
  }
}

/// Two-thirds card whose copy depends on what discovery currently knows. The
/// copy cross-fades, so a show appearing does not flick new text under a finger
/// already on the way down.
class NearbyTile extends StatelessWidget {
  const NearbyTile({
    super.key,
    required this.palette,
    required this.label,
    this.meta,
    required this.height,
    required this.onTap,
  });

  final HomePalette palette;
  final String label;
  final String? meta;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pad = height < 96 ? 12.0 : 18.0;
    return CrowdTile(
      color: palette.near,
      height: height,
      semanticLabel: meta == null ? label : '$label. $meta',
      onTap: onTap,
      padding: EdgeInsets.fromLTRB(pad + 2, pad, pad, pad - 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.topRight,
            // Bigger than before (2026-12-21): at 24 the signal glyph read as
            // a footnote. No chevron (2026-12-22): the card says what it is.
            child: Icon(
              Icons.sensors_rounded,
              size: height < 96 ? 28 : 34,
              color: HomePalette.ink,
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: _TileCopy(
                title: label,
                meta: meta,
                switchMeta: true,
                style: _cardTitle(HomePalette.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A one-cell secondary card: an outlined glyph top-left, a short label
/// bottom-left. Opens a page or a link; the caller decides.
class OptionTile extends StatelessWidget {
  const OptionTile({
    super.key,
    required this.palette,
    required this.icon,
    required this.label,
    required this.height,
    required this.onTap,
  });

  final HomePalette palette;
  final HomeToolIconKind icon;
  final String label;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final compact = height < 96;
    final pad = compact ? 12.0 : 18.0;
    return CrowdTile(
      color: palette.surface,
      height: height,
      semanticLabel: label,
      onTap: onTap,
      // The label runs closer to the right edge than the glyph's inset: a
      // whole word in a third of the screen needs the room in most locales.
      padding: EdgeInsets.fromLTRB(pad, pad, CrowdTokens.s8, pad - 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeToolIcon(
            kind: icon,
            color: HomePalette.ink,
            size: compact ? 20 : 24,
          ),
          Expanded(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: _TileCopy(
                title: label,
                style: CrowdTokens.optionLabel.copyWith(
                  fontSize: compact ? 13 : 15,
                  fontWeight: FontWeight.w500,
                  color: HomePalette.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The 2×2 events block: one photo per slide, turning on its own every seven
/// seconds; a swipe turns it sooner (a tap does nothing). Photos only, so screen readers
/// skip it.
class HomeEventCarousel extends StatefulWidget {
  const HomeEventCarousel({
    super.key,
    required this.palette,
    required this.height,
  });

  final HomePalette palette;
  final double height;

  @override
  State<HomeEventCarousel> createState() => _HomeEventCarouselState();
}

class _HomeEventCarouselState extends State<HomeEventCarousel> {
  final PageController _pages = PageController();
  Timer? _advance;
  int _page = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  /// Restarted on every turn, so a slide the user just swiped to stays for its
  /// full time.
  void _schedule() {
    _advance?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) return;
    _advance = Timer(const Duration(seconds: 7), _next);
  }

  void _next() {
    if (!mounted || !_pages.hasClients) return;
    final page = _page + 1;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: CrowdTokens.medium,
        curve: CrowdTokens.standard,
      );
    }
  }

  @override
  void dispose() {
    _advance?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CrowdTile(
      color: widget.palette.surface,
      height: widget.height,
      semanticLabel: '',
      // Swipe only: a tap does nothing, with no haptic and no press shrink.
      onTap: null,
      child: PageView.builder(
        controller: _pages,
        onPageChanged: (page) {
          _page = page;
          _schedule();
        },
        // Endless, so the last slide turns into the first like any other. One
        // ahead of the backdrop, which opens on the first photo.
        itemBuilder: (context, page) => Image(
          image:
              HeroBackground.photos[(page + 1) % HeroBackground.photos.length],
          fit: BoxFit.cover,
          alignment: const Alignment(0, 0.3),
          gaplessPlayback: true,
        ),
      ),
    ),
  );
}

/// The tile that opens the camera scanner: a third of the primary row.
///
/// Carries no copy: the glyph is unambiguous and fills the card. The label
/// survives as the accessibility name.
class QrTile extends StatelessWidget {
  const QrTile({
    super.key,
    required this.palette,
    required this.label,
    required this.height,
    required this.onTap,
  });

  final HomePalette palette;
  final String label;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => CrowdTile(
    // Calmed a touch towards the ink, like the Start card.
    color: Color.lerp(palette.secondary, HomePalette.ink, 0.12)!,
    height: height,
    padding: EdgeInsets.all(height * 0.165),
    semanticLabel: label,
    onTap: onTap,
    child: const FittedBox(
      child: Icon(
        Icons.qr_code_scanner_rounded,
        size: 40,
        color: HomePalette.ink,
      ),
    ),
  );
}

/// The "help improve" card: in the palette's main colour like Home's Start
/// button, with the one switch for it top right. What is shared and what never
/// is stays in plain words under the title. Only the switch is a target:
/// consent is not given by brushing against a paragraph.
class BetaTile extends StatelessWidget {
  const BetaTile({
    super.key,
    required this.palette,
    required this.title,
    required this.body,
    required this.points,
    required this.never,
    required this.value,
    required this.onChanged,
  });

  final HomePalette palette;
  final String title;
  final String body;

  /// What the data is for, one short line each.
  final List<String> points;

  /// The starred line at the foot: what is never sent.
  final String never;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    // The palette's own text colour for its main colour, so the copy stays
    // readable on a light accent too.
    final ink = palette.onStart;
    TextStyle small(double alpha) => CrowdTokens.body.copyWith(
      fontSize: 13,
      height: 18 / 13,
      color: ink.withValues(alpha: alpha),
    );
    return MatteGlassSurface(
      topColor: palette.start,
      bottomColor: palette.start,
      radius: homeRadius(double.infinity),
      specularAlpha: 0,
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: WordSafeText(
                  title,
                  style: CrowdTokens.tileTitle.copyWith(
                    fontSize: 20,
                    height: 26 / 20,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.4,
                    color: ink,
                  ),
                ),
              ),
              const SizedBox(width: CrowdTokens.s8),
              Semantics(
                toggled: value,
                label: title,
                child: CrowdPressable(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onChanged(!value);
                    },
                    // A 48 target around the 40 x 24 switch.
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: CrowdTokens.s4,
                        vertical: CrowdTokens.s8,
                      ),
                      child: CrowdToggle(
                        value: value,
                        onTrack: palette.secondary,
                        onKnob: palette.onSecondary,
                        offTrack: palette.onStart.withValues(alpha: 0.25),
                        offKnob: palette.onStart.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: CrowdTokens.s8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(body, style: small(1)),
                const SizedBox(height: CrowdTokens.s8),
                for (final point in points)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.check_rounded, size: 16, color: ink),
                        const SizedBox(width: CrowdTokens.s8),
                        Expanded(
                          child: Text(
                            point,
                            style: small(
                              1,
                            ).copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: CrowdTokens.s4),
                Text(never, style: small(0.75).copyWith(fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The app's one switch. On is the palette's second colour (`accentQr`, the
/// same colour as the QR button), off is a quiet ink tint, so on and off read
/// at a glance in every palette. Pass the overrides only where the switch sits
/// on a coloured card that needs its own pair.
class CrowdToggle extends StatelessWidget {
  const CrowdToggle({
    super.key,
    required this.value,
    this.onTrack,
    this.onKnob,
    this.offTrack,
    this.offKnob,
  });

  final bool value;
  final Color? onTrack;
  final Color? onKnob;
  final Color? offTrack;
  final Color? offKnob;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final track = value
        ? (onTrack ?? t.accentQr)
        : (offTrack ?? t.text.withValues(alpha: 0.18));
    final knob = value
        ? (onKnob ?? t.onAccentQr)
        : (offKnob ?? t.text.withValues(alpha: 0.8));
    return AnimatedContainer(
      duration: CrowdTokens.fast,
      curve: CrowdTokens.standard,
      width: 40,
      height: 24,
      padding: const EdgeInsets.all(3),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(color: knob, shape: BoxShape.circle),
      ),
    );
  }
}

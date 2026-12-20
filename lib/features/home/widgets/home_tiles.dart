import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../common/crowd_pressable.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/matte_glass.dart';
import 'hero_background.dart';
import 'home_icons.dart';
import 'home_palette.dart';
import 'home_wave.dart';

/// Corner of a Home card: 28 on a full card, less on a short one so a compact
/// bar does not turn into a pill.
double homeRadius(double height) => math.min(28.0, height * 0.36);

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
                  Padding(padding: padding, child: child),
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
  const _TileCopy({required this.title, this.meta, required this.style});

  final String title;
  final String? meta;

  /// Carries the ink for both lines.
  final TextStyle style;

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
              Text(
                meta,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: CrowdTokens.tileMeta.copyWith(
                  fontSize: 14,
                  height: 19 / 14,
                  color: style.color,
                ),
              ),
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

/// The primary card: title bottom-left, a filled play disc bottom-right, the
/// dot wave behind both. On short screens the expanded sheet gives it a bar's
/// height; there it drops the wave and the second line.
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
      background: bar ? null : HomeWave(color: palette.dots),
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
                color: palette.onStart,
              ),
            ),
          ),
          const SizedBox(width: CrowdTokens.s8),
          Container(
            width: disc,
            height: disc,
            decoration: BoxDecoration(
              color: palette.onStart,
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
    required this.meta,
    required this.height,
    required this.onTap,
  });

  final HomePalette palette;
  final String label;
  final String meta;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pad = height < 96 ? 12.0 : 18.0;
    return CrowdTile(
      color: palette.near,
      height: height,
      semanticLabel: '$label. $meta',
      onTap: onTap,
      padding: EdgeInsets.fromLTRB(pad + 2, pad, pad, pad - 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.topRight,
            child: Icon(
              Icons.sensors_rounded,
              size: height < 96 ? 20 : 24,
              color: palette.onNear,
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: CrowdTokens.medium,
              switchInCurve: CrowdTokens.standard,
              switchOutCurve: CrowdTokens.standard,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [...previous, ?current],
              ),
              child: Align(
                key: ValueKey('$label|$meta'),
                alignment: Alignment.bottomLeft,
                child: _TileCopy(
                  title: label,
                  meta: meta,
                  style: _cardTitle(palette.onNear),
                ),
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

/// The 2×2 events block: one photo and one line of text per slide, turning on
/// its own every seven seconds; a swipe or a tap turns it sooner.
///
/// Placeholder content until real events exist — the last slide is the offer to
/// put one here.
class HomeEventCarousel extends StatefulWidget {
  const HomeEventCarousel({
    super.key,
    required this.palette,
    required this.height,
    required this.titles,
  });

  final HomePalette palette;
  final double height;

  /// One slide per title; slides past the photos get a plain card.
  final List<String> titles;

  @override
  State<HomeEventCarousel> createState() => _HomeEventCarouselState();
}

class _HomeEventCarouselState extends State<HomeEventCarousel> {
  final PageController _pages = PageController();
  Timer? _advance;
  int _page = 0;

  static final List<ImageProvider> _photos = HeroBackground.photos.sublist(1);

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
  Widget build(BuildContext context) {
    final surface = widget.palette.surface;
    return CrowdTile(
      color: surface,
      height: widget.height,
      semanticLabel: widget.titles[_page % widget.titles.length],
      onTap: _next,
      child: ExcludeSemantics(
        child: PageView.builder(
          controller: _pages,
          onPageChanged: (page) {
            setState(() => _page = page);
            _schedule();
          },
          // Endless, so the last slide turns into the first like any other.
          itemBuilder: (context, page) {
            final i = page % widget.titles.length;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (i < _photos.length)
                  // Two pixels short: on the clip's antialiased last row the
                  // photo shone through the gradient as a bright line.
                  Positioned.fill(
                    bottom: 2,
                    child: Image(
                      image: _photos[i],
                      fit: BoxFit.cover,
                      alignment: const Alignment(0, 0.3),
                      gaplessPlayback: true,
                    ),
                  ),
                if (i < _photos.length)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.35, 0.9],
                        colors: [surface.withValues(alpha: 0), surface],
                      ),
                    ),
                  ),
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 16,
                  child: Text(
                    widget.titles[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _cardTitle(HomePalette.ink),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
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
    color: palette.raised,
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

/// The beta opt-in card (used in SettingsPage).
class BetaTile extends StatelessWidget {
  const BetaTile({
    super.key,
    required this.title,
    required this.info,
    required this.color,
    required this.foreground,
    required this.value,
    required this.onChanged,
    this.body,
    this.footer,
    this.minHeight = 0,
  });

  final Widget? footer;
  final String title;
  final String? body;
  final List<(IconData, String)> info;
  final Color color;
  final Color foreground;
  final bool value;
  final ValueChanged<bool> onChanged;
  final double minHeight;

  static bool _isPrivacyItem(IconData icon) =>
      icon == Icons.mic_off_outlined ||
      icon == Icons.mic_off_rounded ||
      icon == Icons.lock_outline_rounded ||
      icon == Icons.lock_rounded;

  @override
  Widget build(BuildContext context) {
    final regularInfo = [
      for (final item in info)
        if (!_isPrivacyItem(item.$1)) item,
    ];
    final privacyInfo = [
      for (final item in info)
        if (_isPrivacyItem(item.$1)) item,
    ];

    final t = CrowdTokens.of(context);
    return AnimatedContainer(
      duration: CrowdTokens.fast,
      curve: CrowdTokens.standard,
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minHeight),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        border: Border.all(color: t.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(CrowdTokens.s16),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    value
                        ? Icons.auto_awesome_rounded
                        : Icons.auto_awesome_outlined,
                    size: 24,
                    color: foreground,
                  ),
                  const SizedBox(width: CrowdTokens.s12),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: CrowdTokens.optionLabel.copyWith(
                        color: foreground,
                      ),
                    ),
                  ),
                  const SizedBox(width: CrowdTokens.s16),
                  Semantics(
                    toggled: value,
                    button: true,
                    label: title,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onChanged(!value);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: CrowdTokens.s4,
                        ),
                        child: CrowdToggle(
                          value: value,
                          foreground: foreground,
                          knob: color,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (body case final text?)
                Padding(
                  padding: const EdgeInsets.only(
                    top: CrowdTokens.s12,
                    bottom: CrowdTokens.s4,
                  ),
                  child: Text(
                    text,
                    style: CrowdTokens.tileMeta.copyWith(
                      color: foreground.withValues(alpha: 0.9),
                      height: 19 / 13,
                    ),
                  ),
                ),
              for (final (icon, line) in regularInfo)
                Padding(
                  padding: const EdgeInsets.only(top: CrowdTokens.s8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 18,
                        color: foreground.withValues(alpha: 0.9),
                      ),
                      const SizedBox(width: CrowdTokens.s8),
                      Expanded(
                        child: Text(
                          line,
                          style: CrowdTokens.tileMeta.copyWith(
                            color: foreground.withValues(alpha: 0.88),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              for (final (icon, line) in privacyInfo)
                Padding(
                  padding: const EdgeInsets.only(top: CrowdTokens.s8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(icon, size: 18, color: foreground),
                      const SizedBox(width: CrowdTokens.s8),
                      Expanded(
                        child: Text(
                          line,
                          style: CrowdTokens.tileMeta.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (footer case final f?)
                Padding(
                  padding: const EdgeInsets.only(top: CrowdTokens.s12),
                  child: f,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A toggle's state, drawn from the two colours of whatever holds it.
class CrowdToggle extends StatelessWidget {
  const CrowdToggle({
    super.key,
    required this.value,
    required this.foreground,
    required this.knob,
  });

  final bool value;
  final Color foreground;
  final Color knob;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: CrowdTokens.fast,
      curve: CrowdTokens.standard,
      width: 46,
      height: 28,
      padding: const EdgeInsets.all(3),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: value ? 0.9 : 0.22),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(color: knob, shape: BoxShape.circle),
      ),
    );
  }
}

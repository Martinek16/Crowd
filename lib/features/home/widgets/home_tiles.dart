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
    this.toggled,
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

  /// Set on a card that is a switch.
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: toggled,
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
    this.titleLines = 2,
    this.meta,
    required this.style,
  });

  final String title;
  final int titleLines;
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
              maxLines: titleLines,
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

/// The 2×2 events block: one photo per slide, turning on its own every seven
/// seconds; a swipe or a tap turns it sooner. Photos only, so screen readers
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
      onTap: _next,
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

/// One setting, one card. A switch ([value] set) lights up while it is on, the
/// way a phone does in a show; any other card opens something and says what is
/// picked now in [detail].
class SettingTile extends StatelessWidget {
  const SettingTile({
    super.key,
    required this.palette,
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.detail,
  });

  final HomePalette palette;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool? value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final on = value ?? false;
    final ink = on ? palette.onNear : HomePalette.ink;
    final fill = on ? palette.near : palette.surface;
    return CrowdTile(
      color: fill,
      height: 60 + MediaQuery.textScalerOf(context).scale(64),
      semanticLabel: detail == null ? label : '$label. $detail',
      toggled: value,
      onTap: onTap,
      padding: const EdgeInsets.all(CrowdTokens.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, size: 24, color: ink),
                if (value != null)
                  CrowdToggle(value: on, foreground: ink, knob: fill),
              ],
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: _TileCopy(
                title: label,
                titleLines: 3,
                meta: detail,
                style: _cardTitle(ink).copyWith(fontSize: 16, height: 21 / 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The "help improve" card: what it is in one sentence, then what we get next
/// to what we never get, as two short lists. Lit while on, like every switch
/// on the page. Only the switch is a target: consent is not given by brushing
/// against a paragraph.
class BetaTile extends StatelessWidget {
  const BetaTile({
    super.key,
    required this.palette,
    required this.title,
    required this.body,
    required this.getTitle,
    required this.getList,
    required this.neverTitle,
    required this.neverList,
    required this.value,
    required this.onChanged,
  });

  final HomePalette palette;
  final String title;
  final String body;
  final String getTitle;

  /// One item per line.
  final String getList;
  final String neverTitle;
  final String neverList;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ink = value ? palette.onNear : HomePalette.ink;
    final fill = value ? palette.near : palette.surface;
    final small = CrowdTokens.tileMeta.copyWith(
      fontSize: 14,
      height: 22 / 14,
      color: ink,
    );
    Widget list(String title, String items) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: small.copyWith(fontWeight: FontWeight.w600)),
        Text(items, style: small),
      ],
    );
    final get = list(getTitle, getList);
    final never = list(neverTitle, neverList);
    return MatteGlassSurface(
      topColor: fill,
      bottomColor: fill,
      radius: homeRadius(double.infinity),
      specularAlpha: 0,
      padding: const EdgeInsets.all(CrowdTokens.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: CrowdTokens.s12),
                  child: Text(
                    title,
                    style: CrowdTokens.tileTitle.copyWith(
                      fontSize: 22,
                      height: 27 / 22,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.5,
                      color: ink,
                    ),
                  ),
                ),
              ),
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
                    padding: const EdgeInsets.only(
                      left: CrowdTokens.s16,
                      bottom: 20,
                    ),
                    child: CrowdToggle(
                      value: value,
                      foreground: ink,
                      knob: fill,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Text(body, style: small.copyWith(height: 20 / 14)),
          const SizedBox(height: CrowdTokens.s16),
          // Side by side the words would break at large text.
          if (MediaQuery.textScalerOf(context).scale(1) >= 1.3) ...[
            get,
            const SizedBox(height: CrowdTokens.s12),
            never,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: get),
                const SizedBox(width: CrowdTokens.s16),
                Expanded(child: never),
              ],
            ),
        ],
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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../common/models.dart';
import '../../../common/crowd_tokens.dart';

/// The one press-and-haptics shell every Home tile is built from.
///
/// Sizes, colours and content come from the caller — this widget owns only the
/// interaction: one selection click, or none when disabled. Keeping that in one
/// place is what stops the three tiles from drifting apart.
///
/// A disabled tile is not dimmed: the only one is the nearby card while it
/// searches, which already has its own muted fill, and at half opacity on top
/// of that the first seconds on Home looked broken.
///
/// There is deliberately no press animation: the tiles are large and the haptic
/// already confirms the touch, so a scale would only make the layout twitch.
class CrowdTile extends StatelessWidget {
  const CrowdTile({
    super.key,
    required this.color,
    required this.height,
    required this.semanticLabel,
    required this.child,
    this.onTap,
    this.radius = CrowdTokens.r12,
    this.padding = CrowdTokens.s16,
    this.background,
  });

  final Color color;
  final double height;
  final double padding;
  final String semanticLabel;
  final Widget child;

  /// Null disables the tile: no haptic, no callback.
  final VoidCallback? onTap;

  final double radius;

  /// Painted edge to edge under [child], clipped to the tile's corners.
  final Widget? background;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final background = this.background;

    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: GestureDetector(
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap!();
              }
            : null,
        // The height is set by the SizedBox, never by the AnimatedContainer:
        // Home drives it off the scroll offset, and an implicit animation fed
        // a new target every frame restarts its 300 ms tween every frame. The
        // card then lagged the finger, and on the way back down it was still
        // at its expanded height while the scroll had already come to rest —
        // which is what pushed the primary row over the navigation bar.
        //
        // `double.infinity` inside the tight box is the same height with no
        // target to animate; the fill still crosses over, which is the one
        // thing this tile actually wants animated — the nearby card when a
        // show appears.
        // Full width of whatever holds it: in a Column the tile would
        // otherwise shrink to its label, so "Website" came out narrower than
        // "Instagram" above it.
        child: SizedBox(
          width: double.infinity,
          height: height,
          child: AnimatedContainer(
            duration: CrowdTokens.medium,
            curve: CrowdTokens.standard,
            height: double.infinity,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(radius),
            ),
            clipBehavior: background == null ? Clip.none : Clip.antiAlias,
            padding: background == null ? EdgeInsets.all(padding) : null,
            child: background == null
                ? child
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      background,
                      Padding(padding: EdgeInsets.all(padding), child: child),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The primary tile. Title bottom-left, play glyph bottom-right, and a beat
/// rippling out of the play glyph behind both.
class StartTile extends StatelessWidget {
  const StartTile({
    super.key,
    required this.title,
    required this.meta,
    required this.height,
    required this.onTap,
  });

  final String title;
  final String meta;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return CrowdTile(
      color: t.accentStart,
      height: height,
      semanticLabel: title,
      onTap: onTap,
      background: const CustomPaint(painter: _RipplePainter(_playSize)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileTitle.copyWith(color: t.onAccentStart),
                ),
                // No gap: the two line heights already separate them, and the
                // subtitle has to read as part of the title, not as its own row.
                // Full ink: at 0.85 alpha the 13 pt subtitle fell to 3.3:1 on
                // the red; at full ink it is 4.0:1.
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileMeta.copyWith(color: t.onAccentStart),
                ),
              ],
            ),
          ),
          // A disc, not a bare triangle: at 42 dp the triangle read as a
          // decoration; a filled play button reads as the thing to press.
          Icon(
            Icons.play_circle_rounded,
            size: _playSize,
            color: t.onAccentStart,
          ),
        ],
      ),
    );
  }

  static const double _playSize = 56;
}

/// Start's backdrop: rings around the play disc, each a shade darker than the
/// one outside it, so the card reads as a beat going out from the button.
///
/// Still, like the rest of Home (owner, 2026-09-29). The rings only darken the
/// red, never lighten it: the cream copy over them keeps at least the 4:1 it
/// has on the flat fill.
///
/// The centre is the play disc's, which [CrowdTile] puts [CrowdTokens.s16] in
/// from the bottom-right corner.
class _RipplePainter extends CustomPainter {
  const _RipplePainter(this.disc);

  /// The play disc's diameter.
  final double disc;

  /// Radii as multiples of the disc's radius: the gaps widen outward, the way
  /// a wavefront spreads, and the last ring reaches the far corner of a
  /// 390 dp card.
  static const List<double> _rings = [1.5, 2.3, 3.4, 4.9, 7.0, 10.0, 14.0];

  /// Shade each ring adds over the one outside it.
  static const double _step = 0.055;

  @override
  void paint(Canvas canvas, Size size) {
    final r = disc / 2;
    final centre = Offset(
      size.width - CrowdTokens.s16 - r,
      size.height - CrowdTokens.s16 - r,
    );
    final paint = Paint()..color = const Color.fromRGBO(0, 0, 0, _step);
    for (final k in _rings.reversed) {
      canvas.drawCircle(centre, r * k, paint);
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.disc != disc;
}

/// Half-width tile whose copy depends on what discovery currently knows.
///
/// The label/meta pair cross-fades instead of cutting, so a room appearing does
/// not flick new text under a finger already on the way down. Both lines are
/// capped at one line: this tile is 80 dp tall and a second line would clip at
/// the 1.6 text scale Home allows.
class NearbyTile extends StatelessWidget {
  const NearbyTile({
    super.key,
    required this.label,
    required this.meta,
    required this.height,
    required this.found,
    required this.onTap,
  });

  final String label;
  final String meta;
  final double height;

  /// Whether discovery currently has a joinable show. False is the muted
  /// [CrowdTokens.nearbyIdle] — an empty nearby card is not an offer, so it
  /// must not shout like one. The copy is cream in both states: every coloured
  /// card on Home carries the canvas colour, and the card must not flip its
  /// text while its fill is still crossing over.
  final bool found;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final fg = t.onAccentJoin;
    return CrowdTile(
      color: found ? t.accentJoin : t.nearbyIdle,
      height: height,
      padding: CrowdTokens.s12,
      semanticLabel: '$label. $meta',
      onTap: onTap,
      child: AnimatedSwitcher(
        duration: CrowdTokens.medium,
        switchInCurve: CrowdTokens.standard,
        switchOutCurve: CrowdTokens.standard,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.bottomLeft,
          children: [...previous, ?current],
        ),
        child: Column(
          // The key is the copy itself: same copy, no cross-fade, so a beacon
          // refresh cannot restart the animation. The fill crosses over in
          // [CrowdTile]'s own AnimatedContainer, over the same 300 ms.
          key: ValueKey('$label|$meta'),
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: CrowdTokens.tileLabel.copyWith(color: fg),
            ),
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: CrowdTokens.tileMeta.copyWith(color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

/// The icon slot every secondary card shares: one size (24, or 20 when the card
/// is compact) in a fixed box, so glyphs with different ink heights — a flag is
/// tall, a globe round — still put every label on the same baseline.
Widget homeTileIcon(Widget icon, {required bool compact}) => SizedBox.square(
  dimension: compact ? 20 : 24,
  child: Align(alignment: Alignment.centerLeft, child: icon),
);

/// A secondary Home card: an icon over a one-word label.
///
/// Everything that used to live behind the options button is one of these, so
/// the settings menu itself is gone — a card opens its content directly.
///
/// Three of them share one row, which is why there is no affordance glyph: at a
/// third of the screen the arrow was crowding the label into a second line, and
/// a card on Home is obviously tappable without one.
class OptionTile extends StatelessWidget {
  const OptionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.height,
    required this.color,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final double height;
  final Color color;
  final Color foreground;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final compact = height < 90;
    return CrowdTile(
      color: color,
      height: height,
      // Tighter than the primary cards: at a third of the screen wide, a 16 dp
      // inset leaves the icon and the label floating in the middle of the card.
      padding: compact ? CrowdTokens.s8 : CrowdTokens.s12,
      semanticLabel: label,
      onTap: onTap,
      child: Column(
        // Bottom-aligned with a hairline gap, like every other tile: the icon and
        // the label are one unit, so the card's slack belongs above them rather
        // than between them.
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          homeTileIcon(
            Icon(icon, size: compact ? 20 : 24, color: foreground),
            compact: compact,
          ),
          SizedBox(height: compact ? 2 : CrowdTokens.s4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // A step below [CrowdTokens.tileLabel]: at a third of the screen
            // the longest of the three labels ("Feedback", and longer in de/fr)
            // ellipsed at 17.
            style: CrowdTokens.optionLabel.copyWith(
              color: foreground,
              fontSize: compact ? 11.5 : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// A one-cell external destination in Home's 3-column grid.
class HomeLinkTile extends StatelessWidget {
  const HomeLinkTile({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    required this.height,
    required this.color,
    required this.foreground,
    required this.onTap,
  });

  final IconData? icon;
  final Widget? leading;
  final String label;
  final double height;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    assert(icon != null || leading != null);
    final compact = height < 90;
    return CrowdTile(
      color: color,
      height: height,
      padding: compact ? CrowdTokens.s8 : CrowdTokens.s12,
      semanticLabel: label,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          homeTileIcon(
            leading ?? Icon(icon, size: compact ? 20 : 24, color: foreground),
            compact: compact,
          ),
          SizedBox(height: compact ? 2 : CrowdTokens.s4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: CrowdTokens.optionLabel.copyWith(
              color: foreground,
              fontSize: compact ? 11.5 : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// The official Instagram glyph reduced to its monochrome geometry.
class InstagramMark extends StatelessWidget {
  const InstagramMark({super.key, required this.color, this.size = 24});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _InstagramMarkPainter(color)),
  );
}

class _InstagramMarkPainter extends CustomPainter {
  const _InstagramMarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn inside the same 2-in-24 inset a Material icon keeps, with a 2 dp
    // stroke at 24: filling the whole box made it read a size larger than the
    // globe beside it.
    final box = (Offset.zero & size).deflate(size.shortestSide / 12);
    final s = box.shortestSide;
    final stroke = s * 0.1;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        box.deflate(stroke / 2),
        Radius.circular(s * 0.25),
      ),
      paint,
    );
    canvas.drawCircle(box.center, s * 0.22, paint);
    canvas.drawCircle(
      Offset(box.left + box.width * 0.73, box.top + box.height * 0.27),
      s * 0.055,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_InstagramMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// A two-by-two block of show photos on Home.
///
/// Each photo covers the block: it is scaled to fill it and whatever falls
/// outside is cropped, never squeezed. Swiping only browses; tapping commits
/// Flow. The page advances slowly on its own so Home has life before the user
/// touches it, while Reduce Motion leaves it still.
class HomeEffectCarousel extends StatefulWidget {
  const HomeEffectCarousel({
    super.key,
    required this.height,
    required this.onSelected,
  });

  final double height;
  final ValueChanged<EffectStyle> onSelected;

  @override
  State<HomeEffectCarousel> createState() => _HomeEffectCarouselState();
}

class _HomeEffectCarouselState extends State<HomeEffectCarousel> {
  static const _slides = [
    'assets/images/carousel/slide_1.jpg',
    'assets/images/carousel/slide_2.jpg',
    'assets/images/carousel/slide_3.jpg',
  ];
  static final _pageCount = _slides.length;

  /// A light matte print finish, so club photos sit among Home's matte tones
  /// without turning muddy: saturation down to 75 %, contrast down to 90 %,
  /// and the blacks lifted slightly warm (offsets R 21, G 19, B 15 of 255).
  /// The earlier 55 % / 80 % pass read grey-brown on the phone.
  static const _matte = ColorFilter.matrix([
    0.7228, 0.1609, 0.0162, 0, 21, //
    0.0478, 0.8359, 0.0162, 0, 19, //
    0.0478, 0.1609, 0.6912, 0, 15, //
    0, 0, 0, 1, 0, //
  ]);

  final PageController _pages = PageController();
  Timer? _advance;
  int _page = 0;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.of(context).disableAnimations;
    _syncMotion();
  }

  void _syncMotion() {
    _advance?.cancel();
    if (_reduceMotion) return;
    _advance = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!mounted || !_pages.hasClients) return;
      _pages.animateToPage(
        (_page + 1) % _pageCount,
        duration: CrowdTokens.medium,
        curve: CrowdTokens.enter,
      );
    });
  }

  @override
  void dispose() {
    _advance?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Semantics(
      label: AppLocalizations.of(context).effectFlow,
      button: true,
      child: SizedBox(
        height: widget.height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(CrowdTokens.r12),
          child: Stack(
            children: [
              PageView.builder(
                controller: _pages,
                itemCount: _pageCount,
                onPageChanged: (page) => setState(() => _page = page),
                itemBuilder: (context, index) => GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onSelected(EffectStyle.flow);
                  },
                  child: ColorFiltered(
                    colorFilter: _matte,
                    child: Image.asset(
                      _slides[index],
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      // A photo decoding a frame late should not flash the
                      // canvas through the rounded block.
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
              Positioned(
                right: CrowdTokens.s12,
                bottom: CrowdTokens.s12,
                child: IgnorePointer(
                  child: Row(
                    children: [
                      for (var i = 0; i < _pageCount; i++)
                        AnimatedContainer(
                          duration: CrowdTokens.fast,
                          width: i == _page ? 16 : 5,
                          height: 5,
                          margin: const EdgeInsets.only(left: CrowdTokens.s4),
                          decoration: BoxDecoration(
                            color: t.onHero.withValues(
                              alpha: i == _page ? 1 : 0.45,
                            ),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The beta opt-in: the toggle on the same line as what it toggles, and one line
/// under it naming everything the app would then send.
///
/// The whole card is the target, not just the pill — at this size aiming for a
/// 46 dp switch is the only fiddly touch on Home, and the copy beside it already
/// says what the tap does.
///
/// The only Home card without a fixed height. The disclosure is the point of the
/// card — clipping a line of it at a large text scale would be worse than the
/// card growing — so it sizes to its own copy, and [minHeight] is a floor it is
/// stretched to rather than a height it is cut to.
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

  /// The card's last line, under the info rows.
  final Widget? footer;

  final String title;

  /// A short paragraph under the title: what the programme is, before the
  /// lines that say what it does.
  final String? body;

  /// One icon and one short line per kind of data that leaves the phone, in
  /// display order. The icon carries the meaning; the line only names it.
  final List<(IconData, String)> info;

  final Color color;
  final Color foreground;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// The expanded sheet's share for this card. The copy is centred in whatever
  /// is left over; 0 leaves the card sized to its copy, as it is at rest.
  final double minHeight;

  static bool _isPrivacyItem(IconData icon) =>
      icon == Icons.mic_off_outlined || icon == Icons.lock_outline_rounded;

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

    return Semantics(
      toggled: value,
      button: true,
      label: [title, for (final (_, line) in info) line].join('. '),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onChanged(!value);
        },
        child: AnimatedContainer(
          duration: CrowdTokens.fast,
          curve: CrowdTokens.standard,
          width: double.infinity,
          constraints: BoxConstraints(minHeight: minHeight),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(CrowdTokens.r12),
            border: Border.all(
              color: foreground.withValues(alpha: value ? 0.22 : 0.09),
            ),
          ),
          child: CustomPaint(
            painter: _BetaGlowPainter(
              color: foreground.withValues(alpha: value ? 0.06 : 0.025),
            ),
            child: Padding(
              padding: const EdgeInsets.all(CrowdTokens.s16),
              // Centred rather than top-aligned: on the expanded sheet the card
              // is two units tall whatever its copy is, and a toggle row pinned
              // to the top of that with the bullets trailing off reads as a
              // card that failed to fill itself.
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: foreground.withValues(
                              alpha: value ? 0.16 : 0.10,
                            ),
                            borderRadius: BorderRadius.circular(
                              CrowdTokens.r8,
                            ),
                          ),
                          child: Icon(
                            value
                                ? Icons.auto_awesome_rounded
                                : Icons.auto_awesome_outlined,
                            size: 19,
                            color: foreground,
                          ),
                        ),
                        const SizedBox(width: CrowdTokens.s12),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: CrowdTokens.optionLabel.copyWith(
                              color: foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: CrowdTokens.s16),
                        CrowdToggle(
                          value: value,
                          foreground: foreground,
                          knob: color,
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
                    if (regularInfo.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: CrowdTokens.s8),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: CrowdTokens.s12,
                            vertical: CrowdTokens.s8,
                          ),
                          decoration: BoxDecoration(
                            color: foreground.withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(
                              CrowdTokens.r8,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final (i, (icon, line))
                                  in regularInfo.indexed)
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: i == 0 ? 0 : CrowdTokens.s8,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          color: foreground.withValues(
                                            alpha: 0.10,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Icon(
                                          icon,
                                          size: 14,
                                          color: foreground.withValues(
                                            alpha: 0.9,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: CrowdTokens.s8),
                                      Expanded(
                                        child: Text(
                                          line,
                                                                                    style: CrowdTokens.tileMeta.copyWith(
                                            color: foreground.withValues(
                                              alpha: 0.88,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    for (final (icon, line) in privacyInfo)
                      Padding(
                        padding: const EdgeInsets.only(top: CrowdTokens.s8),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: CrowdTokens.s12,
                            vertical: CrowdTokens.s8,
                          ),
                          decoration: BoxDecoration(
                            color: foreground.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(
                              CrowdTokens.r8,
                            ),
                            border: Border.all(
                              color: foreground.withValues(alpha: 0.18),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: foreground.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Icon(
                                  icon,
                                  size: 14,
                                  color: foreground,
                                ),
                              ),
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
          ),
        ),
      ),
    );
  }
}

/// Subtle concentric rings radiating from the top-right toggle corner of
/// [BetaTile], giving the card visual depth without hurting text contrast.
class _BetaGlowPainter extends CustomPainter {
  const _BetaGlowPainter({required this.color});

  final Color color;

  static const List<double> _radii = [44, 78, 120];

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width - 36, 32);
    final paint = Paint()..color = color;
    for (final r in _radii.reversed) {
      canvas.drawCircle(centre, r, paint);
    }
  }

  @override
  bool shouldRepaint(_BetaGlowPainter old) => old.color != color;
}

/// A toggle's state, drawn from the two colours of whatever holds it.
///
/// Indicator only — the card or row around it takes the tap, so this widget has
/// no gesture of its own and needs no touch-target padding.
///
/// `Switch.adaptive` brings its own palette and its own ~40 dp of slop, both of
/// which fight a card this size — and on iOS it would be a third visual language
/// on the same screen. This is the same pill in the card's cream, with the knob
/// punched out of the card itself.
class CrowdToggle extends StatelessWidget {
  const CrowdToggle({
    super.key,
    required this.value,
    required this.foreground,
    required this.knob,
  });

  final bool value;
  final Color foreground;

  /// The card's fill: the knob is a hole in the track, not an object on it.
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

/// The tile that opens the camera scanner: a third of the primary row.
///
/// Carries no copy: the glyph is unambiguous, and dropping the label is what
/// lets the tile take a third of the row and hand the other two to
/// [NearbyTile], whose two lines of text actually need them. The label survives
/// as the accessibility name.
class QrTile extends StatelessWidget {
  const QrTile({
    super.key,
    required this.label,
    required this.height,
    required this.onTap,
  });

  final String label;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return CrowdTile(
      color: t.accentQr,
      height: height,
      // Tighter than the other cards: the glyph is the whole card, and a 12 dp
      // inset left it floating in a card two thirds of which is already empty.
      padding: CrowdTokens.s12,
      semanticLabel: label,
      onTap: onTap,
      // `SizedBox.expand`, not a bare `Center`: under loose constraints a
      // FittedBox only ever shrinks its child, so the glyph stayed at its
      // declared 40 dp in the middle of a card twice that tall. Expanded, the
      // box is the padded card and the glyph is scaled up to fill it — square,
      // and centred on both axes because the card's padding is even.
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.contain,
          child: Icon(
            Icons.qr_code_scanner_rounded,
            size: 40,
            color: t.onAccentQr,
          ),
        ),
      ),
    );
  }
}

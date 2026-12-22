import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../common/models.dart';

/// The hero's backdrop: one still concert photo per app launch that melts into
/// the ground colour.
///
/// [heroHeight] is where the first card starts; the photo ends a little under
/// it and the ground is solid by then. [progress] (0 at rest, 1 expanded) and
/// [offset], how far the first card has risen, follow the scroll: the ground
/// rises with the cards and slowly covers the photo and [child].
class HeroBackground extends StatefulWidget {
  const HeroBackground({
    super.key,
    required this.color,
    this.glow,
    required this.heroHeight,
    this.topInset = 0,
    this.progress = 0,
    this.offset = 0,
    this.photoIndex = 0,
    this.child,
  });

  final Color color;

  /// What the ground turns into at the foot of the screen; [color] if null.
  final Color? glow;
  final double heroHeight;
  final double topInset;
  final double progress;
  final double offset;

  /// Index into [photos] for this app launch (static, no pan/zoom or cycling).
  final int photoIndex;

  /// Stands still over the photo, in the hero's box (the headline).
  final Widget? child;

  /// How far the ground fades in above the first card while it rises.
  static const double _coverFade = 120;

  static const List<AssetImage> photos = [
    AssetImage('assets/images/carousel/slide_3.jpg'),
    AssetImage('assets/images/carousel/slide_2.jpg'),
    AssetImage('assets/images/carousel/slide_1.jpg'),
  ];

  /// Which photos suit which palette: indexes into [photos], tried in turn from
  /// one launch to the next. To add a photo, append it to [photos] and list its
  /// index under the palettes it matches; a palette missing here gets
  /// [_neutralPhotos].
  static const Map<ColorPalette, List<int>> _photosByPalette = {
    ColorPalette.nature: [2], // Ember: red room.
    ColorPalette.coral: [2], // Crimson: red room.
    ColorPalette.opulence: [1], // Amber + royal blue: blue room.
    ColorPalette.tenderness: [0], // Cyan + magenta: icy light columns.
  };

  /// The coolest, least coloured photo: the least clash with a palette that has
  /// no photo of its own yet (yellow/violet, lime/lavender, mint/berry, custom).
  static const List<int> _neutralPhotos = [0];

  static const _launchPrefKey = 'home_hero_photo_index';
  static int? _launch;

  /// Counts launches (stored), once per process: the photo for a palette
  /// rotates through that palette's list from one launch to the next.
  static int launchCount(SharedPreferences prefs) {
    final cached = _launch;
    if (cached != null) return cached;
    final saved = prefs.getInt(_launchPrefKey);
    final next = saved == null ? 0 : (saved + 1) % 1000;
    _launch = next;
    unawaited(prefs.setInt(_launchPrefKey, next));
    return next;
  }

  /// Decodes every Home photo into the image cache, before the first frame, so
  /// nothing pops in a few frames late. Needs no BuildContext: the photos
  /// are plain assets, so the cache key is the same one the widgets resolve.
  /// Never throws; waits at most [limit].
  static Future<void> warm({
    Duration limit = const Duration(milliseconds: 400),
  }) async {
    Future<void> decode(ImageProvider photo) {
      final done = Completer<void>();
      final stream = photo.resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (_, _) {
          if (!done.isCompleted) done.complete();
          stream.removeListener(listener);
        },
        onError: (_, _) {
          if (!done.isCompleted) done.complete();
          stream.removeListener(listener);
        },
      );
      stream.addListener(listener);
      return done.future;
    }

    try {
      await Future.wait(photos.map(decode)).timeout(limit);
    } catch (_) {}
  }

  /// The photo for [palette] on this launch ([launch] counts launches).
  static int photoIndexFor(ColorPalette palette, int launch) {
    final list = _photosByPalette[palette] ?? _neutralPhotos;
    return list[launch.abs() % list.length];
  }

  @override
  State<HeroBackground> createState() => _HeroBackgroundState();
}

class _HeroBackgroundState extends State<HeroBackground> {
  int get _resolvedIndex =>
      widget.photoIndex.abs() % HeroBackground.photos.length;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    precacheImage(HeroBackground.photos[_resolvedIndex], context);
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.color;
    final hero = widget.heroHeight;
    final visible = 1 - widget.progress;
    final fade = math.min(HeroBackground._coverFade, widget.offset);
    Color veil(double a) => bg.withValues(alpha: a);

    return ClipRect(
      child: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: bg)),
          if (visible > 0)
            Positioned(
              left: 0,
              right: 0,
              top: -0.15 * hero - 0.3 * widget.offset,
              height: 1.3 * hero,
              child: Opacity(
                opacity: visible,
                child: ClipRect(
                  child: Image(
                    key: ValueKey(_resolvedIndex),
                    image: HeroBackground.photos[_resolvedIndex],
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                    // Fades in over the ground, which is the launch screen's
                    // dark: the hand-over from the static OS splash.
                    frameBuilder: (context, child, frame, sync) =>
                        AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOut,
                          child: child,
                        ),
                    // The photo's blacks become the ground colour, so it sits in
                    // the palette instead of on top of it.
                    color: widget.color,
                    colorBlendMode: BlendMode.lighten,
                  ),
                ),
              ),
            ),
          // Holds the status bar and the wordmark over a bright photo.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: widget.topInset + 104,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.4, 1],
                  colors: [veil(0.86), veil(0)],
                ),
              ),
            ),
          ),
          // Eased rather than linear: a two-stop fade showed its own edge.
          Positioned(
            left: 0,
            right: 0,
            top: -widget.offset,
            height: math.max(1, 1.3 * hero),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [
                    for (final s in const [
                      0.373,
                      0.482,
                      0.603,
                      0.724,
                      0.844,
                      0.932,
                      0.987,
                    ])
                      s / 1.3,
                  ],
                  colors: [
                    for (final a in const [
                      0.0,
                      0.10,
                      0.34,
                      0.66,
                      0.88,
                      0.97,
                      1.0,
                    ])
                      veil(a),
                  ],
                ),
              ),
            ),
          ),
          if (widget.child case final child? when visible > 0)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: hero,
              child: Opacity(opacity: visible, child: child),
            ),
          // The rising ground, over everything and down to the screen's end:
          // no photo or headline between or under the cards at any point of
          // the drag. At rest it starts at the first card; its soft edge grows
          // out above the card as that rises.
          Positioned(
            left: 0,
            right: 0,
            top: hero - widget.offset - fade,
            bottom: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: fade,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.35, 0.75, 1],
                        colors: [veil(0), veil(0.25), veil(0.85), bg],
                      ),
                    ),
                  ),
                ),
                // Under the cards the ground warms slightly towards the foot
                // of the screen.
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [bg, widget.glow ?? bg],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

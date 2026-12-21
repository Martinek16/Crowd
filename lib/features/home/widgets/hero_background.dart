import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'home_loop.dart';

/// The hero's backdrop: concert photos that cross-fade slowly and melt into the
/// ground colour. They stand in for the looping video that ships later.
///
/// [heroHeight] is where the first card starts; the photos end a little under
/// it and the ground is solid by then. [progress] (0 at rest, 1 expanded) and
/// [offset], how far the first card has risen, follow the scroll: the ground
/// rises with the cards and slowly covers the photos and [child].
class HeroBackground extends StatefulWidget {
  const HeroBackground({
    super.key,
    required this.color,
    required this.heroHeight,
    this.topInset = 0,
    this.progress = 0,
    this.offset = 0,
    this.child,
  });

  final Color color;
  final double heroHeight;
  final double topInset;
  final double progress;
  final double offset;

  /// Stands still over the photos, in the hero's box (the headline).
  final Widget? child;

  /// How far the ground fades in above the first card while it rises.
  static const double _coverFade = 120;

  static const List<AssetImage> photos = [
    AssetImage('assets/images/carousel/slide_3.jpg'),
    AssetImage('assets/images/carousel/slide_2.jpg'),
    AssetImage('assets/images/carousel/slide_1.jpg'),
  ];

  @override
  State<HeroBackground> createState() => _HeroBackgroundState();
}

class _HeroBackgroundState extends State<HeroBackground>
    with SingleTickerProviderStateMixin, HomeLoop {
  /// One photo's turn. Three turns repeat three times per loop.
  static const double _turn = HomeLoop.period / 9;
  static const double _fade = 1.6;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final photo in HeroBackground.photos) {
      precacheImage(photo, context);
    }
  }

  Widget _photo(int turn, double age, double opacity) {
    final i = turn % HeroBackground.photos.length;
    return Positioned.fill(
      key: ValueKey(i),
      // Not Image.opacity: next to a colour filter it fades the photo to the
      // ground colour instead of to what is under it.
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: 1.02 + 0.012 * age,
          child: Image(
            image: HeroBackground.photos[i],
            fit: BoxFit.cover,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            // The photo's blacks become the ground colour, so it sits in the
            // palette instead of on top of it.
            color: widget.color,
            colorBlendMode: BlendMode.lighten,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    syncLoop();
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
                  child: AnimatedBuilder(
                    animation: loop,
                    builder: (context, _) {
                      final turn = seconds ~/ _turn;
                      final age = seconds - turn * _turn;
                      final out = 1 - age / _fade;
                      return Stack(
                        children: [
                          _photo(turn, age, 1),
                          // The one before it, still fading out on top.
                          if (loop.isAnimating && out > 0)
                            _photo(turn + 2, _turn + age, out),
                        ],
                      );
                    },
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
                Expanded(child: ColoredBox(color: bg)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

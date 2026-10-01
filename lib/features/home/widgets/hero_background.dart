import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../../../common/crowd_tokens.dart';

/// The hero's backdrop: three blurred colour blobs over a near-black base,
/// with the bottom half faded back to that base.
///
/// The blobs are the three primary cards' own accents, read from the tokens:
/// the hero then glows in the colours of the cards under it, in either
/// palette, instead of in a palette of its own (owner, 2026-09-29).
///
/// A widget of its own rather than a decoration inside [HomeHero], because it
/// is the slot the looping video takes later: everything above it already
/// assumes a dark backdrop, so the swap is one line and no colour work.
///
/// The blobs are drawn as flat circles inside one [ImageFiltered] layer rather
/// than as three radial gradients: one blur pass for the whole stack is
/// cheaper than three shaders, and at sigma 70 the circles' edges are gone
/// either way.
///
/// Still, not drifting (owner, 2026-09-29): Home carries no decorative motion.
/// A still layer is also painted once and cached by the [RepaintBoundary].
class HeroBackground extends StatelessWidget {
  const HeroBackground({super.key});

  /// Blur applied to the whole blob layer.
  static const double sigma = 70;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: t.heroBg),
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.decal,
            ),
            child: CustomPaint(
              painter: _BlobPainter([t.accentStart, t.accentJoin, t.accentQr]),
            ),
          ),
          // The headline sits on the bottom third of the slab, so the bottom
          // third has to be the base colour whatever the blobs are doing.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [t.heroBg.withValues(alpha: 0), t.heroBg],
                stops: const [0.5, 0.8],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One blob: how strong it is, where it sits and how big it is. Its colour is
/// the accent at the same index in [_BlobPainter.colors].
class _Blob {
  const _Blob({
    required this.alpha,
    required this.center,
    required this.radius,
  });

  final double alpha;

  /// Position as a fraction of the hero's box.
  final Offset center;

  /// Radius as a fraction of the hero's width.
  final double radius;
}

const List<_Blob> _blobs = [
  // Top-left, the largest: Start's red, the one the wordmark sits on.
  _Blob(alpha: 0.50, center: Offset(0.18, 0.22), radius: 0.40),
  // Right, mid-height: Join's green.
  _Blob(alpha: 0.45, center: Offset(0.92, 0.48), radius: 0.34),
  // The small one, upper right of centre: the QR amber. The faintest of the
  // three — it is the lightest accent and at full strength it took the eye off
  // the headline.
  _Blob(alpha: 0.30, center: Offset(0.62, 0.30), radius: 0.20),
];

class _BlobPainter extends CustomPainter {
  const _BlobPainter(this.colors);

  /// One per [_blobs] entry, in order.
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, b) in _blobs.indexed) {
      canvas.drawCircle(
        Offset(b.center.dx * size.width, b.center.dy * size.height),
        b.radius * size.width,
        Paint()..color = colors[i].withValues(alpha: b.alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) => !listEquals(old.colors, colors);
}

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../../../common/crowd_tokens.dart';

/// The hero's backdrop: three blurred colour blobs drifting over a near-black
/// base, with the bottom half faded back to that base.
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
/// Motion is one controller and one sine per blob. There is no randomness and
/// no per-frame allocation, so the loop cannot drift or flicker — at
/// [_loop] it is also slow enough that a phone renders it at a fraction of a
/// pixel per frame.
class HeroBackground extends StatefulWidget {
  const HeroBackground({super.key});

  /// One full drift cycle. Long on purpose: the backdrop must read as still
  /// when looked at and as alive when not.
  static const Duration loop = Duration(seconds: 28);

  /// Drift amplitude, as a fraction of the hero's own box.
  static const double amplitude = 0.10;

  /// Blur applied to the whole blob layer.
  static const double sigma = 70;

  @override
  State<HeroBackground> createState() => _HeroBackgroundState();
}

class _HeroBackgroundState extends State<HeroBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: HeroBackground.loop,
  );

  /// Reduce motion: the same painting, frozen at phase 0. The blobs are the
  /// hero's colour, not its animation, so they stay.
  ///
  /// Read in [didChangeDependencies], which is the one place outside `build`
  /// where a dependency on an inherited widget may be registered — and the
  /// controller is started and stopped there too, so `build` has no side
  /// effect of its own.
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.of(context).disableAnimations;
    if (_still) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final still = _still;

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: t.heroBg),
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: HeroBackground.sigma,
              sigmaY: HeroBackground.sigma,
              tileMode: TileMode.decal,
            ),
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) =>
                  CustomPaint(painter: _BlobPainter(still ? 0 : _c.value)),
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

/// One blob: where it sits, how big it is, and how it drifts.
///
/// [phase] offsets the blob's own sine so the three never move as a block, and
/// [driftX]/[driftY] are the axes it travels on — a circle for one, a diagonal
/// for the others, which is what stops the group from reading as a rotation.
class _Blob {
  const _Blob({
    required this.color,
    required this.alpha,
    required this.center,
    required this.radius,
    required this.phase,
    required this.driftX,
    required this.driftY,
  });

  final Color color;
  final double alpha;

  /// Position as a fraction of the hero's box.
  final Offset center;

  /// Radius as a fraction of the hero's width.
  final double radius;

  final double phase;
  final double driftX;
  final double driftY;
}

const List<_Blob> _blobs = [
  // Top-left, the largest: the one the wordmark sits on.
  _Blob(
    color: Color(0xFF334B89),
    alpha: 0.55,
    center: Offset(0.18, 0.22),
    radius: 0.40,
    phase: 0,
    driftX: 1,
    driftY: 0.6,
  ),
  // Right, mid-height.
  _Blob(
    color: Color(0xFF602238),
    alpha: 0.50,
    center: Offset(0.92, 0.48),
    radius: 0.34,
    phase: 0.37,
    driftX: -0.7,
    driftY: 1,
  ),
  // The small cyan accent, upper right of centre. The faintest of the three:
  // it is the only cold colour on Home and at full strength it took the eye
  // off the headline.
  _Blob(
    color: Color(0xFF0F95B0),
    alpha: 0.30,
    center: Offset(0.62, 0.30),
    radius: 0.20,
    phase: 0.71,
    driftX: 0.8,
    driftY: -0.9,
  ),
];

class _BlobPainter extends CustomPainter {
  const _BlobPainter(this.t);

  /// Loop position, 0..1.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final amp = HeroBackground.amplitude;
    for (final b in _blobs) {
      final a = (t + b.phase) * 2 * math.pi;
      final dx = math.sin(a) * b.driftX * amp * size.width;
      final dy = math.cos(a) * b.driftY * amp * size.height;
      canvas.drawCircle(
        Offset(b.center.dx * size.width + dx, b.center.dy * size.height + dy),
        b.radius * size.width,
        Paint()..color = b.color.withValues(alpha: b.alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) => old.t != t;
}

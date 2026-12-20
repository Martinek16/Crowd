import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'home_loop.dart';
import 'home_palette.dart';

/// The Start card's texture: a crowd of phones, seen as small panes of light
/// on the card's own colour. A slow ring of light leaves the play button and
/// the phones it passes light up, which is what the button does.
class HomeWave extends StatefulWidget {
  const HomeWave({super.key, required this.origin});

  /// Centre of the play button, measured from the card's bottom right corner.
  final Offset origin;

  @override
  State<HomeWave> createState() => _HomeWaveState();
}

class _HomeWaveState extends State<HomeWave>
    with SingleTickerProviderStateMixin, HomeLoop {
  @override
  Widget build(BuildContext context) {
    syncLoop();
    return RepaintBoundary(
      child: CustomPaint(
        painter: _CrowdPainter(loop, () => seconds, widget.origin),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _CrowdPainter extends CustomPainter {
  _CrowdPainter(Animation<double> loop, this.seconds, this.origin)
    : super(repaint: loop);

  final double Function() seconds;
  final Offset origin;

  static const double _w = 10, _h = 18, _stepX = 20, _stepY = 27;

  /// Dark phones stay just visible; the ring adds the rest.
  static const double _rest = 0.09, _lit = 0.28;

  /// Seconds between rings (a whole number per loop), the ring's speed in dp
  /// per second, and how long a phone takes to go dark again.
  static const double _every = 4, _speed = 150, _fade = 0.9;

  @override
  void paint(Canvas canvas, Size size) {
    final s = seconds() + 1.2;
    final centre = Offset(size.width - origin.dx, size.height - origin.dy);
    final paint = Paint();
    // Laid out from the button, so the crowd stands still while the card
    // changes height.
    final rows = (centre.dy / _stepY).ceil();
    for (var r = -2; r <= rows; r++) {
      final y = centre.dy - r * _stepY;
      final shift = r.isOdd ? _stepX / 2 : 0.0;
      for (var x = centre.dx + shift + 3 * _stepX; x > -_w; x -= _stepX) {
        final phone = Offset(x, y);
        final age = (s - (phone - centre).distance / _speed) % _every;
        // A short rise ahead of the ring, then a long fall.
        final glow = age > _every - 0.25
            ? 1 - (_every - age) / 0.25
            : math.exp(-age / _fade);
        paint.color = HomePalette.ink.withValues(
          alpha: _rest + _lit * glow * glow,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: phone, width: _w, height: _h),
            const Radius.circular(3),
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CrowdPainter old) => old.origin != origin;
}

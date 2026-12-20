import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'home_loop.dart';

/// The Start card's picture: a sound wave. Each beat starts in the middle and
/// runs out to both edges.
class HomeWave extends StatefulWidget {
  const HomeWave({super.key, required this.color});

  final Color color;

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
        painter: _WavePainter(loop, () => seconds, widget.color),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(Animation<double> loop, this.seconds, this.color)
    : super(repaint: loop);

  final double Function() seconds;
  final Color color;

  static const double _inset = 22, _bar = 5, _pitch = 11;

  /// Seconds between beats (a whole number per loop), and how long one takes
  /// to reach the edge.
  static const double _beat = 0.75, _travel = 0.45;

  /// 0..1: a soft rise, then a longer fall.
  /// The rise starts where the fall ended, so the beat has no step.
  static double _pulse(double age) => age < 0.14
      ? _tail + (1 - _tail) * age / 0.14
      : math.exp(-3.4 * (age - 0.14));
  static final double _tail = math.exp(-3.4 * 0.86);

  @override
  void paint(Canvas canvas, Size size) {
    final s = seconds();
    // Odd, so one bar stands in the middle.
    final side = ((size.width - 2 * _inset - _bar) / _pitch / 2).floor();
    if (side < 1) return;
    final centre = size.height * 0.31;
    final reach = size.height * 0.2;
    final points = Float32List((2 * side + 1) * 4);
    for (var i = -side; i <= side; i++) {
      final d = i.abs() / side;
      // Uneven bars read as sound; a smooth outline reads as a hill.
      final own = 0.55 + 0.45 * math.sin(i * 2.3 + 1.2).abs();
      final pulse = _pulse(((s - d * _travel) / _beat) % 1);
      final half = reach * (1 - 0.72 * d * d) * own * (0.3 + 0.7 * pulse);
      final x = size.width / 2 + i * _pitch;
      final k = (i + side) * 4;
      points[k] = points[k + 2] = x;
      points[k + 1] = centre - half;
      points[k + 3] = centre + half;
    }
    canvas.drawRawPoints(
      ui.PointMode.lines,
      points,
      Paint()
        ..color = color
        ..strokeWidth = _bar
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color;
}

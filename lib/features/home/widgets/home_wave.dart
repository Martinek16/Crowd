import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'home_loop.dart';

/// The Start card's backdrop: a field of dots that swells on a slow beat.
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

class _Dot {
  const _Dot(this.x, this.u, this.z, this.env);
  final double x, u, z, env;
}

/// Dots sharing one size and opacity, so a frame is a few dozen point batches
/// instead of 1500 circles. Only `y` changes between frames.
class _Batch {
  _Batch(this.radius, this.alpha, this.dots)
    : points = Float32List(dots.length * 2);
  final double radius, alpha;
  final List<_Dot> dots;
  final Float32List points;
}

class _WavePainter extends CustomPainter {
  _WavePainter(Animation<double> loop, this.seconds, this.color)
    : super(repaint: loop);

  final double Function() seconds;
  final Color color;

  // The field is laid out in this box and scaled to the card.
  static const double _w = 358, _h = 237;
  static const int _rows = 26, _cols = 58;
  static const double _tau = 2 * math.pi;

  static final List<_Batch> _batches = _layout();

  static List<_Batch> _layout() {
    final groups = <(int, int), List<_Dot>>{};
    for (var j = 0; j < _rows; j++) {
      final z = j / (_rows - 1);
      for (var i = 0; i < _cols; i++) {
        final u = i / (_cols - 1) - 0.5;
        final x = _w / 2 + u * 400 * (0.52 + 0.62 * z);
        if (x < -2 || x > _w + 2) continue;
        final env = math.exp(-math.pow(u * 2.5, 2)).toDouble();
        final radius = (0.525 + 0.975 * z) * (0.75 + 0.2 * env);
        final floor = 46 + z * 75 + (1 - env) * 13;
        final alpha =
            (0.35 + 0.65 * env) *
            (0.4 + 0.6 * z) *
            ((148 - floor) / 25).clamp(0.0, 1.0);
        final key = ((radius * 6).round(), (alpha * 10).round());
        if (key.$2 == 0) continue;
        groups.putIfAbsent(key, () => []).add(_Dot(x, u, z, env));
      }
    }
    return [
      for (final MapEntry(:key, :value) in groups.entries)
        _Batch(key.$1 / 6, key.$2 / 10, value),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = seconds();
    final sx = size.width / _w, sy = size.height / _h;
    final beat = math.exp(-3.2 * ((s * 2) % 1));
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (final b in _batches) {
      for (var i = 0; i < b.dots.length; i++) {
        final d = b.dots[i];
        final h =
            math.sin(d.u * 7 + s * _tau * 7 / HomeLoop.period + d.z * 2.2) *
                0.55 +
            math.sin(d.u * 13 - s * _tau * 4 / HomeLoop.period + d.z * 4.5) *
                0.3;
        final y =
            46 +
            d.z * 75 -
            (h * 0.5 + 0.55) * d.env * (42 + 6 * beat) +
            (1 - d.env) * 13;
        b.points[2 * i] = d.x * sx;
        b.points[2 * i + 1] = y * sy;
      }
      paint
        ..color = color.withValues(alpha: b.alpha)
        ..strokeWidth = 2 * b.radius * sx;
      canvas.drawRawPoints(ui.PointMode.points, b.points, paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color;
}

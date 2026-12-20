import 'package:flutter/material.dart';

/// Uniform 1×1 tool tile icon styles (24×24 grid, 2 px inset,
/// 1.6 px stroke, `StrokeCap.round`, `StrokeJoin.round`, no fills).
enum HomeToolIconKind { audio, settings, follow, website, feedback }

class HomeToolIcon extends StatelessWidget {
  const HomeToolIcon({
    super.key,
    required this.kind,
    required this.color,
    this.size = 24.0,
  });

  final HomeToolIconKind kind;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _HomeToolIconPainter(kind: kind, color: color),
      ),
    );
  }
}

class _HomeToolIconPainter extends CustomPainter {
  const _HomeToolIconPainter({required this.kind, required this.color});

  final HomeToolIconKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24.0;
    canvas.save();
    canvas.scale(scale, scale);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    switch (kind) {
      case HomeToolIconKind.audio:
        // 5 rhythmic sound bars inside 2..22 bounds
        const xs = [4.0, 8.0, 12.0, 16.0, 20.0];
        const halfH = [3.0, 6.0, 8.5, 5.0, 3.0];
        for (var i = 0; i < xs.length; i++) {
          canvas.drawLine(
            Offset(xs[i], 12.0 - halfH[i]),
            Offset(xs[i], 12.0 + halfH[i]),
            paint,
          );
        }
      case HomeToolIconKind.settings:
        // Minimalist hardware sliders (two horizontal rails + two circular knobs)
        canvas.drawLine(const Offset(3.5, 8.0), const Offset(13.0, 8.0), paint);
        canvas.drawLine(
          const Offset(18.0, 8.0),
          const Offset(20.5, 8.0),
          paint,
        );
        canvas.drawCircle(const Offset(15.5, 8.0), 2.5, paint);

        canvas.drawLine(
          const Offset(3.5, 16.0),
          const Offset(6.0, 16.0),
          paint,
        );
        canvas.drawLine(
          const Offset(11.0, 16.0),
          const Offset(20.5, 16.0),
          paint,
        );
        canvas.drawCircle(const Offset(8.5, 16.0), 2.5, paint);
      case HomeToolIconKind.follow:
        // The Instagram mark: rounded square, lens, dot.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(3.5, 3.5, 20.5, 20.5),
            const Radius.circular(4.5),
          ),
          paint,
        );
        canvas.drawCircle(const Offset(12.0, 12.0), 3.8, paint);
        canvas.drawCircle(const Offset(17.0, 7.0), 1.0, Paint()..color = color);
      case HomeToolIconKind.website:
        // Clean geometric globe: outer circle, equator, meridian ellipse
        canvas.drawCircle(const Offset(12.0, 12.0), 8.5, paint);
        canvas.drawLine(
          const Offset(3.8, 12.0),
          const Offset(20.2, 12.0),
          paint,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(12.0, 12.0),
            width: 8.2,
            height: 17.0,
          ),
          paint,
        );
      case HomeToolIconKind.feedback:
        // Flag on a pole
        canvas.drawPath(
          Path()
            ..moveTo(6.0, 20.5)
            ..lineTo(6.0, 4.0)
            ..moveTo(6.0, 4.5)
            ..lineTo(17.5, 4.5)
            ..lineTo(15.0, 8.7)
            ..lineTo(17.5, 13.0)
            ..lineTo(6.0, 13.0),
          paint,
        );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_HomeToolIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}

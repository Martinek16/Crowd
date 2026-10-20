import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Interactive Apple-grade circular progress indicator for Hold-to-Exit.
///
/// Displayed when the user presses and holds their finger on the visualizer
/// screen to cleanly exit. Progress fills clockwise from 12 o'clock.
class HoldToExitIndicator extends StatelessWidget {
  final double progress; // 0.0 to 1.0
  final bool visible;
  final String label;

  const HoldToExitIndicator({
    super.key,
    required this.progress,
    required this.visible,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final clampedProgress = progress.clamp(0.0, 1.0);
    return IgnorePointer(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 140),
        opacity: visible && clampedProgress > 0.01 ? 1.0 : 0.0,
        curve: Curves.easeOutCubic,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 76,
                height: 76,
                child: CustomPaint(
                  painter: _HoldRingPainter(progress: clampedProgress),
                  child: const Center(
                    child: Icon(
                      Icons.power_settings_new_rounded,
                      size: 28,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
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

class _HoldRingPainter extends CustomPainter {
  final double progress;

  _HoldRingPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - 8) / 2;

    // Background disc
    final bgDiscPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.55)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius + 4, bgDiscPaint);

    // Track circle
    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;
    canvas.drawCircle(center, radius, trackPaint);

    // Progress arc
    if (progress > 0.001) {
      final progressPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4.0;

      final sweepAngle = 2 * math.pi * progress;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweepAngle,
        false,
        progressPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_HoldRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

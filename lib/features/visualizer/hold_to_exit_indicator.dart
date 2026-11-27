import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../common/crowd_tokens.dart';
import 'visualizer_overlay_theme.dart';

/// Circular progress indicator for Hold-to-Exit on VisualizerScreen.
///
/// Progress fills clockwise from 12 o'clock using [VisualizerOverlayTheme].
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
    return Semantics(
      label: label,
      liveRegion: visible,
      child: IgnorePointer(
      child: AnimatedOpacity(
        duration: CrowdTokens.fast,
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
                  child: Center(
                    child: Icon(
                      Icons.power_settings_new_rounded,
                      size: 28,
                      color: VisualizerOverlayTheme.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: CrowdTokens.s12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: CrowdTokens.s16,
                  vertical: CrowdTokens.s8,
                ),
                decoration: BoxDecoration(
                  color: VisualizerOverlayTheme.cardFill,
                  borderRadius: BorderRadius.circular(
                    VisualizerOverlayTheme.cardRadius,
                  ),
                  border: Border.all(color: VisualizerOverlayTheme.hairline),
                ),
                child: ExcludeSemantics(
                  child: Text(
                    label,
                    style: CrowdTokens.tileMeta.copyWith(
                      color: VisualizerOverlayTheme.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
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
      ..color = VisualizerOverlayTheme.cardFill.withValues(alpha: 0.85)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius + 4, bgDiscPaint);

    // Track circle
    final trackPaint = Paint()
      ..color = VisualizerOverlayTheme.text.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;
    canvas.drawCircle(center, radius, trackPaint);

    // Progress arc
    if (progress > 0.001) {
      final progressPaint = Paint()
        ..color = VisualizerOverlayTheme.text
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

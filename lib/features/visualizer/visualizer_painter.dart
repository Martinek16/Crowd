import 'package:flutter/material.dart';
import '../../../common/models.dart';
import '../../../audio/audio_features.dart';
import 'visualizer_effects.dart';

class VisualizerPainter extends CustomPainter {
  final VisualizerSettings settings;
  final List<Color> colors;
  final AudioFeatures? lastFeatures;
  final VisualizerEffect? currentEffect;
  final double deltaTimeMs;

  VisualizerPainter({
    required this.settings,
    required this.colors,
    required this.lastFeatures,
    this.currentEffect,
    this.deltaTimeMs = 16.67,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final colorA = colors.first;
    final colorB = colors.length > 1 ? colors[1] : colors.first;

    currentEffect?.paint(canvas, size, colorA, colorB, settings, deltaTimeMs);
  }

  @override
  bool shouldRepaint(covariant VisualizerPainter oldDelegate) {
    // Always repaint — this painter is only triggered by _repaintNotifier
    // (audio callbacks at 30-60fps, idle timer at 2fps) and is wrapped in
    // RepaintBoundary, so the repaint rate is already controlled externally.
    return true;
  }
}

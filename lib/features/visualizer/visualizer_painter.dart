import 'package:flutter/material.dart';
import '../../../common/models.dart';
import '../../../audio/audio_features.dart';
import 'content_dim.dart';
import 'visualizer_effects.dart';

class VisualizerPainter extends CustomPainter {
  final VisualizerSettings settings;
  final List<Color> colors;
  final AudioFeatures? lastFeatures;
  final VisualizerEffect? currentEffect;
  final double deltaTimeMs;

  /// Painted share of the brightness dim (issue-105, `brt_os_floor`); 1 = none.
  /// Applied AFTER the effect, so every pixel it drew — pulses, blooms, rings,
  /// wipes — dims by the same linear-light factor.
  final double dimGain;

  static final Paint _dimPaint = Paint()..blendMode = BlendMode.modulate;

  VisualizerPainter({
    required this.settings,
    required this.colors,
    required this.lastFeatures,
    this.currentEffect,
    this.deltaTimeMs = 16.67,
    this.dimGain = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final colorA = colors.first;
    final colorB = colors.length > 1 ? colors[1] : colors.first;

    // §11.5 — the photosensitivity guard used to sit HERE, and that was the
    // bug. The painter only ever sees the palette PAIR, so the guard counted
    // colour swaps and was blind to everything the effect does to the colour
    // afterwards: the whitening pulse (`se_pulse_gain`, one database row away
    // from alive) and the group crossfade. It now runs on
    // `SwapEffect.drawGate`, the last common point before pixels, where it sees
    // the actual value and every path that produces one.
    // Pulse rings and blooms reach past the screen's edges. Unclipped, they
    // lie over the page that comes in while the show slides away.
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    currentEffect?.paint(canvas, size, colorA, colorB, settings, deltaTimeMs);
    if (dimGain < 0.999) {
      _dimPaint.color = ContentDim.modulateGrey(dimGain);
      canvas.drawRect(Offset.zero & size, _dimPaint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant VisualizerPainter oldDelegate) {
    // Always repaint — this painter is only triggered by _repaintNotifier,
    // whose flip rate is already throttled by the render ticker (full rate
    // while animating, ~4fps idle for silence / static basic fill), and it is
    // wrapped in RepaintBoundary. So the repaint rate is controlled externally.
    return true;
  }
}

/// The palette as the other half of a "Half opposite" group sees it
/// (issue-104): colours A and B trade places, any further colours stay.
List<Color> swapFirstTwoColors(List<Color> colors) {
  if (colors.length < 2) return colors;
  return [colors[1], colors[0], ...colors.skip(2)];
}

import 'package:flutter/material.dart';
import '../../../common/models.dart';
import '../../../audio/audio_features.dart';
import '../../../audio/session_clock.dart';
import 'flash_limiter.dart';
import 'visualizer_effects.dart';

class VisualizerPainter extends CustomPainter {
  final VisualizerSettings settings;
  final List<Color> colors;
  final AudioFeatures? lastFeatures;
  final VisualizerEffect? currentEffect;
  final double deltaTimeMs;

  /// Photosensitivity guard, owned by the screen so its 1 s window survives the
  /// painter being rebuilt every frame. Null disables limiting entirely.
  final FlashLimiter? limiter;

  VisualizerPainter({
    required this.settings,
    required this.colors,
    required this.lastFeatures,
    this.currentEffect,
    this.deltaTimeMs = 16.67,
    this.limiter,
  });

  @override
  void paint(Canvas canvas, Size size) {
    var colorA = colors.first;
    var colorB = colors.length > 1 ? colors[1] : colors.first;

    // The limiter has to see the colour that actually fills the screen, not the
    // palette pair: admitting A and B separately would show it two constant
    // streams and it would never count a transition at all. SwapEffect paints
    // `isShowingA ? a : b`, so handing it the swapped pair is what makes it draw
    // the held colour on a rejection — without touching its own swap state, so
    // the next admitted frame lands on the right colour again.
    //
    // Only SwapEffect is gated here. It is the only effect that fills the whole
    // screen with a solid colour and steps between two of them; Pulse/Flow/Bars
    // animate continuously (no step) and FlashEffect already has a hard
    // [334, 5000] ms clamp on its toggle gap.
    final eff = currentEffect;
    final lim = limiter;
    if (lim != null && eff is SwapEffect) {
      final wanted = eff.isShowingA ? colorA : colorB;
      // Value equality, not identity: `admit` returns the previous colour on a
      // rejection, and that only ever differs in value when a real step was
      // refused (an equal-valued request returns early, unswapped).
      if (lim.admit(wanted, SessionClock.nowMs) != wanted) {
        final held = colorA;
        colorA = colorB;
        colorB = held;
      }
    }

    eff?.paint(canvas, size, colorA, colorB, settings, deltaTimeMs);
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

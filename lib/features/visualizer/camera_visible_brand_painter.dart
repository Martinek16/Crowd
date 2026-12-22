import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Camera-visible hidden brand overlay using complementary-frame flicker-fusion.
///
/// Technique (InFrame/InFrame++, HKUST): on even frames the brand region is
/// tinted toward colour A, on odd frames toward the complementary colour B.
/// A + B average to a neutral grey, so the human eye — which fuses *colour*
/// flicker at ~25 Hz, far below the ~60 Hz luminance threshold — sees almost
/// nothing, while a camera capturing a single frame records a tinted, readable
/// "CROWD". Encoding in chroma (not luminance) is the key win: it stays
/// invisible at a larger δ, which improves camera capture.
///
/// IMPORTANT: this is NOT a guaranteed feature. Capture depends on the viewer's
/// camera, exposure and ambient light, none of which we control. It works best
/// in video (continuous, many frames); a single casual photo is low-probability.
/// Treat as a marketing bonus. The exact δ and colour pair need empirical
/// on-device tuning — use [debugVisible] to dial them in.
///
/// Correctness depends on PERFECT frame parity: one dropped/throttled frame
/// turns a +A/+B pair into +A/+A and produces a visible flash. The caller must
/// force a full-rate repaint (no idle throttle) whenever this overlay is active.
class BrandPainter extends CustomPainter {
  /// Alternates every rendered frame (driven by the render ticker parity bit).
  final bool parity;

  /// Chroma delta, 0.03–0.10. Too high = visible to the eye, too low = camera
  /// fails to capture. Default 0.06.
  final double amplitude;

  /// Brand text (default 'CROWD.').
  final String text;

  /// When true the brand is drawn fully opaque (white) for on-device testing of
  /// size/placement. Never enable in production.
  final bool debugVisible;

  const BrandPainter({
    required this.parity,
    required this.amplitude,
    this.text = 'CROWD.',
    this.debugVisible = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (!debugVisible && amplitude <= 0.0) return;

    final mask = _BrandMaskCache.get(text, size);
    // The mark is tiled past the edges; keep it on this page while it slides.
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    if (debugVisible) {
      final paint = Paint()
        ..colorFilter = const ColorFilter.mode(
          Color(0xFFFFFFFF),
          BlendMode.srcIn,
        );
      canvas.saveLayer(Offset.zero & size, paint);
      canvas.drawPicture(mask);
      canvas.restore();
      canvas.restore();
      return;
    }

    final dv = (amplitude.clamp(0.03, 0.10) * 255).round();
    // Complementary opponent pair: red (warm) vs cyan (cool). Their per-channel
    // average is a neutral grey (dv/2 on every channel), so the temporal mean of
    // the alternation carries no net hue — the eye integrates it away.
    final tint = parity
        ? Color.fromARGB(255, dv, 0, 0) // even → +red
        : Color.fromARGB(255, 0, dv, dv); // odd  → +cyan

    final paint = Paint()
      ..colorFilter = ColorFilter.mode(tint, BlendMode.srcIn)
      ..blendMode = BlendMode.plus; // additive composite onto the visualizer
    canvas.saveLayer(Offset.zero & size, paint);
    canvas.drawPicture(mask);
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant BrandPainter old) =>
      old.parity != parity ||
      old.amplitude != amplitude ||
      old.text != text ||
      old.debugVisible != debugVisible;
}

/// Caches the rendered glyph mask (white text on transparent) as a [ui.Picture]
/// so we never re-run TextPainter.layout on the per-frame hot path. Keyed by
/// text + rounded size; holds a single entry (the visualizer is full-screen).
class _BrandMaskCache {
  static String? _text;
  static int _width = -1;
  static int _height = -1;
  static ui.Picture? _picture;

  static ui.Picture get(String text, Size size) {
    // Fields, not a composed string key: this runs on every rendered frame and
    // a string key means an allocation per frame to answer "did anything
    // change?". Same rounding as before, so the same sizes hit the same entry.
    final w = size.width.round();
    final h = size.height.round();
    final cached = _picture;
    if (cached != null && _width == w && _height == h && _text == text) {
      return cached;
    }
    final built = _build(text, size);
    _text = text;
    _width = w;
    _height = h;
    _picture = built;
    return built;
  }

  static ui.Picture _build(String text, Size size) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    TextPainter layout(double fontSize) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: const Color(0xFFFFFFFF),
            fontFamily: 'Geist',
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            letterSpacing: -fontSize * 0.04,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      return tp;
    }

    // Single-word block styled matching Home's Geist wordmark, scaled to ~78% of
    // screen width for optical balance and camera detection.
    var fontSize = size.height * 0.25;
    var tp = layout(fontSize);
    if (tp.width > 0) {
      final scale = (size.width * 0.78) / tp.width;
      fontSize = (fontSize * scale).clamp(8.0, size.height * 0.75);
      tp = layout(fontSize);
    }
    final dx = (size.width - tp.width) / 2;
    final dy = (size.height - tp.height) / 2;
    tp.paint(canvas, Offset(dx, dy));

    return recorder.endRecording();
  }
}

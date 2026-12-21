import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'crowd_tokens.dart';

/// Generates and caches a single 128×128 deterministic monochrome grain tile
/// in memory (~2.5% perceived opacity) so Dark Matte-Glass tiles share one
/// GPU shader with zero per-frame allocation and zero asset bloat.
class MatteGrainCache {
  MatteGrainCache._();

  static const int _tileSize = 128;
  static ui.Image? _image;
  static bool _loading = false;
  static final ValueNotifier<int> readyVersion = ValueNotifier<int>(0);

  static ui.Image? get image => _image;

  /// Triggers one-time async generation of the grain tile.
  static void ensureLoaded() {
    if (_image != null || _loading) return;
    _loading = true;
    final pixels = Uint8List(_tileSize * _tileSize * 4);
    final rng = math.Random(0xC20AD);
    for (var i = 0; i < _tileSize * _tileSize; i++) {
      final offset = i * 4;
      // Opaque monochrome grain (A = 255, valid premultiplied RGBA8888);
      // final opacity (2.5%) is applied cleanly by the Paint in _GrainOverlayPainter.
      final v = rng.nextInt(256);
      pixels[offset] = v;
      pixels[offset + 1] = v;
      pixels[offset + 2] = v;
      pixels[offset + 3] = 255;
    }
    ui.decodeImageFromPixels(
      pixels,
      _tileSize,
      _tileSize,
      ui.PixelFormat.rgba8888,
      (img) {
        _image = img;
        _loading = false;
        readyVersion.value++;
      },
    );
  }
}

/// Dark Matte-Glass tile surface (v2.0):
/// - OKLCH-calibrated directional gradient ([topColor] → [bottomColor]).
/// - Subtle 2–3% top-edge specular gradient (never a 4-sided 1 px white border).
/// - Static 2.5% monochrome grain overlay.
/// - Continuous superellipse curvature ([RoundedSuperellipseBorder] /
///   [ClipRSuperellipse]).
class MatteGlassSurface extends StatefulWidget {
  const MatteGlassSurface({
    super.key,
    required this.topColor,
    required this.bottomColor,
    required this.radius,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.duration = CrowdTokens.medium,
    this.curve = CrowdTokens.standard,
    this.specularAlpha = 0.03,
    this.showGrain = true,
  });

  final Color topColor;
  final Color bottomColor;
  final double radius;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Duration duration;
  final Curve curve;
  final double specularAlpha;
  final bool showGrain;

  @override
  State<MatteGlassSurface> createState() => _MatteGlassSurfaceState();
}

class _MatteGlassSurfaceState extends State<MatteGlassSurface> {
  @override
  void initState() {
    super.initState();
    if (widget.showGrain) {
      MatteGrainCache.ensureLoaded();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final borderRadius = BorderRadius.circular(widget.radius);
    return ClipRSuperellipse(
      borderRadius: borderRadius,
      child: AnimatedContainer(
        duration: widget.duration,
        curve: widget.curve,
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(borderRadius: borderRadius),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [widget.topColor, widget.bottomColor],
          ),
        ),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            // Subtle 2–3% top-edge specular light ramp (no sharp 1 px border).
            if (widget.specularAlpha > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: const Alignment(0, -0.55),
                        colors: [
                          t.text.withValues(alpha: widget.specularAlpha),
                          t.text.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // Static 2.5% monochrome grain overlay.
            if (widget.showGrain)
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<int>(
                    valueListenable: MatteGrainCache.readyVersion,
                    builder: (context, _, _) {
                      final img = MatteGrainCache.image;
                      if (img == null) return const SizedBox.shrink();
                      return CustomPaint(
                        painter: _GrainOverlayPainter(img),
                      );
                    },
                  ),
                ),
              ),
            Padding(padding: widget.padding, child: widget.child),
          ],
        ),
      ),
    );
  }
}

class _GrainOverlayPainter extends CustomPainter {
  const _GrainOverlayPainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color.fromRGBO(255, 255, 255, 0.025)
      ..shader = ui.ImageShader(
        image,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
      );
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(_GrainOverlayPainter oldDelegate) =>
      oldDelegate.image != image;
}

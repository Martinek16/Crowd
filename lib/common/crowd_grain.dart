import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Static monochrome grain over Surface 0 and the Start tile (Design System
/// v1.0 §3): a 128×128 tile repeated at 2.5 % opacity in soft-light, which
/// breaks digital flatness and gradient banding. Never animated.
///
/// Paints nothing until the texture has decoded, so the first frame is the
/// plain surface, not a flash.
class CrowdGrain extends StatefulWidget {
  const CrowdGrain({super.key, this.opacity = defaultOpacity});

  static const String asset = 'assets/textures/grain_128.png';
  static const double defaultOpacity = 0.025;

  final double opacity;

  @override
  State<CrowdGrain> createState() => _CrowdGrainState();
}

class _CrowdGrainState extends State<CrowdGrain> {
  static ui.Image? _cached;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cached != null || _stream != null) return;
    final stream = const AssetImage(
      CrowdGrain.asset,
    ).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener((info, _) {
      _cached ??= info.image.clone();
      info.dispose();
      if (mounted) setState(() {});
    }, onError: (_, _) {});
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  @override
  void dispose() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _cached;
    if (image == null) return const SizedBox.expand();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _GrainPainter(image, widget.opacity),
        ),
      ),
    );
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.image, this.opacity);

  final ui.Image image;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = ImageShader(
        image,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
      )
      ..blendMode = BlendMode.softLight
      ..color = Color.fromRGBO(0, 0, 0, opacity);
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(_GrainPainter old) =>
      old.image != image || old.opacity != opacity;
}

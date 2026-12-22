import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

/// The invite code in the sheet: light modules on the page ground, soft finder
/// markers, and the "C." mark in the middle.
///
/// Drawn here rather than through `PrettyQrDecorationImage`, whose clear area
/// is a square snapped down to the module grid: it sat half a module off
/// centre and left empty modules beside a mark that is wider than tall. Here
/// the cleared modules follow the mark's own outline (grown by ~1.3 modules),
/// so the code comes up around it differently on every side, and the mark is
/// centred on the code by what is visible.
///
/// Error correction H repairs up to ~30 % of the modules; the cleared area is
/// ~5 % of them. The sizes were checked by decoding renders, not by trust.
class InviteQrView extends StatefulWidget {
  const InviteQrView({
    super.key,
    required this.data,
    required this.ink,
    required this.background,
    required this.dot,
    this.markModules = 7.5,
  });

  final String data;

  /// Modules and the "C".
  final Color ink;
  final Color background;

  /// The dot of "C.", the theme's main colour.
  final Color dot;

  /// Width of the "C." mark in modules. The cleared area follows its shape.
  final double markModules;

  @override
  State<InviteQrView> createState() => _InviteQrViewState();
}

class _InviteQrViewState extends State<InviteQrView> {
  late PrettyQrMatrix _matrix;

  @override
  void initState() {
    super.initState();
    _matrix = _build(widget.data);
  }

  @override
  void didUpdateWidget(InviteQrView old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _matrix = _build(widget.data);
  }

  static PrettyQrMatrix _build(String data) {
    final code = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.H,
    );
    return PrettyQrMatrix.fromQrImage(QrImage(code));
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _InviteQrPainter(
      matrix: _matrix,
      ink: widget.ink,
      background: widget.background,
      dot: widget.dot,
      markModules: widget.markModules,
    ),
    size: Size.infinite,
  );
}

class _InviteQrPainter extends CustomPainter {
  _InviteQrPainter({
    required this.matrix,
    required this.ink,
    required this.background,
    required this.dot,
    required this.markModules,
  });

  final PrettyQrMatrix matrix;
  final Color ink;
  final Color background;
  final Color dot;
  final double markModules;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final bounds = Rect.fromLTWH(0, 0, side, side);
    canvas.drawRect(bounds, Paint()..color = background);

    final d = matrix.dimension;
    final m = side / d;
    final centre = bounds.center;

    // The mark: measured ink of the two glyphs at size 100 (Geist 800,
    // tracking -2). C spans x 3..69, the dot starts 2 px into its own advance
    // (72.5 px after the C's origin) and ends at 92.5; y runs 5..78 (dot
    // 60..76). The visible mark is 89.5 x 73, centred at (47.75, 41.5) from
    // the line origin.
    const inkW = 89.5;
    const origin = Offset(47.75, 41.5);
    final k = markModules * m / inkW;
    // Ink boxes in canvas pixels, centred on the code.
    Rect box(double x0, double y0, double x1, double y1) => Rect.fromLTRB(
      centre.dx + (x0 - origin.dx) * k,
      centre.dy + (y0 - origin.dy) * k,
      centre.dx + (x1 - origin.dx) * k,
      centre.dy + (y1 - origin.dy) * k,
    );
    final cBox = box(3, 5, 69, 78);
    final dotBox = box(74.5, 60, 92.5, 76);

    // The clear area is the mark's own shape grown by a margin of ~1.3
    // modules: an oval around the C and a soft square around the dot. A module
    // is cut when its centre is inside, so the edge is different on every side
    // and the code's modules come up around the mark.
    final grow = 1.3 * m;
    final cShape = cBox.inflate(grow);
    final dShape = dotBox.inflate(grow);
    final dRadius = Radius.circular(grow + dotBox.shortestSide / 2);
    bool inside(Offset o) {
      final c = cShape.center;
      final nx = (o.dx - c.dx) / (cShape.width / 2);
      final ny = (o.dy - c.dy) / (cShape.height / 2);
      if (nx * nx + ny * ny <= 1) return true;
      return RRect.fromRectAndRadius(dShape, dRadius).contains(o);
    }

    final excluded = <Point<int>>{
      for (var r = 0; r < d; r++)
        for (var c = 0; c < d; c++)
          if (inside(Offset((c + 0.5) * m, (r + 0.5) * m))) Point(c, r),
    };
    // Pinned in pubspec.lock; the masked matrix is this package's own
    // clear-area tool.
    // ignore: invalid_use_of_internal_member, experimental_member_use
    final masked = PrettyQrMatrix.masked(
      matrix,
      excludePoints: excluded,
      excludeComponents: {PrettyQrComponentType.finderPattern},
    );
    PrettyQrSmoothSymbol(
      color: ink,
      roundFactor: 1,
    ).paint(PrettyQrPaintingContext(canvas, bounds, matrix: masked));

    // Soft finder markers: a rounded ring and a rounded eye.
    final paint = Paint()..color = ink;
    for (final (fx, fy) in [(0, 0), (d - 7, 0), (0, d - 7)]) {
      final o = Offset(fx * m, fy * m);
      final outer = RRect.fromRectAndRadius(
        Rect.fromLTWH(o.dx, o.dy, 7 * m, 7 * m),
        Radius.circular(0.80 * m),
      );
      final inner = RRect.fromRectAndRadius(
        Rect.fromLTWH(o.dx + m, o.dy + m, 5 * m, 5 * m),
        Radius.circular(0.50 * m),
      );
      canvas.drawDRRect(outer, inner, paint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(o.dx + 2 * m, o.dy + 2 * m, 3 * m, 3 * m),
          Radius.circular(0.50 * m),
        ),
        paint,
      );
    }

    // The "C." itself, at the same scale and centre as the clear area.
    const style = TextStyle(
      fontFamily: 'Geist',
      fontWeight: FontWeight.w800,
      fontSize: 100,
      height: 1,
      letterSpacing: -2,
    );
    final cPainter = TextPainter(
      text: TextSpan(
        text: 'C',
        style: style.copyWith(color: ink),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dPainter = TextPainter(
      text: TextSpan(
        text: '.',
        style: style.copyWith(color: dot),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.scale(k);
    cPainter.paint(canvas, -origin);
    dPainter.paint(canvas, Offset(cPainter.width, 0) - origin);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InviteQrPainter old) =>
      old.matrix != matrix ||
      old.ink != ink ||
      old.background != background ||
      old.dot != dot ||
      old.markModules != markModules;
}

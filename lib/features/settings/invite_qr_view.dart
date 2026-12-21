import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

/// The invite code in the sheet: light modules on the page ground, soft finder
/// markers, and a module-aligned clear area exactly centred on the code with
/// the "C." mark in it.
///
/// Drawn here rather than through `PrettyQrDecorationImage`, whose clear area
/// is a square snapped down to the module grid: it sat half a module off
/// centre and left empty modules beside a mark that is wider than tall. Here
/// the area is [clearCols] x [clearRows] modules (both odd, so the centre
/// module is the centre of the code), cut from the data, and the mark is
/// centred in it by what is visible.
///
/// Error correction H repairs up to ~30 % of the modules; the clear area is
/// ~5 % of them. Both sizes are checked by decoding the render, not by
/// trust: see `test/features/settings/invite_qr_view_test.dart`.
class InviteQrView extends StatefulWidget {
  const InviteQrView({
    super.key,
    required this.data,
    required this.ink,
    required this.background,
    required this.dot,
    this.clearCols = 11,
    this.clearRows = 9,
  });

  final String data;

  /// Modules and the "C".
  final Color ink;
  final Color background;

  /// The dot of "C.", the theme's main colour.
  final Color dot;

  /// Clear area in modules; odd so it is symmetric about the centre module.
  final int clearCols;
  final int clearRows;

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
      clearCols: widget.clearCols | 1,
      clearRows: widget.clearRows | 1,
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
    required this.clearCols,
    required this.clearRows,
  });

  final PrettyQrMatrix matrix;
  final Color ink;
  final Color background;
  final Color dot;
  final int clearCols;
  final int clearRows;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final bounds = Rect.fromLTWH(0, 0, side, side);
    canvas.drawRect(bounds, Paint()..color = background);

    final d = matrix.dimension;
    final m = side / d;
    final c0 = (d - clearCols) ~/ 2;
    final r0 = (d - clearRows) ~/ 2;

    // Data modules, without the finder markers and without the clear area.
    final excluded = <Point<int>>{
      for (var r = r0; r < r0 + clearRows; r++)
        for (var c = c0; c < c0 + clearCols; c++) Point(c, r),
    };
    // Pinned in pubspec.lock; the masked matrix is this package's own clear-area tool.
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

    // "C." centred in the clear area (a margin of one and a half modules all round).
    final area = Rect.fromLTWH(c0 * m, r0 * m, clearCols * m, clearRows * m);
    final target = area.deflate(1.5 * m);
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
    // Measured ink of the two glyphs at size 100 (Geist 800, tracking -2):
    // C spans x 3..69, the dot starts 2 px into its own advance (72.5 px
    // after the C's origin) and ends at 92.5; y runs 5..78 for both. So the
    // visible mark is 89.5 x 73, centred at (47.75, 41.5) from the line origin.
    const inkW = 89.5;
    const inkH = 73.0;
    const centre = Offset(47.75, 41.5);
    final k = min(target.width / inkW, target.height / inkH);
    canvas.save();
    canvas.translate(target.center.dx, target.center.dy);
    canvas.scale(k);
    cPainter.paint(canvas, -centre);
    dPainter.paint(canvas, Offset(cPainter.width, 0) - centre);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InviteQrPainter old) =>
      old.matrix != matrix ||
      old.ink != ink ||
      old.background != background ||
      old.dot != dot ||
      old.clearCols != clearCols ||
      old.clearRows != clearRows;
}

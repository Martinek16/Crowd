// Draws the app icon: the "C." of the invite QR (Geist 800) on one ground.
// Opt-in, writes files only with ICON_OUT:
//
//   flutter test test/ui_shots/app_icon_gen_test.dart \
//     --dart-define=ICON_OUT=/tmp/icons
//
// Writes the choice picture (variants as they look on a home screen).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _out = String.fromEnvironment('ICON_OUT');

const _variants = [
  ('A', Color(0xFF161513), Color(0xFFF4F1EA), Color(0xFFF5641E)),
  ('B', Color(0xFFC85624), Color(0xFFF4F1EA), Color(0xFF161513)),
  ('C', Color(0xFF17452F), Color(0xFFF4F1EA), Color(0xFF66C98F)),
  ('D', Color(0xFFE9DFC8), Color(0xFF161513), Color(0xFFC85624)),
];

TextPainter _glyph(String text, Color color, double size) => TextPainter(
  text: TextSpan(
    text: text,
    style: TextStyle(
      fontFamily: 'Geist',
      fontVariations: const [FontVariation('wght', 800)],
      fontWeight: FontWeight.w800,
      fontSize: size,
      height: 1,
      color: color,
    ),
  ),
  textDirection: TextDirection.ltr,
)..layout();

/// The mark centred in [r]; [width] is its ink width. Same measured boxes as
/// the invite QR: at size 100 the ink is 89.5 wide, centred at (47.75, 41.5).
void _mark(Canvas canvas, Rect r, double width, Color ink, Color dot) {
  const origin = Offset(47.75, 41.5);
  canvas.save();
  canvas.translate(r.center.dx, r.center.dy);
  canvas.scale(width / 89.5);
  final c = _glyph('C', ink, 100);
  c.paint(canvas, -origin);
  // The QR tracks the pair by -2.
  _glyph('.', dot, 100).paint(canvas, Offset(c.width - 2, 0) - origin);
  canvas.restore();
}

void _icon(Canvas canvas, Rect r, (String, Color, Color, Color) v) {
  canvas.drawRect(r, Paint()..color = v.$2);
  _mark(canvas, r, r.width * 0.62, v.$3, v.$4);
}

Future<void> _save(
  String path,
  int w,
  int h,
  void Function(Canvas) draw,
) async {
  final rec = ui.PictureRecorder();
  draw(Canvas(rec));
  final image = await rec.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(data!.buffer.asUint8List());
}

void _label(
  Canvas canvas,
  String text,
  Offset centre,
  double size,
  Color color,
) {
  final p = _glyph(text, color, size);
  p.paint(canvas, centre - Offset(p.width / 2, p.height / 2));
}

/// One home screen: the variants in a row among plain neighbour icons.
void _home(Canvas canvas, double top, Color wall, Color text) {
  canvas.drawRect(Rect.fromLTWH(0, top, 1200, 560), Paint()..color = wall);
  const neighbours = [
    Color(0xFF34C759),
    Color(0xFF0A84FF),
    Color(0xFFFF9F0A),
    Color(0xFFFF375F),
  ];
  for (var i = 0; i < 4; i++) {
    final x = 90.0 + i * 280;
    final r = Rect.fromLTWH(x, top + 70, 180, 180);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(42)));
    _icon(canvas, r, _variants[i]);
    canvas.restore();
    _label(canvas, 'Crowd', Offset(x + 90, top + 282), 32, text);
    _label(canvas, _variants[i].$1, Offset(x + 90, top + 36), 40, text);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, top + 330, 180, 180),
        const Radius.circular(42),
      ),
      Paint()..color = neighbours[i],
    );
  }
}

void main() {
  testWidgets('app icon', (tester) async {
    await (FontLoader('Geist')..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/Geist-VF.ttf').readAsBytesSync(),
            ),
          ),
        ))
        .load();
    await tester.runAsync(() async {
      Directory(_out).createSync(recursive: true);
      await _save('$_out/ikona_predlogi.png', 1200, 1120, (canvas) {
        _home(canvas, 0, const Color(0xFF2B3440), Colors.white);
        _home(canvas, 560, const Color(0xFFCFD8E3), const Color(0xFF111111));
      });
    });
  }, skip: _out.isEmpty);
}

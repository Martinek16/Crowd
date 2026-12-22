// Draws the app icon: the "C." of the invite QR (Geist 800) on sand, into every
// iOS and Android icon file. Opt-in, writes only with ICON=true, run from the
// repo root:
//
//   flutter test test/ui_shots/app_icon_gen_test.dart --dart-define=ICON=true
//
// Each file keeps the pixel size it has. The iOS App Store refuses an alpha
// channel, so drop it from the AppIcon set afterwards:
//
//   python3 -c "import glob;from PIL import Image;[Image.open(f).convert('RGB').save(f) for f in glob.glob('ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png')+glob.glob('android/app/src/main/res/mipmap-*/*.png')]"
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _on = bool.fromEnvironment('ICON');

/// Also `ic_launcher_background` in the Android colours.
const _ground = Color(0xFFE9DFC8);
const _ink = Color(0xFF161513);
const _dot = Color(0xFFC85624);

/// Mark width against the icon's side. An adaptive layer is 108 dp of which the
/// launcher shows 72, so the mark is that much smaller there.
const _full = 0.62, _adaptive = _full * 72 / 108;

TextPainter _glyph(String text, Color color) => TextPainter(
  text: TextSpan(
    text: text,
    style: TextStyle(
      fontFamily: 'Geist',
      fontVariations: const [FontVariation('wght', 800)],
      fontWeight: FontWeight.w800,
      fontSize: 100,
      height: 1,
      color: color,
    ),
  ),
  textDirection: TextDirection.ltr,
)..layout();

/// The mark centred in a [side] square. Same measured boxes as the invite QR:
/// at size 100 the ink is 89.5 wide, centred at (47.75, 41.5).
void _mark(Canvas canvas, double side, double width, Color ink, Color dot) {
  const origin = Offset(47.75, 41.5);
  canvas.save();
  canvas.translate(side / 2, side / 2);
  canvas.scale(side * width / 89.5);
  final c = _glyph('C', ink);
  c.paint(canvas, -origin);
  // The QR tracks the pair by -2.
  _glyph('.', dot).paint(canvas, Offset(c.width - 2, 0) - origin);
  canvas.restore();
}

/// Redraws [file] at the size its PNG header gives.
Future<void> _redraw(File file, void Function(Canvas, double) draw) async {
  final side = ByteData.sublistView(file.readAsBytesSync()).getUint32(16);
  final rec = ui.PictureRecorder();
  draw(Canvas(rec), side.toDouble());
  final image = await rec.endRecording().toImage(side, side);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  file.writeAsBytesSync(data!.buffer.asUint8List());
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
      final files = [
        ...Directory(
          'ios/Runner/Assets.xcassets/AppIcon.appiconset',
        ).listSync(),
        ...Directory('android/app/src/main/res').listSync(recursive: true),
      ].whereType<File>().where((f) => f.path.endsWith('.png'));
      for (final file in files) {
        final name = file.uri.pathSegments.last;
        if (name.startsWith('Icon-App') ||
            name == 'ic_launcher.png' ||
            name == 'launcher_icon.png') {
          await _redraw(file, (canvas, side) {
            canvas.drawRect(
              Rect.fromLTWH(0, 0, side, side),
              Paint()..color = _ground,
            );
            _mark(canvas, side, _full, _ink, _dot);
          });
        } else if (name == 'ic_launcher_foreground.png') {
          await _redraw(
            file,
            (canvas, side) => _mark(canvas, side, _adaptive, _ink, _dot),
          );
        } else if (name == 'ic_launcher_monochrome.png') {
          // Android tints this layer by its alpha.
          await _redraw(
            file,
            (canvas, side) =>
                _mark(canvas, side, _adaptive, Colors.white, Colors.white),
          );
        }
      }
    });
  }, skip: !_on);
}

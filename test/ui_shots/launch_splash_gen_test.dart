// Renders the iOS launch image (the "Crowd." wordmark in neutral colours) from
// the same widget the launch overlay uses, so the OS screen and Flutter's first
// frame match to the pixel. Opt-in, writes files only with SPLASH_OUT:
//
//   flutter test test/ui_shots/launch_splash_gen_test.dart \
//     --dart-define=SPLASH_OUT=ios/Runner/Assets.xcassets/LaunchImage.imageset
//
// Each image is 256 x 256 points (the size the asset catalogue already has), the
// wordmark centred, on a transparent ground.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crowd/app/app.dart' show buildCrowdTheme;
import 'package:crowd/common/models.dart';
import 'package:crowd/features/home/widgets/home_palette.dart';
import 'package:crowd/features/home/widgets/launch_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _out = String.fromEnvironment('SPLASH_OUT');

void main() {
  testWidgets('launch image', (tester) async {
    final font = FontLoader('Geist')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Geist-VF.ttf').readAsBytesSync(),
          ),
        ),
      );
    await font.load();
    // The picture is cut from a real phone-sized screen, built the way the app
    // builds Home (theme, Scaffold), so the wordmark sits exactly where
    // Flutter's first frame puts it: screen centre. Any height works: both are
    // centred.
    const screen = Size(390, 844);
    for (final (suffix, scale) in [('', 1.0), ('@2x', 2.0), ('@3x', 3.0)]) {
      final key = GlobalKey();
      tester.view.physicalSize = screen * scale;
      tester.view.devicePixelRatio = scale;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildCrowdTheme(
            HomePalette.of(paletteUiColors[ColorPalette.nature]!).tokens(),
          ).copyWith(scaffoldBackgroundColor: Colors.transparent),
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: RepaintBoundary(
              key: key,
              child: Center(
                child: LaunchOverlay.wordmark(dot: LaunchOverlay.neutralDot),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final full = await box.toImage(pixelRatio: scale);
        // The central 256 x 256 points.
        final side = (256 * scale).round();
        final rec = ui.PictureRecorder();
        Canvas(rec).drawImageRect(
          full,
          Rect.fromLTWH(
            (full.width - side) / 2,
            (full.height - side) / 2,
            side.toDouble(),
            side.toDouble(),
          ),
          Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
          Paint(),
        );
        final image = await rec.endRecording().toImage(side, side);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File(
          '$_out/LaunchImage$suffix.png',
        ).writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
    addTearDown(tester.view.reset);
  }, skip: _out.isEmpty);
}

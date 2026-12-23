// Renders the launch images (the "Crowd" wordmark without its dot) from the
// same widget the launch overlay uses, so the OS screen and Flutter's first
// frame match. Opt-in, writes files only with SPLASH=true, run from the repo root:
//
//   flutter test test/ui_shots/launch_splash_gen_test.dart \
//     --dart-define=SPLASH=true
//
// The wordmark is centred on a transparent ground. iOS and Android before 12
// get 256 x 256 points; the Android 12+ splash icon is a 288 dp box.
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

const _on = bool.fromEnvironment('SPLASH');

const _ios = 'ios/Runner/Assets.xcassets/LaunchWord.imageset';
const _res = 'android/app/src/main/res';
const _densities = [
  ('mdpi', 1.0),
  ('hdpi', 1.5),
  ('xhdpi', 2.0),
  ('xxhdpi', 3.0),
  ('xxxhdpi', 4.0),
];

/// (files, side in points, pixels per point, wordmark scale)
final _images = <(List<String>, double, double, double)>[
  for (final (suffix, px) in [('', 1.0), ('@2x', 2.0), ('@3x', 3.0)])
    (['$_ios/LaunchWord$suffix.png'], 256, px, LaunchOverlay.iosScale),
  for (final (dpi, px) in _densities) ...[
    (['$_res/drawable-$dpi/splash.png'], 256, px, LaunchOverlay.androidScale),
    (
      [
        '$_res/drawable-$dpi/android12splash.png',
        '$_res/drawable-night-$dpi/android12splash.png',
      ],
      288,
      px,
      LaunchOverlay.androidScale,
    ),
  ],
];

void main() {
  testWidgets('launch images', (tester) async {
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
    for (final (files, points, scale, word) in _images) {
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
                child: LaunchOverlay.wordmark(
                  dot: Colors.transparent,
                  scale: word,
                  // The OS picture cannot follow the text-size setting.
                  textScaler: TextScaler.noScaling,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final full = await box.toImage(pixelRatio: scale);
        // The central square.
        final side = (points * scale).round();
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
        for (final file in files) {
          File(file).writeAsBytesSync(data!.buffer.asUint8List());
        }
      });
    }
    addTearDown(tester.view.reset);
  }, skip: !_on);
}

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
import 'dart:typed_data';
import 'dart:ui' as ui;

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
    for (final (suffix, scale) in [('', 1.0), ('@2x', 2.0), ('@3x', 3.0)]) {
      final key = GlobalKey();
      tester.view.physicalSize = Size(256 * scale, 256 * scale);
      tester.view.devicePixelRatio = scale;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: key,
            child: DefaultTextStyle(
              style: const TextStyle(),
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
        final image = await box.toImage(pixelRatio: scale);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File(
          '$_out/LaunchImage$suffix.png',
        ).writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
    addTearDown(tester.view.reset);
  }, skip: _out.isEmpty);
}

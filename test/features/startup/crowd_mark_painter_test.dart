import 'dart:ui' as ui;

import 'package:crowd/features/startup/startup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mark paints its figures and cuts a clear gap between them', () async {
    // At 799 px wide one pixel is one unit of the 1024 source, offset by the
    // mark's box (x 112, y 246).
    const w = 799, h = 531;
    final recorder = ui.PictureRecorder();
    const CrowdMarkPainter().paint(
      Canvas(recorder),
      const Size(799, 799 * CrowdMarkPainter.aspect),
    );
    final image = await recorder.endRecording().toImage(w, h);
    final bytes = (await image.toByteData())!;
    int alphaAt(int x, int y) =>
        bytes.getUint8(((y - 246) * w + (x - 112)) * 4 + 3);

    expect(alphaAt(290, 700), 255, reason: 'green body');
    expect(alphaAt(580, 700), 255, reason: 'red body');
    expect(alphaAt(800, 700), 255, reason: 'orange body');
    expect(alphaAt(475, 700), 0, reason: 'gap between green and red');
    expect(alphaAt(697, 700), 0, reason: 'gap between red and orange');
  });
}

// While the show slides away, nothing an effect drew may lie over the page
// that comes in (owner, 2026-12-22: the Pulse ring stayed over "Your show").
import 'dart:async';
import 'dart:ui' as ui;

import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:crowd/features/visualizer/visualizer_painter.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Draws far past its canvas, as a late Pulse ring does.
class _Overflowing extends VisualizerEffect {
  @override
  void paint(
    Canvas c,
    Size s,
    Color a,
    Color b,
    VisualizerSettings settings,
    double deltaTimeMs,
  ) {
    c.drawCircle(s.center(Offset.zero), s.longestSide, Paint()..color = a);
  }

  @override
  void reset() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('mid-transition, the incoming page is untouched', (tester) async {
    const behind = Color(0xFF00FF00);
    final nav = GlobalKey<NavigatorState>();
    final shot = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          navigatorKey: nav,
          debugShowCheckedModeBanner: false,
          home: const ColoredBox(color: behind),
        ),
      ),
    );
    unawaited(
      nav.currentState!.push(
        CupertinoPageRoute<void>(
          builder: (_) => RepaintBoundary(
            child: CustomPaint(
              key: const ValueKey('show'),
              size: Size.infinite,
              painter: VisualizerPainter(
                settings: VisualizerSettings(
                  style: EffectStyle.pulse,
                  palette: ColorPalette.nature,
                ),
                colors: const [Color(0xFFFF0000), Color(0xFFFF0000)],
                lastFeatures: null,
                currentEffect: _Overflowing(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 170));

    final edge = tester.getTopLeft(find.byKey(const ValueKey('show'))).dx;
    expect(edge, greaterThan(100), reason: 'the show is part way out');
    final red = await tester.runAsync(() async {
      final boundary =
          shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final p = data!.buffer.asUint8List();
      var lit = 0;
      // Left of the leaving page (less its edge shadow) only green may show.
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < edge - 40; x++) {
          if (p[(y * image.width + x) * 4] > 8) lit++;
        }
      }
      image.dispose();
      return lit;
    });
    expect(red, 0);
    await tester.pumpAndSettle();
  });
}

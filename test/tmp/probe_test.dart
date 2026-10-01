import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/home_screen.dart';

void main() {
  test('probe', () {
    for (final cfg in [
      (const Size(390, 844), 47.0, 24.0),
      (const Size(360, 640), 24.0, 24.0),
      (const Size(412, 915), 39.0, 48.0),
    ]) {
      final (size, top, inset) = cfg;
      final m = homeMetrics(
        screen: size, topInset: top, navBarInset: inset, textGrow: 1);
      final h = top + CrowdTokens.wordmarkBand;
      double startTop(double p) =>
          m.hero * (1 - p) + h * p + CrowdTokens.gutter;
      double to(double a, double b, double p) => a + (b - a) * p;
      double rowTop(double p) =>
          startTop(p) + to(m.start, m.expanded.start, p) + CrowdTokens.gap;
      double rowBottom(double p) => rowTop(p) + to(m.row, m.expanded.row, p);
      var worst = 0.0;
      double? prevS, prevR, prevB;
      for (var i = 0; i <= 100; i++) {
        final p = i / 100;
        final s = startTop(p), r = rowTop(p), b = rowBottom(p);
        if (prevS != null) {
          for (final d in [s - prevS, r - prevR!, b - prevB!]) {
            if (d > worst) worst = d;
          }
        }
        prevS = s; prevR = r; prevB = b;
      }
      // ignore: avoid_print
      print('$size hero=${m.hero.toStringAsFixed(1)} '
          'start ${m.start.toStringAsFixed(0)}->${m.expanded.start.toStringAsFixed(0)} '
          'fallback=${m.expanded.fallback} '
          'worst downward step per 1% = ${worst.toStringAsFixed(2)}px');
    }
  });
}

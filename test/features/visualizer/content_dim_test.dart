// issue-105: panel floor + painted dim. Break attempts: the product of panel
// and gain must equal the wanted value, off must be a no-op, the scale must
// never brighten a colour or shift its hue.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/content_dim.dart';

double _lin(double v) =>
    v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

double _relLum(Color c) =>
    0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b);

void main() {
  test('off (floor 0) passes the value through with gain 1', () {
    for (final v in [0.0, 0.12, 0.5, 1.0]) {
      final (panel, gain) = ContentDim.split(v, 0);
      expect(panel, v);
      expect(gain, 1.0);
    }
  });

  test('panel never under the floor and panel * gain == value', () {
    for (var v = 0.0; v <= 1.0; v += 0.05) {
      final (panel, gain) = ContentDim.split(v, 0.5);
      expect(panel, greaterThanOrEqualTo(0.5));
      expect(panel * gain, closeTo(v, 1e-9));
      expect(gain, inInclusiveRange(0.0, 1.0));
    }
  });

  test('above the floor nothing is painted', () {
    final (panel, gain) = ContentDim.split(0.7, 0.5);
    expect(panel, 0.7);
    expect(gain, 1.0);
  });

  test('scale multiplies linear light, keeps alpha, never brightens', () {
    const c = Color(0xFFF26838);
    final half = ContentDim.scale(c, 0.5);
    expect(_relLum(half), closeTo(_relLum(c) * 0.5, 0.01));
    expect(half.a, c.a);
    expect(half.r, lessThanOrEqualTo(c.r));
    expect(half.g, lessThanOrEqualTo(c.g));
    expect(half.b, lessThanOrEqualTo(c.b));
    expect(ContentDim.scale(c, 1.0), c);
    expect(ContentDim.scale(c, 0.0).r, 0.0);
  });

  test('scale keeps the hue', () {
    const c = Color(0xFF0F95B0);
    final h0 = HSVColor.fromColor(c).hue;
    final h1 = HSVColor.fromColor(ContentDim.scale(c, 0.3)).hue;
    expect(h1, closeTo(h0, 2.0));
  });
}

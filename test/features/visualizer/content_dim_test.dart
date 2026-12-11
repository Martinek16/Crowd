// issue-105: panel floor + painted dim. Break attempts: the product of panel
// and gain must equal the wanted value, off must be a no-op, the scale must
// never brighten a colour or shift its hue.
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/content_dim.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:crowd/features/visualizer/visualizer_painter.dart';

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

  test('painter dims every painted pixel by ~gain in linear light', () async {
    Future<Color> render(double gain) async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      VisualizerPainter(
        settings: VisualizerSettings(
            palette: ColorPalette.nature, style: EffectStyle.basic),
        colors: const [Color(0xFFF26838), Color(0xFF0F95B0)],
        lastFeatures: null,
        currentEffect: _Fill(),
        dimGain: gain,
      ).paint(canvas, const Size(4, 4));
      final img = await rec.endRecording().toImage(4, 4);
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final p = data!.buffer.asUint8List();
      return Color.fromARGB(p[3], p[0], p[1], p[2]);
    }

    final full = await render(1.0);
    expect(full, const Color(0xFFF26838));
    final half = await render(0.5);
    expect(_relLum(half), closeTo(_relLum(full) * 0.5, 0.03));
    final hFull = HSVColor.fromColor(full).hue;
    expect(HSVColor.fromColor(half).hue, closeTo(hFull, 3.0));
  });
}

/// Fills the frame with colour A, nothing else.
class _Fill extends VisualizerEffect {
  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {}
  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings,
      double deltaTimeMs) {
    c.drawRect(Offset.zero & s, Paint()..color = a);
  }

  @override
  void reset() {}
}

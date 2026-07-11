import 'dart:ui';

import 'package:flutter/painting.dart' show HSVColor;
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/color_safety.dart';

void main() {
  group('ColorSafety.toSafeGamut — edge clamp (saturation compression disabled)',
      () {
    test('pure primaries are pulled off the TOP edge only ([0, 245])', () {
      final red =
          ColorSafety.toSafeGamut(const Color(0xFFFF0000), saturationCap: 1.0);
      expect((red.r * 255).round(), 245);
      expect((red.g * 255).round(), 0); // bottom edge NOT lifted anymore
      expect((red.b * 255).round(), 0);

      final green =
          ColorSafety.toSafeGamut(const Color(0xFF00FF00), saturationCap: 1.0);
      expect((green.r * 255).round(), 0);
      expect((green.g * 255).round(), 245);
      expect((green.b * 255).round(), 0);

      final blue =
          ColorSafety.toSafeGamut(const Color(0xFF0000FF), saturationCap: 1.0);
      expect((blue.r * 255).round(), 0);
      expect((blue.g * 255).round(), 0);
      expect((blue.b * 255).round(), 245);
    });

    test('alpha is preserved', () {
      final c = ColorSafety.toSafeGamut(const Color(0x80FF0000));
      expect((c.a * 255).round(), 0x80);
    });

    test('mid-tones below the top margin are left untouched', () {
      // Neutral gray: saturation 0 (compression no-op), channels below 245.
      const c = Color(0xFF808080);
      final safe = ColorSafety.toSafeGamut(c);
      expect((safe.r * 255).round(), 0x80);
      expect((safe.g * 255).round(), 0x80);
      expect((safe.b * 255).round(), 0x80);
    });

    test('clampAmount = 0.0 with saturationCap = 1.0 is a full no-op', () {
      const c = Color(0xFFFF0000);
      final safe =
          ColorSafety.toSafeGamut(c, clampAmount: 0.0, saturationCap: 1.0);
      expect(safe, c);
    });

    test('hue ordering of channels is preserved for primaries', () {
      // Red stays the dominant channel after the full pipeline.
      final red = ColorSafety.toSafeGamut(const Color(0xFFFF0000));
      expect(red.r, greaterThan(red.g));
      expect(red.r, greaterThan(red.b));
    });

    test('larger clampAmount lowers the top edge further, bottom stays', () {
      final red = ColorSafety.toSafeGamut(const Color(0xFFFF0000),
          clampAmount: 0.2, saturationCap: 1.0);
      expect((red.r * 255).round(), 204); // 255 - round(0.2*255)=51
      expect((red.g * 255).round(), 0);
    });
  });

  group('ColorSafety.toSafeGamut — soft-knee compression (edge clamp disabled)',
      () {
    double satOf(Color c) => HSVColor.fromColor(c).saturation;
    double valOf(Color c) => HSVColor.fromColor(c).value;

    test('fully saturated warm hue lands exactly on the warm cap', () {
      final red =
          ColorSafety.toSafeGamut(const Color(0xFFFF0000), clampAmount: 0.0);
      expect(satOf(red), closeTo(ColorSafety.defaultSaturationCap, 0.01));
      // Hue is preserved (stays red).
      expect(HSVColor.fromColor(red).hue, closeTo(0.0, 0.5));
    });

    test('cold-band hues land on the stronger cold cap', () {
      final blue =
          ColorSafety.toSafeGamut(const Color(0xFF0000FF), clampAmount: 0.0);
      expect(satOf(blue), closeTo(ColorSafety.coldSaturationCap, 0.01));

      final cyan =
          ColorSafety.toSafeGamut(const Color(0xFF00FFFF), clampAmount: 0.0);
      expect(satOf(cyan), closeTo(ColorSafety.coldSaturationCap, 0.01));
    });

    test('cold cap is stronger than the warm cap', () {
      expect(ColorSafety.coldSaturationCap,
          lessThan(ColorSafety.defaultSaturationCap));
    });

    test('saturations at or below the knee pass through unchanged', () {
      // S = 0.60 < knee 0.70 — must be untouched (this was NOT true with the
      // old hard cold cap of 0.68 for cold hues near the limit).
      final c = const HSVColor.fromAHSV(1.0, 240.0, 0.60, 0.9).toColor();
      final safe = ColorSafety.toSafeGamut(c, clampAmount: 0.0);
      expect(safe, c);

      // Volt violet, S ~0.43 — untouched as before.
      const violet = Color(0xFFA487EC);
      expect(ColorSafety.toSafeGamut(violet, clampAmount: 0.0), violet);
    });

    test('compression above the knee is soft (partial, not chopped to cap)',
        () {
      // Warm hue, S = 0.85: expected 0.70 + 0.22*(0.15/0.30) = 0.81 — between
      // the knee and the cap, NOT hard-capped.
      final c = const HSVColor.fromAHSV(1.0, 30.0, 0.85, 1.0).toColor();
      final safe = ColorSafety.toSafeGamut(c, clampAmount: 0.0);
      expect(satOf(safe), closeTo(0.81, 0.02));
      expect(satOf(safe), greaterThan(ColorSafety.softKneeSaturation));
    });

    test('removed saturation is partially traded into a darker value', () {
      // S=1.0 warm: sOut = 0.92, removed 0.08 → vOut = 1 - 0.4*0.08 = 0.968.
      final red =
          ColorSafety.toSafeGamut(const Color(0xFFFF0000), clampAmount: 0.0);
      expect(valOf(red), closeTo(0.968, 0.01));
      expect(valOf(red), lessThan(1.0));
    });

    test('saturationCap >= 1.0 disables the compression', () {
      const c = Color(0xFFFF0000);
      final safe =
          ColorSafety.toSafeGamut(c, clampAmount: 0.0, saturationCap: 1.0);
      expect(safe, c);
    });
  });

  group('ColorSafety.toSafeGamutList', () {
    test('maps each color in the palette through the full pipeline', () {
      final out = ColorSafety.toSafeGamutList(
          const [Color(0xFFFF0000), Color(0xFF00FF00)]);
      // Dominant channel is still clamped to the top edge (245).
      expect((out[0].r * 255).round(), 245);
      expect((out[1].g * 255).round(), 245);
    });

    test('returns the input unchanged when both adjustments are disabled', () {
      const input = [Color(0xFFFF0000), Color(0xFF0000FF)];
      final out = ColorSafety.toSafeGamutList(input,
          clampAmount: 0.0, saturationCap: 1.0);
      expect(identical(out, input), isTrue);
    });
  });
}

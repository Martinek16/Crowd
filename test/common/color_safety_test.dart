import 'dart:math';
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

  group('ColorSafety.brightenPreservingSaturation', () {
    // OKLab chroma — the property the white lerp destroys and this must not.
    // Local to the test on purpose: verification math, not production math.
    double toLinear(double c) =>
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4).toDouble();
    double chromaOf(Color c) {
      final r = toLinear(c.r), g = toLinear(c.g), b = toLinear(c.b);
      final l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b;
      final m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b;
      final s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b;
      final l_ = pow(l, 1 / 3).toDouble();
      final m_ = pow(m, 1 / 3).toDouble();
      final s_ = pow(s, 1 / 3).toDouble();
      final ca = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_;
      final cb = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_;
      return sqrt(ca * ca + cb * cb);
    }

    // The shipping render palette (models.dart paletteColors), gamut-softened
    // the way visualizer_screen hands it to the effects.
    final palette = ColorSafety.toSafeGamutList(const [
      Color(0xFF004D98), Color(0xFFA50044), // Barça
      Color(0xFFFF7A00), Color(0xFF00BFFF), // Surf
      Color(0xFFFF00C0), Color(0xFFFFD000), // Glam
      Color(0xFFCCFF00), Color(0xFF9B59FF), // Volt
      Color(0xFFFF1060), Color(0xFF00EAB0), // Rush
    ]);

    test('amount 0 is a no-op, and negative amounts are clamped to it', () {
      const c = Color(0xFF15538F);
      expect(ColorSafety.brightenPreservingSaturation(c, 0.0), c);
      expect(ColorSafety.brightenPreservingSaturation(c, -0.5), c);
    });

    test('a colour with headroom keeps hue and saturation exactly', () {
      // Barça blue after gamut softening: V≈0.56, so 0.30 fits in headroom.
      const blue = Color(0xFF15538F);
      final before = HSVColor.fromColor(blue);
      final after =
          HSVColor.fromColor(ColorSafety.brightenPreservingSaturation(blue, 0.30));
      expect(after.hue, closeTo(before.hue, 0.6));
      expect(after.saturation, closeTo(before.saturation, 0.01));
      expect(after.value, closeTo(before.value + 0.30, 0.01));
    });

    test('beats the white lerp on chroma for every palette colour', () {
      for (final c in palette) {
        final lerped = Color.lerp(c, const Color(0xFFFFFFFF), 0.30)!;
        final boosted = ColorSafety.brightenPreservingSaturation(c, 0.30);
        expect(chromaOf(boosted), greaterThanOrEqualTo(chromaOf(lerped) - 1e-9),
            reason: 'boost lost chroma vs white lerp for $c');
      }
    });

    test('dark palette colours keep most of their chroma (Barça blaugrana)', () {
      // The measured failure case. Against the chroma sRGB allows at the
      // resulting lightness, a 0.30 white lerp leaves this pair at 48 % / 58 %;
      // measured against their own original chroma it still strips ≥ 20 %.
      // The boost has to stay near 1.0 on both counts.
      for (final c in [const Color(0xFF15538F), const Color(0xFFA00D49)]) {
        final kept = chromaOf(ColorSafety.brightenPreservingSaturation(c, 0.30)) /
            chromaOf(c);
        final lerpKept =
            chromaOf(Color.lerp(c, const Color(0xFFFFFFFF), 0.30)!) / chromaOf(c);
        expect(kept, greaterThan(0.90), reason: 'boost washed out $c');
        expect(lerpKept, lessThan(0.80), reason: 'white lerp premise changed');
      }
    });

    test('an already-bright colour still gets a visible pulse (falls back)', () {
      // Volt lime after softening: V≈0.96, headroom 0.04 — the remaining 0.26
      // must still land as a white mix, or the beat flash silently disappears.
      const lime = Color(0xFFC9F514);
      final out = ColorSafety.brightenPreservingSaturation(lime, 0.30);
      expect(out, isNot(lime));
      final before = HSVColor.fromColor(lime);
      final after = HSVColor.fromColor(out);
      expect(after.value, greaterThanOrEqualTo(before.value));
      expect(after.saturation, lessThan(before.saturation)); // white mix fired
    });

    test('pure white cannot brighten and must not overflow', () {
      const white = Color(0xFFFFFFFF);
      expect(ColorSafety.brightenPreservingSaturation(white, 1.0), white);
    });

    test('amount 1.0 saturates to white at most, never past it', () {
      for (final c in palette) {
        final out = ColorSafety.brightenPreservingSaturation(c, 1.0);
        expect(out.r, lessThanOrEqualTo(1.0));
        expect(out.g, lessThanOrEqualTo(1.0));
        expect(out.b, lessThanOrEqualTo(1.0));
        expect(out.a, closeTo(c.a, 1e-6));
      }
    });

    test('output brightness rises monotonically with amount', () {
      const blue = Color(0xFF15538F);
      double prev = -1;
      for (final t in [0.0, 0.1, 0.2, 0.3, 0.45, 0.6]) {
        final v = HSVColor.fromColor(
                ColorSafety.brightenPreservingSaturation(blue, t))
            .value;
        expect(v, greaterThanOrEqualTo(prev - 1e-9), reason: 'dropped at t=$t');
        prev = v;
      }
    });

    test('alpha is preserved', () {
      final c = ColorSafety.brightenPreservingSaturation(
          const Color(0x8015538F), 0.30);
      expect((c.a * 255).round(), 0x80);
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

  group('ColorSafety.isTooDark (custom picker floor)', () {
    test('rejects dark browns, navy and black', () {
      for (final c in const [
        Color(0xFF3A2210),
        Color(0xFF182442),
        Color(0xFF000000),
        Color(0xFF14201A),
      ]) {
        expect(ColorSafety.isTooDark(c), isTrue, reason: '$c');
      }
    });
    test('accepts pure blue and every curated picker swatch', () {
      for (final c in const [
        Color(0xFF0000FF),
        Color(0xFFD94C4C),
        Color(0xFF4C55D9),
        Color(0xFF7B4CD9),
        Color(0xFF4C90D9),
        Color(0xFFBF4CD9),
        Color(0xFFFFFFFF),
      ]) {
        expect(ColorSafety.isTooDark(c), isFalse, reason: '$c');
      }
    });
    test('OKLab L endpoints', () {
      expect(ColorSafety.oklabLightness(const Color(0xFF000000)), closeTo(0, 1e-3));
      expect(ColorSafety.oklabLightness(const Color(0xFFFFFFFF)), closeTo(1, 1e-3));
    });
  });
}

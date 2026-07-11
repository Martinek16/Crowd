import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/swap_color_gate.dart';

void main() {
  group('colorSwapAllowed', () {
    test('allows when gap exceeds frac x beat interval', () {
      // 96 BPM -> beat 625ms, frac 0.7 -> min 437.5ms; gap 500ms passes.
      expect(
        colorSwapAllowed(
          nowMs: 10500,
          lastColorSwapMs: 10000,
          bpm: 96,
          minGapFrac: 0.7,
        ),
        isTrue,
      );
    });

    test('rejects mid-beat half-beat swap', () {
      // 96 BPM, gap 300ms < 437.5ms -> blocked.
      expect(
        colorSwapAllowed(
          nowMs: 10300,
          lastColorSwapMs: 10000,
          bpm: 96,
          minGapFrac: 0.7,
        ),
        isFalse,
      );
    });

    test('absolute 250ms floor applies even with frac 0', () {
      expect(
        colorSwapAllowed(
          nowMs: 10200,
          lastColorSwapMs: 10000,
          bpm: 96,
          minGapFrac: 0,
        ),
        isFalse,
      );
      expect(
        colorSwapAllowed(
          nowMs: 10260,
          lastColorSwapMs: 10000,
          bpm: 96,
          minGapFrac: 0,
        ),
        isTrue,
      );
    });

    test('bpm 0 disables frac gate but keeps absolute floor', () {
      expect(
        colorSwapAllowed(
          nowMs: 10240,
          lastColorSwapMs: 10000,
          bpm: 0,
          minGapFrac: 0.7,
        ),
        isFalse,
      );
      expect(
        colorSwapAllowed(
          nowMs: 10251,
          lastColorSwapMs: 10000,
          bpm: 0,
          minGapFrac: 0.7,
        ),
        isTrue,
      );
    });

    test('first swap is always allowed', () {
      expect(
        colorSwapAllowed(
          nowMs: 5,
          lastColorSwapMs: 0,
          bpm: 96,
          minGapFrac: 0.7,
        ),
        isTrue,
      );
      expect(
        colorSwapAllowed(
          nowMs: 5,
          lastColorSwapMs: -1,
          bpm: 96,
          minGapFrac: 0.7,
        ),
        isTrue,
      );
    });

    test('frac is clamped to 0.95', () {
      // 60 BPM -> beat 1000ms; frac 2.0 clamps to 0.95 -> min 950ms.
      expect(
        colorSwapAllowed(
          nowMs: 10960,
          lastColorSwapMs: 10000,
          bpm: 60,
          minGapFrac: 2.0,
        ),
        isTrue,
      );
      expect(
        colorSwapAllowed(
          nowMs: 10940,
          lastColorSwapMs: 10000,
          bpm: 60,
          minGapFrac: 2.0,
        ),
        isFalse,
      );
    });

    test('at 180 BPM every on-beat fire passes (floor dominates)', () {
      // beat 333ms, frac 0.7 -> 233ms < absolute 250ms floor; gap of one
      // full beat (333ms) must pass.
      expect(
        colorSwapAllowed(
          nowMs: 10333,
          lastColorSwapMs: 10000,
          bpm: 180,
          minGapFrac: 0.7,
        ),
        isTrue,
      );
    });
  });

  group('colorFoldStride', () {
    test('no fold at normal tempi (beatMs >= foldMinMs)', () {
      // 96 BPM -> 625ms beat, fold 380 -> stride 1.
      expect(colorFoldStride(bpm: 96, foldMinMs: 380), 1);
      // 155 BPM -> 387ms beat, still >= 380 -> stride 1.
      expect(colorFoldStride(bpm: 155, foldMinMs: 380), 1);
    });

    test('double-tempo octave lock folds to the true beat', () {
      // 192 BPM (octave lock of 96) -> 312.5ms beat, 380/312.5 = 1.216 ->
      // ceil 2: colour every 2nd fire = every true 96-BPM beat.
      expect(colorFoldStride(bpm: 192, foldMinMs: 380), 2);
    });

    test('extreme tempi fold deeper but clamp at maxStride', () {
      // 400 BPM -> 150ms beat -> ceil(380/150) = 3.
      expect(colorFoldStride(bpm: 400, foldMinMs: 380), 3);
      // Pathological tempo clamps at 8.
      expect(colorFoldStride(bpm: 4000, foldMinMs: 380), 8);
    });

    test('disabled by foldMinMs 0 or missing bpm', () {
      expect(colorFoldStride(bpm: 192, foldMinMs: 0), 1);
      expect(colorFoldStride(bpm: 0, foldMinMs: 380), 1);
    });
  });
}

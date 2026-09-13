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

    test('absolute 334ms floor applies even with frac 0', () {
      // Raised 250 -> 334 on 2026-09-13: 4 Hz was priced on the claim that a
      // colour swap carries no luminance change, and four of six shipping
      // palettes step across ΔL 0.395-1.000. 334 ms = the WCAG 2.3.1 3 Hz cap.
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
          nowMs: 10333,
          lastColorSwapMs: 10000,
          bpm: 96,
          minGapFrac: 0,
        ),
        isFalse,
      );
      expect(
        colorSwapAllowed(
          nowMs: 10334,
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
          nowMs: 10334,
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

    test('at 180 BPM a colour per beat is now refused, a colour per bar passes',
        () {
      // beat 333ms sits just under the 334ms WCAG floor, so colour-per-beat is
      // no longer legal at this tempo — deliberately. The stride logic already
      // runs stride >= 2 above ~115 BPM (_strideBandMinMs 560), so the visible
      // cadence does not change; what changes is that no path can talk its way
      // past 3 Hz. Two beats (667ms) pass.
      expect(
        colorSwapAllowed(
          nowMs: 10333,
          lastColorSwapMs: 10000,
          bpm: 180,
          minGapFrac: 0.7,
        ),
        isFalse,
      );
      expect(
        colorSwapAllowed(
          nowMs: 10667,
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

  group('barDivisorAtMost', () {
    test('snaps to the largest divisor of the bar not exceeding desired', () {
      expect(barDivisorAtMost(2, 4), 2); // 0,2
      expect(barDivisorAtMost(4, 4), 4); // 0 only
      expect(barDivisorAtMost(1, 4), 1); // every beat
      // 3 does not divide a 4-beat bar → snap DOWN to 2, never 3 (which would
      // land 0,3,2,1 across bars — irregular).
      expect(barDivisorAtMost(3, 4), 2);
    });

    test('3/4 has no even divisor so min-stride 2 falls back to 1', () {
      expect(barDivisorAtMost(2, 3), 1);
      expect(barDivisorAtMost(3, 3), 3);
    });

    test('6/8 exposes 2 and 3', () {
      expect(barDivisorAtMost(2, 6), 2);
      expect(barDivisorAtMost(3, 6), 3);
      expect(barDivisorAtMost(5, 6), 3); // no divisor 4 or 5 → 3
    });

    test('guards bad inputs', () {
      expect(barDivisorAtMost(2, 0), 2); // beatsPerBar 0 → treated as 4
      expect(barDivisorAtMost(0, 4), 1); // desired < 1 → floor 1
    });
  });

  group('anchoredStrideAllows', () {
    test('min-stride 2 swaps only on beats 0 and 2 of a 4-bar', () {
      // desired 1 (no fold) is floored to min-stride 2 → stride 2.
      expect(
        anchoredStrideAllows(
            beatInBar: 0, beatsPerBar: 4, desiredStride: 1, firesSinceSwap: 1),
        isTrue,
      );
      expect(
        anchoredStrideAllows(
            beatInBar: 2, beatsPerBar: 4, desiredStride: 1, firesSinceSwap: 1),
        isTrue,
      );
      expect(
        anchoredStrideAllows(
            beatInBar: 1, beatsPerBar: 4, desiredStride: 1, firesSinceSwap: 1),
        isFalse,
      );
      expect(
        anchoredStrideAllows(
            beatInBar: 3, beatsPerBar: 4, desiredStride: 1, firesSinceSwap: 1),
        isFalse,
      );
    });

    test('liveness rescue swaps off-anchor after 2x stride fires', () {
      // stride 2, off-anchor beat 1: held for 4 fires → rescue fires.
      expect(
        anchoredStrideAllows(
            beatInBar: 1, beatsPerBar: 4, desiredStride: 1, firesSinceSwap: 3),
        isFalse,
      );
      expect(
        anchoredStrideAllows(
            beatInBar: 1, beatsPerBar: 4, desiredStride: 1, firesSinceSwap: 4),
        isTrue,
      );
    });

    test('unknown bar position falls back to plain fire-count stride', () {
      expect(
        anchoredStrideAllows(
            beatInBar: -1, beatsPerBar: 4, desiredStride: 2, firesSinceSwap: 1),
        isFalse,
      );
      expect(
        anchoredStrideAllows(
            beatInBar: -1, beatsPerBar: 4, desiredStride: 2, firesSinceSwap: 2),
        isTrue,
      );
    });

    test('odd fold stride snaps to a bar divisor (3 -> 2)', () {
      // desired 3 snaps to stride 2 → beat 2 swaps, beat 1 waits for rescue.
      expect(
        anchoredStrideAllows(
            beatInBar: 2, beatsPerBar: 4, desiredStride: 3, firesSinceSwap: 1),
        isTrue,
      );
      expect(
        anchoredStrideAllows(
            beatInBar: 1, beatsPerBar: 4, desiredStride: 3, firesSinceSwap: 1),
        isFalse,
      );
    });

    test('deep fold (stride 4) swaps on the downbeat only', () {
      expect(
        anchoredStrideAllows(
            beatInBar: 0, beatsPerBar: 4, desiredStride: 4, firesSinceSwap: 1),
        isTrue,
      );
      expect(
        anchoredStrideAllows(
            beatInBar: 2, beatsPerBar: 4, desiredStride: 4, firesSinceSwap: 1),
        isFalse,
      );
      // rescue at 2x stride = 8 fires.
      expect(
        anchoredStrideAllows(
            beatInBar: 2, beatsPerBar: 4, desiredStride: 4, firesSinceSwap: 8),
        isTrue,
      );
    });
  });
}

import 'package:crowd/audio/grid_offset_probe.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reference implementation of SwapEffect's goff math (visualizer_effects.dart)
/// — the probe must reproduce this exactly for identical inputs.
double _refOffset(double bpm, double msToNextBeat) {
  final beatMs = 60000.0 / bpm;
  final toNext = msToNextBeat;
  return toNext <= beatMs / 2 ? toNext : -(beatMs - toNext);
}

void main() {
  group('GridOffsetProbe', () {
    test('OFF by default → never emits', () {
      final p = GridOffsetProbe();
      expect(p.enabled, isFalse);
      // A clean rising edge that WOULD fire if enabled.
      expect(
        p.step(gatedOnset: 0.0, notSearching: true, bpm: 120, msToNextBeat: 100),
        isNull,
      );
      expect(
        p.step(gatedOnset: 0.9, notSearching: true, bpm: 120, msToNextBeat: 100),
        isNull,
      );
    });

    test('enable via remote config', () {
      final p = GridOffsetProbe();
      p.applyRemoteConfig({'ugoff_enabled': 1});
      expect(p.enabled, isTrue);
      p.applyRemoteConfig({'ugoff_enabled': 0});
      expect(p.enabled, isFalse);
    });

    test('fires only on rising edge, matches SwapEffect goff math', () {
      final p = GridOffsetProbe()..applyRemoteConfig({'ugoff_enabled': 1});
      // Below threshold → no edge.
      expect(
        p.step(gatedOnset: 0.2, notSearching: true, bpm: 128, msToNextBeat: 40),
        isNull,
      );
      // Rising edge (0.2 → 0.9): grid nearly on the next beat (toNext small,
      // < beatMs/2) → positive offset = grid late. Must equal the reference.
      final off = p.step(
          gatedOnset: 0.9, notSearching: true, bpm: 128, msToNextBeat: 40);
      expect(off, isNotNull);
      expect(off, closeTo(_refOffset(128, 40), 1e-9));
      expect(off! > 0, isTrue);
      // Held high → no second fire (not a rising edge).
      expect(
        p.step(gatedOnset: 0.95, notSearching: true, bpm: 128, msToNextBeat: 40),
        isNull,
      );
    });

    test('grid early → negative offset (toNext > beatMs/2)', () {
      final p = GridOffsetProbe()..applyRemoteConfig({'ugoff_enabled': 1});
      p.step(gatedOnset: 0.0, notSearching: true, bpm: 120, msToNextBeat: 400);
      final beatMs = 60000.0 / 120; // 500ms
      final off = p.step(
          gatedOnset: 0.8, notSearching: true, bpm: 120, msToNextBeat: 400);
      expect(off, closeTo(_refOffset(120, 400), 1e-9));
      expect(off! < 0, isTrue); // 400 > 250 → -(500-400) = -100
      expect(off, closeTo(-(beatMs - 400), 1e-9));
    });

    test('suppressed while searching or bpm/msToNext invalid', () {
      final p = GridOffsetProbe()..applyRemoteConfig({'ugoff_enabled': 1});
      p.step(gatedOnset: 0.0, notSearching: false, bpm: 120, msToNextBeat: 100);
      expect(
        p.step(gatedOnset: 0.9, notSearching: false, bpm: 120, msToNextBeat: 100),
        isNull,
      );
      p.reset();
      p.step(gatedOnset: 0.0, notSearching: true, bpm: 0, msToNextBeat: 100);
      expect(
        p.step(gatedOnset: 0.9, notSearching: true, bpm: 0, msToNextBeat: 100),
        isNull,
      );
      p.reset();
      p.step(gatedOnset: 0.0, notSearching: true, bpm: 120, msToNextBeat: 0);
      expect(
        p.step(gatedOnset: 0.9, notSearching: true, bpm: 120, msToNextBeat: 0),
        isNull,
      );
    });

    test('reset clears the edge detector (next high is a fresh edge)', () {
      final p = GridOffsetProbe()..applyRemoteConfig({'ugoff_enabled': 1});
      p.step(gatedOnset: 0.9, notSearching: true, bpm: 120, msToNextBeat: 50);
      p.reset(); // prevGatedOnset → 0
      final off = p.step(
          gatedOnset: 0.9, notSearching: true, bpm: 120, msToNextBeat: 50);
      expect(off, isNotNull); // treated as a rising edge again after reset
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';

void main() {
  group('dwellBypassesDwell', () {
    test('the shipped 0.45 bar is wide open on the Dart source', () {
      // BeatDetector confidence plateaus at 0.85 while locked, so the EMA sits
      // far above the bar for a whole session: 17 bypasses, 1 commit.
      expect(
        dwellBypassesDwell(confEma: 0.85, bypassConf: 0.45),
        isTrue,
      );
    });

    test('the same bar was genuinely restrictive on the native PLL', () {
      // The native windowed conf EMA lives at 0.14-0.29 — the bar was written
      // against that signal, where the bypass really was the exception.
      for (final ema in [0.14, 0.22, 0.29]) {
        expect(dwellBypassesDwell(confEma: ema, bypassConf: 0.45), isFalse);
      }
    });

    test('raising the bar above the plateau closes it again', () {
      expect(dwellBypassesDwell(confEma: 0.85, bypassConf: 0.95), isFalse);
      expect(dwellBypassesDwell(confEma: 0.90, bypassConf: 0.95), isFalse);
      // A grid that really is maximally confident still passes at once.
      expect(dwellBypassesDwell(confEma: 0.97, bypassConf: 0.95), isTrue);
    });

    test('the comparison is inclusive at the bar', () {
      expect(dwellBypassesDwell(confEma: 0.45, bypassConf: 0.45), isTrue);
      expect(dwellBypassesDwell(confEma: 0.4499, bypassConf: 0.45), isFalse);
    });
  });
}

// test/features/visualizer/swap_count_paths_test.dart
//
// Every visible colour flip must be counted, whichever path decided it.
//
// Group sessions ee9e4edd and 67130eab (1.4.9, 2026-09-07) reported
// swap_count = 0 for 39 and 14 minutes while the screen was demonstrably
// flipping — the same sessions logged 2695 and 859 grid_swap events. The host
// runs with `followerMode = _gridActiveHost`, which returns out of
// onAnalyzedAudio before any `_commit*` path, so the only site that used to
// report a swap was never reached. The report's swap_drought scanner then
// produced 2830 s of "no visual swap while music playing" against a working
// show, and group mode had no drought monitor at all.
//
// These tests try to break the fix from both sides: a flip through the host
// grid must count exactly once, and an assignment that changes nothing must not
// count at all (two grid boundaries crossed in one frame land on the same
// parity, and the basic show writes the same value on every rendered frame).
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/beta_telemetry_service.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

void main() {
  setUp(() => BetaTelemetryService.debugArmCounters('test-session'));

  group('applyHostSwap (group host + follower)', () {
    test('each flip counts exactly once', () {
      final eff = SwapEffect();
      expect(eff.isShowingA, isTrue);

      eff.applyHostSwap(false);
      expect(eff.isShowingA, isFalse);
      expect(BetaTelemetryService.winSwapCount, 1);

      eff.applyHostSwap(true);
      expect(BetaTelemetryService.winSwapCount, 2);
    });

    test('repeating the current colour is not a swap', () {
      final eff = SwapEffect();
      eff.applyHostSwap(true); // already showing A
      eff.applyHostSwap(true);
      expect(BetaTelemetryService.winSwapCount, 0,
          reason: 'nothing changed on screen');

      eff.applyHostSwap(false);
      eff.applyHostSwap(false);
      expect(BetaTelemetryService.winSwapCount, 1,
          reason: 'one visible change, two calls');
    });

    test('a long alternating grid run counts one per boundary', () {
      final eff = SwapEffect();
      for (var i = 0; i < 64; i++) {
        eff.applyHostSwap(i.isOdd);
      }
      expect(BetaTelemetryService.winSwapCount, 64);
    });

    test('gs_flip_floor_enabled defers rapid flips under 334ms until tickHostSwap', () {
      final eff = SwapEffect();
      eff.applyRemoteConfig({'gs_flip_floor_enabled': 1.0});

      // Initial flip at 1000ms
      eff.applyHostSwap(false, nowMs: 1000);
      expect(eff.isShowingA, isFalse);
      expect(BetaTelemetryService.winSwapCount, 1);

      // Rapid flip at 1050ms (gap 50ms < 334ms) -> deferred
      eff.applyHostSwap(true, nowMs: 1050);
      expect(eff.isShowingA, isFalse, reason: 'deferred by 334ms floor');
      expect(BetaTelemetryService.winSwapCount, 1);

      // tick before floor
      eff.tickHostSwap(1200);
      expect(eff.isShowingA, isFalse);

      // tick after floor (1334ms) -> releases deferred flip!
      eff.tickHostSwap(1334);
      expect(eff.isShowingA, isTrue);
      expect(BetaTelemetryService.winSwapCount, 2);
    });
  });

  test('reset() restores colour A without counting a swap', () {
    final eff = SwapEffect();
    eff.applyHostSwap(false);
    expect(BetaTelemetryService.winSwapCount, 1);

    eff.reset();
    expect(eff.isShowingA, isTrue, reason: 'reset shows A again');
    expect(BetaTelemetryService.winSwapCount, 1,
        reason: 'a reset is not a visual event');
  });
}

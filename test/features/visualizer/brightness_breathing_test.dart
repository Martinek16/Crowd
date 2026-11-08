import 'package:crowd/features/visualizer/brightness_breathing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BrightnessBreathing', () {
    test('defaults to disabled with safe parameters', () {
      final b = BrightnessBreathing();
      expect(b.enabled, isFalse);
      expect(b.tauMs, 2500.0);
      expect(b.depth, 0.30);
      expect(b.holdDelayMs, 250.0);
    });

    test('remote config parses and clamps values', () {
      final b = BrightnessBreathing()
        ..applyRemoteConfig({
          'brt_decay_enabled': 1.0,
          'brt_decay_tau_ms': 3000.0,
          'brt_decay_depth': 0.40,
          'brt_decay_delay_ms': 300.0,
        });
      expect(b.enabled, isTrue);
      expect(b.tauMs, 3000.0);
      expect(b.depth, 0.40);
      expect(b.holdDelayMs, 300.0);

      // Clamping limits
      b.applyRemoteConfig({
        'brt_decay_tau_ms': 100.0,
        'brt_decay_depth': 0.99,
        'brt_decay_delay_ms': 5000.0,
      });
      expect(b.tauMs, 800.0);
      expect(b.depth, 0.60);
      expect(b.holdDelayMs, 1000.0);
    });

    test('onColorSwap initializes swapBaseBrightness based on tempo and energy', () {
      final b = BrightnessBreathing()..enabled = true;
      const floor = 0.20;
      const ceiling = 0.80;

      // High tempo (140 BPM) & high energy (1.0)
      b.onColorSwap(
        nowMs: 1000.0,
        bpm: 140.0,
        energy: 1.0,
        floor: floor,
        ceiling: ceiling,
      );
      expect(b.swapBaseBrightness, closeTo(0.80, 0.01));
      expect(b.lastSwapMs, 1000.0);

      // Mid tempo (105 BPM) & mid energy (0.5)
      b.onColorSwap(
        nowMs: 2000.0,
        bpm: 105.0,
        energy: 0.5,
        floor: floor,
        ceiling: ceiling,
      );
      // bpmFactor = (105 - 70) / 70 = 0.5, energy = 0.5 -> swapLvl = 0.5
      // target = 0.20 + 0.5 * 0.60 = 0.50
      expect(b.swapBaseBrightness, closeTo(0.50, 0.01));

      // Boosting override hits ceiling
      b.onColorSwap(
        nowMs: 3000.0,
        bpm: 80.0,
        energy: 0.2,
        floor: floor,
        ceiling: ceiling,
        isBoosting: true,
      );
      expect(b.swapBaseBrightness, closeTo(ceiling, 0.001));
    });

    test('hold decay breathes downwards smoothly and stays within depth limits', () {
      final b = BrightnessBreathing()
        ..enabled = true
        ..tauMs = 2000.0
        ..depth = 0.40
        ..holdDelayMs = 200.0;

      const floor = 0.20;
      const ceiling = 0.80;

      b.onColorSwap(
        nowMs: 1000.0,
        bpm: 140.0,
        energy: 1.0,
        floor: floor,
        ceiling: ceiling,
      );
      // swapBaseBrightness = 0.80.
      // decayFloor = 0.20 + (1 - 0.40) * (0.80 - 0.20) = 0.20 + 0.36 = 0.56.

      // Within holdDelayMs (100ms after swap) -> no decay yet
      expect(
        b.targetBrightness(nowMs: 1100.0, floor: floor, ceiling: ceiling),
        closeTo(0.80, 0.001),
      );

      // At 1200ms (exactly at delay) -> still full brightness
      expect(
        b.targetBrightness(nowMs: 1200.0, floor: floor, ceiling: ceiling),
        closeTo(0.80, 0.001),
      );

      // At 3200ms (delay + tau = 200ms + 2000ms = 2200ms after swap):
      // decay = exp(-1) ≈ 0.3679
      // target = 0.56 + (0.80 - 0.56) * 0.3679 = 0.56 + 0.0883 = 0.6483
      expect(
        b.targetBrightness(nowMs: 3200.0, floor: floor, ceiling: ceiling),
        closeTo(0.648, 0.01),
      );

      // Long hold at 15000ms -> asymptotic near decayFloor (0.56)
      expect(
        b.targetBrightness(nowMs: 15000.0, floor: floor, ceiling: ceiling),
        closeTo(0.56, 0.01),
      );
    });

    test('new swap lifts brightness immediately to new base level', () {
      final b = BrightnessBreathing()
        ..enabled = true
        ..tauMs = 1500.0
        ..depth = 0.50
        ..holdDelayMs = 200.0;

      const floor = 0.20;
      const ceiling = 0.80;

      // Initial swap at t=1000ms
      b.onColorSwap(
        nowMs: 1000.0,
        bpm: 120.0,
        energy: 0.8,
        floor: floor,
        ceiling: ceiling,
      );

      // Fast forward 5 seconds: decayed down
      final decayed = b.targetBrightness(nowMs: 6000.0, floor: floor, ceiling: ceiling);
      expect(decayed, lessThan(0.55));

      // Next swap hits at t=6000ms
      b.onColorSwap(
        nowMs: 6000.0,
        bpm: 120.0,
        energy: 0.8,
        floor: floor,
        ceiling: ceiling,
      );

      // Immediately upon swap at t=6000ms: target is fully restored!
      final lifted = b.targetBrightness(nowMs: 6000.0, floor: floor, ceiling: ceiling);
      expect(lifted, closeTo(b.swapBaseBrightness, 0.001));
      expect(lifted - decayed, greaterThan(0.15),
          reason: 'Provides substantial contrast step masked by color swap');
    });

    test('reset clears swap memory and restores safe defaults', () {
      final b = BrightnessBreathing()..enabled = true;
      const floor = 0.20;
      const ceiling = 0.80;

      b.onColorSwap(
        nowMs: 5000.0,
        bpm: 130.0,
        energy: 0.9,
        floor: floor,
        ceiling: ceiling,
      );
      expect(b.lastSwapMs, 5000.0);
      expect(b.swapBaseBrightness, greaterThan(0.5));

      b.reset();
      expect(b.lastSwapMs, -1.0);
      expect(b.swapBaseBrightness, 0.5);

      // Without any swap, targetBrightness safely returns clamped fallback
      expect(
        b.targetBrightness(nowMs: 10000.0, floor: floor, ceiling: ceiling),
        closeTo(0.50, 0.001),
      );
    });
  });
}

// test/features/visualizer/camera_brand_gate_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/device/device_checker.dart';
import 'package:crowd/features/visualizer/camera_brand_gate.dart';

RuntimeState runtime({
  double battery = 1.0,
  bool lowPower = false,
  ThermalState thermal = ThermalState.nominal,
}) {
  return RuntimeState(
    batteryLevel: battery,
    isLowPowerMode: lowPower,
    thermalState: thermal,
    micGranted: true,
  );
}

void main() {
  group('canRunHiddenBrand', () {
    test('passes on a capable high-refresh device', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120,
          measuredHz: 115,
          dpr: 3.0,
          runtime: runtime(),
        ),
        isTrue,
      );
    });

    test('passes exactly at every threshold boundary (inclusive lower edges)', () {
      expect(
        canRunHiddenBrand(
          panelHz: 90.0,
          measuredHz: 85.0,
          dpr: 2.5,
          runtime: runtime(battery: 0.20),
        ),
        isTrue,
      );
    });

    // Per-threshold just-below cases. The bundled all-boundaries test above
    // proves the inclusive edges pass together, but it cannot prove each guard
    // is wired to the *right* variable: a regression that swapped two checks, or
    // used <= instead of <, would still pass it. Each case below nudges exactly
    // ONE dimension one epsilon under its limit while all others sit at a safe
    // value, so a failure localises to a single guard.

    test('fails when panelHz is one epsilon under 90', () {
      expect(
        canRunHiddenBrand(
          panelHz: 89.99, measuredHz: 115, dpr: 3.0, runtime: runtime(),
        ),
        isFalse,
      );
    });

    test('fails when lastFrameMs exceeds 16.7 ms (frame drop)', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120, measuredHz: 115, dpr: 3.0, runtime: runtime(), lastFrameMs: 20.0,
        ),
        isFalse,
      );
    });

    test('passes when lastFrameMs is within 16.7 ms boundary', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120, measuredHz: 115, dpr: 3.0, runtime: runtime(), lastFrameMs: 11.1,
        ),
        isTrue,
      );
    });

    test('fails when measuredHz is one epsilon under 85', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120, measuredHz: 84.99, dpr: 3.0, runtime: runtime(),
        ),
        isFalse,
      );
    });

    test('fails when dpr is one epsilon under 2.5', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120, measuredHz: 115, dpr: 2.49, runtime: runtime(),
        ),
        isFalse,
      );
    });

    test('fails when battery is one epsilon under 0.20', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120, measuredHz: 115, dpr: 3.0, runtime: runtime(battery: 0.1999),
        ),
        isFalse,
      );
    });

    test('fails when fps is still unmeasured (measuredHz == 0)', () {
      // measuredFpsFromFrameTimes returns 0 until 30 samples accrue; the gate
      // must treat "unknown fps" as not-yet-safe rather than letting a capable
      // panel through before any real frame rate has been observed.
      expect(
        canRunHiddenBrand(
          panelHz: 120, measuredHz: 0.0, dpr: 3.0, runtime: runtime(),
        ),
        isFalse,
      );
    });

    test('fails when the panel cannot sustain 90 Hz', () {
      expect(
        canRunHiddenBrand(
          panelHz: 60,
          measuredHz: 60,
          dpr: 3.0,
          runtime: runtime(),
        ),
        isFalse,
      );
    });

    test('fails when the achieved frame rate is below 85', () {
      // 120 Hz panel but Flutter is only rendering at 60 — the complementary
      // pair would drop to 30 Hz per phase and flicker visibly.
      expect(
        canRunHiddenBrand(
          panelHz: 120,
          measuredHz: 60,
          dpr: 3.0,
          runtime: runtime(),
        ),
        isFalse,
      );
    });

    test('fails on a low-density display', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120,
          measuredHz: 115,
          dpr: 2.0,
          runtime: runtime(),
        ),
        isFalse,
      );
    });

    test('fails when battery is below 20 percent', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120,
          measuredHz: 115,
          dpr: 3.0,
          runtime: runtime(battery: 0.19),
        ),
        isFalse,
      );
    });

    test('fails in low-power mode', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120,
          measuredHz: 115,
          dpr: 3.0,
          runtime: runtime(lowPower: true),
        ),
        isFalse,
      );
    });

    test('fails under thermal pressure (shouldReduceQuality)', () {
      expect(
        canRunHiddenBrand(
          panelHz: 120,
          measuredHz: 115,
          dpr: 3.0,
          runtime: runtime(thermal: ThermalState.serious),
        ),
        isFalse,
      );
    });
  });

  group('measuredFpsFromFrameTimes', () {
    test('returns 0 with too few samples', () {
      expect(measuredFpsFromFrameTimes(List.filled(29, 16.7)), 0.0);
    });

    test('computes ~60 fps from steady 16.67 ms frames', () {
      final fps = measuredFpsFromFrameTimes(List.filled(100, 16.67));
      expect(fps, closeTo(60.0, 0.5));
    });

    test('p95 penalises slow frames (jank pulls fps down)', () {
      // 90 fast frames + 10 very slow ones ⇒ the p95 index lands on a slow
      // (50 ms ⇒ 20 fps) frame, so the gate sees the jank rather than the mean.
      final times = <double>[...List.filled(90, 8.0), ...List.filled(10, 50.0)];
      final fps = measuredFpsFromFrameTimes(times);
      expect(fps, lessThan(30.0));
    });
  });
}

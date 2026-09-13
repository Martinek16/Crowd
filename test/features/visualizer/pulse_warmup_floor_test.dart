// test/features/visualizer/pulse_warmup_floor_test.dart
//
// se_pulse_warmup_floor — the per-beat brightness pulse is scaled down while
// the grid is still unconfident, so the first seconds of a session no longer
// read as hard brightness steps ("different shades flickering", field report
// 2026-08-14).
//
// These tests try to break it: the ramp must be monotonic and never exceed the
// configured gain, and out-of-range config must be clamped rather than
// producing a dark screen.
//
// 2026-09-13 (§12.6): the compile-time gain is now 0.0, so every case below
// sets `se_pulse_gain` explicitly. The warm-up ramp is a shape, and the shape
// is what these tests are for; the value it scales is a separate question,
// answered by `default_safety_test.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

void main() {
  group('pulseGainAt', () {
    test('floor 1.0 is inert — full gain at every confidence', () {
      final eff = SwapEffect()..applyRemoteConfig({'se_pulse_gain': 0.30});
      for (var c = 0.0; c <= 1.0; c += 0.05) {
        expect(eff.pulseGainAt(c), 0.30, reason: 'conf=$c');
      }
    });

    test('explicit floor 1.0 stays identical to the unset path', () {
      final ref = SwapEffect()..applyRemoteConfig({'se_pulse_gain': 0.30});
      final off = SwapEffect()..applyRemoteConfig(
          {'se_pulse_gain': 0.30, 'se_pulse_warmup_floor': 1.0});
      for (var c = 0.0; c <= 1.0; c += 0.05) {
        expect(off.pulseGainAt(c), ref.pulseGainAt(c), reason: 'conf=$c');
      }
    });

    test('floor applies at zero confidence and full gain is restored at the '
        'warm-up threshold', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(
            {'se_pulse_gain': 0.30, 'se_pulse_warmup_floor': 0.4});
      expect(eff.pulseGainAt(0.0), closeTo(0.30 * 0.4, 1e-9));
      // _warmupConfThresh is 0.28; at and above it the ramp is saturated.
      expect(eff.pulseGainAt(0.28), closeTo(0.30, 1e-9));
      expect(eff.pulseGainAt(0.9), closeTo(0.30, 1e-9));
    });

    test('ramp is monotonic and never overshoots the configured gain', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(
            {'se_pulse_gain': 0.30, 'se_pulse_warmup_floor': 0.35});
      var prev = -1.0;
      for (var c = 0.0; c <= 1.0; c += 0.01) {
        final g = eff.pulseGainAt(c);
        expect(g, greaterThanOrEqualTo(prev), reason: 'conf=$c');
        expect(g, lessThanOrEqualTo(0.30 + 1e-9), reason: 'conf=$c');
        prev = g;
      }
    });

    test('never blacks the pulse out — floor is clamped to 0.2', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(
            {'se_pulse_gain': 0.30, 'se_pulse_warmup_floor': 0.0});
      expect(eff.pulseGainAt(0.0), closeTo(0.30 * 0.2, 1e-9));
      final over = SwapEffect()..applyRemoteConfig(
          {'se_pulse_gain': 0.30, 'se_pulse_warmup_floor': 3.0});
      expect(over.pulseGainAt(0.0), 0.30);
    });

    test('scales with a remote se_pulse_gain, AFTER the 0.30 clamp', () {
      // 0.5 is clamped to 0.30 (§11.5), so the warm-up floor scales the
      // clamped value, not the requested one. Asserting 0.5 here would have
      // documented a gain the field can no longer produce.
      final eff = SwapEffect()..applyRemoteConfig({
            'se_pulse_gain': 0.5,
            'se_pulse_warmup_floor': 0.5,
          });
      expect(eff.pulseGainAt(0.0), closeTo(0.15, 1e-9));
      expect(eff.pulseGainAt(0.28), closeTo(0.30, 1e-9));
    });
  });
}

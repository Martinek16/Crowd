// test/features/visualizer/fire_lead_clamp_test.dart
//
// §17.1 — the loopback calibration is OPEN-LOOP with an unmeasurable offset,
// so its term must be bounded by something outside itself.
//
// `effectiveFireLeadMs` used to add two separately clamped terms and publish
// the SUM, so neither clamp bounded the result: `AdaptiveFireLead.maxLeadMs`
// (120) bounded only the closed-loop leg, and `se_lat_cal_max_ms` (400)
// bounded only the calibration leg. A device with a stored 252 ms offset and
// `se_lat_cal_enabled = 1` therefore fired 292 ms early — past both ceilings,
// through the gap between them.
//
// The offset cannot be verified on one phone without a camera (§10.1's
// verification clause is retired for exactly that reason), and the closed loop
// is structurally blind to it: goff = (onset + L) - (grid + L), so a constant
// capture latency L is absent from the loop's error signal and no later stage
// corrects a wrong L. Unbounded-unverifiable and bounded-unverifiable are not
// the same risk, and the bound used here is the one that already governs the
// loop — not a new lever.
//
// §14.-1 mutation check: reverting `effectiveFireLeadMs` to the un-clamped sum
// fails the first test with 292 against 120. Confirmed red before the fix.
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the calibration offset cannot escape the fire-lead bounds', () {
    test('a 252 ms stored offset stays inside the loop ceiling', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_lat_cal_enabled': 1.0,
          'se_lat_cal_max_ms': 300.0,
        })
        ..calibrationLatencyLeadMs = 252.0;
      // With no goff samples AdaptiveFireLead returns the base lead (40), so
      // the expected value is deterministic and needs neither audio nor a
      // device: 40 + 252 = 292 before the fix, 120 after it.
      expect(swap.effectiveFireLeadMs, lessThanOrEqualTo(120.0));
    });

    test('a negative offset cannot escape the floor either', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_lat_cal_enabled': 1.0})
        ..calibrationLatencyLeadMs = -30.0;
      expect(swap.effectiveFireLeadMs, greaterThanOrEqualTo(-80.0));
    });

    test('a plausible offset still reaches the chain — the term is bounded, '
        'not removed', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_lat_cal_enabled': 1.0})
        ..calibrationLatencyLeadMs = 40.0;
      // 40 (base) + 40 (offset) is inside the ceiling, so the clamp is a no-op
      // here. Without this the fix would read as "the correction was deleted".
      expect(swap.effectiveFireLeadMs, 80.0);
    });

    test('the kill switch still drops the whole term', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_lat_cal_enabled': 0.0})
        ..calibrationLatencyLeadMs = 252.0;
      expect(swap.effectiveFireLeadMs, 40.0);
    });

    // The group branch in beatTrigger() adds deviceLeadOffsetMs itself rather
    // than reading effectiveFireLeadMs, so clamping only the getter would
    // leave this sibling caller unbounded — the same defect one level down.
    // Both now route through boundedLead().
    test('the group path is bounded too, not only the solo getter', () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'gs_shared_lead_enabled': 1.0,
          'se_lat_cal_enabled': 1.0,
          'se_lat_cal_max_ms': 300.0,
        })
        ..calibrationLatencyLeadMs = 252.0
        ..hostFireLeadMs = 60.0;
      // Host lead 60 is within ±30 of our own 40, so it is adopted: the shared
      // term becomes 60 and the raw sum would be 60 + 252 = 312.
      expect(swap.boundedLead(60.0), lessThanOrEqualTo(120.0));
    });

    test('the group split itself is preserved — the offset is never published',
        () {
      final swap = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_lat_cal_enabled': 1.0})
        ..calibrationLatencyLeadMs = 252.0;
      // What the host publishes is the SHARED term only, and the ceiling on
      // the sum must not pull it down: a bounded local lead would otherwise
      // export this device's latency into the group through the back door.
      expect(swap.sharedFireLeadMs, 40.0);
      // 150 rather than 252: the per-term clamp is se_lat_cal_max_ms, whose
      // Dart default is 150. Both clamps now exist and neither replaces the
      // other — this one bounds the measurement, boundedLead bounds the sum.
      expect(swap.deviceLeadOffsetMs, 150.0);
    });
  });
}

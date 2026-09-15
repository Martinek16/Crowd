// test/features/visualizer/shared_lead_split_test.dart
//
// The group's lead and this device's offset are two numbers, not one.
//
// Until 15. 9. 2026 the host published `adaptiveLead + calibrationOffset` as a
// single field and the ±30 ms guard (gs_shared_lead_max_dev_ms) judged the sum.
// Two phones whose adaptive leads agree exactly, but whose calibration offsets
// differ by 50 ms, have sums 50 ms apart — so the guard rejected the host's
// lead and the shared-lead mechanism fell back to the very local adaptation it
// exists to replace. The reverse is worse: two offsets that happen to cancel
// let the guard ACCEPT a host lead that is genuinely far from this phone's own.
//
// The flag is 0 today, so this is armed rather than broken — which is exactly
// when it is cheap to fix.
import 'package:crowd/audio/adaptive_fire_lead.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the lead is two quantities', () {
    test('the two parts still add up to what the chain is fed', () {
      // The split must not move the number this device fires on. Anything else
      // would be a behaviour change smuggled in as a refactor.
      final eff = SwapEffect()..calibrationLatencyLeadMs = 25.0;
      expect(eff.effectiveFireLeadMs,
          closeTo(eff.sharedFireLeadMs + eff.deviceLeadOffsetMs, 1e-9));
      expect(eff.deviceLeadOffsetMs, closeTo(25.0, 1e-9));
    });

    test('the device offset is NOT in the published half', () {
      // What the host puts on the wire is the group quantity alone.
      final plain = SwapEffect();
      final calibrated = SwapEffect()..calibrationLatencyLeadMs = 25.0;
      expect(calibrated.sharedFireLeadMs, closeTo(plain.sharedFireLeadMs, 1e-9),
          reason: 'this phone published its own hardware to the group');
      expect(calibrated.effectiveFireLeadMs,
          greaterThan(plain.effectiveFireLeadMs),
          reason: 'the offset vanished from the local lead too');
    });

    test('a device offset alone never makes the guard reject the host', () {
      // The case that was armed: same adaptive lead on both phones, offsets
      // 50 ms apart. Judged on the shared half the host's lead is adopted
      // unchanged; judged on the sum it would have been clamped by 20 ms.
      const host = 40.0;
      const localShared = 40.0;
      const maxDev = 30.0;
      const deviceOffset = 50.0;

      final onShared = sharedFireLead(
          localLeadMs: localShared, hostLeadMs: host, maxDeviationMs: maxDev);
      expect(onShared, closeTo(host, 1e-9));

      final onSum = sharedFireLead(
          localLeadMs: localShared + deviceOffset,
          hostLeadMs: host,
          maxDeviationMs: maxDev);
      expect(onSum, isNot(closeTo(host, 1e-9)),
          reason: 'the old shape was already harmless — then this test proves '
              'nothing about the split');
      expect(onSum, closeTo(localShared + deviceOffset - maxDev, 1e-9));
    });

    test('two offsets that cancel no longer hide a bad host lead', () {
      // The direction nobody looks at. Host lead 100 against a local 40 is
      // 60 ms out and must be clamped; on the summed shape a −60 ms device
      // offset made the difference vanish and the guard waved it through.
      const maxDev = 30.0;
      final onShared = sharedFireLead(
          localLeadMs: 40.0, hostLeadMs: 100.0, maxDeviationMs: maxDev);
      expect(onShared, closeTo(70.0, 1e-9), reason: 'it was not clamped');

      final onSum = sharedFireLead(
          localLeadMs: 40.0 + 60.0, hostLeadMs: 100.0, maxDeviationMs: maxDev);
      expect(onSum, closeTo(100.0, 1e-9),
          reason: 'the summed shape did clamp it — then the hazard was not '
              'the one this test describes');
    });

    test('the offset survives the guard — it is added after it', () {
      // Adopting the host must not cost this phone its own hardware
      // correction, or a calibrated device fires at the wrong instant
      // precisely when the group is most coherent.
      const maxDev = 30.0;
      final adopted = sharedFireLead(
          localLeadMs: 40.0, hostLeadMs: 45.0, maxDeviationMs: maxDev);
      const deviceOffset = 25.0;
      expect(adopted + deviceOffset, closeTo(70.0, 1e-9));
    });

    test('with no calibration the split changes nothing at all', () {
      // The field today: nobody has run the calibration, so the offset is 0
      // and the two shapes must be identical to the last bit.
      final eff = SwapEffect();
      expect(eff.deviceLeadOffsetMs, 0.0);
      expect(eff.sharedFireLeadMs, closeTo(eff.effectiveFireLeadMs, 1e-9));
    });
  });
}

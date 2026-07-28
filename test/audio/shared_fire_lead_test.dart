import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/adaptive_fire_lead.dart';
import 'package:crowd/audio/grid_descriptor.dart';

void main() {
  group('sharedFireLead — flag-off / no-host identity', () {
    test('null host lead returns the local lead bit-exact', () {
      for (final local in [-80.0, -12.5, 0.0, 40.0, 85.3, 120.0]) {
        expect(sharedFireLead(localLeadMs: local, hostLeadMs: null), local);
      }
    });

    test('non-finite host lead falls back to local (never NaN out)', () {
      expect(sharedFireLead(localLeadMs: 40, hostLeadMs: double.nan), 40);
      expect(sharedFireLead(localLeadMs: 40, hostLeadMs: double.infinity), 40);
    });
  });

  group('sharedFireLead — adoption within the deviation band', () {
    test('host lead inside ±maxDev is adopted verbatim', () {
      expect(sharedFireLead(localLeadMs: 40, hostLeadMs: 55), 55);
      expect(sharedFireLead(localLeadMs: 40, hostLeadMs: 15), 15);
      expect(sharedFireLead(localLeadMs: 40, hostLeadMs: 70), 70); // edge
      expect(sharedFireLead(localLeadMs: 40, hostLeadMs: 10), 10); // edge
    });

    test('a wildly different host lead is clamped to our own ±maxDev', () {
      // A device whose true mic→pixel latency differs must not be dragged
      // onto the host's physics — it converges as close as the band allows.
      expect(sharedFireLead(localLeadMs: 40, hostLeadMs: 200), 70);
      expect(sharedFireLead(localLeadMs: 40, hostLeadMs: -200), 10);
    });

    test('negative local leads keep the band symmetric around them', () {
      expect(sharedFireLead(localLeadMs: -60, hostLeadMs: 0), -30);
      expect(sharedFireLead(localLeadMs: -60, hostLeadMs: -75), -75);
    });

    test('maxDeviationMs 0 pins the result to the local lead', () {
      expect(
          sharedFireLead(
              localLeadMs: 40, hostLeadMs: 999, maxDeviationMs: 0.0),
          40);
    });

    test('group convergence: every phone moves toward the host, bounded', () {
      // Five phones with independently-converged leads, one shared host lead.
      // The band is per-device, so a device further than maxDev from the host
      // closes exactly maxDev — deliberately: its own mic→pixel latency is
      // real physics and must not be overridden wholesale.
      const host = 85.0;
      const maxDev = 30.0;
      final locals = [-80.0, -10.0, 40.0, 85.0, 120.0];
      final adopted = locals
          .map((l) => sharedFireLead(
              localLeadMs: l, hostLeadMs: host, maxDeviationMs: maxDev))
          .toList();
      for (var i = 0; i < locals.length; i++) {
        final closed = (locals[i] - host).abs() - (adopted[i] - host).abs();
        final expected = (locals[i] - host).abs() < maxDev
            ? (locals[i] - host).abs() // reached the host exactly
            : maxDev;                  // moved the full band toward it
        expect(closed, closeTo(expected, 1e-9), reason: 'device $i');
      }
      double spread(List<double> v) =>
          v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
      expect(spread(locals), 200.0);
      // Both extremes close the full band → spread shrinks by exactly 2·maxDev.
      expect(spread(adopted), closeTo(200.0 - 2 * maxDev, 1e-9));
    });
  });

  group('GridDescriptor — v0x06 lead tail', () {
    GridDescriptor base({int? lead}) => GridDescriptor(
          hostTimeMs: 1234567890,
          anchorHostMs: 1234567000,
          swapStride: 2,
          paletteSeed: 7,
          epoch: 3,
          hostLeadMs: lead,
        );

    test('legacy 20-byte round trip unchanged; lead reads null', () {
      final bytes = base().toBytes();
      expect(bytes.length, GridDescriptor.byteLength);
      final back = GridDescriptor.fromBytes(bytes)!;
      expect(back.hostTimeMs, 1234567890);
      expect(back.anchorHostMs, 1234567000);
      expect(back.swapStride, 2);
      expect(back.paletteSeed, 7);
      expect(back.epoch, 3);
      expect(back.hostLeadMs, isNull);
    });

    test('v2 round trip carries the lead, positive and negative', () {
      for (final lead in [0, 40, 85, -80, 300, -300]) {
        final bytes = base(lead: lead).toBytes();
        expect(bytes.length, GridDescriptor.byteLengthV2);
        expect(GridDescriptor.fromBytes(bytes)!.hostLeadMs, lead);
      }
    });

    test('out-of-range leads are clamped on the wire, not wrapped', () {
      expect(GridDescriptor.fromBytes(base(lead: 5000).toBytes())!.hostLeadMs,
          300);
      expect(GridDescriptor.fromBytes(base(lead: -5000).toBytes())!.hostLeadMs,
          -300);
    });

    test('sentinel survives serialization and decodes as null', () {
      // Regression: clamping the sentinel would turn "no lead" into 300 ms.
      final bytes = base(lead: GridDescriptor.kLeadUnavailable).toBytes();
      expect(bytes.length, GridDescriptor.byteLengthV2);
      expect(GridDescriptor.fromBytes(bytes)!.hostLeadMs, isNull);
    });

    test('new host → old client: first 20 bytes are byte-identical', () {
      final legacy = base().toBytes();
      final withLead = base(lead: 85).toBytes();
      expect(withLead.sublist(0, GridDescriptor.byteLength), legacy);
    });

    test('old host → new client: 20-byte payload yields null lead', () {
      final legacy = base().toBytes();
      expect(GridDescriptor.fromBytes(legacy)!.hostLeadMs, isNull);
    });

    test('writeInto into a 20-byte-tail buffer drops the lead safely', () {
      // A host on the old 97-byte payload must not throw when a lead is set.
      final buf = Uint8List(77 + GridDescriptor.byteLength);
      base(lead: 85).writeInto(buf, 77);
      final back = GridDescriptor.fromBytes(
          Uint8List.sublistView(buf, 77, buf.length))!;
      expect(back.epoch, 3);
      expect(back.hostLeadMs, isNull);
    });

    test('truncated buffer still returns null instead of throwing', () {
      expect(GridDescriptor.fromBytes(Uint8List(19)), isNull);
      // 21 bytes: tail present but incomplete → treated as absent.
      final short = Uint8List.sublistView(base(lead: 85).toBytes(), 0, 21);
      expect(GridDescriptor.fromBytes(short)!.hostLeadMs, isNull);
    });
  });
}

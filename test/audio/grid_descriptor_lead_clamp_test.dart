// test/audio/grid_descriptor_lead_clamp_test.dart
//
// §13-d — the ±300 ms cut on the shared fire lead is counted.
//
// The clamp has been in the codec since the lead tail was added and nothing has
// ever said whether it bit. A lead past 300 ms is either a real device — and
// the group is then wrong by however much was cut — or a runaway loop, and the
// cut hides the runaway. From the outside the two are identical, because the
// number arrives looking exactly like a measured one.
//
// Four counters, not two: a count of cuts without a count of leads carried is a
// numerator with no denominator, and a window with no group traffic would then
// read the same as a window where nothing was cut.
import 'dart:typed_data';

import 'package:crowd/audio/grid_descriptor.dart';
import 'package:flutter_test/flutter_test.dart';

GridDescriptor _d(int? lead) => GridDescriptor(
      hostTimeMs: 1000,
      anchorHostMs: 900,
      swapStride: 2,
      paletteSeed: 0,
      epoch: 3,
      hostLeadMs: lead,
    );

void main() {
  setUp(GridDescriptor.drainLeadClamps);

  group('writing', () {
    test('a lead inside the range counts as carried, not as cut', () {
      _d(120).toBytes();
      final (written, out, _, _) = GridDescriptor.drainLeadClamps();
      expect(written, 1);
      expect(out, 0, reason: '120 ms was reported as cut');
    });

    test('a lead past the range counts as cut, both signs', () {
      _d(500).toBytes();
      _d(-500).toBytes();
      final (written, out, _, _) = GridDescriptor.drainLeadClamps();
      expect(written, 2);
      expect(out, 2, reason: 'the cut was silent');
    });

    test('exactly at the limit is carried, not cut', () {
      _d(GridDescriptor.kLeadWireLimitMs).toBytes();
      _d(-GridDescriptor.kLeadWireLimitMs).toBytes();
      final (written, out, _, _) = GridDescriptor.drainLeadClamps();
      expect(written, 2);
      expect(out, 0, reason: 'the boundary is off by one');
    });

    test('the sentinel is neither carried nor cut', () {
      // "No lead this packet" is not a lead. Counting it would put a number in
      // the denominator for a packet that never carried one — and the sentinel
      // is outside the range, so counting it as cut would be worse still.
      _d(GridDescriptor.kLeadUnavailable).toBytes();
      final (written, out, _, _) = GridDescriptor.drainLeadClamps();
      expect(written, 0);
      expect(out, 0);
    });

    test('a packet with no lead tail counts nothing', () {
      _d(null).toBytes();
      final (written, out, _, _) = GridDescriptor.drainLeadClamps();
      expect(written, 0);
      expect(out, 0);
    });
  });

  group('reading', () {
    Uint8List wire(int raw) {
      final b = Uint8List(GridDescriptor.byteLengthV2);
      _d(0).writeInto(b, 0);
      ByteData.sublistView(b, GridDescriptor.byteLength)
          .setInt16(0, raw, Endian.little);
      GridDescriptor.drainLeadClamps();
      return b;
    }

    test('a lead inside the range counts as carried, not as cut', () {
      GridDescriptor.fromBytes(wire(-200));
      final (_, _, read, cin) = GridDescriptor.drainLeadClamps();
      expect(read, 1);
      expect(cin, 0);
    });

    test('a lead past the range counts as cut, and the value is the cut one',
        () {
      final d = GridDescriptor.fromBytes(wire(4000));
      expect(d!.hostLeadMs, GridDescriptor.kLeadWireLimitMs);
      final (_, _, read, cin) = GridDescriptor.drainLeadClamps();
      expect(read, 1);
      expect(cin, 1, reason: 'a client was cut and said nothing');
    });

    test('the sentinel is neither read nor cut', () {
      GridDescriptor.fromBytes(wire(GridDescriptor.kLeadUnavailable));
      final (_, _, read, cin) = GridDescriptor.drainLeadClamps();
      expect(read, 0);
      expect(cin, 0);
    });

    test('a short packet with no tail counts nothing', () {
      final b = Uint8List(GridDescriptor.byteLength);
      _d(null).writeInto(b, 0);
      GridDescriptor.drainLeadClamps();
      GridDescriptor.fromBytes(b);
      final (_, _, read, cin) = GridDescriptor.drainLeadClamps();
      expect(read, 0);
      expect(cin, 0);
    });
  });

  test('the drain clears, so a window cannot inherit the previous one', () {
    _d(500).toBytes();
    GridDescriptor.drainLeadClamps();
    final (written, out, read, cin) = GridDescriptor.drainLeadClamps();
    expect(<int>[written, out, read, cin], <int>[0, 0, 0, 0]);
  });
}

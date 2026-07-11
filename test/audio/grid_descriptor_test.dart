import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/grid_descriptor.dart';

void main() {
  test('encode/decode round-trips all fields', () {
    const g = GridDescriptor(
      hostTimeMs: 1717000000123,
      anchorHostMs: 1717000000000,
      swapStride: 4,
      paletteSeed: 200,
      epoch: 7,
    );
    final bytes = g.toBytes();
    expect(bytes.length, GridDescriptor.byteLength);

    final back = GridDescriptor.fromBytes(bytes);
    expect(back, isNotNull);
    expect(back!.hostTimeMs, g.hostTimeMs);
    expect(back.anchorHostMs, g.anchorHostMs);
    expect(back.swapStride, g.swapStride);
    expect(back.paletteSeed, g.paletteSeed);
    expect(back.epoch, g.epoch);
  });

  test('writeInto writes at an offset inside a larger buffer', () {
    const g = GridDescriptor(
      hostTimeMs: 42,
      anchorHostMs: 10,
      swapStride: 2,
      paletteSeed: 1,
      epoch: 3,
    );
    final buf = Uint8List(40);
    g.writeInto(buf, 20);
    final view = Uint8List.sublistView(buf, 20, 20 + GridDescriptor.byteLength);
    final back = GridDescriptor.fromBytes(view);
    expect(back, isNotNull);
    expect(back!.anchorHostMs, 10);
    expect(back.epoch, 3);
    // Bytes before the offset stay zero.
    expect(buf.sublist(0, 20).every((b) => b == 0), isTrue);
  });

  test('fromBytes returns null for a short buffer', () {
    expect(GridDescriptor.fromBytes(Uint8List(GridDescriptor.byteLength - 1)),
        isNull);
  });

  test('swapStride clamps to at least 1 on decode', () {
    final buf = Uint8List(GridDescriptor.byteLength);
    // swapStride byte left at 0 — an invalid cadence that would divide-by-zero.
    final back = GridDescriptor.fromBytes(buf);
    expect(back!.swapStride, greaterThanOrEqualTo(1));
  });
}

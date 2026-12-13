import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/beat_clock.dart';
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

  // ── syncTick flags byte: beat-clock state (2026-09-21) ────────────────────
  // Regression: before this codec existed the client never received
  // beatClockState and AnalyzedAudio fell back to `searching`, so FlashEffect,
  // BarsEffect and PulseEffectV2 ran their untrusted paths on every guest.

  group('clock-state flag bits', () {
    test('round-trips every state through a whole flags byte', () {
      for (final state in BeatConfidence.values) {
        final flags = encodeClockStateBits(state);
        expect(decodeClockStateBits(flags), state, reason: state.name);
      }
    });

    test('coexists with the isDownbeat / isDropEdge bits', () {
      for (final state in BeatConfidence.values) {
        for (final base in const [0x00, 0x01, 0x02, 0x03]) {
          final flags = base | encodeClockStateBits(state);
          expect(flags & 0x01, base & 0x01);
          expect(flags & 0x02, base & 0x02);
          expect(decodeClockStateBits(flags), state);
        }
      }
    });

    test('ShowClock beat bit (issue-123) collides with no other bit', () {
      expect(kShowClockBeatFlag & (0x01 | 0x02 | kClockStateFlagMask), 0);
      for (final state in BeatConfidence.values) {
        for (final base in const [0x00, 0x01, 0x02, 0x03]) {
          final flags = base | encodeClockStateBits(state) | kShowClockBeatFlag;
          expect(decodeClockStateBits(flags), state);
          expect(flags & 0x03, base);
          expect(flags & kShowClockBeatFlag, isNot(0));
        }
      }
    });

    test('an old host (bits 2..3 clear) decodes as searching, not locked', () {
      // BeatConfidence.locked is enum index 0, so a raw-index encoding would
      // make a legacy payload claim a locked grid. Wire 0 must mean "absent".
      for (final legacy in const [0x00, 0x01, 0x02, 0x03]) {
        expect(decodeClockStateBits(legacy), BeatConfidence.searching);
      }
    });

    test('a new host leaves bits 0..1 readable by an old client', () {
      // Old parsers only mask 0x01 / 0x02 — the new bits must not collide.
      final flags = 0x01 | 0x02 | encodeClockStateBits(BeatConfidence.locked);
      expect(flags & 0x01, isNot(0)); // isDownbeat still set
      expect(flags & 0x02, isNot(0)); // isDropEdge still set
      expect(flags, lessThanOrEqualTo(0xFF));
    });

    test('the kill switch (no bits written) is bit-exact with the old wire',
        () {
      // gs_state_sync=0 makes the host skip the OR entirely.
      const flagsKilled = 0x01; // isDownbeat only, as a pre-2026-09-21 host
      expect(decodeClockStateBits(flagsKilled), BeatConfidence.searching);
    });
  });
}

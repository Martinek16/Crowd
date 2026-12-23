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

    test('writeShowClockBeat: offsets and flags as the client parses them',
        () {
      final buf = Uint8List(100)..fillRange(0, 100, 0xAB);
      final before = Uint8List.fromList(buf);
      final base = 0x02 | 0x01 | encodeClockStateBits(BeatConfidence.locked);
      var flags = writeShowClockBeat(buf,
          phase: 0.75, msToNext: 125, isBeat: true, downbeat: false, flags: base);
      final bd = ByteData.sublistView(buf);
      expect(bd.getFloat32(48, Endian.little), 0.75); // beatPhase (44 + 4)
      expect(buf[60], 1); // isBeat (44 + 16)
      expect(bd.getFloat32(62, Endian.little), 125); // msToNextBeat (ext 0)
      expect(bd.getFloat32(66, Endian.little), 0.75); // flywheelPhase (ext 4)
      expect(flags & 0x01, 0, reason: 'analyzer downbeat replaced');
      expect(flags & 0x02, 0x02, reason: 'drop bit kept');
      expect(decodeClockStateBits(flags), BeatConfidence.locked);
      expect(flags & kShowClockBeatFlag, kShowClockBeatFlag);
      for (var i = 0; i < 100; i++) {
        if ((i >= 48 && i < 52) || i == 60 || (i >= 62 && i < 70)) continue;
        expect(buf[i], before[i], reason: 'byte $i untouched');
      }
      flags = writeShowClockBeat(buf,
          phase: 0, msToNext: 0, isBeat: true, downbeat: true, flags: 0);
      expect(flags, kShowClockBeatFlag | 0x01);
      flags = writeShowClockBeat(buf,
          phase: 0, msToNext: 0, isBeat: false, downbeat: true, flags: 0);
      expect(flags, kShowClockBeatFlag, reason: 'downbeat only on a beat');
      expect(buf[60], 0);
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

    test('kShowHoldFlag (issue-177) collides with no existing flag bit', () {
      const used = 0x01 | 0x02 | kClockStateFlagMask | kShowClockBeatFlag | 0x20;
      expect(kShowHoldFlag & used, 0);
      expect(decodeShowHoldFlag(used), isFalse);
      expect(decodeShowHoldFlag(used | kShowHoldFlag), isTrue);
    });

    test('writeShowClockBeat with hold=true suppresses beat, downbeat and sets hold bit',
        () {
      final buf = Uint8List(100);
      final base = 0x02 | 0x01 | encodeClockStateBits(BeatConfidence.locked);
      final heldFlags = writeShowClockBeat(
        buf,
        phase: 0.25,
        msToNext: 300,
        isBeat: true,
        downbeat: true,
        flags: base,
        hold: true,
      );
      expect(buf[60], 0, reason: 'Pulse/Flow guests must not fire beats while host holds');
      expect(heldFlags & 0x01, 0, reason: 'downbeat suppressed during hold');
      expect(heldFlags & kShowClockBeatFlag, kShowClockBeatFlag);
      expect(decodeShowHoldFlag(heldFlags), isTrue);
      expect(decodeClockStateBits(heldFlags), BeatConfidence.locked);

      // Releasing hold clears bit 6 and resumes beat emission.
      final liveFlags = writeShowClockBeat(
        buf,
        phase: 0.0,
        msToNext: 500,
        isBeat: true,
        downbeat: true,
        flags: heldFlags,
        hold: false,
      );
      expect(buf[60], 1);
      expect(liveFlags & 0x01, 0x01);
      expect(decodeShowHoldFlag(liveFlags), isFalse);
    });

    test('shouldInvertedGuestTorchRun turns OFF immediately on hostHold', () {
      // Host cycling, host torch OFF -> inverted guest lights up.
      expect(
        shouldInvertedGuestTorchRun(
          hostTorchOn: false,
          hostHold: false,
          nowMs: 10000,
          lastHostTorchChangedMs: 9800,
        ),
        isTrue,
      );
      // Host enters hold -> inverted guest turns OFF at 0 ms (no 2.5 s wait).
      expect(
        shouldInvertedGuestTorchRun(
          hostTorchOn: false,
          hostHold: true,
          nowMs: 10000,
          lastHostTorchChangedMs: 9999,
        ),
        isFalse,
      );
      // Host torch ON -> inverted guest stays OFF.
      expect(
        shouldInvertedGuestTorchRun(
          hostTorchOn: true,
          hostHold: false,
          nowMs: 10000,
          lastHostTorchChangedMs: 9999,
        ),
        isFalse,
      );
      // Legacy host (hostHold=false) stale for >= 2500 ms -> falls back to OFF.
      expect(
        shouldInvertedGuestTorchRun(
          hostTorchOn: false,
          hostHold: false,
          nowMs: 12500,
          lastHostTorchChangedMs: 10000,
        ),
        isFalse,
      );
    });
  });
}

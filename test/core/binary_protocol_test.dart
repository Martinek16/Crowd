import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/binary_protocol.dart';

void main() {
  group('PacketType', () {
    test('fromId returns correct type for known IDs', () {
      expect(PacketType.fromId(0x10), PacketType.joinRequest);
      expect(PacketType.fromId(0x13), PacketType.joinAck);
      expect(PacketType.fromId(0x14), PacketType.joinReject);
      expect(PacketType.fromId(0x20), PacketType.syncTick);
      expect(PacketType.fromId(0x21), PacketType.settingsSync);
      expect(PacketType.fromId(0x22), PacketType.showPhase);
      expect(PacketType.fromId(0x25), PacketType.scheduledCue);
      expect(PacketType.fromId(0x26), PacketType.cueAbort);
      expect(PacketType.fromId(0x30), PacketType.heartbeat);
      expect(PacketType.fromId(0x40), PacketType.audienceCmd);
      expect(PacketType.fromId(0x50), PacketType.roomAnnounce);
    });

    test('every non-unknown PacketType has a unique id and round-trips via fromId', () {
      final seen = <int>{};
      for (final t in PacketType.values) {
        if (t == PacketType.unknown) continue;
        expect(seen.add(t.id), isTrue, reason: 'duplicate id 0x${t.id.toRadixString(16)} for $t');
        // A wire id must decode back to exactly the same enum value.
        expect(PacketType.fromId(t.id), t, reason: 'fromId(0x${t.id.toRadixString(16)}) should be $t');
      }
    });

    test('fromId returns unknown for removed/unrecognised IDs', () {
      expect(PacketType.fromId(0x00), PacketType.unknown);
      expect(PacketType.fromId(0x01), PacketType.unknown); // discoveryPing removed
      expect(PacketType.fromId(0x02), PacketType.unknown); // discoveryPong removed
      expect(PacketType.fromId(0x11), PacketType.unknown); // joinChallenge removed
      expect(PacketType.fromId(0x12), PacketType.unknown); // joinResponse removed
      expect(PacketType.fromId(0x31), PacketType.unknown); // clockPing removed
      expect(PacketType.fromId(0x32), PacketType.unknown); // clockPong removed
      expect(PacketType.fromId(0xAB), PacketType.unknown);
      expect(PacketType.fromId(0xFF), PacketType.unknown);
    });
  });

  group('BinaryPacket.toBytes / fromBytes roundtrip', () {
    test('empty payload roundtrips correctly', () {
      final packet = BinaryPacket(
        type: PacketType.heartbeat,
        sequence: 42,
        payload: Uint8List(0),
      );

      final bytes = packet.toBytes();
      // header: 1 + 4 + 2 = 7 bytes, no payload
      expect(bytes.length, 7);

      final restored = BinaryPacket.fromBytes(bytes);
      expect(restored, isNotNull);
      expect(restored!.type, PacketType.heartbeat);
      expect(restored.sequence, 42);
      expect(restored.payload.length, 0);
    });

    test('payload roundtrips correctly', () {
      final payload = Uint8List.fromList([0x01, 0x02, 0x03, 0xAA, 0xFF]);
      final packet = BinaryPacket(
        type: PacketType.joinRequest,
        sequence: 1234567,
        payload: payload,
      );

      final bytes = packet.toBytes();
      expect(bytes.length, 7 + payload.length);

      final restored = BinaryPacket.fromBytes(bytes);
      expect(restored, isNotNull);
      expect(restored!.type, PacketType.joinRequest);
      expect(restored.sequence, 1234567);
      expect(restored.payload, payload);
    });

    test('61-byte SyncTick payload roundtrips correctly', () {
      final payload = Uint8List(61);
      for (int i = 0; i < 61; i++) { payload[i] = i; }

      final packet = BinaryPacket(
        type: PacketType.syncTick,
        sequence: 0xDEADBEEF,
        payload: payload,
      );

      final bytes = packet.toBytes();
      expect(bytes.length, 68); // 7 header + 61 payload

      final restored = BinaryPacket.fromBytes(bytes);
      expect(restored, isNotNull);
      expect(restored!.type, PacketType.syncTick);
      expect(restored.sequence, 0xDEADBEEF);
      expect(restored.payload, payload);
    });

    test('sequence number uses little-endian encoding', () {
      final packet = BinaryPacket(
        type: PacketType.heartbeat,
        sequence: 0x01020304,
        payload: Uint8List(0),
      );
      final bytes = packet.toBytes();
      // bytes[1..4] = sequence, little-endian
      expect(bytes[1], 0x04);
      expect(bytes[2], 0x03);
      expect(bytes[3], 0x02);
      expect(bytes[4], 0x01);
    });

    test('payload length uses little-endian encoding', () {
      final payload = Uint8List(0x0102); // 258 bytes
      final packet = BinaryPacket(
        type: PacketType.heartbeat,
        sequence: 0,
        payload: payload,
      );
      final bytes = packet.toBytes();
      // bytes[5..6] = payload length, little-endian
      expect(bytes[5], 0x02); // lo
      expect(bytes[6], 0x01); // hi
    });

    test('sourceAddress, nanPeerId and receivedAtMs are passed through fromBytes', () {
      final packet = BinaryPacket(
        type: PacketType.joinAck,
        sequence: 1,
        payload: Uint8List(1),
      );
      final bytes = packet.toBytes();
      final restored = BinaryPacket.fromBytes(
        bytes,
        sourceAddress: '192.168.1.5',
        sourcePort: 4444,
        nanPeerId: 'peer-abc',
        receivedAtMs: 1700000012345,
      );
      expect(restored!.sourceAddress, '192.168.1.5');
      expect(restored.sourcePort, 4444);
      expect(restored.nanPeerId, 'peer-abc');
      expect(restored.receivedAtMs, 1700000012345);

      final withoutRx = BinaryPacket.fromBytes(bytes);
      expect(withoutRx!.receivedAtMs, isNull);
    });
  });

  group('BinaryPacket.fromBytes — invalid input', () {
    test('returns null when data is shorter than 7-byte header', () {
      expect(BinaryPacket.fromBytes(Uint8List(0)), isNull);
      expect(BinaryPacket.fromBytes(Uint8List(6)), isNull);
      expect(BinaryPacket.fromBytes(Uint8List(7)), isNotNull); // exact header, zero payload
    });

    test('returns null when payload length field exceeds actual data', () {
      // Build a packet that claims 10 bytes payload but only has 3
      final bytes = Uint8List(10);
      final view = ByteData.sublistView(bytes);
      view.setUint8(0, PacketType.heartbeat.id);
      view.setUint32(1, 0, Endian.little);
      view.setUint16(5, 10, Endian.little); // claims 10 bytes, but total is only 10 (7 header + 3)
      expect(BinaryPacket.fromBytes(bytes), isNull);
    });

    test('unknown type ID is decoded as PacketType.unknown', () {
      final inner = BinaryPacket(
        type: PacketType.heartbeat,
        sequence: 0,
        payload: Uint8List(0),
      );
      final bytes = inner.toBytes();
      // Overwrite type byte with unknown value
      bytes[0] = 0xEE;
      final decoded = BinaryPacket.fromBytes(bytes);
      expect(decoded, isNotNull);
      expect(decoded!.type, PacketType.unknown);
    });

    test('max sequence number (uint32 max) roundtrips correctly', () {
      final packet = BinaryPacket(
        type: PacketType.heartbeat,
        sequence: 0xFFFFFFFF,
        payload: Uint8List(0),
      );
      final restored = BinaryPacket.fromBytes(packet.toBytes());
      expect(restored!.sequence, 0xFFFFFFFF);
    });
  });

  group('BinaryPacket sequence gap detection', () {
    test('consecutive sequence numbers increment by 1', () {
      int lastSeq = 0;
      for (int i = 1; i <= 10; i++) {
        final packet = BinaryPacket(
          type: PacketType.syncTick,
          sequence: i,
          payload: Uint8List(0),
        );
        final restored = BinaryPacket.fromBytes(packet.toBytes());
        final gap = restored!.sequence - lastSeq;
        expect(gap, 1);
        lastSeq = restored.sequence;
      }
    });

    test('gap > 1 detected correctly (simulates packet loss)', () {
      // seq 5 → seq 8 means gap of 3 (2 lost)
      final p1 = BinaryPacket(type: PacketType.syncTick, sequence: 5, payload: Uint8List(0));
      final p2 = BinaryPacket(type: PacketType.syncTick, sequence: 8, payload: Uint8List(0));
      final r1 = BinaryPacket.fromBytes(p1.toBytes())!;
      final r2 = BinaryPacket.fromBytes(p2.toBytes())!;
      expect(r2.sequence - r1.sequence, 3);
    });
  });

  group('BinaryPacket.fromBytes — framing & trailing data', () {
    // A UDP datagram may carry more bytes than the declared payload (coalesced
    // sends, padding, or a buffer larger than the message). The parser must
    // honour the Length field and never leak trailing bytes into the payload.
    test('ignores trailing bytes beyond declared payload length', () {
      final payload = Uint8List.fromList([0x11, 0x22, 0x33]);
      final packet = BinaryPacket(
        type: PacketType.settingsSync,
        sequence: 99,
        payload: payload,
      );
      final framed = packet.toBytes(); // 7 + 3 = 10 bytes
      // Append 5 bytes of junk after the real packet.
      final withTrailing = Uint8List(framed.length + 5);
      withTrailing.setRange(0, framed.length, framed);
      withTrailing.setRange(framed.length, withTrailing.length,
          [0xDE, 0xAD, 0xBE, 0xEF, 0x99]);

      final restored = BinaryPacket.fromBytes(withTrailing);
      expect(restored, isNotNull);
      expect(restored!.type, PacketType.settingsSync);
      expect(restored.sequence, 99);
      expect(restored.payload.length, 3, reason: 'trailing junk must be excluded');
      expect(restored.payload, payload);
    });

    test('payload length exactly equal to available data succeeds (boundary)', () {
      // Declare payloadLen == bytes.length - 7 — the largest valid value.
      final bytes = Uint8List(7 + 4);
      final view = ByteData.sublistView(bytes);
      view.setUint8(0, PacketType.audienceCmd.id);
      view.setUint32(1, 7, Endian.little);
      view.setUint16(5, 4, Endian.little); // exactly fills the buffer
      bytes.setRange(7, 11, [0xA, 0xB, 0xC, 0xD]);

      final restored = BinaryPacket.fromBytes(bytes);
      expect(restored, isNotNull);
      expect(restored!.type, PacketType.audienceCmd);
      expect(restored.payload, Uint8List.fromList([0xA, 0xB, 0xC, 0xD]));
    });

    test('payload length one byte beyond available data returns null (off-by-one)', () {
      final bytes = Uint8List(7 + 4);
      final view = ByteData.sublistView(bytes);
      view.setUint8(0, PacketType.heartbeat.id);
      view.setUint32(1, 0, Endian.little);
      view.setUint16(5, 5, Endian.little); // claims 5, only 4 available
      expect(BinaryPacket.fromBytes(bytes), isNull);
    });

    test('large payload near uint16 max round-trips intact', () {
      final payload = Uint8List(60000);
      for (int i = 0; i < payload.length; i++) {
        payload[i] = (i * 31 + 7) & 0xFF;
      }
      final packet = BinaryPacket(
        type: PacketType.roomAnnounce,
        sequence: 0x0BADF00D,
        payload: payload,
      );
      final restored = BinaryPacket.fromBytes(packet.toBytes());
      expect(restored, isNotNull);
      expect(restored!.payload.length, 60000);
      expect(restored.payload, payload);
    });

    test('declared length 0xFFFF with insufficient data returns null (no overflow)', () {
      final bytes = Uint8List(20);
      final view = ByteData.sublistView(bytes);
      view.setUint8(0, PacketType.syncTick.id);
      view.setUint32(1, 0, Endian.little);
      view.setUint16(5, 0xFFFF, Endian.little); // claims 65535, only 13 available
      expect(BinaryPacket.fromBytes(bytes), isNull);
    });
  });

  group('BinaryPacket.fromBytes — fuzz / malformed corpus', () {
    test('never throws on arbitrary random byte sequences', () {
      // Deterministic LCG so the corpus is reproducible across runs.
      int seed = 0x1234567;
      int nextByte() {
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
        return (seed >> 16) & 0xFF;
      }
      for (int iter = 0; iter < 2000; iter++) {
        final len = nextByte() % 40; // 0..39 bytes, spans header boundary
        final bytes = Uint8List(len);
        for (int i = 0; i < len; i++) {
          bytes[i] = nextByte();
        }
        // Must never throw — returns null for malformed, a packet otherwise.
        BinaryPacket? decoded;
        expect(() => decoded = BinaryPacket.fromBytes(bytes), returnsNormally);
        if (decoded != null) {
          // If it decoded, the framing invariant must hold.
          expect(bytes.length, greaterThanOrEqualTo(7 + decoded!.payload.length));
        }
      }
    });

    test('truncated payload (header present, body cut short) returns null', () {
      final full = BinaryPacket(
        type: PacketType.joinRequest,
        sequence: 7,
        payload: Uint8List.fromList(List.generate(20, (i) => i)),
      ).toBytes();
      // Keep header + length field intact but drop the last 5 payload bytes.
      final truncated = Uint8List.sublistView(full, 0, full.length - 5);
      expect(BinaryPacket.fromBytes(truncated), isNull);
    });
  });

  group('BinaryPacket.payload — buffer semantics', () {
    // Documents that payload is a *view* (Uint8List.sublistView) over the
    // received buffer, not a copy. Dart's RawDatagramSocket allocates a fresh
    // buffer per datagram, so this view is safe; this test pins the behaviour
    // so any future change to copy-on-decode is a conscious decision.
    test('decoded payload is a zero-copy view of the source buffer', () {
      final packet = BinaryPacket(
        type: PacketType.settingsSync,
        sequence: 1,
        payload: Uint8List.fromList([0x01, 0x02, 0x03]),
      );
      final bytes = packet.toBytes();
      final restored = BinaryPacket.fromBytes(bytes)!;
      // Mutating the source buffer is reflected in the view (zero-copy).
      bytes[7] = 0xFF;
      expect(restored.payload[0], 0xFF,
          reason: 'payload aliases source buffer; if this fails, decode now copies');
    });
  });
}

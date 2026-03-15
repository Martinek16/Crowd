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
      expect(PacketType.fromId(0x30), PacketType.heartbeat);
    });

    test('fromId returns unknown for removed/unrecognised IDs', () {
      expect(PacketType.fromId(0x00), PacketType.unknown);
      expect(PacketType.fromId(0x01), PacketType.unknown); // discoveryPing removed
      expect(PacketType.fromId(0x02), PacketType.unknown); // discoveryPong removed
      expect(PacketType.fromId(0x11), PacketType.unknown); // joinChallenge removed
      expect(PacketType.fromId(0x12), PacketType.unknown); // joinResponse removed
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

    test('sourceAddress and nanPeerId are passed through fromBytes', () {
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
      );
      expect(restored!.sourceAddress, '192.168.1.5');
      expect(restored.sourcePort, 4444);
      expect(restored.nanPeerId, 'peer-abc');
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
}

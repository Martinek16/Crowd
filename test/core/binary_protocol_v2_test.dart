import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/binary_protocol.dart';

void main() {
  group('BinaryPacket V2 Framing', () {
    test('serializes and deserializes V2 packet with CRWD magic', () {
      final payload = Uint8List.fromList([0x10, 0x20, 0x30, 0x40]);
      final packet = BinaryPacket(
        type: PacketType.scheduledCue,
        sequence: 101,
        eventHash: 0xABCD1234,
        payload: payload,
      );

      final bytes = packet.toBytes(v2Framing: true);
      expect(bytes.length, 16 + payload.length);

      // Verify wire magic
      expect(bytes[0], 0x43); // 'C'
      expect(bytes[1], 0x52); // 'R'
      expect(bytes[2], 0x57); // 'W'
      expect(bytes[3], 0x44); // 'D'
      expect(bytes[4], 2);    // Version 2

      final decoded = BinaryPacket.fromBytes(bytes);
      expect(decoded, isNotNull);
      expect(decoded!.type, PacketType.scheduledCue);
      expect(decoded.sequence, 101);
      expect(decoded.eventHash, 0xABCD1234);
      expect(decoded.version, 2);
      expect(decoded.payload, payload);
    });

    test('event hash filtering drops packets from foreign rooms', () {
      final packet = BinaryPacket(
        type: PacketType.syncTick,
        sequence: 1,
        eventHash: BinaryPacket.hashEventCode('ROOM_A'),
        payload: Uint8List(4),
      );
      final bytes = packet.toBytes(v2Framing: true);

      // Same event hash -> accepted
      final accepted = BinaryPacket.fromBytes(
        bytes,
        expectedEventHash: BinaryPacket.hashEventCode('ROOM_A'),
      );
      expect(accepted, isNotNull);

      // Different event hash -> rejected
      final rejected = BinaryPacket.fromBytes(
        bytes,
        expectedEventHash: BinaryPacket.hashEventCode('ROOM_B'),
      );
      expect(rejected, isNull);

      // Wildcard listener (expectedEventHash == null or 0) accepts all
      final wildcard = BinaryPacket.fromBytes(bytes, expectedEventHash: 0);
      expect(wildcard, isNotNull);
    });

    test('legacy V1 packet is seamlessly decoded alongside V2', () {
      final v1Packet = BinaryPacket(
        type: PacketType.syncTick,
        sequence: 42,
        payload: Uint8List.fromList([1, 2, 3]),
      );
      final v1Bytes = v1Packet.toBytes(v2Framing: false); // 7 + 3 = 10 bytes
      expect(v1Bytes.length, 10);

      final decodedV1 = BinaryPacket.fromBytes(v1Bytes);
      expect(decodedV1, isNotNull);
      expect(decodedV1!.version, 1);
      expect(decodedV1.type, PacketType.syncTick);
      expect(decodedV1.sequence, 42);
      expect(decodedV1.eventHash, 0);
    });
  });
}

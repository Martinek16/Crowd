import 'package:crowd/features/group_mode/discovered_room.dart';
import 'package:crowd/features/group_mode/group_controller.dart';
import 'package:flutter_test/flutter_test.dart';

DiscoveredRoom _room(String id, DateTime lastSeen) => DiscoveredRoom(
      roomId: id,
      name: id,
      hostAddress: '',
      port: 4444,
      isLocked: false,
      isListable: true,
      isNanPeer: false,
      lastSeen: lastSeen,
    );

void main() {
  group('GroupController.withoutStale', () {
    final now = DateTime(2026, 10, 1, 20);

    test('drops a room not heard for longer than the TTL', () {
      final rooms = [
        _room('live', now.subtract(const Duration(seconds: 2))),
        _room('gone', now.subtract(const Duration(seconds: 9))),
      ];
      expect(
        GroupController.withoutStale(rooms, now).map((r) => r.roomId),
        ['live'],
      );
    });

    test('keeps a room exactly at the TTL edge', () {
      final rooms = [_room('edge', now.subtract(GroupController.roomTtl))];
      expect(GroupController.withoutStale(rooms, now), hasLength(1));
    });

    test('keeps discovery order', () {
      final rooms = [
        _room('b', now),
        _room('a', now),
        _room('c', now),
      ];
      expect(
        GroupController.withoutStale(rooms, now).map((r) => r.roomId),
        ['b', 'a', 'c'],
      );
    });
  });
}

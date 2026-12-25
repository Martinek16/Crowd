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

  group('one room heard on several channels', () {
    final t0 = DateTime(2026, 12, 25, 20);
    DiscoveredRoom seen(
      int atSec, {
      String address = '',
      bool nan = false,
      bool heard = false,
      Map<String, String> txt = const {},
      String name = 'Rooftop',
    }) => DiscoveredRoom(
      roomId: 'room_ABC234',
      name: name,
      hostAddress: address,
      port: 4444,
      isLocked: false,
      isListable: true,
      isNanPeer: nan,
      isHeard: heard,
      lastSeen: t0.add(Duration(seconds: atSec)),
      txtData: txt,
    );
    DiscoveredRoom all(List<DiscoveredRoom> sightings) =>
        sightings.reduce(GroupController.newestAnnouncement);

    test('a sighting without an address keeps the LAN address', () {
      final room = all([
        seen(0, address: '192.168.1.20'),
        seen(1), // BLE
      ]);
      expect(room.hostAddress, '192.168.1.20');
      expect(room.isNanPeer, isFalse);
      expect(room.lastSeen, t0.add(const Duration(seconds: 1)));
    });

    test('a Wi-Fi Aware id is kept beside the LAN address, not over it', () {
      for (final order in [
        [seen(0, address: '192.168.1.20'), seen(1, address: '7', nan: true)],
        [seen(0, address: '7', nan: true), seen(1, address: '192.168.1.20')],
      ]) {
        final room = all(order);
        expect(room.hostAddress, '192.168.1.20');
        expect(room.isNanPeer, isFalse);
        expect(room.nanPeer?.hostAddress, '7');
      }
    });

    test('the address a packet came from beats an announced one', () {
      final room = all([
        seen(0, address: '192.168.1.20', heard: true),
        seen(1, address: '10.0.0.9'),
      ]);
      expect(room.hostAddress, '192.168.1.20');
    });

    test('a better way in that went quiet gives way after the TTL', () {
      final ttl = GroupController.roomTtl.inSeconds;
      final sightings = [
        seen(0, address: '192.168.1.20', heard: true),
        for (var s = 1; s <= ttl + 1; s++) seen(s, address: '10.0.0.9'),
      ];
      expect(all(sightings.sublist(0, ttl + 1)).hostAddress, '192.168.1.20');
      expect(all(sightings).hostAddress, '10.0.0.9');
    });

    test('a host that moved is followed at once', () {
      final room = all([
        seen(0, address: '192.168.1.20'),
        seen(1, address: '192.168.1.77'),
      ]);
      expect(room.hostAddress, '192.168.1.77');
    });

    test('an IPv6 address is no way in', () {
      final room = all([
        seen(0, address: '192.168.1.20'),
        seen(1, address: 'fe80::1'),
      ]);
      expect(room.hostAddress, '192.168.1.20');
    });

    test('name comes from the newest announcement, address from the best', () {
      final room = all([
        seen(0, address: '192.168.1.20', name: 'Old', txt: {'v': '1'}),
        seen(1, address: '7', nan: true, name: 'New', txt: {'v': '2'}),
      ]);
      expect(room.name, 'New');
      expect(room.hostAddress, '192.168.1.20');
    });
  });
}

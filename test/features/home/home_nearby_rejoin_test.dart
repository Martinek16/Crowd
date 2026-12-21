import 'package:crowd/features/group_mode/discovered_room.dart';
import 'package:crowd/features/home/home_nearby_controller.dart';
import 'package:flutter_test/flutter_test.dart';

DiscoveredRoom _room(String id, String name) => DiscoveredRoom(
  roomId: id,
  name: name,
  hostAddress: '192.168.1.10',
  port: 45678,
  isLocked: false,
  isListable: true,
  lastSeen: DateTime(2026, 12, 21, 20, 0),
  txtData: const {'public': '1', 'members': '5'},
);

void main() {
  group('HomeNearbyController Rejoin & smart states', () {
    test('enters rejoin state when previously joined room is still active', () {
      final ctrl = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..setLastJoinedRoomId('ABC234');

      ctrl.updateRooms([
        _room('room_XYZ789', 'Sunset Glow'),
        _room('room_ABC234', 'Midnight Pulse'),
      ], nowMs: 1000);

      expect(ctrl.state, NearbyState.rejoin);
      expect(ctrl.rejoinRoom?.name, 'Midnight Pulse');
    });

    test('falls back to normal one/many/searching when rejoined room ends', () {
      final ctrl = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..setLastJoinedRoomId('ABC234');

      ctrl.updateRooms([_room('room_XYZ789', 'Sunset Glow')], nowMs: 1000);
      expect(ctrl.state, NearbyState.one);
      expect(ctrl.rejoinRoom, isNull);

      ctrl.updateRooms(const [], nowMs: 2000);
      expect(ctrl.state, NearbyState.searching);
    });
  });
}

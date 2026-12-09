import 'package:crowd/features/group_mode/room_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RoomStatus (issue-91)', () {
    test('empty before anything ran: no keys, never zeros', () {
      expect(RoomStatus().toMap(), isEmpty);
    });

    test('host: public flag, channels and time to the last channel up', () {
      final r = RoomStatus()..hostStarted(1000, isPublic: true);
      r.nan = 'published';
      r.ble = 'skipped_on_wifi';
      r.hostChannelsUp(1350);
      expect(r.toMap(), {
        'pub': 1,
        'nan': 'published',
        'ble': 'skipped_on_wifi',
        'up_ms': 350,
      });
    });

    test('host restarted: the old run does not leak into the new one', () {
      final r = RoomStatus()..hostStarted(0, isPublic: true);
      r.nan = 'failed';
      r.hostChannelsUp(500);
      r.hostStarted(10000, isPublic: false);
      expect(r.toMap(), {'pub': 0}); // not up yet, no channel yet
    });

    test(
      'guest: first channel and delay kept, later sightings only count rooms',
      () {
        final r = RoomStatus()..discoveryStarted(2000);
        r.roomSeen('room_A', 'nan', 4500);
        r.roomSeen('room_A', 'udp', 4600); // same room again: ignored
        r.roomSeen('room_B', 'udp', 9000);
        expect(r.toMap(), {'seen': 'nan', 'seen_ms': 2500, 'rooms': 2});
      },
    );

    test('re-entering discovery keeps the first start; reset starts over', () {
      final r = RoomStatus()..discoveryStarted(1000);
      r.discoveryStarted(5000);
      r.roomSeen('room_A', 'ble', 6000);
      expect(r.seenAfterMs, 5000);
      r.resetDiscovery();
      r.discoveryStarted(7000);
      r.roomSeen('room_A', 'udp', 7100);
      expect(r.toMap(), {'seen': 'udp', 'seen_ms': 100, 'rooms': 1});
    });

    test(
      'a clock that goes backwards gives no delay rather than a negative one',
      () {
        final r = RoomStatus()..discoveryStarted(5000);
        r.roomSeen('room_A', 'nan', 4000);
        expect(r.toMap(), {'seen': 'nan', 'rooms': 1});
      },
    );
  });
}

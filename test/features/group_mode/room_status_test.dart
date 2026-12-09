import 'package:crowd/features/group_mode/room_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  qaBreakIt();
  group('RoomStatus (issue-100)', () {
    test('empty before anything ran: no keys, never zeros', () {
      expect(RoomStatus().hostMap(), isEmpty);
      expect(RoomStatus().guestMap(), isEmpty);
    });

    test('host: public flag, channels and time to the last channel up', () {
      final r = RoomStatus()..hostStarted(1000, isPublic: true);
      r.nan = 'published';
      r.ble = 'skipped_on_wifi';
      r.hostChannelsUp(1350);
      expect(r.hostMap(), {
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
      expect(r.hostMap(), {'pub': 0}); // not up yet, no channel yet
    });

    test(
      'guest: first channel and delay kept, later sightings only count rooms',
      () {
        final r = RoomStatus()..discoveryStarted(2000);
        r.roomSeen('room_A', 'nan', 4500);
        r.roomSeen('room_A', 'udp', 4600); // same room again: ignored
        r.roomSeen('room_B', 'udp', 9000);
        expect(r.guestMap(), {'seen': 'nan', 'seen_ms': 2500, 'rooms': 2});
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
      expect(r.guestMap(), {'seen': 'udp', 'seen_ms': 100, 'rooms': 1});
    });

    test(
      'a clock that goes backwards gives no delay rather than a negative one',
      () {
        final r = RoomStatus()..discoveryStarted(5000);
        r.roomSeen('room_A', 'nan', 4000);
        expect(r.guestMap(), {'seen': 'nan', 'rooms': 1});
      },
    );
  });
}

// QA (issue-100) break-it additions.
void qaBreakIt() {
  group('RoomStatus QA break-it', () {
    test('hostChannelsUp before hostStarted is ignored', () {
      final r = RoomStatus()..hostChannelsUp(500);
      expect(r.hostMap(), isEmpty);
    });

    test('room seen before discoveryStarted: channel kept, no delay', () {
      final r = RoomStatus()..roomSeen('a', 'udp', 100);
      expect(r.guestMap(), {'seen': 'udp', 'rooms': 1});
    });

    test('host clock going backwards gives no up_ms', () {
      final r = RoomStatus()..hostStarted(5000, isPublic: true);
      r.hostChannelsUp(4000);
      expect(r.hostMap(), {'pub': 1});
    });

    test('host restart does not touch the guest side (and vice versa)', () {
      final r = RoomStatus()..discoveryStarted(0);
      r.roomSeen('a', 'nan', 10);
      r.hostStarted(100, isPublic: true);
      r.hostChannelsUp(200);
      r.resetDiscovery();
      // host fields survive a guest reset: a later guest session would still
      // report them unless the caller filters by role.
      expect(r.hostMap(), {'pub': 1, 'up_ms': 100});
    });

    test('many distinct room ids stay bounded in memory', () {
      final r = RoomStatus()..discoveryStarted(0);
      for (var i = 0; i < 100000; i++) {
        r.roomSeen('spoof_$i', 'udp', i);
      }
      expect(r.roomsSeen, RoomStatus.maxRooms);
      // the first sighting survives the flood
      expect(r.guestMap()['seen'], 'udp');
      expect(r.guestMap()['seen_ms'], 0);
    });
  });
}

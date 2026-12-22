import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/group_mode/discovered_room.dart';
import 'package:crowd/features/home/home_nearby_controller.dart';

DiscoveredRoom _room(String id, {bool listable = true, String? members}) {
  return DiscoveredRoom(
    roomId: id,
    name: 'Room $id',
    hostAddress: '192.168.1.5',
    port: 4040,
    isLocked: false,
    isListable: listable,
    lastSeen: DateTime.fromMillisecondsSinceEpoch(0),
    txtData: {'members': ?members},
  );
}

void main() {
  test('a locked show is not offered: no PIN entry exists any more', () {
    final locked = DiscoveredRoom(
      roomId: 'LOCK1',
      name: 'Locked',
      hostAddress: '192.168.1.6',
      port: 4040,
      isLocked: true,
      isListable: true,
      lastSeen: DateTime.fromMillisecondsSinceEpoch(0),
    );
    final c = HomeNearbyController()
      ..setPermissionGranted(true)
      ..updateRooms([locked, _room('OPEN1')], nowMs: 0);
    expect(c.rooms.map((r) => r.roomId), ['OPEN1']);
    expect(c.state, NearbyState.one);
  });

  group('state resolution', () {
    test('no permission and no rooms reads as permissionNeeded', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(false)
        ..setHasNetwork(true);
      expect(c.state, NearbyState.permissionNeeded);
    });

    test('permission granted but no network reads as noNetwork', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(false);
      expect(c.state, NearbyState.noNetwork);
    });

    test(
      'permission granted, network up, nothing found yet reads as searching',
      () {
        final c = HomeNearbyController()
          ..setPermissionGranted(true)
          ..setHasNetwork(true);
        expect(c.state, NearbyState.searching);
      },
    );

    test('exactly one listable room reads as one', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A')], nowMs: 0);
      expect(c.state, NearbyState.one);
      expect(c.rooms.single.roomId, 'A');
    });

    test('two listable rooms read as many', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A'), _room('B')], nowMs: 0);
      expect(c.state, NearbyState.many);
      expect(c.rooms.length, 2);
    });

    test('private rooms are excluded from the count', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A'), _room('SECRET', listable: false)], nowMs: 0);
      expect(c.state, NearbyState.one);
      expect(c.rooms.single.roomId, 'A');
    });

    // UDP discovery does not need NEARBY_WIFI_DEVICES — that permission only
    // gates NAN. A room can therefore be visible while the permission is still
    // denied, and "Tap to search" would be nonsense with a room on screen.
    test('a visible room outranks a missing permission', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(false)
        ..setHasNetwork(true)
        ..updateRooms([_room('A')], nowMs: 0);
      expect(c.state, NearbyState.one);
    });

    // NAN reaches peers with no IPv4 interface at all, so a discovered room
    // disproves "can't search" no matter what the connectivity probe said.
    test('a visible room outranks a missing network', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(false)
        ..updateRooms([_room('A')], nowMs: 0);
      expect(c.state, NearbyState.one);
    });

    test('rooms emptying out falls back to searching', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A')], nowMs: 0)
        ..updateRooms([], nowMs: 500);
      expect(c.state, NearbyState.searching);
    });
  });

  group('1s stability rule', () {
    test('a fresh list change blocks the direct join', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A')], nowMs: 10_000);

      expect(c.canJoinDirectly(nowMs: 10_000), isFalse);
      expect(c.canJoinDirectly(nowMs: 10_999), isFalse);
      expect(c.canJoinDirectly(nowMs: 11_000), isTrue);
    });

    // The window must restart on every change, not only on the change that
    // lands back at one room. A settled A, a burst of B, then B leaving has to
    // leave A unjoinable again for a full second.
    test('a room arriving and leaving again restarts the settle window', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A')], nowMs: 0);
      expect(c.canJoinDirectly(nowMs: 1000), isTrue);

      c.updateRooms([_room('A'), _room('B')], nowMs: 1000);
      expect(c.state, NearbyState.many);
      expect(c.canJoinDirectly(nowMs: 2000), isFalse);

      c.updateRooms([_room('A')], nowMs: 2000);
      expect(c.state, NearbyState.one);
      expect(c.canJoinDirectly(nowMs: 2500), isFalse);
      expect(c.canJoinDirectly(nowMs: 3000), isTrue);
    });

    // Hosts re-broadcast constantly, so `lastSeen` moves every beacon. Keying
    // stability on the room objects would reset the window forever and the
    // direct join would never unlock.
    test('a beacon refresh of the same rooms does not restart the window', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A')], nowMs: 0);

      for (var t = 100; t <= 900; t += 100) {
        c.updateRooms([_room('A', members: '$t')], nowMs: t);
      }
      expect(c.canJoinDirectly(nowMs: 1000), isTrue);
    });

    test('a room disappearing restarts the settle window', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A'), _room('B')], nowMs: 0)
        ..updateRooms([_room('A')], nowMs: 5000);
      expect(c.canJoinDirectly(nowMs: 5500), isFalse);
      expect(c.canJoinDirectly(nowMs: 6000), isTrue);
    });

    test('a direct join needs exactly one room, settled or not', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A'), _room('B')], nowMs: 0);
      expect(c.canJoinDirectly(nowMs: 60_000), isFalse);
    });
  });

  group('tap debounce', () {
    test('a second tap inside 600ms is dropped', () {
      final c = HomeNearbyController();
      expect(c.acceptTap(nowMs: 1000), isTrue);
      expect(c.acceptTap(nowMs: 1001), isFalse);
      expect(c.acceptTap(nowMs: 1599), isFalse);
      expect(c.acceptTap(nowMs: 1600), isTrue);
    });

    test('a rejected tap does not extend the window', () {
      final c = HomeNearbyController();
      expect(c.acceptTap(nowMs: 0), isTrue);
      expect(c.acceptTap(nowMs: 500), isFalse);
      expect(c.acceptTap(nowMs: 600), isTrue);
    });

    test('the very first tap is always accepted', () {
      expect(HomeNearbyController().acceptTap(nowMs: 0), isTrue);
    });
  });

  group('phone count', () {
    test('reads the members field from the beacon', () {
      expect(HomeNearbyController.phonesIn(_room('A', members: '7')), 7);
    });

    // A beacon with no members field still has a host behind it.
    test('falls back to 1 when the beacon carries no members field', () {
      expect(HomeNearbyController.phonesIn(_room('A')), 1);
      expect(HomeNearbyController.phonesIn(_room('A', members: '0')), 1);
      expect(HomeNearbyController.phonesIn(_room('A', members: 'x')), 1);
    });
  });

  group('reset', () {
    test('clears rooms and both timers', () {
      final c = HomeNearbyController()
        ..setPermissionGranted(true)
        ..setHasNetwork(true)
        ..updateRooms([_room('A')], nowMs: 0);
      expect(c.acceptTap(nowMs: 0), isTrue);

      c.reset();

      expect(c.rooms, isEmpty);
      expect(c.state, NearbyState.searching);
      expect(c.acceptTap(nowMs: 100), isTrue);
    });
  });

  group('DiscoveryRescanSchedule (issue-72)', () {
    test(
      'bursts every 4 s for 32 s, relaxes to 12 s, and drops back to 20 s when disabled',
      () {
        final s = DiscoveryRescanSchedule();
        s.start(1000);
        expect(s.nextDelay(1000), const Duration(milliseconds: 4000));
        expect(s.nextDelay(32999), const Duration(milliseconds: 4000));
        expect(s.nextDelay(33000), const Duration(milliseconds: 12000));

        // NAN full resubscribe is spaced every 16 s while fast schedule is on.
        expect(s.shouldFullNanResubscribe(1000), isFalse);
        expect(s.shouldFullNanResubscribe(16999), isFalse);
        expect(s.shouldFullNanResubscribe(17000), isTrue);
        s.markNanResubscribed(17000);
        expect(s.shouldFullNanResubscribe(17500), isFalse);
        expect(s.shouldFullNanResubscribe(33000), isTrue);

        // start() restarts the fast burst window; reset() clears history.
        s.start(50000);
        expect(s.nextDelay(51000), const Duration(milliseconds: 4000));
        s.reset();
        expect(s.shouldFullNanResubscribe(51000), isTrue);

        // Kill switch off -> legacy 20 s interval & always full resubscribe.
        s.enabled = false;
        s.start(60000);
        expect(s.nextDelay(60000), const Duration(milliseconds: 20000));
        expect(s.shouldFullNanResubscribe(60000), isTrue);
      },
    );
  });
}

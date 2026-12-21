import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/home/demo_shows.dart';
import 'package:crowd/features/home/home_nearby_controller.dart';

void main() {
  final now = DateTime(2026, 12, 21);

  test('demo shows are off in a normal build', () {
    expect(DemoShows.enabled, isFalse);
    expect(DemoShows.merge(const [], now: now), isEmpty);
  });

  test('four listable demo rooms, marked, with phone counts', () {
    final rooms = DemoShows.rooms(now: now);
    expect(rooms, hasLength(4));
    expect(rooms.every((r) => r.isListable && DemoShows.isDemo(r)), isTrue);
    expect(rooms.map((r) => r.roomId).toSet(), hasLength(4));
    expect(HomeNearbyController.phonesIn(rooms.last), 560);
  });

  test('demo rooms drive the controller into "many"', () {
    final c = HomeNearbyController()
      ..setPermissionGranted(true)
      ..updateRooms(DemoShows.rooms(now: now), nowMs: 0);
    expect(c.state, NearbyState.many);
  });

  test('demo shows wear different palettes on the beacon', () {
    final pals = DemoShows.rooms(now: now).map((r) => r.txtData['pal']).toSet();
    expect(pals, hasLength(4));
    expect(pals.contains(null), isFalse);
  });
}

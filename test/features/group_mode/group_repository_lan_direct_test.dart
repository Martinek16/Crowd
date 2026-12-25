// issue-110: the free-Apple-ID iPhone LAN path (`net_lan_direct_enabled`).
// An iPhone without the multicast entitlement cannot broadcast, so it must
// find rooms over Bonjour, learn the host's IPv4 from the TXT record, and
// talk to the host by unicast. These tests try to break that path.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/domain/models/wifi_aware_state.dart';
import 'package:crowd/features/group_mode/discovered_room.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter_test/flutter_test.dart';

class _Udp extends Fake implements UdpTransport {
  final _packets = StreamController<BinaryPacket>.broadcast(sync: true);
  bool _running = false;
  final sent = <(PacketType?, String)>[];

  @override
  Stream<BinaryPacket> get packets => _packets.stream;
  @override
  bool get isRunning => _running;
  int starts = 0;
  Completer<void>? opening;
  @override
  Future<void> startHost(int port) async {
    starts++;
    _running = true;
    await opening?.future;
  }

  @override
  Future<void> startClient({int port = 4444}) async => _running = true;
  @override
  Future<void> stop() async => _running = false;
  @override
  void send(BinaryPacket packet, InternetAddress address, int port) =>
      sendBytes(packet.toBytes(), address, port);
  @override
  void sendBytes(Uint8List bytes, InternetAddress address, int port) =>
      sent.add((BinaryPacket.fromBytes(bytes)?.type, address.address));

  List<String> unicastOf(PacketType t) => [
    for (final s in sent)
      if (s.$1 == t && !s.$2.endsWith('.255')) s.$2,
  ];
}

class _Nan extends Fake implements WifiAwareChannel {
  final data = StreamController<Map<dynamic, dynamic>>.broadcast(sync: true);
  final _state = StreamController<WifiAwareState>.broadcast(sync: true);
  String? mdnsHostInfo;
  int mdnsBrowseCalls = 0;

  @override
  Stream<Map<dynamic, dynamic>> get nanDataStream => data.stream;
  @override
  Stream<WifiAwareState> get stateChanges => _state.stream;
  @override
  Future<bool> isSupported() async => false;
  @override
  Future<bool> isAvailable() async => false;
  @override
  Future<void> stop() async {}
  @override
  Future<bool> startMdnsHost({required String serviceInfo}) async {
    mdnsHostInfo = serviceInfo;
    return true;
  }

  @override
  Future<bool> startMdnsBrowse() async {
    mdnsBrowseCalls++;
    return true;
  }

  /// A room as the iOS NWBrowser reports it: no address.
  void bonjourRoom(Map<String, Object?> info, {String hostIp = ''}) =>
      data.add({
        'type': 'mdnsRoom',
        'hostIp': hostIp,
        'port': 4444,
        'serviceInfo': jsonEncode(info),
      });
}

class _Ble extends Fake implements BleChannel {
  @override
  Stream<BleHotspotInfo> get hotspotDiscovered => const Stream.empty();
  @override
  Stream<BleIosHostInfo> get iosHostDiscovered => const Stream.empty();
  @override
  Future<bool> startScanning() async => true;
  @override
  Future<void> stopScanning() async {}
  @override
  Future<bool> startScanningForIosHost() async => true;
  @override
  Future<void> leaveNetwork() async {}
}

GroupSession _session() => GroupSession(
  roomId: 'room_ABC234',
  role: VisualizerRole.host,
  eventCode: 'ABC234',
  eventName: 'Rooftop',
  isPublic: true,
  isLocked: false,
);

void main() {
  late _Udp udp;
  late _Nan nan;
  late int now;

  GroupRepository repo({
    required bool lanDirect,
    String? ip = '192.168.1.20',
  }) => GroupRepository(
    udp,
    nan,
    _Ble(),
    lanDirectEnabled: () => lanDirect,
    localLanIpv4: () async => ip,
    subnetBroadcasts: () async => const [],
    nowMs: () => now,
    rejoinDelayMs: () => 0,
  );

  setUp(() {
    udp = _Udp();
    nan = _Nan();
    now = 1000000;
  });

  test('a name or colour change mid-show reaches Bonjour, once', () async {
    final host = repo(lanDirect: true);
    await host.startHosting(_session());
    Map<String, dynamic> published() =>
        jsonDecode(nan.mdnsHostInfo!) as Map<String, dynamic>;
    final firstRev = published()['v'] as int;

    await Future<void>.delayed(const Duration(milliseconds: 150));
    host.updateHostShow(paletteIndex: 3);
    host.updateHostShow(name: 'Cellar', paletteIndex: 6, colors: 'AAAAAABBBBBB');
    expect(published()['name'], 'Rooftop', reason: 'collected, not per swipe');
    await Future<void>.delayed(
      GroupRepository.beaconRepublishDelay + const Duration(milliseconds: 100),
    );

    expect(published()['name'], 'Cellar');
    expect(published()['pal'], 6);
    expect(published()['cc'], 'AAAAAABBBBBB');
    expect(published()['v'] as int, greaterThan(firstRev));

    // A curated palette drops the custom colours.
    host.updateHostShow(paletteIndex: 1);
    await host.stop();
    nan.mdnsHostInfo = null;
    await Future<void>.delayed(
      GroupRepository.beaconRepublishDelay + const Duration(milliseconds: 100),
    );
    expect(nan.mdnsHostInfo, isNull, reason: 'a stopped host stays quiet');
  });

  group('mdnsHostAddress', () {
    String pick(
      String resolved,
      Map<String, Object?>? info, {
      bool on = true,
    }) => GroupRepository.mdnsHostAddress(
      resolved,
      info == null ? null : jsonEncode(info),
      useTxtIp: on,
    );

    test('a resolved IPv4 wins over the TXT ip', () {
      expect(pick('192.168.1.5', {'ip': '192.168.1.9'}), '192.168.1.5');
    });

    test('empty (iOS browser) takes the TXT ip', () {
      expect(pick('', {'ip': '10.0.0.7'}), '10.0.0.7');
    });

    test('an IPv6 resolve (Android -> iPhone) takes the TXT ip', () {
      expect(pick('fe80::1', {'ip': '172.20.10.2'}), '172.20.10.2');
    });

    test('flag off keeps the old behaviour', () {
      expect(pick('', {'ip': '10.0.0.7'}, on: false), '');
    });

    test('a public, malformed or non-string TXT ip is ignored', () {
      expect(pick('', {'ip': '8.8.8.8'}), '');
      expect(pick('', {'ip': '192.168.1'}), '');
      expect(pick('', {'ip': 'evil.example'}), '');
      expect(pick('', {'ip': 42}), '');
      expect(pick('', {'ip': '169.254.3.4'}), '');
      expect(pick('', {}), '');
      expect(
        GroupRepository.mdnsHostAddress('', 'not json', useTxtIp: true),
        '',
      );
    });
  });

  group('host', () {
    test('flag on: advertises over Bonjour with its LAN IPv4', () async {
      final r = repo(lanDirect: true);
      await r.startHosting(_session());
      final info = jsonDecode(nan.mdnsHostInfo!) as Map;
      expect(info['ip'], '192.168.1.20');
      expect(info['roomId'], 'room_ABC234');
      expect(r.roomStatus.mdns, 'published');
      expect(r.roomStatus.hostMap()['mdns'], 'published');
      await r.stop();
    });

    test('flag on, no LAN address: still advertises, without ip', () async {
      final r = repo(lanDirect: true, ip: null);
      await r.startHosting(_session());
      final info = jsonDecode(nan.mdnsHostInfo!) as Map;
      expect(info.containsKey('ip'), isFalse);
      expect(r.roomStatus.mdns, 'published_noip');
      await r.stop();
    });

    test('a long room name still fits the TXT budget with the ip', () async {
      final r = repo(lanDirect: true);
      await r.startHosting(
        GroupSession(
          roomId: 'room_ABC234',
          role: VisualizerRole.host,
          eventCode: 'ABC234',
          eventName: 'Ž' * 300,
          isPublic: true,
          isLocked: false,
        ),
      );
      expect(utf8.encode(nan.mdnsHostInfo!).length, lessThanOrEqualTo(255));
      expect((jsonDecode(nan.mdnsHostInfo!) as Map)['ip'], '192.168.1.20');
      await r.stop();
    });

    test('the TXT string with its key fits 255 bytes', () async {
      final r = repo(lanDirect: true);
      await r.startHosting(
        GroupSession(
          roomId: 'room_ABC234',
          role: VisualizerRole.host,
          eventCode: 'ABC234',
          eventName: 'x' * 300,
          isPublic: true,
          isLocked: false,
        ),
      );
      expect(
        utf8.encode('info=${nan.mdnsHostInfo!}').length,
        lessThanOrEqualTo(255),
      );
      await r.stop();
    });

    test('a join is answered once, however many copies arrive', () async {
      final r = repo(lanDirect: true);
      await r.startHosting(_session());
      BinaryPacket join() => BinaryPacket(
        type: PacketType.joinRequest,
        payload: Uint8List.fromList(
          utf8.encode(jsonEncode({'eventCode': 'ABC234'})),
        ),
        sourceAddress: '192.168.1.31',
        sourcePort: 4444,
      );
      for (var i = 0; i < 3; i++) {
        udp._packets.add(join());
      }
      expect(udp.unicastOf(PacketType.joinAck), ['192.168.1.31']);
      expect(r.memberCount, 2);

      // The answer was lost: the guest asks again and is answered again.
      now += 6000;
      udp._packets.add(join());
      expect(udp.unicastOf(PacketType.joinAck), hasLength(2));
      expect(r.memberCount, 2);
      await r.stop();
    });

    testWidgets('a host phone that slept keeps its guests', (tester) async {
      final r = repo(lanDirect: true);
      unawaited(r.startHosting(_session()));
      await tester.pump(const Duration(milliseconds: 100));
      udp._packets.add(
        BinaryPacket(
          type: PacketType.joinRequest,
          payload: utf8.encode(jsonEncode({'eventCode': 'ABC234'})),
          sourceAddress: '192.168.1.31',
          sourcePort: 4444,
        ),
      );
      expect(r.memberCount, 2);

      now += 180000; // three minutes in which no timer ran
      await tester.pump(const Duration(seconds: 31));
      expect(r.memberCount, 2);

      // Awake again, and the guest really is gone.
      now += 30000;
      await tester.pump(const Duration(seconds: 30));
      now += 30000;
      await tester.pump(const Duration(seconds: 30));
      expect(r.memberCount, 1);
      unawaited(r.stop());
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(seconds: 1));
      }
    });

    test('a room closed while its socket reopens stays closed', () async {
      final r = repo(lanDirect: true);
      await r.startHosting(_session());
      final before = udp.starts;
      final restart = r.restartHostTransport();
      final stop = r.stop();
      await Future.wait([restart, stop]);
      expect(udp.starts, before);
      expect(udp.isRunning, isFalse);
    });

    test('two asks share a restart, one after the socket opens does not',
        () async {
      final r = repo(lanDirect: true);
      await r.startHosting(_session());
      final before = udp.starts;
      await Future.wait([r.restartHostTransport(), r.restartHostTransport()]);
      expect(udp.starts, before + 1);

      udp.opening = Completer<void>();
      final first = r.restartHostTransport();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(udp.starts, before + 2);
      await udp.stop(); // background again
      final second = r.restartHostTransport();
      udp.opening!.complete();
      await Future.wait([first, second]);
      expect(udp.starts, before + 3);
      expect(udp.isRunning, isTrue);
      await r.stop();
    });

    test('a room opened with no link takes the guest that reaches it',
        () async {
      final r = repo(lanDirect: true);
      await r.startHosting(
        GroupSession(
          roomId: 'room_ABC234',
          role: VisualizerRole.host,
          eventCode: 'ABC234',
          eventName: 'Rooftop',
          isPublic: true,
          isLocked: false,
          maxGuests: 0,
        ),
      );
      udp._packets.add(
        BinaryPacket(
          type: PacketType.joinRequest,
          payload: utf8.encode(jsonEncode({'eventCode': 'ABC234'})),
          sourceAddress: '172.20.10.2',
          sourcePort: 4444,
        ),
      );
      expect(r.memberCount, 2);

      // The link is seen now, so Start opens the same room with a new ceiling.
      await r.startHosting(_session());
      expect(r.memberCount, 2);
      await r.stop();
      await r.startHosting(_session());
      expect(r.memberCount, 1);
      await r.stop();
    });

    test('a crowd joining at once shares the broadcast answers', () async {
      final r = repo(lanDirect: true);
      await r.startHosting(_session());
      udp.sent.clear();
      for (var i = 0; i < 40; i++) {
        udp._packets.add(
          BinaryPacket(
            type: PacketType.joinRequest,
            payload: Uint8List.fromList(
              utf8.encode(jsonEncode({'eventCode': 'ABC234'})),
            ),
            sourceAddress: '192.168.1.${100 + i}',
            sourcePort: 4444,
          ),
        );
      }
      int broadcasts() => udp.sent
          .where((s) => s.$1 == PacketType.joinAck && s.$2.endsWith('.255'))
          .length;
      expect(udp.unicastOf(PacketType.joinAck), hasLength(40));
      expect(broadcasts(), 1);
      await Future<void>.delayed(
        GroupRepository.ackBroadcastGap * 3 + const Duration(milliseconds: 50),
      );
      expect(broadcasts(), 2, reason: 'one more for all the rest, then quiet');
      await r.stop();
    });

    test('over 12 guests: a tick that changes the light reaches all', () async {
      final r = repo(lanDirect: true);
      await r.startHosting(_session());
      for (var i = 0; i < 40; i++) {
        udp._packets.add(
          BinaryPacket(
            type: PacketType.joinRequest,
            payload: Uint8List.fromList(
              utf8.encode(jsonEncode({'eventCode': 'ABC234'})),
            ),
            sourceAddress: '192.168.1.${100 + i}',
            sourcePort: 4444,
          ),
        );
      }
      int reached({int beat = 0, int look = 0}) {
        udp.sent.clear();
        r.sendSyncPacket(
          BinaryPacket(
            type: PacketType.syncTick,
            payload: Uint8List(103)
              ..[60] = beat
              ..[75] = look,
          ),
        );
        return udp.unicastOf(PacketType.syncTick).toSet().length;
      }

      expect(reached(), 12, reason: 'nothing new: take turns');
      expect(reached(beat: 1), 40);
      expect(reached(), 12);
      expect(reached(look: 5), 40, reason: 'new colour');
      expect(reached(look: 5), 12, reason: 'same colour');
      await r.stop();
    });

    test('flag off: no Bonjour bridge is started', () async {
      final r = repo(lanDirect: false);
      await r.startHosting(_session());
      expect(nan.mdnsHostInfo, isNull);
      expect(r.roomStatus.hostMap().containsKey('mdns'), isFalse);
      await r.stop();
    });
  });

  group('guest', () {
    test('flag on: browses, joins by unicast, heartbeats by unicast', () async {
      final r = repo(lanDirect: true);
      final rooms = <DiscoveredRoom>[];
      final sub = r.discoveredRooms.listen(rooms.add);
      await r.startDiscovery();
      expect(nan.mdnsBrowseCalls, 1);

      nan.bonjourRoom({
        'roomId': 'room_ABC234',
        'name': 'Rooftop',
        'ip': '192.168.1.20',
      });
      await Future<void>.delayed(Duration.zero);
      expect(rooms.single.hostAddress, '192.168.1.20');

      r.sendJoinRequest(rooms.single);
      expect(udp.unicastOf(PacketType.joinRequest), ['192.168.1.20']);

      r.sendSyncPacket(
        BinaryPacket(type: PacketType.heartbeat, payload: Uint8List(0)),
      );
      expect(udp.unicastOf(PacketType.heartbeat), ['192.168.1.20']);

      r.sendRejoinRequest('ABC234');
      expect(udp.unicastOf(PacketType.joinRequest).length, 2);
      await sub.cancel();
      await r.stop();
    });

    test('flag off: TXT ip ignored, heartbeat goes broadcast only', () async {
      final r = repo(lanDirect: false);
      final rooms = <DiscoveredRoom>[];
      final sub = r.discoveredRooms.listen(rooms.add);
      await r.startDiscovery();
      expect(nan.mdnsBrowseCalls, 0);
      nan.bonjourRoom({
        'roomId': 'room_ABC234',
        'name': 'Rooftop',
        'ip': '192.168.1.20',
      });
      await Future<void>.delayed(Duration.zero);
      expect(rooms.single.hostAddress, '');
      r.sendSyncPacket(
        BinaryPacket(type: PacketType.heartbeat, payload: Uint8List(0)),
      );
      expect(udp.unicastOf(PacketType.heartbeat), isEmpty);
      await sub.cancel();
      await r.stop();
    });

    test('code join goes straight to a host Bonjour already found', () async {
      final r = repo(lanDirect: true);
      await r.startDiscovery();
      nan.bonjourRoom({
        'roomId': 'room_ABC234',
        'name': 'Rooftop',
        'ip': '192.168.1.20',
      });
      // Typed in lower case, without the room_ prefix.
      r.sendJoinRequestByCode('abc234');
      expect(udp.unicastOf(PacketType.joinRequest), ['192.168.1.20']);
      // An unknown code stays broadcast-only.
      r.sendJoinRequestByCode('ZZZ999');
      expect(udp.unicastOf(PacketType.joinRequest), ['192.168.1.20']);
      // The unauthenticated TXT address is not adopted as the host before a
      // JOIN_ACK: heartbeats stay broadcast-only.
      r.sendSyncPacket(
        BinaryPacket(type: PacketType.heartbeat, payload: Uint8List(0)),
      );
      expect(udp.unicastOf(PacketType.heartbeat), isEmpty);
      await r.stop();
    });

    test('a Bonjour host is forgotten after 20 s without a sighting', () async {
      final r = repo(lanDirect: true);
      await r.startDiscovery();
      nan.bonjourRoom({
        'roomId': 'room_ABC234',
        'name': 'R',
        'ip': '192.168.1.20',
      });
      expect(r.mdnsHostFor('ABC234'), '192.168.1.20');
      now += 20001;
      expect(r.mdnsHostFor('ABC234'), isNull);
      await r.stop();
    });

    test('clock pings: unicast alone only while the host answers', () async {
      final r = repo(lanDirect: true);
      await r.startDiscovery();
      r.sendJoinRequestByCode('ABC234');
      void fromHost(PacketType type, [String body = '']) => udp._packets.add(
        BinaryPacket(
          type: type,
          payload: utf8.encode(body),
          sourceAddress: '192.168.1.20',
          sourcePort: 4444,
        ),
      );
      fromHost(PacketType.joinAck, jsonEncode({'roomId': 'room_ABC234'}));

      /// Whether the ping was broadcast too.
      bool ping() {
        udp.sent.clear();
        r.sendSyncPacket(
          BinaryPacket(type: PacketType.timeSyncPing, payload: Uint8List(8)),
        );
        expect(udp.unicastOf(PacketType.timeSyncPing), ['192.168.1.20']);
        return udp.sent.any((s) => s.$2.endsWith('.255'));
      }

      expect(ping(), isTrue, reason: 'no answer yet');
      for (var i = 0; i < 20; i++) {
        fromHost(PacketType.timeSyncPong);
        expect(ping(), isFalse);
      }
      // Unicast does not get through any more: broadcast for good, also when
      // answers to those come in.
      for (var i = 0; i < 4; i++) {
        expect(ping(), isFalse);
      }
      expect(ping(), isTrue);
      fromHost(PacketType.timeSyncPong);
      expect(ping(), isTrue);
      await r.stop();
    });

    test('a room taken down is no longer vouched for', () async {
      final r = repo(lanDirect: true);
      await r.startDiscovery();
      final info = {'roomId': 'room_ABC234', 'name': 'x', 'ip': '192.168.1.20'};
      nan.bonjourRoom(info);
      expect(r.mdnsHostFor('ABC234'), '192.168.1.20');
      nan.data.add({'type': 'mdnsGone', 'serviceInfo': 'not json'});
      expect(r.mdnsHostFor('ABC234'), '192.168.1.20');
      nan.data.add({'type': 'mdnsGone', 'serviceInfo': jsonEncode(info)});
      expect(r.mdnsHostFor('ABC234'), isNull);
      await r.stop();
    });

    test('a second advert without an address does not wipe it out', () async {
      final r = repo(lanDirect: true);
      final rooms = <DiscoveredRoom>[];
      final sub = r.discoveredRooms.listen(rooms.add);
      await r.startDiscovery();
      nan.bonjourRoom({
        'roomId': 'room_ABC234',
        'name': 'x',
        'ip': '192.168.1.20',
      });
      nan.bonjourRoom({'roomId': 'room_ABC234', 'name': 'x'});
      r.restampMdnsRooms();
      await Future<void>.delayed(Duration.zero);
      expect(rooms.last.hostAddress, '192.168.1.20');
      expect(r.mdnsHostFor('ABC234'), '192.168.1.20');
      await sub.cancel();
      await r.stop();
    });

    test('live Bonjour rooms are re-stamped, stale ones dropped', () async {
      final r = repo(lanDirect: true);
      final rooms = <DiscoveredRoom>[];
      final sub = r.discoveredRooms.listen(rooms.add);
      await r.startDiscovery();
      nan.bonjourRoom({
        'roomId': 'room_ABC234',
        'name': 'R',
        'ip': '192.168.1.20',
      });
      await Future<void>.delayed(Duration.zero);
      expect(rooms, hasLength(1));
      now += 10000;
      r.restampMdnsRooms();
      await Future<void>.delayed(Duration.zero);
      expect(rooms, hasLength(2));
      expect(rooms.last.hostAddress, '192.168.1.20');
      now += 11000; // 21 s since the native sighting
      r.restampMdnsRooms();
      await Future<void>.delayed(Duration.zero);
      expect(rooms, hasLength(2));
      await sub.cancel();
      await r.stop();
    });

    test('refreshDiscovery restarts the Bonjour browse', () async {
      final r = repo(lanDirect: true);
      await r.startDiscovery();
      expect(nan.mdnsBrowseCalls, 1);
      await r.refreshDiscovery();
      expect(nan.mdnsBrowseCalls, 2);
      await r.stop();
    });

    test('an IPv6-only Bonjour host is not used for a code join', () async {
      final r = repo(lanDirect: true);
      await r.startDiscovery();
      // Android resolved an iPhone to IPv6 and the TXT record has no ip.
      nan.bonjourRoom({
        'roomId': 'room_ABC234',
        'name': 'R',
      }, hostIp: 'fe80::1');
      expect(r.mdnsHostFor('ABC234'), isNull);
      await r.stop();
    });

    test('stop clears the Bonjour cache', () async {
      final r = repo(lanDirect: true);
      await r.startDiscovery();
      nan.bonjourRoom({
        'roomId': 'room_ABC234',
        'name': 'R',
        'ip': '192.168.1.20',
      });
      await r.stop();
      expect(r.mdnsHostFor('ABC234'), isNull);
      expect(r.lanDirect, isFalse);
    });

    test('a flood of spoofed Bonjour rooms stays capped', () async {
      final r = repo(lanDirect: true);
      await r.startDiscovery();
      for (var i = 0; i < 100; i++) {
        nan.bonjourRoom({
          'roomId': 'room_X$i',
          'name': 'R',
          'ip': '192.168.1.${i % 250}',
        });
      }
      // The first ones were evicted; the newest is kept.
      expect(r.mdnsHostFor('X0'), isNull);
      expect(r.mdnsHostFor('X99'), isNotNull);
      await r.stop();
    });
  });
}

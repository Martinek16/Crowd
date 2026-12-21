// Breaking tests for the group-mode robustness fixes (fix/group-connect):
// per-peer NAN keys, eventCode required, NAN payload fit, NAN-message fallback
// gating, stop()/start serialisation and the bounded join-attempt map.
//
// All platform edges are fakes: no sockets, no method channels, no device.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/audio/time_sync.dart';
import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/domain/models/wifi_aware_state.dart';
import 'package:crowd/features/group_mode/group_controller.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/features/group_mode/group_state.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter_test/flutter_test.dart';

// ─── Fakes ──────────────────────────────────────────────────────────────────

/// Like the real transport, packets only arrive while the socket isolate runs.
class FakeUdpTransport extends Fake implements UdpTransport {
  final _packets = StreamController<BinaryPacket>.broadcast(sync: true);
  bool _running = false;
  final sent = <(Uint8List, String)>[];

  @override
  Stream<BinaryPacket> get packets => _packets.stream;
  @override
  bool get isRunning => _running;
  @override
  Future<void> startHost(int port) async => _running = true;
  @override
  Future<void> startClient({int port = 4444}) async => _running = true;
  @override
  Future<void> stop() async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    _running = false;
  }

  @override
  void send(BinaryPacket packet, InternetAddress address, int port) =>
      sendBytes(packet.toBytes(), address, port);
  @override
  void sendBytes(Uint8List bytes, InternetAddress address, int port) =>
      sent.add((bytes, address.address));

  void inject(BinaryPacket p) {
    if (_running) _packets.add(p);
  }
}

class FakeWifiAware extends Fake implements WifiAwareChannel {
  FakeWifiAware({this.supported = false});
  final bool supported;
  final nanData = StreamController<Map<dynamic, dynamic>>.broadcast(sync: true);
  final _state = StreamController<WifiAwareState>.broadcast(sync: true);
  final calls = <String>[];
  final messages = <(String, Uint8List)>[];
  String? publishedInfo;
  bool lastPublishInstant = false;
  bool lastSubscribeInstant = false;

  @override
  Stream<Map<dynamic, dynamic>> get nanDataStream => nanData.stream;
  @override
  Stream<WifiAwareState> get stateChanges => _state.stream;
  @override
  Future<WifiAwareState> getSnapshot() async {
    calls.add('snapshot');
    return const WifiAwareState();
  }
  @override
  Future<bool> isSupported() async => supported;
  @override
  Future<bool> isAvailable() async => supported;
  @override
  Future<bool> start() async {
    calls.add('start');
    return true;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  @override
  Future<bool> publish({
    required String serviceName,
    String? serviceInfo,
    bool instantMode = false,
  }) async {
    publishedInfo = serviceInfo;
    lastPublishInstant = instantMode;
    return true;
  }

  @override
  Future<bool> subscribe({
    required String serviceName,
    bool instantMode = false,
  }) async {
    calls.add('subscribe');
    lastSubscribeInstant = instantMode;
    return true;
  }

  @override
  Future<bool> connect({required String peerId, required String roomId}) async =>
      true;
  @override
  void sendNanMessageNoWait(String peerId, Uint8List bytes) =>
      messages.add((peerId, bytes));
  @override
  void sendNanMessageManyNoWait(List<String> peerIds, Uint8List bytes) {
    for (final p in peerIds) {
      messages.add((p, bytes));
    }
  }

  @override
  void sendNanDataAllNoWait(Uint8List bytes, int port) {}
  @override
  void sendNanDataNoWait(Uint8List bytes, String targetIp, int port) {}

  /// A NAN follow-up message as the plugin delivers it: address "" (no IP).
  void deliverMessage(String peerId, BinaryPacket p) => nanData.add({
    'bytes': p.toBytes(),
    'address': '',
    'port': 0,
    'peerId': peerId,
  });

  List<BinaryPacket> to(String peerId, PacketType type) => [
    for (final m in messages)
      if (m.$1 == peerId) BinaryPacket.fromBytes(m.$2),
  ].whereType<BinaryPacket>().where((p) => p.type == type).toList();
}

class FakeBle extends Fake implements BleChannel {
  bool throwOnStopScanning = false;
  @override
  Stream<BleHotspotInfo> get hotspotDiscovered => const Stream.empty();
  @override
  Stream<BleIosHostInfo> get iosHostDiscovered => const Stream.empty();
  @override
  Future<bool> startScanning() async => true;
  @override
  Future<bool> startScanningForIosHost() async => true;
  @override
  Future<void> stopScanning() async {
    if (throwOnStopScanning) {
      throwOnStopScanning = false;
      throw StateError('teardown failed');
    }
  }
}

// ─── Helpers ────────────────────────────────────────────────────────────────

const _code = 'ABC123';

GroupSession _session({
  String name = 'Rooftop Party',
  int? scheduledStartMs,
  int? maxGuests,
}) => GroupSession(
  roomId: 'room_$_code',
  role: VisualizerRole.host,
  eventCode: _code,
  eventName: name,
  isPublic: true,
  isLocked: false,
  scheduledStartMs: scheduledStartMs,
  maxGuests: maxGuests,
);

BinaryPacket _join({String? eventCode = _code}) => BinaryPacket(
  type: PacketType.joinRequest,
  payload: Uint8List.fromList(
    utf8.encode(jsonEncode({'eventCode': ?eventCode, 'method': 'nearby'})),
  ),
);

void main() {
  late FakeUdpTransport udp;
  late FakeWifiAware nan;
  late FakeBle ble;
  late GroupRepository repo;

  Future<void> host({
    String name = 'Rooftop Party',
    int? scheduledStartMs,
    int? maxGuests,
  }) => repo.startHosting(
    _session(
      name: name,
      scheduledStartMs: scheduledStartMs,
      maxGuests: maxGuests,
    ),
  );

  setUp(() {
    udp = FakeUdpTransport();
    nan = FakeWifiAware();
    ble = FakeBle();
    repo = GroupRepository(udp, nan, ble);
  });

  tearDown(() async {
    await repo.stop();
    repo.dispose();
  });

  group('NAN message joins are keyed per peer (address "")', () {
    test(
      'two peers become two members, each ACKed on its own peer id',
      () async {
        await host();
        nan.deliverMessage('peerA', _join());
        nan.deliverMessage('peerB', _join());

        expect(repo.memberCount, 3, reason: 'host + 2 guests');
        expect(nan.to('peerA', PacketType.joinAck), hasLength(1));
        expect(nan.to('peerB', PacketType.joinAck), hasLength(1));
      },
    );

    test(
      'rate limit is per peer: A is cut at its 6th join, B still gets in',
      () async {
        await host();
        for (var i = 0; i < 6; i++) {
          nan.deliverMessage('peerA', _join());
        }
        nan.deliverMessage('peerB', _join());

        expect(nan.to('peerA', PacketType.joinAck), hasLength(5));
        expect(nan.to('peerB', PacketType.joinAck), hasLength(1));
        expect(repo.memberCount, 3);
      },
    );
  });

  group('careful mode over heartbeats', () {
    BinaryPacket beat({required bool careful}) => BinaryPacket(
      type: PacketType.heartbeat,
      payload: careful ? Uint8List.fromList([1]) : Uint8List(0),
    );

    test('a guest flag makes the show careful; unflagging clears it', () async {
      await host();
      nan.deliverMessage('peerA', _join());
      final seen = <bool>[];
      final sub = repo.carefulSessionStream.listen(seen.add);

      expect(repo.carefulSession, isFalse);
      nan.deliverMessage('peerA', beat(careful: true));
      expect(repo.carefulSession, isTrue);
      nan.deliverMessage('peerA', beat(careful: false));
      expect(repo.carefulSession, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(seen, [true, false]);
      await sub.cancel();
    });

    test('a source that never joined cannot switch the show', () async {
      await host();
      nan.deliverMessage('stranger', beat(careful: true));
      expect(repo.carefulSession, isFalse);
    });

    test('the host own switch counts and drops with it', () async {
      await host();
      repo.setLocalCareful(true);
      expect(repo.carefulSession, isTrue);
      repo.setLocalCareful(false);
      expect(repo.carefulSession, isFalse);
    });

    test('an older app heartbeat (empty payload) never sets it', () async {
      await host();
      nan.deliverMessage('peerA', _join());
      nan.deliverMessage('peerA', beat(careful: false));
      expect(repo.carefulSession, isFalse);
    });
  });

  group('eventCode is required', () {
    test(
      'a join without eventCode is rejected, no ACK, count unchanged',
      () async {
        await host();
        nan.deliverMessage('peerA', _join(eventCode: null));

        expect(nan.to('peerA', PacketType.joinAck), isEmpty);
        final rejects = nan.to('peerA', PacketType.joinReject);
        expect(rejects, hasLength(1));
        expect(rejects.single.payload, [0x02]);
        expect(repo.memberCount, 1);
      },
    );

    test('a join with the right eventCode is accepted', () async {
      await host();
      nan.deliverMessage('peerA', _join());
      expect(nan.to('peerA', PacketType.joinAck), hasLength(1));
      expect(repo.memberCount, 2);
    });
  });

  group('JOIN_ACK fits one NAN message', () {
    // 40 characters, every one 4 bytes in UTF-8 (emoji / CJK extension B).
    final longName = List.generate(40, (i) => i.isEven ? '🎉' : '𠀀').join();

    test(
      '40 x 4-byte name: packet <= 255 B, valid JSON, right roomId',
      () async {
        await host(name: longName, scheduledStartMs: 1790000000000);
        nan.deliverMessage('peerA', _join());

        final raw = nan.messages.singleWhere((m) => m.$1 == 'peerA').$2;
        expect(raw.length, lessThanOrEqualTo(255));
        final ack = BinaryPacket.fromBytes(raw)!;
        expect(ack.type, PacketType.joinAck);
        final data =
            jsonDecode(utf8.decode(ack.payload)) as Map<String, dynamic>;
        expect(data['roomId'], 'room_$_code');
        expect(data['scheduledStartMs'], 1790000000000);
        final name = data['eventName'] as String;
        expect(name, isNotEmpty);
        expect(
          longName.startsWith(name),
          isTrue,
          reason: 'trimmed on whole code points, never split a surrogate pair',
        );
      },
    );

    test('a short ASCII name is not changed', () async {
      await host(name: 'Rooftop Party');
      nan.deliverMessage('peerA', _join());
      final ack = nan.to('peerA', PacketType.joinAck).single;
      final data = jsonDecode(utf8.decode(ack.payload)) as Map<String, dynamic>;
      expect(data['eventName'], 'Rooftop Party');
    });

    test(
      'published NAN serviceInfo also fits 255 B for the long name',
      () async {
        nan = FakeWifiAware(supported: true);
        repo = GroupRepository(udp, nan, ble);
        await host(name: longName, maxGuests: 1000);
        final info = nan.publishedInfo!;
        expect(utf8.encode(info).length, lessThanOrEqualTo(255));
        expect((jsonDecode(info) as Map)['roomId'], 'room_$_code');
      },
    );
  });

  group('NAN-message fallback (peer with no data path)', () {
    Future<void> hostWithMessageOnlyPeer() async {
      await host();
      nan.deliverMessage('peerA', _join());
      nan.messages.clear();
    }

    BinaryPacket pkt(PacketType t, [int len = 2]) =>
        BinaryPacket(type: t, payload: Uint8List(len));

    test('a tick burst inside 200 ms sends only the first tick', () async {
      await hostWithMessageOnlyPeer();
      for (var i = 0; i < 5; i++) {
        repo.sendSyncPacket(pkt(PacketType.syncTick));
      }
      expect(nan.to('peerA', PacketType.syncTick), hasLength(1));
    });

    test('control packets right after a tick still go out', () async {
      await hostWithMessageOnlyPeer();
      repo.sendSyncPacket(pkt(PacketType.syncTick));
      repo.sendSyncPacket(pkt(PacketType.showPhase));
      repo.sendSyncPacket(pkt(PacketType.settingsSync));
      repo.sendSyncPacket(pkt(PacketType.heartbeat, 0));

      expect(nan.to('peerA', PacketType.syncTick), hasLength(1));
      expect(nan.to('peerA', PacketType.showPhase), hasLength(1));
      expect(nan.to('peerA', PacketType.settingsSync), hasLength(1));
      expect(nan.to('peerA', PacketType.heartbeat), hasLength(1));
    });

    test('a packet over 255 B is not sent as a NAN message', () async {
      await hostWithMessageOnlyPeer();
      // 7-byte header + 249 = 256 B. Sent first, so no tick gate is closed.
      repo.sendSyncPacket(pkt(PacketType.settingsSync, 249));
      expect(nan.to('peerA', PacketType.settingsSync), isEmpty);
      // 255 B exactly still goes out.
      repo.sendSyncPacket(pkt(PacketType.settingsSync, 248));
      expect(nan.to('peerA', PacketType.settingsSync), hasLength(1));
    });
  });

  group('stop() then start without awaiting', () {
    BinaryPacket hb() =>
        BinaryPacket(type: PacketType.heartbeat, payload: Uint8List(0));

    Future<void> expectLive() async {
      expect(
        udp.isRunning,
        isTrue,
        reason: 'old stop() tore the new transport down',
      );
      final got = <BinaryPacket>[];
      final sub = repo.packets.listen(got.add);
      udp.inject(hb());
      nan.deliverMessage('peerX', hb());
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(got, hasLength(2), reason: 'UDP and NAN subscriptions both live');
    }

    test('repository: new discovery session survives the old stop()', () async {
      nan = FakeWifiAware(supported: true);
      repo = GroupRepository(udp, nan, ble);
      await repo.startDiscovery();
      final s = repo.stop();
      final d = repo.startDiscovery();
      await Future.wait([s, d]);
      await expectLive();
      expect(nan.calls.last, 'subscribe');
      expect(
        nan.calls.lastIndexOf('stop'),
        lessThan(nan.calls.lastIndexOf('start')),
        reason: 'NAN detach must precede the new attach',
      );
    });

    test('controller: stop() then startDiscovery() in the same turn', () async {
      final controller = GroupController(repo);
      await controller.startDiscovery();
      final s = controller.stop();
      final d = controller.startDiscovery();
      await Future.wait([s, d]);
      await expectLive();
      controller.dispose();
    });

    test('a throwing teardown does not make the next start throw', () async {
      await repo.startDiscovery();
      ble.throwOnStopScanning = true;
      final s = repo.stop();
      final d = repo.startDiscovery();
      await expectLater(s, throwsStateError);
      await d; // must complete normally
      await expectLive();
    });
  });

  group('join-attempt map', () {
    Future<void> rateLimitA() async {
      for (var i = 0; i < 5; i++) {
        nan.deliverMessage('peerA', _join());
      }
      nan.messages.clear();
      nan.deliverMessage('peerA', _join());
      expect(
        nan.to('peerA', PacketType.joinAck),
        isEmpty,
        reason: 'precondition: A is rate limited',
      );
    }

    test('is bounded: 300 other sources evict the oldest entry', () async {
      await host();
      await rateLimitA();
      for (var i = 0; i < 300; i++) {
        nan.deliverMessage('p$i', _join());
      }
      nan.messages.clear();
      nan.deliverMessage('peerA', _join());
      expect(nan.to('peerA', PacketType.joinAck), hasLength(1));
    });

    test(
      'is cleared by stop(): a new session does not inherit the limit',
      () async {
        await host();
        await rateLimitA();
        await repo.stop();
        await host();
        nan.messages.clear();
        nan.deliverMessage('peerA', _join());
        expect(nan.to('peerA', PacketType.joinAck), hasLength(1));
      },
    );
  });

  group('net_low_latency_enabled (issue-29)', () {
    test('NAN publish and subscribe pass instantMode only when flag is ON', () async {
      nan = FakeWifiAware(supported: true);
      var flagOn = false;
      repo = GroupRepository(
        udp,
        nan,
        ble,
        netLowLatencyEnabled: () => flagOn,
      );

      await repo.startDiscovery();
      expect(nan.lastSubscribeInstant, isFalse);
      await repo.stop();

      flagOn = true;
      await repo.startDiscovery();
      expect(nan.lastSubscribeInstant, isTrue);
      await repo.stop();

      await repo.startHosting(_session());
      expect(nan.lastPublishInstant, isTrue);
      await repo.stop();
    });

    test('client->host UDP sends unicast + broadcast when flag is ON, broadcast-only when OFF', () async {
      await repo.startDiscovery();
      repo.sendJoinRequestByCode(_code);

      // Foreign room's broadcast joinAck must NOT poison our host IPv4 address.
      udp.inject(
        BinaryPacket(
          type: PacketType.joinAck,
          sourceAddress: '192.168.1.99',
          sourcePort: 4444,
          payload: Uint8List.fromList(
            utf8.encode(jsonEncode({'status': 'accepted', 'roomId': 'room_OTHER'})),
          ),
        ),
      );
      // Matching room's UDP joinAck records the real host IPv4 address.
      udp.inject(
        BinaryPacket(
          type: PacketType.joinAck,
          sourceAddress: '192.168.1.10',
          sourcePort: 4444,
          payload: Uint8List.fromList(
            utf8.encode(jsonEncode({'status': 'accepted', 'roomId': 'room_$_code'})),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      udp.sent.clear();
      // Default OFF: broadcast only.
      repo.sendSyncPacket(
        BinaryPacket(type: PacketType.timeSyncPing, payload: TimeSync.buildPing(1000)),
      );
      expect(udp.sent.map((e) => e.$2).toList(), ['255.255.255.255']);

      // Enable via remote config mid-session: sends unicast to 192.168.1.10 + broadcast fallback.
      repo.configureBasic({'net_low_latency_enabled': 1});
      udp.sent.clear();
      repo.sendSyncPacket(
        BinaryPacket(type: PacketType.timeSyncPing, payload: TimeSync.buildPing(2000)),
      );
      expect(
        udp.sent.map((e) => e.$2).toList(),
        ['192.168.1.10', '255.255.255.255'],
      );

      // Rejoin also sends unicast + broadcast when flag is ON.
      udp.sent.clear();
      repo.sendRejoinRequest(_code);
      expect(
        udp.sent.map((e) => e.$2).toList(),
        ['192.168.1.10', '255.255.255.255'],
      );

      // stop() clears both the flag and the learned host IP.
      await repo.stop();
      expect(repo.netLowLatency, isFalse);
    });

    test('host _handleTimeSyncPing uses socket receivedAtMs when flag is ON', () async {
      var now = 5000;
      repo = GroupRepository(
        udp,
        nan,
        ble,
        netLowLatencyEnabled: () => false,
        nowMs: () => now,
      );
      await repo.startHosting(_session());
      repo.timeSyncPongEnabled = true;
      udp.sent.clear();

      // Simulate a ping that arrived at socket at t=5002, but UI isolate was
      // busy rendering a frame until t=5020.
      now = 5020;
      udp.inject(
        BinaryPacket(
          type: PacketType.timeSyncPing,
          sourceAddress: '192.168.1.50',
          sourcePort: 4444,
          receivedAtMs: 5002,
          payload: TimeSync.buildPing(4000),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      // Flag OFF: hostRxMs falls back to UI-thread now (5020).
      final pongOff = BinaryPacket.fromBytes(udp.sent.single.$1)!;
      final parsedOff = TimeSync.parsePong(pongOff.payload)!;
      expect(parsedOff.hostRxMs, 5020);
      expect(parsedOff.hostTxMs, 5020);

      // Flag ON: hostRxMs uses the socket timestamp (5002) while hostTxMs is 5020,
      // so the 18 ms main-thread stall is subtracted out by TimeSync RTT math!
      repo.configureBasic({'net_low_latency_enabled': 1});
      udp.sent.clear();
      udp.inject(
        BinaryPacket(
          type: PacketType.timeSyncPing,
          sourceAddress: '192.168.1.50',
          sourcePort: 4444,
          receivedAtMs: 5002,
          payload: TimeSync.buildPing(4000),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final pongOn = BinaryPacket.fromBytes(udp.sent.single.$1)!;
      final parsedOn = TimeSync.parsePong(pongOn.payload)!;
      expect(parsedOn.hostRxMs, 5002);
      expect(parsedOn.hostTxMs, 5020);

      final tsOff = TimeSync()..applyRemoteConfig({'ts2_enabled': 1});
      tsOff.addPongSample(
        clientTxMs: 4000,
        hostRxMs: parsedOff.hostRxMs,
        hostTxMs: parsedOff.hostTxMs,
        localRecvMs: 4024, // 2 ms network each way + 18 ms host stall + 2 ms rx
      );
      final tsOn = TimeSync()..applyRemoteConfig({'ts2_enabled': 1});
      tsOn.addPongSample(
        clientTxMs: 4000,
        hostRxMs: parsedOn.hostRxMs,
        hostTxMs: parsedOn.hostTxMs,
        localRecvMs: 4022, // 2 ms each way + 18 ms host processing
      );
      // True offset is -1000 ms (client is at 4000 when host is at 5000).
      // With socket timestamps, RTT is (4022 - 4000) - (5020 - 5002) = 4 ms
      // and offset is exact (-1000 ms); without it, RTT is inflated to 24 ms
      // and offset is skewed by +9 ms!
      expect(tsOn.rttMs, 4);
      expect(tsOn.offsetMs, -1000.0);
      expect(tsOff.rttMs, 24);
      expect((tsOff.offsetMs - (-1000.0)).abs(), greaterThanOrEqualTo(8.0));
      await repo.stop();
    });
  });

  group('tethering subnet directed broadcasts', () {
    test('host and client send to both 255.255.255.255 and active /24 subnet broadcast', () async {
      final tetheredRepo = GroupRepository(
        udp,
        nan,
        ble,
        subnetBroadcasts: () async => ['192.168.44.255'],
      );
      await tetheredRepo.startHosting(_session());
      // startHosting immediately triggers _broadcastRoomAnnounce.
      expect(
        udp.sent.map((e) => e.$2).toList(),
        containsAllInOrder(['255.255.255.255', '192.168.44.255']),
      );

      udp.sent.clear();
      tetheredRepo.sendSyncPacket(
        BinaryPacket(type: PacketType.syncTick, payload: Uint8List(4)),
      );
      expect(
        udp.sent.map((e) => e.$2).toList(),
        ['255.255.255.255', '192.168.44.255'],
      );
      await tetheredRepo.stop();

      udp.sent.clear();
      await tetheredRepo.startDiscovery();
      tetheredRepo.sendJoinRequestByCode(_code);
      expect(
        udp.sent.map((e) => e.$2).toList(),
        ['255.255.255.255', '192.168.44.255'],
      );
      await tetheredRepo.stop();
      tetheredRepo.dispose();
    });
  });

  group('refreshDiscovery (issue-72)', () {
    test('skips NAN tear-down unless resubscribeNan=true or NAN unavailable', () async {
      final supportedNan = FakeWifiAware(supported: true);
      final fastRepo = GroupRepository(udp, supportedNan, ble);

      await fastRepo.startDiscovery();
      expect(supportedNan.calls.where((c) => c == 'subscribe').length, 1);

      // Non-destructive refresh with NAN already available must NOT re-subscribe.
      await fastRepo.refreshDiscovery(resubscribeNan: false);
      expect(supportedNan.calls.where((c) => c == 'subscribe').length, 1);

      // Explicit resubscribeNan=true re-subscribes cleanly.
      await fastRepo.refreshDiscovery(resubscribeNan: true);
      expect(supportedNan.calls.where((c) => c == 'subscribe').length, 2);

      // Once stopped, refreshDiscovery is a no-op.
      await fastRepo.stop();
      await fastRepo.refreshDiscovery(resubscribeNan: true);
      expect(supportedNan.calls.where((c) => c == 'subscribe').length, 2);
      fastRepo.dispose();
    });

    test('GroupController.refreshDiscovery recovers after failed initial startDiscovery', () async {
      var failStart = true;
      final flakeyUdp = _FlakeyStartUdpTransport(() => failStart);
      final supportedNan = FakeWifiAware(supported: true);
      final repo = GroupRepository(flakeyUdp, supportedNan, ble);
      final controller = GroupController(repo);

      await controller.startDiscovery();
      expect(controller.state.status, GroupConnectionStatus.error);
      expect(repo.isClientDiscovering, isFalse);

      // Next refreshDiscovery must detect !isClientDiscovering and recover.
      failStart = false;
      await controller.refreshDiscovery();
      expect(controller.state.status, GroupConnectionStatus.discovering);
      expect(repo.isClientDiscovering, isTrue);

      await controller.stop();
      controller.dispose();
      repo.dispose();
    });

    test('refreshDiscovery aborts if stop() tears down discovery mid-await', () async {
      final supportedNan = FakeWifiAware(supported: true);
      final gate = Completer<List<String>>();
      var phase = 0;
      final repo = GroupRepository(
        udp,
        supportedNan,
        ble,
        subnetBroadcasts: () async {
          phase++;
          if (phase == 2) return gate.future;
          return const [];
        },
      );

      await repo.startDiscovery();
      expect(supportedNan.calls.where((c) => c == 'subscribe').length, 1);

      final refreshFuture = repo.refreshDiscovery(resubscribeNan: true);
      await Future<void>.delayed(Duration.zero);
      // Tear down while refreshDiscovery is awaiting subnetBroadcasts.
      await repo.stop();
      gate.complete(const []);
      await refreshFuture;

      expect(repo.isClientDiscovering, isFalse);
      expect(supportedNan.calls.where((c) => c == 'subscribe').length, 1);
      repo.dispose();
    });
  });
}

class _FlakeyStartUdpTransport extends FakeUdpTransport {
  _FlakeyStartUdpTransport(this._shouldFail);
  final bool Function() _shouldFail;

  @override
  Future<void> startClient({int port = 4444}) async {
    if (_shouldFail()) {
      throw const SocketException('Network unreachable');
    }
    await super.startClient(port: port);
  }
}

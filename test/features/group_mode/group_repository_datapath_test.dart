// issue-12 batch 2: NAN data path behind `nan_data_path_enabled`, known-guest
// rejoin, and host sync routing (one data fan-out call, messages only to
// joined peers without a link). Platform edges are fakes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/domain/models/wifi_aware_state.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter_test/flutter_test.dart';

class _Udp extends Fake implements UdpTransport {
  final _packets = StreamController<BinaryPacket>.broadcast(sync: true);
  bool _running = false;
  @override
  Stream<BinaryPacket> get packets => _packets.stream;
  @override
  bool get isRunning => _running;
  @override
  Future<void> startHost(int port) async => _running = true;
  @override
  Future<void> startClient({int port = 4444}) async => _running = true;
  @override
  Future<void> stop() async => _running = false;
  @override
  void send(BinaryPacket packet, InternetAddress address, int port) {}
  @override
  void sendBytes(Uint8List bytes, InternetAddress address, int port) {}
  void inject(BinaryPacket p) => _packets.add(p);
}

/// Records every NAN call, in order, into [log].
class _Nan extends Fake implements WifiAwareChannel {
  final nanData = StreamController<Map<dynamic, dynamic>>.broadcast(sync: true);
  final state = StreamController<WifiAwareState>.broadcast(sync: true);
  final log = <String>[];
  final many = <List<String>>[];
  int dataAll = 0;

  @override
  Stream<Map<dynamic, dynamic>> get nanDataStream => nanData.stream;
  @override
  Stream<WifiAwareState> get stateChanges => state.stream;
  @override
  Future<bool> isSupported() async => false;
  @override
  Future<void> stop() async {}
  @override
  Future<bool> connect({required String peerId, required String roomId}) async {
    log.add('connect:$peerId:$roomId');
    return true;
  }

  @override
  Future<void> disconnect({String? peerId}) async =>
      log.add('disconnect:$peerId');
  @override
  void sendNanMessageNoWait(String peerId, Uint8List bytes) =>
      log.add('msg:$peerId:${BinaryPacket.fromBytes(bytes)?.type.name}');
  @override
  void sendNanDataNoWait(Uint8List bytes, String targetIp, int port) =>
      log.add('data:$targetIp');
  @override
  void sendNanDataAllNoWait(Uint8List bytes, int port) => dataAll++;
  @override
  void sendNanMessageManyNoWait(List<String> peerIds, Uint8List bytes) =>
      many.add(List.of(peerIds)..sort());

  void deliver(String peerId, BinaryPacket p) => nanData.add({
    'bytes': p.toBytes(),
    'address': '',
    'port': 0,
    'peerId': peerId,
  });

  List<String> connects() => log.where((e) => e.startsWith('connect')).toList();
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
}

const _code = 'ABC123';
const _room = 'room_$_code';

GroupSession _session({
  bool allowLateJoin = true,
  bool requireApproval = false,
  int? maxGuests,
}) => GroupSession(
  roomId: _room,
  role: VisualizerRole.host,
  eventCode: _code,
  eventName: 'Rooftop',
  isPublic: true,
  isLocked: false,
  allowLateJoin: allowLateJoin,
  requireApproval: requireApproval,
  maxGuests: maxGuests,
);

BinaryPacket _join() => BinaryPacket(
  type: PacketType.joinRequest,
  payload: Uint8List.fromList(
    utf8.encode(jsonEncode({'eventCode': _code, 'method': 'nearby'})),
  ),
);

BinaryPacket _ack({String? roomId = _room}) => BinaryPacket(
  type: PacketType.joinAck,
  payload: Uint8List.fromList(
    utf8.encode(jsonEncode({'status': 'accepted', 'roomId': ?roomId})),
  ),
);

BinaryPacket _tick() =>
    BinaryPacket(type: PacketType.syncTick, payload: Uint8List(61));

void main() {
  late _Udp udp;
  late _Nan nan;
  late GroupRepository repo;
  var flag = false;

  setUp(() {
    udp = _Udp();
    nan = _Nan();
    flag = false;
    repo = GroupRepository(udp, nan, _Ble(), nanDataPathEnabled: () => flag);
  });

  tearDown(() async {
    await repo.stop();
    repo.dispose();
  });

  group('host: connect on accept', () {
    test('flag on: connect(peer, roomId) goes out before the JOIN_ACK', () async {
      flag = true;
      await repo.startHosting(_session());
      nan.deliver('peerA', _join());
      expect(nan.connects(), ['connect:peerA:$_room']);
      expect(
        nan.log.indexOf('connect:peerA:$_room'),
        lessThan(nan.log.indexOf('msg:peerA:joinAck')),
      );
    });

    test('flag off: no connect, the ACK still goes out', () async {
      await repo.startHosting(_session());
      nan.deliver('peerA', _join());
      expect(nan.connects(), isEmpty);
      expect(nan.log, contains('msg:peerA:joinAck'));
    });

    test('a UDP join never asks for a NAN data path', () async {
      flag = true;
      await repo.startHosting(_session());
      udp.inject(BinaryPacket.fromBytes(_join().toBytes(),
          sourceAddress: '192.168.1.20', sourcePort: 4444)!);
      expect(nan.connects(), isEmpty);
    });

    test('the flag is read once per session', () async {
      flag = true;
      await repo.startHosting(_session());
      flag = false;
      nan.deliver('peerA', _join());
      expect(nan.connects(), hasLength(1));
    });

    test('approval: connect before the ACK when the host approves', () async {
      flag = true;
      await repo.startHosting(_session(requireApproval: true));
      final pending = <List<PendingApproval>>[];
      final sub = repo.approvalRequests.listen(pending.add);
      nan.deliver('peerA', _join());
      await Future<void>.delayed(Duration.zero);
      expect(nan.connects(), isEmpty, reason: 'not before approval');
      repo.approveGuest(pending.last.single.id);
      expect(
        nan.log.indexOf('connect:peerA:$_room'),
        allOf(greaterThanOrEqualTo(0),
            lessThan(nan.log.indexOf('msg:peerA:joinAck'))),
      );
      await sub.cancel();
    });
  });

  group('client: connect on JOIN_ACK', () {
    test('flag on: every NAN ACK asks for the link with the ACK roomId',
        () async {
      flag = true;
      await repo.startDiscovery();
      nan.deliver('hostP', _ack());
      nan.deliver('hostP', _ack());
      expect(nan.connects(), ['connect:hostP:$_room', 'connect:hostP:$_room'],
          reason: 'native dedups; Dart retries on each ACK');
    });

    test('flag off: no connect', () async {
      await repo.startDiscovery();
      nan.deliver('hostP', _ack());
      expect(nan.connects(), isEmpty);
    });

    test('an ACK without roomId does not connect', () async {
      flag = true;
      await repo.startDiscovery();
      nan.deliver('hostP', _ack(roomId: null));
      expect(nan.connects(), isEmpty);
    });

    test('a UDP ACK does not connect', () async {
      flag = true;
      await repo.startDiscovery();
      udp.inject(BinaryPacket.fromBytes(_ack().toBytes(),
          sourceAddress: '192.168.1.1', sourcePort: 4444)!);
      expect(nan.connects(), isEmpty);
    });
  });

  group('known guests rejoin past the join gates', () {
    test('allowLateJoin=false: a known guest gets back in, a new one is 0x04',
        () async {
      await repo.startHosting(_session(allowLateJoin: false));
      repo.setShowStarted(false);
      nan.deliver('peerA', _join());
      repo.setShowStarted(true);
      nan.log.clear();
      nan.deliver('peerA', _join());
      nan.deliver('peerB', _join());
      expect(nan.log, contains('msg:peerA:joinAck'));
      expect(nan.log, contains('msg:peerB:joinReject'));
      expect(repo.memberCount, 2);
    });

    test('approval room: a known guest is not queued again', () async {
      await repo.startHosting(_session(requireApproval: true));
      final pending = <List<PendingApproval>>[];
      final sub = repo.approvalRequests.listen(pending.add);
      nan.deliver('peerA', _join());
      await Future<void>.delayed(Duration.zero);
      repo.approveGuest(pending.last.single.id);
      nan.log.clear();
      nan.deliver('peerA', _join());
      expect(nan.log, contains('msg:peerA:joinAck'));
      await sub.cancel();
    });

    test('maxGuests still holds for a new guest; a counted one rejoins',
        () async {
      await repo.startHosting(_session(maxGuests: 1));
      nan.deliver('peerA', _join());
      nan.log.clear();
      nan.deliver('peerB', _join());
      nan.deliver('peerA', _join());
      expect(nan.log, contains('msg:peerB:joinReject'));
      expect(nan.log, contains('msg:peerA:joinAck'));
      expect(repo.memberCount, 2);
    });
  });

  group('host sync routing', () {
    Future<void> hostWithPeers() async {
      await repo.startHosting(_session());
      for (final p in ['A', 'B', 'C']) {
        nan.deliver(p, _join());
      }
    }

    test('linked peer: one data fan-out, messages only to the unlinked',
        () async {
      await hostWithPeers();
      nan.state.add(const WifiAwareState(
        nanClientIpv6List: ['fe80::1'],
        nanLinkedPeerIds: ['A'],
      ));
      repo.sendSyncPacket(_tick());
      expect(nan.dataAll, 1);
      expect(nan.many, [
        ['B', 'C'],
      ]);
      expect(nan.log.where((e) => e.startsWith('data:')), isEmpty,
          reason: 'no per-client data loop');
    });

    test('every peer linked: no NAN messages at all', () async {
      await hostWithPeers();
      nan.state.add(const WifiAwareState(
        nanClientIpv6List: ['fe80::1', 'fe80::2', 'fe80::3'],
        nanLinkedPeerIds: ['A', 'B', 'C'],
      ));
      repo.sendSyncPacket(_tick());
      expect(nan.dataAll, 1);
      expect(nan.many, isEmpty);
    });

    test('old native (no linked list): messages to every joined peer',
        () async {
      await hostWithPeers();
      repo.sendSyncPacket(_tick());
      expect(nan.dataAll, 0);
      expect(nan.many, [
        ['A', 'B', 'C'],
      ]);
    });

    test('the tick gate still thins ticks; control packets pass', () async {
      await hostWithPeers();
      repo.sendSyncPacket(_tick());
      repo.sendSyncPacket(_tick());
      repo.sendSyncPacket(
          BinaryPacket(type: PacketType.showPhase, payload: Uint8List(2)));
      expect(nan.many, hasLength(2), reason: '1 tick + 1 showPhase');
    });
  });

  group('state map', () {
    test('nanLinkedPeerIds parses; garbage entries are dropped', () {
      final s = WifiAwareState.fromMap({
        'nanLinkedPeerIds': ['A', 3, null, 'B'],
      });
      expect(s.nanLinkedPeerIds, ['A', 'B']);
      expect(WifiAwareState.fromMap({}).nanLinkedPeerIds, isEmpty);
    });
  });
}

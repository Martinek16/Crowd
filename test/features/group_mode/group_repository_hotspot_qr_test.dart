import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/core/app_health_diagnostics.dart';
import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/domain/models/wifi_aware_state.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/join_code.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter_test/flutter_test.dart';

class _UdpStub extends Fake implements UdpTransport {
  final _packets = StreamController<BinaryPacket>.broadcast(sync: true);
  bool _running = false;
  int startClientCalls = 0;
  int stopCalls = 0;

  @override
  Stream<BinaryPacket> get packets => _packets.stream;

  @override
  bool get isRunning => _running;

  @override
  Future<void> startClient({int port = 4444}) async {
    _running = true;
    startClientCalls++;
  }

  @override
  Future<void> startHost(int port) async => _running = true;

  @override
  Future<void> stop() async {
    _running = false;
    stopCalls++;
  }

  @override
  void send(BinaryPacket packet, InternetAddress address, int port) {}

  @override
  void sendBytes(Uint8List bytes, InternetAddress address, int port) {}

  void injectPacket(BinaryPacket packet) => _packets.add(packet);
}

class _NanStub extends Fake implements WifiAwareChannel {
  final _data = StreamController<Map<dynamic, dynamic>>.broadcast(sync: true);
  final _state = StreamController<WifiAwareState>.broadcast(sync: true);

  @override
  Stream<Map<dynamic, dynamic>> get nanDataStream => _data.stream;

  @override
  Stream<WifiAwareState> get stateChanges => _state.stream;

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<void> stop() async {}
}

class _BleStub extends Fake implements BleChannel {
  final _hotspots = StreamController<BleHotspotInfo>.broadcast(sync: true);
  final _iosHosts = StreamController<BleIosHostInfo>.broadcast(sync: true);

  bool joinResult = true;
  final List<({String ssid, String passphrase, bool allowApi29})> joinCalls =
      [];
  int leaveNetworkCalls = 0;

  @override
  Stream<BleHotspotInfo> get hotspotDiscovered => _hotspots.stream;

  @override
  Stream<BleIosHostInfo> get iosHostDiscovered => _iosHosts.stream;

  @override
  Future<bool> startScanning() async => true;

  @override
  Future<void> stopScanning() async {}

  @override
  Future<bool> startScanningForIosHost() async => true;

  @override
  Future<void> stopScanningForIosHost() async {}

  @override
  Future<bool> joinNetwork({
    required String ssid,
    required String passphrase,
    bool allowApi29 = false,
    int timeoutMs = 20000,
  }) async {
    joinCalls.add((
      ssid: ssid,
      passphrase: passphrase,
      allowApi29: allowApi29,
    ));
    return joinResult;
  }

  @override
  Future<void> leaveNetwork() async {
    leaveNetworkCalls++;
  }
}

void main() {
  tearDown(() => AppHealthDiagnostics.instance.reset());

  group('QR hotspot payload codec (issue-90)', () {
    test('builds and parses fragment with special characters intact', () {
      final url = buildCrowdJoinQrUrl(
        code: 'ABC234',
        hotspotSsid: 'DIRECT-aB-Crowd Host',
        hotspotPassphrase: 'p@ss+word=12&34!',
      );
      expect(url.startsWith('https://crowdapp.live/join/ABC234#'), isTrue);

      final parsed = parseCrowdJoinPayload(Uri.parse(url));
      expect(parsed, isNotNull);
      expect(parsed!.code, 'ABC234');
      expect(parsed.hasHotspot, isTrue);
      expect(parsed.hotspotSsid, 'DIRECT-aB-Crowd Host');
      expect(parsed.hotspotPassphrase, 'p@ss+word=12&34!');
    });

    test('allowHotspotFragment: false strips hotspot fields', () {
      final url = buildCrowdJoinQrUrl(
        code: 'ABC234',
        hotspotSsid: 'DIRECT-Crowd',
        hotspotPassphrase: 'password123',
      );
      final parsed = parseCrowdJoinPayload(
        Uri.parse(url),
        allowHotspotFragment: false,
      );
      expect(parsed, isNotNull);
      expect(parsed!.code, 'ABC234');
      expect(parsed.hasHotspot, isFalse);
      expect(parsed.hotspotSsid, isNull);
      expect(parsed.hotspotPassphrase, isNull);
    });

    test('rejects invalid hotspot bounds and control chars while keeping code', () {
      // > 32 UTF-8 byte SSID
      final longSsid = 'S' * 33;
      expect(
        buildCrowdJoinQrUrl(
          code: 'ABC234',
          hotspotSsid: longSsid,
          hotspotPassphrase: 'password123',
        ),
        'https://crowdapp.live/join/ABC234',
      );
      final parsedLongSsid = parseCrowdJoinPayload(
        Uri.parse('https://crowdapp.live/join/ABC234#s=$longSsid&p=password123'),
      );
      expect(parsedLongSsid?.code, 'ABC234');
      expect(parsedLongSsid?.hasHotspot, isFalse);

      // 1..7 byte WPA2 passphrase invalid; open empty passphrase valid
      final parsedShortPass = parseCrowdJoinPayload(
        Uri.parse('https://crowdapp.live/join/ABC234#s=DIRECT-x&p=1234567'),
      );
      expect(parsedShortPass?.code, 'ABC234');
      expect(parsedShortPass?.hasHotspot, isFalse);

      final parsedOpen = parseCrowdJoinPayload(
        Uri.parse('https://crowdapp.live/join/ABC234#s=DIRECT-open&p='),
      );
      expect(parsedOpen?.hasHotspot, isTrue);
      expect(parsedOpen?.hotspotPassphrase, '');

      // > 63 byte passphrase invalid
      final parsedLongPass = parseCrowdJoinPayload(
        Uri.parse(
          'https://crowdapp.live/join/ABC234#s=DIRECT-x&p=${'a' * 64}',
        ),
      );
      expect(parsedLongPass?.hasHotspot, isFalse);

      // Control characters rejected
      final parsedCtrl = parseCrowdJoinPayload(
        Uri.parse(
          'https://crowdapp.live/join/ABC234#s=DIRECT%0Ax&p=password123',
        ),
      );
      expect(parsedCtrl?.hasHotspot, isFalse);
    });

    test('rejects non-Crowd hosts while parseCrowdJoinUri remains unchanged', () {
      expect(
        parseCrowdJoinPayload(
          Uri.parse('https://evil.example/join/ABC234#s=DIRECT-x&p=password123'),
        ),
        isNull,
      );
      expect(
        parseCrowdJoinUri(
          Uri.parse('https://crowdapp.live/join/ABC234#s=DIRECT-x&p=password123'),
        ),
        'ABC234',
      );
    });
  });

  group('GroupRepository UDP tracking & explicit hotspot join (issue-90)', () {
    test('udpRxCount tracks incoming UDP packets and resets on discovery/stop', () async {
      final udp = _UdpStub();
      final repo = GroupRepository(
        udp,
        _NanStub(),
        _BleStub(),
        subnetBroadcasts: () async => const [],
      );
      addTearDown(() async {
        await repo.stop();
        repo.dispose();
      });

      expect(repo.udpRxCount, 0);
      await repo.startDiscovery();
      expect(repo.udpRxCount, 0);

      udp.injectPacket(
        BinaryPacket(
          type: PacketType.heartbeat,
          payload: Uint8List(0),
          sourceAddress: '192.168.1.10',
        ),
      );
      expect(repo.udpRxCount, 1);

      await repo.startDiscovery();
      expect(repo.udpRxCount, 0);

      udp.injectPacket(
        BinaryPacket(
          type: PacketType.heartbeat,
          payload: Uint8List(0),
          sourceAddress: '192.168.1.10',
        ),
      );
      expect(repo.udpRxCount, 1);

      await repo.stop();
      expect(repo.udpRxCount, 0);
    });

    test('joinHotspotNetwork guards empty SSID and restarts UDP client on join', () async {
      final udp = _UdpStub();
      final ble = _BleStub();
      final repo = GroupRepository(
        udp,
        _NanStub(),
        ble,
        subnetBroadcasts: () async => ['192.168.49.255'],
      );
      addTearDown(() async {
        await repo.stop();
        repo.dispose();
      });

      expect(
        await repo.joinHotspotNetwork(ssid: '', passphrase: 'password123'),
        isFalse,
      );
      expect(ble.joinCalls, isEmpty);

      ble.joinResult = false;
      expect(
        await repo.joinHotspotNetwork(
          ssid: 'DIRECT-Crowd',
          passphrase: 'password123',
        ),
        isFalse,
      );
      expect(udp.startClientCalls, 0);

      ble.joinResult = true;
      expect(
        await repo.joinHotspotNetwork(
          ssid: 'DIRECT-Crowd',
          passphrase: 'password123',
        ),
        isTrue,
      );
      expect(ble.joinCalls.length, 2);
      expect(udp.startClientCalls, 1);
      expect(udp.isRunning, isTrue);

      // Must unconditionally rebind UDP client even when UDP was already running
      // (e.g. Home discovery opened the socket on cellular before hotspot join).
      expect(
        await repo.joinHotspotNetwork(
          ssid: 'DIRECT-Crowd',
          passphrase: 'password123',
        ),
        isTrue,
      );
      expect(udp.startClientCalls, 2);

      // Explicit leaveHotspotNetwork + startDiscovery both unbind any leftover hotspot.
      await repo.leaveHotspotNetwork();
      expect(ble.leaveNetworkCalls, 1);
      await repo.startDiscovery();
      expect(ble.leaveNetworkCalls, 2);
      expect(repo.bleHotspotForRoom('ABC234'), isNull);
    });
  });
}

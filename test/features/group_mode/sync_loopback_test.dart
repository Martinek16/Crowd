// Host and guest GroupRepository in one process, joined by a simulated NAN
// link (issue-24): join -> ack -> sync ticks thinned to NAN-message rate ->
// the guest's receive statistics (SyncTelemetry.noteSyncTick, the same path
// the visualizer uses) -> the host's tx counts. What one phone cannot test.
//
// Time is simulated: both repositories read the sim clock, the link delivers
// each message at send time + latency (+ jitter, loss, or held to a burst
// release), and the guest's own wall clock runs [_guestOffsetMs] ahead of the
// host's so the one-way clock has a real offset to remove.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crowd/audio/clock_sync.dart';
import 'package:crowd/audio/grid_descriptor.dart';
import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/sync_telemetry.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/domain/models/wifi_aware_state.dart';
import 'package:crowd/features/group_mode/discovered_room.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter_test/flutter_test.dart';

const _code = 'SIM777';
const _guestOffsetMs = 5000;

class _Clock {
  int now = 1700000000000;
}

/// The air between the phones: NAN follow-up messages only.
class _Link {
  _Link(
    this.clock, {
    this.latencyMs = 15,
    this.jitterMs = 0,
    this.loss = 0,
    this.burstPeriodMs = 0,
    int seed = 7,
  }) : _rng = Random(seed);

  final _Clock clock;
  final int latencyMs;
  final int jitterMs;
  final double loss;

  /// > 0: messages are held and released together every this many ms.
  final int burstPeriodMs;
  final Random _rng;
  final Map<String, _Nan> nodes = {};
  final List<(int, String, String, Uint8List)> _queue = [];

  void send(String from, String to, Uint8List bytes) {
    if (_rng.nextDouble() < loss) return;
    var at = clock.now + latencyMs + (jitterMs > 0 ? _rng.nextInt(jitterMs + 1) : 0);
    if (burstPeriodMs > 0) at = (at ~/ burstPeriodMs + 1) * burstPeriodMs;
    _queue.add((at, from, to, bytes));
  }

  /// Deliver everything due by [t], each at its own arrival time. The
  /// repositories' merged packet stream is asynchronous, so every delivery
  /// is followed by a turn of the event loop — the receiver then reads the
  /// clock at that message's arrival, not at the end of the step.
  Future<void> runUntil(int t) async {
    while (true) {
      _queue.sort((a, b) => a.$1.compareTo(b.$1));
      if (_queue.isEmpty || _queue.first.$1 > t) break;
      final (at, from, to, bytes) = _queue.removeAt(0);
      clock.now = at;
      nodes[to]?.deliver(from, bytes);
      await Future<void>.delayed(Duration.zero);
    }
    clock.now = t;
  }
}

class _Nan extends Fake implements WifiAwareChannel {
  _Nan(this.link, this.id) {
    link.nodes[id] = this;
  }

  final _Link link;
  final String id;
  final _data = StreamController<Map<dynamic, dynamic>>.broadcast(sync: true);
  final _state = StreamController<WifiAwareState>.broadcast(sync: true);

  void deliver(String from, Uint8List bytes, {int? rxMs}) => _data.add({
    'bytes': bytes,
    'address': '',
    'port': 0,
    'peerId': from,
    'rxMs': ?rxMs,
  });

  @override
  Stream<Map<dynamic, dynamic>> get nanDataStream => _data.stream;
  @override
  Stream<WifiAwareState> get stateChanges => _state.stream;
  @override
  Future<bool> isSupported() async => true;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<bool> start() async => true;
  @override
  Future<void> stop() async {}
  @override
  Future<bool> publish({
    required String serviceName,
    String? serviceInfo,
    bool instantMode = false,
  }) async => true;
  @override
  Future<bool> subscribe({
    required String serviceName,
    bool instantMode = false,
  }) async => true;
  @override
  Future<WifiAwareState> getSnapshot() async =>
      const WifiAwareState(isSupported: true, isAvailable: true);
  @override
  Future<bool> connect({required String peerId, required String roomId}) async =>
      true;
  @override
  Future<void> disconnect({String? peerId}) async {}
  @override
  void sendNanMessageNoWait(String peerId, Uint8List bytes) =>
      link.send(id, peerId, bytes);
  @override
  void sendNanMessageManyNoWait(List<String> peerIds, Uint8List bytes) {
    for (final p in peerIds) {
      link.send(id, p, bytes);
    }
  }

  @override
  void sendNanDataAllNoWait(Uint8List bytes, int port) {}
  @override
  void sendNanDataNoWait(Uint8List bytes, String targetIp, int port) {}
}

/// No shared network: UDP goes nowhere.
class _NoUdp extends Fake implements UdpTransport {
  final _p = StreamController<BinaryPacket>.broadcast(sync: true);
  bool _running = false;
  @override
  Stream<BinaryPacket> get packets => _p.stream;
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

/// One run: join, then [seconds] of host ticks every [tickMs].
class _Run {
  _Run(this.link) : clock = link.clock;

  final _Link link;
  final _Clock clock;
  late final GroupRepository host;
  late final GroupRepository guest;
  final tel = SyncTelemetry()..applyRemoteConfig({'sync_tel_enabled': 1});
  final clockSync = ClockSync();
  bool acked = false;

  Future<void> start() async {
    host = GroupRepository(_NoUdp(), _Nan(link, 'H'), _Ble(), nowMs: () => clock.now);
    guest = GroupRepository(
      _NoUdp(),
      _Nan(link, 'G'),
      _Ble(),
      nowMs: () => clock.now + _guestOffsetMs,
    );
    await host.startHosting(
      GroupSession(
        roomId: 'room_$_code',
        role: VisualizerRole.host,
        eventCode: _code,
        eventName: 'Sim',
        isPublic: true,
        isLocked: false,
      ),
    );
    await guest.startDiscovery();
    guest.packets.listen((p) {
      if (p.type == PacketType.joinAck) acked = true;
      if (p.type != PacketType.syncTick) return;
      // Same order as the visualizer: statistics first, then the clock sample.
      final local = clock.now + _guestOffsetMs;
      tel.noteSyncTick(
        p,
        recvMs: local,
        hostClock: clockSync.ready ? clockSync.hostTime : null,
        ageClock: 'ow',
      );
      final hostSend = GridDescriptor.hostTimeInSyncTick(p.payload);
      if (hostSend != null) clockSync.addOneWaySample(hostSend, local);
    });
    guest.sendJoinRequest(
      DiscoveredRoom(
        roomId: 'room_$_code',
        name: 'Sim',
        hostAddress: 'H',
        port: 4444,
        isLocked: false,
        isListable: true,
        isNanPeer: true,
        lastSeen: DateTime.now(),
      ),
    );
    await link.runUntil(clock.now + 200);
  }

  Future<void> ticks({int seconds = 30, int tickMs = 33}) async {
    final end = clock.now + seconds * 1000;
    var seq = 1;
    while (clock.now < end) {
      final t = clock.now + tickMs;
      await link.runUntil(t);
      final payload = Uint8List(
        GridDescriptor.syncTickOffset + GridDescriptor.byteLengthV2,
      );
      GridDescriptor(
        hostTimeMs: t,
        anchorHostMs: t,
        swapStride: 1,
        paletteSeed: 0,
        epoch: 1,
      ).writeInto(payload, GridDescriptor.syncTickOffset);
      host.sendSyncPacket(
        BinaryPacket(type: PacketType.syncTick, sequence: seq++, payload: payload),
      );
    }
    await link.runUntil(clock.now + 2000); // drain
  }

  Map<String, dynamic> get nm =>
      (tel.summary()['rx'] as Map)['nm'] as Map<String, dynamic>;
  int get txNm => host.txTicks['nm'] ?? 0;

  Future<void> stop() async {
    await guest.stop();
    await host.stop();
  }
}

void main() {
  test('join over NAN messages: the guest gets JOIN_ACK, the host counts it',
      () async {
    final run = _Run(_Link(_Clock()));
    await run.start();
    expect(run.acked, isTrue);
    expect(run.host.memberCount, 2, reason: 'host + guest');
    await run.stop();
  });

  test('steady NAN link: ticks thinned to ~5 Hz, no burst, no loss, small age',
      () async {
    final run = _Run(_Link(_Clock(), latencyMs: 15, jitterMs: 6));
    await run.start();
    await run.ticks();
    final nm = run.nm;
    // 30 Hz ticks, NAN gate 200 ms -> every 7th tick (231 ms).
    expect((nm['gap'] as Map)['p50'], inInclusiveRange(220, 240));
    expect(nm['burst'], 0.0);
    expect(run.txNm, greaterThan(100));
    expect(nm['n'], run.txNm, reason: 'nothing lost on the link');
    expect((nm['age'] as Map)['p95'], lessThanOrEqualTo(6),
        reason: 'one-way age = delay above the fastest packet = the jitter');
    await run.stop();
  });

  test('20 Hz ticks (normal state): NAN messages at 200 ms', () async {
    final run = _Run(_Link(_Clock()));
    await run.start();
    await run.ticks(tickMs: 50);
    expect((run.nm['gap'] as Map)['p50'], 200);
    await run.stop();
  });

  test('~524 ms delivery bursts are unmistakable in the summary', () async {
    final run = _Run(_Link(_Clock(), burstPeriodMs: 524));
    await run.start();
    await run.ticks();
    final nm = run.nm;
    final gap = nm['gap'] as Map;
    final hist = nm['gap_hist'] as List;
    expect(gap['p50'], lessThan(10), reason: 'most arrivals come in a pile');
    expect(gap['p95'], greaterThanOrEqualTo(450));
    expect(nm['burst'] as double, greaterThan(0.4));
    expect(hist[5], greaterThan(10), reason: '450-600 ms bucket = the cycle');
    expect((nm['age'] as Map)['max'], greaterThanOrEqualTo(250),
        reason: 'held messages are old on arrival');
    expect(nm['n'], run.txNm, reason: 'held, not lost');
    await run.stop();
  });

  test('10 % loss on the link reads as 1 - rx/tx', () async {
    final run = _Run(_Link(_Clock(), loss: 0.10, seed: 3));
    await run.start();
    await run.ticks(seconds: 60);
    final lossRxTx = 1 - (run.nm['n'] as int) / run.txNm;
    expect(lossRxTx, inInclusiveRange(0.05, 0.15));
    // The guest's own seq-based loss is NOT the link loss on 'nm': the host
    // thins the ticks, so most sequence numbers were never sent.
    expect(run.nm['loss'] as double, greaterThan(0.8));
    await run.stop();
  });

  test('guest clock offset does not leak into the age', () async {
    final run = _Run(_Link(_Clock(), latencyMs: 40));
    await run.start();
    await run.ticks(seconds: 10);
    // Constant latency, no jitter: every age is 0 once the clock is ready,
    // although the guest's wall clock is 5 s ahead and the link takes 40 ms.
    expect(run.nm['age'], {'p50': 0, 'p95': 0, 'max': 0});
    await run.stop();
  });

  test('NAN rxMs socket timestamp removes UI event-loop jitter when netLowLatency is ON', () async {
    final clock = _Clock();
    final link = _Link(clock, latencyMs: 10);
    final run = _Run(link);
    await run.start();
    run.guest.configureBasic({'net_low_latency_enabled': 1});

    BinaryPacket? lastTick;
    run.guest.packets.listen((p) {
      if (p.type == PacketType.syncTick) lastTick = p;
    });

    final payload = Uint8List(
      GridDescriptor.syncTickOffset + GridDescriptor.byteLengthV2,
    );
    GridDescriptor(
      hostTimeMs: clock.now,
      anchorHostMs: clock.now,
      swapStride: 1,
      paletteSeed: 0,
      epoch: 1,
    ).writeInto(payload, GridDescriptor.syncTickOffset);

    // Deliver a NAN message with a socket receive timestamp (rxMs = clock.now + 10),
    // while the main isolate clock advances by an extra 25 ms before processing.
    final socketRxMs = clock.now + _guestOffsetMs + 10;
    clock.now += 35;
    link.nodes['G']!.deliver(
      'H',
      BinaryPacket(type: PacketType.syncTick, sequence: 99, payload: payload).toBytes(),
      rxMs: socketRxMs,
    );
    await Future<void>.delayed(Duration.zero);

    expect(lastTick, isNotNull);
    expect(lastTick!.receivedAtMs, socketRxMs);
    await run.stop();
  });
}

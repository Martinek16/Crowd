// One host and a room full of guests on one simulated Wi-Fi: what one phone on a
// desk cannot show. Every phone runs the real GroupRepository; only the air
// between them is made up, and time is simulated.
//
// The air (assumed, not measured): unicast takes 2-6 ms plus a random queue
// (mean 6 ms), one packet in 50 is held up to 80 ms more, 1 % are lost.
// Broadcast waits up to 100 ms in the access point (phones sleep between
// beacons) and 8 % are lost: nothing repeats it. An iPhone signed with a free
// Apple ID neither sends nor hears broadcast; it finds the room over Bonjour.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crowd/audio/time_sync.dart';
import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/domain/models/wifi_aware_state.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

const _code = 'STAR42';

class _Air {
  _Air(this.trueNow, {int seed = 11}) : rng = Random(seed);

  /// True time in ms; no phone sees it.
  final double Function() trueNow;
  final Random rng;
  final Map<String, _Udp> phones = {};
  String? bonjour; // the room as the host advertises it

  /// Packets on the air by type; a broadcast counts once.
  final Map<PacketType, int> sent = {};
  final List<(double, PacketType)> history = [];

  void send(_Udp from, Uint8List bytes, String to) {
    final broadcast = to.endsWith('.255');
    if (broadcast && from.iPhone) return;
    final type = BinaryPacket.fromBytes(bytes)!.type;
    sent[type] = (sent[type] ?? 0) + 1;
    history.add((trueNow(), type));
    if (!broadcast) {
      final phone = phones[to];
      if (phone == null || rng.nextDouble() < 0.01) return;
      var ms = 2 + rng.nextDouble() * 4 - 6 * log(1 - rng.nextDouble());
      if (rng.nextInt(50) == 0) ms += rng.nextDouble() * 80;
      _deliver(phone, from, bytes, ms);
      return;
    }
    final wait = 2 + rng.nextDouble() * 100;
    for (final p in phones.values) {
      if (p == from || p.iPhone || rng.nextDouble() < 0.08) continue;
      _deliver(p, from, bytes, wait);
    }
  }

  void _deliver(_Udp to, _Udp from, Uint8List bytes, double ms) {
    Timer(Duration(microseconds: (ms * 1000).round()), () {
      if (identical(phones[to.ip], to)) to.receive(bytes, from.ip);
    });
  }

  int count(PacketType t) => sent[t] ?? 0;

  /// Most packets of [t] inside any 50 ms.
  int peak(PacketType t) {
    final at = [
      for (final e in history)
        if (e.$2 == t) e.$1,
    ];
    var best = 0;
    for (var i = 0, j = 0; j < at.length; j++) {
      while (at[j] - at[i] > 50) {
        i++;
      }
      best = max(best, j - i + 1);
    }
    return best;
  }
}

class _Udp extends Fake implements UdpTransport {
  _Udp(this.air, this.ip, {required this.iPhone}) {
    air.phones[ip] = this;
  }
  final _Air air;
  String ip;
  final bool iPhone;
  final _packets = StreamController<BinaryPacket>.broadcast(sync: true);
  bool _running = false;

  void move(String newIp) {
    air.phones.remove(ip);
    ip = newIp;
    air.phones[ip] = this;
  }

  void receive(Uint8List bytes, String from) {
    if (!_running) return;
    _packets.add(
      BinaryPacket.fromBytes(bytes, sourceAddress: from, sourcePort: 4444)!,
    );
  }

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
  void send(BinaryPacket packet, InternetAddress address, int port) =>
      sendBytes(packet.toBytes(), address, port);
  @override
  void sendBytes(Uint8List bytes, InternetAddress address, int port) {
    if (_running) air.send(this, bytes, address.address);
  }
}

class _Bonjour extends Fake implements WifiAwareChannel {
  _Bonjour(this.air);
  final _Air air;
  final _data = StreamController<Map<dynamic, dynamic>>.broadcast(sync: true);

  @override
  Stream<Map<dynamic, dynamic>> get nanDataStream => _data.stream;
  @override
  Stream<WifiAwareState> get stateChanges => const Stream.empty();
  @override
  Future<bool> isSupported() async => false;
  @override
  Future<bool> isAvailable() async => false;
  @override
  Future<void> stop() async {}
  @override
  Future<bool> startMdnsHost({required String serviceInfo}) async {
    air.bonjour = serviceInfo;
    return true;
  }

  @override
  Future<bool> startMdnsBrowse() async {
    Timer(Duration(milliseconds: 100 + air.rng.nextInt(300)), () {
      if (air.bonjour == null) return;
      _data.add({
        'type': 'mdnsRoom',
        'hostIp': '',
        'port': 4444,
        'serviceInfo': air.bonjour,
      });
    });
    return true;
  }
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
  Future<void> leaveNetwork() async {}
}

class _Guest {
  _Guest(this.room, int i)
    : iPhone = i.isEven,
      offsetMs = (room.air.rng.nextDouble() - 0.5) * 180000,
      ppm = (room.air.rng.nextDouble() - 0.5) * 80 {
    udp = _Udp(room.air, '192.168.1.${100 + i}', iPhone: iPhone);
    repo = room.repo(udp, () => localMs);
    repo.packets.listen(_onPacket);
  }

  final _Room room;
  final bool iPhone;
  final double offsetMs; // this phone's clock against true time
  final double ppm;
  late final _Udp udp;
  late final GroupRepository repo;
  final clock = TimeSync()
    ..applyRemoteConfig({'ts2_enabled': 1, 'ts2_skew_enabled': 1});
  bool asked = false; // the join page listens only after the guest's own tap
  bool joined = false;
  int _lastSeq = 0;
  int _look = 0;

  /// True time at which this phone showed each colour change.
  final Map<int, double> changedAt = {};

  int get localMs => (room.air.trueNow() * (1 + ppm * 1e-6) + offsetMs).floor();

  void _onPacket(BinaryPacket p) {
    if (p.type == PacketType.joinAck && asked) joined = true;
    if (p.type == PacketType.timeSyncPong) {
      final pong = TimeSync.parsePong(p.payload)!;
      clock.addPongSample(
        clientTxMs: pong.clientTxMs,
        hostRxMs: pong.hostRxMs,
        hostTxMs: pong.hostTxMs,
        localRecvMs: localMs,
      );
    }
    // The show takes the first copy of a tick and drops older ones.
    if (p.type == PacketType.syncTick && p.sequence > _lastSeq) {
      _lastSeq = p.sequence;
      if (p.payload[75] != _look) {
        _look = p.payload[75];
        changedAt[p.payload[61]] = room.air.trueNow();
      }
    }
  }

  /// Pings as the show sends them: 8 quick ones, then one a second.
  void startPings() {
    var n = 0;
    void next() => Timer(Duration(milliseconds: n < 8 ? 60 : 1000), () {
      n++;
      repo.sendSyncPacket(
        BinaryPacket(
          type: PacketType.timeSyncPing,
          payload: TimeSync.buildPing(localMs),
        ),
      );
      if (n < 25) next();
    });
    next();
  }

  /// This phone's idea of the host's clock, in ms off the truth.
  double clockErrorMs() =>
      clock.hostTime(localMs + 0.5) - (room.air.trueNow() + _Room.hostOffsetMs);
}

class _Room {
  _Room(this.tester, {required int guests, bool iPhoneHost = true}) {
    air = _Air(() => tester.binding.clock.now().microsecondsSinceEpoch / 1000);
    hostUdp = _Udp(air, '192.168.1.20', iPhone: iPhoneHost);
    host = repo(hostUdp, () => (air.trueNow() + hostOffsetMs).floor())
      ..timeSyncPongEnabled = true;
    this.guests = [for (var i = 0; i < guests; i++) _Guest(this, i)];
  }

  static const double hostOffsetMs = 1234;
  final WidgetTester tester;
  late final _Air air;
  late final _Udp hostUdp;
  late final GroupRepository host;
  late final List<_Guest> guests;
  int _seq = 0;
  final Map<int, double> changeSentAt = {};

  GroupRepository repo(_Udp udp, int Function() nowMs) => GroupRepository(
    udp,
    _Bonjour(air),
    _Ble(),
    lanDirectEnabled: () => true,
    localLanIpv4: () async => udp.ip,
    subnetBroadcasts: () async => const ['192.168.1.255'],
    nowMs: nowMs,
  );

  Future<void> run(int ms) => tester.pump(Duration(milliseconds: ms));

  Future<void> open() async {
    await host.startHosting(
      GroupSession(
        roomId: 'room_$_code',
        role: VisualizerRole.host,
        eventCode: _code,
        eventName: 'Star',
        isPublic: true,
        isLocked: false,
      ),
    );
    for (final g in guests) {
      await g.repo.startDiscovery();
    }
    await run(2000);
  }

  /// Everyone asks to join within 100 ms, as after a code shown on a stage, and
  /// asks again while unanswered (`joinResendAtMs`).
  Future<void> joinTogether() async {
    for (final g in guests) {
      for (final atMs in [0, 6000, 15000]) {
        Timer(Duration(milliseconds: atMs + air.rng.nextInt(100)), () {
          g.asked = true;
          if (!g.joined) g.repo.sendJoinRequestByCode(_code, method: 'qr');
        });
      }
    }
    await run(20000);
  }

  /// [seconds] of show: 30 ticks a second, a new colour every 500 ms.
  Future<void> play(int seconds) async {
    for (var ms = 0; ms < seconds * 1000; ms += 33) {
      final beat = ms ~/ 500;
      final fresh = beat != (ms - 33) ~/ 500 || ms == 0;
      final p = Uint8List(103);
      p[60] = fresh ? 1 : 0;
      p[61] = beat; // for the test only
      p[75] = 1 + beat % 2;
      if (fresh) changeSentAt[beat] = air.trueNow();
      host.sendSyncPacket(
        BinaryPacket(type: PacketType.syncTick, sequence: ++_seq, payload: p),
      );
      await run(33);
    }
    await run(300);
  }

  /// How late each guest showed each change, sorted.
  List<double> lateness({bool? iPhones}) => [
    for (final g in guests)
      if (iPhones == null || g.iPhone == iPhones)
        for (final e in changeSentAt.entries)
          (g.changedAt[e.key] ?? double.infinity) - e.value,
  ]..sort();

  Future<void> close() async {
    for (final r in [host, for (final g in guests) g.repo]) {
      var done = false;
      unawaited(r.stop().whenComplete(() => done = true));
      // Some cancels complete outside the simulated time.
      for (var i = 0; i < 20 && !done; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await run(50);
      }
      expect(done, isTrue, reason: 'a phone never finished leaving');
    }
    await run(20000); // the last pings and packets still on their way
  }
}

double _p95(List<double> sorted) => sorted[(sorted.length * 0.95).floor()];

void main() {
  // An Android host hears and sends broadcast, so it gets every copy of a
  // request and answers twice: the worst case for a crowd at the door.
  for (final n in [9, 40]) {
    testWidgets('$n guests join at once: all in, no flood of answers', (
      t,
    ) async {
      final room = _Room(t, guests: n, iPhoneHost: false);
      await room.open();
      await room.joinTogether();
      final answers = room.air.count(PacketType.joinAck);
      debugPrint(
        'STAT join $n: requests ${room.air.count(PacketType.joinRequest)}, '
        'answers $answers, '
        'most answers in 50 ms ${room.air.peak(PacketType.joinAck)}',
      );
      expect(room.guests.every((g) => g.joined), isTrue);
      expect(room.host.memberCount, n + 1);
      // One each, and a few broadcast for everybody.
      expect(answers, lessThanOrEqualTo(n + 10));
      await room.close();
    });
  }

  testWidgets('shared clock: 95 % of phones within 50 ms of each other', (
    t,
  ) async {
    final room = _Room(t, guests: 9);
    await room.open();
    await room.joinTogether();
    for (final g in room.guests) {
      g.startPings();
    }
    final errors = <double>[];
    final spreads = <double>[];
    await room.run(1000);
    for (var i = 0; i < 100; i++) {
      await room.run(100);
      final now = [for (final g in room.guests) g.clockErrorMs()];
      errors.addAll(now.map((e) => e.abs()));
      spreads.add(now.reduce(max) - now.reduce(min));
    }
    errors.sort();
    spreads.sort();
    debugPrint(
      'STAT clock: error p95 ${_p95(errors).toStringAsFixed(1)} ms, spread p95 '
      '${_p95(spreads).toStringAsFixed(1)} max ${spreads.last.toStringAsFixed(1)}; '
      'pings ${room.air.count(PacketType.timeSyncPing)}, '
      'pongs ${room.air.count(PacketType.timeSyncPong)}',
    );
    expect(_p95(spreads), lessThan(50));
    await room.close();
  });

  for (final n in [9, 30]) {
    testWidgets('a colour change reaches $n guests in time', (t) async {
      final room = _Room(t, guests: n);
      await room.open();
      await room.joinTogether();
      await room.play(30);
      final late = room.lateness();
      final iPhones = room.lateness(iPhones: true);
      final androids = room.lateness(iPhones: false);
      debugPrint(
        'STAT change $n: p95 ${_p95(late).toStringAsFixed(0)} ms '
        '(iPhones ${_p95(iPhones).toStringAsFixed(0)}, '
        'Androids ${_p95(androids).toStringAsFixed(0)}), '
        'max ${late.last.toStringAsFixed(0)}, '
        'ticks sent per second ${room.air.count(PacketType.syncTick) ~/ 30}',
      );
      expect(_p95(late), lessThan(50));
      await room.close();
    });
  }

  testWidgets('a host that changes Wi-Fi advertises its new address', (
    t,
  ) async {
    final room = _Room(t, guests: 1);
    await room.open();
    expect(room.air.bonjour, contains('"ip":"192.168.1.20"'));
    room.hostUdp.move('192.168.1.77');
    await room.run(4000);
    expect(room.air.bonjour, contains('"ip":"192.168.1.77"'));
    await room.close();
  });

  testWidgets('the host drops out and returns on another address', (t) async {
    final room = _Room(t, guests: 20);
    await room.open();
    await room.joinTogether();
    room.hostUdp.move('192.168.1.77');
    await room.run(4000); // the host notices and advertises it
    for (final g in room.guests) {
      g.joined = false;
    }
    room.air.sent.clear();
    room.air.history.clear();
    // Every phone notices the silence in the same instant, asks, and asks again
    // 2, 4 and 8 s later (`_scheduleAutoRejoin`).
    for (final s in [0, 2, 6, 14]) {
      Timer(Duration(seconds: s), () {
        for (final g in room.guests) {
          if (!g.joined) g.repo.sendRejoinRequest(_code);
        }
      });
    }
    await room.run(20000);
    debugPrint(
      'STAT rejoin 20: back ${room.guests.where((g) => g.joined).length}, '
      'requests ${room.air.count(PacketType.joinRequest)}, '
      'peak in 50 ms ${room.air.peak(PacketType.joinRequest)}',
    );
    expect(room.guests.every((g) => g.joined), isTrue);
    await room.close();
  });
}

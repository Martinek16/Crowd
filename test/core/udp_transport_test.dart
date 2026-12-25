// Real sockets on this computer. Dart closes a datagram socket after any failed
// send, so one address that refuses a packet used to cut the phone off from all
// others for 2 s. An iPhone signed with a free Apple ID refuses every broadcast,
// and the app broadcasts all the time. Refusal is provoked here with a packet
// larger than UDP allows; the code path is the same as for "No route to host".
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:flutter_test/flutter_test.dart';

final _tooBig = Uint8List(66000);
final _loopback = InternetAddress.loopbackIPv4;
final _broadcast = InternetAddress('255.255.255.255');

BinaryPacket _packet(int seq) => BinaryPacket(
  type: PacketType.heartbeat,
  sequence: seq,
  payload: Uint8List(0),
);

void main() {
  late UdpTransport phone;
  late RawDatagramSocket peer;
  late int port;
  final phoneGot = <int>[];
  final peerGot = <int>[];

  setUp(() async {
    phoneGot.clear();
    peerGot.clear();
    // A free port for the phone, then the peer on another one.
    final probe = await RawDatagramSocket.bind(_loopback, 0);
    port = probe.port;
    probe.close();
    peer = await RawDatagramSocket.bind(_loopback, 0);
    peer.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = peer.receive();
      final p = d == null ? null : BinaryPacket.fromBytes(d.data);
      if (p != null) peerGot.add(p.sequence);
    });
    phone = UdpTransport();
    phone.packets.listen((p) => phoneGot.add(p.sequence));
    await phone.startHost(port);
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });

  tearDown(() async {
    peer.close();
    await phone.dispose();
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 150));

  test('a refused broadcast does not touch unicast, either way', () async {
    for (var i = 1; i <= 5; i++) {
      phone.sendBytes(_tooBig, _broadcast, port);
      phone.send(_packet(i), _loopback, peer.port);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      peer.send(_packet(100 + i).toBytes(), _loopback, port);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await settle();
    expect(peerGot, [1, 2, 3, 4, 5]);
    expect(phoneGot, [101, 102, 103, 104, 105]);
  });

  test('a guest that refuses packets does not cut off the others', () async {
    final gone = InternetAddress('127.0.0.9');
    phone.sendBytes(_tooBig, gone, port);
    await settle();
    // Left alone for a while: one refusal, not one per tick.
    for (var i = 1; i <= 10; i++) {
      phone.sendBytes(_tooBig, gone, port);
      phone.send(_packet(i), _loopback, peer.port);
      peer.send(_packet(100 + i).toBytes(), _loopback, port);
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await settle();
    expect(peerGot, [for (var i = 1; i <= 10; i++) i]);
    expect(phoneGot, [for (var i = 1; i <= 10; i++) 100 + i]);
  });

  test('an answer to a broadcast comes back, also after a restart', () async {
    // Broadcast leaves from a port of its own, and a host answers a join to the
    // port it came from.
    final everyone = InternetAddress('127.255.255.255');
    final host = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final from = <int>[];
    host.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = host.receive();
      if (d == null) return;
      from.add(d.port);
      host.send(_packet(from.length).toBytes(), d.address, d.port);
    });
    phone.send(_packet(0), everyone, host.port);
    await settle();
    expect(phoneGot, [1]);

    // A new network: both sockets are opened again.
    await phone.startClient(port: port);
    phone.send(_packet(0), everyone, host.port);
    await settle();
    expect(phoneGot, [1, 2]);
    expect(from.toSet(), hasLength(2));
    host.close();
  });

  test('stopped twice on the way back from the background', () async {
    // The show stops on pause without waiting, then stops and starts on return.
    unawaited(phone.stop());
    await phone.stop();
    await phone.startClient(port: port);
    // The first stop used to time out after 2 s and take the new socket down.
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    peer.send(_packet(5).toBytes(), _loopback, port);
    await settle();
    expect(phoneGot, [5]);
  });

  test('stopped while it was still opening, then opened again', () async {
    await phone.stop();
    unawaited(phone.startClient(port: port));
    unawaited(phone.stop());
    await phone.startClient(port: port);
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    peer.send(_packet(6).toBytes(), _loopback, port);
    await settle();
    expect(phoneGot, [6]);
    await phone.stop();
    (await RawDatagramSocket.bind(_loopback, port)).close();
  });

  test('a socket stopped after an error is not opened again', () async {
    await phone.stop();
    final other = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: false,
    );
    await phone.startClient(port: port);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await phone.stop(); // the 2 s wait for a new try is running
    other.close();
    await Future<void>.delayed(const Duration(milliseconds: 2300));
    expect(phone.isRunning, isFalse);
  });

  test('a new socket that fails during an old wait gets its own try', () async {
    await phone.stop();
    final other = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: false,
    );
    await phone.startClient(port: port);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await phone.stop();
    await phone.startClient(port: port);
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    other.close(); // both sockets have failed by now
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    peer.send(_packet(8).toBytes(), _loopback, port);
    await settle();
    expect(phoneGot, [8]);
  });

  test('the last stop wins', () async {
    unawaited(phone.stop());
    unawaited(phone.startClient(port: port));
    await phone.stop();
    await settle();
    expect(phone.isRunning, isFalse);
  });

  test('two starts at once share one socket', () async {
    await phone.stop();
    await Future.wait([
      phone.startClient(port: port),
      phone.startClient(port: port),
    ]);
    await settle();
    peer.send(_packet(7).toBytes(), _loopback, port);
    await settle();
    expect(phoneGot, [7]);
    await phone.stop();
    // Nothing holds the port any more.
    (await RawDatagramSocket.bind(_loopback, port)).close();
  });

  test('a restart on the same port hears again at once', () async {
    await phone.stop();
    peer.send(_packet(1).toBytes(), _loopback, port);
    await phone.startClient(port: port);
    await settle();
    peer.send(_packet(2).toBytes(), _loopback, port);
    await settle();
    expect(phoneGot, [2]);
  });
}

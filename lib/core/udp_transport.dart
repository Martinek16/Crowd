import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'logger.dart';
import 'binary_protocol.dart';

// Commands sent to the isolate
enum TransportCommand {
  startHost,
  startClient,
  send,
  stop,
}

// Events received from the isolate
enum TransportEvent {
  started,
  stopped,
  packetReceived,
  error,
}

class UdpTransport {
  Isolate? _isolate;
  SendPort? _sendPort;
  ReceivePort? _receivePort;
  StreamSubscription? _subscription;
  Completer<void>? _stopCompleter;

  // Reconnect state — remembers last role and port so the socket can be
  // re-opened automatically after a network error.
  bool _isHost = false;
  int _lastPort = 4444;
  bool _reconnecting = false;
  static const _reconnectDelay = Duration(seconds: 2);

  final StreamController<BinaryPacket> _packetController = StreamController.broadcast();
  Stream<BinaryPacket> get packets => _packetController.stream;

  bool get isRunning => _isolate != null;

  Future<void> startHost(int port) async {
    _isHost = true;
    _lastPort = port;
    await _spawnResponseIsolate();
    _sendPort?.send({'cmd': TransportCommand.startHost, 'port': port});
  }

  Future<void> startClient({int port = 4444}) async {
    _isHost = false;
    _lastPort = port;
    await _spawnResponseIsolate();
    _sendPort?.send({'cmd': TransportCommand.startClient, 'port': port});
  }

  void send(BinaryPacket packet, InternetAddress address, int port) {
    if (_sendPort == null) {
      AppLogger.w('UDP', 'send() called but transport not running — packet dropped (${packet.type})');
      return;
    }
    sendBytes(packet.toBytes(), address, port);
  }

  /// Same as [send] for a packet that is already serialized.
  ///
  /// A host tick goes to every client plus a broadcast, and [send] re-ran
  /// `toBytes()` for each one: at 30 Hz with 8 clients that is ~270 identical
  /// serializations a second, of a packet the caller had already built once for
  /// the NAN path. The bytes are immutable once written, so one buffer serves
  /// every recipient.
  void sendBytes(Uint8List bytes, InternetAddress address, int port) {
    if (_sendPort == null) {
      AppLogger.w('UDP', 'sendBytes() called but transport not running — packet dropped');
      return;
    }
    _sendPort!.send({
      'cmd': TransportCommand.send,
      'bytes': bytes,
      'address': address.address,
      'port': port,
    });
  }

  Future<void> stop() async {
    if (_isolate == null) return;

    _stopCompleter = Completer<void>();
    _sendPort?.send({'cmd': TransportCommand.stop});

    try {
      await _stopCompleter!.future.timeout(const Duration(seconds: 2));
    } catch (_) {
      // Timeout - force cleanup below
    } finally {
      _stopCompleter = null;
      _cleanup();
    }
  }

  Future<void> dispose() async {
    _reconnecting = false;
    await stop();
    await _packetController.close();
  }

  /// Attempt to reconnect after a socket error.
  /// Waits [_reconnectDelay] then re-opens the socket on the same port/role.
  Future<void> _scheduleReconnect() async {
    if (_reconnecting || _packetController.isClosed) return;
    _reconnecting = true;
    AppLogger.w('UDP', 'Socket error — reconnecting in ${_reconnectDelay.inSeconds}s (port=$_lastPort, host=$_isHost)');
    await Future<void>.delayed(_reconnectDelay);
    if (_packetController.isClosed) return; // disposed while waiting
    _reconnecting = false;
    _cleanup();
    try {
      if (_isHost) {
        await startHost(_lastPort);
      } else {
        await startClient(port: _lastPort);
      }
      AppLogger.i('UDP', 'Reconnected successfully (port=$_lastPort)');
    } catch (e) {
      AppLogger.e('UDP', 'Reconnect failed: $e');
    }
  }

  Future<void> _spawnResponseIsolate() async {
    if (_isolate != null) return;

    _receivePort = ReceivePort();
    _isolate = await Isolate.spawn(_isolateEntryPoint, _receivePort!.sendPort);

    final Completer<void> readyCompleter = Completer();

    _subscription = _receivePort!.listen((message) {
      if (message is SendPort) {
        _sendPort = message;
        readyCompleter.complete();
      } else if (message is Map) {
        final event = message['event'] as TransportEvent;
        switch (event) {
          case TransportEvent.packetReceived:
             final bytes = message['bytes'] as Uint8List;
             final packet = BinaryPacket.fromBytes(
               bytes,
               sourceAddress: message['address'] as String?,
               sourcePort: message['port'] as int?,
               receivedAtMs: (message['rxMs'] as num?)?.toInt(),
             );
             if (packet != null) {
               _packetController.add(packet);
             }
             break;
          case TransportEvent.stopped:
             _stopCompleter?.complete();
             break;
          case TransportEvent.error:
             final errorMsg = message['error'].toString();
             AppLogger.e('UDP', errorMsg);
             // Auto-reconnect on socket errors (not on deliberate stop).
             if (_stopCompleter == null && !_reconnecting) {
               _scheduleReconnect();
             }
             break;
          default:
             break;
        }
      }
    });

    try {
      await readyCompleter.future.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      AppLogger.e('UDP', 'Isolate spawn timed out — forcing cleanup');
      _cleanup();
      rethrow;
    }
  }

  void _cleanup() {
    _subscription?.cancel();
    _receivePort?.close();
    _isolate?.kill();
    _isolate = null;
    _sendPort = null;
    _receivePort = null;
  }

  // --- Isolate Logic ---
  static void _isolateEntryPoint(SendPort mainSendPort) async {
    final ReceivePort isolateReceivePort = ReceivePort();
    mainSendPort.send(isolateReceivePort.sendPort);

    RawDatagramSocket? socket;
    final addrCache = <String, InternetAddress>{};

    await for (final message in isolateReceivePort) {
      if (message is Map) {
        final cmd = message['cmd'] as TransportCommand;

        try {
          switch (cmd) {
            case TransportCommand.startHost:
              final port = message['port'] as int;
              socket?.close(); // close any previously open socket before rebinding
              socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
              socket.broadcastEnabled = true;
              mainSendPort.send({'event': TransportEvent.started});

              socket.listen(
                (event) {
                  if (event == RawSocketEvent.read) {
                    final datagram = socket?.receive();
                    if (datagram != null) {
                      mainSendPort.send({
                        'event': TransportEvent.packetReceived,
                        'bytes': datagram.data,
                        'address': datagram.address.address,
                        'port': datagram.port,
                        'rxMs': DateTime.now().millisecondsSinceEpoch,
                      });
                    }
                  }
                },
                onError: (e) => mainSendPort.send({
                  'event': TransportEvent.error,
                  'error': 'host socket: $e',
                }),
                cancelOnError: false,
              );
              break;

            case TransportCommand.startClient:
              final clientPort = (message['port'] as int?) ?? 4444;
              socket?.close(); // close any previously open socket before rebinding
              socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, clientPort);
              socket.broadcastEnabled = true;
              mainSendPort.send({'event': TransportEvent.started});

              socket.listen(
                (event) {
                  if (event == RawSocketEvent.read) {
                    final datagram = socket?.receive();
                    if (datagram != null) {
                      mainSendPort.send({
                        'event': TransportEvent.packetReceived,
                        'bytes': datagram.data,
                        'address': datagram.address.address,
                        'port': datagram.port,
                        'rxMs': DateTime.now().millisecondsSinceEpoch,
                      });
                    }
                  }
                },
                onError: (e) => mainSendPort.send({
                  'event': TransportEvent.error,
                  'error': 'client socket: $e',
                }),
                cancelOnError: false,
              );
              break;

            case TransportCommand.send:
              if (socket != null) {
                final bytes = message['bytes'] as List<int>;
                final addrStr = message['address'] as String;
                // Parsed once per peer, not once per packet. The set of
                // recipients is a handful of addresses repeated at 30 Hz.
                final address = addrCache.putIfAbsent(
                    addrStr, () => InternetAddress(addrStr));
                final port = message['port'] as int;
                // A failed send (no IPv4 route for the broadcast, peer gone) is
                // not a broken socket. Reporting it as an error tore the isolate
                // down and rebuilt it every 2 s for as long as hosting ran
                // offline, dropping inbound joins each time.
                try {
                  socket.send(bytes, address, port);
                } on SocketException catch (_) {}
              }
              break;

            case TransportCommand.stop:
              socket?.close();
              socket = null;
              mainSendPort.send({'event': TransportEvent.stopped});
              break;
          }
        } catch (e, stack) {
          mainSendPort.send({
            'event': TransportEvent.error,
            'error': e.toString(),
            'stack': stack.toString(),
          });
        }
      }
    }
  }
}

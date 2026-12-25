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
  Isolate? _retryFor; // whose socket failed and is waiting for a new try
  static const _reconnectDelay = Duration(seconds: 2);

  final StreamController<BinaryPacket> _packetController = StreamController.broadcast();
  Stream<BinaryPacket> get packets => _packetController.stream;

  bool get isRunning => _isolate != null && _stopping == null;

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

  Future<void>? _stopping;
  int _stopAsks = 0;

  /// A second stop joins the one under way. The show stops the socket when the
  /// app goes to the background and again when it returns, and iOS can suspend
  /// the app in between: the first stop then timed out and took down the socket
  /// that had just been opened.
  Future<void> stop() {
    _stopAsks++;
    if (_isolate == null && _spawning == null) return Future.value();
    return _stopping ??= _stop().whenComplete(() => _stopping = null);
  }

  Future<void> _stop() async {
    try {
      await _spawning; // a start still under way opens its socket first
    } catch (_) {}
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
    await stop();
    await _packetController.close();
  }

  /// Attempt to reconnect after a socket error.
  /// Waits [_reconnectDelay] then re-opens the socket on the same port/role.
  Future<void> _scheduleReconnect() async {
    final broken = _isolate;
    if (identical(_retryFor, broken) || _packetController.isClosed) return;
    _retryFor = broken;
    AppLogger.w('UDP', 'Socket error — reconnecting in ${_reconnectDelay.inSeconds}s (port=$_lastPort, host=$_isHost)');
    await Future<void>.delayed(_reconnectDelay);
    if (identical(_retryFor, broken)) _retryFor = null;
    if (_packetController.isClosed) return; // disposed while waiting
    // Stopped or opened anew while waiting: that socket is not the broken one.
    if (_stopping != null || !identical(_isolate, broken)) return;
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

  Future<void>? _spawning;

  /// Two starts at the same time (Home and a page opened by a link) share one
  /// isolate, and both wait until it takes commands.
  Future<void> _spawnResponseIsolate() async {
    final asked = _stopAsks;
    while (_stopping != null) {
      await _stopping;
    }
    if (asked != _stopAsks) return; // stopped again meanwhile
    if (_spawning == null && _isolate != null) return;
    return _spawning ??= _spawn().whenComplete(() => _spawning = null);
  }

  Future<void> _spawn() async {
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
             if (_stopCompleter == null) {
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

  /// How long an address that refused a packet is left alone.
  static const _muteMs = 3000;

  /// Dart closes a datagram socket after ANY failed send (`reportError` in the
  /// SDK's socket_patch.dart), and the failure arrives as a stream error, not as
  /// an exception. An iPhone signed with a free Apple ID may not broadcast, so
  /// the first beacon, tick or join it broadcast took the socket down, together
  /// with the unicast that works there, for the 2 s until the reconnect — over
  /// and over. So:
  ///  - broadcast leaves through a socket of its own;
  ///  - an address that refuses a packet is skipped for [_muteMs];
  ///  - the main socket is reopened at once.
  static void _isolateEntryPoint(SendPort mainSendPort) async {
    final ReceivePort isolateReceivePort = ReceivePort();
    mainSendPort.send(isolateReceivePort.sendPort);

    final clock = Stopwatch()..start();
    final addrCache = <String, InternetAddress>{};
    final mutedUntil = <String, int>{};
    RawDatagramSocket? socket; // [port]: everything arrives, unicast leaves
    RawDatagramSocket? broadcaster; // any port; answers to it arrive here too
    String? refused; // address of the last send that wrote nothing
    var port = 4444;
    var running = false;
    var opened = 0; // bumped by every open and stop

    void listen(RawDatagramSocket s, void Function(Object) onError) {
      s.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          final datagram = s.receive();
          if (datagram == null) return;
          mainSendPort.send({
            'event': TransportEvent.packetReceived,
            'bytes': datagram.data,
            'address': datagram.address.address,
            'port': datagram.port,
            'rxMs': DateTime.now().millisecondsSinceEpoch,
          });
        },
        onError: (Object e) {
          final address = refused;
          refused = null;
          if (address != null) {
            mutedUntil[address] = clock.elapsedMilliseconds + _muteMs;
          }
          onError(e);
        },
        cancelOnError: false,
      );
    }

    /// Bind [port]. The previous socket may still be closing, so try for a
    /// moment before giving up (the caller then falls back to the 2 s reconnect).
    Future<void> open() async {
      final mine = ++opened;
      socket?.close();
      socket = null;
      for (var waitMs = 10; ; waitMs *= 2) {
        try {
          final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
          if (mine != opened) return s.close();
          s.broadcastEnabled = true;
          socket = s;
          listen(s, (e) {
            if (mine != opened) return;
            open().catchError((Object _) {
              mainSendPort.send({
                'event': TransportEvent.error,
                'error': 'socket: $e',
              });
            });
          });
          return;
        } on SocketException {
          if (waitMs > 320) rethrow;
          await Future<void>.delayed(Duration(milliseconds: waitMs));
          if (mine != opened) return;
        }
      }
    }

    Future<RawDatagramSocket> openBroadcaster() async {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.broadcastEnabled = true;
      listen(s, (_) {
        if (identical(broadcaster, s)) broadcaster = null;
      });
      return s;
    }

    await for (final message in isolateReceivePort) {
      if (message is Map) {
        final cmd = message['cmd'] as TransportCommand;

        try {
          switch (cmd) {
            case TransportCommand.startHost:
            case TransportCommand.startClient:
              port = (message['port'] as int?) ?? 4444;
              running = true;
              // Both sockets belong to the network the phone is on now.
              broadcaster?.close();
              broadcaster = null;
              await open();
              mainSendPort.send({'event': TransportEvent.started});
              break;

            case TransportCommand.send:
              if (!running) break;
              final bytes = message['bytes'] as List<int>;
              final addrStr = message['address'] as String;
              final until = mutedUntil[addrStr];
              if (until != null) {
                if (clock.elapsedMilliseconds < until) break;
                mutedUntil.remove(addrStr);
              }
              // Parsed once per peer, not once per packet. The set of
              // recipients is a handful of addresses repeated at 30 Hz.
              final address = addrCache.putIfAbsent(
                  addrStr, () => InternetAddress(addrStr));
              // Directed broadcasts are /24 here (`ipv4SubnetBroadcast`).
              final RawDatagramSocket? out;
              if (!addrStr.endsWith('.255')) {
                out = socket;
              } else {
                try {
                  out = broadcaster ??= await openBroadcaster();
                } on SocketException {
                  // No reason to take the main socket down with it.
                  mutedUntil[addrStr] = clock.elapsedMilliseconds + _muteMs;
                  break;
                }
              }
              if (out == null) break; // being reopened
              final sent = out.send(bytes, address, message['port'] as int);
              refused = sent == 0 ? addrStr : null;
              break;

            case TransportCommand.stop:
              running = false;
              opened++;
              socket?.close();
              socket = null;
              broadcaster?.close();
              broadcaster = null;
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

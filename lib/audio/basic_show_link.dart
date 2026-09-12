import 'dart:convert';
import 'dart:typed_data';
import 'basic_show.dart';
import 'time_sync.dart';

/// Versioned show protocol, independent of transport and UI. One packet type
/// carries capability negotiation, monotonic clock probes and finite plans.
/// A host only enables v1 when every joined guest has acknowledged support.
class BasicShowLink {
  final BasicShow show = BasicShow();
  final TimeSync clock = TimeSync();
  bool enabled = false, host = false, _accepted = false;
  String room = '', session = '';
  int expectedPeers = 0;
  final Map<String, int> _peers = {};
  final Map<int, int> _pending = {};
  final List<double> _rtts = [];
  int _sentRevision = -1;
  int _lastProbe = -10000, _lastSend = -10000, _received = -1;
  int _highestHostMs = 0;
  int get peerCount => _peers.length;
  bool get active => enabled && show.enabled && (host
      ? _peers.length >= expectedPeers
      : _accepted && clock.ready);

  void configure(Map<String, dynamic> cfg) {
    enabled = (cfg['basic_group_enabled'] as num? ?? 0) >= 0.5;
    show.applyRemoteConfig(cfg);
    clock.applyRemoteConfig({'ts2_enabled': enabled ? 1 : 0});
    if (!enabled) _accepted = false;
  }

  void start(String roomId, {required bool isHost, required int nowMs}) {
    reset(); room = roomId; host = isHost;
    session = isHost ? '$roomId:$nowMs' : '';
  }

  int hostTime(int nowMs) {
    final estimate = host ? nowMs : clock.hostTime(nowMs).round();
    // Clock slew must not replay a completed visual transition.
    if (estimate > _highestHostMs) _highestHostMs = estimate;
    return _highestHostMs;
  }

  Uint8List _encode(Map<String, dynamic> data) => Uint8List.fromList(
      utf8.encode(jsonEncode({'v': 1, 'room': room, ...data})));

  /// At most 5 Hz control traffic, independent of audio delivery.
  Uint8List? poll(int nowMs) {
    if (room.isEmpty || !enabled) return null;
    _peers.removeWhere((_, seen) => nowMs - seen > 5000);
    _pending.removeWhere((_, sent) => nowMs - sent > 3000);
    if (!host) {
      if (nowMs - _lastProbe < (clock.ready ? 1000 : 200)) return null;
      _lastProbe = nowMs; _pending[nowMs] = nowMs;
      return _encode({'kind': 'hello', 't0': nowMs,
        'cap': enabled && show.enabled ? 1 : 0,
        'rtt': clock.ready ? clock.rttMs : 0});
    }
    if (nowMs - _lastSend < 200 && _sentRevision == show.revision) return null;
    _sentRevision = show.revision;
    _lastSend = nowMs;
    return _encode({'kind': 'plan', 'session': session, 'active': active,
      'sent': nowMs, 'rev': show.revision, 'until': show.validUntilMs,
      'cues': show.cues.map((c) => c.toJson()).toList()});
  }

  /// Caller must authenticate the peer against the joined room/source first.
  /// Returns a unicast reply, if any; malformed packets are inert.
  Uint8List? receive(Uint8List bytes, String peer, int nowMs) {
    if (bytes.length > 4096 || room.isEmpty) return null;
    try {
      final m = jsonDecode(utf8.decode(bytes));
      if (m is! Map || m['v'] != 1 || m['room'] != room) return null;
      if (host && m['kind'] == 'hello') {
        final t0 = m['t0'];
        if (t0 is! int || t0 < 0) return null;
        if (m['cap'] == 1) { _peers[peer] = nowMs; }
        else { _peers.remove(peer); }
        final rtt = m['rtt'];
        if (rtt is num && rtt.isFinite && rtt > 0 && rtt <= 2000) {
          _rtts.add(rtt.toDouble());
          if (_rtts.length > 60) _rtts.removeAt(0);
          final sorted = [..._rtts]..sort();
          show.leadMs = (sorted[((sorted.length - 1) * 0.95).round()] + 54)
              .round().clamp(80, 300);
        }
        return _encode({'kind': 'welcome', 'session': session,
          't0': t0, 't1': nowMs, 't2': nowMs, 'active': active});
      }
      if (host || !enabled || !show.enabled) return null;
      if (m['kind'] == 'welcome') {
        if (m['t0'] is! int || m['t1'] is! int || m['t2'] is! int ||
            m['session'] is! String || !_pending.containsKey(m['t0'])) {
          return null;
        }
        _pending.remove(m['t0']);
        if (session != m['session']) {
          session = m['session']; clock.reset(); show.reset();
          _received = -1; _highestHostMs = 0;
        }
        clock.addPongSample(clientTxMs: m['t0'], hostRxMs: m['t1'],
            hostTxMs: m['t2'], localRecvMs: nowMs);
        _accepted = m['active'] == true;
      } else if (m['kind'] == 'plan' && m['session'] == session && clock.ready) {
        if (m['sent'] is! int || m['sent'] <= _received ||
            m['rev'] is! int || m['rev'] < 0 || m['until'] is! int ||
            m['cues'] is! List || (m['cues'] as List).length > 12) {
          return null;
        }
        final nowHost = hostTime(nowMs);
        if ((m['sent'] - nowHost).abs() > 3000 ||
            m['until'] > m['sent'] + 2000) {
          return null;
        }
        final cues = <BasicCue>[];
        for (final raw in m['cues']) {
          final c = BasicCue.parse(raw);
          if (c == null) return null;
          cues.add(c);
        }
        if (show.install(revision: m['rev'], validUntilMs: m['until'], cues: cues)) {
          _received = m['sent']; _accepted = m['active'] == true;
        }
      }
    } on FormatException { return null; }
    return null;
  }

  void reset() {
    show.reset(); clock.reset(); _peers.clear(); _pending.clear(); _rtts.clear();
    _lastProbe = -10000; _lastSend = -10000; _received = -1;
    _highestHostMs = 0; _sentRevision = -1; _accepted = false; room = ''; session = '';
  }
}

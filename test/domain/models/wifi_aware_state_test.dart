import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/domain/models/wifi_aware_state.dart';

void main() {
  group('WifiAwareError', () {
    test('fromString maps correctly', () {
      expect(WifiAwareError.fromString('notSupported'), WifiAwareError.notSupported);
      expect(WifiAwareError.fromString('permissionDenied'), WifiAwareError.permissionDenied);
      expect(WifiAwareError.fromString('sessionFailed'), WifiAwareError.sessionFailed);
      expect(WifiAwareError.fromString('discoveryTimeout'), WifiAwareError.discoveryTimeout);
      expect(WifiAwareError.fromString('dataPathFailed'), WifiAwareError.dataPathFailed);
      expect(WifiAwareError.fromString('wifiOff'), WifiAwareError.wifiOff);
      expect(WifiAwareError.fromString(null), WifiAwareError.unknown);
    });
  });

  group('WifiAwarePeer', () {
    test('fromMap creates peer correctly', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final peer = WifiAwarePeer.fromMap({
        'id': 'peer-123',
        'serviceInfo': 'crowd-session',
        'discoveredAt': now,
      });

      expect(peer.id, 'peer-123');
      expect(peer.serviceInfo, 'crowd-session');
      expect(peer.discoveredAt.millisecondsSinceEpoch, now);
    });

    test('toMap roundtrips', () {
      final original = WifiAwarePeer(
        id: 'abc',
        serviceInfo: 'info',
        discoveredAt: DateTime(2025, 1, 1),
      );
      final map = original.toMap();
      final restored = WifiAwarePeer.fromMap(map);
      expect(restored.id, original.id);
      expect(restored.serviceInfo, original.serviceInfo);
    });
  });

  group('WifiAwareState', () {
    test('default is unsupported', () {
      const state = WifiAwareState();
      expect(state.isSupported, false);
      expect(state.isAvailable, false);
      expect(state.isAwarePairingSupported, false);
      expect(state.isEnabled, false);
      expect(state.isPublishing, false);
      expect(state.isSubscribing, false);
      expect(state.peers, isEmpty);
      expect(state.connectedPeer, null);
      expect(state.lastError, null);
    });

    test('fromMap parses isAwarePairingSupported correctly', () {
      final s1 = WifiAwareState.fromMap({'isAwarePairingSupported': true});
      expect(s1.isAwarePairingSupported, true);

      final s2 = WifiAwareState.fromMap({});
      expect(s2.isAwarePairingSupported, false);
    });

    test('fromMap parses state with peers', () {
      final state = WifiAwareState.fromMap({
        'isSupported': true,
        'isEnabled': true,
        'isPublishing': true,
        'isSubscribing': false,
        'peers': [
          {'id': 'p1', 'serviceInfo': 'info1', 'discoveredAt': 1700000000000},
          {'id': 'p2', 'discoveredAt': 1700000001000},
        ],
        'connectedPeer': null,
        'lastError': null,
      });

      expect(state.isSupported, true);
      expect(state.isEnabled, true);
      expect(state.isPublishing, true);
      expect(state.peers.length, 2);
      expect(state.peers[0].id, 'p1');
      expect(state.peers[1].id, 'p2');
    });

    test('fromMap handles iOS stub (not supported)', () {
      final state = WifiAwareState.fromMap({
        'isSupported': false,
        'isEnabled': false,
        'isPublishing': false,
        'isSubscribing': false,
        'peers': [],
        'connectedPeer': null,
        'lastError': 'notSupported',
      });

      expect(state.isSupported, false);
      expect(state.lastError, WifiAwareError.notSupported);
    });

    test('equality works', () {
      const a = WifiAwareState(isSupported: true, isEnabled: true);
      const b = WifiAwareState(isSupported: true, isEnabled: true);
      const c = WifiAwareState(isSupported: false);

      expect(a, b);
      expect(a, isNot(c));
    });

    test('copyWith creates modified copy', () {
      const original = WifiAwareState();
      final modified = original.copyWith(isSupported: true, isPublishing: true);

      expect(modified.isSupported, true);
      expect(modified.isPublishing, true);
      expect(modified.isEnabled, false); // unchanged
    });
  });
}

import 'package:crowd/platform/network_lock_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Native calls in order, as "method:args".
final List<String> _calls = [];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.crowd.lightshow/platform');

  setUp(() {
    NetworkLockService.debugReset();
    _calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          _calls.add('${call.method}:${call.arguments}');
          if (call.method == 'releaseMulticastLock') return true;
          final wifi = call.method == 'acquireMulticastLock'
              ? (call.arguments as Map)['wifiLocks'] == true
              : (call.arguments as Map)['enabled'] == true;
          return {'multicast': true, 'lowLatency': wifi, 'highPerf': wifi};
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('flag off: a show takes the multicast lock only', () async {
    NetworkLockService.acquire(show: true);
    await settle();
    expect(_calls, ['acquireMulticastLock:{wifiLocks: false}']);
    expect(NetworkLockService.heldLocks, 'mc');
  });

  test('flag on before the show: Wi-Fi locks with the first acquire', () async {
    await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': 1});
    NetworkLockService.acquire(show: true);
    await settle();
    expect(_calls, ['acquireMulticastLock:{wifiLocks: true}']);
    expect(NetworkLockService.heldLocks, 'mc+ll+hp');
  });

  test('discovery owner never gets the Wi-Fi locks, even with the flag on',
      () async {
    await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': 1});
    NetworkLockService.acquire(); // Home discovery
    await settle();
    expect(_calls, ['acquireMulticastLock:{wifiLocks: false}']);
  });

  test('show opened over discovery adds the Wi-Fi locks, closing it drops '
      'them and keeps multicast', () async {
    await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': 1});
    NetworkLockService.acquire(); // discovery
    NetworkLockService.acquire(show: true); // visualizer
    NetworkLockService.release(show: true);
    await settle();
    expect(_calls, [
      'acquireMulticastLock:{wifiLocks: false}',
      'setWifiLocks:{enabled: true}',
      'setWifiLocks:{enabled: false}',
    ]);
    NetworkLockService.release();
    await settle();
    expect(_calls.last, 'releaseMulticastLock:null');
    expect(NetworkLockService.heldLocks, '');
  });

  test('flag arriving mid-show switches the locks once, not per refresh',
      () async {
    NetworkLockService.acquire(show: true);
    await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': 1});
    await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': 1});
    await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': 0});
    await settle();
    expect(_calls, [
      'acquireMulticastLock:{wifiLocks: false}',
      'setWifiLocks:{enabled: true}',
      'setWifiLocks:{enabled: false}',
    ]);
  });

  test('malformed flag values are off', () async {
    for (final v in ['1', true, null, double.nan]) {
      NetworkLockService.debugReset();
      _calls.clear();
      await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': v});
      NetworkLockService.acquire(show: true);
      await settle();
      expect(_calls, ['acquireMulticastLock:{wifiLocks: false}'], reason: '$v');
    }
  });

  test('a late native answer after the last release is not recorded', () async {
    await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': 1});
    NetworkLockService.acquire(show: true);
    NetworkLockService.release(show: true); // before the answer lands
    await settle();
    expect(NetworkLockService.heldLocks, '');
  });

  test('extra releases are ignored', () async {
    NetworkLockService.release(show: true);
    NetworkLockService.release();
    await settle();
    expect(_calls, isEmpty);
  });
}

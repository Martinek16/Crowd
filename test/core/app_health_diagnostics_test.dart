import 'package:crowd/core/app_health_diagnostics.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:crowd/platform/network_lock_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    NetworkLockService.debugReset();
    AppHealthDiagnostics.instance.reset();
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('crowd/ble'), null);
    messenger.setMockMethodCallHandler(
      const MethodChannel('crowd/wifi_aware'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.crowd.lightshow/platform'),
      null,
    );
  });

  group('RadioCircuitBreaker', () {
    test('trips after 2 errors, blocks during cooldown, and recovers', () {
      final b = RadioCircuitBreaker();
      expect(b.allow('ble', 1000), isTrue);

      b.record('ble', nowMs: 1000, durationMs: 5, ok: false, error: 'BT_OFF');
      expect(b.allow('ble', 1000), isTrue, reason: '1 error below threshold');

      b.record('ble', nowMs: 2000, durationMs: 5, ok: false, error: 'BT_OFF');
      expect(b.allow('ble', 2000), isFalse, reason: '2nd error opens breaker');
      expect(b.isOpen('ble', 61999), isTrue);
      expect(b.allow('ble', 62000), isTrue, reason: 'closes after 60 s cooldown');

      final snap = b.probeSnapshot('ble', 62000);
      expect(snap['calls'], 2);
      expect(snap['errs'], 2);
      expect(snap['breaker_trips'], 1);
      expect(snap['open'], isFalse);
      expect(snap['last_err'], 'BT_OFF');
    });

    test('fast ok resets consecutive error streak', () {
      final b = RadioCircuitBreaker();
      b.record('nan', nowMs: 100, durationMs: 10, ok: false, error: 'err1');
      b.record('nan', nowMs: 200, durationMs: 10, ok: true);
      b.record('nan', nowMs: 300, durationMs: 10, ok: false, error: 'err2');
      expect(b.isOpen('nan', 300), isFalse);
    });

    test('trips after 2 slow stalls even when ok is true', () {
      final b = RadioCircuitBreaker();
      b.record('wifi_lock', nowMs: 100, durationMs: 420, ok: true);
      expect(b.isOpen('wifi_lock', 100), isFalse);
      b.record('wifi_lock', nowMs: 200, durationMs: 450, ok: true);
      expect(b.isOpen('wifi_lock', 200), isTrue);
      expect(b.anyDegraded, isTrue);
      final snap = b.probeSnapshot('wifi_lock', 200);
      expect(snap['stalls'], 2);
      expect(snap['max_ms'], 450);
    });

    test('trips immediately on timeout', () {
      final b = RadioCircuitBreaker();
      b.record('ble', nowMs: 500, durationMs: 2000, ok: false, timedOut: true);
      expect(b.isOpen('ble', 500), isTrue);
      expect(b.probeSnapshot('ble', 500)['timeouts'], 1);
    });

    test('kill switch enabled=false bypasses open breaker', () {
      final b = RadioCircuitBreaker();
      b.record('ble', nowMs: 100, durationMs: 2000, ok: false, timedOut: true);
      expect(b.allow('ble', 100), isFalse);

      b.applyRemoteConfig({'app_radio_breaker_enabled': 0.0});
      expect(b.enabled, isFalse);
      expect(b.allow('ble', 100), isTrue);
    });

    test('applyRemoteConfig clamps bounds and reset clears state', () {
      final b = RadioCircuitBreaker();
      b.applyRemoteConfig({
        'app_radio_breaker_enabled': 0.0,
        'app_radio_stall_ms': 999999,
        'app_radio_breaker_cooldown_ms': 10,
        'app_radio_trip_threshold': 99,
      });
      expect(b.enabled, isFalse);
      expect(b.stallThresholdMs, 5000);
      expect(b.cooldownMs, 5000);
      expect(b.tripThreshold, 10);

      b.record('nan', nowMs: 100, durationMs: 2000, ok: false, timedOut: true);
      expect(b.anyDegraded, isTrue);
      b.reset();
      expect(b.enabled, isTrue);
      expect(b.stallThresholdMs, 400);
      expect(b.cooldownMs, 60000);
      expect(b.tripThreshold, 2);
      expect(b.anyDegraded, isFalse);
      expect(b.allProbesSnapshot(100), isEmpty);
    });
  });

  group('AppHealthDiagnostics', () {
    test('captures cold start timings cleanly and ignores visualizer frames', () {
      var now = 1000;
      final diag = AppHealthDiagnostics(clockMs: () => now);
      diag.markAppStart();
      now += 350;
      diag.markBootstrapDone();
      now += 150;
      diag.markFirstFrame();

      expect(diag.bootstrapMs, 350);
      expect(diag.firstFrameMs, 150);
      expect(diag.coldStartMs, 500);

      diag.inVisualizer = true;
      for (var i = 0; i < 40; i++) {
        diag.recordUiFrameMs(90.0);
      }
      expect(diag.uiFrames, 0, reason: 'Visualizer frames excluded from Home UI stats');
      diag.inVisualizer = false;

      // 24 smooth (8 ms) + 6 janky (60 ms) = 30 frames (20% jank)
      for (var i = 0; i < 24; i++) {
        diag.recordUiFrameMs(8.0);
      }
      for (var i = 0; i < 6; i++) {
        diag.recordUiFrameMs(60.0);
      }
      expect(diag.uiFrames, 30);
      expect(diag.uiJankPct, 20.0);
      expect(diag.uiSevereJankFrames, 6);
      expect(diag.uiP95Ms, 60.0);
      expect(diag.uiDegraded, isTrue);
      expect(diag.shouldPauseHomeAnimation, isTrue);

      diag.applyRemoteConfig({'app_home_anim_jank_guard': 0.0});
      expect(diag.shouldPauseHomeAnimation, isFalse);

      expect(diag.fastDiscoveryEnabled, isTrue);
      diag.applyRemoteConfig({'net_fast_discovery_enabled': 0.0});
      expect(diag.fastDiscoveryEnabled, isFalse);
      diag.applyRemoteConfig({'net_fast_discovery_enabled': null});
      expect(diag.fastDiscoveryEnabled, isFalse, reason: 'null preserves existing setting');
      diag.applyRemoteConfig({'net_fast_discovery_enabled': 1.0});
      expect(diag.fastDiscoveryEnabled, isTrue);
      diag.applyRemoteConfig({'net_fast_discovery_enabled': 0.0});
      expect(diag.fastDiscoveryEnabled, isFalse);

      diag.radioBreaker.record('ble', nowMs: now, durationMs: 500, ok: false);
      diag.radioBreaker.record('ble', nowMs: now + 10, durationMs: 500, ok: false);
      final json = diag.toJson(now + 10);
      expect(json['cold_start_ms'], 500);
      expect(json['ui_degraded'], isTrue);
      expect(json['radio_degraded'], isTrue);
      expect((json['probes'] as Map)['ble']['breaker_trips'], 1);

      diag.reset();
      expect(diag.coldStartMs, isNull);
      expect(diag.uiFrames, 0);
      expect(diag.radioDegraded, isFalse);
      expect(diag.fastDiscoveryEnabled, isTrue);
      expect(diag.homeAnimJankGuardEnabled, isTrue);
    });

    test('fast expected BT_OFF and NAN wifiOff/false do not trip breaker', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var bleCalls = 0;
      messenger.setMockMethodCallHandler(const MethodChannel('crowd/ble'), (
        call,
      ) async {
        bleCalls++;
        throw PlatformException(code: 'BT_OFF', message: 'Bluetooth off');
      });
      var nanCalls = 0;
      messenger.setMockMethodCallHandler(
        const MethodChannel('crowd/wifi_aware'),
        (call) async {
          nanCalls++;
          return false;
        },
      );

      final ble = BleChannel();
      final nan = WifiAwareChannel();
      expect(await ble.startScanning(), isFalse);
      expect(await ble.startScanning(), isFalse);
      expect(await nan.start(), isFalse);
      expect(await nan.start(), isFalse);

      expect(bleCalls, 2);
      expect(nanCalls, 2);
      final diag = AppHealthDiagnostics.instance;
      expect(diag.radioDegraded, isFalse, reason: 'Normal BT_OFF / Wi-Fi off must never mark radio degraded');
      expect(diag.radioBreaker.isOpen('ble', diag.nowMs), isFalse);
      expect(diag.radioBreaker.isOpen('nan', diag.nowMs), isFalse);
    });

    test('unexpected BT_ERROR trips breaker and blocks redundant calls', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var bleCalls = 0;
      messenger.setMockMethodCallHandler(const MethodChannel('crowd/ble'), (
        call,
      ) async {
        bleCalls++;
        throw PlatformException(code: 'BT_ERROR', message: 'HAL crashed');
      });

      final ble = BleChannel();
      expect(await ble.startScanning(), isFalse);
      expect(await ble.startScanning(), isFalse);
      // 3rd call must be short-circuited by open breaker without calling channel.
      expect(await ble.startScanning(), isFalse);

      expect(bleCalls, 2);
      final diag = AppHealthDiagnostics.instance;
      expect(diag.radioDegraded, isTrue);
      expect(diag.radioBreaker.isOpen('ble', diag.nowMs), isTrue);
    });

    test('MissingPluginException (iOS stubs/unimplemented) does not trip breaker', () async {
      // Leave platform/wifi_aware/ble handlers unregistered so invokeMethod
      // throws MissingPluginException just like iOS unimplemented methods.
      await NetworkLockService.applyRemoteConfig({'net_wifi_locks_enabled': 1});
      NetworkLockService.acquire();
      NetworkLockService.acquire(show: true);
      await Future<void>.delayed(Duration.zero);

      final nan = WifiAwareChannel();
      expect(await nan.isAvailable(), isFalse);
      expect(await nan.isAvailable(), isFalse);
      expect(await nan.start(), isFalse);
      expect(await nan.start(), isFalse);

      final ble = BleChannel();
      expect(await ble.startScanning(), isFalse);
      expect(await ble.startScanning(), isFalse);

      final diag = AppHealthDiagnostics.instance;
      expect(diag.radioDegraded, isFalse);
      expect(diag.radioBreaker.isOpen('wifi_lock', diag.nowMs), isFalse);
      expect(diag.radioBreaker.isOpen('nan', diag.nowMs), isFalse);
      expect(diag.radioBreaker.isOpen('ble', diag.nowMs), isFalse);
      NetworkLockService.release(show: true);
      NetworkLockService.release();
    });

    test('negative clock skew clamps durations to zero', () {
      final diag = AppHealthDiagnostics(clockMs: () => 1000);
      diag.markAppStart(2000);
      diag.markBootstrapDone(1500);
      diag.markFirstFrame(1600);
      expect(diag.bootstrapMs, 0);
      expect(diag.coldStartMs, 0);
    });

    test('issue-90 networking dark-launch flags default OFF, clamp, and reset', () {
      final diag = AppHealthDiagnostics.instance;
      addTearDown(diag.reset);

      expect(diag.androidHotspotJoinEnabled, isFalse);
      expect(diag.qrHotspotEnabled, isFalse);

      diag.applyRemoteConfig({
        'net_android_hotspot_join_enabled': 1,
        'net_qr_hotspot_enabled': '0.5',
      });
      expect(diag.androidHotspotJoinEnabled, isTrue);
      expect(diag.qrHotspotEnabled, isTrue);

      diag.applyRemoteConfig({
        'net_android_hotspot_join_enabled': 0.49,
        'net_qr_hotspot_enabled': '0',
      });
      expect(diag.androidHotspotJoinEnabled, isFalse);
      expect(diag.qrHotspotEnabled, isFalse);

      // Non-numeric / non-finite values are ignored rather than crashing.
      diag.applyRemoteConfig({
        'net_android_hotspot_join_enabled': 'invalid',
        'net_qr_hotspot_enabled': double.nan,
      });
      expect(diag.androidHotspotJoinEnabled, isFalse);
      expect(diag.qrHotspotEnabled, isFalse);

      diag.applyRemoteConfig({
        'net_android_hotspot_join_enabled': 1,
        'net_qr_hotspot_enabled': 1,
      });
      diag.reset();
      expect(diag.androidHotspotJoinEnabled, isFalse);
      expect(diag.qrHotspotEnabled, isFalse);
    });

    test('issue-110 flags default OFF, parse like the others, and reset', () {
      final diag = AppHealthDiagnostics.instance;
      addTearDown(diag.reset);
      expect(diag.lanDirectEnabled, isFalse);
      expect(diag.connGuidanceEnabled, isFalse);
      diag.applyRemoteConfig({
        'net_lan_direct_enabled': 1,
        'app_conn_guidance_enabled': '1',
      });
      expect(diag.lanDirectEnabled, isTrue);
      expect(diag.connGuidanceEnabled, isTrue);
      // Garbage is ignored, not read as off.
      diag.applyRemoteConfig({
        'net_lan_direct_enabled': 'x',
        'app_conn_guidance_enabled': double.infinity,
      });
      expect(diag.lanDirectEnabled, isTrue);
      expect(diag.connGuidanceEnabled, isTrue);
      diag.applyRemoteConfig({
        'net_lan_direct_enabled': 0,
        'app_conn_guidance_enabled': 0.4,
      });
      expect(diag.lanDirectEnabled, isFalse);
      expect(diag.connGuidanceEnabled, isFalse);
      diag.applyRemoteConfig({
        'net_lan_direct_enabled': 1,
        'app_conn_guidance_enabled': 1,
      });
      diag.reset();
      expect(diag.lanDirectEnabled, isFalse);
      expect(diag.connGuidanceEnabled, isFalse);
    });
  });
}

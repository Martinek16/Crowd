import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/core/permissions_service.dart';
import 'package:crowd/features/settings/setup_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(PermissionsService.resetTestOverrides);

  group('PermissionsService SDK-accurate JIT mapping', () {
    test('API 34 (>= 33) requests NEARBY_WIFI_DEVICES + BLE, never location',
        () async {
      final perms = PermissionsService.requiredNanBlePermissionsForSdk(34);
      expect(perms, contains(Permission.nearbyWifiDevices));
      expect(perms, contains(Permission.bluetoothAdvertise));
      expect(perms, contains(Permission.bluetoothConnect));
      expect(perms, contains(Permission.bluetoothScan));
      expect(perms, isNot(contains(Permission.location)));
      expect(
        PermissionsService.nanDiscoveryPermissionForSdk(34),
        Permission.nearbyWifiDevices,
      );

      final checked = <Permission>[];
      List<Permission> requested = const [];
      PermissionsService.isIosOverride = () => false;
      PermissionsService.isAndroidOverride = () => true;
      PermissionsService.androidSdkIntProvider = () async => 34;
      PermissionsService.permissionStatusOverride = (p) async {
        checked.add(p);
        if (requested.contains(p)) return PermissionStatus.granted;
        return PermissionStatus.denied;
      };
      PermissionsService.requestPermissionsOverride = (list) async {
        requested = list;
        return {for (final p in list) p: PermissionStatus.granted};
      };

      final ok = await PermissionsService.ensureNanBle();
      expect(ok, isTrue);
      expect(requested, contains(Permission.nearbyWifiDevices));
      expect(requested, isNot(contains(Permission.location)));
      expect(checked, isNot(contains(Permission.location)));
      expect(await PermissionsService.hasNanBle, isTrue);
      expect(await PermissionsService.isNanBlePermanentlyDenied, isFalse);
    });

    test('API 32 (31-32) requests ACCESS_FINE_LOCATION + BLE, never nearbyWifiDevices',
        () async {
      final perms = PermissionsService.requiredNanBlePermissionsForSdk(32);
      expect(perms, contains(Permission.location));
      expect(perms, contains(Permission.bluetoothScan));
      expect(perms, isNot(contains(Permission.nearbyWifiDevices)));
      expect(
        PermissionsService.nanDiscoveryPermissionForSdk(32),
        Permission.location,
      );

      List<Permission> requested = const [];
      PermissionsService.isIosOverride = () => false;
      PermissionsService.isAndroidOverride = () => true;
      PermissionsService.androidSdkIntProvider = () async => 32;
      PermissionsService.permissionStatusOverride = (p) async =>
          requested.contains(p)
              ? PermissionStatus.granted
              : PermissionStatus.denied;
      PermissionsService.requestPermissionsOverride = (list) async {
        requested = list;
        return {for (final p in list) p: PermissionStatus.granted};
      };

      final ok = await PermissionsService.ensureNanBle();
      expect(ok, isTrue);
      expect(requested, contains(Permission.location));
      expect(requested, isNot(contains(Permission.nearbyWifiDevices)));
    });

    test('API 30 (<= 30) requests ACCESS_FINE_LOCATION only', () async {
      final perms = PermissionsService.requiredNanBlePermissionsForSdk(30);
      expect(perms, equals([Permission.location]));

      List<Permission> requested = const [];
      PermissionsService.isIosOverride = () => false;
      PermissionsService.isAndroidOverride = () => true;
      PermissionsService.androidSdkIntProvider = () async => 30;
      PermissionsService.permissionStatusOverride = (p) async =>
          requested.contains(p)
              ? PermissionStatus.granted
              : PermissionStatus.denied;
      PermissionsService.requestPermissionsOverride = (list) async {
        requested = list;
        return {for (final p in list) p: PermissionStatus.granted};
      };

      final ok = await PermissionsService.ensureNanBle();
      expect(ok, isTrue);
      expect(requested, equals([Permission.location]));
    });

    test('iOS bypasses Android NAN/BLE prompts cleanly', () async {
      var calls = 0;
      PermissionsService.isIosOverride = () => true;
      PermissionsService.permissionStatusOverride = (_) async {
        calls++;
        return PermissionStatus.denied;
      };

      expect(await PermissionsService.hasNanBle, isTrue);
      expect(await PermissionsService.ensureNanBle(), isTrue);
      expect(await PermissionsService.isNanBlePermanentlyDenied, isFalse);
      expect(calls, 0);
    });

    test('prefers live DeviceStatePlugin apiLevel over stale cached SharedPreferences',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_model': 'Pixel 6',
        'device_api_level': 32, // Stale pre-OS-upgrade cache
      });
      const channel = MethodChannel('crowd/device_state');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getDeviceState') {
          return <String, Object>{'apiLevel': 34};
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      List<Permission> requested = const [];
      PermissionsService.isIosOverride = () => false;
      PermissionsService.isAndroidOverride = () => true;
      PermissionsService.permissionStatusOverride = (p) async =>
          requested.contains(p)
              ? PermissionStatus.granted
              : PermissionStatus.denied;
      PermissionsService.requestPermissionsOverride = (list) async {
        requested = list;
        return {for (final p in list) p: PermissionStatus.granted};
      };

      final ok = await PermissionsService.ensureNanBle();
      expect(ok, isTrue);
      expect(requested, contains(Permission.nearbyWifiDevices));
      expect(requested, isNot(contains(Permission.location)));
    });
  });

  group('SetupScreen permission isolation', () {
    testWidgets('SetupScreen host start prompts mic and NAN/BLE once, never camera',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      var micCalls = 0;
      var camCalls = 0;
      var nanCalls = 0;
      PermissionsService.ensureMicOverride = (_) async {
        micCalls++;
        return false; // Stop before opening VisualizerScreen platform channels.
      };
      PermissionsService.ensureCameraOverride = () async {
        camCalls++;
        return true;
      };
      PermissionsService.ensureNanBleOverride = () async {
        nanCalls++;
        return true;
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            theme: ThemeData.light(useMaterial3: true).copyWith(
              extensions: const [CrowdTokens.light],
            ),
            home: const SetupScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Primary action button starts the show (Mic only, never Camera).
      final l10n = lookupAppLocalizations(const Locale('en'));
      final startFinder = find.text(l10n.actionStartShow).first;
      await tester.ensureVisible(startFinder);
      await tester.tap(startFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(micCalls, 1);
      expect(camCalls, 0);
      expect(nanCalls, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 350));
    });
  });
}

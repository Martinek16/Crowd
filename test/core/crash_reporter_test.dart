import 'dart:io';

import 'package:crowd/core/analytics.dart';
import 'package:crowd/core/crash_reporter.dart';
import 'package:crowd/core/supabase_outbox.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tmpDir = await Directory.systemTemp.createTemp('ms10_crash_');
    SupabaseOutbox.debugDirOverride = tmpDir;
    SupabaseOutbox.debugExternalDirOverride = tmpDir;
    SupabaseService.debugShowLogsDirOverride = tmpDir;
    SupabaseService.resetDeviceIdCacheForTest();
    SupabaseService.setTelemetryOptIn(false);
    CrashReporter.resetForTest();
    Analytics.debugResetHook = null;
    Analytics.debugOptOutHook = null;
  });

  tearDown(() async {
    CrashReporter.resetForTest();
    SupabaseOutbox.debugDirOverride = null;
    SupabaseOutbox.debugExternalDirOverride = null;
    SupabaseService.debugShowLogsDirOverride = null;
    SupabaseService.resetDeviceIdCacheForTest();
    SupabaseService.setTelemetryOptIn(false);
    Analytics.debugResetHook = null;
    Analytics.debugOptOutHook = null;
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  group('CrashReporter opt-in & lifecycle', () {
    test('does not initialize or capture when opted out or in debug builds',
        () async {
      var initCount = 0;
      var captureCount = 0;
      CrashReporter.debugDsnOverride = 'https://example@o0.ingest.de.sentry.io/1';
      CrashReporter.debugInitHook = (_) async => initCount++;
      CrashReporter.debugCaptureHook = (_, _, _) async => captureCount++;

      // Opted out even in release mode -> blocked.
      CrashReporter.debugIsReleaseOverride = true;
      await CrashReporter.init(optIn: false);
      await CrashReporter.captureException(StateError('boom'), StackTrace.empty);
      expect(CrashReporter.isInitialized, isFalse);
      expect(initCount, 0);
      expect(captureCount, 0);

      // Debug build even when opted in -> blocked.
      CrashReporter.debugIsReleaseOverride = false;
      await CrashReporter.init(optIn: true);
      expect(CrashReporter.isInitialized, isFalse);
      expect(initCount, 0);
    });

    test('opted-in release initializes, attaches tags, and closes on opt-out',
        () async {
      var initDsn = '';
      var closeCount = 0;
      final capturedTags = <Map<String, String>>[];
      CrashReporter.debugIsReleaseOverride = true;
      CrashReporter.debugDsnOverride = 'https://eu-key@o1.ingest.de.sentry.io/42';
      CrashReporter.debugInitHook = (dsn) async => initDsn = dsn;
      CrashReporter.debugCloseHook = () async => closeCount++;
      CrashReporter.debugCaptureHook = (_, _, tags) async {
        capturedTags.add(tags);
      };

      await CrashReporter.init(optIn: true);
      expect(CrashReporter.isInitialized, isTrue);
      expect(initDsn, 'https://eu-key@o1.ingest.de.sentry.io/42');

      CrashReporter.setRole('host');
      await CrashReporter.captureException(
        ArgumentError('bad input'),
        StackTrace.current,
        screen: 'setup',
        sessionId: 'sess-99',
      );
      expect(capturedTags, hasLength(1));
      expect(capturedTags.single['role'], 'host');
      expect(capturedTags.single['screen'], 'setup');
      expect(capturedTags.single['session_id'], 'sess-99');

      // Opting out immediately closes SDK and blocks further captures.
      await CrashReporter.setOptIn(false);
      expect(closeCount, 1);
      expect(CrashReporter.isInitialized, isFalse);

      await CrashReporter.captureException(StateError('after-opt-out'), null);
      expect(capturedTags, hasLength(1));
    });

    test('GDPR deleteAllDeviceData closes CrashReporter on RPC success',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'analytics_opt_in': true,
      });
      var closeCount = 0;
      CrashReporter.debugIsReleaseOverride = true;
      CrashReporter.debugDsnOverride = 'https://eu-key@o1.ingest.de.sentry.io/42';
      CrashReporter.debugInitHook = (_) async {};
      CrashReporter.debugCloseHook = () async => closeCount++;
      Analytics.debugResetHook = () async {};
      Analytics.debugOptOutHook = () async {};

      await CrashReporter.init(optIn: true);
      expect(CrashReporter.isInitialized, isTrue);

      final ok = await SupabaseService.deleteAllDeviceData(
        debugDeleteRpc: (_) async {},
      );
      expect(ok, isTrue);
      expect(closeCount, 1);
      expect(CrashReporter.isOptedIn, isFalse);
      expect(CrashReporter.isInitialized, isFalse);
    });

    test('configureOptions enforces privacy, ANR, beforeSend gate & deduplication',
        () async {
      final options = SentryFlutterOptions();
      options.addIntegration(OnErrorIntegration());
      CrashReporter.configureOptions(
        options,
        dsn: 'https://eu-key@o1.ingest.de.sentry.io/42',
      );

      expect(options.sendDefaultPii, isFalse);
      expect(options.anrEnabled, isTrue);
      expect(options.enableNativeCrashHandling, isTrue);
      expect(options.tracesSampleRate, 0.0);
      expect(
        options.integrations.whereType<OnErrorIntegration>(),
        isEmpty,
      );

      final event = SentryEvent();
      await CrashReporter.setOptIn(false);
      expect(options.beforeSend!(event, Hint()), isNull);
    });
  });

  group('Android release signing & ProGuard configuration', () {
    test('build.gradle.kts guards bundleRelease against missing key.properties',
        () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('buildingBundleRelease'));
      expect(gradle, contains('REQUIRE_RELEASE_SIGNING'));
      expect(gradle, contains('key.properties'));
      expect(gradle, contains('Refusing to build Play Store bundle'));
    });

    test('proguard-rules.pro keeps Crowd plugins, line numbers, and Sentry', () {
      final rules = File('android/app/proguard-rules.pro').readAsStringSync();
      expect(rules, contains('-keepattributes SourceFile,LineNumberTable'));
      expect(rules, contains('com.crowd.lightshow.AudioReactivePlugin'));
      expect(rules, contains('com.crowd.lightshow.WifiAwarePlugin'));
      expect(rules, contains('-keep class io.sentry.**'));
    });
  });
}

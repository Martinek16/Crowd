import 'dart:io';

import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/core/analytics.dart';
import 'package:crowd/core/supabase_outbox.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:crowd/features/home/widgets/home_pages.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _harness({
  required SharedPreferences prefs,
  required Locale locale,
  bool optIn = true,
}) {
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      analyticsOptInProvider.overrideWith((ref) => optIn),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData.light(
        useMaterial3: true,
      ).copyWith(extensions: const [CrowdTokens.dark]),
      home: const SettingsPage(),
    ),
  );
}

void main() {
  late Directory tmpOutbox;

  setUp(() async {
    tmpOutbox = await Directory.systemTemp.createTemp('ms09_widget_outbox_');
    SupabaseOutbox.debugDirOverride = tmpOutbox;
    SupabaseOutbox.debugExternalDirOverride = tmpOutbox;
    SupabaseService.debugShowLogsDirOverride = tmpOutbox;
    SupabaseService.debugDiagnosticsDirOverride = tmpOutbox;
    SupabaseService.resetDeviceIdCacheForTest();
  });

  tearDown(() async {
    SupabaseService.debugDeleteRpcOverride = null;
    SupabaseService.debugShowLogsDirOverride = null;
    SupabaseService.debugDiagnosticsDirOverride = null;
    SupabaseService.resetDeviceIdCacheForTest();
    SupabaseService.setTelemetryOptIn(false);
    SupabaseOutbox.debugDirOverride = null;
    SupabaseOutbox.debugExternalDirOverride = null;
    Analytics.debugResetHook = null;
    Analytics.debugOptOutHook = null;
    if (await tmpOutbox.exists()) await tmpOutbox.delete(recursive: true);
  });

  testWidgets(
    'Settings Delete my data triggers direct GDPR erasure sheet & resets state',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'analytics_opt_in': true,
        'device_id': '11111111-1111-4111-8111-111111111111',
      });
      final prefs = await SharedPreferences.getInstance();
      SupabaseService.setTelemetryOptIn(true);
      Analytics.setOptIn(true);
      String? deletedDeviceId;
      var posthogResets = 0;
      SupabaseService.debugDeleteRpcOverride = (id) async {
        deletedDeviceId = id;
      };
      Analytics.debugResetHook = () async => posthogResets++;
      Analytics.debugOptOutHook = () async {};

      await tester.pumpWidget(
        _harness(prefs: prefs, locale: const Locale('en')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Delete my data'));
      await tester.tap(find.text('Delete my data'));
      await tester.pumpAndSettle();

      // Direct GDPR confirmation sheet (never feedback form redirect).
      expect(find.text('Delete permanently'), findsOneWidget);
      expect(find.text('Feedback'), findsNothing);

      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();

      expect(deletedDeviceId, '11111111-1111-4111-8111-111111111111');
      expect(posthogResets, 1);
      expect(SupabaseService.telemetryOptIn, isFalse);
      expect(prefs.getString('device_id'), isNull);
      expect(find.text('Your data has been deleted.'), findsOneWidget);
    },
  );

  testWidgets(
    'Settings GDPR deletion shows honest failure snackbar on RPC error (sl)',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'analytics_opt_in': true,
        'device_id': '22222222-2222-4222-8222-222222222222',
      });
      final prefs = await SharedPreferences.getInstance();
      SupabaseService.setTelemetryOptIn(true);
      SupabaseService.debugDeleteRpcOverride = (_) async {
        throw const SocketException('offline');
      };

      await tester.pumpWidget(
        _harness(prefs: prefs, locale: const Locale('sl')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Izbriši moje podatke'));
      await tester.tap(find.text('Izbriši moje podatke'));
      await tester.pumpAndSettle();

      expect(find.text('Trajno izbriši'), findsOneWidget);
      await tester.tap(find.text('Trajno izbriši'));
      await tester.pumpAndSettle();

      expect(SupabaseService.telemetryOptIn, isTrue);
      expect(
        prefs.getString('device_id'),
        '22222222-2222-4222-8222-222222222222',
      );
      expect(
        find.text(
          'Brisanje trenutno ni uspelo. Preveri povezavo in poskusi znova.',
        ),
        findsOneWidget,
      );
    },
  );
}

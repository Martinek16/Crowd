import 'dart:io';

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/core/permissions_service.dart';
import 'package:crowd/features/startup/startup_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('first-launch OnboardingSheet file is removed (issue-96)', () {
    expect(
      File('lib/features/startup/onboarding_sheet.dart').existsSync(),
      isFalse,
    );
  });

  test('StartupCoordinator.readCachedConfig returns empty map on fresh prefs', () async {
    SharedPreferences.setMockInitialValues({});
    final cached = await StartupCoordinator.readCachedConfig();
    expect(cached, isEmpty);
  });

  testWidgets('CrowdApp resolves OS preferred locale list and falls back to en', (
    tester,
  ) async {
    PermissionsService.hasNanBleOverride = () async => false;
    addTearDown(() => PermissionsService.hasNanBleOverride = null);
    SharedPreferences.setMockInitialValues({
      'onboarding_done': true,
      'demo_prompt_done': true,
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const CrowdApp(),
      ),
    );
    await tester.pump();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    final resolve = app.localeListResolutionCallback!;

    // Secondary OS locale match (e.g. Bosnian phone with Croatian fallback) -> 'hr'
    expect(
      resolve(
        const [Locale('bs'), Locale('hr'), Locale('en')],
        AppLocalizations.supportedLocales,
      )?.languageCode,
      'hr',
    );
    // Primary Slovenian locale -> 'sl'
    expect(
      resolve(
        const [Locale('sl', 'SI'), Locale('en')],
        AppLocalizations.supportedLocales,
      )?.languageCode,
      'sl',
    );
    // Unsupported languages fall back to 'en'
    expect(
      resolve(
        const [Locale('ja'), Locale('ko')],
        AppLocalizations.supportedLocales,
      )?.languageCode,
      'en',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 500));
  });
}

// Comfort mode plays Flash as Basic. Where Flash is picked, the page says so —
// without it a tester took the calmed show for a broken Flash (2026-12-22).
import 'dart:convert';

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/app_state.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/settings/setup_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final careful in [true, false]) {
    testWidgets('Flash chosen, comfort mode $careful', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        carefulModeKey: careful,
        AppStateNotifier.showSettingsKey: jsonEncode({
          'style': EffectStyle.flash.index,
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildCrowdTheme(CrowdTokens.dark),
            home: const SetupScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('Comfort mode is on, so Flash plays as Basic.'),
        careful ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 10));
    });
  }
}

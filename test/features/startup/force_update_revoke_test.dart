import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/core/permissions_service.dart';
import 'package:crowd/features/startup/startup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A force update switched on by mistake and then switched off in the database
/// must unlock phones that already cached it.
void main() {
  const title = 'Update required';

  Future<void> launch(WidgetTester tester) async {
    PermissionsService.hasNanBleOverride = () async => false;
    addTearDown(() => PermissionsService.hasNanBleOverride = null);
    addTearDown(() => StartupCoordinator.fetchOverride = null);
    SharedPreferences.setMockInitialValues({
      'onboarding_done': true,
      'demo_prompt_done': true,
      StartupCoordinator.configCacheKey: jsonEncode({'force_update': true}),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const CrowdApp(),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void resume(WidgetTester tester) {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  testWidgets('revoked on the server: the blocked phone unlocks', (
    tester,
  ) async {
    StartupCoordinator.fetchOverride = () async => {'force_update': false};
    await launch(tester);
    await settle(tester);
    expect(find.text(title), findsNothing);
  });

  testWidgets('row deleted (empty answer): the blocked phone unlocks', (
    tester,
  ) async {
    StartupCoordinator.fetchOverride = () async => <String, dynamic>{};
    await launch(tester);
    await settle(tester);
    expect(find.text(title), findsNothing);
  });

  testWidgets('fetch fails (offline): the phone stays blocked', (tester) async {
    StartupCoordinator.fetchOverride = () async => null;
    await launch(tester);
    await settle(tester);
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('revoked while blocked: unlocks on return to the app', (
    tester,
  ) async {
    var forced = true;
    StartupCoordinator.fetchOverride = () async => {'force_update': forced};
    await launch(tester);
    await settle(tester);
    expect(find.text(title), findsOneWidget);

    forced = false;
    resume(tester);
    await settle(tester);
    expect(find.text(title), findsNothing);
  });

  testWidgets('a screen pushed over the gate is not the one removed', (
    tester,
  ) async {
    var forced = true;
    StartupCoordinator.fetchOverride = () async => {'force_update': forced};
    await launch(tester);
    await settle(tester);

    unawaited(
      Navigator.of(
        tester.element(find.text(title)),
      ).push(MaterialPageRoute<void>(builder: (_) => const Text('deep link'))),
    );
    await settle(tester);
    forced = false;
    resume(tester);
    await settle(tester);

    expect(find.text('deep link'), findsOneWidget);
    expect(find.text(title, skipOffstage: false), findsNothing);
  });

  testWidgets('popping to the first route does not get past the gate', (
    tester,
  ) async {
    StartupCoordinator.fetchOverride = () async => {'force_update': true};
    await launch(tester);
    await settle(tester);

    Navigator.of(tester.element(find.text(title))).popUntil((r) => r.isFirst);
    await settle(tester);
    expect(find.text(title), findsOneWidget);
  });
}

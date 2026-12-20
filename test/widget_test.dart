import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final sharedPrefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sharedPrefs),
      ],
    );
  });

  tearDown(() {
    container.dispose();
  });

  group('App startup tests', () {
    testWidgets('App launches without crashing', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      // Use phone-sized viewport to avoid layout overflow in test
      await tester.binding.setSurfaceSize(const Size(500, 900));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: const CrowdApp(),
        ),
      );

      // First frame — app renders (startup or home screen)
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Let timers and animations settle
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  });

  group('AppState Tests', () {
    test('Default settings are correct', () {
      final state = container.read(appStateProvider);
      final settings = state.settings;
      // Teal + orange since 2026-09-28; mono is a deliberate pick, never the
      // palette a new install starts on.
      expect(settings.palette, ColorPalette.nature);
      expect(settings.style, EffectStyle.basic);
      expect(settings.qualityLevel, 1);
    });

    test('Settings can be updated', () {
      final notifier = container.read(appStateProvider.notifier);

      notifier.setPalette(ColorPalette.energy);
      expect(container.read(appStateProvider).settings.palette, ColorPalette.energy);

      notifier.setStyle(EffectStyle.flow);
      expect(container.read(appStateProvider).settings.style, EffectStyle.flow);
    });
  });

  group('Models Tests', () {
    test('VisualizerSettings serialization', () {
      final original = VisualizerSettings(
        palette: ColorPalette.energy,
        style: EffectStyle.pulse,
        qualityLevel: 2,
      );

      final json = original.toJson();
      final restored = VisualizerSettings.fromJson(json);

      expect(restored.palette, original.palette);
      expect(restored.style, original.style);
      expect(restored.qualityLevel, original.qualityLevel);
    });

    test('VisualizerSettings equality', () {
      final a = VisualizerSettings(
        palette: ColorPalette.prestige,
        style: EffectStyle.basic,
      );
      final b = VisualizerSettings(
        palette: ColorPalette.prestige,
        style: EffectStyle.basic,
      );
      final c = VisualizerSettings(
        palette: ColorPalette.energy,
        style: EffectStyle.basic,
      );

      expect(a, equals(b));
      expect(a, isNot(equals(c)));
    });

    test('resolveColors returns palette colors', () {
      final settings = VisualizerSettings(
        palette: ColorPalette.prestige,
        style: EffectStyle.basic,
      );
      final colors = resolveColors(settings);
      expect(colors.length, 2);
      // Festival Pulse (prestige slot, issue-142): Solar Yellow + Ultraviolet.
      expect(colors[0], const Color(0xFFF8E41E));
      expect(colors[1], const Color(0xFF7832FF));
    });

    test('resolveColors returns custom colors when palette is custom', () {
      const c1 = Color(0xFFFF0000);
      const c2 = Color(0xFF00FF00);
      final settings = VisualizerSettings(
        palette: ColorPalette.custom,
        style: EffectStyle.basic,
        customColor1: c1,
        customColor2: c2,
      );
      final colors = resolveColors(settings);
      expect(colors[0], c1);
      expect(colors[1], c2);
    });
  });
}

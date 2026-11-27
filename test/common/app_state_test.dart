import 'dart:convert';
import 'dart:ui';

import 'package:crowd/common/app_state.dart';
import 'package:crowd/common/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> _prefs([Map<String, Object> values = const {}]) {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

Future<AppStateNotifier> _withStored(Object raw) async =>
    AppStateNotifier(await _prefs({AppStateNotifier.showSettingsKey: raw}));

void main() {
  final defaults = AppStateNotifier.defaultSettings;

  test('a new install opens on the defaults', () async {
    expect(AppStateNotifier(await _prefs()).state.settings, defaults);
    expect(AppStateNotifier().state.settings, defaults);
  });

  test('palette, effect and custom colours survive a restart (no white c3 leak)', () async {
    final prefs = await _prefs();
    AppStateNotifier(prefs)
      ..setStyle(EffectStyle.flow)
      ..setCustomColors(
        const Color(0xFF112233),
        const Color(0xFF445566),
      );
    var s = AppStateNotifier(prefs).state.settings;
    expect(s.palette, ColorPalette.custom);
    expect(s.style, EffectStyle.flow);
    expect(s.customColor1, const Color(0xFF112233));
    expect(s.customColor2, const Color(0xFF445566));
    expect(s.customColor3, isNull);
    expect(resolveColors(s), [
      const Color(0xFF112233),
      const Color(0xFF445566),
    ]);

    // Phantom 0xFFFFFFFF third color is normalized to null.
    AppStateNotifier(prefs).setCustomColors(
      const Color(0xFF112233),
      const Color(0xFF445566),
      color3: const Color(0xFFFFFFFF),
    );
    expect(AppStateNotifier(prefs).state.settings.customColor3, isNull);

    // Leaving Custom for a preset keeps the custom colours for later.
    AppStateNotifier(prefs).setPalette(ColorPalette.lagoon);
    s = AppStateNotifier(prefs).state.settings;
    expect(s.palette, ColorPalette.lagoon);
    expect(s.style, EffectStyle.flow);
    expect(s.customColor1, const Color(0xFF112233));
  });

  test('legacy stored 0xFFFFFFFF customColor3 migrates to null', () async {
    final n = await _withStored(
      jsonEncode({
        'palette': 'custom',
        'style': 0,
        'customColor1': 0xFF0F95B0,
        'customColor2': 0xFFF26838,
        'customColor3': 0xFFFFFFFF,
      }),
    );
    expect(n.state.settings.customColor3, isNull);
    expect(resolveColors(n.state.settings), [
      const Color(0xFF0F95B0),
      const Color(0xFFF26838),
    ]);
  });

  test('group mode is not stored', () async {
    final prefs = await _prefs();
    AppStateNotifier(prefs)
      ..setGroupEnabled(true)
      ..setPalette(ColorPalette.coral);
    final state = AppStateNotifier(prefs).state;
    expect(state.groupEnabled, isFalse);
    expect(state.settings.palette, ColorPalette.coral);
  });

  test('a guest session never reaches the stored pick', () async {
    final prefs = await _prefs();
    final n = AppStateNotifier(prefs)
      ..setStyle(EffectStyle.pulse)
      ..setCustomColors(
        const Color(0xFF112233),
        const Color(0xFF445566),
        color3: const Color(0xFF778899),
      )
      ..setPalette(ColorPalette.lagoon);

    // The host's settingsSync, including the white fallback for a missing
    // custom colour, and a guest swipe.
    n
      ..setCustomColors(
        const Color(0xFFFFFFFF),
        const Color(0xFFFFFFFF),
        persist: false,
      )
      ..setPalette(ColorPalette.monochrome, persist: false)
      ..setStyle(EffectStyle.flow, persist: false);
    expect(n.state.settings.palette, ColorPalette.monochrome);

    var stored = AppStateNotifier(prefs).state.settings;
    expect(stored.palette, ColorPalette.lagoon);
    expect(stored.style, EffectStyle.pulse);
    expect(stored.customColor1, const Color(0xFF112233));

    // After the guest session the host's palette is still in memory; the
    // user's own effect pick stores the effect and nothing of the host's.
    n.setStyle(EffectStyle.basic);
    stored = AppStateNotifier(prefs).state.settings;
    expect(stored.palette, ColorPalette.lagoon);
    expect(stored.style, EffectStyle.basic);
    expect(stored.customColor2, const Color(0xFF445566));
  });

  test('a retired palette loads as Fire & Ice', () async {
    for (final retired in retiredPalettes) {
      final n = await _withStored(
        jsonEncode({'palette': retired.name, 'style': 1}),
      );
      expect(n.state.settings.palette, ColorPalette.nature, reason: '$retired');
      expect(n.state.settings.style, EffectStyle.pulse);
    }
  });

  test('Custom without both colours loads as Fire & Ice', () async {
    final n = await _withStored(
      jsonEncode({'palette': 'custom', 'style': 0, 'customColor1': 0xFF00FF00}),
    );
    expect(n.state.settings.palette, ColorPalette.nature);
  });

  test('an unknown palette name loads as the default palette', () async {
    final n = await _withStored(
      jsonEncode({'palette': 'fromTheFuture', 'style': 2}),
    );
    expect(n.state.settings.palette, ColorPalette.nature);
    expect(n.state.settings.style, EffectStyle.flow);
  });

  test('anything that does not parse falls back to the defaults', () async {
    for (final raw in [
      'nope{',
      '[]',
      '"text"',
      jsonEncode({'palette': 'lagoon', 'style': 99}),
      jsonEncode({'palette': 'lagoon', 'style': 'flow'}),
      jsonEncode({'palette': 'custom', 'customColor1': 'red'}),
    ]) {
      expect((await _withStored(raw)).state.settings, defaults, reason: raw);
    }
  });

  test('a value of the wrong type under the key falls back too', () async {
    // getString throws on a non-string value; the loader must not.
    expect((await _withStored(42)).state.settings, defaults);
  });
}

import 'package:crowd/common/models.dart';
import 'package:crowd/features/group_mode/org_dash_preset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  OrgPreset load(Object? palette) => OrgPreset.fromJson({
        'id': 'p1',
        'name': 'Main set',
        'palette': palette,
        'effect': 0,
      });

  test('a stored preset on a retired palette opens on Fire & Ice', () {
    expect(load('energy').palette, ColorPalette.nature);
    expect(load('sunset').palette, ColorPalette.nature);
  });

  test('an unknown or missing palette falls back to Fire & Ice', () {
    expect(load('watermelon').palette, ColorPalette.nature);
    expect(load(null).palette, ColorPalette.nature);
  });

  test('a current palette round-trips unchanged', () {
    for (final p in ColorPalette.values) {
      if (retiredPalettes.contains(p)) continue;
      expect(load(p.name).palette, p);
    }
  });
}

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/app/di.dart';

Future<ProviderContainer> _container(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(sp)],
  );
}

void main() {
  test('no stored language follows the phone', () async {
    final c = await _container({});
    addTearDown(c.dispose);
    expect(c.read(appLocaleProvider), isNull);
  });

  test('a stored language survives a restart', () async {
    final c = await _container({appLocaleKey: 'sl'});
    addTearDown(c.dispose);
    expect(c.read(appLocaleProvider), const Locale('sl'));
  });
}

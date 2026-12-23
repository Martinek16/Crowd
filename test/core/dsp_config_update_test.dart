// issue-178: settings saved by another build do not decide how this one starts.
import 'dart:convert';

import 'package:crowd/core/app_info.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Map<String, dynamic>?> saved(Map<String, Object> prefs) {
    SharedPreferences.setMockInitialValues(prefs);
    return SupabaseService.savedDspConfig();
  }

  final old = jsonEncode({'smc_enabled': 0, 'cfg_source_v2_only': 1});

  test('a fresh install starts on the bundled settings', () async {
    expect((await saved({}))!['smc_enabled'], 1);
  });

  test('after an update the copy of the older build is not used', () async {
    // 188 did not write its build number.
    expect((await saved({'dsp_config_lkg_v1': old}))!['smc_enabled'], 1);
    expect(
      (await saved({
        'dsp_config_lkg_v1': old,
        'dsp_config_lkg_build_v1': 'other',
      }))!['smc_enabled'],
      1,
    );
    expect(await saved({'dsp_config_rollback_empty_v1': true}), isNotNull);
  });

  test('the copy and the way back of this build still hold', () async {
    final own = {'dsp_config_lkg_build_v1': AppInfo.buildNumber};
    expect(
      (await saved({'dsp_config_lkg_v1': old, ...own}))!['smc_enabled'],
      0,
    );
    expect(await saved({'dsp_config_rollback_empty_v1': true, ...own}), isNull);
  });
}

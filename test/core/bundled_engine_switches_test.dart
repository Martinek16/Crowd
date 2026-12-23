// A fresh install without internet runs assets/dsp_config_default.json. It once
// lacked the live engine switches, so such a phone ran the old behaviour
// (2026-12-23). The values are those of dsp_config row 50; change both together.
// `tools/cfg_write.sh check` compares the file with the live row itself.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _row50 = {
  'sst_enabled': 1,
  'sst_flow_enabled': 1,
  'sst_quiet_enabled': 1,
  'sst_steady_level_enabled': 1,
  'tempo_sure_enabled': 1,
  'fe_steady_pace': 1,
  'btl_half_fix': 1,
  'btl_bridge': 0,
  'pe_cr_stride_2': 0,
  'bdd_enabled': 1,
};

void main() {
  test('the bundled config carries the live engine switches', () {
    final bundled = jsonDecode(
      File('assets/dsp_config_default.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final MapEntry(:key, :value) in _row50.entries) {
      expect(bundled[key], value, reason: key);
    }
  });
}

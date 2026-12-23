// A fresh install without internet runs assets/dsp_config_default.json, so it
// must be the combination that was checked: the whole of dsp_config row 53
// (test/fixtures/dsp_config_row53.json), minus the exceptions below. When the
// live row changes, update the fixture and the asset together.
// `tools/cfg_write.sh check` compares the asset with the live row itself.
import 'dart:convert';
import 'dart:io';

import 'package:crowd/core/dsp_config_v2.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deliberately not bundled.
const _exceptions = {
  // Logging and diagnostics only.
  'showlog_enabled',
  'efx_tel_enabled',
  'tel_delta_enabled',
  'tel_offload_enabled',
  // A/B test.
  'alt_b',
  'alt_per_session',
  'alt_period_min',
};

Map<String, dynamic> _read(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('the bundled config is row 53 minus the listed exceptions', () {
    final bundled = _read('assets/dsp_config_default.json');
    // The row carries the beat model's keys under their old names.
    final row = DspConfigV2.canonicalKeys(
      _read('test/fixtures/dsp_config_row53.json'),
    )..removeWhere((key, _) => _exceptions.contains(key));
    expect(bundled.keys.toSet(), row.keys.toSet());
    for (final MapEntry(:key, :value) in row.entries) {
      expect(bundled[key], value, reason: key);
    }
  });
}

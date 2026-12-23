// A fresh install without internet runs assets/dsp_config_default.json, so it
// must be the combination that was checked: the whole of the dsp_config row for
// build 191 (test/fixtures/dsp_config_build191.json), minus the exceptions
// below. When the live row changes, update the fixture and the asset together.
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

const _rowFixture = 'test/fixtures/dsp_config_build190.json';
const _bundledRow = 'test/fixtures/dsp_config_build191.json';

void main() {
  // issue-178: older builds have other code behind `smc_enabled`/`ube_enabled`.
  test('the engine row reaches build 190 and no build before it', () {
    final rows = [
      {
        'id': 54,
        'active': true,
        'schema_version': 1,
        'rollout_pct': 100,
        'min_app_version': '1.0.0.190',
        'params': _read(_rowFixture),
      },
      {
        'id': 53,
        'active': true,
        'schema_version': 1,
        'rollout_pct': 100,
        'min_app_version': '1.0.0',
        'params': _read('test/fixtures/dsp_config_row53.json'),
      },
    ];
    Map<String, dynamic> pick(String version) => DspConfigV2.canonicalKeys(
          DspConfigV2.selectParams(
            rows: rows,
            appVersion: version,
            deviceId: 'd',
          )!,
        );
    for (final key in const [
      'smc_enabled',
      'ube_enabled',
      'sst_enabled',
      'native_bml_enabled',
      'native_bml_preload',
      'bml_tempo_src',
      'bml_phase_src',
      'bml_half_fix',
    ]) {
      expect(pick('1.0.0+190')[key], 1, reason: key);
    }
    expect(pick('1.0.0+191')['smc_enabled'], 1);
    // Off until the gate stops holding over music (audit 190, row 57).
    expect(pick('1.0.0+190')['scg_enabled'], 0);
    // Builds up to 189 pass their version without the build.
    for (final old in const ['1.0.0', '1.0.0+189']) {
      expect(pick(old)['smc_enabled'], 0, reason: old);
      expect(pick(old)['ube_enabled'], 0, reason: old);
      expect(pick(old)['scg_enabled'], isNull, reason: old);
    }
    // A later write from an older checkout appends a general row: 190 stays.
    final general = {...rows.last, 'id': 55};
    rows.add(general);
    expect(pick('1.0.0+190')['smc_enabled'], 1);
    rows.remove(general);
    // The way back: row 54 off, and 190 runs on row 53, the old engine.
    rows.first['active'] = false;
    expect(pick('1.0.0+190')['smc_enabled'], 0);
    expect(pick('1.0.0+190')['native_bml_enabled'], 1);
  });

  test('the bundled config is the live row minus the listed exceptions', () {
    final bundled = _read('assets/dsp_config_default.json');
    final row = _read(_bundledRow)
      ..removeWhere((key, _) => _exceptions.contains(key));
    expect(bundled.keys.toSet(), row.keys.toSet());
    for (final MapEntry(:key, :value) in row.entries) {
      expect(bundled[key], value, reason: key);
    }
  });
}

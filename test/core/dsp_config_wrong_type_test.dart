import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/core/alt_split.dart';
import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/features/visualizer/visual_safety_seam.dart';
import 'package:flutter_test/flutter_test.dart';

/// A value typed as text in `dsp_config` must not abort the config fan-out.
void main() {
  Map<String, dynamic> served(Map<String, dynamic> params) =>
      DspConfigV2.selectParams(
        rows: [
          {'id': 1, 'active': true, 'schema_version': 1, 'params': params},
        ],
        appVersion: '1.0.0',
        deviceId: 'test',
      )!;

  test('text where a number is expected does not throw in any consumer', () {
    final cfg = served({
      'fe_min_toggle_gap_ms': 'abc',
      'fl_max_per_s': 'abc',
      'alt_period_min': 'abc',
      'bc_bpm_max': 'abc',
    });
    expect(() => VisualSafetySeam().applyRemoteConfig(cfg), returnsNormally);
    expect(() => AltSplit.apply(cfg, 0), returnsNormally);
    expect(() => AudioAnalyzer().applyRemoteConfig(cfg), returnsNormally);
  });

  test('numbers in text are kept, junk is dropped, lists and alt_b pass', () {
    final out = DspConfigV2.sanitizeParams({
      'a': '0.5',
      'b': true,
      'c': 'abc',
      'd': null,
      'e': 'NaN',
      'f': [1],
      'g': 7,
      'alt_b': {'g': 'x'},
      'sync_click_devices': ['id'],
    });
    expect(out, {
      'a': 0.5,
      'b': 1,
      'd': null,
      'g': 7,
      'alt_b': {'g': 'x'},
      'sync_click_devices': ['id'],
    });
  });

  test('a cached or bundled map is cleaned the same way', () {
    expect(DspConfigV2.parseParamsJson('{"a":"abc","b":2}'), {'b': 2});
  });
}

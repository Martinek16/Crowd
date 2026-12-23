// The beat model was renamed to BeatML (issue-174). The live row and cached rows
// keep the old key names for older builds, so they must still reach the model.
import 'dart:convert';
import 'dart:io';

import 'package:crowd/audio/beat_ml_tracker.dart';
import 'package:crowd/core/alt_split.dart';
import 'package:crowd/core/dsp_config_v2.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(DspParams.resetAll);

  test('a live row with the old names switches the model on', () {
    final row = jsonDecode(
      File('test/fixtures/dsp_config_row53.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(row, contains('btl_tempo_src'));
    final cfg = DspConfigV2.canonicalKeys(row);

    expect(cfg.length, row.length);
    expect(cfg.keys.where((k) => k.contains('btl_')), isEmpty);
    expect((BeatMlTracker()..applyRemoteConfig(cfg)).tempoSrc, isTrue);
    DspParams.applyMap(cfg);
    expect(DspParams.nativeConfigMap()['native_bml_enabled'], 1);
  });

  test('the new name wins when a row carries both', () {
    for (final cfg in [
      {'btl_tempo_src': 1, 'bml_tempo_src': 0},
      {'bml_tempo_src': 0, 'btl_tempo_src': 1},
    ]) {
      expect(DspConfigV2.canonicalKeys(cfg), {'bml_tempo_src': 0});
    }
  });

  test('an A/B split with old names still changes the arm', () {
    final cfg = DspConfigV2.canonicalKeys({
      'btl_half_fix': 0,
      'alt_per_session': 1,
      'alt_b': {'btl_half_fix': 1},
    });
    final (arm, state, _) = AltSplit.apply(cfg, 0, sessionN: 2);
    expect((arm, state), (1, AltSplit.stateActive));
    expect(cfg['bml_half_fix'], 1);
  });

  test('other keys, also ones that only contain the letters, stay', () {
    const cfg = {'fe_steady_pace': 1, 'x_btl_y': 2, 'alt_b': null};
    expect(DspConfigV2.canonicalKeys(cfg), cfg);
  });

  test('the model licence is bundled', () {
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('- assets/licenses/BeatML.txt'));
    expect(File('assets/licenses/BeatML.txt').readAsStringSync(),
        contains('Institute of Computational Perception, JKU Linz'));
  });
}

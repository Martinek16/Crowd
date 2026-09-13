import 'package:crowd/audio/grid_shadow.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the server actually sends, as of the 2026-09-13 migration: nine columns
/// on all 16 versions. Written down here so a name drifting on either side
/// fails a test instead of failing a field session.
const Map<String, dynamic> _serverRow = <String, dynamic>{
  'grid_shadow': 0.0,
  'grid_enabled': 0.0,
  'atk_enabled': 0.0,
  'grid_min_interval_ms': 600.0,
  'grid_tempo_slew_bpm_s': 2.0,
  'grid_phase_corr_frac': 0.04,
  'grid_reanchor_cooldown_ms': 10000.0,
  'grid_coast_stale_ms': 30000.0,
  'grid_rupture_signals': 2.0,
  // The flash limiter's three, which the same call checks.
  'fl_enabled': 0.0,
  'fl_max_per_s': 3.0,
  'fl_delta_l': 0.1,
};

void main() {
  test('what remote_cfg.miss will name, given the row that exists today', () {
    final missing = missingConfigKeys(_serverRow, <String>[
      ...FlashLimiter.configKeys,
      ...GridShadowRunner.configKeys,
    ]);
    // The three AttackDetector companions were never created: the migration was
    // written from spec §12, which names the flags and not the thresholds.
    expect(missing..sort(),
        <String>['atk_decay_frac', 'atk_floor', 'atk_median_mult']);
  });

  test('a delivered 0 is not missing — that distinction is the whole point', () {
    // `grid_shadow` and `atk_enabled` are 0 on every version. A build that
    // treated 0 as absent would report the switches as undelivered and there
    // would be no way to tell a dark launch from a broken fetch.
    final missing = missingConfigKeys(_serverRow, GridShadowRunner.configKeys);
    expect(missing, isNot(contains('grid_shadow')));
    expect(missing, isNot(contains('atk_enabled')));

    final nulled = Map<String, dynamic>.from(_serverRow)
      ..['grid_shadow'] = null;
    expect(missingConfigKeys(nulled, GridShadowRunner.configKeys),
        contains('grid_shadow'));
  });

  test('the flags are off, and off is what the runner does with them', () {
    final r = GridShadowRunner(isAndroid: true)..applyRemoteConfig(_serverRow);
    expect(r.enabled, isFalse, reason: 'grid_shadow = 0 must stay off');
  });

  test('grid_min_interval_ms reaches the engine, not just the database', () {
    // It was in the database and the engine had the parser, and nothing joined
    // them. `remote_cfg.miss` proves DELIVERY, not application, so a key that
    // arrives and is read by nobody is invisible to it.
    final r = GridShadowRunner(isAndroid: true)
      ..applyRemoteConfig(<String, dynamic>{
        ..._serverRow,
        'grid_shadow': 1.0,
        'grid_min_interval_ms': 1000.0,
      });
    expect(r.enabled, isTrue);
    // 1000 ms minimum at 120 BPM (500 ms beat) forces stride 2 -> 1000 ms, and
    // at 90 BPM (667 ms) it forces stride 2 as well, where 600 would have left
    // stride 1. The interval is the observable.
    expect(r.engine.minIntervalUs, 1000000);
  });

  test('a value outside the clamp cannot reach the engine', () {
    final r = GridShadowRunner(isAndroid: true)
      ..applyRemoteConfig(<String, dynamic>{'grid_min_interval_ms': 9999.0});
    expect(r.engine.minIntervalUs, 1200000);
  });

  test('the five stage-C columns exist ahead of the code that reads them', () {
    // Deliberate and the right way round: a column waiting for code is a no-op,
    // code waiting for a column is a feature that silently never runs (§12.2).
    // Listed so stage C wires these NAMES and does not invent new ones.
    const stageC = <String, double>{
      'grid_enabled': 0.0,
      'grid_tempo_slew_bpm_s': 2.0,
      'grid_phase_corr_frac': 0.04,
      'grid_reanchor_cooldown_ms': 10000.0,
      'grid_coast_stale_ms': 30000.0,
      'grid_rupture_signals': 2.0,
    };
    for (final e in stageC.entries) {
      expect(_serverRow[e.key], e.value, reason: '${e.key} changed value');
      expect(GridShadowRunner.configKeys, isNot(contains(e.key)),
          reason: '${e.key} is claimed as read but stage C has not wired it');
    }
  });
}

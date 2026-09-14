import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `grid_*` belongs to `GridEngine`, `shadow_*` to its shadow run, and `cad_*`
/// to the colour cadence on the CURRENT path.
///
/// Until 2026-09-14 the cadence metrics were emitted as `grid_jitter_max`,
/// `grid_jitter_p95`, `grid_drought` and `grid_frac`, which are the §13 names
/// for a different quantity: §13 measures the deviation from the epoch the
/// engine minted, the cadence metrics measure the deviation from the window's
/// own median. Same word, two measurements, one database column — and the
/// 25 ms target would have been read against whichever arrived first.
///
/// This test guards the split at the only place it can be broken cheaply: the
/// emitter. It reads the source rather than the output because the keys are
/// built inside a 200-line map literal that needs a live session to produce.
void main() {
  test('session_event_logger emits no grid_* key it does not own', () {
    final src = File('lib/core/session_event_logger.dart').readAsStringSync();

    final emitted = RegExp(r"'(grid_[a-z_0-9]+)'\s*:")
        .allMatches(src)
        .map((m) => m.group(1)!)
        .toSet();

    // What GridEngine genuinely owns. These stay absent from the data while
    // grid_shadow = 0, and that absence is the honest reading.
    const engineOwned = <String>{
      'grid_mode_ratio',
      'grid_epoch_n',
      'grid_epoch_rate',
      'grid_reanchor_count',
      'grid_rupture_count',
      'grid_state',
      'grid_lock_time',
    };

    final trespassers = emitted.difference(engineOwned);

    expect(
      trespassers,
      isEmpty,
      reason: 'these keys are emitted under a grid_* name but are not produced '
          'by GridEngine. Cadence metrics measured on the current path belong '
          'under cad_*: $trespassers',
    );
  });

  test('the cadence metrics are emitted under cad_*', () {
    final src = File('lib/core/session_event_logger.dart').readAsStringSync();
    for (final k in ['cad_jitter_max', 'cad_jitter_p95', 'cad_drought', 'cad_frac']) {
      expect(src, contains("'$k'"), reason: '$k missing from the emitter');
    }
  });
}

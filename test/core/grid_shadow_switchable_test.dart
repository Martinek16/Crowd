import 'dart:io';

import 'package:crowd/audio/grid_engine.dart';
import 'package:crowd/audio/grid_shadow.dart';
import 'package:flutter_test/flutter_test.dart';

/// Can `grid_shadow = 1`, set by hand in `dsp_version_config`, survive a
/// visualizer start and reach the engine?
///
/// Two halves, because the flag can die in two different places:
///
///   1. the read path — a server value must change observable behaviour (§12.4);
///   2. the write path — the device upserts its own row into the SAME table at
///      session start, so a column it writes is a column it can overwrite.
///
/// The second half is the one that has no test anywhere else. It reads the
/// payload out of the source rather than calling it, because
/// `upsertDspVersionConfig` needs an initialised Supabase client; a list that
/// drifts is exactly what this is here to catch.
void main() {
  group('grid_shadow is switchable from the database', () {
    test('a non-default server value reaches the runner and the engine', () {
      final runner = GridShadowRunner(isAndroid: true);

      // Default is OFF and a 600 ms floor.
      expect(runner.enabled, isFalse, reason: 'grid_shadow defaults to off');

      runner.applyRemoteConfig(<String, dynamic>{
        'grid_shadow': 1.0,
        'grid_min_interval_ms': 1000.0,
      });

      expect(runner.enabled, isTrue,
          reason: 'grid_shadow = 1 from the server must turn the shadow run on');
      expect(runner.engine.minIntervalUs, 1000 * 1000,
          reason: 'grid_min_interval_ms must reach the engine, not just the row');
    });

    test('the session-start upsert cannot overwrite any grid key', () {
      final src = File('lib/core/supabase_service.dart').readAsStringSync();

      final start = src.indexOf("await _db.from('dsp_version_config').upsert(");
      expect(start, greaterThan(-1),
          reason: 'upsertDspVersionConfig payload not found — did it move?');
      final end = src.indexOf('onConflict:', start);
      expect(end, greaterThan(start));
      final payload = src.substring(start, end);

      // A key written as `'x': ?value` is dropped when the value is null, which
      // it always is unless the caller passes it. A key written as `'x': value`
      // is sent on every session start and therefore overwrites the column.
      final alwaysSent = <String>[];
      for (final m in RegExp(r"'([a-z_0-9]+)':\s*(\??)").allMatches(payload)) {
        if (m.group(2) == '') alwaysSent.add(m.group(1)!);
      }
      expect(alwaysSent, isNotEmpty,
          reason: 'parsed no keys — the payload shape changed');

      final gridKeys = <String>{
        ...GridShadowRunner.configKeys,
        ...GridEngine.configKeys,
        'grid_enabled',
      };
      final clash = alwaysSent.where(gridKeys.contains).toList();

      expect(clash, isEmpty,
          reason: 'these grid keys are rewritten by the device on every '
              'visualizer start, so a value set by hand in dsp_version_config '
              'would be reverted before the next session could use it: $clash');
    });
  });
}

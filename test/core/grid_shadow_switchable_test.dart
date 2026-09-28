import 'dart:io';

import 'package:crowd/audio/grid_shadow.dart';
import 'package:flutter_test/flutter_test.dart';

/// Can `grid_shadow = 1`, set by hand in `dsp_version_config`, survive a
/// visualizer start and reach the engine?
///
/// Two halves, because the flag can die in two different places:
///
///   1. the read path — a server value must change observable behaviour (§12.4);
///   2. the write path — until 2026-09-28 the device upserted its own row into
///      the SAME table at session start, overwriting hand-set columns. The app
///      no longer writes config at all; the second test keeps it that way.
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

    test('the app never writes a config table', () {
      final writes = RegExp(
          r"from\('dsp_(version_)?config'\)\s*\.\s*(upsert|insert|update|delete)\(");
      final offenders = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (writes.hasMatch(f.readAsStringSync())) offenders.add(f.path);
      }
      expect(offenders, isEmpty,
          reason: 'a config write from the app overwrites hand-set values '
              '(grid_shadow, every dark-launch flag) on the next session start, '
              'and the anon key it would use ships in every APK: $offenders');
    });
  });
}

import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:flutter_test/flutter_test.dart';

/// The BasicShow failure mode, made detectable: a module's columns are never
/// created, `applyRemoteConfig` reads nothing, the feature stays off and no
/// telemetry says so. `remote_cfg.n` cannot catch it — it counts only keys the
/// DspParams registry knows, and a module parsing its own prefix never moves it.
void main() {
  group('missingConfigKeys', () {
    test('reports keys the server never sent', () {
      expect(
        missingConfigKeys(<String, dynamic>{'fl_enabled': 1}, FlashLimiter.configKeys),
        <String>['fl_delta_l', 'fl_max_per_s'],
      );
    });

    test('an explicit null counts as missing, not as a delivered zero', () {
      // This is the actual shape of an un-migrated column: the row exists, the
      // column is null. Treating it as delivered would hide the migration gap.
      expect(
        missingConfigKeys(
          <String, dynamic>{'fl_enabled': null, 'fl_max_per_s': 3, 'fl_delta_l': 0.1},
          FlashLimiter.configKeys,
        ),
        <String>['fl_enabled'],
      );
    });

    test('a delivered zero is NOT missing', () {
      // fl_enabled = 0 is the dark launch actually arriving. It must read as
      // present, or the signal inverts and every healthy session looks broken.
      expect(
        missingConfigKeys(
          <String, dynamic>{'fl_enabled': 0, 'fl_max_per_s': 3, 'fl_delta_l': 0.1},
          FlashLimiter.configKeys,
        ),
        isEmpty,
      );
    });

    test('nothing delivered reports every expected key', () {
      expect(
        missingConfigKeys(<String, dynamic>{}, FlashLimiter.configKeys),
        <String>['fl_delta_l', 'fl_enabled', 'fl_max_per_s'],
      );
    });

    test('unrelated keys in the config are ignored', () {
      expect(
        missingConfigKeys(
          <String, dynamic>{'cm_target_ms': 1100, 'se_pulse_gain': 0},
          <String>['cm_target_ms'],
        ),
        isEmpty,
      );
    });

    test('expecting nothing reports nothing', () {
      expect(missingConfigKeys(<String, dynamic>{'a': 1}, <String>[]), isEmpty);
    });

    test('result is sorted so two sessions can be compared directly', () {
      final out = missingConfigKeys(
        <String, dynamic>{},
        <String>['z_key', 'a_key', 'm_key'],
      );
      expect(out, <String>['a_key', 'm_key', 'z_key']);
    });
  });

  group('FlashLimiter contract', () {
    test('declares exactly the keys it parses', () {
      // Drift guard: a key added to applyRemoteConfig but not to configKeys is
      // invisible to the missing-key report, which is the whole point of it.
      final fl = FlashLimiter();
      for (final key in FlashLimiter.configKeys) {
        final before = <String, Object>{
          'enabled': fl.enabled,
          'max': fl.maxFlashesPerSecond,
          'dl': fl.deltaLThreshold,
        };
        // §12.4: the probe value has to be NON-default, and for `fl_enabled`
        // the default flipped to true on 2026-09-13 (§12.6). Sending 1 then
        // proves nothing — it is what the module already holds.
        fl.applyRemoteConfig(<String, dynamic>{
          key: switch (key) {
            'fl_delta_l' => 0.42,
            'fl_enabled' => 0,
            _ => 1,
          },
        });
        final after = <String, Object>{
          'enabled': fl.enabled,
          'max': fl.maxFlashesPerSecond,
          'dl': fl.deltaLThreshold,
        };
        expect(after, isNot(before), reason: '$key changed nothing');
      }
    });

    test('the whole set applied together lands every value', () {
      final fl = FlashLimiter()
        ..applyRemoteConfig(<String, dynamic>{
          'fl_enabled': 1,
          'fl_max_per_s': 2,
          'fl_delta_l': 0.25,
        });
      expect(fl.enabled, isTrue);
      expect(fl.maxFlashesPerSecond, 2);
      expect(fl.deltaLThreshold, closeTo(0.25, 1e-9));
    });
  });
}

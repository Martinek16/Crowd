// Remote config v2 (dsp_config JSONB) — pure-Dart selection logic.
//
// The tests try to break the row-selection gates the same way a hostile or
// half-migrated database would: inactive rows, unknown schema versions,
// semver mismatches, rollout exclusion, malformed rows. A wrong pick here
// would silently push bad params to the whole fleet, so every gate gets a
// negative test.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/dsp_config_v2.dart';

void main() {
  Map<String, dynamic> row({
    int id = 1,
    Object? active = true,
    Object? schema = 1,
    String? minVer,
    Object? pct,
    Object? params = const {'k': 1.0},
  }) =>
      {
        'id': id,
        'active': active,
        'schema_version': schema,
        'min_app_version': minVer,
        'rollout_pct': pct ?? 100,
        'params': params,
      };

  Map<String, dynamic>? select(List<Map<String, dynamic>> rows,
          {String appVersion = '1.3.0+26', String deviceId = 'dev-a'}) =>
      DspConfigV2.selectParams(
          rows: rows, appVersion: appVersion, deviceId: deviceId);

  group('selectParams gates', () {
    test('no rows → null', () {
      expect(select([]), isNull);
    });

    test('inactive row is skipped', () {
      expect(select([row(active: false)]), isNull);
      expect(select([row(active: null)]), isNull);
      expect(select([row(active: 'true')]), isNull); // strict bool check
    });

    test('schema_version newer than supported ignores the whole row', () {
      expect(select([row(schema: 2)]), isNull);
      expect(select([row(schema: null)]), isNull);
      expect(select([row(schema: 'x')]), isNull);
    });

    test('min_app_version gate blocks older builds, passes equal/newer', () {
      expect(select([row(minVer: '1.3.0')], appVersion: '1.2.8'), isNull);
      expect(select([row(minVer: '1.3.0')], appVersion: '1.3.0+26'), isNotNull);
      expect(select([row(minVer: '1.3.0')], appVersion: '1.4.1'), isNotNull);
      // Empty / null min_app_version applies to everyone.
      expect(select([row(minVer: null)], appVersion: '0.0.1'), isNotNull);
      expect(select([row()..['min_app_version'] = ''], appVersion: '0.0.1'),
          isNotNull);
    });

    test('rollout_pct 0 excludes every device, 100 includes every device', () {
      for (final dev in ['a', 'b', 'c', 'long-device-id-1234']) {
        expect(select([row(pct: 0)], deviceId: dev), isNull);
        expect(select([row(pct: 100)], deviceId: dev), isNotNull);
      }
    });

    test('rollout boundary follows the deterministic bucket exactly', () {
      const dev = 'device-under-test';
      final bucket = DspConfigV2.rolloutBucket(dev, 7);
      // pct == bucket → device just misses the cohort; pct == bucket+1 → in.
      expect(select([row(id: 7, pct: bucket)], deviceId: dev), isNull);
      expect(select([row(id: 7, pct: bucket + 1)], deviceId: dev), isNotNull);
    });

    test('malformed params (non-map) skips the row, falls back to older', () {
      final picked = select([
        row(id: 1, params: const {'old': 1.0}),
        row(id: 2, params: 'garbage'),
      ]);
      expect(picked, {'old': 1.0});
    });

    test('newest passing row (highest id) wins regardless of list order', () {
      final rows = [
        row(id: 3, params: const {'v': 3.0}),
        row(id: 9, params: const {'v': 9.0}),
        row(id: 5, params: const {'v': 5.0}),
      ];
      expect(select(rows), {'v': 9.0});
      expect(select(rows.reversed.toList()), {'v': 9.0});
    });

    test('newest row failing a gate falls back to the next passing row', () {
      final picked = select([
        row(id: 1, params: const {'v': 1.0}),
        row(id: 2, params: const {'v': 2.0}, schema: 99), // too new
        row(id: 3, params: const {'v': 3.0}, active: false),
      ]);
      expect(picked, {'v': 1.0});
    });

    test('row without id sorts as id 0 (oldest)', () {
      final rows = [
        {'active': true, 'schema_version': 1, 'params': {'v': 0.0}},
        row(id: 1, params: const {'v': 1.0}),
      ];
      expect(select(rows), {'v': 1.0});
    });
  });

  group('compareSemver', () {
    test('basic ordering', () {
      expect(DspConfigV2.compareSemver('1.3.0', '1.2.8'), greaterThan(0));
      expect(DspConfigV2.compareSemver('1.2.8', '1.3.0'), lessThan(0));
      expect(DspConfigV2.compareSemver('1.3.0', '1.3.0'), 0);
    });

    test('numeric, not lexicographic (1.10 > 1.9)', () {
      expect(DspConfigV2.compareSemver('1.10.0', '1.9.9'), greaterThan(0));
    });

    test('the build after + is one more segment (issue-178)', () {
      expect(DspConfigV2.compareSemver('1.3.0+26', '1.3.0'), greaterThan(0));
      expect(DspConfigV2.compareSemver('1.3.0+190', '1.3.0.190'), 0);
      expect(DspConfigV2.compareSemver('1.3.0+189', '1.3.0.190'), lessThan(0));
      expect(DspConfigV2.compareSemver('1.3.0', '1.3.0.190'), lessThan(0));
      expect(DspConfigV2.compareSemver('1.3.1+1', '1.3.0.190'), greaterThan(0));
    });

    test('missing segments count as 0', () {
      expect(DspConfigV2.compareSemver('1.3', '1.3.0'), 0);
      expect(DspConfigV2.compareSemver('1.3.1', '1.3'), greaterThan(0));
    });

    test('non-numeric garbage counts as 0, never throws', () {
      expect(DspConfigV2.compareSemver('x.y.z', '0.0.0'), 0);
    });
  });

  group('rolloutBucket', () {
    test('deterministic — same inputs, same bucket, always', () {
      final a = DspConfigV2.rolloutBucket('device-1', 42);
      for (int i = 0; i < 10; i++) {
        expect(DspConfigV2.rolloutBucket('device-1', 42), a);
      }
    });

    test('always in 0..99', () {
      for (int id = 0; id < 50; id++) {
        for (final dev in ['a', 'bb', 'device-$id', '']) {
          final b = DspConfigV2.rolloutBucket(dev, id);
          expect(b, inInclusiveRange(0, 99));
        }
      }
    });

    test('re-rolls per config row (device is not stuck in one cohort)', () {
      // Not a distribution test — just that buckets are not constant across
      // rows for the same device, so a device excluded from one 10% rollout
      // is not excluded from all future ones.
      final buckets = {
        for (int id = 0; id < 30; id++)
          DspConfigV2.rolloutBucket('same-device', id),
      };
      expect(buckets.length, greaterThan(5));
    });
  });

  group('v1.0.0 release floor', () {
    test('row with min_app_version 1.6.7 is skipped by 1.0.0 until cloned to 1.0.0',
        () {
      final legacyRow = row(
        id: 10,
        minVer: '1.6.7',
        params: const {'cfg_source_v2_only': 1, 'mc_enabled': 0},
      );
      expect(select([legacyRow], appVersion: '1.0.0+151'), isNull);
      expect(select([legacyRow], appVersion: '1.7.3+150'), isNotNull);

      final clonedRow = row(
        id: 11,
        minVer: '1.0.0',
        params: const {'cfg_source_v2_only': 1, 'mc_enabled': 0},
      );
      expect(
        select([legacyRow..['active'] = false, clonedRow], appVersion: '1.0.0+151'),
        {'cfg_source_v2_only': 1, 'mc_enabled': 0},
      );
      expect(
        select([clonedRow], appVersion: '1.7.3+150'),
        {'cfg_source_v2_only': 1, 'mc_enabled': 0},
      );
    });

    test('migration SQL lowers min_app_version floor to 1.0.0 idempotently', () {
      final sql = File('supabase/20261129_v1_0_0_dsp_config_floor.sql')
          .readAsStringSync();
      expect(sql, contains("'1.0.0'"));
      expect(sql, contains("coalesce(min_app_version, '')"));
      expect(sql, contains('if not found then'));
      expect(sql, contains('active = false'));
      expect(sql, contains('cfg_source_v2_only'));
      expect(sql, contains('public.dsp_config'));
    });

    test('bundled assets/dsp_config_default.json is valid and meets safety bounds',
        () {
      final raw = File('assets/dsp_config_default.json').readAsStringSync();
      final parsed = DspConfigV2.parseParamsJson(raw);
      expect(parsed, isNotNull);
      expect((parsed!['cfg_source_v2_only'] as num?)?.toDouble(), 1.0);
      for (final key in const [
        'mc_enabled',
        'se_audio_clock',
        'show_fresh_analyzer',
        'fe_torch_sync',
        'fe_no_pulse_off',
      ]) {
        expect((parsed[key] as num?)?.toDouble(), greaterThanOrEqualTo(0.5),
            reason: '$key should be enabled in v1.0.0 bundled config');
      }
      expect((parsed['fl_max_per_s'] as num?)?.toDouble() ?? 0.0,
          lessThanOrEqualTo(3.0));
      expect((parsed['fl_delta_l'] as num?)?.toDouble() ?? 0.0,
          lessThanOrEqualTo(0.10));
      expect((parsed['fe_min_toggle_gap_ms'] as num?)?.toDouble() ?? 999.0,
          greaterThanOrEqualTo(334.0));
    });

    test('resolveOfflineFallback prefers LKG, uses bundled on cold install, respects rollback',
        () {
      const bundled = '{"mc_enabled": 1.0, "cfg_source_v2_only": 1}';
      const lkg = '{"mc_enabled": 0.0, "cfg_source_v2_only": 1}';

      expect(
        DspConfigV2.resolveOfflineFallback(lkgRaw: null, bundledRaw: bundled),
        {'mc_enabled': 1.0, 'cfg_source_v2_only': 1},
      );
      expect(
        DspConfigV2.resolveOfflineFallback(lkgRaw: lkg, bundledRaw: bundled),
        {'mc_enabled': 0.0, 'cfg_source_v2_only': 1},
      );
      expect(
        DspConfigV2.resolveOfflineFallback(
          lkgRaw: lkg,
          bundledRaw: bundled,
          serverExplicitlyEmpty: true,
        ),
        isNull,
      );
    });
  });
}

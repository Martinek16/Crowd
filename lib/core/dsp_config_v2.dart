/// Remote config v2 — JSONB key-value overrides (`dsp_config` table).
///
/// Motivation: the legacy `dsp_version_config` table has one column per
/// parameter, so every new key needs a SQL migration; the 2026-06-22→07-10
/// incident (missing migration ⇒ 18 days of silent Dart defaults) showed how
/// fragile that is. v2 stores overrides as a single JSONB blob: adding a key
/// is just editing a row, no migration, no schema drift.
///
/// Model (Firebase Remote Config pattern):
/// * Dart compile-time defaults stay authoritative; a row carries only the
///   keys it wants to override.
/// * Client-side clamps in each `applyRemoteConfig` remain the last line of
///   defense — a bad server value can never take a parameter out of range.
/// * `schema_version` — rows newer than what this build understands are
///   ignored wholesale (forward compatibility).
/// * `min_app_version` — version gate so a row can target only new builds. From
///   build 190 on it can name a build: write `1.0.0.190`, with a dot. Older
///   builds read that as higher than their own `1.0.0` and skip the row; with a
///   plus they would drop the build number and take it.
/// * `rollout_pct` + deterministic device hash — staged rollout; a device
///   stays in the same cohort for a given row across fetches.
/// * Rollback = set `active=false` on the row; nothing to build or ship.
///
/// This class is pure Dart and fully unit-testable offline; all I/O (fetch,
/// last-known-good cache) lives in SupabaseService.
library;

import 'dart:convert';

class DspConfigV2 {
  DspConfigV2._();

  /// Highest `schema_version` this build understands. Bump only when the
  /// meaning of the row structure itself changes (not for new param keys —
  /// unknown keys are already ignored by every consumer).
  static const int supportedSchemaVersion = 1;

  /// Picks the effective params map out of the fetched `dsp_config` rows.
  ///
  /// Returns the `params` of the row with the highest `min_app_version`, and
  /// among those the newest (highest id), that passes ALL
  /// gates, or null when no row applies. Never throws on malformed rows —
  /// they are simply skipped.
  static Map<String, dynamic>? selectParams({
    required List<Map<String, dynamic>> rows,
    required String appVersion,
    required String deviceId,
    int supportedSchema = supportedSchemaVersion,
  }) {
    final sorted = List<Map<String, dynamic>>.from(rows)
      // The row meant for this build wins over a newer general one: a write from
      // an older checkout appends to the old builds' row (issue-178).
      ..sort((a, b) {
        final byVersion = compareSemver(_minVersionOf(b), _minVersionOf(a));
        return byVersion != 0 ? byVersion : _idOf(b).compareTo(_idOf(a));
      });
    for (final row in sorted) {
      if (row['active'] != true) continue;

      final schema = row['schema_version'];
      if (schema is! num || schema > supportedSchema) continue;

      final minVer = row['min_app_version'];
      if (minVer is String &&
          minVer.isNotEmpty &&
          compareSemver(appVersion, minVer) < 0) {
        continue;
      }

      final pct = row['rollout_pct'];
      final rollout = (pct is num) ? pct.toInt() : 100;
      if (rolloutBucket(deviceId, _idOf(row)) >= rollout) continue;

      final params = row['params'];
      if (params is Map) {
        return sanitizeParams(Map<String, dynamic>.from(params));
      }
    }
    return null;
  }

  /// Keys whose value is not a number; their readers check the type.
  static const Set<String> _nonNumericKeys = {'alt_b', 'sync_click_devices'};

  /// Makes every other value a finite number, or drops it so the consumer keeps
  /// its default. Consumers read `cfg[k] as num?`, which throws on text and
  /// would abort the whole fan-out.
  static Map<String, dynamic> sanitizeParams(Map<String, dynamic> params) {
    final out = <String, dynamic>{};
    params.forEach((key, value) {
      // null stays: it still masks a legacy-row value in the merge.
      if (value == null || _nonNumericKeys.contains(key)) {
        out[key] = value;
        return;
      }
      final num? number = switch (value) {
        num v => v,
        bool v => v ? 1 : 0,
        String v => num.tryParse(v.trim()) ??
            switch (v.trim().toLowerCase()) {
              'true' => 1,
              'false' => 0,
              _ => null,
            },
        _ => null,
      };
      if (number != null && number.isFinite) out[key] = number;
    });
    return out;
  }

  /// Prefixes renamed with the beat model (BeatThisLive -> BeatML, issue-174).
  /// Live rows, cached rows and `alt_b` still carry the old names, because
  /// builds up to 189 read them.
  static const Map<String, String> _renamedPrefixes = {
    'native_btl_': 'native_bml_',
    'btl_': 'bml_',
  };

  /// [cfg] with every old key under its new name, also inside `alt_b`. A key
  /// that is present under both names keeps the new one's value.
  static Map<String, dynamic> canonicalKeys(Map<String, dynamic> cfg) {
    final out = <String, dynamic>{};
    cfg.forEach((key, value) {
      final name = _canonicalKey(key);
      if (name != key && cfg.containsKey(name)) return;
      out[name] = key == 'alt_b' && value is Map
          ? canonicalKeys(Map<String, dynamic>.from(value))
          : value;
    });
    return out;
  }

  static String _canonicalKey(String key) {
    for (final MapEntry(key: old, value: now) in _renamedPrefixes.entries) {
      if (key.startsWith(old)) return now + key.substring(old.length);
    }
    return key;
  }

  static String _minVersionOf(Map<String, dynamic> row) {
    final v = row['min_app_version'];
    return v is String ? v : '';
  }

  static int _idOf(Map<String, dynamic> row) {
    final id = row['id'];
    return id is num ? id.toInt() : 0;
  }

  /// Compares dotted numeric versions; the build after '+' is one more segment,
  /// so `1.0.0+190` equals `1.0.0.190` and is higher than `1.0.0`.
  /// Returns <0 when [a] < [b], 0 when equal, >0 when [a] > [b].
  /// Non-numeric segments count as 0 (defensive — versions are ours).
  static int compareSemver(String a, String b) {
    List<int> parse(String v) => v
        .split(RegExp(r'[.+]'))
        .map((s) => int.tryParse(s.trim()) ?? 0)
        .toList();
    final pa = parse(a);
    final pb = parse(b);
    final n = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < n; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va - vb;
    }
    return 0;
  }

  /// Deterministic 0–99 bucket for staged rollout. FNV-1a over
  /// "deviceId:configId" so the same device lands in the same bucket for a
  /// given row on every fetch, but re-rolls for each new row.
  static int rolloutBucket(String deviceId, int configId) {
    const int fnvPrime = 0x01000193;
    int hash = 0x811c9dc5;
    for (final unit in '$deviceId:$configId'.codeUnits) {
      hash ^= unit;
      hash = (hash * fnvPrime) & 0xFFFFFFFF;
    }
    return hash % 100;
  }

  /// Parses a bundled or cached JSON map safely, returning `null` on invalid
  /// or non-object payloads.
  static Map<String, dynamic>? parseParamsJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return sanitizeParams(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return null;
  }

  /// Resolves offline DSP params when Supabase is unreachable:
  /// 1. If the last live fetch returned HTTP 200 with no matching row
  ///    ([serverExplicitlyEmpty]), honor that server-side rollback (`null`).
  /// 2. Otherwise prefer persisted LKG cache ([lkgRaw]).
  /// 3. On a brand-new offline install ([lkgRaw] absent), fall back to the
  ///    bundled [bundledRaw] defaults shipped inside the app binary.
  static Map<String, dynamic>? resolveOfflineFallback({
    String? lkgRaw,
    String? bundledRaw,
    bool serverExplicitlyEmpty = false,
  }) {
    if (serverExplicitlyEmpty) return null;
    return parseParamsJson(lkgRaw) ?? parseParamsJson(bundledRaw);
  }
}

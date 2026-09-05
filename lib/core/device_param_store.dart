import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'dsp_params.dart';

/// Persistent per-device overrides for DSP parameters.
///
/// After a session the [DspLearner] may nudge parameters based on the
/// telemetry it saw (e.g. too many freeze frames → raise OSF threshold).
/// Those nudges are persisted here and re-applied on next launch so each
/// device converges on its own optimal tuning without any cloud roundtrip.
///
/// Layer order (later overrides earlier):
///   1. Compile-time [DspParam.defaultValue]
///   2. Fleet remote `dsp_version_config`   (applied in VisualizerScreen)
///   3. Per-device learned overrides        (this store)
///   4. Per-session calibration             (VenueCalibrator, AdaptiveBeatThreshold)
abstract final class DeviceParamStore {
  // v2 (2026-08-13): the v1 store was written from every override in the
  // registry, so fleet A/B values landed in it and then outranked the fleet
  // config on every later launch. The key bump drops those polluted stores;
  // the learner re-converges in ~3 sessions on a cold device.
  static const _prefsKey = 'dsp_device_overrides_v2';
  static const _prefsStatsKey = 'dsp_device_stats_v1';

  /// Number of learned overrides applied by the last [load]. 0 = cold device
  /// (fresh install, or the user reset learning). Logged once per session: the
  /// learner needs several sessions to converge, and while cold the detection
  /// thresholds are fleet defaults, so behaviour is genuinely worse. Without
  /// this, a cold device is indistinguishable from a broken one — exactly the
  /// confusion that cost a full debugging session on 2026-07-31.
  static int get lastLoadedCount => _lastLoadedCount;
  static int _lastLoadedCount = 0;

  /// Load persisted overrides and push them into [DspParams].
  /// Safe to call multiple times — each invocation re-reads SharedPreferences
  /// so a "reset" from settings UI is reflected immediately.
  static Future<int> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return _lastLoadedCount = 0;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return _lastLoadedCount = 0;
      // Cast-safe copy — jsonDecode returns Map<String, dynamic>.
      return _lastLoadedCount = DspParams.applyMap(
          Map<String, dynamic>.from(decoded),
          learned: true);
    } catch (_) {
      // A corrupted prefs entry must not crash startup — silently ignore
      // and rely on defaults / fleet config for this session.
      return _lastLoadedCount = 0;
    }
  }

  /// Persist the currently learned overrides (values that differ from
  /// compile-time defaults). Pass an empty map to clear the store.
  static Future<void> save(Map<String, double> overrides) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (overrides.isEmpty) {
        await prefs.remove(_prefsKey);
      } else {
        await prefs.setString(_prefsKey, jsonEncode(overrides));
      }
    } catch (_) {
      // Persist failures are non-fatal; the learner will retry next session.
    }
  }

  /// Clear every stored override (exposed to the settings "Reset audio
  /// learning" action). Also resets in-memory overrides on [DspParams].
  static Future<void> reset() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
      await prefs.remove(_prefsStatsKey);
    } catch (_) {
      // Even if the removal fails, clearing in-memory state is safe.
    }
    DspParams.resetAll();
  }

  /// Persist learner bookkeeping (session count, last applied stats).
  /// Kept separate from the override map so the former can be cleared
  /// without forgetting session history.
  static Future<void> saveStats(Map<String, dynamic> stats) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsStatsKey, jsonEncode(stats));
    } catch (_) {}
  }

  /// Read the last persisted learner stats, or an empty map on first run.
  static Future<Map<String, dynamic>> loadStats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsStatsKey);
      if (raw == null || raw.isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return const {};
  }
}

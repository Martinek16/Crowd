/// How much of a session this phone uploads (issue-148).
///
/// Ordinary phones can be told from the database to send less, because full
/// telemetry fills the free 500 MB in days once there are many users. Read from
/// `remote_config`:
///
/// * `telemetry_upload_level` — 0 (default) everything; 1 no raw streams (beat
///   events, DSP log, show log): the webapp can still rate the session from
///   its event log; 2 summary only (session row + report): **no webapp rating**.
/// * `telemetry_full_devices` — SHA-256 of the device id of every test phone,
///   which always sends everything. A hash, because anyone with the app can
///   read `remote_config` and a plain device id is enough to delete that
///   phone's data.
///
/// An empty or missing list keeps every phone on 0, so the level cannot be
/// lowered before the test phones are named.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TelemetryUpload {
  full,
  noRaw,
  summaryOnly;

  /// Beat events, DSP log and show log.
  bool get sendsRaw => this == full;

  /// The session's event log (what the webapp rates).
  bool get sendsEvents => this != summaryOnly;

  static String hashDeviceId(String deviceId) =>
      sha256.convert(utf8.encode(deviceId.trim().toLowerCase())).toString();

  static TelemetryUpload resolve(Map<String, dynamic> cfg, String? deviceId) {
    final level = num.tryParse(
      cfg['telemetry_upload_level']?.toString() ?? '',
    )?.toInt();
    if (level == null || level < 1) return full;
    final raw = cfg['telemetry_full_devices'];
    final testPhones = {
      for (final e in raw is List ? raw : (raw?.toString() ?? '').split(','))
        if (e.toString().trim().length == 64) e.toString().trim().toLowerCase(),
    };
    if (testPhones.isEmpty || deviceId == null || deviceId.isEmpty) return full;
    if (testPhones.contains(hashDeviceId(deviceId))) return full;
    return level == 1 ? noRaw : summaryOnly;
  }

  /// From the cached `remote_config`; anything unreadable means [full].
  static Future<TelemetryUpload> current() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cfg = jsonDecode(prefs.getString('remote_config_cache') ?? '{}');
      if (cfg is! Map<String, dynamic>) return full;
      return resolve(cfg, prefs.getString('device_id'));
    } catch (_) {
      return full;
    }
  }
}

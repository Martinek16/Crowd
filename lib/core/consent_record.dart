import 'package:shared_preferences/shared_preferences.dart';

/// Minimal local proof of the telemetry opt-in (GDPR Art. 7(1)): which policy
/// version the user agreed to, when (UTC) and in which app build. No IP, no
/// identifiers. Stored in the app sandbox only; wiped by "Delete my data".
abstract final class ConsentRecord {
  /// Bump when the privacy policy text changes in a way that needs new consent.
  static const String policyVersion = '2026-12-20';

  static const _kState = 'consent_state';
  static const _kPolicy = 'consent_policy_version';
  static const _kTimeUtc = 'consent_timestamp_utc';
  static const _kApp = 'consent_app_version';
  static const keys = [_kState, _kPolicy, _kTimeUtc, _kApp];

  /// Writes the record for [granted]. [nowUtc] is injected for tests.
  static Future<void> record(
    SharedPreferences prefs, {
    required bool granted,
    required String appVersion,
    required DateTime nowUtc,
  }) async {
    await prefs.setBool(_kState, granted);
    await prefs.setString(_kPolicy, policyVersion);
    await prefs.setString(_kTimeUtc, nowUtc.toUtc().toIso8601String());
    await prefs.setString(_kApp, appVersion);
  }

  static Map<String, Object?> read(SharedPreferences prefs) => {
        'consent_state': prefs.getBool(_kState),
        'policy_version': prefs.getString(_kPolicy),
        'consent_timestamp_utc': prefs.getString(_kTimeUtc),
        'app_version': prefs.getString(_kApp),
      };

  static Future<void> clear(SharedPreferences prefs) async {
    for (final k in keys) {
      await prefs.remove(k);
    }
  }
}

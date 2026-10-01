import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'logger.dart';

/// Supabase client — structured business data (crash stack traces, feedback,
/// remote config, beta testers, ads).
///
/// PostHog handles behavioural analytics; Supabase handles everything else.
/// All methods are fire-and-forget — errors are swallowed silently so they
/// never affect the user experience.
abstract final class SupabaseService {
  // Credentials injected at build time via --dart-define-from-file=dart_defines/dev.json
  // Never hardcode values here — see dart_defines/dev.example.json for the required keys.
  static String get _url => const String.fromEnvironment('SUPABASE_URL');
  static String get _anonKey => const String.fromEnvironment('SUPABASE_KEY');

  static SupabaseClient get _db => Supabase.instance.client;

  // ── Init ──────────────────────────────────────────────────────────────────

  static Future<void> init() async {
    if (_url.isEmpty || _anonKey.isEmpty) {
      // Credentials not injected — build without --dart-define-from-file.
      // Analytics and telemetry are disabled; app functions normally.
      return;
    }
    await Supabase.initialize(url: _url, anonKey: _anonKey);
  }

  // ── Anonymous device ID ───────────────────────────────────────────────────
  // Generated once per install, stored in SharedPreferences.
  // Used for crash reports, beta telemetry, app sessions.
  // Never linked to personal identity.

  static String? _deviceId;

  static Future<String> getDeviceId() async {
    if (_deviceId != null) return _deviceId!;
    final prefs = await SharedPreferences.getInstance();
    _deviceId = prefs.getString('device_id');
    if (_deviceId == null) {
      _deviceId = const Uuid().v4();
      await prefs.setString('device_id', _deviceId!);
    }
    return _deviceId!;
  }

  // ── Org-event username ────────────────────────────────────────────────────
  // Chosen once by the organiser. Stored locally and used as the identifier
  // in org_events.device_id — same username on any device = same events.

  static const _orgUsernameKey = 'org_username';

  /// Returns the saved organiser username, or null if not yet set.
  static Future<String?> getOrgUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_orgUsernameKey);
  }

  /// Saves the organiser username (lowercased, trimmed).
  static Future<void> setOrgUsername(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_orgUsernameKey, username.trim().toLowerCase());
  }

  /// Returns true if [username] exists in org_users and is active.
  /// Returns false on not-found or network error (fail-closed).
  static Future<bool> validateOrgUsername(String username) async {
    try {
      final row = await _db
          .from('org_users')
          .select('username')
          .eq('username', username.trim().toLowerCase())
          .eq('is_active', true)
          .maybeSingle()
          .timeout(const Duration(seconds: 6));
      return row != null;
    } catch (e) {
      AppLogger.w('Supabase', 'validateOrgUsername failed: $e');
      return false;
    }
  }

  // ── Beta testers ──────────────────────────────────────────────────────────

  /// Call when user opts in to the beta improvement programme.
  static Future<void> upsertBetaTester({required String appVersion}) async {
    try {
      final deviceId = await getDeviceId();
      await _db.from('beta_testers').upsert(
        {
          'device_id': deviceId,
          'platform': Platform.isAndroid ? 'android' : 'ios',
          'app_version': appVersion,
          'opted_in_at': DateTime.now().toIso8601String(),
        },
        onConflict: 'device_id',
      );
    } catch (e) {
      AppLogger.w('Supabase', 'upsertBetaTester failed: $e');
    }
  }

  // ── Crash reports ─────────────────────────────────────────────────────────

  /// Send full stack trace to Supabase (PostHog only receives the message).
  static Future<void> sendCrashReport({
    required String screen,
    required String error,
    required String stackTrace,
    required String appVersion,
    String? sessionId,
  }) async {
    try {
      final deviceId = await getDeviceId();
      await _db.from('crash_reports').insert({
        'device_id': deviceId,
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
        'screen': screen,
        'error': error,
        'stack_trace': stackTrace,
        'app_version': appVersion,
        'platform': Platform.isAndroid ? 'android' : 'ios',
        // created_at handled by DEFAULT now() in DB
      });
    } catch (e) {
      AppLogger.w('Supabase', 'sendCrashReport failed: $e');
    }
  }

  // ── Feedback ──────────────────────────────────────────────────────────────

  /// [category]: 'bug' | 'feature' | 'audio' | 'group' | 'other'
  /// Returns true on success, false on any error (caller can show failure state).
  static Future<bool> sendFeedback({
    required String message,
    required String category,
    required String appVersion,
    String? sessionId,
  }) async {
    try {
      final deviceId = await getDeviceId();
      await _db.from('feedback').insert({
        'device_id': deviceId,
        'message': message,
        'category': category,
        'app_version': appVersion,
        'platform': Platform.isAndroid ? 'android' : 'ios',
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
      });
      return true;
    } catch (e) {
      AppLogger.w('Supabase', 'sendFeedback failed: $e');
      return false;
    }
  }

  // ── App sessions ──────────────────────────────────────────────────────────

  /// Insert a new session row when the visualizer opens.
  /// [sessionId] is the PostHog session UUID so both systems can be correlated.
  /// [eventCode] is the org event code when hosting an organised event, null otherwise.
  /// [deviceGrade] is the device performance tier ('low' / 'mid' / 'high') when known.
  static Future<void> insertAppSession({
    required String sessionId,
    required String role,
    required String effect,
    required String paletteColors,
    required String appVersion,
    String? eventCode,
    String? deviceGrade,
  }) async {
    try {
      final deviceId = await getDeviceId();
      await _db.from('app_sessions').insert({
        'device_id': deviceId,
        'session_id': sessionId,
        'role': role,
        'effect_style': effect,
        'palette': paletteColors,
        'platform': Platform.isAndroid ? 'android' : 'ios',
        'app_version': appVersion,
        if (eventCode != null && eventCode.isNotEmpty) 'event_code': eventCode,
        if (deviceGrade != null && deviceGrade.isNotEmpty) 'device_grade': deviceGrade,
      });
    } catch (e) {
      AppLogger.w('Supabase', 'insertAppSession failed: $e');
    }
  }

  /// Update the session row when the visualizer closes.
  /// [venueProfile] is the VenueCalibrator's classified profile ('quiet' / 'club' / etc.) if calibrated.
  /// [hasNativeDsp] indicates whether native FFT was active for the session.
  /// [events] is a compact timeline from SessionEventLogger (style/palette/beat transitions).
  static Future<void> updateAppSession({
    required String sessionId,
    required int durationS,
    required int peakMembers,
    String? venueProfile,
    bool? hasNativeDsp,
    List<Map<String, dynamic>>? events,
  }) async {
    if (sessionId.isEmpty) return;
    try {
      await _db.from('app_sessions').update({
        'ended_at': DateTime.now().toIso8601String(),
        'duration_s': durationS,
        'peak_members': peakMembers,
        if (venueProfile != null && venueProfile.isNotEmpty) 'venue_profile': venueProfile,
        'has_native_dsp': ?hasNativeDsp,
        if (events != null && events.isNotEmpty) 'events': events,
      }).eq('session_id', sessionId);
    } catch (e) {
      AppLogger.w('Supabase', 'updateAppSession failed: $e');
    }
  }

  // ── Beta telemetry ────────────────────────────────────────────────────────

  /// Upsert DSP time-series into beta_dsp_log as a single row per session.
  /// Column-oriented layout (one array per metric) is far more space-efficient
  /// than one row per 2-second snapshot.
  ///
  /// [summary] is an optional session-level aggregate (music_conf_avg,
  /// onset_density_avg, effect_switches, effect_histogram, etc.) persisted
  /// in a single jsonb column so the schema can evolve without migrations.
  ///
  /// DB migration (run once; columns are added lazily):
  ///   ALTER TABLE beta_dsp_log
  ///     ADD COLUMN IF NOT EXISTS music_conf    double precision[],
  ///     ADD COLUMN IF NOT EXISTS onset_density double precision[],
  ///     ADD COLUMN IF NOT EXISTS hpr           double precision[],
  ///     ADD COLUMN IF NOT EXISTS novelty       double precision[],
  ///     ADD COLUMN IF NOT EXISTS rms_range     double precision[],
  ///     ADD COLUMN IF NOT EXISTS transitions   integer[],
  ///     ADD COLUMN IF NOT EXISTS fade_pct      double precision[],
  ///     ADD COLUMN IF NOT EXISTS beat_state    smallint[],
  ///     ADD COLUMN IF NOT EXISTS effect_rec    text[],
  ///     ADD COLUMN IF NOT EXISTS summary       jsonb;
  static Future<void> sendBetaDspBatch({
    required String sessionId,
    required List<Map<String, dynamic>> snapshots,
    String? role,
    int packetLossCount = 0,
    int totalPackets = 0,
    Map<String, dynamic>? summary,
  }) async {
    if (snapshots.isEmpty) return;
    // Only include context arrays when the new tracker actually produced data
    // (all entries will have these keys from the current build, but older
    // buffered snapshots may not — guard against mixed shapes).
    final hasContext = snapshots.first.containsKey('music_conf');
    try {
      await _db.from('beta_dsp_log').upsert({
        'session_id': sessionId,
        't_s':         [for (final s in snapshots) s['t_s']],
        'bpm':         [for (final s in snapshots) s['bpm']],
        'bpm_conf':    [for (final s in snapshots) s['bpm_conf']],
        'is_beat_pct': [for (final s in snapshots) s['is_beat_pct']],
        'energy':      [for (final s in snapshots) s['energy']],
        'rms':         [for (final s in snapshots) s['rms']],
        'bands':       [for (final s in snapshots) s['bands']],
        'centroid':    [for (final s in snapshots) s['centroid']],
        'agc_gain':    [for (final s in snapshots) s['agc_gain']],
        if (hasContext) ...{
          'music_conf':    [for (final s in snapshots) s['music_conf']],
          'onset_density': [for (final s in snapshots) s['onset_density']],
          'hpr':           [for (final s in snapshots) s['hpr']],
          'novelty':       [for (final s in snapshots) s['novelty']],
          'rms_range':     [for (final s in snapshots) s['rms_range']],
          'transitions':   [for (final s in snapshots) s['transitions'] ?? 0],
          'fade_pct':      [for (final s in snapshots) s['fade_pct']],
          'beat_state':    [for (final s in snapshots) s['beat_state'] ?? 0],
          'effect_rec':    [for (final s in snapshots) s['effect_rec'] ?? ''],
        },
        if (role != null && role.isNotEmpty) 'role': role,
        if (packetLossCount > 0) 'packet_loss_count': packetLossCount,
        if (totalPackets > 0) 'total_packets': totalPackets,
        if (summary != null && summary.isNotEmpty) 'summary': summary,
      }, onConflict: 'session_id');
    } catch (e) {
      AppLogger.w('Supabase', 'sendBetaDspBatch failed: $e');
    }
  }

  /// Insert a post-session quality rating from a beta tester.
  static Future<void> sendSessionRating({
    required String sessionId,
    required int rating,
    String? comment,
  }) async {
    try {
      final deviceId = await getDeviceId();
      await _db.from('beta_session_ratings').insert({
        'session_id': sessionId,
        'device_id': deviceId,
        'rating': rating,
        if (comment != null && comment.isNotEmpty) 'comment': comment,
      });
    } catch (e) {
      AppLogger.w('Supabase', 'sendSessionRating failed: $e');
    }
  }

  // ── Organised events ──────────────────────────────────────────────────────

  /// Fetch an organised event by its code.
  ///
  /// Returns the event row as a Map when found, or null when the code does not
  /// exist in the database.  Throws on network / Supabase errors so the caller
  /// can distinguish "not found" from "could not reach server".
  static Future<Map<String, dynamic>?> fetchEvent(String code) async {
    return await _db
        .from('events')
        .select()
        .eq('code', code.toUpperCase())
        .maybeSingle()
        .timeout(const Duration(seconds: 6));
  }

  // ── Remote config ─────────────────────────────────────────────────────────

  /// Fetch all remote_config rows as a flat Map.
  /// Returns empty map on network error (fail open).
  static Future<Map<String, dynamic>> fetchRemoteConfig() async {
    try {
      final rows = await _db
          .from('remote_config')
          .select()
          .timeout(const Duration(seconds: 5));
      return {for (final row in rows) row['key'] as String: row['value']};
    } catch (e) {
      AppLogger.w('Supabase', 'fetchRemoteConfig failed: $e');
      return {};
    }
  }

  /// Compare semantic version strings.
  /// Returns true if [current] is strictly below [minimum].
  static bool isVersionBelow(String current, String minimum) {
    List<int> parse(String v) => v
        .split('.')
        .map((s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final c = parse(current);
    final m = parse(minimum);
    for (var i = 0; i < m.length; i++) {
      final cv = i < c.length ? c[i] : 0;
      if (cv < m[i]) return true;
      if (cv > m[i]) return false;
    }
    return false;
  }
}

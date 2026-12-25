import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'analytics.dart';
import 'app_info.dart';
import 'beat_probe.dart';
import 'consent_record.dart';
import 'crash_reporter.dart';
import 'dsp_config_v2.dart';
import 'logger.dart';
import 'session_event_logger.dart';
import 'show_log_recorder.dart';
import 'supabase_outbox.dart';
import 'device/device_checker.dart';
import 'telemetry_upload_policy.dart';
import 'device/device_avatar.dart';
import 'device_param_store.dart';
import '../features/group_mode/recent_rooms.dart';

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

  static bool _initialized = false;
  static bool _telemetryOptIn = false;
  static SupabaseClient get _db => debugClient ?? Supabase.instance.client;

  /// Test seam: a client pointed at a local server. Marks the service ready.
  @visibleForTesting
  static SupabaseClient? debugClient;

  /// True when Supabase was successfully initialized with credentials.
  /// False when the app was launched without --dart-define-from-file.
  static bool get isInitialized => _initialized;

  /// Mirror of the user's `analytics_opt_in` preference for Supabase telemetry.
  static bool get telemetryOptIn => _telemetryOptIn;

  /// Enable or disable background telemetry uploads to Supabase & outbox
  /// flushing. Disabling immediately clears any queued offline telemetry so
  /// opt-out never leaks previously deferred payloads.
  static void setTelemetryOptIn(bool value) {
    _telemetryOptIn = value;
    if (!value) {
      unawaited(SupabaseOutbox.clear());
    }
  }

  /// Functional non-telemetry override for [fetchEvent] in widget/unit tests.
  @visibleForTesting
  static Future<Map<String, dynamic>?> Function(String code)?
      debugFetchEventOverride;

  /// Test seam for [deleteAllDeviceData] used by Settings widget tests.
  @visibleForTesting
  static Future<void> Function(String deviceId)? debugDeleteRpcOverride;

  /// Test seam overriding the local show-logs root directory so GDPR erasure
  /// tests can verify cleanup without platform `path_provider` channels.
  @visibleForTesting
  static Directory? debugShowLogsDirOverride;

  // ── Init ──────────────────────────────────────────────────────────────────

  static Future<void> init({bool telemetryOptIn = false}) async {
    _telemetryOptIn = telemetryOptIn;
    if (_url.isEmpty || _anonKey.isEmpty) {
      // Credentials not injected — launched without --dart-define-from-file=dart_defines/dev.json
      // All telemetry is silently disabled. App functions normally.
      // §15.31: this branch is silence, not an error — nothing throws and the
      // app runs perfectly while reading no remote config and uploading no
      // telemetry. The log line below is invisible in a release build, so the
      // VISIBLE half of the rule lives on the home screen (`isInitialized`),
      // and the build itself is refused in android/app/build.gradle.kts.
      AppLogger.e('Supabase', 'Not initialized — SUPABASE_URL/KEY missing. '
          'Remote config and telemetry are OFF for this whole run. '
          'Run with: --dart-define-from-file=dart_defines/dev.json');
      return;
    }
    final deviceId = await getDeviceId();
    await Supabase.initialize(
      url: _url,
      anonKey: _anonKey,
      headers: <String, String>{'x-crowd-device-id': deviceId},
    );
    _initialized = true;
    AppLogger.i('Supabase', 'Initialized OK → ${_url.substring(0, 30)}...');

    try {
      SupabaseOutbox.applyConfig(await BeatProbe.readOverrides());
    } catch (_) {}

    // Replay any session telemetry that was queued offline ONLY when opted in;
    // when opted out, discard any stale backlog so future opt-in never sends it.
    if (_telemetryOptIn) {
      unawaited(flushOutbox());
    } else {
      unawaited(SupabaseOutbox.clear());
    }

    // Debug-only schema sanity check — catches code/migration drift early.
    // Production users never run this; it would only waste their bandwidth.
    if (kDebugMode) {
      // Fire-and-forget; never blocks startup or surfaces to the user.
      unawaited(_verifyExpectedTables());
    }
  }

  /// Probe every table the app writes to with a zero-row select. Logs a
  /// warning for any missing table so we catch "code added, migration
  /// forgotten" issues before they silently fail in production.
  ///
  /// Update this list whenever a new `_db.from('...')` call is added.
  static Future<void> _verifyExpectedTables() async {
    const expected = <String>[
      'app_sessions',
      'beta_beat_events',
      'beta_dsp_log',
      'beta_session_ratings',
      'beta_testers',
      'crash_reports',
      'dsp_config',
      'dsp_version_config',
      'events',
      'feedback',
      'join_attempts',
      'org_events',
      'org_session_logs',
      'org_sessions',
      'org_users',
      'remote_config',
    ];
    final missing = <String>[];
    for (final t in expected) {
      try {
        await _db.from(t).select('*').limit(0);
      } catch (e) {
        // PostgREST returns PGRST205 / 42P01 for missing relations.
        final msg = e.toString().toLowerCase();
        if (msg.contains('does not exist') ||
            msg.contains('pgrst205') ||
            msg.contains('42p01') ||
            msg.contains('not found')) {
          missing.add(t);
        }
      }
    }
    if (missing.isEmpty) {
      AppLogger.i('Supabase', 'Schema check OK — all ${expected.length} tables present');
    } else {
      AppLogger.w('Supabase',
          'Schema check FAILED — missing tables: ${missing.join(", ")}. '
          'Apply the matching SQL migration in supabase/ before relying on them.');
    }
  }

  /// Guard helper — returns true when background telemetry is opted out.
  static bool _telemetryBlocked(String method) {
    if (!_telemetryOptIn) {
      AppLogger.d('Supabase', '$method skipped — user opted out');
      return true;
    }
    return false;
  }

  /// Guard helper — logs a warning and returns true when Supabase is not ready.
  static bool _notReady(String method) {
    if (!_initialized && debugClient == null) {
      AppLogger.w('Supabase', '$method skipped — not initialized (missing dart-defines)');
      return true;
    }
    return false;
  }

  // ── Offline outbox ─────────────────────────────────────────────────────────

  /// True when [e] is a connectivity failure (offline / unreachable / timeout)
  /// rather than a server-side rejection. Connectivity failures are queued for
  /// later replay; server-side rejections (PostgREST/Auth — the server WAS
  /// reachable) are permanent and must not be queued or they would retry forever.
  static bool _isNetworkError(Object e) {
    if (e is SocketException) return true;
    if (e is TimeoutException) return true;
    if (e is PostgrestException || e is AuthException) return false;
    final s = e.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('connection') ||
        s.contains('network is unreachable') ||
        s.contains('clientexception') ||
        s.contains('handshake') ||
        s.contains('timed out') ||
        s.contains('timeout');
  }

  /// Replay one queued write against the live client.
  static Future<void> _execPending(PendingWrite w) async {
    final table = _db.from(w.table);
    switch (w.mode) {
      case WriteMode.insert:
        await table.insert(w.payload);
        break;
      case WriteMode.upsert:
        if (w.onConflict != null) {
          await table.upsert(w.payload, onConflict: w.onConflict);
        } else {
          await table.upsert(w.payload);
        }
        break;
      case WriteMode.update:
        await table.update(w.payload).eq(w.eqColumn!, w.eqValue!);
        break;
    }
  }

  /// Queue [w] if [e] is a connectivity failure; otherwise log it as permanent.
  /// Returns true when the write was queued for later upload.
  static Future<bool> _queueIfOffline(String method, Object e, PendingWrite w) async {
    if (_isNetworkError(e)) {
      await SupabaseOutbox.enqueue(w);
      AppLogger.i('Supabase', '$method offline — queued for later upload');
      return true;
    }
    AppLogger.w('Supabase', '$method failed: $e');
    return false;
  }

  /// Upload any writes that were queued while offline. Safe to call anytime;
  /// a no-op when opted out, the queue is empty, or Supabase is not initialized.
  static Future<void> flushOutbox() async {
    if (!_initialized || !_telemetryOptIn) return;
    await SupabaseOutbox.flush(_execPending, _isNetworkError);
  }

  // ── Anonymous device ID ───────────────────────────────────────────────────
  // Generated once per install, stored in SharedPreferences.
  // Used for crash reports, beta telemetry, app sessions.
  // Never linked to personal identity.

  static String? _deviceId;

  @visibleForTesting
  static void resetDeviceIdCacheForTest() {
    _deviceId = null;
  }

  static void _syncDeviceHeader(String? deviceId) {
    if (!_initialized) return;
    final next = Map<String, String>.from(_db.headers);
    if (deviceId == null || deviceId.isEmpty) {
      next.remove('x-crowd-device-id');
      _db.headers = next;
      _db.rest.headers.remove('x-crowd-device-id');
    } else {
      next['x-crowd-device-id'] = deviceId;
      _db.headers = next;
    }
  }

  static Future<String> getDeviceId() async {
    if (_deviceId != null) return _deviceId!;
    final prefs = await SharedPreferences.getInstance();
    _deviceId = prefs.getString('device_id');
    if (_deviceId == null) {
      _deviceId = const Uuid().v4();
      await prefs.setString('device_id', _deviceId!);
    }
    _syncDeviceHeader(_deviceId);
    return _deviceId!;
  }

  static Duration feedbackTimeout = const Duration(seconds: 10);

  /// GDPR Art. 17 erasure: deletes all server-side telemetry/session rows
  /// keyed to this installation's anonymous device_id, then wipes local
  /// identifiers, offline outbox files, and opt-in state.
  ///
  /// Returns true only when server deletion succeeded (never fakes success when
  /// offline or on RPC error).
  static Future<bool> deleteAllDeviceData({
    @visibleForTesting Future<void> Function(String deviceId)? debugDeleteRpc,
  }) async {
    final deviceId = await getDeviceId();
    final hook = debugDeleteRpc ?? debugDeleteRpcOverride;
    try {
      if (hook != null) {
        await hook(deviceId);
      } else {
        if (_notReady('deleteAllDeviceData')) return false;
        await _db
            .rpc('delete_device_data', params: {'p_device_id': deviceId})
            .timeout(const Duration(seconds: 10));
      }
    } catch (e) {
      AppLogger.w('Supabase', 'deleteAllDeviceData failed: $e');
      return false;
    }

    _telemetryOptIn = false;
    await SupabaseOutbox.clear();
    await _clearLocalMemory();
    await _clearLocalShowLogs();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('device_id');
    await prefs.setBool('analytics_opt_in', false);
    await ConsentRecord.clear(prefs);
    _deviceId = null;
    _syncDeviceHeader(null);
    await Analytics.resetIdentity();
    await CrashReporter.setOptIn(false);
    return true;
  }

  /// What the phone itself remembers about its owner and its shows: rooms,
  /// event names, avatar, what the audio learned, diagnostic traces. Settings
  /// the user picked (colours, language) stay.
  static Future<void> _clearLocalMemory() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in const [
      'recent_rooms_v1',
      'session_event_code',
      'session_event_code_age',
      'session_event_name',
      'device_avatar_uuid',
      'device_avatar_seed',
      'ab_split_session_n_v1',
      _orgUsernameKey,
    ]) {
      await prefs.remove(key);
    }
    RecentRooms.lastJoinedCode = null;
    DeviceAvatar.forget();
    await DeviceParamStore.reset();
    final dirs = <Directory>[?debugDiagnosticsDirOverride];
    if (debugDiagnosticsDirOverride == null) {
      try {
        dirs.add(await getApplicationDocumentsDirectory());
        if (Platform.isAndroid) {
          final ext = await getExternalStorageDirectory();
          if (ext != null) dirs.add(ext);
        }
      } catch (_) {}
    }
    final diagnostic = RegExp(r'^(trace_\d+\.jsonl|probe_out\.jsonl)$');
    for (final dir in dirs) {
      try {
        for (final f in dir.listSync().whereType<File>()) {
          if (!diagnostic.hasMatch(f.uri.pathSegments.last)) continue;
          try {
            f.deleteSync();
          } catch (_) {}
        }
      } catch (_) {}
    }
  }

  @visibleForTesting
  static Directory? debugDiagnosticsDirOverride;

  static Future<void> _clearLocalShowLogs() async {
    final dirs = <Directory>[];
    if (debugShowLogsDirOverride != null) {
      dirs.add(debugShowLogsDirOverride!);
    } else {
      try {
        final sup = await getApplicationSupportDirectory();
        dirs.add(Directory('${sup.path}/show_logs'));
      } catch (_) {}
      if (Platform.isAndroid) {
        try {
          final ext = await getExternalStorageDirectory();
          if (ext != null) dirs.add(Directory('${ext.path}/show_logs'));
        } catch (_) {}
      }
    }
    ShowLogRecorder.clearAllDirs(dirs);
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

  // ── DSP version config ────────────────────────────────────────────────────

  /// The app no longer writes `dsp_version_config` (2026-09-28).
  ///
  /// `upsertDspVersionConfig` lived here and ran once per visualizer start. The
  /// anon key it used is compiled into every APK, so that write path belonged to
  /// anyone holding a build; `supabase/20260928_anon_dsp_version_config_readonly.sql`
  /// revokes the privilege. It also wrote the DART DEFAULT of every column it
  /// named, so a hand-tuned value was reset by the next phone to open the app —
  /// the reason `dsp_config` row 1 exists at all.
  ///
  /// The row for a new version is created at release time with the service-role
  /// key: `tools/cfg_write.sh release`. Reading is unchanged —
  /// [fetchDspVersionConfig] and [fetchDspConfigV2] are SELECT and stay open.

  /// Fetch the DSP config override row for [appVersion].
  ///
  /// Returns null if the row does not exist (app uses hard-coded defaults),
  /// or if Supabase is unreachable. Non-null means the webapp has published
  /// tuned values for this build and the caller should apply them.
  static Future<Map<String, dynamic>?> fetchDspVersionConfig(String appVersion) async {
    if (_notReady('fetchDspVersionConfig') || appVersion.isEmpty) return null;
    try {
      // Select ALL columns instead of an explicit list. An explicit list fails
      // the entire query (42703) when any one column is missing — exactly what
      // happened 2026-06-22→07-10: the quick-wins migration was never applied,
      // so every session for 18 days silently ran on Dart defaults with zero
      // remote config. '*' can never reference a missing column, consumers
      // (applyMap / applyRemoteConfig) ignore unknown keys, and the row is
      // a single ~2 KB record so payload size is a non-issue.
      final rows = await _db
          .from('dsp_version_config')
          .select()
          .eq('app_version', appVersion)
          .limit(1)
          // The config apply waits for this one too.
          .timeout(const Duration(seconds: 3));
      if (rows.isNotEmpty) return Map<String, dynamic>.from(rows.first);
      return null;
    } catch (e) {
      AppLogger.w('Supabase', 'fetchDspVersionConfig failed: $e');
      return null;
    }
  }

  static const String _dspConfigLkgKey = 'dsp_config_lkg_v1';
  static const String _dspConfigRollbackKey = 'dsp_config_rollback_empty_v1';
  static const String _dspConfigBuildKey = 'dsp_config_lkg_build_v1';
  static const String _dspConfigBundledAsset = 'assets/dsp_config_default.json';

  static Future<Map<String, dynamic>?> _readOfflineDspConfigFallback() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Rows can be meant for one build (issue-178): what another build saved
      // says nothing about this one, so an update starts on its own settings.
      final own = prefs.getString(_dspConfigBuildKey) == AppInfo.buildNumber;
      final rolledBack = own && (prefs.getBool(_dspConfigRollbackKey) ?? false);
      final lkgRaw = own ? prefs.getString(_dspConfigLkgKey) : null;
      String? bundledRaw;
      if (!rolledBack && (lkgRaw == null || lkgRaw.isEmpty)) {
        try {
          bundledRaw = await rootBundle.loadString(_dspConfigBundledAsset);
        } catch (_) {}
      }
      return DspConfigV2.resolveOfflineFallback(
        lkgRaw: lkgRaw,
        bundledRaw: bundledRaw,
        serverExplicitlyEmpty: rolledBack,
      );
    } catch (_) {
      return null;
    }
  }

  /// The settings this phone last had (or the bundled ones), without the
  /// network: what a show starts on while [fetchDspConfigV2] is still asking.
  static Future<Map<String, dynamic>?> savedDspConfig() =>
      _readOfflineDspConfigFallback();

  /// Fetch the v2 JSONB config overrides (`dsp_config` table).
  ///
  /// Row selection (schema/semver/rollout gates) is pure logic in
  /// [DspConfigV2.selectParams]. This method only does I/O plus the
  /// last-known-good cache and bundled first-install fallback:
  /// * fetch OK + row applies  → apply params, save them as LKG;
  /// * fetch OK + nothing applies → apply nothing AND clear LKG, so a
  ///   server-side rollback (active=false) also sticks offline afterwards;
  /// * fetch failed/timeout → fall back to LKG, or bundled
  ///   `assets/dsp_config_default.json` on a brand-new offline install.
  static Future<Map<String, dynamic>?> fetchDspConfigV2(String appVersion) async {
    if (_notReady('fetchDspConfigV2') || appVersion.isEmpty) return null;
    try {
      final deviceId = await getDeviceId();
      final rows = await _db
          .from('dsp_config')
          .select()
          .eq('active', true)
          .order('id', ascending: false)
          .limit(20)
          .timeout(const Duration(seconds: 3));
      final params = DspConfigV2.selectParams(
        rows: List<Map<String, dynamic>>.from(rows),
        appVersion: '$appVersion+${AppInfo.buildNumber}',
        deviceId: deviceId,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dspConfigBuildKey, AppInfo.buildNumber);
      if (params != null) {
        await prefs.setBool(_dspConfigRollbackKey, false);
        await prefs.setString(_dspConfigLkgKey, jsonEncode(params));
      } else {
        await prefs.setBool(_dspConfigRollbackKey, true);
        await prefs.remove(_dspConfigLkgKey);
      }
      return params;
    } catch (e) {
      AppLogger.w('Supabase', 'fetchDspConfigV2 failed: $e — trying LKG/bundled fallback');
      return _readOfflineDspConfigFallback();
    }
  }

  // ── Beta testers ──────────────────────────────────────────────────────────

  /// Call when user opts in to the beta improvement programme.
  static Future<void> upsertBetaTester({required String appVersion}) async {
    if (_telemetryBlocked('upsertBetaTester') || _notReady('upsertBetaTester')) return;
    final deviceId = await getDeviceId();
    final identity = await DeviceChecker.loadDeviceIdentity();
    final profile = await DeviceChecker.loadCachedProfile();

    // Try full upsert (with new device-identity columns).
    // Falls back to minimal upsert if new columns are missing from the DB schema.
    try {
      await _db.from('beta_testers').upsert(
        {
          'device_id': deviceId,
          'platform': Platform.isAndroid ? 'android' : 'ios',
          'app_version': appVersion,
          'opted_in_at': DateTime.now().toUtc().toIso8601String(),
          'device_model': identity['model'],
          'manufacturer': identity['manufacturer'],
          'os_version': identity['os_version'],
          'api_level': int.tryParse(identity['api_level'] ?? '0') ?? 0,
          'cpu_score': profile.cpuScore,
          'refresh_rate': profile.maxRefreshRate,
          'wifi_aware': profile.wifiAwareSupported,
          'device_grade': profile.grade.name,
        },
        onConflict: 'device_id',
      );
      AppLogger.i('Supabase', 'upsertBetaTester OK — device: ${identity['model']}');
    } catch (e) {
      AppLogger.w('Supabase', 'upsertBetaTester (full) failed: $e — retrying minimal');
      // Fallback: send only base columns that always exist
      try {
        await _db.from('beta_testers').upsert(
          {
            'device_id': deviceId,
            'platform': Platform.isAndroid ? 'android' : 'ios',
            'app_version': appVersion,
            'opted_in_at': DateTime.now().toUtc().toIso8601String(),
          },
          onConflict: 'device_id',
        );
        AppLogger.i('Supabase', 'upsertBetaTester minimal OK');
      } catch (e2) {
        AppLogger.w('Supabase', 'upsertBetaTester minimal failed: $e2');
      }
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
    if (_telemetryBlocked('sendCrashReport') || _notReady('sendCrashReport')) return;
    try {
      final deviceId = await getDeviceId();
      final identity = await DeviceChecker.loadDeviceIdentity();
      await _db.from('crash_reports').insert({
        'device_id': deviceId,
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
        'screen': screen,
        'error': error,
        'stack_trace': stackTrace,
        'app_version': appVersion,
        'platform': Platform.isAndroid ? 'android' : 'ios',
        'device_model': identity['model'],
        'os_version': identity['os_version'],
        // created_at handled by DEFAULT now() in DB
      });
    } catch (e) {
      AppLogger.w('Supabase', 'sendCrashReport failed: $e');
    }
  }

  // ── Feedback ──────────────────────────────────────────────────────────────

  /// Returns true on success, false on any error (caller can show failure state).
  static Future<bool> sendFeedback({
    required String message,
    required String appVersion,
    String? sessionId,
    String? contact,
  }) async {
    if (_notReady('sendFeedback')) return false;
    Map<String, dynamic>? payload;
    try {
      final deviceId = await getDeviceId();
      payload = {
        'device_id': deviceId,
        'message': message,
        'app_version': appVersion,
        'platform': Platform.isAndroid ? 'android' : 'ios',
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
        if (contact != null && contact.isNotEmpty) 'contact': contact,
      };
      // A network that connects and never answers must not hang (issue-179).
      await _db.from('feedback').insert(payload).timeout(feedbackTimeout);
      return true;
    } catch (e) {
      // issue-135: offline is not a failure the user should retype for — the
      // message goes to the outbox and uploads on a later flush.
      // The outbox only uploads with telemetry opt-in; without it a queued
      // message would never leave the phone, so it is a failure the user sees.
      if (payload != null &&
          _telemetryOptIn &&
          await _queueIfOffline('sendFeedback', e, PendingWrite(
            table: 'feedback',
            mode: WriteMode.insert,
            payload: payload,
          ))) {
        return true;
      }
      AppLogger.w('Supabase', 'sendFeedback failed: $e');
      return false;
    }
  }

  // ── Join funnel ───────────────────────────────────────────────────────────

  /// Record the outcome of a group-join attempt so the dashboard can see
  /// why joins fail (PostHog gets the same events but is not queryable from
  /// the web app). Fire-and-forget: never throws, never blocks the join flow.
  ///
  /// [result]: 'success' | 'wrong_pin' | 'not_found' | 'full' | 'late_join'
  ///           | 'qr_only' | 'rejected' | 'timeout' | 'no_network'
  /// [latencyMs]: tap-to-outcome duration.
  /// [transport]: 'nan' | 'udp' — only known on success.
  static Future<void> sendJoinAttempt({
    required String eventCode,
    required String method,
    required String result,
    int? latencyMs,
    String? transport,
    String side = 'client',
  }) async {
    if (_telemetryBlocked('sendJoinAttempt') || _notReady('sendJoinAttempt')) return;
    final payload = <String, dynamic>{
      'device_id': await getDeviceId(),
      'event_code': eventCode,
      'method': method,
      'result': result,
      'success': result == 'success',
      'latency_ms': ?latencyMs,
      'transport': ?transport,
      // Omitted for 'client' so inserts keep working before the side-column
      // migration is applied (unknown column would fail the whole insert).
      if (side != 'client') 'side': side,
      'app_version': AppInfo.version,
      'platform': Platform.isAndroid ? 'android' : 'ios',
    };
    try {
      await _db.from('join_attempts').insert(payload);
    } catch (e) {
      await _queueIfOffline('sendJoinAttempt', e, PendingWrite(
        table: 'join_attempts',
        mode: WriteMode.insert,
        payload: payload,
        dedupKey: 'join_attempt_${DateTime.now().microsecondsSinceEpoch}',
      ));
    }
  }

  // ── App sessions ──────────────────────────────────────────────────────────

  /// Insert a new session row when the visualizer opens.
  /// [sessionId] is the PostHog session UUID so both systems can be correlated.
  /// [eventCode] is the org event code when hosting an organised event, null otherwise.
  /// [deviceGrade] is the cached DeviceChecker grade ('low' | 'mid' | 'high').
  /// [hasNativeDsp] is set once the first native DSP frame arrives (may update via updateAppSession).
  static Future<void> insertAppSession({
    required String sessionId,
    required String role,
    required String effect,
    required String paletteColors,
    required String appVersion,
    String? eventCode,
    String? deviceGrade,
    bool? hasNativeDsp,
    String? groupSessionId,
  }) async {
    if (_telemetryBlocked('insertAppSession') || _notReady('insertAppSession')) return;
    final deviceId = await getDeviceId();
    final identity = await DeviceChecker.loadDeviceIdentity();
    final profile = await DeviceChecker.loadCachedProfile();
    final runtime = await DeviceChecker.quickCheck();
    final manufacturer = identity['manufacturer'] ?? '';
    final apiLevel = int.tryParse(identity['api_level'] ?? '') ?? 0;
    final payload = <String, dynamic>{
      'device_id': deviceId,
      'session_id': sessionId,
      'role': role,
      'effect_style': effect,
      'palette': paletteColors,
      'platform': Platform.isAndroid ? 'android' : 'ios',
      'app_version': appVersion,
      // The version string picks the dsp_version_config row AND groups every
      // telemetry aggregate, and it is only as honest as the last pubspec bump.
      // On 2026-09-12 six sessions reported 1.4.9 while running the 1.5.x
      // pipeline, which put a new build's numbers straight into the old build's
      // baseline. The build number is bumped by the release tooling, so it
      // separates them even when the semantic version repeats.
      'app_build': AppInfo.buildNumber,
      if (eventCode != null && eventCode.isNotEmpty) 'event_code': eventCode,
      if (groupSessionId != null && groupSessionId.isNotEmpty)
        'group_session_id': groupSessionId,
      'device_grade': ?deviceGrade,
      'has_native_dsp': ?hasNativeDsp,
      'device_model': identity['model'],
      'os_version': identity['os_version'],
      if (manufacturer.isNotEmpty) 'manufacturer': manufacturer,
      if (apiLevel > 0) 'api_level': apiLevel,
      'cpu_score': profile.cpuScore,
      'refresh_rate': profile.maxRefreshRate,
      'battery_start': runtime.batteryLevel,
    };
    try {
      await _db.from('app_sessions').insert(payload);
    } catch (e) {
      // Schema fallback: if the DB hasn't been migrated to the public-launch
      // columns yet, retry without them so a session still lands. Network
      // errors go straight to the outbox (they retry as-is later).
      if (_isNetworkError(e)) {
        await _queueIfOffline('insertAppSession', e, PendingWrite(
          table: 'app_sessions',
          mode: WriteMode.insert,
          payload: payload,
          dedupKey: 'app_sessions_insert_$sessionId',
        ));
        return;
      }
      AppLogger.w('Supabase',
          'insertAppSession (full) failed: $e — retrying without manufacturer/api_level');
      final fallback = Map<String, dynamic>.from(payload)
        ..remove('manufacturer')
        ..remove('api_level')
        ..remove('app_build')
        ..remove('group_session_id');
      try {
        await _db.from('app_sessions').insert(fallback);
      } catch (e2) {
        await _queueIfOffline('insertAppSession', e2, PendingWrite(
          table: 'app_sessions',
          mode: WriteMode.insert,
          payload: fallback,
          dedupKey: 'app_sessions_insert_$sessionId',
        ));
      }
    }
  }

  /// Kept from the middle of a long log: incidents and anomalies here, plus
  /// every type the logger keeps past its own cap
  /// ([SessionEventLogger.protectedCapEvents] — `beat_sample` and the state
  /// changes; field 1.0.0+151 dropped `calm_on/off`, `bpm_state_change` and
  /// `src_mismatch` here, work/issue-95.md).
  static const Set<String> _protectedEvents = {
    ...SessionEventLogger.protectedCapEvents,
    'error',
    'swap_drought',
    'swap_burst',
    'cadence_drop',
    'bpm_jump',
    'lock_lost',
    'soft_reset',
    'follower_stale',
  };

  /// Downsamples an event list if it exceeds [maxCount].
  ///
  /// Preserves the beginning (session start, initial calibration) and the end
  /// (latest anomalies, session end, recent state). Crucially, high-value
  /// incident and anomaly events anywhere in the middle are never dropped.
  ///
  /// The `events_downsampled` marker carries `kept` — `{type: [kept, total]}`
  /// for every type that lost rows (`swap`, `swap_blocked`, …) — so a reader
  /// can scale a thinned count by total/kept instead of reading it as the
  /// session's real rate. Size: a `beat_sample` row is ~2.75 KB of JSON
  /// (1.0.0+151 field rows), so a 4 h log uploads ~4.4 MB (1440 windows +
  /// ~1200 other rows); the largest `events` that has landed so far is 1.9 MB.
  /// So mid-log `beat_sample` rows are bounded: past [maxMidBeatSamples],
  /// every k-th is kept (~1.1 MB), with a `beat_samples_thinned` marker and the
  /// count in `kept`.
  @visibleForTesting
  static List<Map<String, dynamic>> capEvents(
    List<Map<String, dynamic>> events, {
    int maxCount = 1200,
    int maxMidBeatSamples = 400,
  }) {
    if (events.length <= maxCount) return events;
    final headCount = 200.clamp(0, maxCount ~/ 2);
    final tailCount = maxCount - headCount;
    final midStart = headCount;
    final midEnd = events.length - tailCount;

    // Preserve any protected anomalies/incidents from the middle portion
    final protectedMidEvents = <Map<String, dynamic>>[];
    for (var i = midStart; i < midEnd; i++) {
      final ev = events[i];
      final type = ev['e'] as String?;
      if (type != null && _protectedEvents.contains(type)) {
        protectedMidEvents.add(ev);
      }
    }

    final midSamples =
        protectedMidEvents.where((e) => e['e'] == 'beat_sample').length;
    final every = midSamples > maxMidBeatSamples
        ? (midSamples / maxMidBeatSamples).ceil()
        : 1;
    final keptMid = <Map<String, dynamic>>[];
    var sampleIndex = 0;
    for (final ev in protectedMidEvents) {
      if (ev['e'] == 'beat_sample' && sampleIndex++ % every != 0) continue;
      keptMid.add(ev);
    }
    final keptMidSamples = keptMid.where((e) => e['e'] == 'beat_sample').length;

    // Per-type kept/total for the types the middle cut thinned.
    final total = <String, int>{};
    final dropped = <String, int>{};
    for (var i = 0; i < events.length; i++) {
      final type = events[i]['e'] as String? ?? '?';
      total[type] = (total[type] ?? 0) + 1;
      if (i >= midStart && i < midEnd && !_protectedEvents.contains(type)) {
        dropped[type] = (dropped[type] ?? 0) + 1;
      }
    }
    if (every > 1) {
      dropped['beat_sample'] = midSamples - keptMidSamples;
    }

    final capped = <Map<String, dynamic>>[];
    capped.addAll(events.take(headCount));
    capped.add({
      't': events[headCount]['t'] ?? 0,
      'e': 'events_downsampled',
      'total': events.length,
      'retained': maxCount + keptMid.length,
      'kept': {
        for (final e in dropped.entries)
          e.key: [total[e.key]! - e.value, total[e.key]!],
      },
    });
    if (every > 1) {
      capped.add({
        't': events[headCount]['t'] ?? 0,
        'e': 'beat_samples_thinned',
        'total': midSamples,
        'kept': keptMidSamples,
        'every': every,
      });
    }
    capped.addAll(keptMid);
    capped.addAll(events.skip(events.length - tailCount));
    return capped;
  }

  /// Update the session row when the visualizer closes.
  /// [venueProfile]: calibrated venue loudness ('quiet' | 'moderate' | 'loud').
  /// [hasNativeDsp]: whether native resonant filter bank was available this session.
  /// [events]: flat JSON-serialisable list from [SessionEventLogger.finish] —
  ///           stored as `events jsonb` for post-session graph / replay analysis.
  static Future<void> updateAppSession({
    required String sessionId,
    required int durationS,
    required int peakMembers,
    String? venueProfile,
    bool? hasNativeDsp,
    List<Map<String, dynamic>>? events,
    double? frameP95Ms,
    double? frameDropPct,
    Map<String, dynamic>? report,
    int? audioSampleRate,
    int? audioBufferSize,
    String? audioSource,
    int? telemetryTier,
    List<String>? heavyReasons,
  }) async {
    if (_telemetryBlocked('updateAppSession') ||
        _notReady('updateAppSession') ||
        sessionId.isEmpty) {
      return;
    }

    final upload = await TelemetryUpload.current();
    if (!upload.sendsRaw) {
      // The heavy streams are dropped, so the row must not claim them.
      telemetryTier = 0;
      heavyReasons = null;
    }
    if (!upload.sendsEvents) events = null;

    // Phase 1: Core session metadata update (ended_at, duration_s, report, metrics).
    // Kept strictly lightweight (NO large events blob) so duration and closure
    // are guaranteed to land even on slow/flaky networks or long sessions.
    final corePayload = <String, dynamic>{
      'ended_at': DateTime.now().toUtc().toIso8601String(),
      'duration_s': durationS,
      'peak_members': peakMembers,
      'venue_profile': ?venueProfile,
      'has_native_dsp': ?hasNativeDsp,
      'frame_p95_ms':  ?frameP95Ms,
      'frame_drop_pct': ?frameDropPct,
      if (report != null && report.isNotEmpty) 'report': report,
      'audio_sample_rate': ?audioSampleRate,
      'audio_buffer_size': ?audioBufferSize,
      'audio_source': ?audioSource,
      'telemetry_tier': ?telemetryTier,
      if (heavyReasons != null && heavyReasons.isNotEmpty)
        'heavy_reasons': heavyReasons,
    };

    try {
      await _db.from('app_sessions').update(corePayload).eq('session_id', sessionId);
    } catch (e) {
      if (_isNetworkError(e)) {
        await _queueIfOffline('updateAppSessionCore', e, PendingWrite(
          table: 'app_sessions',
          mode: WriteMode.update,
          payload: corePayload,
          eqColumn: 'session_id',
          eqValue: sessionId,
          dedupKey: 'app_sessions_update_core_$sessionId',
        ));
      } else {
        AppLogger.w('Supabase',
            'updateAppSession (core) failed: $e — retrying without launch columns');
        final fallback = Map<String, dynamic>.from(corePayload)
          ..remove('audio_sample_rate')
          ..remove('audio_buffer_size')
          ..remove('audio_source')
          ..remove('telemetry_tier')
          ..remove('heavy_reasons');
        try {
          await _db.from('app_sessions').update(fallback).eq('session_id', sessionId);
        } catch (e2) {
          await _queueIfOffline('updateAppSessionCoreFallback', e2, PendingWrite(
            table: 'app_sessions',
            mode: WriteMode.update,
            payload: fallback,
            eqColumn: 'session_id',
            eqValue: sessionId,
            dedupKey: 'app_sessions_update_core_$sessionId',
          ));
        }
      }
    }

    // Phase 2: Upload events timeline separately. Capped to prevent payload rejection.
    if (events != null && events.isNotEmpty) {
      final cappedEvents = capEvents(events, maxCount: 1200);
      try {
        await _db.from('app_sessions').update({'events': cappedEvents}).eq('session_id', sessionId);
      } catch (e) {
        if (_isNetworkError(e)) {
          await _queueIfOffline('updateAppSessionEvents', e, PendingWrite(
            table: 'app_sessions',
            mode: WriteMode.update,
            payload: {'events': cappedEvents},
            eqColumn: 'session_id',
            eqValue: sessionId,
            dedupKey: 'app_sessions_events_$sessionId',
          ));
        } else {
          AppLogger.w('Supabase', 'updateAppSession events upload failed: $e');
        }
      }
    }
  }

  /// Mid-session checkpoint: persist elapsed time, peaks, and partial events
  /// without setting [ended_at]. Used by periodic flush so analytics UIs treat
  /// the session as still live until [updateAppSession] runs at close.
  // ── Show log (lib/core/show_log.dart) ───────────────────────────────────
  //
  // Parts go to Storage bucket `show-logs` (anon may INSERT only, never read or
  // overwrite); the per-session index row goes to `show_logs`. Migration:
  // supabase/20260930_show_logs.sql.

  /// One gzipped JSONL part. True when the server has it (a 409 "already
  /// exists" counts: an earlier attempt landed but its answer was lost).
  static Future<bool> uploadShowLogPart(String name, Uint8List gz) async {
    if (_telemetryBlocked('uploadShowLogPart')) return false;
    if (!(await TelemetryUpload.current()).sendsRaw) {
      // true = the recorder deletes the part instead of retrying it forever.
      AppLogger.w('Supabase', 'uploadShowLogPart $name dropped: upload level');
      return true;
    }
    if (_notReady('uploadShowLogPart')) return false;
    try {
      await _db.storage.from('show-logs').uploadBinary(
            name,
            gz,
            fileOptions: const FileOptions(contentType: 'application/gzip', upsert: false),
          );
      return true;
    } on StorageException catch (e) {
      if (e.statusCode == '409' || e.message.contains('already exists')) return true;
      AppLogger.w('Supabase', 'uploadShowLogPart $name failed: ${e.message}');
      return false;
    } catch (e) {
      AppLogger.w('Supabase', 'uploadShowLogPart $name failed: $e');
      return false;
    }
  }

  /// The session's index row: identity of the build, the config and the device,
  /// and how many parts/rows exist. Upserted at every flush.
  static Future<void> upsertShowLog(
    Map<String, dynamic> row, {
    @visibleForTesting Future<void> Function(Map<String, dynamic>)? debugExec,
  }) async {
    if (_telemetryBlocked('upsertShowLog')) return;
    if (!(await TelemetryUpload.current()).sendsRaw) return;
    if (debugExec == null && _notReady('upsertShowLog')) return;
    final sessionId = row['session_id']?.toString() ?? '';
    try {
      if (debugExec != null) {
        await debugExec(row);
      } else {
        await _db.from('show_logs').upsert(row, onConflict: 'session_id');
      }
    } catch (e) {
      final dedup = sessionId.isNotEmpty ? 'show_logs_$sessionId' : null;
      await _queueIfOffline(
        'upsertShowLog',
        e,
        PendingWrite(
          table: 'show_logs',
          mode: WriteMode.upsert,
          payload: Map<String, dynamic>.from(row),
          onConflict: 'session_id',
          dedupKey: dedup,
        ),
      );
    }
  }

  static Future<void> patchAppSessionProgress({
    required String sessionId,
    required int durationS,
    required int peakMembers,
    String? venueProfile,
    bool? hasNativeDsp,
    List<Map<String, dynamic>>? events,
    Map<String, dynamic>? report,
  }) async {
    if (_telemetryBlocked('patchAppSessionProgress') ||
        _notReady('patchAppSessionProgress') ||
        sessionId.isEmpty) {
      return;
    }

    if (!(await TelemetryUpload.current()).sendsEvents) events = null;

    // 1. Heartbeat: duration, membership, venue and partial report.
    // Guaranteed to be lightweight (<1 KB) so progress updates never fail due to payload size.
    final coreProgress = <String, dynamic>{
      'duration_s': durationS,
      'peak_members': peakMembers,
      'venue_profile': ?venueProfile,
      'has_native_dsp': ?hasNativeDsp,
      if (report != null && report.isNotEmpty) 'report': report,
    };
    try {
      await _db.from('app_sessions').update(coreProgress).eq('session_id', sessionId);
    } catch (e) {
      AppLogger.w('Supabase', 'patchAppSessionProgress (core) failed: $e');
    }

    // 2. Events checkpoint: send up to maxCount events.
    if (events != null && events.isNotEmpty) {
      // issue-135: append only the new entries when the server holds a prefix.
      if (telDelta) {
        final sent = _eventsSent[sessionId] ?? 0;
        if (sent == events.length && sent <= 1200) return;
        final offset = eventsDeltaOffset(sent, events.length);
        if (offset != null &&
            await appendSessionEvents(
              sessionId: sessionId,
              events: events,
              offset: offset,
            )) {
          _eventsSent[sessionId] = events.length;
          return;
        }
      }
      final capped = capEvents(events, maxCount: 1200);
      try {
        await _db.from('app_sessions').update({'events': capped}).eq('session_id', sessionId);
        // Only an uncapped write leaves a prefix to append to.
        _eventsSent[sessionId] = events.length <= 1200 ? events.length : 0;
      } catch (e) {
        _eventsSent.remove(sessionId);
        AppLogger.w('Supabase', 'patchAppSessionProgress (events) failed: $e');
      }
    }
  }

  /// Patch the session row with the end-of-session battery / power summary.
  /// [batteryEnd]: last sampled level 0..1. [drainPctHr]: normalised drain rate
  /// (null when the session was too short to be meaningful). [thermalPeak]:
  /// highest thermal state name. [lowPowerMode]: true if low-power was ever seen.
  static Future<void> patchSessionBattery({
    required String sessionId,
    required double batteryEnd,
    double? drainPctHr,
    String? thermalPeak,
    bool lowPowerMode = false,
  }) async {
    if (_telemetryBlocked('patchSessionBattery') ||
        _notReady('patchSessionBattery') ||
        sessionId.isEmpty) {
      return;
    }
    final payload = <String, dynamic>{
      'battery_end': batteryEnd,
      'battery_drain_pct_hr': ?drainPctHr,
      'thermal_peak': ?thermalPeak,
      'low_power_mode': lowPowerMode,
    };
    try {
      await _db.from('app_sessions').update(payload).eq('session_id', sessionId);
    } catch (e) {
      await _queueIfOffline('patchSessionBattery', e, PendingWrite(
        table: 'app_sessions',
        mode: WriteMode.update,
        payload: payload,
        eqColumn: 'session_id',
        eqValue: sessionId,
        dedupKey: 'app_sessions_battery_$sessionId',
      ));
    }
  }

  // ── Beta telemetry ────────────────────────────────────────────────────────

  /// beta_dsp_log row payload. Per-window columns hold `snapshots[offset:]`;
  /// `summary` (jsonb, not appended by the server trigger) always holds the
  /// whole session. With [offset] > 0 the payload carries `flush_offset`, so
  /// the `beta_dsp_log_append_arrays` trigger keeps the first [offset] stored
  /// windows and appends these (issue-135). It only does that on an UPDATE:
  /// an upsert runs the INSERT branch first, which clears `flush_offset`.
  static Map<String, dynamic> betaDspPayload({
    required String sessionId,
    required List<Map<String, dynamic>> snapshots,
    String? role,
    int packetLossCount = 0,
    int totalPackets = 0,
    int offset = 0,
  }) {
    final cols = offset > 0 ? snapshots.sublist(offset) : snapshots;
    return <String, dynamic>{
      'session_id': sessionId,
      't_s':         [for (final s in cols) s['t_s']],
      'bpm':         [for (final s in cols) s['bpm']],
      'bpm_conf':    [for (final s in cols) s['bpm_conf']],
      'is_beat_pct': [for (final s in cols) s['is_beat_pct']],
      'src_nat':     [for (final s in cols) s['src_nat'] ?? 0.0],
      'dart_bpm':    [for (final s in cols) s['dart_bpm'] ?? 0.0],
      'energy':      [for (final s in cols) s['energy']],
      'rms':         [for (final s in cols) s['rms']],
      'bands':       [for (final s in cols) s['bands']],
      'centroid':    [for (final s in cols) s['centroid']],
      'agc_gain':    [for (final s in cols) s['agc_gain']],
      'osf':         [for (final s in cols) s['osf_avg'] ?? 0.0],
      'osf_max':     [for (final s in cols) s['osf_max'] ?? 0.0],
      'silent_pct':  [for (final s in cols) s['silent_pct'] ?? 0.0],
      'rms_db':      [for (final s in cols) s['rms_db'] ?? -60.0],
      'clarity':     [for (final s in cols) s['clarity'] ?? 0.0],
      'bpm_vel_avg': [for (final s in cols) s['bpm_vel_avg'] ?? 0.0],
      'bpm_vel_max': [for (final s in cols) s['bpm_vel_max'] ?? 0.0],
      'freeze_pct':  [for (final s in cols) s['freeze_pct'] ?? 0.0],
      'pulse_conf_avg': [for (final s in cols) s['pulse_conf_avg'] ?? 0.0],
      'locked_pct':  [for (final s in cols) s['locked_pct'] ?? 0.0],
      'drifting_pct':[for (final s in cols) s['drifting_pct'] ?? 0.0],
      'searching_pct':[for (final s in cols) s['searching_pct'] ?? 0.0],
      'steady_pct':   [for (final s in cols) s['steady_pct'] ?? 0.0],
      'buildup_pct':  [for (final s in cols) s['buildup_pct'] ?? 0.0],
      'drop_pct':     [for (final s in cols) s['drop_pct'] ?? 0.0],
      'break_pct':    [for (final s in cols) s['break_pct'] ?? 0.0],
      'swap_count':  [for (final s in cols) s['swap_count'] ?? 0],
      'freeze_escapes': [for (final s in cols) s['freeze_escapes'] ?? 0],
      'kick_refractories': [for (final s in cols) s['kick_refractories'] ?? 0],
      // Network RTT per window (client role; 0 for solo/host). DB column is
      // integer[]; round each window average to an int. Kept out of the
      // fallback levels so older schemas without the column still upsert.
      'latency_ms': [for (final s in cols) (s['latency_ms'] as num?)?.round() ?? 0],
      // Audio-to-visual latency per window (ms): avg + peak (real[]) and sample
      // count (integer[]). Measures perceived swap-lag-behind-beat. Kept out of
      // the fallback levels so older schemas without the columns still upsert.
      'a2v_lat_avg_ms': [for (final s in cols) (s['a2v_lat_avg_ms'] as num?)?.toDouble() ?? 0.0],
      'a2v_lat_max_ms': [for (final s in cols) (s['a2v_lat_max_ms'] as num?)?.toDouble() ?? 0.0],
      'a2v_lat_samples': [for (final s in cols) (s['a2v_lat_samples'] as num?)?.toInt() ?? 0],
      // Battery / thermal per window. battery_pct is real[] (fraction 0..1,
      // null before first sample); thermal is int2[] (0=nominal..3=critical).
      'battery_pct': [for (final s in cols) s['battery_pct']],
      'thermal':     [for (final s in cols) s['thermal'] ?? 0],
      // Phase 6/7: pipeline watchdog + visual-boredom rotation telemetry.
      // If the DB schema lacks these columns the upsert fails and the
      // catch below cascades to the v2 layout (which omits them).
      'pipeline_susp_pct':    [for (final s in cols) s['pipeline_susp_pct'] ?? 0.0],
      'soft_resets':          [for (final s in cols) s['soft_resets'] ?? 0],
      'plugin_frozen_pct':    [for (final s in cols) s['plugin_frozen_pct'] ?? 0.0],
      'boredom_force_events': [for (final s in cols) s['boredom_force_events'] ?? 0],
      'boredom_soft_events':  [for (final s in cols) s['boredom_soft_events'] ?? 0],
      // Per-window frame render metrics (real[]): p95 frame time in ms and
      // dropped-frame fraction 0–1 (>33.3 ms). Kept out of the fallback
      // levels so older schemas without the columns still upsert.
      'frame_p95_ms':   [for (final s in cols) s['frame_p95_ms'] ?? 0.0],
      'frame_drop_pct': [for (final s in cols) s['frame_drop_pct'] ?? 0.0],
      // v1.0.2 channels that were collected per window but never uploaded
      // until v1.2.7: transient-guard rejections, acoustic presence, spectral
      // kick classifier and forced swaps. The webapp reads all four
      // (analysis.ts) — they close the "no telemetry" gaps in the version
      // report. Kept out of the fallback levels so older schemas still upsert.
      'tg_rejects':     [for (final s in cols) (s['tg_rejects'] as num?)?.toInt() ?? 0],
      'presence_avg':   [for (final s in cols) (s['presence_avg'] as num?)?.toDouble() ?? 0.0],
      'bass_ratio_avg': [for (final s in cols) (s['bass_ratio_avg'] as num?)?.toDouble() ?? 0.0],
      'force_swaps':    [for (final s in cols) (s['force_swaps'] as num?)?.toInt() ?? 0],
      // Phase 0: SNR-gate observability (real[]). Lets the webapp plot gate
      // snr/mask/noise-floor/knee-margin and open-rate against rms_db to size
      // the quiet-music gate fix. Kept out of the fallback levels so older
      // schemas without the columns still upsert.
      'gate_snr_avg':         [for (final s in cols) (s['gate_snr_avg'] as num?)?.toDouble() ?? 0.0],
      'gate_mask_avg':        [for (final s in cols) (s['gate_mask_avg'] as num?)?.toDouble() ?? 0.0],
      'gate_nf_avg':          [for (final s in cols) (s['gate_nf_avg'] as num?)?.toDouble() ?? 0.0],
      'gate_knee_margin_avg': [for (final s in cols) (s['gate_knee_margin_avg'] as num?)?.toDouble() ?? 0.0],
      'gate_pass_pct':        [for (final s in cols) (s['gate_pass_pct'] as num?)?.toDouble() ?? 0.0],
      // Native processFrame cost per window (real[], ms/buffer against a
      // 10.667 ms hop). Kept out of the fallback levels so older schemas
      // without the column still upsert.
      'dsp_only_ms':          [for (final s in cols) (s['dsp_only_ms'] as num?)?.toDouble() ?? 0.0],
      // Tempo-bank salience per window, aligned to t_s. It goes in the existing
      // (until now unused) `summary` jsonb rather than three new real[] columns
      // so observing it costs no schema change — and a metric nobody has read
      // yet does not deserve one. Move it to columns if it earns a dashboard.
      'summary': {
        'is_charging': [for (final s in snapshots) (s['is_charging'] as num?)?.toInt() ?? 0],
        'battery_current_ma': [for (final s in snapshots) (s['battery_current_ma'] as num?)?.toDouble() ?? 0.0],
        'battery_temp_c': [for (final s in snapshots) (s['battery_temp_c'] as num?)?.toDouble() ?? 0.0],
        'sal_avg': [for (final s in snapshots) (s['sal_avg'] as num?)?.toDouble() ?? 0.0],
        'sal_p10': [for (final s in snapshots) (s['sal_p10'] as num?)?.toDouble() ?? 0.0],
        'sal_p50': [for (final s in snapshots) (s['sal_p50'] as num?)?.toDouble() ?? 0.0],
        // Swap gaps in beats, same 2-s alignment; sum any five for a 10-s view.
        'gap1': [for (final s in snapshots) (s['gap1'] as num?)?.toInt() ?? 0],
        'gap2': [for (final s in snapshots) (s['gap2'] as num?)?.toInt() ?? 0],
        'gap3': [for (final s in snapshots) (s['gap3'] as num?)?.toInt() ?? 0],
        'gap4': [for (final s in snapshots) (s['gap4'] as num?)?.toInt() ?? 0],
        'gap5p': [for (final s in snapshots) (s['gap5p'] as num?)?.toInt() ?? 0],
        // Withheld swaps per window as `tag:n;tag:n`, same alignment: the gap
        // bins show the hole, this says which gate dug it. Sparse — a window
        // that withheld nothing contributes nothing.
        'blk': [
          for (final s in snapshots)
            if ((s['blk'] as String? ?? '').isNotEmpty) '${s['t_s']}|${s['blk']}',
        ],
        // NativeOctaveGuard latch share per window, aligned to t_s.
        'noct_sus': [for (final s in snapshots) (s['noct_sus'] as num?)?.toDouble() ?? 0.0],
        // Edge events, sparse: only windows that produced one appear, each
        // prefixed with its t_s. A full-length array of mostly-empty strings
        // would be the larger part of the payload.
        //   noct_ev: "<t_s>|<reason>:<nativeBpm>:<dartBpm>"
        //   jump_ev: "<t_s>|<fromBpm>><toBpm>:<suspect 0|1>:<nativeBpm>"
        'noct_ev': [
          for (final s in snapshots)
            if ((s['noct_ev'] as String? ?? '').isNotEmpty) '${s['t_s']}|${s['noct_ev']}',
        ],
        'jump_ev': [
          for (final s in snapshots)
            if ((s['jump_ev'] as String? ?? '').isNotEmpty) '${s['t_s']}|${s['jump_ev']}',
        ],
        // Visual brightness (drawn luminance 0..1) and group sync offset/staleness,
        // aligned to t_s.
        'brt_min': [for (final s in snapshots) (s['brt_min'] as num?)?.toDouble() ?? 0.0],
        'brt_avg': [for (final s in snapshots) (s['brt_avg'] as num?)?.toDouble() ?? 0.0],
        'brt_max': [for (final s in snapshots) (s['brt_max'] as num?)?.toDouble() ?? 0.0],
        'sync_off_ms': [for (final s in snapshots) (s['sync_off_ms'] as num?)?.toDouble() ?? 0.0],
        'sync_stale_pct': [for (final s in snapshots) (s['sync_stale_pct'] as num?)?.toDouble() ?? 0.0],
      },
      'role': ?role,
      if (totalPackets > 0) 'packet_loss': packetLossCount,
      if (totalPackets > 0) 'total_packets': totalPackets,
      if (offset > 0) 'flush_offset': offset,
    };
  }

  /// Upsert DSP time-series into beta_dsp_log as a single row per session.
  /// Column-oriented layout (one array per metric) is far more space-efficient
  /// than one row per 2-second snapshot.
  /// [role]: 'solo' | 'host' | 'client' — lets us compare DSP quality across roles.
  /// [packetLossCount] / [totalPackets]: UDP gap counts, clients only (0 for solo/host).
  static Future<void> sendBetaDspBatch({
    required String sessionId,
    required List<Map<String, dynamic>> snapshots,
    String? role,
    int packetLossCount = 0,
    int totalPackets = 0,
  }) async {
    if (!(await TelemetryUpload.current()).sendsRaw) return;
    if (_telemetryBlocked('sendBetaDspBatch') ||
        _notReady('sendBetaDspBatch') ||
        snapshots.isEmpty) {
      return;
    }
    final fullPayload = betaDspPayload(
      sessionId: sessionId,
      snapshots: snapshots,
      role: role,
      packetLossCount: packetLossCount,
      totalPackets: totalPackets,
    );
    try {
      await _db.from('beta_dsp_log').upsert(fullPayload, onConflict: 'session_id');
      AppLogger.i('Supabase', 'sendBetaDspBatch OK — ${snapshots.length} snapshots');
    } catch (e) {
      // Offline → queue the full-fidelity payload and stop. The fallback ladder
      // below only helps when the server is reachable but a column is missing.
      if (_isNetworkError(e)) {
        await _queueIfOffline('sendBetaDspBatch', e, PendingWrite(
          table: 'beta_dsp_log',
          mode: WriteMode.upsert,
          payload: fullPayload,
          onConflict: 'session_id',
          dedupKey: 'beta_dsp_log_$sessionId',
        ));
        return;
      }
      AppLogger.w('Supabase', 'sendBetaDspBatch (full) failed: $e — retrying without latency_ms');
      // Level-2 fallback: all v2 columns except latency_ms (column may not exist in DB yet).
      // This preserves locked_pct, swap_count, freeze_pct, etc. so the webapp can still
      // show BeatClock/swap-rate charts. Only loses the new per-window latency column.
      try {
        await _db.from('beta_dsp_log').upsert({
          'session_id': sessionId,
          't_s':         [for (final s in snapshots) s['t_s']],
          'bpm':         [for (final s in snapshots) s['bpm']],
          'bpm_conf':    [for (final s in snapshots) s['bpm_conf']],
          'is_beat_pct': [for (final s in snapshots) s['is_beat_pct']],
          'src_nat':     [for (final s in snapshots) s['src_nat'] ?? 0.0],
          'dart_bpm':    [for (final s in snapshots) s['dart_bpm'] ?? 0.0],
          'energy':      [for (final s in snapshots) s['energy']],
          'rms':         [for (final s in snapshots) s['rms']],
          'bands':       [for (final s in snapshots) s['bands']],
          'centroid':    [for (final s in snapshots) s['centroid']],
          'agc_gain':    [for (final s in snapshots) s['agc_gain']],
          'osf':         [for (final s in snapshots) s['osf_avg'] ?? 0.0],
          'osf_max':     [for (final s in snapshots) s['osf_max'] ?? 0.0],
          'silent_pct':  [for (final s in snapshots) s['silent_pct'] ?? 0.0],
          'rms_db':      [for (final s in snapshots) s['rms_db'] ?? -60.0],
      'clarity':     [for (final s in snapshots) s['clarity'] ?? 0.0],
          'bpm_vel_avg': [for (final s in snapshots) s['bpm_vel_avg'] ?? 0.0],
          'bpm_vel_max': [for (final s in snapshots) s['bpm_vel_max'] ?? 0.0],
          'freeze_pct':  [for (final s in snapshots) s['freeze_pct'] ?? 0.0],
          'pulse_conf_avg': [for (final s in snapshots) s['pulse_conf_avg'] ?? 0.0],
          'locked_pct':  [for (final s in snapshots) s['locked_pct'] ?? 0.0],
          'drifting_pct':[for (final s in snapshots) s['drifting_pct'] ?? 0.0],
          'searching_pct':[for (final s in snapshots) s['searching_pct'] ?? 0.0],
          'swap_count':  [for (final s in snapshots) s['swap_count'] ?? 0],
          'freeze_escapes': [for (final s in snapshots) s['freeze_escapes'] ?? 0],
          'kick_refractories': [for (final s in snapshots) s['kick_refractories'] ?? 0],
          'role': ?role,
          if (totalPackets > 0) 'packet_loss': packetLossCount,
          if (totalPackets > 0) 'total_packets': totalPackets,
        }, onConflict: 'session_id');
        AppLogger.i('Supabase', 'sendBetaDspBatch v2 OK (no latency_ms) — ${snapshots.length} snapshots');
      } catch (e2) {
        AppLogger.w('Supabase', 'sendBetaDspBatch v2 failed: $e2 — retrying minimal');
        // Level-3 fallback: only basic columns (v1-compatible schema)
        try {
          await _db.from('beta_dsp_log').upsert({
            'session_id': sessionId,
            't_s':         [for (final s in snapshots) s['t_s']],
            'bpm':         [for (final s in snapshots) s['bpm']],
            'bpm_conf':    [for (final s in snapshots) s['bpm_conf']],
            'is_beat_pct': [for (final s in snapshots) s['is_beat_pct']],
            'src_nat':     [for (final s in snapshots) s['src_nat'] ?? 0.0],
            'dart_bpm':    [for (final s in snapshots) s['dart_bpm'] ?? 0.0],
            'energy':      [for (final s in snapshots) s['energy']],
            'rms':         [for (final s in snapshots) s['rms']],
            'bands':       [for (final s in snapshots) s['bands']],
            'centroid':    [for (final s in snapshots) s['centroid']],
            'agc_gain':    [for (final s in snapshots) s['agc_gain']],
            'role': ?role,
          }, onConflict: 'session_id');
          AppLogger.i('Supabase', 'sendBetaDspBatch minimal OK — ${snapshots.length} snapshots (v1 only)');
        } catch (e3) {
          AppLogger.w('Supabase', 'sendBetaDspBatch all fallbacks failed: $e3');
        }
      }
    }
  }

  /// Upsert per-beat diagnostic data as a single column-oriented row per session.
  ///
  /// Column layout (one array per metric, index-aligned):
  ///   t_s      — seconds since session start
  ///   osf      — onset strength at beat trigger
  ///   bpm_conf — BPM confidence at beat trigger
  ///   bpm      — estimated BPM at beat trigger
  ///   bass     — bass band level (band[1], clamped 0–1)
  ///   treble   — treble band level (band[5])
  ///   bands    — full 6-band spectrum (array-of-arrays stored as jsonb)
  ///   conf_raw — raw native PLL tempo confidence (pre BeatClock fusion)
  ///   bass_raw — unclamped bass band (can exceed 1.0 at loud venues)
  ///
  /// This reduces 300 rows → 1 row per session, matching beta_dsp_log layout.
  /// Returns true when the row actually landed (or was queued to the offline
  /// outbox). A false means every schema fallback was rejected by the server,
  /// so the caller must NOT record the buffer as flushed — otherwise the row
  /// keeps whichever earlier, shorter payload last succeeded. Measured on
  /// session 66ebfcf9 (1.4.8): 5674 beats detected, 1676 dsp snapshots stored,
  /// but beta_beat_events held a single searching-state sample from the first
  /// checkpoint, which the dashboard reads as "no beat data".
  static Future<bool> sendBeatEvents({
    required String sessionId,
    required List<Map<String, dynamic>> events,
  }) async {
    // true = handled, so the caller does not keep the buffer for a retry.
    if (!(await TelemetryUpload.current()).sendsRaw) return true;
    if (_telemetryBlocked('sendBeatEvents') ||
        _notReady('sendBeatEvents') ||
        events.isEmpty) {
      return false;
    }
    // Build payload progressively: try the fullest schema first, fall back on error.
    // Each older fallback simply drops the newest columns so old DB schemas still work.
    final base = <String, dynamic>{
      'session_id': sessionId,
      't_s':        [for (final e in events) e['t_s']],
      'osf':        [for (final e in events) e['osf']],
      'bpm_conf':   [for (final e in events) e['bpm_conf']],
      'bpm':        [for (final e in events) e['bpm']],
      'bass':       [for (final e in events) e['bass']],
      'treble':     [for (final e in events) e['treble']],
      'bands':      [for (final e in events) e['bands']],
    };
    // v1.0.5+: clock state per beat ('L'=locked, 'D'=drifting, 'S'=searching)
    final withClk = <String, dynamic>{
      ...base,
      'section': [for (final e in events) e['section'] ?? 'steady'],
      'clk':     [for (final e in events) e['clk'] ?? 'S'],
    };
    final withSection = <String, dynamic>{
      ...base,
      'section': [for (final e in events) e['section'] ?? 'steady'],
    };
    // v1.2.5+: raw channels — bpm_conf is fused with BeatClock state (0.85 floor
    // when locked) and bass clamps at 1.0, so both degenerate to constants.
    final withRaw = <String, dynamic>{
      ...withClk,
      'conf_raw': [for (final e in events) e['conf_raw'] ?? 0.0],
      'bass_raw': [for (final e in events) e['bass_raw'] ?? 0.0],
    };
    try {
      await _db.from('beta_beat_events').upsert(withRaw, onConflict: 'session_id');
      AppLogger.i('Supabase', 'sendBeatEvents OK — ${events.length} beats → 1 row');
      return true;
    } catch (e) {
      // Offline → queue the full payload and stop (the ladder below is for
      // server-reachable schema drift only).
      if (_isNetworkError(e)) {
        await _queueIfOffline('sendBeatEvents', e, PendingWrite(
          table: 'beta_beat_events',
          mode: WriteMode.upsert,
          payload: withRaw,
          onConflict: 'session_id',
          dedupKey: 'beta_beat_events_$sessionId',
        ));
        return true;
      }
      AppLogger.w('Supabase', 'sendBeatEvents (with raw) failed: $e — retrying without raw channels');
      try {
        await _db.from('beta_beat_events').upsert(withClk, onConflict: 'session_id');
        AppLogger.i('Supabase', 'sendBeatEvents OK (no raw) — ${events.length} beats');
        return true;
      } catch (e2) {
        AppLogger.w('Supabase', 'sendBeatEvents (with clk) failed: $e2 — retrying without clk');
        try {
          await _db.from('beta_beat_events').upsert(withSection, onConflict: 'session_id');
          AppLogger.i('Supabase', 'sendBeatEvents OK (no clk) — ${events.length} beats');
          return true;
        } catch (e3) {
          AppLogger.w('Supabase', 'sendBeatEvents (with section) failed: $e3 — retrying legacy');
          try {
            await _db.from('beta_beat_events').upsert(base, onConflict: 'session_id');
            AppLogger.i('Supabase', 'sendBeatEvents OK (legacy schema) — ${events.length} beats');
            return true;
          } catch (e4) {
            AppLogger.w('Supabase', 'sendBeatEvents failed: $e4');
            return false;
          }
        }
      }
    }
  }

  // ── Delta checkpoints (issue-135, dark `tel_delta_enabled`) ────────────────
  //
  // Every 2-min checkpoint used to re-send the whole session so far: the
  // `events` array (≤1200 entries) and every beta_dsp_log / beta_beat_events
  // window. A 60-min session sends ~15x its final payload, all JSON-encoded
  // on the UI isolate (pg_stat 2026-12-18: UPDATE app_sessions SET events
  // 5,818x at 150 ms mean). With the flag on, a checkpoint sends only what the
  // server does not hold yet. The final end-of-session upload stays a full
  // write, so a lost checkpoint can never survive into the stored session.

  /// Remote flag `tel_delta_enabled` (>= 0.5). Default OFF.
  static bool telDelta = false;

  static void applyTelemetryConfig(Map<String, dynamic> cfg) {
    final v = cfg['tel_delta_enabled'];
    if (v is num) telDelta = v >= 0.5;
  }

  /// beta_beat_events payload for a delta checkpoint: per-beat columns from
  /// `events[offset:]`. `conf_raw` / `bass_raw` are not named by the
  /// server's append trigger, so they would be replaced by the tail — they
  /// carry the whole session instead.
  static Map<String, dynamic> beatEventsDeltaPayload({
    required String sessionId,
    required List<Map<String, dynamic>> events,
    required int offset,
  }) {
    final tail = offset > 0 ? events.sublist(offset) : events;
    return <String, dynamic>{
      'session_id': sessionId,
      't_s':      [for (final e in tail) e['t_s']],
      'osf':      [for (final e in tail) e['osf']],
      'bpm_conf': [for (final e in tail) e['bpm_conf']],
      'bpm':      [for (final e in tail) e['bpm']],
      'bass':     [for (final e in tail) e['bass']],
      'treble':   [for (final e in tail) e['treble']],
      'bands':    [for (final e in tail) e['bands']],
      'section':  [for (final e in tail) e['section'] ?? 'steady'],
      'clk':      [for (final e in tail) e['clk'] ?? 'S'],
      'conf_raw': [for (final e in events) e['conf_raw'] ?? 0.0],
      'bass_raw': [for (final e in events) e['bass_raw'] ?? 0.0],
      if (offset > 0) 'flush_offset': offset,
    };
  }

  /// One delta checkpoint of a column-array row. [offset] 0 writes the row
  /// whole (upsert); above 0 it UPDATEs with `flush_offset`, which the
  /// server's append trigger only honours on an UPDATE. Returns true only when
  /// the server took it — no offline queue (a queued delta would be replaced
  /// by the next one under the same dedup key) and no schema-fallback ladder
  /// (an older layout without `flush_offset` would overwrite the row with the
  /// tail). On false the caller keeps its offset and the next checkpoint
  /// re-sends from there.
  static Future<bool> sendRowDelta({
    required String table,
    required String sessionId,
    required Map<String, dynamic> payload,
    required int offset,
  }) async {
    // false = nothing stored, so the delta offsets stay where they are.
    if (!(await TelemetryUpload.current()).sendsRaw) return false;
    if (_telemetryBlocked('sendRowDelta') || _notReady('sendRowDelta')) {
      return false;
    }
    try {
      if (offset > 0) {
        // An UPDATE that matched no row (row gone, RLS) must not advance the
        // offset over data the server never took.
        final rows = await _db
            .from(table)
            .update(payload)
            .eq('session_id', sessionId)
            .select('session_id');
        return rows.isNotEmpty;
      } else {
        await _db.from(table).upsert(payload, onConflict: 'session_id');
      }
      return true;
    } catch (e) {
      AppLogger.w('Supabase', 'sendRowDelta($table, @$offset) failed: $e');
      return false;
    }
  }

  /// Appends `events[offset:]` to app_sessions.events through the
  /// `append_session_events` RPC, which only appends when the stored array
  /// holds exactly [offset] entries. Returns false on any mismatch or error,
  /// and the caller falls back to a full write.
  static Future<bool> appendSessionEvents({
    required String sessionId,
    required List<Map<String, dynamic>> events,
    required int offset,
  }) async {
    if (_telemetryBlocked('appendSessionEvents') ||
        _notReady('appendSessionEvents')) {
      return false;
    }
    try {
      final r = await _db.rpc('append_session_events', params: {
        'p_session_id': sessionId,
        'p_offset': offset,
        'p_events': events.sublist(offset),
      });
      return r == true;
    } catch (e) {
      AppLogger.w('Supabase', 'appendSessionEvents failed: $e');
      return false;
    }
  }

  /// How many entries of each session's `events` the server is believed to
  /// hold after the last checkpoint. A wrong belief costs one rejected RPC
  /// and a full write, never data: the RPC checks the stored length.
  static final Map<String, int> _eventsSent = {};

  /// Pure decision for the events checkpoint: the offset to append from, or
  /// null for a full write. Above the 1200 cap the stored array is a
  /// head/tail cut of the buffer, not a prefix, so only a full write is right.
  static int? eventsDeltaOffset(int sent, int length, {int cap = 1200}) {
    if (length > cap || sent <= 0 || sent > length) return null;
    return sent;
  }


  /// Insert a post-session quality rating from a beta tester.
  static Future<void> sendSessionRating({
    required String sessionId,
    required int rating,
    String? comment,
  }) async {
    if (_telemetryBlocked('sendSessionRating') || _notReady('sendSessionRating')) return;
    final deviceId = await getDeviceId();
    final payload = <String, dynamic>{
      'session_id': sessionId,
      'device_id': deviceId,
      'rating': rating,
      if (comment != null && comment.isNotEmpty) 'comment': comment,
    };
    try {
      await _db.from('beta_session_ratings').insert(payload);
    } catch (e) {
      await _queueIfOffline('sendSessionRating', e, PendingWrite(
        table: 'beta_session_ratings',
        mode: WriteMode.insert,
        payload: payload,
        dedupKey: 'beta_session_ratings_$sessionId',
      ));
    }
  }

  // ── Organised events ──────────────────────────────────────────────────────

  /// Fetch public metadata of an organised event by its code.
  ///
  /// Uses the hardened `lookup_event_public` RPC so `events.pin` is never
  /// readable by `anon`. Falls back strictly to non-`pin` column projection
  /// only when the RPC does not exist yet on an un-migrated backend (`PGRST202`).
  static Future<Map<String, dynamic>?> fetchEvent(String code) async {
    final override = debugFetchEventOverride;
    if (override != null) return override(code.toUpperCase());
    final upper = code.toUpperCase();
    try {
      final res = await _db
          .rpc('lookup_event_public', params: {'p_code': upper})
          .timeout(const Duration(seconds: 6));
      if (res is List) {
        if (res.isEmpty) return null;
        return Map<String, dynamic>.from(res.first as Map);
      }
      if (res is Map) {
        return res.isEmpty ? null : Map<String, dynamic>.from(res);
      }
      return null;
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202') rethrow;
      return await _db
          .from('events')
          .select(
            'code,name,icon,description,starts_at,ends_at,venue,city,genre,'
            'lineup,notices,is_locked,max_guests,created_at',
          )
          .eq('code', upper)
          .maybeSingle()
          .timeout(const Duration(seconds: 6));
    }
  }

  /// Verify an organised-event PIN server-side via `verify_event_pin` RPC so
  /// plaintext PINs never leave the database.
  static Future<bool> verifyEventPin(String code, String pin) async {
    if (_notReady('verifyEventPin')) return false;
    try {
      final res = await _db
          .rpc('verify_event_pin', params: {'p_code': code.toUpperCase(), 'p_pin': pin})
          .timeout(const Duration(seconds: 6));
      return res == true;
    } catch (e) {
      AppLogger.w('Supabase', 'verifyEventPin failed: $e');
      return false;
    }
  }

  // ── Remote config ─────────────────────────────────────────────────────────

  /// Fetch all remote_config rows as a flat Map. An empty map means the server
  /// answered with no rows; null means the fetch failed (the caller keeps what
  /// it has). Retries transient network failures (e.g. DNS not yet resolved
  /// right after launch) with a short backoff so a flaky cold-start network
  /// doesn't drop remote config for the whole session. Non-network errors
  /// (permission/schema) fail at once.
  static Future<Map<String, dynamic>?> tryFetchRemoteConfig() async {
    const maxAttempts = 3;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final rows = await _db
            .from('remote_config')
            .select()
            .timeout(const Duration(seconds: 5));
        return {for (final row in rows) row['key'] as String: row['value']};
      } catch (e) {
        final retriable = _isNetworkError(e) && attempt < maxAttempts;
        AppLogger.w('Supabase',
            'tryFetchRemoteConfig failed (attempt $attempt/$maxAttempts): $e'
            '${retriable ? ' — retrying' : ''}');
        if (!retriable) return null;
        await Future<void>.delayed(Duration(seconds: attempt));
      }
    }
    return null;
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

import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'logger.dart';
import 'device/device_checker.dart';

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
  static SupabaseClient get _db => Supabase.instance.client;

  /// True when Supabase was successfully initialized with credentials.
  /// False when the app was launched without --dart-define-from-file.
  static bool get isInitialized => _initialized;

  // ── Init ──────────────────────────────────────────────────────────────────

  static Future<void> init() async {
    if (_url.isEmpty || _anonKey.isEmpty) {
      // Credentials not injected — launched without --dart-define-from-file=dart_defines/dev.json
      // All telemetry is silently disabled. App functions normally.
      AppLogger.w('Supabase', 'Not initialized — SUPABASE_URL/KEY missing. '
          'Run with: --dart-define-from-file=dart_defines/dev.json');
      return;
    }
    await Supabase.initialize(url: _url, anonKey: _anonKey);
    _initialized = true;
    AppLogger.i('Supabase', 'Initialized OK → ${_url.substring(0, 30)}...');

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
      'dsp_version_config',
      'events',
      'feedback',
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

  /// Guard helper — logs a warning and returns true when Supabase is not ready.
  static bool _notReady(String method) {
    if (!_initialized) {
      AppLogger.w('Supabase', '$method skipped — not initialized (missing dart-defines)');
      return true;
    }
    return false;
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

  // ── DSP version config ────────────────────────────────────────────────────

  /// Upsert static DSP parameter values for the current app version.
  ///
  /// One row per app version — idempotent, safe to call every session start.
  /// The webapp joins dsp_version_config ↔ app_sessions on app_version to
  /// show beat-quality trends across builds.
  static Future<void> upsertDspVersionConfig({
    required String appVersion,
    // AdaptiveBeatThreshold
    required double threshBase,
    required double threshNudge,
    required double threshMin,
    required double threshMax,
    required double threshBadMax,
    required double threshBadMin,
    required int    threshWindowN,
    // BeatDetector
    required double bpmRangeMin,
    required double bpmRangeMax,
    required double bpmSmoothing,
    required double bpmDecayDefault,
    required int    bpmMaxMissed,
    required double phaseSnapWin,
    required double phaseCorrection,
    // BeatClock
    double? bcBpmMin,
    double? bcBpmMax,
    double? bcBlendLocked,
    double? bcBlendDrifting,
    double? bcBlendSearching,
    double? bcSteerLocked,
    double? bcSteerDrifting,
    double? bcSteerSearching,
    double? bcCorrLocked,
    double? bcCorrDrifting,
    double? bcCorrSearching,
    double? bcOnsetThreshLocked,
    double? bcOnsetThreshDrifting,
    double? bcOnsetThreshSearching,
    double? bcRefractoryPct,
    int?    bcMissLocked,
    int?    bcMissDrifting,
    int?    bcConfirmDrifting,
    int?    bcConfirmSearching,
    double? bcConfirmOnset,
    double? bcVelocityAlpha,
    // SwapEffect — basic
    int?    seFreezeEscapeMs,
    int?    seKickRefractoryMs,
    double? seGapFloorSearching,
    double? seGapFloorLocked,
    double? seBeatGapMult,
    double? seKickBoostMax,
    double? seWarmupConfThresh,
    double? sePulseConfThresh,
    double? seFlywheelHigh,
    double? seFlywheelLow,
    // SwapEffect — strong-beat bypass
    double? seStrongOsf,
    double? seStrongConf,
    double? seStrongSubBass,
    double? seStrongMinGap,
    // SwapEffect — groove follower
    double? seGrooveEnabled,
    double? seGrooveIntensityScale,
    double? seGrooveMinStability,
    // SwapEffect — presence damping + freeze energy gate
    double? sePresenceDampThresh,
    double? sePresenceDampScale,
    double? seFreezeEscapeEnergy,
    // SignalMemory
    double? smMaxVariance,
    double? smMinConfMean,
  }) async {
    if (_notReady('upsertDspVersionConfig') || appVersion.isEmpty) return;
    try {
      await _db.from('dsp_version_config').upsert(
        {
          'app_version':        appVersion,
          'thresh_base':        threshBase,
          'thresh_nudge':       threshNudge,
          'thresh_min':         threshMin,
          'thresh_max':         threshMax,
          'thresh_bad_max_pct': threshBadMax,
          'thresh_bad_min_pct': threshBadMin,
          'thresh_window_n':    threshWindowN,
          'bpm_range_min':      bpmRangeMin,
          'bpm_range_max':      bpmRangeMax,
          'bpm_smoothing':      bpmSmoothing,
          'bpm_decay_default':  bpmDecayDefault,
          'bpm_max_missed':     bpmMaxMissed,
          'phase_snap_win':     phaseSnapWin,
          'phase_correction':   phaseCorrection,
          // BeatClock
          'bc_bpm_min':              ?bcBpmMin,
          'bc_bpm_max':              ?bcBpmMax,
          'bc_blend_locked':         ?bcBlendLocked,
          'bc_blend_drifting':       ?bcBlendDrifting,
          'bc_blend_searching':      ?bcBlendSearching,
          'bc_steer_locked':         ?bcSteerLocked,
          'bc_steer_drifting':       ?bcSteerDrifting,
          'bc_steer_searching':      ?bcSteerSearching,
          'bc_corr_locked':          ?bcCorrLocked,
          'bc_corr_drifting':        ?bcCorrDrifting,
          'bc_corr_searching':       ?bcCorrSearching,
          'bc_onset_thresh_locked':  ?bcOnsetThreshLocked,
          'bc_onset_thresh_drifting':?bcOnsetThreshDrifting,
          'bc_onset_thresh_searching':?bcOnsetThreshSearching,
          'bc_refractory_pct':       ?bcRefractoryPct,
          'bc_miss_locked':          ?bcMissLocked,
          'bc_miss_drifting':        ?bcMissDrifting,
          'bc_confirm_drifting':     ?bcConfirmDrifting,
          'bc_confirm_searching':    ?bcConfirmSearching,
          'bc_confirm_onset':        ?bcConfirmOnset,
          'bc_velocity_alpha':       ?bcVelocityAlpha,
          // SwapEffect
          'se_freeze_escape_ms':     ?seFreezeEscapeMs,
          'se_kick_refractory_ms':   ?seKickRefractoryMs,
          'se_gap_floor_searching':  ?seGapFloorSearching,
          'se_gap_floor_locked':     ?seGapFloorLocked,
          'se_beat_gap_mult':        ?seBeatGapMult,
          'se_kick_boost_max':       ?seKickBoostMax,
          'se_warmup_conf_thresh':   ?seWarmupConfThresh,
          'se_pulse_conf_thresh':    ?sePulseConfThresh,
          'se_flywheel_high':        ?seFlywheelHigh,
          'se_flywheel_low':         ?seFlywheelLow,
          // SwapEffect — strong-beat bypass
          'se_strong_osf':           ?seStrongOsf,
          'se_strong_conf':          ?seStrongConf,
          'se_strong_sub_bass':      ?seStrongSubBass,
          'se_strong_min_gap':       ?seStrongMinGap,
          // SwapEffect — groove follower
          'se_groove_enabled':            ?seGrooveEnabled,
          'se_groove_intensity_scale':    ?seGrooveIntensityScale,
          'se_groove_min_stability':      ?seGrooveMinStability,
          // SwapEffect — presence damping + freeze energy gate
          'se_presence_damp_thresh':  ?sePresenceDampThresh,
          'se_presence_damp_scale':   ?sePresenceDampScale,
          'se_freeze_escape_energy':  ?seFreezeEscapeEnergy,
          // SignalMemory
          'sm_max_variance':         ?smMaxVariance,
          'sm_min_conf_mean':        ?smMinConfMean,
        },
        onConflict: 'app_version',
      );
      AppLogger.i('Supabase', 'upsertDspVersionConfig OK — v$appVersion');
    } catch (e) {
      AppLogger.w('Supabase', 'upsertDspVersionConfig failed: $e');
    }
  }

  /// Fetch the DSP config override row for [appVersion].
  ///
  /// Returns null if the row does not exist (app uses hard-coded defaults),
  /// or if Supabase is unreachable. Non-null means the webapp has published
  /// tuned values for this build and the caller should apply them.
  static Future<Map<String, dynamic>?> fetchDspVersionConfig(String appVersion) async {
    if (_notReady('fetchDspVersionConfig') || appVersion.isEmpty) return null;
    try {
      final rows = await _db
          .from('dsp_version_config')
          .select(
            'thresh_base,bpm_range_min,bpm_range_max,bpm_smoothing,bpm_decay_default,'
            'bpm_max_missed,phase_snap_win,phase_correction,'
            // BeatClock
            'bc_bpm_min,bc_bpm_max,'
            'bc_blend_locked,bc_blend_drifting,bc_blend_searching,'
            'bc_steer_locked,bc_steer_drifting,bc_steer_searching,'
            'bc_corr_locked,bc_corr_drifting,bc_corr_searching,'
            'bc_onset_thresh_locked,bc_onset_thresh_drifting,bc_onset_thresh_searching,'
            'bc_refractory_pct,'
            'bc_miss_locked,bc_miss_drifting,bc_confirm_drifting,bc_confirm_searching,'
            'bc_confirm_onset,bc_velocity_alpha,'
            // SwapEffect — basic
            'se_freeze_escape_ms,se_kick_refractory_ms,'
            'se_gap_floor_searching,se_gap_floor_locked,'
            'se_beat_gap_mult,se_kick_boost_max,'
            'se_warmup_conf_thresh,se_pulse_conf_thresh,'
            'se_flywheel_high,se_flywheel_low,'
            // SwapEffect — strong-beat bypass (previously not fetched)
            'se_strong_osf,se_strong_conf,se_strong_sub_bass,se_strong_min_gap,'
            // SwapEffect — groove follower (previously not fetched)
            'se_groove_enabled,se_groove_intensity_scale,se_groove_min_stability,'
            // SwapEffect — presence damping + freeze energy gate (previously not fetched)
            'se_presence_damp_thresh,se_presence_damp_scale,se_freeze_escape_energy,'
            // SignalMemory
            'sm_max_variance,sm_min_conf_mean',
          )
          .eq('app_version', appVersion)
          .limit(1);
      if (rows.isNotEmpty) return Map<String, dynamic>.from(rows.first);
      return null;
    } catch (e) {
      AppLogger.w('Supabase', 'fetchDspVersionConfig failed: $e');
      return null;
    }
  }

  // ── Beta testers ──────────────────────────────────────────────────────────

  /// Call when user opts in to the beta improvement programme.
  static Future<void> upsertBetaTester({required String appVersion}) async {
    if (_notReady('upsertBetaTester')) return;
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
    if (_notReady('sendCrashReport')) return;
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
    try {
      final deviceId = await getDeviceId();
      await _db.from('feedback').insert({
        'device_id': deviceId,
        'message': message,
        'app_version': appVersion,
        'platform': Platform.isAndroid ? 'android' : 'ios',
        if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
        if (contact != null && contact.isNotEmpty) 'contact': contact,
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
  }) async {
    if (_notReady('insertAppSession')) return;
    try {
      final deviceId = await getDeviceId();
      final identity = await DeviceChecker.loadDeviceIdentity();
      final profile = await DeviceChecker.loadCachedProfile();
      await _db.from('app_sessions').insert({
        'device_id': deviceId,
        'session_id': sessionId,
        'role': role,
        'effect_style': effect,
        'palette': paletteColors,
        'platform': Platform.isAndroid ? 'android' : 'ios',
        'app_version': appVersion,
        if (eventCode != null && eventCode.isNotEmpty) 'event_code': eventCode,
        'device_grade': ?deviceGrade,
        'has_native_dsp': ?hasNativeDsp,
        'device_model': identity['model'],
        'os_version': identity['os_version'],
        'cpu_score': profile.cpuScore,
        'refresh_rate': profile.maxRefreshRate,
      });
    } catch (e) {
      AppLogger.w('Supabase', 'insertAppSession failed: $e');
    }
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
  }) async {
    if (_notReady('updateAppSession') || sessionId.isEmpty) return;
    try {
      await _db.from('app_sessions').update({
        'ended_at': DateTime.now().toUtc().toIso8601String(),
        'duration_s': durationS,
        'peak_members': peakMembers,
        'venue_profile': ?venueProfile,
        'has_native_dsp': ?hasNativeDsp,
        if (events != null && events.isNotEmpty) 'events': events,
        'frame_p95_ms':  ?frameP95Ms,
        'frame_drop_pct': ?frameDropPct,
        if (report != null && report.isNotEmpty) 'report': report,
      }).eq('session_id', sessionId);
    } catch (e) {
      AppLogger.w('Supabase', 'updateAppSession failed: $e');
    }
  }

  /// Mid-session checkpoint: persist elapsed time, peaks, and partial events
  /// without setting [ended_at]. Used by periodic flush so analytics UIs treat
  /// the session as still live until [updateAppSession] runs at close.
  static Future<void> patchAppSessionProgress({
    required String sessionId,
    required int durationS,
    required int peakMembers,
    String? venueProfile,
    bool? hasNativeDsp,
    List<Map<String, dynamic>>? events,
  }) async {
    if (_notReady('patchAppSessionProgress') || sessionId.isEmpty) return;
    try {
      await _db.from('app_sessions').update({
        'duration_s': durationS,
        'peak_members': peakMembers,
        'venue_profile': ?venueProfile,
        'has_native_dsp': ?hasNativeDsp,
        if (events != null && events.isNotEmpty) 'events': events,
      }).eq('session_id', sessionId);
    } catch (e) {
      AppLogger.w('Supabase', 'patchAppSessionProgress failed: $e');
    }
  }

  // ── Beta telemetry ────────────────────────────────────────────────────────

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
    if (_notReady('sendBetaDspBatch') || snapshots.isEmpty) return;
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
        'osf':         [for (final s in snapshots) s['osf_avg'] ?? 0.0],
        'osf_max':     [for (final s in snapshots) s['osf_max'] ?? 0.0],
        'silent_pct':  [for (final s in snapshots) s['silent_pct'] ?? 0.0],
        'rms_db':      [for (final s in snapshots) s['rms_db'] ?? -60.0],
        'bpm_vel_avg': [for (final s in snapshots) s['bpm_vel_avg'] ?? 0.0],
        'bpm_vel_max': [for (final s in snapshots) s['bpm_vel_max'] ?? 0.0],
        'freeze_pct':  [for (final s in snapshots) s['freeze_pct'] ?? 0.0],
        'pulse_conf_avg': [for (final s in snapshots) s['pulse_conf_avg'] ?? 0.0],
        'locked_pct':  [for (final s in snapshots) s['locked_pct'] ?? 0.0],
        'drifting_pct':[for (final s in snapshots) s['drifting_pct'] ?? 0.0],
        'searching_pct':[for (final s in snapshots) s['searching_pct'] ?? 0.0],
        'steady_pct':   [for (final s in snapshots) s['steady_pct'] ?? 0.0],
        'buildup_pct':  [for (final s in snapshots) s['buildup_pct'] ?? 0.0],
        'drop_pct':     [for (final s in snapshots) s['drop_pct'] ?? 0.0],
        'break_pct':    [for (final s in snapshots) s['break_pct'] ?? 0.0],
        'swap_count':  [for (final s in snapshots) s['swap_count'] ?? 0],
        'freeze_escapes': [for (final s in snapshots) s['freeze_escapes'] ?? 0],
        'kick_refractories': [for (final s in snapshots) s['kick_refractories'] ?? 0],
        // latency_ms intentionally omitted: DB column is typed `integer` (not
        // `integer[]`) so sending an array causes a 22P02 type error.
        // Network RTT for client role is 0 for all solo/host sessions.
        // A2V latency is captured in a2v_lat_avg_ms / a2v_lat_max_ms.
        // TODO: migrate DB column to integer[] to restore per-snapshot granularity.
        // Phase 6/7: pipeline watchdog + visual-boredom rotation telemetry.
        // If the DB schema lacks these columns the upsert fails and the
        // catch below cascades to the v2 layout (which omits them).
        'pipeline_susp_pct':    [for (final s in snapshots) s['pipeline_susp_pct'] ?? 0.0],
        'soft_resets':          [for (final s in snapshots) s['soft_resets'] ?? 0],
        'plugin_frozen_pct':    [for (final s in snapshots) s['plugin_frozen_pct'] ?? 0.0],
        'boredom_force_events': [for (final s in snapshots) s['boredom_force_events'] ?? 0],
        'boredom_soft_events':  [for (final s in snapshots) s['boredom_soft_events'] ?? 0],
        'role': ?role,
        if (totalPackets > 0) 'packet_loss': packetLossCount,
        if (totalPackets > 0) 'total_packets': totalPackets,
      }, onConflict: 'session_id');
      AppLogger.i('Supabase', 'sendBetaDspBatch OK — ${snapshots.length} snapshots');
    } catch (e) {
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
          'energy':      [for (final s in snapshots) s['energy']],
          'rms':         [for (final s in snapshots) s['rms']],
          'bands':       [for (final s in snapshots) s['bands']],
          'centroid':    [for (final s in snapshots) s['centroid']],
          'agc_gain':    [for (final s in snapshots) s['agc_gain']],
          'osf':         [for (final s in snapshots) s['osf_avg'] ?? 0.0],
          'osf_max':     [for (final s in snapshots) s['osf_max'] ?? 0.0],
          'silent_pct':  [for (final s in snapshots) s['silent_pct'] ?? 0.0],
          'rms_db':      [for (final s in snapshots) s['rms_db'] ?? -60.0],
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
  ///   bass     — bass band level (band[1])
  ///   treble   — treble band level (band[5])
  ///   bands    — full 6-band spectrum (array-of-arrays stored as jsonb)
  ///
  /// This reduces 300 rows → 1 row per session, matching beta_dsp_log layout.
  static Future<void> sendBeatEvents({
    required String sessionId,
    required List<Map<String, dynamic>> events,
  }) async {
    if (_notReady('sendBeatEvents') || events.isEmpty) return;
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
    try {
      await _db.from('beta_beat_events').upsert(withClk, onConflict: 'session_id');
      AppLogger.i('Supabase', 'sendBeatEvents OK — ${events.length} beats → 1 row');
    } catch (e) {
      AppLogger.w('Supabase', 'sendBeatEvents (with clk) failed: $e — retrying without clk');
      try {
        await _db.from('beta_beat_events').upsert(withSection, onConflict: 'session_id');
        AppLogger.i('Supabase', 'sendBeatEvents OK (no clk) — ${events.length} beats');
      } catch (e2) {
        AppLogger.w('Supabase', 'sendBeatEvents (with section) failed: $e2 — retrying legacy');
        try {
          await _db.from('beta_beat_events').upsert(base, onConflict: 'session_id');
          AppLogger.i('Supabase', 'sendBeatEvents OK (legacy schema) — ${events.length} beats');
        } catch (e3) {
          AppLogger.w('Supabase', 'sendBeatEvents failed: $e3');
        }
      }
    }
  }

  /// Insert a post-session quality rating from a beta tester.
  static Future<void> sendSessionRating({
    required String sessionId,
    required int rating,
    String? comment,
  }) async {
    if (_notReady('sendSessionRating')) return;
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

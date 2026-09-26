import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'app_info.dart';
import 'dsp_config_v2.dart';
import 'logger.dart';
import 'supabase_outbox.dart';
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
    await Supabase.initialize(url: _url, anonKey: _anonKey);
    _initialized = true;
    AppLogger.i('Supabase', 'Initialized OK → ${_url.substring(0, 30)}...');

    // Replay any session telemetry that was queued offline on a previous run.
    // Fire-and-forget; never blocks startup. Stops itself if still offline.
    unawaited(flushOutbox());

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

  /// Guard helper — logs a warning and returns true when Supabase is not ready.
  static bool _notReady(String method) {
    if (!_initialized) {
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
  /// a no-op when the queue is empty or Supabase is not initialized.
  static Future<void> flushOutbox() async {
    if (!_initialized) return;
    await SupabaseOutbox.flush(_execPending, _isNetworkError);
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
    // SP1 — clarity gating + device normalizer
    double? clarEnabled,
    double? clarHighClarity,
    double? clarGridTrustMin,
    double? clarGridTrustDecayMs,
    double? clarQuietSnr,
    double? clarLoudSnr,
    double? dtnEnabled,
    double? dtnOsfPercentile,
    double? dtnOsfFloor,
    // SP2 — group shared-grid kill switch
    double? gridSyncEnabled,
    // Quick-wins 2026-06-22 — on-beat window rollback + native gate + min-gap + freeze-escape gate
    double? aaPulseWinHi,
    double? aaPulseWinMid,
    double? aaPulseWinLo,
    double? aaNativeGateEnabled,
    double? aaNativeGateConf,
    double? aaNativeGateClarity,
    double? seMinGapEnabled,
    double? seMinGapMs,
    double? seFreezeEscapeGated,
    double? seFreezeEscapeClarityMin,
    // Textural novelty 2026-06-29 — beat-less segment-length swap path
    double? seTexturalNoveltyEnabled,
    double? txMinHoldMs,
    double? txMaxHoldMs,
    double? txRing,
    double? txPeakK,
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
          // SP1 — clarity gating + device normalizer
          'clar_enabled':             ?clarEnabled,
          'clar_high_clarity':        ?clarHighClarity,
          'clar_grid_trust_min':      ?clarGridTrustMin,
          'clar_grid_trust_decay_ms': ?clarGridTrustDecayMs,
          'clar_quiet_snr':           ?clarQuietSnr,
          'clar_loud_snr':            ?clarLoudSnr,
          'dtn_enabled':              ?dtnEnabled,
          'dtn_osf_percentile':       ?dtnOsfPercentile,
          'dtn_osf_floor':            ?dtnOsfFloor,
          // SP2 — group shared-grid kill switch
          'grid_sync_enabled':        ?gridSyncEnabled,
          // Quick-wins 2026-06-22
          'aa_pulse_win_hi':            ?aaPulseWinHi,
          'aa_pulse_win_mid':           ?aaPulseWinMid,
          'aa_pulse_win_lo':            ?aaPulseWinLo,
          'aa_native_gate_enabled':     ?aaNativeGateEnabled,
          'aa_native_gate_conf':        ?aaNativeGateConf,
          'aa_native_gate_clarity':     ?aaNativeGateClarity,
          'se_min_gap_enabled':         ?seMinGapEnabled,
          'se_min_gap_ms':              ?seMinGapMs,
          'se_freeze_escape_gated':     ?seFreezeEscapeGated,
          'se_freeze_escape_clarity_min':?seFreezeEscapeClarityMin,
          // Textural novelty 2026-06-29
          'se_textural_novelty_enabled':?seTexturalNoveltyEnabled,
          'tx_min_hold_ms':             ?txMinHoldMs,
          'tx_max_hold_ms':             ?txMaxHoldMs,
          'tx_ring':                    ?txRing,
          'tx_peak_k':                  ?txPeakK,
        },
        onConflict: 'app_version',
        // Insert-only. Several columns in this map (bpm_range_min/max since
        // 2026-07-30) are ALSO live remote-tunable keys, so an updating upsert
        // silently reverts fleet tuning to compile-time defaults on every
        // session start — it did exactly that to bpm_range_min on 1.4.7.
        ignoreDuplicates: true,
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
          .limit(1);
      if (rows.isNotEmpty) return Map<String, dynamic>.from(rows.first);
      return null;
    } catch (e) {
      AppLogger.w('Supabase', 'fetchDspVersionConfig failed: $e');
      return null;
    }
  }

  static const String _dspConfigLkgKey = 'dsp_config_lkg_v1';

  /// Fetch the v2 JSONB config overrides (`dsp_config` table).
  ///
  /// Row selection (schema/semver/rollout gates) is pure logic in
  /// [DspConfigV2.selectParams]. This method only does I/O plus the
  /// last-known-good cache:
  /// * fetch OK + row applies  → apply params, save them as LKG;
  /// * fetch OK + nothing applies → apply nothing AND clear LKG, so a
  ///   server-side rollback (active=false) also sticks offline afterwards;
  /// * fetch failed/timeout → fall back to LKG (offline-first).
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
        appVersion: appVersion,
        deviceId: deviceId,
      );
      final prefs = await SharedPreferences.getInstance();
      if (params != null) {
        await prefs.setString(_dspConfigLkgKey, jsonEncode(params));
      } else {
        await prefs.remove(_dspConfigLkgKey);
      }
      return params;
    } catch (e) {
      AppLogger.w('Supabase', 'fetchDspConfigV2 failed: $e — trying LKG cache');
      try {
        final raw =
            (await SharedPreferences.getInstance()).getString(_dspConfigLkgKey);
        if (raw == null) return null;
        final decoded = jsonDecode(raw);
        return decoded is Map<String, dynamic> ? decoded : null;
      } catch (_) {
        return null;
      }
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
    if (_notReady('sendJoinAttempt')) return;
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
  }) async {
    if (_notReady('insertAppSession')) return;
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
        ..remove('app_build');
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
    if (_notReady('updateAppSession') || sessionId.isEmpty) return;
    final payload = <String, dynamic>{
      'ended_at': DateTime.now().toUtc().toIso8601String(),
      'duration_s': durationS,
      'peak_members': peakMembers,
      'venue_profile': ?venueProfile,
      'has_native_dsp': ?hasNativeDsp,
      if (events != null && events.isNotEmpty) 'events': events,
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
      await _db.from('app_sessions').update(payload).eq('session_id', sessionId);
    } catch (e) {
      // Schema fallback: if the DB is still on the pre-launch schema, strip
      // the new columns and retry so the ended_at / report / events still
      // land. Network errors bypass the retry and go straight to the outbox.
      if (_isNetworkError(e)) {
        await _queueIfOffline('updateAppSession', e, PendingWrite(
          table: 'app_sessions',
          mode: WriteMode.update,
          payload: payload,
          eqColumn: 'session_id',
          eqValue: sessionId,
          dedupKey: 'app_sessions_update_$sessionId',
        ));
        return;
      }
      AppLogger.w('Supabase',
          'updateAppSession (full) failed: $e — retrying without launch columns');
      final fallback = Map<String, dynamic>.from(payload)
        ..remove('audio_sample_rate')
        ..remove('audio_buffer_size')
        ..remove('audio_source')
        ..remove('telemetry_tier')
        ..remove('heavy_reasons');
      try {
        await _db.from('app_sessions').update(fallback).eq('session_id', sessionId);
      } catch (e2) {
        await _queueIfOffline('updateAppSession', e2, PendingWrite(
          table: 'app_sessions',
          mode: WriteMode.update,
          payload: fallback,
          eqColumn: 'session_id',
          eqValue: sessionId,
          dedupKey: 'app_sessions_update_$sessionId',
        ));
      }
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
    Map<String, dynamic>? report,
  }) async {
    if (_notReady('patchAppSessionProgress') || sessionId.isEmpty) return;
    try {
      await _db.from('app_sessions').update({
        'duration_s': durationS,
        'peak_members': peakMembers,
        'venue_profile': ?venueProfile,
        'has_native_dsp': ?hasNativeDsp,
        if (events != null && events.isNotEmpty) 'events': events,
        // Partial checkpoint report ("partial": true). Long sessions killed
        // mid-play used to end with report = null; the final report written
        // by updateAppSession on clean exit overwrites this.
        'report': ?report,
      }).eq('session_id', sessionId);
    } catch (e) {
      AppLogger.w('Supabase', 'patchAppSessionProgress failed: $e');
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
    if (_notReady('patchSessionBattery') || sessionId.isEmpty) return;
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
    final fullPayload = <String, dynamic>{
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
      'steady_pct':   [for (final s in snapshots) s['steady_pct'] ?? 0.0],
      'buildup_pct':  [for (final s in snapshots) s['buildup_pct'] ?? 0.0],
      'drop_pct':     [for (final s in snapshots) s['drop_pct'] ?? 0.0],
      'break_pct':    [for (final s in snapshots) s['break_pct'] ?? 0.0],
      'swap_count':  [for (final s in snapshots) s['swap_count'] ?? 0],
      'freeze_escapes': [for (final s in snapshots) s['freeze_escapes'] ?? 0],
      'kick_refractories': [for (final s in snapshots) s['kick_refractories'] ?? 0],
      // Network RTT per window (client role; 0 for solo/host). DB column is
      // integer[]; round each window average to an int. Kept out of the
      // fallback levels so older schemas without the column still upsert.
      'latency_ms': [for (final s in snapshots) (s['latency_ms'] as num?)?.round() ?? 0],
      // Audio-to-visual latency per window (ms): avg + peak (real[]) and sample
      // count (integer[]). Measures perceived swap-lag-behind-beat. Kept out of
      // the fallback levels so older schemas without the columns still upsert.
      'a2v_lat_avg_ms': [for (final s in snapshots) (s['a2v_lat_avg_ms'] as num?)?.toDouble() ?? 0.0],
      'a2v_lat_max_ms': [for (final s in snapshots) (s['a2v_lat_max_ms'] as num?)?.toDouble() ?? 0.0],
      'a2v_lat_samples': [for (final s in snapshots) (s['a2v_lat_samples'] as num?)?.toInt() ?? 0],
      // Battery / thermal per window. battery_pct is real[] (fraction 0..1,
      // null before first sample); thermal is int2[] (0=nominal..3=critical).
      'battery_pct': [for (final s in snapshots) s['battery_pct']],
      'thermal':     [for (final s in snapshots) s['thermal'] ?? 0],
      // Phase 6/7: pipeline watchdog + visual-boredom rotation telemetry.
      // If the DB schema lacks these columns the upsert fails and the
      // catch below cascades to the v2 layout (which omits them).
      'pipeline_susp_pct':    [for (final s in snapshots) s['pipeline_susp_pct'] ?? 0.0],
      'soft_resets':          [for (final s in snapshots) s['soft_resets'] ?? 0],
      'plugin_frozen_pct':    [for (final s in snapshots) s['plugin_frozen_pct'] ?? 0.0],
      'boredom_force_events': [for (final s in snapshots) s['boredom_force_events'] ?? 0],
      'boredom_soft_events':  [for (final s in snapshots) s['boredom_soft_events'] ?? 0],
      // Per-window frame render metrics (real[]): p95 frame time in ms and
      // dropped-frame fraction 0–1 (>33.3 ms). Kept out of the fallback
      // levels so older schemas without the columns still upsert.
      'frame_p95_ms':   [for (final s in snapshots) s['frame_p95_ms'] ?? 0.0],
      'frame_drop_pct': [for (final s in snapshots) s['frame_drop_pct'] ?? 0.0],
      // v1.0.2 channels that were collected per window but never uploaded
      // until v1.2.7: transient-guard rejections, acoustic presence, spectral
      // kick classifier and forced swaps. The webapp reads all four
      // (analysis.ts) — they close the "no telemetry" gaps in the version
      // report. Kept out of the fallback levels so older schemas still upsert.
      'tg_rejects':     [for (final s in snapshots) (s['tg_rejects'] as num?)?.toInt() ?? 0],
      'presence_avg':   [for (final s in snapshots) (s['presence_avg'] as num?)?.toDouble() ?? 0.0],
      'bass_ratio_avg': [for (final s in snapshots) (s['bass_ratio_avg'] as num?)?.toDouble() ?? 0.0],
      'force_swaps':    [for (final s in snapshots) (s['force_swaps'] as num?)?.toInt() ?? 0],
      // Phase 0: SNR-gate observability (real[]). Lets the webapp plot gate
      // snr/mask/noise-floor/knee-margin and open-rate against rms_db to size
      // the quiet-music gate fix. Kept out of the fallback levels so older
      // schemas without the columns still upsert.
      'gate_snr_avg':         [for (final s in snapshots) (s['gate_snr_avg'] as num?)?.toDouble() ?? 0.0],
      'gate_mask_avg':        [for (final s in snapshots) (s['gate_mask_avg'] as num?)?.toDouble() ?? 0.0],
      'gate_nf_avg':          [for (final s in snapshots) (s['gate_nf_avg'] as num?)?.toDouble() ?? 0.0],
      'gate_knee_margin_avg': [for (final s in snapshots) (s['gate_knee_margin_avg'] as num?)?.toDouble() ?? 0.0],
      'gate_pass_pct':        [for (final s in snapshots) (s['gate_pass_pct'] as num?)?.toDouble() ?? 0.0],
      // Native processFrame cost per window (real[], ms/buffer against a
      // 10.667 ms hop). Kept out of the fallback levels so older schemas
      // without the column still upsert.
      'dsp_only_ms':          [for (final s in snapshots) (s['dsp_only_ms'] as num?)?.toDouble() ?? 0.0],
      // Tempo-bank salience per window, aligned to t_s. It goes in the existing
      // (until now unused) `summary` jsonb rather than three new real[] columns
      // so observing it costs no schema change — and a metric nobody has read
      // yet does not deserve one. Move it to columns if it earns a dashboard.
      'summary': {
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
      },
      'role': ?role,
      if (totalPackets > 0) 'packet_loss': packetLossCount,
      if (totalPackets > 0) 'total_packets': totalPackets,
    };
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
    if (_notReady('sendBeatEvents') || events.isEmpty) return false;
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

  /// Insert a post-session quality rating from a beta tester.
  static Future<void> sendSessionRating({
    required String sessionId,
    required int rating,
    String? comment,
  }) async {
    if (_notReady('sendSessionRating')) return;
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
  /// Returns empty map on network error (fail open). Retries transient network
  /// failures (e.g. DNS not yet resolved right after launch) a few times with a
  /// short backoff so a flaky cold-start network doesn't drop remote config for
  /// the whole session. Non-network errors (permission/schema) fail open at once.
  static Future<Map<String, dynamic>> fetchRemoteConfig() async {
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
            'fetchRemoteConfig failed (attempt $attempt/$maxAttempts): $e'
            '${retriable ? ' — retrying' : ''}');
        if (!retriable) return {};
        await Future<void>.delayed(Duration(seconds: attempt));
      }
    }
    return {};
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

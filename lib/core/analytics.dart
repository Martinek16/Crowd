import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'package:uuid/uuid.dart';

/// PostHog analytics — only events that appear in our dashboards.
///
/// All methods are no-ops in debug builds or when user has not opted in.
/// Call [init] once in main(), [startSession] when visualizer opens,
/// [endSession] when it closes.
abstract final class Analytics {
  // Credentials injected at build time via --dart-define-from-file=dart_defines/dev.json
  // Never hardcode values here — see dart_defines/dev.example.json for the required keys.
  static String get _apiKey => const String.fromEnvironment('POSTHOG_KEY');
  static const _host = 'https://eu.i.posthog.com';

  static bool _optedIn = false;
  static String _sessionId = '';
  static const _uuid = Uuid();

  /// Test seams allowing unit tests to verify SDK opt-in/out/reset calls
  /// without platform channels.
  @visibleForTesting
  static Future<void> Function()? debugOptInHook;

  @visibleForTesting
  static Future<void> Function()? debugOptOutHook;

  @visibleForTesting
  static Future<void> Function()? debugResetHook;

  /// Current opt-in status mirrored locally alongside the PostHog SDK.
  static bool get isOptedIn => _optedIn;

  /// Returns the current session ID (empty string if no active session).
  /// Use this to attach a session ID to crash reports.
  static String get currentSessionId => _sessionId;

  // ---------------------------------------------------------------------------
  // Init & session
  // ---------------------------------------------------------------------------

  static Future<void> init({bool optIn = false}) async {
    _optedIn = optIn;
    if (_apiKey.isEmpty) return; // No key injected — analytics disabled silently.
    final config = PostHogConfig(_apiKey)
      ..host = _host
      ..debug = false
      ..captureApplicationLifecycleEvents = optIn
      ..optOut = kDebugMode || !optIn;
    await Posthog().setup(config);
  }

  /// Sync both local guard and the PostHog SDK opt-in/opt-out state so
  /// disabling telemetry stops automatic observers and queued uploads cleanly.
  static void setOptIn(bool value) {
    _optedIn = value;
    if (value) {
      if (debugOptInHook != null) {
        unawaited(_safeCall(debugOptInHook!));
      } else if (!kDebugMode) {
        unawaited(_safeCall(() => Posthog().enable()));
      }
    } else {
      _sessionId = '';
      if (debugOptOutHook != null) {
        unawaited(_safeCall(debugOptOutHook!));
      } else if (!kDebugMode) {
        unawaited(_safeCall(() => Posthog().disable()));
      }
    }
  }

  /// Wipe PostHog device identity and force opt-out (used for GDPR deletion).
  static Future<void> resetIdentity() async {
    _optedIn = false;
    _sessionId = '';
    if (debugResetHook != null) {
      await _safeCall(debugResetHook!);
    } else if (!kDebugMode) {
      await _safeCall(() => Posthog().reset());
    }
    if (debugOptOutHook != null) {
      await _safeCall(debugOptOutHook!);
    } else if (!kDebugMode) {
      await _safeCall(() => Posthog().disable());
    }
  }

  static Future<void> _safeCall(Future<void> Function() fn) async {
    try {
      await fn();
    } catch (_) {}
  }

  /// Identify an organizer user by their username.
  /// Call after [setOptIn(true)] so the SDK is ready to send.
  static Future<void> identifyUser(String userId) async {
    if (kDebugMode || !_optedIn) return;
    try {
      await Posthog().identify(userId: userId);
    } catch (_) {}
  }

  /// Call when the visualizer opens. Returns the generated session ID.
  static String startSession() {
    _sessionId = _uuid.v4();
    return _sessionId;
  }

  /// Call when the visualizer disposes.
  static void endSession() => _sessionId = '';

  // ---------------------------------------------------------------------------
  // Low-level capture
  // ---------------------------------------------------------------------------

  static void capture(String event, {Map<String, Object>? properties}) {
    if (kDebugMode || !_optedIn) return;
    final props = <String, Object>{
      if (_sessionId.isNotEmpty) 'session_id': _sessionId,
      ...?properties,
    };
    try {
      Posthog()
          .capture(eventName: event, properties: props)
          .catchError((_) {});
    } catch (_) {}
  }

  static void screen(String screenName) {
    if (kDebugMode || !_optedIn) return;
    try {
      Posthog().screen(screenName: screenName).catchError((_) {});
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Session (User Behavior — Session behavior)
  // ---------------------------------------------------------------------------

  /// Fire when visualizer opens. PostHog auto-adds geoIP from IP address.
  static void sessionStarted() => capture('session_started');

  /// Fire when visualizer closes.
  /// [peakDeviceCount] = 1 for solo, >1 for group.
  /// [effect]: final effect style used.
  /// [paletteColors]: final palette as hex e.g. '#FF6F61,#008080'.
  /// [stylesUsed]: all effect styles used during the session.
  /// [role]: 'solo' | 'host' | 'client'
  static void sessionEnded({
    required double durationMinutes,
    required int peakDeviceCount,
    required String effect,
    required String paletteColors,
    required List<String> stylesUsed,
    required String role,
  }) {
    capture('session_ended', properties: {
      'duration_minutes': durationMinutes,
      'peak_device_count': peakDeviceCount,
      'effect': effect,
      'palette_colors': paletteColors,
      'styles_used': stylesUsed.join(','),
      'role': role,
    });
  }

  static void appBackgrounded({required bool wasInGroup}) =>
      capture('app_backgrounded', properties: {'was_in_group': wasInGroup});

  /// Fire when the diagnostic banner surfaces a non-OK audio status to the user.
  /// [status]: 'silent' | 'backend_failed' | 'permission_denied' |
  /// 'permission_permanently_denied'. Field telemetry uses this to measure
  /// real-world frequency of each failure mode (e.g. how often the mic is
  /// occupied by another app).
  static void audioStatusShown(String status) =>
      capture('audio_status_shown', properties: {'status': status});

  // ---------------------------------------------------------------------------
  // Visualizations (User Behavior — Vizualizacije & Palete)
  // ---------------------------------------------------------------------------

  /// Fire once when the user commits to starting the visualizer.
  /// [effect]: 'basic' | 'pulse' | 'flow' | 'flash'
  /// [paletteColors]: comma-separated hex values e.g. '#FF6F61,#008080'
  /// [role]: 'solo' | 'host' | 'client'
  static void setupCompleted({
    required String effect,
    required String paletteColors,
    required String role,
  }) {
    capture('setup_completed', properties: {
      'effect': effect,
      'palette_colors': paletteColors,
      'role': role,
    });
  }

  static void visualizationDuration({
    required String style,
    required int durationSeconds,
  }) {
    capture('visualization_duration', properties: {
      'style': style,
      'duration_seconds': durationSeconds,
    });
  }

  // ---------------------------------------------------------------------------
  // Group Mode (User Behavior — Group Sync)
  // ---------------------------------------------------------------------------

  /// [method]: 'qr' | 'nearby' | 'code'
  ///   qr      = user scanned QR code
  ///   nearby  = user tapped a discovered room (NAN/mDNS)
  ///   code    = user typed event code manually
  static void groupJoinAttempted({required String method}) =>
      capture('group_join_attempted', properties: {'method': method});

  static void groupJoinSuccess() => capture('group_join_success');

  /// [reason]: 'wrong_pin' | 'not_found' | 'full' | 'timeout' | 'unknown'
  static void groupJoinFailed({required String reason}) =>
      capture('group_join_failed', properties: {'reason': reason});

  /// Fire when host starts broadcasting (group sync session begins).
  static void groupSyncStarted() => capture('group_sync_started');

  static void groupSyncEnded({required int peakDeviceCount}) =>
      capture('group_sync_ended', properties: {
        'peak_device_count': peakDeviceCount,
      });

  /// [reason]: 'manual' | 'disconnect' | 'background'
  static void deviceLeftGroup({required String reason}) =>
      capture('device_left_group', properties: {'reason': reason});

  /// Fired by the HOST when it rejects an incoming join request.
  /// [reason]: 'wrong_pin' | 'wrong_code' | 'qr_only' | 'full' | 'late_join'
  static void groupJoinRejected({required String reason}) =>
      capture('group_join_rejected', properties: {'reason': reason});

  /// Fired once when the group transport is established.
  /// [mode]: 'nan' | 'udp' | 'nan_udp' | 'hotspot' | 'ble_peripheral'
  /// Host fires on startHost(); client fires after JOIN_ACK received.
  static void groupNetworkMode({required String mode}) =>
      capture('group_network_mode', properties: {'mode': mode});

  // ---------------------------------------------------------------------------
  // Onboarding & Lifecycle (User Behavior — Tehnično & Onboarding)
  // ---------------------------------------------------------------------------

  static void appFirstOpen({
    required String osVersion,
    required String deviceModel,
    required String appVersion,
  }) {
    capture('app_first_open', properties: {
      'os_version': osVersion,
      'device_model': deviceModel,
      'app_version': appVersion,
    });
  }

  /// [permission]: 'microphone' | 'camera' | 'nearby_devices' | 'location'
  static void permissionsRequested({
    required String permission,
    required bool granted,
  }) {
    capture('permissions_requested', properties: {
      'permission': permission,
      'granted': granted,
    });
  }

  static void appCrashed({
    required String screen,
    required String errorMessage,
  }) {
    capture('app_crashed', properties: {
      'screen': screen,
      'error_message': errorMessage,
    });
  }

  // ---------------------------------------------------------------------------
  // Audio (User Behavior — Tehnično, throttled to 30s in visualizer_screen)
  // ---------------------------------------------------------------------------

  /// [intensity]: 'low' | 'medium' | 'high'
  static void beatDetected({
    required double bpmEstimate,
    required String intensity,
  }) {
    capture('beat_detected', properties: {
      'bpm_estimate': bpmEstimate,
      'intensity': intensity,
    });
  }

  // ---------------------------------------------------------------------------
  // Ads (Advertising dashboard)
  // ---------------------------------------------------------------------------

  static final Map<String, DateTime> _adImpressionTimes = {};

  /// [adType]: 'splash' | 'color_takeover' | 'between_songs'
  static void adImpression({
    required String adId,
    required String adType,
    required String advertiserCity,
    required String eventName,
  }) {
    _adImpressionTimes[adId] = DateTime.now();
    capture('ad_impression', properties: {
      'ad_id': adId,
      'ad_type': adType,
      'advertiser_city': advertiserCity,
      'event_name': eventName,
    });
  }

  /// [dismissedBy]: 'user' | 'timeout'
  static void adDismissed({
    required String adId,
    required String dismissedBy,
  }) {
    final impressionTime = _adImpressionTimes.remove(adId);
    final secondsVisible = impressionTime != null
        ? DateTime.now().difference(impressionTime).inSeconds
        : 0;
    capture('ad_dismissed', properties: {
      'ad_id': adId,
      'seconds_visible': secondsVisible,
      'dismissed_by': dismissedBy,
    });
  }

  static void adReceived({
    required String adId,
    required int deliveryLatencyMs,
  }) {
    capture('ad_received', properties: {
      'ad_id': adId,
      'delivery_latency_ms': deliveryLatencyMs,
    });
  }

  // ---------------------------------------------------------------------------
  // Visualizer — mid-session changes
  // ---------------------------------------------------------------------------

  /// Fire when the user switches effect style during an active session.
  /// [from] / [to]: effect names e.g. 'pulse', 'flow', 'flash', 'basic'.
  static void effectChanged({required String from, required String to}) =>
      capture('effect_changed', properties: {'from': from, 'to': to});

  /// Fire when the user picks a different palette from the setup screen.
  /// [palette]: palette name e.g. 'energy', 'ocean', 'custom'.
  static void paletteChanged({required String palette}) =>
      capture('palette_changed', properties: {'palette': palette});

  /// Fire when the setup/settings screen is opened — funnel entry point.
  static void setupViewed() => capture('setup_viewed');

  // ---------------------------------------------------------------------------
  // Onboarding
  // ---------------------------------------------------------------------------

  /// Fire when the user taps "Yes" on the beta analytics opt-in prompt.
  static void betaPromptAccepted() => capture('beta_prompt_accepted');

  // ---------------------------------------------------------------------------
  // Org events
  // ---------------------------------------------------------------------------

  /// Fire when an organizer creates a new org event.
  /// [eventName]: the event/show name; [maxGuests]: capacity set by organizer.
  static void orgEventCreated({
    required String eventName,
    required int maxGuests,
  }) {
    capture('org_event_created', properties: {
      'event_name': eventName,
      'max_guests': maxGuests,
    });
  }

  /// Fire when an organizer starts hosting an org event session.
  static void orgEventHostingStarted({required String eventName}) =>
      capture('org_event_hosting_started', properties: {
        'event_name': eventName,
      });
}

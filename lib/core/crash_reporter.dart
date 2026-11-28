import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app_info.dart';

/// Opt-in crash and ANR reporting via Sentry (EU).
///
/// Initialization and reporting are gated on explicit `analytics_opt_in`
/// consent AND release builds (`!kDebugMode`), with `sendDefaultPii = false`.
/// Disabling consent closes the SDK immediately so no further events leave the
/// device.
abstract final class CrashReporter {
  static String get _envDsn => const String.fromEnvironment('SENTRY_DSN');

  static bool _optedIn = false;
  static bool _initialized = false;
  static String _role = 'solo';
  static Future<void>? _initInFlight;

  @visibleForTesting
  static bool? debugIsReleaseOverride;

  @visibleForTesting
  static String? debugDsnOverride;

  @visibleForTesting
  static Future<void> Function(String dsn)? debugInitHook;

  @visibleForTesting
  static Future<void> Function()? debugCloseHook;

  @visibleForTesting
  static Future<void> Function(
    Object error,
    StackTrace? stack,
    Map<String, String> tags,
  )? debugCaptureHook;

  static bool get isOptedIn => _optedIn;
  static bool get isInitialized => _initialized;
  static String get currentRole => _role;

  static bool get _isRelease => debugIsReleaseOverride ?? !kDebugMode;
  static String get _dsn => debugDsnOverride ?? _envDsn;

  @visibleForTesting
  static void resetForTest() {
    _optedIn = false;
    _initialized = false;
    _role = 'solo';
    _initInFlight = null;
    debugIsReleaseOverride = null;
    debugDsnOverride = null;
    debugInitHook = null;
    debugCloseHook = null;
    debugCaptureHook = null;
  }

  /// Initialize Sentry when [optIn] is true in a release build with a DSN.
  /// Safe to call multiple times; never throws.
  static Future<void> init({required bool optIn}) async {
    _optedIn = optIn;
    if (!optIn || !_isRelease || _dsn.isEmpty) return;
    if (_initialized) return;
    if (_initInFlight != null) {
      await _initInFlight;
      return;
    }

    final future = _doInit(_dsn);
    _initInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_initInFlight, future)) {
        _initInFlight = null;
      }
    }
  }

  /// Configures Sentry options for release privacy and removes duplicate
  /// Dart/Flutter error integrations so `main.dart._reportCrash` remains the
  /// single rebuild-flood-guarded funnel while native crashes and ANRs stay on.
  @visibleForTesting
  static void configureOptions(
    SentryFlutterOptions options, {
    required String dsn,
  }) {
    options.dsn = dsn;
    options.release = '${AppInfo.version}+${AppInfo.buildNumber}';
    options.dist = AppInfo.gitSha;
    options.sendDefaultPii = false;
    options.anrEnabled = true;
    options.enableNativeCrashHandling = true;
    options.tracesSampleRate = 0.0;
    options.beforeSend = (event, hint) => _optedIn ? event : null;

    final duplicateFlutterHooks = options.integrations
        .where(
          (i) =>
              i is OnErrorIntegration ||
              i.runtimeType.toString() == 'FlutterErrorIntegration',
        )
        .toList();
    duplicateFlutterHooks.forEach(options.removeIntegration);
  }

  static Future<void> _doInit(String dsn) async {
    try {
      if (debugInitHook != null) {
        await debugInitHook!(dsn);
        _initialized = _optedIn;
        return;
      }
      await SentryFlutter.init((options) => configureOptions(options, dsn: dsn));
      if (!_optedIn) {
        await Sentry.close();
        _initialized = false;
        return;
      }
      _initialized = true;
      await Sentry.configureScope((scope) async {
        await scope.setTag('git_sha', AppInfo.gitSha);
        await scope.setTag('app_version', AppInfo.version);
        await scope.setTag('app_build', AppInfo.buildNumber);
        await scope.setTag('role', _role);
      });
    } catch (_) {
      _initialized = false;
    }
  }

  /// Dynamically sync opt-in state. Opting out closes Sentry immediately.
  static Future<void> setOptIn(bool value) async {
    _optedIn = value;
    if (!value) {
      if (_initInFlight != null) {
        try {
          await _initInFlight;
        } catch (_) {}
      }
      if (!_initialized) return;
      _initialized = false;
      try {
        if (debugCloseHook != null) {
          await debugCloseHook!();
        } else {
          await Sentry.close();
        }
      } catch (_) {}
      return;
    }

    if (!_initialized) {
      await init(optIn: true);
    }
  }

  /// Update the current session role (`solo`, `host`, `guest`) without PII.
  static void setRole(String role) {
    _role = role;
    if (!_initialized || !_optedIn || debugInitHook != null) return;
    try {
      Sentry.configureScope((scope) {
        scope.setTag('role', _role);
      });
    } catch (_) {}
  }

  /// Capture a Dart exception or Flutter error when opted in and active.
  static Future<void> captureException(
    Object error,
    StackTrace? stack, {
    String? screen,
    String? sessionId,
  }) async {
    if (!_optedIn || !_initialized) return;
    final tags = <String, String>{
      'git_sha': AppInfo.gitSha,
      'app_version': AppInfo.version,
      'app_build': AppInfo.buildNumber,
      'role': _role,
      if (screen != null && screen.isNotEmpty) 'screen': screen,
      if (sessionId != null && sessionId.isNotEmpty) 'session_id': sessionId,
    };
    try {
      if (debugCaptureHook != null) {
        await debugCaptureHook!(error, stack, tags);
        return;
      }
      await Sentry.captureException(
        error,
        stackTrace: stack,
        withScope: (scope) {
          tags.forEach(scope.setTag);
        },
      );
    } catch (_) {}
  }
}

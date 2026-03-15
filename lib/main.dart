import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app/app.dart';
import 'app/di.dart' show sharedPreferencesProvider, analyticsOptInProvider;
import 'core/logger.dart';
import 'core/analytics.dart';
import 'core/app_info.dart';
import 'core/supabase_service.dart';
import 'features/settings/group_settings_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Re-entrancy guard: prevents Analytics.appCrashed() from recursively
  // triggering itself if PostHog throws synchronously inside an error handler.
  var reportingError = false;

  // Enable comprehensive error handling BEFORE anything else
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    if (!reportingError) {
      reportingError = true;
      final screen = details.context?.toDescription() ?? 'flutter';
      final errorMsg = details.exception.toString();
      Analytics.appCrashed(screen: screen, errorMessage: errorMsg);
      SupabaseService.sendCrashReport(
        screen: screen,
        error: errorMsg,
        stackTrace: details.stack?.toString() ?? '',
        appVersion: AppInfo.version,
        sessionId: Analytics.currentSessionId,
      );
      reportingError = false;
    }
    if (kDebugMode) {
      AppLogger.e('Flutter', 'Error: ${details.exception}', details.exception, details.stack);
    }
  };

  // Set error widget builder
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Material(
      color: Colors.red.shade900,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, color: Colors.white, size: 48),
              const SizedBox(height: 16),
              const Text(
                'An error occurred',
                style: TextStyle(color: Colors.white, fontSize: 18),
              ),
              const SizedBox(height: 8),
              Text(
                details.exception.toString(),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  };

  // Handle platform errors
  PlatformDispatcher.instance.onError = (error, stack) {
    if (!reportingError) {
      reportingError = true;
      final errorMsg = error.toString();
      Analytics.appCrashed(screen: 'platform', errorMessage: errorMsg);
      SupabaseService.sendCrashReport(
        screen: 'platform',
        error: errorMsg,
        stackTrace: stack.toString(),
        appVersion: AppInfo.version,
        sessionId: Analytics.currentSessionId,
      );
      reportingError = false;
    }
    if (kDebugMode) {
      AppLogger.e('Platform', 'Error: $error', error, stack);
    }
    return true;
  };

  // Load app version info (used in analytics and UI)
  await AppInfo.init();

  // Initialize SharedPreferences before app starts
  final prefs = await SharedPreferences.getInstance();

  // Initialize Supabase (crash reports, feedback, remote config, beta testers)
  await SupabaseService.init();

  // Initialize analytics — enabled only if user opted in to beta programme
  final analyticsOptIn = prefs.getBool('analytics_opt_in') ?? false;
  await Analytics.init(optIn: analyticsOptIn);

  // Clear any group session config left over from a previous run.
  // Without this, opening Setup after a cold restart would show stale
  // event name / PIN / max-guests from the last session.
  GroupSettingsScreen.pendingSession = null;

  // Run the app with Riverpod + SharedPreferences override
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        analyticsOptInProvider.overrideWith((ref) => analyticsOptIn),
      ],
      child: const CrowdApp(),
    ),
  );
}

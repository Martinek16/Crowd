import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app/app.dart';
import 'common/app_state.dart';
import 'features/home/widgets/hero_background.dart';
import 'app/di.dart'
    show
        sharedPreferencesProvider,
        analyticsOptInProvider,
        readMergedCachedRemoteConfig;
import 'common/crowd_error_surface.dart';
import 'core/logger.dart';
import 'core/analytics.dart';
import 'core/app_health_diagnostics.dart';
import 'core/app_info.dart';
import 'core/crash_reporter.dart';
import 'core/device/device_avatar.dart';
import 'core/beta_telemetry_service.dart';
import 'core/device_param_store.dart';
import 'core/dsp_learner.dart';
import 'core/local_notifications_service.dart';
import 'core/supabase_service.dart';

// Re-entrancy guard at file scope so all three error handlers (Flutter,
// platform, and the runZonedGuarded handler below) share the same flag.
bool _reportingError = false;

// Errors already reported this process. An exception thrown inside a build()
// repeats on every rebuild (tens per second); without this each repeat was a
// separate crash_reports insert and analytics event.
final Set<String> _reportedErrors = {};
const int _maxCrashReports = 20;

void _reportCrash(String screen, Object error, StackTrace? stack) {
  if (_reportingError) return;
  final errorMsg = error.toString();
  if (_reportedErrors.length >= _maxCrashReports ||
      !_reportedErrors.add(errorMsg)) {
    return;
  }
  _reportingError = true;
  try {
    BetaTelemetryService.markCrash(); // forces heavy telemetry tier for the session
    Analytics.appCrashed(screen: screen, errorMessage: errorMsg);
    unawaited(
      CrashReporter.captureException(
        error,
        stack,
        screen: screen,
        sessionId: Analytics.currentSessionId,
      ),
    );
    SupabaseService.sendCrashReport(
      screen: screen,
      error: errorMsg,
      stackTrace: stack?.toString() ?? '',
      appVersion: AppInfo.version,
      sessionId: Analytics.currentSessionId,
    );
  } finally {
    _reportingError = false;
  }
}

/// The fonts bundled under `assets/fonts`, each with its copyright line.
const _bundledFonts = [
  (
    'Geist',
    'Copyright 2024 The Geist Project Authors (https://github.com/vercel/geist-font)',
  ),
  (
    'JetBrainsMono',
    'Copyright 2020 The JetBrains Mono Project Authors (https://github.com/JetBrains/JetBrainsMono)',
  ),
];

/// The bundled fonts ship under the SIL Open Font License, which asks for its
/// text to travel with the font. Flutter's licence page collects packages, not
/// assets, so the fonts are registered by hand.
void _registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/licenses/OFL.txt');
    for (final (font, copyright) in _bundledFonts) {
      yield LicenseEntryWithLineBreaks([font], '$copyright\n\n$ofl');
    }
  });
}

/// BeatML is our build of Beat This! Live (CPJKU, MIT); the MIT licence asks for
/// its text to travel with the model.
void _registerModelLicence() {
  LicenseRegistry.addLicense(() async* {
    final mit = await rootBundle.loadString('assets/licenses/BeatML.txt');
    yield LicenseEntryWithLineBreaks(['BeatML (Beat This! Live)'], mit);
  });
}

void main() {
  // runZonedGuarded catches async errors that escape Flutter's own zone
  // (e.g. an uncaught Future.error inside a callback). FlutterError.onError
  // and PlatformDispatcher.onError below cover synchronous + framework errors.
  runZonedGuarded<Future<void>>(_bootstrap, (error, stack) {
    _reportCrash('zone', error, stack);
    if (kDebugMode) {
      AppLogger.e('Zone', 'Uncaught async error: $error', error, stack);
    }
  });
}

Future<void> _bootstrap() async {
  AppHealthDiagnostics.instance.markAppStart();
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  widgetsBinding.addTimingsCallback((timings) {
    final diag = AppHealthDiagnostics.instance;
    for (final t in timings) {
      diag.recordUiFrameMs(t.totalSpan.inMicroseconds / 1000.0);
    }
  });
  _registerFontLicences();
  _registerModelLicence();
  // Keep native splash visible until startup work completes
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  // Enable comprehensive error handling BEFORE anything else
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    final screen = details.context?.toDescription() ?? 'flutter';
    _reportCrash(screen, details.exception, details.stack);
    if (kDebugMode) {
      AppLogger.e(
        'Flutter',
        'Error: ${details.exception}',
        details.exception,
        details.stack,
      );
    }
  };

  // Set calm matte Warm Signal error surface.
  ErrorWidget.builder = (FlutterErrorDetails details) =>
      CrowdErrorSurface(details: details);

  // Handle platform errors
  PlatformDispatcher.instance.onError = (error, stack) {
    _reportCrash('platform', error, stack);
    if (kDebugMode) {
      AppLogger.e('Platform', 'Error: $error', error, stack);
    }
    return true;
  };

  // Lock portrait before runApp so the splash never rotates
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Keep the system status + navigation bars visible app-wide (the clock stays
  // on screen). The LaunchTheme splash uses windowFullscreen, which otherwise
  // leaves the bars hidden after the first frame; edge-to-edge restores them.
  // Only the visualizer opts into immersive fullscreen, and it restores this
  // mode on exit.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Load app version info concurrently with SharedPreferences
  final appInfoFuture = AppInfo.init();

  // Initialize SharedPreferences before app starts so telemetry opt-in is
  // enforced BEFORE SupabaseService.init() can flush any offline outbox.
  final prefsFuture = SharedPreferences.getInstance();
  final results = await Future.wait([
    appInfoFuture,
    prefsFuture,
    DeviceAvatar.seed(),
    DeviceParamStore.load(),
  ]);
  final prefs = results[1] as SharedPreferences;
  // A different palette every launch, picked before the first frame so the
  // launch screen and Home share it.
  AppStateNotifier.shuffleLaunchPalette(prefs);
  final analyticsOptIn = prefs.getBool('analytics_opt_in') ?? false;
  BetaTelemetryService.setOptIn(analyticsOptIn);
  BetaTelemetryService.onSessionEnd = DspLearner.consume;
  AppHealthDiagnostics.instance.applyRemoteConfig(
    readMergedCachedRemoteConfig(prefs),
  );
  await SupabaseService.init(telemetryOptIn: analyticsOptIn);
  AppLogger.i(
    'Startup',
    'Supabase ready: ${SupabaseService.isInitialized} | '
        'analyticsOptIn: $analyticsOptIn',
  );

  // DEBUG ONLY: reset first-open marker while preserving explicit opt-in state.
  if (kDebugMode) {
    await prefs.remove('analytics_first_open_done');
  }

  // Initialize analytics & crash reporting — enabled only when opted in.
  unawaited(Analytics.init(optIn: analyticsOptIn));
  unawaited(CrashReporter.init(optIn: analyticsOptIn));
  unawaited(LocalNotificationsService.instance.init());

  // Ensure opted-in users are registered in beta_testers on every launch.
  // Fire-and-forget — handles the case where upsertBetaTester failed on first
  // launch (e.g. Supabase not yet initialized) and demo_prompt_done is already set.
  if (analyticsOptIn && SupabaseService.isInitialized) {
    unawaited(SupabaseService.upsertBetaTester(appVersion: AppInfo.version));
  }

  AppHealthDiagnostics.instance.markBootstrapDone();
  widgetsBinding.addPostFrameCallback((_) {
    AppHealthDiagnostics.instance.markFirstFrame();
  });

  // Home's photos decoded before the first frame (bounded wait), so the
  // picture and the Start card's print are there from the start, not a few
  // frames late.
  await HeroBackground.warm();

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

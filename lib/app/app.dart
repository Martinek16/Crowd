import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import '../common/app_colors.dart';
import '../core/supabase_service.dart';
import '../features/startup/startup_screen.dart';

class CrowdApp extends ConsumerStatefulWidget {
  const CrowdApp({super.key});

  @override
  ConsumerState<CrowdApp> createState() => _CrowdAppState();
}

class _CrowdAppState extends ConsumerState<CrowdApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      // A cold start never fires `resumed`, so without this a session recorded
      // offline sat in the outbox until the user happened to background the app
      // and come back. main() awaits SupabaseService.init() before runApp, so
      // the service is ready by the first frame. Fire-and-forget: flushOutbox
      // swallows its own errors and stops on the first network failure.
      SupabaseService.flushOutbox();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning to the foreground is the most likely moment connectivity has
    // come back — try to upload any session telemetry queued while offline.
    if (state == AppLifecycleState.resumed) {
      SupabaseService.flushOutbox();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      brightness: Brightness.light,
      surface: AppColors.surface,
    );

    // Roboto — standard, clean, neutral. Bundled variable font (assets/fonts).
    final brandText = const TextTheme().copyWith(
      bodyLarge:     const TextStyle(fontFamily: 'Roboto',color: AppColors.textBody),
      bodyMedium:    const TextStyle(fontFamily: 'Roboto',color: AppColors.textBody),
      bodySmall:     const TextStyle(fontFamily: 'Roboto',color: AppColors.textSecondary),
      labelLarge:    const TextStyle(fontFamily: 'Roboto',color: AppColors.textBody,    fontWeight: FontWeight.w600),
      labelMedium:   const TextStyle(fontFamily: 'Roboto',color: AppColors.textSecondary),
      labelSmall:    const TextStyle(fontFamily: 'Roboto',color: AppColors.textHint),
      titleLarge:    const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      titleMedium:   const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      titleSmall:    const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w600),
      displayLarge:  const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w800),
      displayMedium: const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      displaySmall:  const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      headlineLarge: const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      headlineMedium:const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      headlineSmall: const TextStyle(fontFamily: 'Roboto',color: AppColors.textPrimary, fontWeight: FontWeight.w600),
    );

    return MaterialApp(
      title: 'Crowd',
      debugShowCheckedModeBanner: false,
      // English by default; uses the phone's language only when it is one we
      // support. Without this callback Flutter would fall back to the first
      // entry in supportedLocales (alphabetically 'de'), not English.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      localeResolutionCallback: (deviceLocale, supportedLocales) {
        if (deviceLocale != null) {
          for (final locale in supportedLocales) {
            if (locale.languageCode == deviceLocale.languageCode) {
              return locale;
            }
          }
        }
        return const Locale('en');
      },
      theme: ThemeData.light(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: AppColors.surface,
        colorScheme: colorScheme,
        textTheme: brandText,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: AppColors.textBody,
          elevation: 0,
          centerTitle: true,
          titleTextStyle: TextStyle(fontFamily: 'Roboto',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: 0.2,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.brand,
            foregroundColor: Colors.white,
            elevation: 0,
            textStyle: const TextStyle(fontFamily: 'Roboto',
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.large),
            ),
            minimumSize: const Size(double.infinity, 52),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.brand,
            side: const BorderSide(color: AppColors.brand, width: 1.5),
            textStyle: const TextStyle(fontFamily: 'Roboto',
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.large),
            ),
            minimumSize: const Size(double.infinity, 52),
          ),
        ),
        cardTheme: CardThemeData(
          color: AppColors.surfaceAlt,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.large),
            side: const BorderSide(color: AppColors.border),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          hintStyle: const TextStyle(fontFamily: 'Roboto',
            color: AppColors.textHint,
            fontSize: 14,
          ),
          filled: true,
          fillColor: AppColors.surfaceAlt,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            borderSide: const BorderSide(color: AppColors.error),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            borderSide: const BorderSide(color: AppColors.error, width: 1.5),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
        dividerTheme: const DividerThemeData(
          color: AppColors.border,
          thickness: 1,
          space: 1,
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? Colors.white : null,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? AppColors.brand : null,
          ),
        ),
      ),
      // Default system-UI overlay for all light screens: dark status-bar
      // icons (clock/notifications) over the app's own light background. The
      // visualizer pushes its own AnnotatedRegion (light icons on black) on
      // top while a session runs; when it pops, this outer region re-applies
      // dark icons. Status bar is transparent so the scaffold's light surface
      // shows through edge-to-edge.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark, // Android
          statusBarBrightness: Brightness.light,    // iOS
          systemNavigationBarColor: AppColors.surface,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: child ?? const SizedBox.shrink(),
      ),
      navigatorObservers: [PosthogObserver()],
      home: const StartupScreen(),
    );
  }
}

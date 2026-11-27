import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'di.dart';
import '../common/app_colors.dart';
import '../common/crowd_tokens.dart';
import '../core/supabase_service.dart';
import '../features/home/home_screen.dart';

class CrowdApp extends ConsumerStatefulWidget {
  const CrowdApp({super.key});

  @override
  ConsumerState<CrowdApp> createState() => _CrowdAppState();
}

class _CrowdAppState extends ConsumerState<CrowdApp>
    with WidgetsBindingObserver {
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

    // Geist — sharp, modern neo-grotesque variable font (assets/fonts/Geist-VF.ttf).
    // Unified across all screens, dialogs, buttons and sheets.
    const brandFont = 'Geist';
    final brandText = const TextTheme().copyWith(
      bodyLarge: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textBody,
      ),
      bodyMedium: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textBody,
      ),
      bodySmall: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textSecondary,
      ),
      labelLarge: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textBody,
        fontWeight: FontWeight.w600,
      ),
      labelMedium: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textSecondary,
      ),
      labelSmall: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textHint,
      ),
      titleLarge: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleMedium: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleSmall: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      displayLarge: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.5,
      ),
      displayMedium: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.0,
      ),
      displaySmall: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      headlineLarge: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.0,
      ),
      headlineMedium: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      headlineSmall: const TextStyle(
        fontFamily: brandFont,
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
    );

    // The Settings switch. Every screen built on [CrowdTokens] follows it; the
    // organiser screens and the first-launch sheets still read [AppColors] and
    // stay light.
    final tokens = ref.watch(darkModeProvider)
        ? CrowdTokens.dark
        : CrowdTokens.light;
    final ink = tokens.isDark ? Brightness.light : Brightness.dark;

    return MaterialApp(
      title: 'Crowd',
      debugShowCheckedModeBanner: false,
      // Material 3 stretches a scroll view when a drag continues past either
      // edge. Crowd's pages are flat documents and sheets, so that deformation
      // reads as the whole layout being pulled out of shape. Clamp every scroll
      // position at its bounds and remove the overscroll decoration globally.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        overscroll: false,
        physics: const ClampingScrollPhysics(),
      ),
      // The language picked in Settings wins; with none picked, English by
      // default and the phone's language only when it is one we support.
      // Without the callback Flutter would fall back to the first entry in
      // supportedLocales (alphabetically 'de'), not English.
      locale: ref.watch(appLocaleProvider),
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
        // The palette itself is swapped, not the Material brightness: a dark
        // ThemeData would also flip the default ink of the few screens that
        // still paint their own light fills.
        extensions: <ThemeExtension<dynamic>>[tokens],
        // Every remaining AlertDialog and SnackBar in the app — the org
        // dashboard's confirms, the forced-update box, the permission hints.
        // Material 3's defaults render them as a pale lavender box with purple
        // text, which is the only chrome in Crowd that matches no screen.
        // Consumer-path confirmations do not use these: they go through
        // `CrowdConfirm`, a bottom sheet.
        dialogTheme: DialogThemeData(
          backgroundColor: tokens.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(CrowdTokens.r16),
          ),
          titleTextStyle: CrowdTokens.tileLabel.copyWith(color: tokens.text),
          contentTextStyle: CrowdTokens.body.copyWith(color: tokens.textMuted),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: (tokens.isDark ? tokens.optionCard : tokens.heroBg),
          contentTextStyle: CrowdTokens.body.copyWith(color: tokens.onHero),
          actionTextColor: tokens.accentQr,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(CrowdTokens.r8),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: AppColors.textBody,
          elevation: 0,
          centerTitle: true,
          titleTextStyle: TextStyle(
            fontFamily: brandFont,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: -0.3,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.brand,
            foregroundColor: AppColors.surfaceAlt,
            elevation: 0,
            textStyle: const TextStyle(
              fontFamily: brandFont,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.medium),
            ),
            minimumSize: const Size(double.infinity, 52),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.brand,
            side: const BorderSide(color: AppColors.brand, width: 1.5),
            textStyle: const TextStyle(
              fontFamily: brandFont,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.medium),
            ),
            minimumSize: const Size(double.infinity, 52),
          ),
        ),
        cardTheme: CardThemeData(
          color: AppColors.surfaceAlt,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
            side: const BorderSide(color: AppColors.border),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          hintStyle: const TextStyle(
            fontFamily: brandFont,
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
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: AppColors.border,
          thickness: 1,
          space: 1,
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected)
                    ? AppColors.surfaceAlt
                    : null,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? AppColors.switchActive : null,
          ),
        ),
      ),
      // Default system-UI overlay: status-bar icons (clock/notifications) in
      // the palette's own ink — dark over the light canvas, light over the dark
      // one. The
      // visualizer pushes its own AnnotatedRegion (light icons on black) on
      // top while a session runs; when it pops, this outer region re-applies
      // the palette's icons. Both system bars are transparent so the current screen
      // paints continuously behind them in edge-to-edge mode.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: media.textScaler.clamp(
              maxScaleFactor: CrowdTokens.maxTextScale,
            ),
          ),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: ink, // Android
              statusBarBrightness: tokens.isDark
                  ? Brightness.dark
                  : Brightness.light, // iOS
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
              systemNavigationBarIconBrightness: ink,
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      navigatorObservers: [PosthogObserver()],
      home: const HomeScreen(),
    );
  }
}

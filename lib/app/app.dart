import 'dart:async' show unawaited;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:posthog_flutter/posthog_flutter.dart';
import 'di.dart';
import '../common/app_router.dart';
import '../common/crowd_tokens.dart';
import '../common/platform_system_ui.dart';
import '../core/local_notifications_service.dart';
import '../core/stage_shortcuts.dart';
import '../core/supabase_service.dart';
import '../features/group_mode/event_info_screen.dart';
import '../features/group_mode/invalid_qr_screen.dart';
import '../features/group_mode/join_code.dart';
import '../features/home/home_screen.dart';
import '../features/home/widgets/home_palette.dart';
import '../common/models.dart';

/// Builds a complete Material 3 [ThemeData] (Light or Dark) directly from a
/// Warm Signal [CrowdTokens] palette so native dialogs, sheets, switches,
/// inputs, and all widgets share one color and typography contract.
ThemeData buildCrowdTheme(CrowdTokens tokens) {
  final isDark = tokens.isDark;
  final brightness = isDark ? Brightness.dark : Brightness.light;
  final colorScheme =
      ColorScheme.fromSeed(
        seedColor: tokens.accentStart,
        brightness: brightness,
        surface: tokens.bg,
      ).copyWith(
        primary: tokens.accentStart,
        onPrimary: tokens.onAccentStart,
        secondary: tokens.accentQr,
        onSecondary: tokens.onAccentQr,
        surface: tokens.surface,
        onSurface: tokens.text,
        error: tokens.statusError,
        onError: tokens.onAccentStart,
      );

  // Geist — variable neo-grotesque typeface (assets/fonts/Geist-VF.ttf).
  const brandFont = 'Geist';
  final base = isDark
      ? ThemeData.dark(useMaterial3: true)
      : ThemeData.light(useMaterial3: true);
  final brandText = base.textTheme.copyWith(
    bodyLarge: TextStyle(fontFamily: brandFont, color: tokens.text),
    bodyMedium: TextStyle(fontFamily: brandFont, color: tokens.text),
    bodySmall: TextStyle(fontFamily: brandFont, color: tokens.textMuted),
    labelLarge: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w600,
    ),
    labelMedium: TextStyle(fontFamily: brandFont, color: tokens.textMuted),
    labelSmall: TextStyle(fontFamily: brandFont, color: tokens.textMuted),
    titleLarge: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
    ),
    titleMedium: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
    ),
    titleSmall: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w600,
    ),
    displayLarge: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.5,
    ),
    displayMedium: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.0,
    ),
    displaySmall: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
    ),
    headlineLarge: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.0,
    ),
    headlineMedium: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
    ),
    headlineSmall: TextStyle(
      fontFamily: brandFont,
      color: tokens.text,
      fontWeight: FontWeight.w600,
    ),
  );

  return base.copyWith(
    scaffoldBackgroundColor: tokens.bg,
    colorScheme: colorScheme,
    textTheme: brandText,
    extensions: <ThemeExtension<dynamic>>[tokens],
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
      backgroundColor: isDark ? tokens.surface2Top : tokens.heroBg,
      contentTextStyle: CrowdTokens.body.copyWith(color: tokens.onHero),
      actionTextColor: tokens.statusWarn,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(CrowdTokens.r8),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: tokens.text,
      elevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontFamily: brandFont,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: tokens.text,
        letterSpacing: -0.3,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: tokens.accentStart,
        foregroundColor: tokens.onAccentStart,
        elevation: 0,
        textStyle: const TextStyle(
          fontFamily: brandFont,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(CrowdTokens.r12),
        ),
        minimumSize: const Size(double.infinity, 52),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: tokens.accentStart,
        side: BorderSide(color: tokens.accentStart, width: 1.5),
        textStyle: const TextStyle(
          fontFamily: brandFont,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(CrowdTokens.r12),
        ),
        minimumSize: const Size(double.infinity, 52),
      ),
    ),
    cardTheme: CardThemeData(
      color: tokens.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        side: BorderSide(color: tokens.hairline),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      hintStyle: TextStyle(
        fontFamily: brandFont,
        color: tokens.textMuted,
        fontSize: 14,
      ),
      filled: true,
      fillColor: tokens.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        borderSide: BorderSide(color: tokens.optionCard),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        borderSide: BorderSide(color: tokens.optionCard),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        borderSide: BorderSide(color: tokens.accentStart, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        borderSide: BorderSide(color: tokens.statusError),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        borderSide: BorderSide(color: tokens.statusError, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    dividerTheme: DividerThemeData(
      color: tokens.hairline,
      thickness: 1,
      space: 1,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? tokens.onAccentQr : null,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? tokens.accentQr : null,
      ),
    ),
  );
}

class CrowdApp extends ConsumerStatefulWidget {
  const CrowdApp({super.key});

  @override
  ConsumerState<CrowdApp> createState() => _CrowdAppState();
}

class _CrowdAppState extends ConsumerState<CrowdApp>
    with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    LocalNotificationsService.instance.setOnOpenHome(_openHomeFromNotification);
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

  void _openHomeFromNotification() {
    final nav = _navigatorKey.currentState;
    if (nav == null) return;
    nav.popUntil((route) => route.isFirst);
  }

  @override
  void dispose() {
    LocalNotificationsService.instance.setOnOpenHome(null);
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
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async {
    final uri = routeInformation.uri;
    if (StageShortcuts.isStageCallbackUri(uri)) {
      return true;
    }
    final code = parseCrowdJoinUri(uri);
    final nav = _navigatorKey.currentState;
    if (nav != null && code != null) {
      unawaited(nav.push(appRoute(EventInfoScreen(directCode: code))));
      return true;
    }
    if (nav != null && isCrowdJoinPath(uri)) {
      unawaited(nav.push(appRoute(const InvalidQrScreen())));
      return true;
    }
    return super.didPushRouteInformation(routeInformation);
  }

  List<Route<dynamic>> _generateInitialRoutes(String initialRoute) {
    final uri = Uri.tryParse(initialRoute);
    final code = uri != null ? parseCrowdJoinUri(uri) : null;
    final invalidJoin = code == null && uri != null && isCrowdJoinPath(uri);
    return [
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/'),
        builder: (_) =>
            HomeScreen(initialJoinCode: code, initialInvalidJoin: invalidJoin),
      ),
    ];
  }

  Route<dynamic> _generateRoute(RouteSettings settings) {
    final uri = Uri.tryParse(settings.name ?? '');
    final code = uri != null ? parseCrowdJoinUri(uri) : null;
    if (code != null) {
      return appRoute(EventInfoScreen(directCode: code));
    }
    if (uri != null && isCrowdJoinPath(uri)) {
      return appRoute(const InvalidQrScreen());
    }
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => const HomeScreen(),
    );
  }

  String? _themeColors;
  ThemeData? _theme;

  @override
  Widget build(BuildContext context) {
    // Keyed on the colours alone: a style or quality change must not rebuild
    // the theme (and animate every page) in the middle of a show.
    final colors = ref.watch(
      appStateProvider.select(
        (s) => resolveColors(s.settings).map((c) => c.toARGB32()).join(','),
      ),
    );
    if (colors != _themeColors) {
      _themeColors = colors;
      final settings = ref.read(appStateProvider).settings;
      _theme = buildCrowdTheme(
        HomePalette.of(
          resolveUiColors(settings),
          accentOverride: curatedPaletteSpecs[settings.palette]?.uiAccentStart,
        ).tokens(),
      );
    }
    final theme = _theme!;
    const ink = Brightness.light;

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
      // The language picked in Settings wins; with none picked, walk the phone's
      // full preferred-locale list (e.g. [bs, hr, en] -> hr) and fall back to
      // English when none of them is one we ship.
      // Without this callback Flutter would fall back to the first entry in
      // supportedLocales (alphabetically 'de'), not English.
      locale: ref.watch(appLocaleProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      localeListResolutionCallback: (deviceLocales, supportedLocales) {
        if (deviceLocales != null) {
          for (final deviceLocale in deviceLocales) {
            for (final locale in supportedLocales) {
              if (locale.languageCode == deviceLocale.languageCode) {
                return locale;
              }
            }
          }
        }
        return const Locale('en');
      },
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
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
            value: platformOverlayStyle(iconBrightness: ink),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      navigatorKey: _navigatorKey,
      navigatorObservers: [PosthogObserver()],
      onGenerateInitialRoutes: _generateInitialRoutes,
      onGenerateRoute: _generateRoute,
    );
  }
}

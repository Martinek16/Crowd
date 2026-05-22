import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../common/app_colors.dart';
import '../features/startup/startup_screen.dart';

class CrowdApp extends ConsumerStatefulWidget {
  const CrowdApp({super.key});

  @override
  ConsumerState<CrowdApp> createState() => _CrowdAppState();
}

class _CrowdAppState extends ConsumerState<CrowdApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    });
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      brightness: Brightness.light,
      surface: AppColors.surface,
    );

    // Roboto — standard, clean, neutral.
    final brandText = GoogleFonts.robotoTextTheme().copyWith(
      bodyLarge:     GoogleFonts.roboto(color: AppColors.textBody),
      bodyMedium:    GoogleFonts.roboto(color: AppColors.textBody),
      bodySmall:     GoogleFonts.roboto(color: AppColors.textSecondary),
      labelLarge:    GoogleFonts.roboto(color: AppColors.textBody,    fontWeight: FontWeight.w600),
      labelMedium:   GoogleFonts.roboto(color: AppColors.textSecondary),
      labelSmall:    GoogleFonts.roboto(color: AppColors.textHint),
      titleLarge:    GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      titleMedium:   GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      titleSmall:    GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
      displayLarge:  GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w800),
      displayMedium: GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      displaySmall:  GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      headlineLarge: GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      headlineMedium:GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
      headlineSmall: GoogleFonts.roboto(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
    );

    return MaterialApp(
      title: 'Crowd',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: AppColors.surface,
        colorScheme: colorScheme,
        textTheme: brandText,
        appBarTheme: AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: AppColors.textBody,
          elevation: 0,
          centerTitle: true,
          titleTextStyle: GoogleFonts.roboto(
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
            textStyle: GoogleFonts.roboto(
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
            textStyle: GoogleFonts.roboto(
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
          hintStyle: GoogleFonts.roboto(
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
      home: const StartupScreen(),
    );
  }
}

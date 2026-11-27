import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../app/di.dart';
import '../../common/crowd_tokens.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/app_info.dart';
import '../../core/device/device_checker.dart';
import '../../core/supabase_service.dart';
import '../home/home_screen.dart';
import '../home/widgets/home_pages.dart';
import 'onboarding_sheet.dart';

/// Central coordinator for startup checks (force-update, onboarding, profiling).
/// Home calls these directly so cold start displays the main screen immediately
/// without an intermediate splash screen.
abstract final class StartupCoordinator {
  static const configCacheKey = 'remote_config_cache';
  static const configCacheAgeKey = 'remote_config_cache_age';

  static bool isUpdateRequired(Map<String, dynamic> config) {
    final forceUpdate = config['force_update'] == true;
    final minVersion = config['min_app_version']?.toString() ?? '0.0.0';
    final tooOld = SupabaseService.isVersionBelow(AppInfo.version, minVersion);
    return forceUpdate || tooOld;
  }

  static String updateMessage(BuildContext context, Map<String, dynamic> config) =>
      config['force_update_message']?.toString() ??
      AppLocalizations.of(context).startupUpdateBody;

  /// Read the cached remote config (no network). Returns {} if none stored.
  static Future<Map<String, dynamic>> readCachedConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      AppHealthDiagnostics.instance.applyRemoteConfig(
        readMergedCachedRemoteConfig(prefs),
      );
      final raw = prefs.getString(configCacheKey) ?? '';
      if (raw.isEmpty) return {};
      return json.decode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Fetch fresh remote config and persist it for the next launch. Never blocks
  /// navigation; runs fire-and-forget after Home is shown.
  static Future<void> refreshRemoteConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final config = await SupabaseService.fetchRemoteConfig();
      if (config.isNotEmpty) {
        await prefs.setString(configCacheKey, json.encode(config));
        await prefs.setInt(
          configCacheAgeKey,
          DateTime.now().millisecondsSinceEpoch,
        );
        AppHealthDiagnostics.instance.applyRemoteConfig(config);
      }
      if (AppInfo.version.isNotEmpty) {
        final v2 = await SupabaseService.fetchDspConfigV2(AppInfo.version);
        if (v2 != null && v2.isNotEmpty) {
          AppHealthDiagnostics.instance.applyRemoteConfig(v2);
        }
      }
    } catch (_) {
      // Offline / server error — keep the existing cache untouched.
    }
  }

  /// Show the one-time onboarding on first launch.
  static Future<void> maybeShowOnboarding(BuildContext context) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('onboarding_done') ?? false) return;
      if (!context.mounted) return;
      await OnboardingSheet.show(context);
      await prefs.setBool('onboarding_done', true);
    } catch (_) {}
  }

  /// The update gate, in the app's own sheet rather than a Material dialog.
  static Future<void> showForceUpdateDialog(BuildContext context, String message) async {
    if (!context.mounted) return;
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (ctx) => PopScope(
        canPop: false,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(CrowdTokens.s24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.startupUpdateTitle,
                  style: CrowdTokens.tileTitle.copyWith(color: t.text),
                ),
                const SizedBox(height: CrowdTokens.s12),
                Text(
                  message,
                  style: CrowdTokens.body.copyWith(color: t.textMuted),
                ),
                const SizedBox(height: CrowdTokens.s24),
                SubpageButton(
                  label: l10n.startupUpdateAction,
                  fillColor: t.accentStart,
                  onFillColor: t.onAccentStart,
                  onTap: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await refreshRemoteConfig();
  }

  /// Non-blocking device profiling and remote-config refresh.
  static void runBackgroundTasks() {
    unawaited(() async {
      try {
        final profileDone = await DeviceChecker.isProfileComplete();
        final DeviceProfile profile;
        if (!profileDone) {
          profile = await DeviceChecker.fullDeviceProfile();
        } else {
          profile = await DeviceChecker.loadCachedProfile();
        }

        final runtime = await DeviceChecker.quickCheck();
        logDeviceInfo(profile, runtime);
      } catch (_) {}

      try {
        await refreshRemoteConfig();
      } catch (_) {}
    }());
  }

  static void logDeviceInfo(DeviceProfile profile, RuntimeState runtime) {
    final buf = StringBuffer()
      ..writeln('╔══════════════════════════════════════════╗')
      ..writeln('║          CROWD — DEVICE ANALYSIS         ║')
      ..writeln('╠══════════════════════════════════════════╣')
      ..writeln('║  DEVICE PROFILE (cached on first launch) ║')
      ..writeln(
        '║  Grade:          ${profile.grade.name.toUpperCase().padRight(22)}║',
      )
      ..writeln(
        '║  CPU Score:      ${profile.cpuScore.toString().padRight(22)}║',
      )
      ..writeln(
        '║  Refresh Rate:   ${profile.maxRefreshRate.toStringAsFixed(0).padRight(22)}║',
      )
      ..writeln(
        '║  Buffer Size:    ${profile.minBufferSize.toString().padRight(22)}║',
      )
      ..writeln(
        '║  Feature Hz:     ${profile.grade.featureHz.toString().padRight(22)}║',
      )
      ..writeln(
        '║  UI FPS:         ${profile.grade.uiRefreshFps.toString().padRight(22)}║',
      )
      ..writeln(
        '║  Wi-Fi Aware:    ${(profile.wifiAwareSupported ? "YES" : "NO").padRight(22)}║',
      )
      ..writeln('╠══════════════════════════════════════════╣')
      ..writeln('║  RUNTIME STATE (checked every launch)    ║')
      ..writeln(
        '║  Battery:        ${(runtime.batteryLevel * 100).toStringAsFixed(0).padRight(19)}%  ║',
      )
      ..writeln(
        '║  Low Power:      ${(runtime.isLowPowerMode ? "YES" : "NO").padRight(22)}║',
      )
      ..writeln(
        '║  Thermal:        ${runtime.thermalState.name.toUpperCase().padRight(22)}║',
      )
      ..writeln(
        '║  Brightness:     ${runtime.targetBrightness.toStringAsFixed(1).padRight(22)}║',
      )
      ..writeln(
        '║  Reduce Quality: ${(runtime.shouldReduceQuality ? "YES" : "NO").padRight(22)}║',
      )
      ..writeln(
        '║  Force Minimal:  ${(runtime.shouldForceMinimal ? "YES" : "NO").padRight(22)}║',
      )
      ..writeln('╚══════════════════════════════════════════╝');
    dev.log(buf.toString(), name: 'Crowd');
  }
}

/// Minimalist animated startup screen — shows dynamic light pulse waves
/// while initial cached data is checked, then smoothly crossfades to Home.
class StartupScreen extends ConsumerStatefulWidget {
  const StartupScreen({super.key});

  @override
  ConsumerState<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends ConsumerState<StartupScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  final Stopwatch _stopwatch = Stopwatch();

  /// Floor duration for the light pulse wave so the visual transition is
  /// fluid and never an abrupt flash, while keeping cold boot snappy.
  static const Duration _minAnimationDuration = Duration(milliseconds: 500);

  @override
  void initState() {
    super.initState();
    _stopwatch.start();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      FlutterNativeSplash.remove();
    });

    _runStartup();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _runStartup() async {
    // 1. Force update check (instant from local cached config)
    final cached = await StartupCoordinator.readCachedConfig();
    if (mounted && StartupCoordinator.isUpdateRequired(cached)) {
      await StartupCoordinator.showForceUpdateDialog(
        context,
        StartupCoordinator.updateMessage(context, cached),
      );
      return;
    }

    // 2. Onboarding check on first launch
    if (mounted) {
      await StartupCoordinator.maybeShowOnboarding(context);
    }

    // 3. Fire-and-forget background tasks (device profiling & remote config)
    StartupCoordinator.runBackgroundTasks();

    // 4. Ensure the pulse wave gracefully expands rather than cutting off mid-frame
    final elapsed = _stopwatch.elapsed;
    if (elapsed < _minAnimationDuration) {
      await Future<void>.delayed(_minAnimationDuration - elapsed);
    }

    // 5. Smoothly dissolve into HomeScreen
    if (mounted) {
      unawaited(
        Navigator.of(context).pushReplacement(
          PageRouteBuilder<void>(
            pageBuilder: (context, animation, secondaryAnimation) =>
                const HomeScreen(),
            transitionDuration: const Duration(milliseconds: 300),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(
                opacity: CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                ),
                child: child,
              );
            },
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ref.watch(darkModeProvider)
        ? CrowdTokens.dark
        : CrowdTokens.light;

    return Scaffold(
      backgroundColor: tokens.bg,
      body: Center(
        child: AnimatedBuilder(
          animation: _pulseController,
          builder: (context, _) {
            return CustomPaint(
              size: const Size(280, 280),
              painter: LightPulsePainter(
                progress: _pulseController.value,
                tokens: tokens,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Minimalist light pulse animation: concentric luminous waves expanding
/// outward like soundwaves and light pulses into a crowd.
class LightPulsePainter extends CustomPainter {
  final double progress;
  final CrowdTokens tokens;

  const LightPulsePainter({
    required this.progress,
    required this.tokens,
  });

  static const _ringColors = [
    Color(0xFF4C875A), // Emerald green (Join accent)
    Color(0xFFC4472F), // Coral red (Start accent)
    Color(0xFFC06F1E), // Amber (QR accent)
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width * 0.46;
    const minRadius = 14.0;

    // Draw concentric ripples
    for (var i = 0; i < _ringColors.length; i++) {
      final ringProgress = (progress + (i / _ringColors.length)) % 1.0;
      final curved = Curves.easeOutCubic.transform(ringProgress);
      final radius = minRadius + (maxRadius - minRadius) * curved;

      // Soft envelope: fades in quickly, then gently fades out towards edges
      final opacity = math.sin(ringProgress * math.pi).clamp(0.0, 1.0);
      final color = _ringColors[i].withValues(alpha: opacity * 0.65);
      final strokeWidth = 2.4 * (1.0 - ringProgress * 0.4);

      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;

      canvas.drawCircle(center, radius, paint);
    }

    // Central pulsing glow orb
    final coreScale = 0.88 + 0.12 * math.sin(progress * 2 * math.pi);
    final coreRadius = minRadius * coreScale;

    // Outer subtle glow around nucleus
    final glowPaint = Paint()
      ..color = (tokens.isDark ? tokens.accentStart : tokens.heroBg)
          .withValues(alpha: 0.16 + 0.10 * coreScale)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawCircle(center, coreRadius * 1.5, glowPaint);

    // Core nucleus
    final corePaint = Paint()
      ..color = tokens.accentStart.withValues(alpha: 0.85)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, coreRadius, corePaint);
  }

  @override
  bool shouldRepaint(LightPulsePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.tokens != tokens;
}

/// The splash mark — three figures, green in front, orange at the back. Drawn
/// rather than loaded: an `Image.asset` decodes asynchronously, so the first
/// frame after the native splash would be empty and the mark would blink.
/// Geometry is measured from `assets/icons/crowd_mark_1024.png` (fits it to
/// under a pixel), in that file's 1024 space; the mark's box is x 112–911,
/// y 246–777.
class CrowdMarkPainter extends CustomPainter {
  const CrowdMarkPainter();

  static const double _left = 112, _top = 246, _right = 911, _bottom = 777;
  static const double aspect = (_bottom - _top) / (_right - _left);

  /// Transparent band a figure cuts into the one behind it.
  static const double _gap = 16;

  // Back to front: body centre x, body radius, body top, head x, y, r, colour.
  // Colours are Home's three accents (QR, Start, Join), as in the PNG.
  static const _figures = [
    (752.5, 158.5, 511.5, 727.5, 407.5, 93.0, Color(0xFFC06F1E)),
    (508.5, 180.5, 472.5, 508.5, 351.5, 105.5, Color(0xFFC4472F)),
    (289.0, 177.0, 513.5, 288.5, 416.0, 90.5, Color(0xFF4C875A)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / (_right - _left);
    canvas
      ..save()
      ..scale(s)
      ..translate(-_left, -_top);
    // One layer so the gap can clear what is behind it without assuming the
    // canvas colour.
    canvas.saveLayer(
      const Rect.fromLTRB(_left - _gap, _top, _right + _gap, _bottom),
      Paint(),
    );
    final clear = Paint()..blendMode = BlendMode.clear;
    for (var i = 0; i < _figures.length; i++) {
      final (bx, br, bt, hx, hy, hr, color) = _figures[i];
      if (i > 0) {
        canvas.drawRRect(_body(bx, br + _gap, bt - _gap, _bottom + 1), clear);
      }
      final fill = Paint()..color = color;
      canvas
        ..drawRRect(_body(bx, br, bt, _bottom), fill)
        ..drawCircle(Offset(hx, hy), hr, fill);
    }
    canvas
      ..restore()
      ..restore();
  }

  static RRect _body(double cx, double r, double top, double bottom) =>
      RRect.fromLTRBAndCorners(
        cx - r,
        top,
        cx + r,
        bottom,
        topLeft: Radius.circular(r),
        topRight: Radius.circular(r),
      );

  @override
  bool shouldRepaint(CrowdMarkPainter old) => false;
}

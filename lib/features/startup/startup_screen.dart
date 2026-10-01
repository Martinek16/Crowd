import 'dart:async';
import 'dart:developer' as dev;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/responsive.dart';
import '../../core/device/device_checker.dart';
import '../home/home_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../../core/analytics.dart';
import '../../core/app_info.dart';
import '../../core/supabase_service.dart';

/// Startup screen — first-launch device profiling and analytics.
///
/// First-launch flow:
///   1. (first launch only) Onboarding slides
///   2. Mic permission prompt
///   3. Device profiling (cached on first launch)
///   4. Remote config / force-update check
///   5. Navigate to HomeScreen
///
/// Camera + NAN/BLE permissions are deferred to the moment they are needed
/// (QR scanner / Group Mode entry).
class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key});

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  bool _profiling = false;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
    });
    _runStartup();
  }

  Future<void> _runStartup() async {
    final prefs = await SharedPreferences.getInstance();

    // Analytics: app_first_open (once per install). Internally gated by
    // Analytics.optIn at PostHog level (analytics.dart:33) — emits nothing
    // when the user has not opted in.
    if (!(prefs.getBool('analytics_first_open_done') ?? false)) {
      await prefs.setBool('analytics_first_open_done', true);
      Analytics.appFirstOpen(
        osVersion: Platform.operatingSystemVersion,
        deviceModel: Platform.isAndroid ? 'android' : 'ios',
        appVersion: AppInfo.version,
      );
    }

    // First-launch onboarding gate. Slides explain what the app does and
    // why it needs the mic before triggering the system prompt.
    final onboardingDone = prefs.getBool('onboarding_done') ?? false;
    if (!onboardingDone) {
      // Kick off device profiling in the background while the user reads
      // the slides — no separate spinner needed on first launch.
      final profilingFuture = _ensureDeviceProfile();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        appRoute(const OnboardingScreen()),
      );
      await prefs.setBool('onboarding_done', true);
      await profilingFuture; // make sure profile is ready before we continue
    }

    // Mic permission — request after onboarding so the user has context.
    final micStatus = await Permission.microphone.request();
    Analytics.permissionsRequested(
      permission: 'microphone',
      granted: micStatus.isGranted,
    );

    // Device profiling (idempotent — no-op if already done above).
    final profile = await _ensureDeviceProfile(showSpinner: true);
    final runtime = await DeviceChecker.quickCheck();
    if (mounted) setState(() => _profiling = false);
    _logDeviceInfo(profile, runtime);

    // Remote config — check for force update before navigating
    final config = await SupabaseService.fetchRemoteConfig();
    if (mounted) {
      final forceUpdate = config['force_update'] == true;
      final minVersion = config['min_app_version']?.toString() ?? '0.0.0';
      final tooOld = SupabaseService.isVersionBelow(AppInfo.version, minVersion);
      if (forceUpdate || tooOld) {
        final message = config['force_update_message']?.toString() ??
            'Please update Crowd to the latest version to continue.';
        await _showForceUpdateDialog(message);
        return; // stay on startup screen — user must update
      }
    }

    if (mounted) {
      unawaited(Navigator.of(context).pushReplacement(appRoute(const HomeScreen())));
    }
  }

  /// Run device profiling if it hasn't been cached yet. When [showSpinner]
  /// is true a small spinner is shown while profiling runs; otherwise it
  /// runs silently in the background (used during onboarding).
  Future<DeviceProfile> _ensureDeviceProfile({bool showSpinner = false}) async {
    final profileDone = await DeviceChecker.isProfileComplete();
    if (profileDone) return DeviceChecker.loadCachedProfile();

    if (showSpinner && mounted) setState(() => _profiling = true);
    final profile = await DeviceChecker.fullDeviceProfile();
    return profile;
  }

  Future<void> _showForceUpdateDialog(String message) async {
    if (!mounted) return;
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Update required'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _runStartup();
            },
            child: const Text('I updated, continue'),
          ),
        ],
      ),
    );
  }

  void _logDeviceInfo(DeviceProfile profile, RuntimeState runtime) {
    final buf = StringBuffer()
      ..writeln('╔══════════════════════════════════════════╗')
      ..writeln('║          CROWD — DEVICE ANALYSIS         ║')
      ..writeln('╠══════════════════════════════════════════╣')
      ..writeln('║  DEVICE PROFILE (cached on first launch) ║')
      ..writeln('║  Grade:          ${profile.grade.name.toUpperCase().padRight(22)}║')
      ..writeln('║  CPU Score:      ${profile.cpuScore.toString().padRight(22)}║')
      ..writeln('║  Refresh Rate:   ${profile.maxRefreshRate.toStringAsFixed(0).padRight(22)}║')
      ..writeln('║  Buffer Size:    ${profile.minBufferSize.toString().padRight(22)}║')
      ..writeln('║  Feature Hz:     ${profile.grade.featureHz.toString().padRight(22)}║')
      ..writeln('║  UI FPS:         ${profile.grade.uiRefreshFps.toString().padRight(22)}║')
      ..writeln('║  Wi-Fi Aware:    ${(profile.wifiAwareSupported ? "YES" : "NO").padRight(22)}║')
      ..writeln('╠══════════════════════════════════════════╣')
      ..writeln('║  RUNTIME STATE (checked every launch)    ║')
      ..writeln('║  Battery:        ${(runtime.batteryLevel * 100).toStringAsFixed(0).padRight(19)}%  ║')
      ..writeln('║  Low Power:      ${(runtime.isLowPowerMode ? "YES" : "NO").padRight(22)}║')
      ..writeln('║  Thermal:        ${runtime.thermalState.name.toUpperCase().padRight(22)}║')
      ..writeln('║  Brightness:     ${runtime.targetBrightness.toStringAsFixed(1).padRight(22)}║')
      ..writeln('║  Reduce Quality: ${(runtime.shouldReduceQuality ? "YES" : "NO").padRight(22)}║')
      ..writeln('║  Force Minimal:  ${(runtime.shouldForceMinimal ? "YES" : "NO").padRight(22)}║')
      ..writeln('╚══════════════════════════════════════════╝');
    dev.log(buf.toString(), name: 'Crowd');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: AnimatedOpacity(
        opacity: _visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
        child: _profiling ? _buildProfilingView() : const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildProfilingView() {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.dp(32)),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: context.dp(48),
                height: context.dp(48),
                child: const CircularProgressIndicator(
                  strokeWidth: 3,
                  color: AppColors.accent,
                ),
              ),
              SizedBox(height: context.dp(24)),
              Text(
                'Optimizing for your device...',
                style: TextStyle(
                  fontSize: context.sp(16),
                  fontWeight: FontWeight.w600,
                  color: AppColors.textBody,
                ),
              ),
              SizedBox(height: context.dp(8)),
              Text(
                'This only happens once.',
                style: TextStyle(
                  fontSize: context.sp(13),
                  color: AppColors.textSubtle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

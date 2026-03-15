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
import '../group_mode/group_permissions.dart';
import '../home/home_screen.dart';
import '../../core/analytics.dart';
import '../../core/app_info.dart';
import '../../core/supabase_service.dart';

/// Startup screen — first-launch device profiling and analytics.
/// Mic permission is requested by the visualizer when it's actually needed.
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
    // Analytics: app_first_open (once per install)
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('analytics_first_open_done') ?? false)) {
      await prefs.setBool('analytics_first_open_done', true);
      Analytics.appFirstOpen(
        osVersion: Platform.operatingSystemVersion,
        deviceModel: Platform.isAndroid ? 'android' : 'ios',
        appVersion: AppInfo.version,
      );
    }

    // Request mic permission here so the visualizer never needs to prompt mid-show
    final micStatus = await Permission.microphone.request();
    Analytics.permissionsRequested(
      permission: 'microphone',
      granted: micStatus.isGranted,
    );

    // Request camera + NAN/BLE permissions (Android only) so group mode never prompts
    await requestGroupPermissions();

    // Track camera permission result (both platforms — needed for QR scanner)
    Analytics.permissionsRequested(
      permission: 'camera',
      granted: await Permission.camera.isGranted,
    );
    // Track NAN permission on Android
    if (Platform.isAndroid) {
      Analytics.permissionsRequested(
        permission: 'nearby_devices',
        granted: await Permission.nearbyWifiDevices.isGranted,
      );
    }

    // Device profiling (first launch only)
    final profileDone = await DeviceChecker.isProfileComplete();
    DeviceProfile profile;
    if (!profileDone) {
      if (mounted) setState(() => _profiling = true);
      profile = await DeviceChecker.fullDeviceProfile();
    } else {
      profile = await DeviceChecker.loadCachedProfile();
    }

    // Quick runtime check
    final runtime = await DeviceChecker.quickCheck();
    if (mounted) setState(() => _profiling = false);

    // Log device analysis to console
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

    // Navigate to home
    if (mounted) {
      unawaited(Navigator.of(context).pushReplacement(appRoute(const HomeScreen())));
    }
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

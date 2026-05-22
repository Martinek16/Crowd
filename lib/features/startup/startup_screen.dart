import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../common/app_router.dart';
import '../../core/app_info.dart';
import '../../core/device/device_checker.dart';
import '../../core/permissions_service.dart';
import '../../core/supabase_service.dart';
import '../home/home_screen.dart';
import 'onboarding_sheet.dart';

/// Startup screen — first-launch device profiling and analytics.
/// Mic permission is requested by the visualizer when it's actually needed.
class StartupScreen extends ConsumerStatefulWidget {
  const StartupScreen({super.key});

  @override
  ConsumerState<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends ConsumerState<StartupScreen> {
  static const _configCacheKey = 'remote_config_cache';
  static const _configCacheAgeKey = 'remote_config_cache_age';
  static const Duration _configCacheTtl = Duration(hours: 6);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FlutterNativeSplash.remove();
    });
    _runStartup();
  }

  Future<void> _runStartup() async {
    // First-launch onboarding first so the mic prompt lands in the context
    // the final slide just set up. Camera + NAN/BLE permissions are deferred
    // to the moment they're actually needed (QR scanner / Group Mode entry).
    await _maybeShowOnboarding();
    await PermissionsService.ensureMic();

    // Device profiling (first launch only)
    final profileDone = await DeviceChecker.isProfileComplete();
    final DeviceProfile profile;
    if (!profileDone) {
      profile = await DeviceChecker.fullDeviceProfile();
    } else {
      profile = await DeviceChecker.loadCachedProfile();
    }

    // Quick runtime check
    final runtime = await DeviceChecker.quickCheck();

    // Log device analysis to console
    _logDeviceInfo(profile, runtime);

    // Remote config — check for force update before navigating.
    final config = await _fetchConfigWithFallback();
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

    // Navigate to home — splash removed in HomeScreen.initState
    if (mounted) {
      unawaited(Navigator.of(context).pushReplacement(appRoute(const HomeScreen())));
    }
  }

  /// Show the one-time onboarding on first launch.
  Future<void> _maybeShowOnboarding() async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('onboarding_done') ?? false) return;
    await prefs.setBool('onboarding_done', true);
    if (!mounted) return;
    await OnboardingSheet.show(context);
  }

  /// Fetch remote config with offline fallback.
  /// On success: caches result in SharedPreferences (TTL 6h).
  /// On error: returns cached config if available and fresh, otherwise returns {}.
  Future<Map<String, dynamic>> _fetchConfigWithFallback() async {
    try {
      final config = await SupabaseService.fetchRemoteConfig();
      if (config.isNotEmpty) {
        // Persist fresh config for offline fallback
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_configCacheKey, json.encode(config));
        await prefs.setInt(_configCacheAgeKey, DateTime.now().millisecondsSinceEpoch);
      }
      return config;
    } catch (_) {
      // Network unavailable — try cached config
      try {
        final prefs = await SharedPreferences.getInstance();
        final age = prefs.getInt(_configCacheAgeKey) ?? 0;
        final cacheAge = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch - age);
        if (cacheAge < _configCacheTtl) {
          final raw = prefs.getString(_configCacheKey) ?? '';
          if (raw.isNotEmpty) {
            return json.decode(raw) as Map<String, dynamic>;
          }
        }
      } catch (_) {}
      return {};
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
    // Native splash is preserved on top — this scaffold is never visible.
    return const Scaffold(backgroundColor: Colors.white);
  }
}


import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/app_router.dart';
import '../../common/crowd_tokens.dart';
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

    // Force-update gate uses the LAST CACHED config so a cold start is never
    // blocked on the network (the live fetch has a 5 s timeout that otherwise
    // froze launch on slow/no connection). A previously-seen force_update still
    // applies offline. Fresh config is fetched in the background below to
    // refresh the cache for the next launch.
    final cached = await _readCachedConfig();
    if (mounted && _isUpdateRequired(cached)) {
      await _showForceUpdateDialog(_updateMessage(cached));
      return; // stay on startup screen — user must update
    }

    // Navigate to home immediately — splash removed in HomeScreen.initState
    if (mounted) {
      unawaited(Navigator.of(context).pushReplacement(appRoute(const HomeScreen())));
    }

    // Background refresh — updates the cache without ever blocking the UI.
    unawaited(_refreshRemoteConfig());
  }

  bool _isUpdateRequired(Map<String, dynamic> config) {
    final forceUpdate = config['force_update'] == true;
    final minVersion = config['min_app_version']?.toString() ?? '0.0.0';
    final tooOld = SupabaseService.isVersionBelow(AppInfo.version, minVersion);
    return forceUpdate || tooOld;
  }

  String _updateMessage(Map<String, dynamic> config) =>
      config['force_update_message']?.toString() ??
      AppLocalizations.of(context).startupUpdateBody;

  /// Read the cached remote config (no network). Returns {} if none stored.
  Future<Map<String, dynamic>> _readCachedConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_configCacheKey) ?? '';
      if (raw.isEmpty) return {};
      return json.decode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Fetch fresh remote config and persist it for the next launch. Never blocks
  /// navigation; runs fire-and-forget after Home is shown.
  Future<void> _refreshRemoteConfig() async {
    try {
      final config = await SupabaseService.fetchRemoteConfig();
      if (config.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_configCacheKey, json.encode(config));
      await prefs.setInt(_configCacheAgeKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      // Offline / server error — keep the existing cache untouched.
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

  Future<void> _showForceUpdateDialog(String message) async {
    if (!mounted) return;
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(ctx).startupUpdateTitle),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _runStartup();
            },
            child: Text(AppLocalizations.of(ctx).startupUpdateAction),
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
    // Not a dead frame: the native splash is removed on the first frame, so this
    // screen is what onboarding, the mic prompt and device profiling sit on. It
    // continues the splash rather than interrupting it — the same sand canvas,
    // and the wordmark on the inset Home pins it at.
    final t = CrowdTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            CrowdTokens.gutter,
            CrowdTokens.s8,
            CrowdTokens.gutter,
            0,
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: Text(
              'Crowd',
              style: CrowdTokens.wordmark.copyWith(color: t.text),
            ),
          ),
        ),
      ),
    );
  }
}


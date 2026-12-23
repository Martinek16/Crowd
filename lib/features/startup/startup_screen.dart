import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/di.dart' show readMergedCachedRemoteConfig;
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../../audio/audio_reactive_bridge.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/app_info.dart';
import '../../core/device/device_checker.dart';
import '../../core/dsp_config_v2.dart';
import '../../core/supabase_service.dart';
import '../../common/crowd_sheet.dart';

/// Central coordinator for startup checks (force-update, config cache, profiling).
/// Home calls these directly so cold start displays the main screen immediately
/// without an intermediate splash or onboarding screen.
abstract final class StartupCoordinator {
  static const configCacheKey = 'remote_config_cache';
  static const configCacheAgeKey = 'remote_config_cache_age';

  /// Test seam: replaces the `remote_config` fetch. null result = failed.
  @visibleForTesting
  static Future<Map<String, dynamic>?> Function()? fetchOverride;

  static bool isUpdateRequired(Map<String, dynamic> config) {
    final forceUpdate = config['force_update'] == true;
    final minVersion = config['min_app_version']?.toString() ?? '0.0.0';
    final tooOld = SupabaseService.isVersionBelow(AppInfo.version, minVersion);
    return forceUpdate || tooOld;
  }

  static String updateMessage(
    BuildContext context,
    Map<String, dynamic> config,
  ) =>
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

  /// Fetch `remote_config` and persist it. An answer with no rows is stored
  /// too, so a deleted row is forgotten; null means the fetch failed and the
  /// cache was left as it was.
  static Future<Map<String, dynamic>?> fetchFreshConfig() async {
    try {
      final config =
          await (fetchOverride ?? SupabaseService.tryFetchRemoteConfig)();
      if (config == null) return null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(configCacheKey, json.encode(config));
      await prefs.setInt(
        configCacheAgeKey,
        DateTime.now().millisecondsSinceEpoch,
      );
      AppHealthDiagnostics.instance.applyRemoteConfig(config);
      return config;
    } catch (_) {
      // Offline / server error — keep the existing cache untouched.
      return null;
    }
  }

  /// Fetch fresh remote config and persist it for the next launch. Never blocks
  /// navigation; runs fire-and-forget after Home is shown.
  static Future<void> refreshRemoteConfig() async {
    await fetchFreshConfig();
    try {
      if (AppInfo.version.isNotEmpty) {
        final v2 = await SupabaseService.fetchDspConfigV2(AppInfo.version);
        if (v2 != null && v2.isNotEmpty) {
          AppHealthDiagnostics.instance.applyRemoteConfig(v2);
          await _preloadModel(DspConfigV2.canonicalKeys(v2));
        }
      }
    } catch (_) {
      // Offline / server error — keep the existing cache untouched.
    }
  }

  /// `native_bml_preload` (issue-164, dark): load the beat model while Home
  /// is up. The first load after an install is compiled on the phone and can
  /// take tens of seconds, which otherwise falls into the show.
  static Future<void> _preloadModel(Map<String, dynamic> cfg) async {
    bool on(String k) => cfg[k] is num && (cfg[k] as num) >= 0.5;
    if (on('native_bml_enabled') && on('native_bml_preload')) {
      await AudioReactiveBridge().preloadModel();
    }
  }

  static const String _playMarketUrl =
      'market://details?id=com.crowd.lightshow';
  static const String _playWebUrl =
      'https://play.google.com/store/apps/details?id=com.crowd.lightshow';
  static const String _iosFallbackUrl = 'https://crowdapp.live';

  static Future<bool> _defaultLaunchStore(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  static Future<void> _openStore({
    Map<String, dynamic>? config,
    Future<bool> Function(Uri uri)? launchStore,
  }) async {
    final launcher = launchStore ?? _defaultLaunchStore;
    if (Platform.isIOS) {
      final raw = config?['store_url_ios']?.toString().trim();
      final uri =
          Uri.tryParse(raw != null && raw.isNotEmpty ? raw : _iosFallbackUrl) ??
          Uri.parse(_iosFallbackUrl);
      try {
        await launcher(uri);
      } catch (_) {}
      return;
    }

    final customAndroid = config?['store_url_android']?.toString().trim();
    final primary =
        Uri.tryParse(
          customAndroid != null && customAndroid.isNotEmpty
              ? customAndroid
              : _playMarketUrl,
        ) ??
        Uri.parse(_playMarketUrl);
    var launched = false;
    try {
      launched = await launcher(primary);
    } catch (_) {
      launched = false;
    }
    if (!launched) {
      try {
        await launcher(Uri.parse(_playWebUrl));
      } catch (_) {}
    }
  }

  /// The update gate, in the app's own sheet rather than a Material dialog.
  /// Opens the app store URL and does not dismiss while an update is required.
  /// The server is asked again when the sheet opens, on every return to the
  /// app and after the store button, so a gate switched on by mistake lifts.
  static Future<void> showForceUpdateDialog(
    BuildContext context,
    String message, {
    Map<String, dynamic>? config,
    Future<bool> Function(Uri uri)? launchStore,
    Future<Map<String, dynamic>?> Function()? refreshConfig,
  }) async {
    if (!context.mounted) return;
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    // The route, not a context: a closing sheet can rebuild after a new one.
    ModalRoute<Object?>? sheetRoute;
    var closed = false;
    Future<void> recheck() async {
      final fresh = await (refreshConfig ?? fetchFreshConfig)();
      // Only a real answer lifts the gate; a failed fetch leaves it up.
      if (fresh == null || isUpdateRequired(fresh)) return;
      // Remove the sheet itself: a deep link may have pushed a screen over it.
      final route = sheetRoute;
      if (closed || route == null || !route.isActive) return;
      closed = true;
      route.navigator!.removeRoute(route);
    }

    final onResume = AppLifecycleListener(onResume: () => unawaited(recheck()));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(recheck()));
    // Anything else that removes the sheet (a reminder tap pops to the first
    // route) does not lift the gate: show it again.
    do {
      await showCrowdSheet<void>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        builder: (ctx) {
          final current = ModalRoute.of(ctx);
          if (current != null && current.isActive) sheetRoute = current;
          return PopScope(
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
                      style: CrowdTokens.pageTitle.copyWith(color: t.text),
                    ),
                    const SizedBox(height: CrowdTokens.s12),
                    Text(
                      message,
                      style: CrowdTokens.intro.copyWith(color: t.textMuted),
                    ),
                    const SizedBox(height: CrowdTokens.s24),
                    CrowdButton(
                      label: l10n.startupUpdateOpenStore,
                      variant: CrowdButtonVariant.primary,
                      onTap: () => unawaited(() async {
                        await _openStore(
                          config: config,
                          launchStore: launchStore,
                        );
                        await recheck();
                      }()),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } while (!closed && context.mounted);
    onResume.dispose();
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

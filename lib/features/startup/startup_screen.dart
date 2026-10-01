import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:io' show Platform;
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
import '../home/widgets/home_pages.dart';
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

    // Splash was removed on this screen's first frame (initState).
    if (mounted) {
      unawaited(
        Navigator.of(context).pushReplacement(appRoute(const HomeScreen())),
      );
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
      await prefs.setInt(
        _configCacheAgeKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      // Offline / server error — keep the existing cache untouched.
    }
  }

  /// Show the one-time onboarding on first launch.
  Future<void> _maybeShowOnboarding() async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('onboarding_done') ?? false) return;
    if (!mounted) return;
    await OnboardingSheet.show(context);
    // Marked only once the last slide is passed: set before it, an app killed
    // mid-onboarding never showed the photosensitivity ack again.
    await prefs.setBool('onboarding_done', true);
  }

  /// The update gate, in the app's own sheet rather than a Material dialog.
  ///
  /// It cannot be dismissed — not by the barrier, a swipe, or Android back:
  /// a dismissed gate left the user on an empty Startup screen with no way
  /// forward. The one button refreshes the config from the network before it
  /// checks again. The gate reads the cached config, and the cache used to be
  /// refreshed only after Home opened — which the gate prevents — so a
  /// `force_update` switched off server-side stayed on for that user forever.
  Future<void> _showForceUpdateDialog(String message) async {
    if (!mounted) return;
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      useSafeArea: true,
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
          child: Padding(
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
    await _refreshRemoteConfig();
    if (mounted) unawaited(_runStartup());
  }

  void _logDeviceInfo(DeviceProfile profile, RuntimeState runtime) {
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

  @override
  Widget build(BuildContext context) {
    // Not a dead frame: the native splash is removed on the first frame, so this
    // screen is what onboarding, the mic prompt and device profiling sit on. It
    // continues the splash rather than interrupting it — the same sand canvas,
    // the same mark at the same size and place, and the wordmark on the inset
    // Home pins it at. Deliberately still and not held: it stays exactly as
    // long as the startup work, so a warm start goes straight to Home.
    //
    // Always the light palette: the native splash cannot know the in-app dark
    // switch, so a dark canvas here flashed from sand to near-black on the
    // first frame. Home fades in over it and brings the dark palette with it.
    const t = CrowdTokens.light;
    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: [
          Center(
            child: CustomPaint(
              size: Size(
                _splashMarkWidth,
                _splashMarkWidth * CrowdMarkPainter.aspect,
              ),
              painter: const CrowdMarkPainter(),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                CrowdTokens.gutter,
                CrowdTokens.s8,
                CrowdTokens.gutter,
                0,
              ),
              child: Text(
                'Crowd.',
                style: CrowdTokens.wordmark.copyWith(color: t.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The width the native splash draws the mark at, so the first Flutter frame
/// sits exactly on it. Android 12+ draws the circle-safe android12 image in a
/// 288 dp icon box (mark = 69 % of 799/1024 of it); iOS and older Android draw
/// the 1024 px image as 4x, 256 dp/pt wide. Android < 12 therefore shows the
/// mark ~45 dp smaller than its splash did — ponytail: no API level here on the
/// first frame, read `DeviceChecker` apiLevel if the jump on old phones ever
/// matters.
final double _splashMarkWidth = Platform.isAndroid ? 155 : 200;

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

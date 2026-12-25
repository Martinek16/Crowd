import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'analytics.dart';
import 'device/device_checker.dart';

/// Centralised runtime permission flow.
///
/// All permission requests in the app go through this service so the
/// prompt/snackbar/Settings-fallback behaviour stays consistent and
/// analytics fire in exactly one place per permission.
abstract final class PermissionsService {
  @visibleForTesting
  static Future<bool> Function()? hasNanBleOverride;

  @visibleForTesting
  static Future<bool> Function()? ensureNanBleOverride;

  @visibleForTesting
  static Future<bool> Function(BuildContext? context)? ensureMicOverride;

  @visibleForTesting
  static Future<bool> Function()? ensureCameraOverride;

  @visibleForTesting
  static Future<bool> Function()? isCameraPermanentlyDeniedOverride;

  @visibleForTesting
  static Future<bool> Function()? isNanBlePermanentlyDeniedOverride;

  @visibleForTesting
  static Future<bool> Function()? openAppSettingsOverride;

  @visibleForTesting
  static Future<int> Function()? androidSdkIntProvider;

  @visibleForTesting
  static bool Function()? isAndroidOverride;

  @visibleForTesting
  static bool Function()? isIosOverride;

  @visibleForTesting
  static Future<PermissionStatus> Function(Permission permission)?
      permissionStatusOverride;

  @visibleForTesting
  static Future<Map<Permission, PermissionStatus>> Function(
    List<Permission> permissions,
  )? requestPermissionsOverride;

  @visibleForTesting
  static void resetTestOverrides() {
    hasNanBleOverride = null;
    ensureNanBleOverride = null;
    ensureMicOverride = null;
    ensureCameraOverride = null;
    isCameraPermanentlyDeniedOverride = null;
    isNanBlePermanentlyDeniedOverride = null;
    openAppSettingsOverride = null;
    androidSdkIntProvider = null;
    isAndroidOverride = null;
    isIosOverride = null;
    permissionStatusOverride = null;
    requestPermissionsOverride = null;
    _cachedAndroidSdkInt = null;
  }

  static const _deviceStateChannel = MethodChannel('crowd/device_state');
  static int? _cachedAndroidSdkInt;

  static bool get _isIos => isIosOverride?.call() ?? Platform.isIOS;
  static bool get _isAndroid => isAndroidOverride?.call() ?? Platform.isAndroid;

  static Future<int> _androidSdkInt() async {
    final override = androidSdkIntProvider;
    if (override != null) return override();
    if (!_isAndroid) return 0;
    final cached = _cachedAndroidSdkInt;
    if (cached != null && cached > 0) return cached;

    try {
      final info = await _deviceStateChannel
          .invokeMethod<Map>('getDeviceState')
          .timeout(const Duration(milliseconds: 500));
      final live = (info?['apiLevel'] as num?)?.toInt() ?? 0;
      if (live > 0) {
        _cachedAndroidSdkInt = live;
        return live;
      }
    } catch (_) {}

    try {
      final id = await DeviceChecker.loadDeviceIdentity();
      final fallback = int.tryParse(id['api_level'] ?? '') ?? 0;
      if (fallback > 0) {
        _cachedAndroidSdkInt = fallback;
      }
      return fallback;
    } catch (_) {
      return 0;
    }
  }

  static Future<PermissionStatus> _statusOf(Permission permission) {
    final override = permissionStatusOverride;
    if (override != null) return override(permission);
    return permission.status;
  }

  static Future<Map<Permission, PermissionStatus>> _requestAll(
    List<Permission> permissions,
  ) {
    final override = requestPermissionsOverride;
    if (override != null) return override(permissions);
    return permissions.request();
  }

  /// Exact runtime NAN + BLE permissions required for Android [sdkInt].
  ///
  /// - API >= 33 (Android 13+): uses `NEARBY_WIFI_DEVICES` + BLE, never location.
  /// - API 31-32 (Android 12/12L): uses `ACCESS_FINE_LOCATION` + BLE.
  /// - API 1-30 (Android <= 11): uses `ACCESS_FINE_LOCATION`.
  /// - Unknown (<= 0): safe conservative fallback matching older callers.
  static List<Permission> requiredNanBlePermissionsForSdk(int sdkInt) {
    if (sdkInt >= 33) {
      return const [
        Permission.nearbyWifiDevices,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.bluetoothScan,
      ];
    }
    if (sdkInt >= 31) {
      return const [
        Permission.location,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.bluetoothScan,
      ];
    }
    if (sdkInt > 0) {
      return const [Permission.location];
    }
    return const [
      Permission.nearbyWifiDevices,
      Permission.location,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ];
  }

  /// Primary discovery permission governing NAN availability on Android [sdkInt].
  static Permission nanDiscoveryPermissionForSdk(int sdkInt) =>
      sdkInt >= 33 ? Permission.nearbyWifiDevices : Permission.location;

  /// Opens the platform app-settings screen so a permanently denied permission
  /// can be granted.
  static Future<bool> openSettings() {
    final override = openAppSettingsOverride;
    if (override != null) return override();
    return openAppSettings();
  }

  // ---------------------------------------------------------------------------
  // Microphone
  // ---------------------------------------------------------------------------

  /// Ensure the microphone permission is granted.
  ///
  /// - First call ever: shows the system prompt and reports the outcome to
  ///   analytics.
  /// - Already granted: returns true immediately, no prompt.
  /// - Denied (not permanent): shows the system prompt again.
  /// - Permanently denied: if [context] is supplied, surfaces a snackbar with
  ///   a "Settings" action; otherwise just returns false.
  static Future<bool> ensureMic({BuildContext? context}) async {
    final override = ensureMicOverride;
    if (override != null) return override(context);

    var status = await Permission.microphone.status;
    if (status.isGranted) return true;

    final wasAsked = status.isDenied || status.isPermanentlyDenied;

    // Always ask, also when [status] says permanently denied: Android reports
    // that after "Only this time" ran out, yet still shows the dialog. When it
    // really is permanent the request returns at once, without one (issue-179).
    status = await Permission.microphone.request();
    // Only record analytics the first time the user sees the dialog —
    // re-prompts after they already answered would skew counts.
    if (!wasAsked) {
      Analytics.permissionsRequested(
        permission: 'microphone',
        granted: status.isGranted,
      );
    }
    if (status.isPermanentlyDenied && context != null && context.mounted) {
      _showMicSettingsSnackbar(context);
    }
    return status.isGranted;
  }

  static Future<PermissionStatus> micStatus() => Permission.microphone.status;

  // ---------------------------------------------------------------------------
  // Group mode (camera + NAN/BLE on Android)
  // ---------------------------------------------------------------------------

  /// Request camera permission. Call right before opening the QR scanner so
  /// the system prompt always lands in clear context.
  /// Returns true if granted (or already was).
  static Future<bool> ensureCamera() async {
    final override = ensureCameraOverride;
    if (override != null) return override();

    var status = await Permission.camera.status;
    if (status.isGranted) return true;
    final wasAsked = status.isDenied || status.isPermanentlyDenied;
    status = await Permission.camera.request();
    if (!wasAsked) {
      Analytics.permissionsRequested(
        permission: 'camera',
        granted: status.isGranted,
      );
    }
    return status.isGranted;
  }

  /// True if the camera permission is permanently denied on this device.
  static Future<bool> get isCameraPermanentlyDenied async {
    final override = isCameraPermanentlyDeniedOverride;
    if (override != null) return override();
    return Permission.camera.isPermanentlyDenied;
  }

  /// Request NAN / BLE permissions (Android only) — call when the user first
  /// enters Group Mode. iOS handles these automatically via Info.plist.
  ///
  /// Android 13+: NEARBY_WIFI_DEVICES (NAN discovery).
  /// Android  -12: ACCESS_FINE_LOCATION (NAN discovery fallback).
  /// Android 12+: BLUETOOTH_ADVERTISE/CONNECT/SCAN (BLE GATT server).
  ///
  /// Returns true when NAN is usable (Android) or always on iOS.
  /// Whether NAN is already usable, without ever showing a system prompt.
  ///
  /// Home needs this to decide what its nearby tile says on first frame;
  /// [ensureNanBle] would pop the dialog uninvited.
  static Future<bool> get hasNanBle async {
    final override = hasNanBleOverride;
    if (override != null) return override();
    if (_isIos) return true;
    final sdkInt = await _androidSdkInt();
    if (sdkInt > 0) {
      return (await _statusOf(nanDiscoveryPermissionForSdk(sdkInt))).isGranted;
    }
    return (await _statusOf(Permission.nearbyWifiDevices)).isGranted ||
        (await _statusOf(Permission.location)).isGranted;
  }

  /// True if Nearby Wi-Fi / Location discovery permission is permanently denied.
  static Future<bool> get isNanBlePermanentlyDenied async {
    final override = isNanBlePermanentlyDeniedOverride;
    if (override != null) return override();
    if (_isIos) return false;
    final sdkInt = await _androidSdkInt();
    if (sdkInt > 0) {
      return (await _statusOf(nanDiscoveryPermissionForSdk(sdkInt)))
          .isPermanentlyDenied;
    }
    return (await _statusOf(Permission.nearbyWifiDevices))
            .isPermanentlyDenied ||
        (await _statusOf(Permission.location)).isPermanentlyDenied;
  }

  static Future<bool> ensureNanBle() async {
    final override = ensureNanBleOverride;
    if (override != null) return override();
    if (_isIos) return true;

    final sdkInt = await _androidSdkInt();
    final required = requiredNanBlePermissionsForSdk(sdkInt);

    final statuses = <Permission, PermissionStatus>{};
    for (final p in required) {
      statuses[p] = await _statusOf(p);
    }

    final discovery = sdkInt > 0 ? nanDiscoveryPermissionForSdk(sdkInt) : null;
    final alreadyAsked = discovery != null
        ? !(statuses[discovery]!.isDenied)
        : !(statuses[Permission.nearbyWifiDevices]!.isDenied) ||
            !(statuses[Permission.location]!.isDenied);

    final toRequest = [
      for (final p in required)
        if (statuses[p]!.isDenied) p,
    ];
    if (toRequest.isNotEmpty) {
      final requested = await _requestAll(toRequest);
      statuses.addAll(requested);
    }

    final bool hasNan;
    if (discovery != null) {
      hasNan = (await _statusOf(discovery)).isGranted ||
          (statuses[discovery]?.isGranted ?? false);
    } else {
      hasNan = (await _statusOf(Permission.nearbyWifiDevices)).isGranted ||
          (await _statusOf(Permission.location)).isGranted ||
          (statuses[Permission.nearbyWifiDevices]?.isGranted ?? false) ||
          (statuses[Permission.location]?.isGranted ?? false);
    }
    if (!alreadyAsked) {
      Analytics.permissionsRequested(
        permission: 'nearby_devices',
        granted: hasNan,
      );
    }
    return hasNan;
  }

  /// Request every group-mode permission at once. Kept for the settings
  /// screen "request all permissions" action — startup no longer calls this.
  static Future<bool> ensureGroup() async {
    await ensureCamera();
    return ensureNanBle();
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  /// Permanently denied: the system will not ask again, so the only way back
  /// is the app's page in system settings. Localised — this was the last
  /// hardcoded English on the path into a show.
  static void _showMicSettingsSnackbar(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.micAccessNeeded),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: l10n.homeTileSettings,
          onPressed: openAppSettings,
        ),
      ),
    );
  }
}

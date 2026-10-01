import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'analytics.dart';

/// Centralised runtime permission flow.
///
/// All permission requests in the app go through this service so the
/// prompt/snackbar/Settings-fallback behaviour stays consistent and
/// analytics fire in exactly one place per permission.
abstract final class PermissionsService {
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
    var status = await Permission.microphone.status;
    if (status.isGranted) return true;

    final wasAsked = status.isDenied || status.isPermanentlyDenied;

    if (status.isPermanentlyDenied) {
      if (context != null && context.mounted) {
        _showMicSettingsSnackbar(context);
      }
      return false;
    }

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
    var status = await Permission.camera.status;
    if (status.isGranted) return true;
    final wasAsked = status.isDenied || status.isPermanentlyDenied;
    if (status.isPermanentlyDenied) return false;
    status = await Permission.camera.request();
    if (!wasAsked) {
      Analytics.permissionsRequested(
        permission: 'camera',
        granted: status.isGranted,
      );
    }
    return status.isGranted;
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
    if (Platform.isIOS) return true;
    return await Permission.nearbyWifiDevices.isGranted ||
        await Permission.location.isGranted;
  }

  static Future<bool> ensureNanBle() async {
    if (Platform.isIOS) return true;

    final alreadyAsked =
        !(await Permission.nearbyWifiDevices.isDenied) ||
        !(await Permission.location.isDenied);

    final toRequest = <Permission>[];
    if (await Permission.nearbyWifiDevices.isDenied) {
      toRequest.add(Permission.nearbyWifiDevices);
    }
    if (await Permission.location.isDenied) {
      toRequest.add(Permission.location);
    }
    if (await Permission.bluetoothAdvertise.isDenied) {
      toRequest.add(Permission.bluetoothAdvertise);
    }
    if (await Permission.bluetoothConnect.isDenied) {
      toRequest.add(Permission.bluetoothConnect);
    }
    if (await Permission.bluetoothScan.isDenied) {
      toRequest.add(Permission.bluetoothScan);
    }
    if (toRequest.isNotEmpty) {
      await toRequest.request();
    }

    final hasNan =
        await Permission.nearbyWifiDevices.isGranted ||
        await Permission.location.isGranted;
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

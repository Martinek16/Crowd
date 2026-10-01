import 'dart:io';
import 'package:permission_handler/permission_handler.dart';

/// Permission requests split by feature so the user only sees a prompt
/// at the moment a feature is actually used.
///
/// Camera     – both platforms – QR code scanner
/// Android 13+:  NEARBY_WIFI_DEVICES (NAN discovery)
/// Android 9-12: ACCESS_FINE_LOCATION (NAN discovery)
/// Android 12+:  BLUETOOTH_ADVERTISE + BLUETOOTH_CONNECT (BLE GATT server)
///
/// iOS: NAN/BLE handled automatically by the OS via Info.plist descriptors.

/// Request camera permission. Call this right before opening the QR scanner.
Future<bool> requestCameraPermission() async {
  if (await Permission.camera.isGranted) return true;
  final status = await Permission.camera.request();
  return status.isGranted;
}

/// Request NAN / BLE permissions (Android only). Call this when the user
/// enters Group Mode for the first time.
///
/// Returns true if at minimum the NAN permission is granted (Android) or
/// always true on iOS.
Future<bool> requestNanBlePermissions() async {
  if (Platform.isIOS) return true; // NAN/BLE handled by OS

  final toRequest = <Permission>[];

  if (await Permission.nearbyWifiDevices.isDenied) {
    toRequest.add(Permission.nearbyWifiDevices);
  }
  // Location required for NAN on Android < 13
  if (await Permission.location.isDenied) {
    toRequest.add(Permission.location);
  }
  if (await Permission.bluetoothAdvertise.isDenied) {
    toRequest.add(Permission.bluetoothAdvertise);
  }
  if (await Permission.bluetoothConnect.isDenied) {
    toRequest.add(Permission.bluetoothConnect);
  }

  if (toRequest.isNotEmpty) {
    await toRequest.request();
  }

  final hasNan = await Permission.nearbyWifiDevices.isGranted ||
      await Permission.location.isGranted;
  return hasNan;
}

/// Request ALL group-mode runtime permissions at once. Used by the settings
/// screen "request all permissions" action and as a fallback elsewhere.
Future<bool> requestGroupPermissions() async {
  await requestCameraPermission();
  return requestNanBlePermissions();
}

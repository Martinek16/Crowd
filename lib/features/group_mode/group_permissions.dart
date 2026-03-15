import 'dart:io';
import 'package:permission_handler/permission_handler.dart';

/// Request ALL runtime permissions the app needs.
///
/// Called once at startup (after mic is granted) so the user is never
/// interrupted with permission dialogs mid-session.
///
/// Camera     – both platforms – QR code scanner
/// Android 13+:  NEARBY_WIFI_DEVICES (NAN discovery)
/// Android 9-12: ACCESS_FINE_LOCATION (NAN discovery)
/// Android 12+:  BLUETOOTH_ADVERTISE + BLUETOOTH_CONNECT (BLE GATT server)
///
/// iOS: NAN/BLE handled automatically by the OS via Info.plist descriptors.
///
/// Returns true if at minimum the NAN permission is granted (Android) or
/// always true on iOS.
Future<bool> requestGroupPermissions() async {
  // Camera — needed for QR scanner on both platforms
  if (await Permission.camera.isDenied) {
    await Permission.camera.request();
  }

  if (Platform.isIOS) return true; // NAN/BLE handled by OS

  final toRequest = <Permission>[];

  // NAN (Wi-Fi Aware) permissions
  if (await Permission.nearbyWifiDevices.isDenied) {
    toRequest.add(Permission.nearbyWifiDevices);
  }
  // Location required for NAN on Android < 13
  if (await Permission.location.isDenied) {
    toRequest.add(Permission.location);
  }
  // BLE advertising permissions (Android 12+)
  if (await Permission.bluetoothAdvertise.isDenied) {
    toRequest.add(Permission.bluetoothAdvertise);
  }
  if (await Permission.bluetoothConnect.isDenied) {
    toRequest.add(Permission.bluetoothConnect);
  }

  if (toRequest.isNotEmpty) {
    await toRequest.request();
  }

  // NAN requires at least one of: nearbyWifiDevices or location
  final hasNan = await Permission.nearbyWifiDevices.isGranted ||
      await Permission.location.isGranted;
  return hasNan;
}

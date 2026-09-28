import 'dart:io';

import 'package:flutter/services.dart';

/// Simple connectivity checker for Group Mode.
/// Verifies that the device has a usable local network (WiFi) connection
/// before attempting UDP broadcast operations.
class ConnectivityChecker {
  /// Check if the device has a WiFi/local network interface available.
  /// Returns true if at least one non-loopback IPv4 interface is found.
  static Future<bool> hasLocalNetwork() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      return interfaces.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Check if the device is on a real Wi-Fi / LAN network (not cellular).
  ///
  /// Distinguishes Wi-Fi from mobile data: a phone on cellular has a
  /// non-loopback IPv4 (rmnet) interface, so [hasLocalNetwork] returns true
  /// even with no Wi-Fi. UDP broadcast does not reach peers over cellular, so
  /// the host must still start a LocalOnlyHotspot in that case. We therefore
  /// require a Wi-Fi/LAN-style interface name AND a private (RFC1918 /
  /// link-local) address.
  static Future<bool> hasWifiNetwork() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        final isWifiName = name.startsWith('wlan') || // Android Wi-Fi
            name.startsWith('en') ||                  // iOS/macOS Wi-Fi/ethernet
            name.startsWith('eth') ||                 // ethernet
            name.startsWith('ap');                    // hotspot/AP interface
        if (!isWifiName) continue;
        for (final addr in iface.addresses) {
          if (_isPrivateIpv4(addr.address)) return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// The name of the Wi-Fi network this phone is on, or null when the system
  /// will not say — which is the common case, not the exception: Android hides
  /// the SSID unless location is both permitted and switched on, and iOS needs
  /// an entitlement the app does not carry. Every caller must have something
  /// to show without it.
  static Future<String?> currentSsid() async {
    try {
      const channel = MethodChannel('com.crowd.lightshow/platform');
      final ssid = await channel.invokeMethod<String>('currentSsid');
      return (ssid == null || ssid.isEmpty) ? null : ssid;
    } catch (_) {
      return null;
    }
  }

  /// True for RFC1918 private ranges and 169.254/16 link-local.
  static bool _isPrivateIpv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]) ?? -1;
    final b = int.tryParse(parts[1]) ?? -1;
    if (a == 10) return true;
    if (a == 192 && b == 168) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 169 && b == 254) return true;
    return false;
  }

  /// Check if the device can reach the local broadcast address.
  /// This is a lightweight check to validate local network connectivity.
  static Future<bool> canBroadcast() async {
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
      );
      socket.broadcastEnabled = true;
      socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Combined check: has local network AND can broadcast.
  static Future<bool> isReadyForGroupMode() async {
    final hasNetwork = await hasLocalNetwork();
    if (!hasNetwork) return false;
    return await canBroadcast();
  }
}

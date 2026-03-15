import 'dart:io';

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

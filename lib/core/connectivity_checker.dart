import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

/// Simple connectivity checker for Group Mode.
/// Verifies that the device has a usable local network (WiFi) connection
/// before attempting UDP broadcast operations.
class ConnectivityChecker {
  @visibleForTesting
  static Future<bool> Function()? hasLocalNetworkOverride;

  /// Check if the device has a WiFi/local network interface available.
  /// Returns true if at least one non-loopback IPv4 interface is found.
  static Future<bool> hasLocalNetwork() async {
    final override = hasLocalNetworkOverride;
    if (override != null) return override();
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

  /// Check if the device is on a real Wi-Fi / LAN / local tethering network
  /// (not cellular).
  ///
  /// Distinguishes local networks from mobile data: a phone on cellular has a
  /// non-loopback IPv4 (`rmnet*`) interface, so [hasLocalNetwork] returns true
  /// even with no Wi-Fi. UDP broadcast does not reach peers over cellular, so
  /// the host must still start a LocalOnlyHotspot in that case. We therefore
  /// require a Wi-Fi/LAN/tethering-style interface name AND a private
  /// (RFC1918 / link-local) address.
  static Future<bool> hasWifiNetwork({
    Future<List<NetworkInterface>> Function()? listInterfaces,
  }) async {
    try {
      final loader =
          listInterfaces ??
          () => NetworkInterface.list(
            type: InternetAddressType.IPv4,
            includeLoopback: false,
          );
      final interfaces = await loader();
      for (final iface in interfaces) {
        if (!isLocalLanInterfaceName(iface.name)) continue;
        for (final addr in iface.addresses) {
          if (isPrivateIpv4(addr.address)) return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// The first private IPv4 on a Wi-Fi/LAN interface, or null. The host
  /// writes it into its Bonjour TXT record (issue-110) so an iPhone, whose
  /// browser reports a service but no address, can reach it by unicast.
  static Future<String?> localLanIpv4({
    Future<List<NetworkInterface>> Function()? listInterfaces,
  }) async {
    try {
      final loader =
          listInterfaces ??
          () => NetworkInterface.list(
            type: InternetAddressType.IPv4,
            includeLoopback: false,
          );
      for (final iface in await loader()) {
        if (!isLocalLanInterfaceName(iface.name)) continue;
        for (final addr in iface.addresses) {
          // Link-local 169.254/16 is skipped: it is what an interface holds
          // while it has no network, not an address a guest can route to.
          if (isPrivateIpv4(addr.address) &&
              !addr.address.startsWith('169.254.')) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Whether this app may send UDP broadcast. False on an iPhone signed
  /// without the multicast entitlement (any free Apple ID build): iOS 16+
  /// refuses the send with "No route to host". Probes with one empty
  /// datagram to the discard port (9), so nothing on port 4444 sees it.
  /// [send] is injected by tests.
  static Future<bool> maySendBroadcast({
    Future<int> Function()? send,
  }) async {
    try {
      final sender = send ?? _probeBroadcast;
      return await sender() > 0;
    } catch (_) {
      return false;
    }
  }

  static Future<int> _probeBroadcast() async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    try {
      socket.broadcastEnabled = true;
      return socket.send([0], InternetAddress('255.255.255.255'), 9);
    } finally {
      socket.close();
    }
  }

  /// True when [rawName] identifies a local Wi-Fi, Ethernet, hotspot,
  /// Bluetooth PAN (`bt-pan`, `bnep*`), or USB tethering (`rndis*`, `usb*`)
  /// interface — strictly excluding cellular (`rmnet*`, `ccmni*`, `pdp*`) and
  /// virtual/loopback interfaces.
  static bool isLocalLanInterfaceName(String rawName) {
    final name = rawName.toLowerCase();
    return name.startsWith('wlan') || // Android Wi-Fi
        name.startsWith('en') || // iOS/macOS Wi-Fi/ethernet
        name.startsWith('eth') || // ethernet
        name.startsWith('ap') || // hotspot/AP interface
        name.startsWith('bridge') || // iPhone sharing its own hotspot
        name.startsWith('bt-pan') || // Android Bluetooth PAN tethering
        name.startsWith('bnep') || // Linux/Android BNEP PAN interface
        name.startsWith('rndis') || // Android/Linux USB RNDIS tethering
        name.startsWith('usb'); // USB network gadget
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

  static const _platform = MethodChannel('com.crowd.lightshow/platform');

  /// Android: whether the Wi-Fi radio is on, network joined or not (issue-110).
  /// Null on iOS (no API for apps) and on any error.
  static Future<bool?> wifiRadioOn() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _platform.invokeMethod<bool>('isWifiEnabled');
    } catch (_) {
      return null;
    }
  }

  /// Android: switch the Wi-Fi radio on. Android 10+ cannot do it silently,
  /// so this opens the system's small Wi-Fi panel over the app (one switch);
  /// Android 9 and older switch it directly. No-op elsewhere.
  static Future<void> turnOnWifi() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod<Object?>('enableWifi');
    } catch (_) {}
  }

  /// True for RFC1918 private ranges and 169.254/16 link-local.
  static bool isPrivateIpv4(String ip) {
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

  /// Returns the `/24` directed subnet broadcast address (`x.y.z.255`) for a
  /// private IPv4 address, or null if [ip] is not a valid private/link-local
  /// IPv4 address.
  static String? ipv4SubnetBroadcast(String ip) {
    if (!isPrivateIpv4(ip)) return null;
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}.255';
  }

  /// Extracts deduplicated `/24` directed subnet broadcast addresses from all
  /// local LAN/tethering interfaces.
  static List<String> extractSubnetBroadcasts(
    Iterable<({String name, Iterable<String> addresses})> interfaces,
  ) {
    final seen = <String>{};
    final out = <String>[];
    for (final iface in interfaces) {
      if (!isLocalLanInterfaceName(iface.name)) continue;
      for (final addr in iface.addresses) {
        final bcast = ipv4SubnetBroadcast(addr);
        if (bcast != null && seen.add(bcast)) {
          out.add(bcast);
        }
      }
    }
    return out;
  }

  /// Active mobile `/24` directed subnet broadcast addresses on Android/iOS.
  /// Returns an empty list on desktop so host-OS interfaces never leak into
  /// unit tests unless injected.
  static Future<List<String>> localSubnetBroadcasts() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return const <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      return extractSubnetBroadcasts(
        interfaces.map(
          (i) => (name: i.name, addresses: i.addresses.map((a) => a.address)),
        ),
      );
    } catch (_) {
      return const <String>[];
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

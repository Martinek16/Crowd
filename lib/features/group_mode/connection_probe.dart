import 'dart:io';

import '../../core/connectivity_checker.dart';
import 'connection_plan.dart';

/// Read what this phone can reach right now and plan the connection.
///
/// Real Wi-Fi/LAN (a private IPv4 on wlan/en), not cellular: UDP broadcast only
/// reaches peers on a shared LAN. issue-110: the probe also asks whether this
/// build may broadcast at all (a free-Apple-ID iPhone may not) and, on Android,
/// whether the radio is on.
Future<ConnectionPlan> probeConnectionPlan({
  required Future<bool> Function() nanAvailable,
  required bool nanDataPath,
  required bool lanDirect,
}) async {
  final isIos = Platform.isIOS;
  final hasWifi = await ConnectivityChecker.hasWifiNetwork();
  final radio = isIos ? null : await ConnectivityChecker.wifiRadioOn();
  // Wi-Fi Aware only matters without Wi-Fi; iOS has none to offer.
  final nan = !hasWifi && !isIos && await nanAvailable();
  // Only an iPhone can lack broadcast; probing costs one datagram.
  final broadcast =
      !(isIos && hasWifi) || await ConnectivityChecker.maySendBroadcast();
  return planConnection(
    ConnectionProbe(
      isIos: isIos,
      onLan: hasWifi,
      wifiRadioOn: radio,
      nanAvailable: nan,
      nanDataPath: nanDataPath,
      canBroadcast: broadcast,
      lanDirect: lanDirect,
    ),
  );
}

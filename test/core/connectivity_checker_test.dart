import 'dart:io';

import 'package:crowd/core/connectivity_checker.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeNetworkInterface implements NetworkInterface {
  @override
  final String name;
  @override
  int get index => 1;
  @override
  final List<InternetAddress> addresses;

  _FakeNetworkInterface(this.name, List<String> ips)
      : addresses = ips.map(InternetAddress.new).toList();
}

void main() {
  group('ConnectivityChecker.isLocalLanInterfaceName', () {
    test('accepts Wi-Fi, Ethernet, Hotspot, Bluetooth PAN, and USB tethering', () {
      for (final name in [
        'wlan0',
        'WLAN1',
        'en0',
        'eth0',
        'ap0',
        'bridge100',
        'bt-pan',
        'bnep0',
        'bnep1',
        'rndis0',
        'usb0',
      ]) {
        expect(
          ConnectivityChecker.isLocalLanInterfaceName(name),
          isTrue,
          reason: '$name must be recognized as a local LAN/tethering interface',
        );
      }
    });

    test('rejects cellular and tunnel/loopback interfaces', () {
      for (final name in [
        'rmnet_data0',
        'rmnet0',
        'ccmni0',
        'pdp_ip0',
        'wwan0',
        'clat4',
        'tun0',
        'dummy0',
        'lo',
      ]) {
        expect(
          ConnectivityChecker.isLocalLanInterfaceName(name),
          isFalse,
          reason: '$name must NOT be treated as a local LAN interface',
        );
      }
    });
  });

  group('ConnectivityChecker.hasWifiNetwork', () {
    test('returns true for bt-pan or rndis0 with private IP alongside cellular rmnet', () async {
      final hasBtPan = await ConnectivityChecker.hasWifiNetwork(
        listInterfaces: () async => [
          _FakeNetworkInterface('rmnet_data0', ['100.64.12.34']),
          _FakeNetworkInterface('bt-pan', ['192.168.44.2']),
        ],
      );
      expect(hasBtPan, isTrue);

      final hasUsbRndis = await ConnectivityChecker.hasWifiNetwork(
        listInterfaces: () async => [
          _FakeNetworkInterface('rmnet_data0', ['10.12.34.56']),
          _FakeNetworkInterface('rndis0', ['192.168.42.129']),
        ],
      );
      expect(hasUsbRndis, isTrue);
    });

    test('returns false when only cellular rmnet0 has a private RFC1918 IP', () async {
      final result = await ConnectivityChecker.hasWifiNetwork(
        listInterfaces: () async => [
          _FakeNetworkInterface('rmnet_data0', ['10.24.0.15']),
          _FakeNetworkInterface('dummy0', ['192.168.1.1']),
        ],
      );
      expect(result, isFalse);
    });

    test('returns false when bt-pan only has a public IP', () async {
      final result = await ConnectivityChecker.hasWifiNetwork(
        listInterfaces: () async => [
          _FakeNetworkInterface('bt-pan', ['8.8.8.8']),
        ],
      );
      expect(result, isFalse);
    });
  });

  group('ConnectivityChecker subnet broadcast helpers', () {
    test('ipv4SubnetBroadcast maps private IPv4 to /24 directed broadcast', () {
      expect(ConnectivityChecker.ipv4SubnetBroadcast('192.168.44.1'), '192.168.44.255');
      expect(ConnectivityChecker.ipv4SubnetBroadcast('192.168.42.129'), '192.168.42.255');
      expect(ConnectivityChecker.ipv4SubnetBroadcast('10.0.0.5'), '10.0.0.255');
      expect(ConnectivityChecker.ipv4SubnetBroadcast('172.16.5.9'), '172.16.5.255');
      expect(ConnectivityChecker.ipv4SubnetBroadcast('169.254.1.20'), '169.254.1.255');
      expect(ConnectivityChecker.ipv4SubnetBroadcast('8.8.8.8'), isNull);
      expect(ConnectivityChecker.ipv4SubnetBroadcast('not-an-ip'), isNull);
    });

    test('extractSubnetBroadcasts filters cellular and deduplicates subnets', () {
      final broadcasts = ConnectivityChecker.extractSubnetBroadcasts([
        (name: 'rmnet_data0', addresses: ['10.10.10.2']),
        (name: 'bt-pan', addresses: ['192.168.44.2']),
        (name: 'bnep0', addresses: ['192.168.44.3']),
        (name: 'rndis0', addresses: ['192.168.42.129']),
      ]);
      expect(broadcasts, ['192.168.44.255', '192.168.42.255']);
    });
  });

  group('issue-110 LAN helpers', () {
    test('an iPhone sharing its own hotspot has a local network', () async {
      Future<List<NetworkInterface>> hotspot() async => [
        _FakeNetworkInterface('pdp_ip0', ['10.20.30.40']),
        _FakeNetworkInterface('bridge100', ['172.20.10.1']),
      ];
      expect(
        await ConnectivityChecker.hasWifiNetwork(listInterfaces: hotspot),
        isTrue,
      );
      expect(
        await ConnectivityChecker.localLanIpv4(listInterfaces: hotspot),
        '172.20.10.1',
      );
    });

    test('localLanIpv4 picks the Wi-Fi address, never cellular or link-local', () async {
      final ip = await ConnectivityChecker.localLanIpv4(
        listInterfaces: () async => [
          _FakeNetworkInterface('rmnet_data0', ['10.20.30.40']),
          _FakeNetworkInterface('en0', ['169.254.3.4']),
          _FakeNetworkInterface('en0', ['192.168.1.20']),
        ],
      );
      expect(ip, '192.168.1.20');
    });

    test('localLanIpv4 is null with no LAN, a public IP, or an error', () async {
      expect(
        await ConnectivityChecker.localLanIpv4(
          listInterfaces: () async => [
            _FakeNetworkInterface('rmnet_data0', ['10.20.30.40']),
            _FakeNetworkInterface('wlan0', ['8.8.8.8']),
            _FakeNetworkInterface('en0', ['169.254.3.4']),
          ],
        ),
        isNull,
      );
      expect(
        await ConnectivityChecker.localLanIpv4(
          listInterfaces: () async => throw const SocketException('x'),
        ),
        isNull,
      );
    });

    test('maySendBroadcast: bytes sent -> true; 0 or a throw -> false', () async {
      expect(
        await ConnectivityChecker.maySendBroadcast(send: () async => 1),
        isTrue,
      );
      expect(
        await ConnectivityChecker.maySendBroadcast(send: () async => 0),
        isFalse,
      );
      // iOS without the multicast entitlement: "No route to host".
      expect(
        await ConnectivityChecker.maySendBroadcast(
          send: () async => throw const SocketException('No route to host'),
        ),
        isFalse,
      );
    });
  });
}

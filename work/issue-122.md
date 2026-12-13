# issue-122 — iPhone: no "use Bluetooth for new connections" alert on every open

## Field / owner
Owner 2026-12-13 (1.0.0+156, iPhone 12): every time Crowd opens, iOS asks "Crowd would like to
use Bluetooth for new connections". Annoying.

## Cause
That is the CoreBluetooth power alert, not the permission prompt: iOS shows it whenever a
`CBCentralManager` / `CBPeripheralManager` is created while Bluetooth is off for new connections
(Control Center toggle), unless the manager is created with ShowPowerAlert = false. The home
screen starts nearby discovery on every open (`home_screen.dart` `_startDiscovery`), which calls
`BlePlugin.startScanning` and creates the central manager.

## Change
`ios/Runner/BlePlugin.swift`: both managers get `CBCentralManagerOptionShowPowerAlertKey` /
`CBPeripheralManagerOptionShowPowerAlertKey` = false. With Bluetooth off the scan simply does not
run. An iPhone finds shows over Wi-Fi/LAN (mDNS, UDP beacons); BLE only adds Android-hosted
hotspots, which still work with Bluetooth on.

No config key: it removes a system alert and changes no show behaviour.

## Not verified
Swift is not compiled here; first check is the next cloud `ios-ipa` build and the owner's
iPhone.

## Revert
`git revert` of the issue-122 commit.

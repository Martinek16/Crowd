import Foundation
import Flutter
import CoreBluetooth
import NetworkExtension

/// BLE GATT client + NEHotspotConfiguration for iOS.
/// Scans for Android hosts advertising hotspot credentials via BLE,
/// then joins the hotspot so UDP sync can work without a router.
///
/// iOS host offline mode (Sprint 6):
/// When iOS is the Crowd host but has no WiFi, it advertises itself as a
/// BLE peripheral (CBPeripheralManager). Android clients scan, find it, create
/// a LocalOnlyHotspot, and advertise the hotspot back via BLE. iOS scans
/// (CBCentralManager) for that response and joins the hotspot via
/// NEHotspotConfiguration. UDP sync then works normally on the hotspot network.
class BlePlugin: NSObject {
    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?
    private var eventSink: FlutterEventSink?

    // BLE central (client — scans for Android hotspots)
    private var centralManager: CBCentralManager?
    private var connectedPeripherals: [CBPeripheral] = []
    private var seenRoomIds: Set<String> = []

    // BLE peripheral (server — iOS host advertises itself to Android clients)
    private let peripheralQueue = DispatchQueue(label: "crowd.ble.peripheral")
    private var peripheralManager: CBPeripheralManager?
    private var iosHostService: CBMutableService?
    private var iosHostCharValue: Data = Data()

    private let serviceUUID = CBUUID(string: "a1b2c3d4-e5f6-7890-abcd-ef1234567890")
    private let infoCharUUID  = CBUUID(string: "a1b2c3d4-e5f6-7890-abcd-ef1234567891")
    private let iosHostCharUUID = CBUUID(string: "a1b2c3d4-e5f6-7890-abcd-ef1234567892")

    func setup(messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(name: "crowd/ble", binaryMessenger: messenger)
        methodChannel?.setMethodCallHandler { [weak self] call, result in
            self?.handleMethod(call: call, result: result)
        }
        eventChannel = FlutterEventChannel(name: "crowd/ble_events", binaryMessenger: messenger)
        eventChannel?.setStreamHandler(self)
    }

    private func handleMethod(call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "startScanning":
            startScanning()
            result(true)
        case "stopScanning":
            stopScanning()
            result(nil)
        case "joinNetwork":
            let args = call.arguments as? [String: Any]
            let ssid = args?["ssid"] as? String ?? ""
            let passphrase = args?["passphrase"] as? String ?? ""
            joinNetwork(ssid: ssid, passphrase: passphrase, result: result)
        case "startHostAdvertising":
            let args = call.arguments as? [String: Any]
            let name   = args?["name"]   as? String ?? "Crowd"
            let roomId = args?["roomId"] as? String ?? ""
            startHostAdvertising(name: name, roomId: roomId)
            result(true)
        case "stopHostAdvertising":
            stopHostAdvertising()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func startScanning() {
        seenRoomIds.removeAll()
        if centralManager == nil {
            // No system "turn on Bluetooth" alert (issue-122): home starts discovery
            // on every open, and with Bluetooth off for new connections iOS showed
            // "Crowd would like to use Bluetooth for new connections" each time. An
            // iPhone finds shows over Wi-Fi/LAN; BLE only adds Android-hosted ones.
            centralManager = CBCentralManager(
                delegate: self, queue: nil,
                options: [CBCentralManagerOptionShowPowerAlertKey: false])
        } else if centralManager?.state == .poweredOn {
            centralManager?.scanForPeripherals(withServices: [serviceUUID], options: nil)
        }
    }

    private func stopScanning() {
        centralManager?.stopScan()
        for p in connectedPeripherals {
            centralManager?.cancelPeripheralConnection(p)
        }
        connectedPeripherals.removeAll()
    }

    private func joinNetwork(ssid: String, passphrase: String, result: @escaping FlutterResult) {
        guard !ssid.isEmpty else {
            result(false)
            return
        }
        guard #available(iOS 11.0, *) else {
            result(FlutterError(code: "UNSUPPORTED", message: "iOS 11+ required", details: nil))
            return
        }
        let config = NEHotspotConfiguration(ssid: ssid, passphrase: passphrase, isWEP: false)
        config.joinOnce = true
        NEHotspotConfigurationManager.shared.apply(config) { error in
            DispatchQueue.main.async {
                if let error = error as NSError? {
                    // Code 13 = already associated (already on the right network)
                    if error.code == 13 {
                        result(true)
                    } else {
                        result(FlutterError(
                            code: "JOIN_FAILED",
                            message: error.localizedDescription,
                            details: nil
                        ))
                    }
                } else {
                    result(true)
                }
            }
        }
    }

    // MARK: - iOS host BLE peripheral (Sprint 6)

    /// Start advertising as a BLE peripheral so Android clients can discover
    /// this iOS device as a Crowd host and create a hotspot for it.
    private func startHostAdvertising(name: String, roomId: String) {
        let payload = "\(name)|\(roomId)".data(using: .utf8) ?? Data()
        peripheralQueue.async { [weak self] in
            guard let self = self else { return }
            self.stopHostAdvertisingOnQueue()
            self.iosHostCharValue = payload

            let characteristic = CBMutableCharacteristic(
                type: self.iosHostCharUUID,
                properties: .read,
                value: nil,           // nil = dynamic value (supplied in didReceiveRead)
                permissions: .readable
            )
            let service = CBMutableService(type: self.serviceUUID, primary: true)
            service.characteristics = [characteristic]
            self.iosHostService = service

            self.peripheralManager = CBPeripheralManager(
                delegate: self, queue: self.peripheralQueue,
                options: [CBPeripheralManagerOptionShowPowerAlertKey: false])
            NSLog("[Crowd/BLE] iOS host BLE peripheral initializing…")
        }
    }

    private func stopHostAdvertising() {
        peripheralQueue.async { [weak self] in
            self?.stopHostAdvertisingOnQueue()
        }
    }

    private func stopHostAdvertisingOnQueue() {
        peripheralManager?.stopAdvertising()
        peripheralManager?.removeAllServices()
        peripheralManager = nil
        iosHostService = nil
        iosHostCharValue = Data()
        NSLog("[Crowd/BLE] iOS host BLE peripheral stopped")
    }
}

// MARK: - CBPeripheralManagerDelegate

extension BlePlugin: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard peripheral === self.peripheralManager,
              peripheral.state == .poweredOn,
              let service = iosHostService else { return }
        peripheral.add(service)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard peripheral === self.peripheralManager else { return }
        if let error { NSLog("[Crowd/BLE] Add service error: \(error)"); return }
        peripheral.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [serviceUUID],
            CBAdvertisementDataLocalNameKey: "CrowdHost",
        ])
        NSLog("[Crowd/BLE] iOS host advertising started")
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard peripheral === self.peripheralManager else {
            peripheral.respond(to: request, withResult: .attributeNotFound); return
        }
        guard request.characteristic.uuid == iosHostCharUUID else {
            peripheral.respond(to: request, withResult: .attributeNotFound); return
        }
        let value = iosHostCharValue
        guard request.offset <= value.count else {
            peripheral.respond(to: request, withResult: .invalidOffset); return
        }
        request.value = value.suffix(from: request.offset)
        peripheral.respond(to: request, withResult: .success)
    }
}

// MARK: - FlutterStreamHandler

extension BlePlugin: FlutterStreamHandler {
    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        return nil
    }
    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        eventSink = nil
        return nil
    }
}

// MARK: - CBCentralManagerDelegate

extension BlePlugin: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            central.scanForPeripherals(withServices: [serviceUUID], options: nil)
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard !connectedPeripherals.contains(peripheral) else { return }
        connectedPeripherals.append(peripheral)
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.delegate = self
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        connectedPeripherals.removeAll { $0 == peripheral }
    }
}

// MARK: - CBPeripheralDelegate

extension BlePlugin: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services where service.uuid == serviceUUID {
            peripheral.discoverCharacteristics([infoCharUUID], for: service)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard let chars = service.characteristics else { return }
        for char in chars where char.uuid == infoCharUUID {
            peripheral.readValue(for: char)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil,
              let data = characteristic.value,
              let info = String(data: data, encoding: .utf8) else { return }

        // Format: "ssid|passphrase|roomId"
        let parts = info.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count >= 3 else { return }

        let ssid = parts[0]
        let passphrase = parts[1]
        let roomId = parts[2]

        guard !seenRoomIds.contains(roomId) else { return }
        seenRoomIds.insert(roomId)

        DispatchQueue.main.async { [weak self] in
            self?.eventSink?([
                "type": "hotspotFound",
                "ssid": ssid,
                "passphrase": passphrase,
                "roomId": roomId,
            ])
        }

        // Disconnect after reading — we have what we need
        centralManager?.cancelPeripheralConnection(peripheral)
        connectedPeripherals.removeAll { $0 == peripheral }
    }
}

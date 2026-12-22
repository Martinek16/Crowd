import Flutter
import UIKit
import Network
import CallKit

/// Native iOS plugin for device state detection.
/// Reports: low power mode, thermal state, brightness, refresh rate, network type, foreground/background.
public class DeviceStatePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?
    private var eventSink: FlutterEventSink?
    private let callObserver = CXCallObserver()

    // Network monitoring
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.crowd.networkMonitor", qos: .utility)

    // Debounce
    private var debounceTimer: Timer?
    private let debounceInterval: TimeInterval = 0.1

    // Cached state
    private var cachedState: [String: Any?] = [:]
    private var isForeground = true
    private var networkType = "unknown"

    // MARK: - FlutterPlugin

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = DeviceStatePlugin()
        instance.setup(messenger: registrar.messenger())
    }

    public func setup(messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(name: "crowd/device_state", binaryMessenger: messenger)
        eventChannel = FlutterEventChannel(name: "crowd/device_state_events", binaryMessenger: messenger)
        methodChannel?.setMethodCallHandler { [weak self] call, result in
            guard let self else { result(nil); return }
            self.handle(call, result: result)
        }
        eventChannel?.setStreamHandler(self)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "isInCall":
            // Accepted calls only; a ringing one has not connected. No permission needed.
            result(callObserver.calls.contains { $0.hasConnected && !$0.hasEnded })
        case "getDeviceState":
            result(buildStateMap())
        case "startListening":
            startAllListeners()
            result(nil)
        case "stopListening":
            stopAllListeners()
            result(nil)
        case "muteForVisualizer", "unmuteForVisualizer":
            result(nil)
        case "setStageModeActive":
            let args = call.arguments as? [String: Any]
            let active = args?["active"] as? Bool ?? false
            AppDelegate.setStageModeActive(active)
            result(nil)
        case "isBatteryOptimized", "requestBatteryExemption",
             "hasDndPermission", "requestDndAccess":
            result(false)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - FlutterStreamHandler

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        startAllListeners()
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        stopAllListeners()
        return nil
    }

    // MARK: - State Building

    private func buildStateMap() -> [String: Any?] {
        let processInfo = ProcessInfo.processInfo
        UIDevice.current.isBatteryMonitoringEnabled = true
        let rawLevel = UIDevice.current.batteryLevel
        let level = rawLevel >= 0 ? Double(rawLevel) : 1.0
        let state = UIDevice.current.batteryState
        let isCharging = state == .charging || state == .full
        let statusStr: String
        switch state {
        case .charging: statusStr = "charging"
        case .full: statusStr = "full"
        case .unplugged: statusStr = "unplugged"
        default: statusStr = "unknown"
        }

        let activeScreen = Self.activeScreen()
        return [
            "batteryLevel": level,
            "isCharging": isCharging,
            "batteryStatus": statusStr,
            "pluggedType": isCharging ? "ac" : "none",
            "batteryCurrentMa": nil,
            "batteryTempC": nil,
            "batteryVoltageMv": nil,
            "batteryChargeMah": nil,
            "batteryCapacityMah": nil,
            "lowPowerMode": processInfo.isLowPowerModeEnabled,
            "thermalState": thermalStateString(processInfo.thermalState),
            "brightness": Double(activeScreen.brightness),
            "refreshRate": Double(activeScreen.maximumFramesPerSecond),
            "networkType": networkType,
            "isForeground": isForeground,
            "isScreenOn": true, // iOS doesn't expose screen on/off in same way
            // Device identity — static hardware info for telemetry
            "model": machineIdentifier(), // e.g. "iPhone16,1"
            "osVersion": UIDevice.current.systemVersion,
        ]
    }

    /// Resolves the active UIScreen via UIWindowScene (iOS 13+ / required for
    /// iOS 27 / Flutter 3.41+ UIScene lifecycle), falling back to UIScreen.main
    /// only if no window scene is connected yet.
    private static func activeScreen() -> UIScreen {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }) {
            return active.screen
        }
        if let first = scenes.first {
            return first.screen
        }
        return UIScreen.main
    }

    /// Returns the hardware machine identifier (e.g. "iPhone16,1", "x86_64" on simulator).
    private func machineIdentifier() -> String {
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        var machine = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &machine, &size, nil, 0)
        return String(cString: machine)
    }

    private func thermalStateString(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    // MARK: - Listeners

    private func startAllListeners() {
        startPowerModeObserver()
        startThermalObserver()
        startBrightnessObserver()
        startForegroundObserver()
        startNetworkMonitor()
    }

    private func stopAllListeners() {
        NotificationCenter.default.removeObserver(self)
        pathMonitor?.cancel()
        pathMonitor = nil
        debounceTimer?.invalidate()
        debounceTimer = nil
    }

    private func startPowerModeObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onStateChanged),
            name: NSNotification.Name.NSProcessInfoPowerStateDidChange,
            object: nil
        )
    }

    private func startThermalObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onStateChanged),
            name: ProcessInfo.thermalStateDidChangeNotification,
            object: nil
        )
    }

    private func startBrightnessObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onStateChanged),
            name: UIScreen.brightnessDidChangeNotification,
            object: nil
        )
    }

    private func startForegroundObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onBecameActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onResignedActive),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
    }

    private func startNetworkMonitor() {
        pathMonitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let newType: String
            if path.usesInterfaceType(.wifi) {
                newType = "wifi"
            } else if path.usesInterfaceType(.cellular) {
                newType = "cellular"
            } else if path.status == .satisfied {
                newType = "wifi" // ethernet or other
            } else {
                newType = "none"
            }
            if newType != self.networkType {
                self.networkType = newType
                DispatchQueue.main.async { self.scheduleUpdate() }
            }
        }
        monitor.start(queue: monitorQueue)
        pathMonitor = monitor
    }

    // MARK: - Event Handlers

    @objc private func onStateChanged() {
        scheduleUpdate()
    }

    @objc private func onBecameActive() {
        isForeground = true
        scheduleUpdate()
    }

    @objc private func onResignedActive() {
        isForeground = false
        scheduleUpdate()
    }

    // MARK: - Debounced Emission

    private func scheduleUpdate() {
        debounceTimer?.invalidate()
        debounceTimer = Timer.scheduledTimer(withTimeInterval: debounceInterval, repeats: false) { [weak self] _ in
            self?.emitState()
        }
    }

    private func emitState() {
        let state = buildStateMap()
        if !stateMapsEqual(state, cachedState) {
            cachedState = state
            eventSink?(state)
        }
    }

    /// Structural equality check for device state dictionaries.
    /// Compares Bool, Double, Int, and String values by value rather than
    /// by string description, avoiding spurious updates from formatting changes.
    private func stateMapsEqual(_ a: [String: Any?], _ b: [String: Any?]) -> Bool {
        guard a.count == b.count else { return false }
        for (key, aVal) in a {
            guard let bVal = b[key] else { return false }
            if !anyOptionalEqual(aVal, bVal) { return false }
        }
        return true
    }

    private func anyOptionalEqual(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (.none, .none): return true
        case (.some(let av), .some(let bv)):
            if let x = av as? Bool, let y = bv as? Bool { return x == y }
            if let x = av as? Double, let y = bv as? Double { return x == y }
            if let x = av as? Int, let y = bv as? Int { return x == y }
            if let x = av as? String, let y = bv as? String { return x == y }
            return false
        default:
            return false
        }
    }

    deinit {
        stopAllListeners()
    }
}

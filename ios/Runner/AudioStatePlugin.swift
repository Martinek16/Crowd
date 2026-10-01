import Flutter
import UIKit
import AVFoundation

/// Native iOS plugin for audio route and session state.
/// Separate from AudioReactivePlugin which handles DSP.
public class AudioStatePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?
    private var eventSink: FlutterEventSink?

    private var isListening = false

    // MARK: - FlutterPlugin

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = AudioStatePlugin()
        instance.setup(messenger: registrar.messenger())
    }

    public func setup(messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(name: "crowd/audio_state", binaryMessenger: messenger)
        eventChannel = FlutterEventChannel(name: "crowd/audio_state_events", binaryMessenger: messenger)
        methodChannel?.setMethodCallDelegate(self)
        eventChannel?.setStreamHandler(self)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getAudioState":
            result(buildStateMap())
        case "getMicDiagnostics":
            result(buildDiagnosticsMap())
        case "startListening":
            startListening()
            result(nil)
        case "stopListening":
            stopListening()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - FlutterStreamHandler

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        startListening()
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        stopListening()
        return nil
    }

    // MARK: - State Building

    private func buildStateMap() -> [String: Any?] {
        let session = AVAudioSession.sharedInstance()
        let currentRoute = session.currentRoute
        let outputs = currentRoute.outputs
        let inputs = currentRoute.inputs

        let route = classifyRoute(outputs: outputs)
        let isBluetooth = outputs.contains { isBluetoothPort($0) }
        let isWired = outputs.contains { isWiredPort($0) }
        let hasMic = !inputs.isEmpty

        let permission: String
        switch session.recordPermission {
        case .granted:
            permission = "granted"
        case .denied:
            permission = "denied"
        case .undetermined:
            permission = "undetermined"
        @unknown default:
            permission = "undetermined"
        }

        return [
            "route": route,
            "isBluetooth": isBluetooth,
            "isWired": isWired,
            "hasMicrophone": hasMic,
            "permission": permission,
            "isInterrupted": false, // Updated via notification
            "lastRouteChange": nil as Any?, // Will be set on change events
        ]
    }

    private func buildDiagnosticsMap() -> [String: Any?] {
        let session = AVAudioSession.sharedInstance()

        let permission: String
        switch session.recordPermission {
        case .granted: permission = "granted"
        case .denied: permission = "denied"
        case .undetermined: permission = "undetermined"
        @unknown default: permission = "undetermined"
        }

        // Another app is playing audio (call, music, video, etc.)
        let otherAudioPlaying = session.isOtherAudioPlaying
        // Hint from system that secondary audio should be silenced — true during calls/Siri
        let secondaryHint = session.secondaryAudioShouldBeSilencedHint

        // System low-power / battery saver mode
        let powerSave = ProcessInfo.processInfo.isLowPowerModeEnabled

        // System volume — 0.0 typically means the device is muted (mute switch is not exposed on iOS,
        // but volume==0 is a strong signal that nothing will play out).
        let outputVolume = session.outputVolume

        // Whether any input route exists at all (e.g. mic disabled entirely)
        let hasInput = !session.currentRoute.inputs.isEmpty

        return [
            "permission": permission,
            "otherAudioPlaying": otherAudioPlaying,
            "secondaryAudioHint": secondaryHint,
            "powerSaveMode": powerSave,
            "outputVolume": outputVolume,
            "hasInput": hasInput,
        ]
    }

    private func classifyRoute(outputs: [AVAudioSessionPortDescription]) -> String {
        for port in outputs {
            if isBluetoothPort(port) {
                switch port.portType {
                case .bluetoothA2DP:
                    return "bluetoothA2DP"
                case .bluetoothHFP:
                    return "bluetoothSCO"
                case .bluetoothLE:
                    return "bluetoothLE"
                default:
                    return "bluetoothA2DP"
                }
            }
        }
        for port in outputs {
            if isWiredPort(port) {
                if port.portType == .headsetMic || port.portType == .headphones {
                    return "wiredHeadphones"
                }
                return "wiredHeadphones"
            }
        }
        for port in outputs {
            if port.portType == .builtInReceiver {
                return "builtInReceiver"
            }
        }
        return "builtInSpeaker"
    }

    private func isBluetoothPort(_ port: AVAudioSessionPortDescription) -> Bool {
        return port.portType == .bluetoothA2DP ||
               port.portType == .bluetoothHFP ||
               port.portType == .bluetoothLE
    }

    private func isWiredPort(_ port: AVAudioSessionPortDescription) -> Bool {
        return port.portType == .headphones ||
               port.portType == .headsetMic ||
               port.portType == .usbAudio
    }

    // MARK: - Listeners

    private func startListening() {
        guard !isListening else { return }
        isListening = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    private func stopListening() {
        guard isListening else { return }
        isListening = false
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.routeChangeNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.interruptionNotification, object: nil)
    }

    // MARK: - Notification Handlers

    @objc private func onRouteChange(_ notification: Notification) {
        var state = buildStateMap()
        state["lastRouteChange"] = Int64(Date().timeIntervalSince1970 * 1000)
        eventSink?(state)
    }

    @objc private func onInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        var state = buildStateMap()
        state["isInterrupted"] = (type == .began)
        eventSink?(state)
    }

    deinit {
        stopListening()
    }
}

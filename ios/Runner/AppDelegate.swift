import Flutter
import UIKit
import AVFoundation
import UserNotifications

/// Subclass of FlutterViewController that defers top/bottom system edge gestures
/// only while Stage Mode is active. `prefersHomeIndicatorAutoHidden` stays false
/// so iOS does not override bottom edge gesture deferral.
@objc class StageFlutterViewController: FlutterViewController {
    private var stageModeActive: Bool = false

    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        return stageModeActive ? [.top, .bottom] : []
    }

    override var prefersHomeIndicatorAutoHidden: Bool {
        return false
    }

    func setStageModeActive(_ active: Bool) {
        guard stageModeActive != active else { return }
        stageModeActive = active
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }
}

@main
@objc class AppDelegate: FlutterAppDelegate {
    static var stageModeActive: Bool = false

    static func setStageModeActive(_ active: Bool) {
        DispatchQueue.main.async {
            stageModeActive = active
            if let vc = (UIApplication.shared.delegate as? AppDelegate)?.window?.rootViewController as? StageFlutterViewController {
                vc.setStageModeActive(active)
            }
            if #available(iOS 14.5, *) {
                try? AVAudioSession.sharedInstance().setPrefersNoInterruptionsFromSystemAlerts(active)
            }
        }
    }

    private var audioPlugin = AudioReactivePlugin()
    private var deviceStatePlugin = DeviceStatePlugin()
    private var audioStatePlugin = AudioStatePlugin()
    private var wifiAwarePlugin = WifiAwarePlugin()
    private var blePlugin = BlePlugin()

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let controller : FlutterViewController = window?.rootViewController as! FlutterViewController
        let messenger = controller.binaryMessenger

        // Register Audio Reactive Plugin (existing)
        audioPlugin.register(messenger: messenger)

        // Register new plugins
        deviceStatePlugin.setup(messenger: messenger)
        audioStatePlugin.setup(messenger: messenger)
        wifiAwarePlugin.setup(messenger: messenger)
        blePlugin.setup(messenger: messenger)

        // Platform Method Channel (keep for compatibility)
        let platformChannel = FlutterMethodChannel(name: "com.crowd.lightshow/platform",
                                                  binaryMessenger: messenger)
        platformChannel.setMethodCallHandler({
            (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in
            switch call.method {
            case "setTorch":
                let args = call.arguments as? [String: Any]
                let enabled = args?["enabled"] as? Bool ?? false
                result(self.setTorch(enabled: enabled))
            case "hasTorch":
                result(self.hasTorch())
            case "torchLevelSteps":
                // issue-119: iOS dims the torch to any level in (0, 1].
                result(self.hasTorch() ? 100 : 0)
            case "setTorchLevel":
                let args = call.arguments as? [String: Any]
                let level = args?["level"] as? Double ?? 0
                result(self.setTorchLevel(level))
            case "torchTelemetry":
                let args = call.arguments as? [String: Any]
                let reset = args?["reset"] as? Bool ?? false
                result(self.collectTorchTelemetry(reset: reset))
            case "lastTorchLatencyMs":
                let v = self.lastMeasuredTorchLatencyMs
                self.lastMeasuredTorchLatencyMs = nil
                result(v)
            default:
                result(FlutterMethodNotImplemented)
            }
        })

        if #available(iOS 10.0, *) {
            UNUserNotificationCenter.current().delegate = self
        }

        GeneratedPluginRegistrant.register(with: self)
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    /// Silence all of Crowd's own local/push notifications while Stage Mode is active.
    override func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if AppDelegate.stageModeActive {
            completionHandler([])
            return
        }
        super.userNotificationCenter(center, willPresent: notification, withCompletionHandler: completionHandler)
    }

    // issue-128: torch lead latency telemetry and stuck-state counter.
    // Pure observation; does not alter torch behaviour.
    private var torchLatenciesMs: [Double] = []
    private var lastMeasuredTorchLatencyMs: Double? = nil
    private var torchStuckCount: Int = 0
    private var torchCallCount: Int = 0

    private func collectTorchTelemetry(reset: Bool) -> [String: Any] {
        let lats = torchLatenciesMs
        let stuck = torchStuckCount
        let calls = torchCallCount
        if reset {
            torchLatenciesMs.removeAll(keepingCapacity: true)
            torchStuckCount = 0
            torchCallCount = 0
        }
        return [
            "latencies_ms": lats,
            "stuck": stuck,
            "calls": calls,
        ]
    }

    /// Torch at `level` 0–1 (issue-119); 0 = off. Same status strings as
    /// setTorch. Throws when the torch is overheated — reported, not fatal.
    private func setTorchLevel(_ level: Double) -> String {
        if level <= 0 { return setTorch(enabled: false) }
        guard let device = AVCaptureDevice.default(for: .video),
              device.hasTorch else {
            return "no_flash_camera"
        }
        // A hot phone takes its torch away for a while.
        guard device.isTorchAvailable else { return "torch_unavailable" }
        torchCallCount += 1
        let t0 = ProcessInfo.processInfo.systemUptime
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let l = Float(min(max(level, 0.01), 1.0))
            // Full is the sentinel, not 1.0: a warm phone allows less than 1.0
            // and would throw.
            try device.setTorchModeOn(
                level: l >= 1 ? AVCaptureDevice.maxAvailableTorchLevel : l)
            let dtMs = (ProcessInfo.processInfo.systemUptime - t0) * 1000.0
            if dtMs >= 0 && dtMs <= 2000 {
                lastMeasuredTorchLatencyMs = dtMs
                if torchLatenciesMs.count < 500 {
                    torchLatenciesMs.append(dtMs)
                }
            }
            if device.torchMode != .on {
                torchStuckCount += 1
            }
            return "ok"
        } catch {
            return "error:\(error.localizedDescription)"
        }
    }

    private func hasTorch() -> Bool {
        return AVCaptureDevice.default(for: .video)?.hasTorch ?? false
    }

    /// Returns a status string, matching Android. A bare `false` hid a device
    /// whose torch never worked behind one where it simply was not asked to
    /// light: "ok" | "no_flash_camera" | "error:<description>".
    private func setTorch(enabled: Bool) -> String {
        guard let device = AVCaptureDevice.default(for: .video),
              device.hasTorch else {
            return "no_flash_camera"
        }
        // Turning on a torch the phone has taken away (too hot) can raise an
        // exception Swift cannot catch, so ask first.
        if enabled && !(device.isTorchAvailable && device.isTorchModeSupported(.on)) {
            return "torch_unavailable"
        }
        let trackTel = enabled || torchCallCount > 0
        if trackTel { torchCallCount += 1 }
        let t0 = ProcessInfo.processInfo.systemUptime
        do {
            try device.lockForConfiguration()
            device.torchMode = enabled ? .on : .off
            device.unlockForConfiguration()
            if trackTel {
                let dtMs = (ProcessInfo.processInfo.systemUptime - t0) * 1000.0
                if dtMs >= 0 && dtMs <= 2000 && torchLatenciesMs.count < 500 {
                    torchLatenciesMs.append(dtMs)
                }
                let expected: AVCaptureDevice.TorchMode = enabled ? .on : .off
                if device.torchMode != expected {
                    torchStuckCount += 1
                }
            }
            return "ok"
        } catch {
            return "error:\(error.localizedDescription)"
        }
    }
}

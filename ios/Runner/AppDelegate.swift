import Flutter
import UIKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate {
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
            default:
                result(FlutterMethodNotImplemented)
            }
        })

        GeneratedPluginRegistrant.register(with: self)
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    /// Torch at `level` 0–1 (issue-119); 0 = off. Same status strings as
    /// setTorch. Throws when the torch is overheated — reported, not fatal.
    private func setTorchLevel(_ level: Double) -> String {
        if level <= 0 { return setTorch(enabled: false) }
        guard let device = AVCaptureDevice.default(for: .video),
              device.hasTorch else {
            return "no_flash_camera"
        }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let l = Float(min(max(level, 0.01), 1.0))
            try device.setTorchModeOn(level: min(l, AVCaptureDevice.maxAvailableTorchLevel))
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
        do {
            try device.lockForConfiguration()
            device.torchMode = enabled ? .on : .off
            device.unlockForConfiguration()
            return "ok"
        } catch {
            return "error:\(error.localizedDescription)"
        }
    }
}

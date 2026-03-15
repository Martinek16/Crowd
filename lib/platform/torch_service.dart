import 'package:flutter/services.dart';

/// Simple static service for controlling the phone's camera flashlight (torch).
///
/// Uses the existing platform channel — no extra packages or permissions needed.
/// Android: CameraManager.setTorchMode() (API 23+)
/// iOS: AVCaptureDevice.torchMode
class TorchService {
  static const _channel = MethodChannel('com.crowd.lightshow/platform');
  static bool _isOn = false;

  /// Turn torch on or off. Skips redundant calls for the same state.
  /// Fire-and-forget for low-latency audio-reactive use.
  static void setTorch(bool enabled) {
    if (_isOn == enabled) return;
    _isOn = enabled;
    _channel.invokeMethod('setTorch', {'enabled': enabled}).catchError((_) {});
  }

  /// Convenience: ensure torch is off.
  static void off() {
    _isOn = false;
    _channel.invokeMethod('setTorch', {'enabled': false}).catchError((_) {});
  }
}

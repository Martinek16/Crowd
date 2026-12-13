import 'package:flutter/services.dart';

import '../core/logger.dart';

/// Simple static service for controlling the phone's camera flashlight (torch).
///
/// Uses the existing platform channel — no extra packages or permissions needed.
/// Android: CameraManager.setTorchMode() (API 23+)
/// iOS: AVCaptureDevice.torchMode
class TorchService {
  static const _channel = MethodChannel('com.crowd.lightshow/platform');
  static bool _isOn = false;

  /// Last non-"ok" status reported by the platform, so a permanent failure is
  /// logged once instead of ~1.4 times a second for the whole show.
  static String? _lastFailure;

  /// True when this device exposes a controllable camera flash/torch.
  /// Returns true when running without native bindings (headless widget tests)
  /// so tests without a stubbed platform channel are not blocked.
  static Future<bool> hasTorch() async {
    try {
      final result = await _channel.invokeMethod<bool>('hasTorch');
      return result ?? true;
    } on MissingPluginException {
      return true;
    } catch (e) {
      AppLogger.w('Torch', 'hasTorch failed: $e');
      return false;
    }
  }

  static double _level = 0;

  /// Driver levels the torch can be dimmed to (issue-119): 1 = on/off only,
  /// >1 = dimmable (Android 13+ strength levels; iOS reports 100). 0 = no
  /// torch or an older platform build without the method.
  static Future<int> levelSteps() async {
    try {
      final result = await _channel.invokeMethod<int>('torchLevelSteps');
      return result ?? 1;
    } on MissingPluginException {
      return 1;
    } catch (e) {
      AppLogger.w('Torch', 'torchLevelSteps failed: $e');
      return 1;
    }
  }

  /// Dim the torch to [level] 0–1 (0 = off). The caller quantises; equal
  /// levels are skipped so a fade costs one native call per step.
  static void setLevel(double level) {
    final l = level.isFinite ? level.clamp(0.0, 1.0) : 0.0;
    if (l <= 0) {
      _level = 0;
      setTorch(false);
      return;
    }
    if (_isOn && l == _level) return;
    _isOn = true;
    _level = l;
    _channel
        .invokeMethod<Object?>('setTorchLevel', {'level': l})
        .then((status) {
      final st = status is String ? status : 'ok';
      if (st == 'ok') {
        _lastFailure = null;
        return;
      }
      if (st == _lastFailure) return;
      _lastFailure = st;
      AppLogger.w('Torch', 'setTorchLevel($l) returned "$st"');
    }).catchError((Object e) {
      final st = 'exception:$e';
      if (st == _lastFailure) return;
      _lastFailure = st;
      AppLogger.w('Torch', 'setTorchLevel failed: $e');
    });
  }

  /// Turn torch on or off. Skips redundant calls for the same state.
  /// Fire-and-forget for low-latency audio-reactive use.
  static void setTorch(bool enabled) {
    if (_isOn == enabled && (!enabled || _level == 0)) return;
    _isOn = enabled;
    _level = 0;
    _invoke(enabled);
  }

  /// Convenience: ensure torch is off.
  static void off() {
    _isOn = false;
    _level = 0;
    _invoke(false);
  }

  /// The platform returns a status string, not a bare bool: "no_flash_camera"
  /// used to arrive as a silent `false`, so a device whose torch never worked
  /// was indistinguishable from one where it did. Flash is the only effect
  /// whose output is not on the screen — without this line a dead torch leaves
  /// no trace anywhere.
  static void _invoke(bool enabled) {
    _channel
        .invokeMethod<Object?>('setTorch', {'enabled': enabled})
        .then((status) {
      // Older platform builds answered with a bool; treat true as "ok".
      final s = status is String ? status : (status == true ? 'ok' : 'false');
      if (s == 'ok') {
        _lastFailure = null;
        return;
      }
      if (s == _lastFailure) return;
      _lastFailure = s;
      AppLogger.w('Torch', 'setTorch($enabled) returned "$s"');
    }).catchError((Object e) {
      final s = 'exception:$e';
      if (s == _lastFailure) return;
      _lastFailure = s;
      AppLogger.w('Torch', 'setTorch($enabled) failed: $e');
    });
  }
}

import 'package:flutter/services.dart';

import '../core/logger.dart';
import 'torch_telemetry.dart';

/// Simple static service for controlling the phone's camera flashlight (torch).
///
/// Uses the existing platform channel — no extra packages or permissions needed.
/// Android: CameraManager.setTorchMode() (API 23+)
/// iOS: AVCaptureDevice.torchMode
class TorchService {
  static const _channel = MethodChannel('com.crowd.lightshow/platform');
  static bool _isOn = false;

  /// Optional callback invoked when native Android (`onTorchModeChanged`) or
  /// iOS (`setTorchModeOn`) reports a fresh HAL torch latency measurement (ms).
  /// Wired by `VisualizerScreen` into `SingleMasterClock.updateTorchLatency()`.
  static void Function(double latencyMs)? onHalLatencyMeasured;

  static void _pollHalLatency() {
    final cb = onHalLatencyMeasured;
    if (cb == null) return;
    _channel.invokeMethod<num>('lastTorchLatencyMs').then((ms) {
      if (ms != null) {
        final v = ms.toDouble();
        if (v.isFinite && v >= 0.0 && v <= 500.0) {
          onHalLatencyMeasured?.call(v);
        }
      }
    }).catchError((Object _) {});
  }

  /// Last non-"ok" status reported by the platform, so a permanent failure is
  /// logged once instead of ~1.4 times a second for the whole show.
  static String? _lastFailure;

  /// True while the phone itself withholds the torch (iOS, too hot): set by a
  /// refused "on" and cleared by the next accepted one. The next beat retries.
  static bool refusedByPhone = false;

  static void _noteOnResult(String status) {
    if (status == 'torch_unavailable') refusedByPhone = true;
    if (status == 'ok') refusedByPhone = false;
  }

  /// Session-scoped Dart-side telemetry counters (issue-128).
  static int _sessionCalls = 0;
  static int _sessionErrors = 0;
  static bool _torchActivated = false;

  /// True only when the torch was actually turned ON at least once this
  /// session. Defensive `off()` calls on Basic/Pulse/Flow exit must NOT trigger
  /// a platform-channel await during `dispose()` or log a bogus `torch_sum`.
  static bool get hasSessionActivity => _torchActivated;

  /// Reset Dart-side and native torch telemetry counters at session start.
  static Future<void> resetTelemetry() async {
    _sessionCalls = 0;
    _sessionErrors = 0;
    _torchActivated = false;
    refusedByPhone = false;
    try {
      await _channel.invokeMethod<Object?>('torchTelemetry', {'reset': true});
    } on MissingPluginException {
      // Headless / test environment.
    } catch (_) {}
  }

  /// Fetch native torch latency/stuck telemetry and build the `torch_sum`
  /// session summary (issue-128). Resets counters after reading.
  static Future<Map<String, Object>> collectSessionSummary({
    required int sessionDurationMs,
    required int levelSteps,
  }) async {
    final calls = _sessionCalls;
    final dartErrors = _sessionErrors;
    _sessionCalls = 0;
    _sessionErrors = 0;
    _torchActivated = false;

    List<double> latencies = const [];
    int nativeStuck = 0;
    int nativeCalls = calls;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'torchTelemetry',
        {'reset': true},
      );
      if (raw != null) {
        final lats = raw['latencies_ms'];
        if (lats is List) {
          latencies = lats
              .whereType<num>()
              .map((n) => n.toDouble())
              .toList(growable: false);
        }
        final st = raw['stuck'];
        if (st is num) nativeStuck = st.toInt();
        final nc = raw['calls'];
        if (nc is num && nc.toInt() > nativeCalls) nativeCalls = nc.toInt();
      }
    } on MissingPluginException {
      // Headless / test environment.
    } catch (_) {}

    return TorchTelemetry.buildSummary(
      calls: nativeCalls,
      sessionDurationMs: sessionDurationMs,
      latenciesMs: latencies,
      nativeStuck: nativeStuck,
      dartErrors: dartErrors,
      levelSteps: levelSteps,
    );
  }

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

  /// Told every level that goes to the lamp (0 = off, 1 = full), for the show
  /// log. Skipped repeats are not told again.
  static void Function(double level)? onSent;

  /// Told how long the phone took to answer a "light on" (ms from the call to
  /// the answer, which comes once the lamp has switched) and whether it did it.
  static void Function(double ms, bool ok)? onAnswered;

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
    _torchActivated = true;
    onSent?.call(l);
    _sessionCalls++;
    final sent = Stopwatch()..start();
    _channel
        .invokeMethod<Object?>('setTorchLevel', {'level': l})
        .then((status) {
      final st = status is String ? status : 'ok';
      _noteOnResult(st);
      onAnswered?.call(sent.elapsedMicroseconds / 1000, st == 'ok');
      if (st == 'ok') {
        _lastFailure = null;
        _pollHalLatency();
        return;
      }
      _sessionErrors++;
      if (st == _lastFailure) return;
      _lastFailure = st;
      AppLogger.w('Torch', 'setTorchLevel($l) returned "$st"');
    }).catchError((Object e) {
      _sessionErrors++;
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
    if (enabled) _torchActivated = true;
    onSent?.call(enabled ? 1 : 0);
    _invoke(enabled, countTelemetry: _torchActivated);
  }

  /// Convenience: ensure torch is off.
  static void off() {
    final wasOn = _isOn;
    _isOn = false;
    _level = 0;
    if (wasOn) onSent?.call(0);
    _invoke(false, countTelemetry: wasOn);
  }

  /// The platform returns a status string, not a bare bool: "no_flash_camera"
  /// used to arrive as a silent `false`, so a device whose torch never worked
  /// was indistinguishable from one where it did. Flash is the only effect
  /// whose output is not on the screen — without this line a dead torch leaves
  /// no trace anywhere.
  static void _invoke(bool enabled, {bool countTelemetry = true}) {
    if (countTelemetry) _sessionCalls++;
    final sent = Stopwatch()..start();
    _channel
        .invokeMethod<Object?>('setTorch', {'enabled': enabled})
        .then((status) {
      // Older platform builds answered with a bool; treat true as "ok".
      final s = status is String ? status : (status == true ? 'ok' : 'false');
      if (enabled) {
        _noteOnResult(s);
        onAnswered?.call(sent.elapsedMicroseconds / 1000, s == 'ok');
      }
      if (s == 'ok') {
        _lastFailure = null;
        if (enabled) _pollHalLatency();
        return;
      }
      _sessionErrors++;
      if (s == _lastFailure) return;
      _lastFailure = s;
      AppLogger.w('Torch', 'setTorch($enabled) returned "$s"');
    }).catchError((Object e) {
      _sessionErrors++;
      final s = 'exception:$e';
      if (s == _lastFailure) return;
      _lastFailure = s;
      AppLogger.w('Torch', 'setTorch($enabled) failed: $e');
    });
  }
}

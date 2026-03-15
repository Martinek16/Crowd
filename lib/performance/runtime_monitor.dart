import 'dart:async';
import 'package:flutter/scheduler.dart';
import 'performance_metrics.dart';

/// Monitors runtime performance (FPS, audio drops) and detects degradation.
class RuntimeMonitor {
  final _fpsHistory = <double>[];
  final _audioDropHistory = <int>[];
  
  Timer? _fpsTimer;
  int _frameCount = 0;
  DateTime? _lastFpsCheck;
  bool _isMonitoring = false;

  /// Current FPS estimate (averaged over recent samples).
  double get currentFps {
    if (_fpsHistory.isEmpty) return 60.0;
    return _fpsHistory.reduce((a, b) => a + b) / _fpsHistory.length;
  }

  /// Start monitoring FPS.
  void startFpsMonitoring() {
    _isMonitoring = true;
    _frameCount = 0;
    _lastFpsCheck = DateTime.now();

    // Monitor frame callbacks
    SchedulerBinding.instance.addPostFrameCallback(_onFrame);
  }

  void _onFrame(Duration timestamp) {
    if (!_isMonitoring) return;
    _frameCount++;

    final now = DateTime.now();
    if (_lastFpsCheck != null) {
      final elapsed = now.difference(_lastFpsCheck!).inMilliseconds;
      if (elapsed >= 1000) {
        // Calculate FPS over the last second
        final fps = (_frameCount / elapsed) * 1000;
        _fpsHistory.add(fps);

        // Keep only last 5 seconds of data
        if (_fpsHistory.length > 5) {
          _fpsHistory.removeAt(0);
        }

        _frameCount = 0;
        _lastFpsCheck = now;
      }
    }

    // Continue monitoring
    SchedulerBinding.instance.addPostFrameCallback(_onFrame);
  }

  /// Stop monitoring FPS.
  void stopFpsMonitoring() {
    _isMonitoring = false;
    _fpsTimer?.cancel();
    _fpsTimer = null;
  }

  /// Record telemetry data.
  void recordTelemetry(TelemetryData telemetry) {
    _audioDropHistory.add(telemetry.audioDrops);

    // Keep only last 10 samples
    if (_audioDropHistory.length > 10) {
      _audioDropHistory.removeAt(0);
    }
  }

  /// Check if there are persistent FPS drops.
  bool get hasPersistentFpsDrops {
    if (_fpsHistory.length < 3) return false;

    // If average FPS is below 50 for recent samples, consider it a drop.
    final recentAvg = _fpsHistory.skip(_fpsHistory.length - 3).reduce((a, b) => a + b) / 3;
    return recentAvg < 50.0;
  }

  /// Check if audio drops are increasing.
  bool get hasAudioDrops {
    if (_audioDropHistory.length < 2) return false;

    // Check if drops are increasing
    final recent = _audioDropHistory.last;
    final previous = _audioDropHistory[_audioDropHistory.length - 2];
    return recent > previous && recent > 0;
  }

  /// Reset all monitoring data.
  void reset() {
    _fpsHistory.clear();
    _audioDropHistory.clear();
    _frameCount = 0;
    _lastFpsCheck = null;
  }

  /// Dispose resources.
  void dispose() {
    stopFpsMonitoring();
  }
}

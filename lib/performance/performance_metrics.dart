/// Telemetry data from native audio processing.
class TelemetryData {
  /// Actual sample rate being used.
  final int sampleRate;

  /// Actual buffer size being used.
  final int bufferSize;

  /// Count of audio drops/underruns since start.
  final int audioDrops;

  /// Average DSP processing time in milliseconds.
  final double avgDspMs;

  /// Audio route (e.g., "built-in", "headphones", "bluetooth").
  final String route;

  /// Power saver mode enabled (iOS: Low Power Mode, Android: Battery Saver).
  final bool powerSaver;

  /// Thermal state ("nominal", "fair", "serious", "critical").
  final String thermal;

  /// Timestamp in milliseconds since epoch.
  final int timestamp;

  const TelemetryData({
    required this.sampleRate,
    required this.bufferSize,
    required this.audioDrops,
    required this.avgDspMs,
    required this.route,
    required this.powerSaver,
    required this.thermal,
    required this.timestamp,
  });

  factory TelemetryData.fromMap(Map<dynamic, dynamic> map) {
    return TelemetryData(
      sampleRate: (map['sampleRate'] as num?)?.toInt() ?? 48000,
      bufferSize: (map['bufferSize'] as num?)?.toInt() ?? 512,
      audioDrops: (map['audioDrops'] as num?)?.toInt() ?? 0,
      avgDspMs: (map['avgDspMs'] as num?)?.toDouble() ?? 0.0,
      route: (map['route'] as String?) ?? 'unknown',
      powerSaver: (map['powerSaver'] as bool?) ?? false,
      thermal: (map['thermal'] as String?) ?? 'nominal',
      timestamp: (map['t'] as num?)?.toInt() ?? 0,
    );
  }

  /// Check if this telemetry indicates performance issues.
  bool get hasPerformanceIssues {
    return audioDrops > 0 || avgDspMs > 5.0 || powerSaver || thermal != 'nominal';
  }

  /// Check if audio route is high-latency (bluetooth).
  bool get isHighLatencyRoute {
    return route.toLowerCase().contains('bluetooth');
  }

  @override
  String toString() {
    return 'Telemetry(sr: $sampleRate, buf: $bufferSize, drops: $audioDrops, '
        'dsp: ${avgDspMs.toStringAsFixed(2)}ms, route: $route, '
        'powerSaver: $powerSaver, thermal: $thermal)';
  }
}

/// Platform information for device profiling.
class PlatformInfo {
  final String model;
  final String osVersion;
  final bool powerSaver;
  final String thermal;

  const PlatformInfo({
    required this.model,
    required this.osVersion,
    required this.powerSaver,
    required this.thermal,
  });

  factory PlatformInfo.fromMap(Map<dynamic, dynamic> map) {
    return PlatformInfo(
      model: (map['model'] as String?) ?? 'unknown',
      osVersion: (map['osVersion'] as String?) ?? 'unknown',
      powerSaver: (map['powerSaver'] as bool?) ?? false,
      thermal: (map['thermal'] as String?) ?? 'nominal',
    );
  }

  @override
  String toString() {
    return 'PlatformInfo(model: $model, os: $osVersion, powerSaver: $powerSaver, thermal: $thermal)';
  }
}

import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../platform/channels/wifi_aware_channel.dart';

/// Device capability grade — determines audio/visual quality targets.
enum DeviceGrade {
  low,  // featureHz=20, bufferSize=2048, uiRefresh=30fps
  mid,  // featureHz=40, bufferSize=1024, uiRefresh=60fps
  high; // featureHz=60, bufferSize=512,  uiRefresh=match display

  int get featureHz {
    switch (this) {
      case DeviceGrade.low:
        return 20;
      case DeviceGrade.mid:
        return 40;
      case DeviceGrade.high:
        return 60;
    }
  }

  int get bufferSize {
    switch (this) {
      case DeviceGrade.low:
        return 2048;
      case DeviceGrade.mid:
        return 1024;
      case DeviceGrade.high:
        return 512;
    }
  }

  int get uiRefreshFps {
    switch (this) {
      case DeviceGrade.low:
        return 30;
      case DeviceGrade.mid:
        return 60;
      case DeviceGrade.high:
        return 120; // will be clamped to actual display rate
    }
  }
}

/// Thermal state of the device.
enum ThermalState { nominal, fair, serious, critical }

/// Full device profile — computed once on first launch.
class DeviceProfile {
  final DeviceGrade grade;
  final double maxRefreshRate;
  final bool wifiAwareSupported;
  final int cpuScore; // FFT iterations in 200ms
  final int minBufferSize;

  const DeviceProfile({
    required this.grade,
    required this.maxRefreshRate,
    required this.wifiAwareSupported,
    required this.cpuScore,
    required this.minBufferSize,
  });

  factory DeviceProfile.fallback() => const DeviceProfile(
        grade: DeviceGrade.mid,
        maxRefreshRate: 60.0,
        wifiAwareSupported: false,
        cpuScore: 0,
        minBufferSize: 1024,
      );

  Map<String, dynamic> toMap() => {
        'grade': grade.name,
        'maxRefreshRate': maxRefreshRate,
        'wifiAwareSupported': wifiAwareSupported,
        'cpuScore': cpuScore,
        'minBufferSize': minBufferSize,
      };

  factory DeviceProfile.fromMap(Map<String, dynamic> map) {
    final gradeName = map['grade'] as String? ?? 'mid';
    return DeviceProfile(
      grade: DeviceGrade.values.firstWhere(
        (g) => g.name == gradeName,
        orElse: () => DeviceGrade.mid,
      ),
      maxRefreshRate: (map['maxRefreshRate'] as num?)?.toDouble() ?? 60.0,
      wifiAwareSupported: map['wifiAwareSupported'] as bool? ?? false,
      cpuScore: (map['cpuScore'] as num?)?.toInt() ?? 0,
      minBufferSize: (map['minBufferSize'] as num?)?.toInt() ?? 1024,
    );
  }
}

/// Runtime state snapshot (battery, power mode, thermal, mic).
class RuntimeState {
  final double batteryLevel; // 0.0 - 1.0
  final bool isLowPowerMode;
  final ThermalState thermalState;
  final bool micGranted;
  final bool isCharging;
  final String batteryStatus;
  final String pluggedType;
  final double? batteryCurrentMa;
  final double? batteryTempC;
  final int? batteryVoltageMv;
  final double? batteryChargeMah;
  final double? batteryCapacityMah;

  const RuntimeState({
    required this.batteryLevel,
    required this.isLowPowerMode,
    required this.thermalState,
    required this.micGranted,
    this.isCharging = false,
    this.batteryStatus = 'unknown',
    this.pluggedType = 'none',
    this.batteryCurrentMa,
    this.batteryTempC,
    this.batteryVoltageMv,
    this.batteryChargeMah,
    this.batteryCapacityMah,
  });

  factory RuntimeState.normal() => const RuntimeState(
        batteryLevel: 1.0,
        isLowPowerMode: false,
        thermalState: ThermalState.nominal,
        micGranted: false,
        isCharging: false,
        batteryStatus: 'unknown',
        pluggedType: 'none',
      );

  /// Whether we should reduce visual quality to save resources.
  bool get shouldReduceQuality =>
      batteryLevel < 0.15 ||
      isLowPowerMode ||
      thermalState == ThermalState.serious ||
      thermalState == ThermalState.critical;

  /// Whether we should force minimal mode (critical conditions).
  bool get shouldForceMinimal =>
      thermalState == ThermalState.critical || batteryLevel < 0.05;

  /// Target screen brightness cap based on battery level and power mode.
  ///
  /// A music visualizer is viewed in dark venues, so even "full" rarely needs
  /// to exceed ~85% — the auto-brightness ceiling (40–75%) multiplies this, so
  /// the effective max stays comfortable while saving battery at the top end.
  /// Tiers tighten as the battery drains so a long session degrades gracefully.
  double get targetBrightness {
    if (isLowPowerMode) return 0.45;
    if (batteryLevel > 0.5) return 0.85;
    if (batteryLevel > 0.3) return 0.72;
    if (batteryLevel > 0.15) return 0.60;
    return 0.45;
  }
}

/// Device checker — handles first-launch profiling and quick runtime checks.
class DeviceChecker {
  static const _channel = MethodChannel('crowd/device_state');
  static const _prefsKeyDone = 'first_analysis_done';
  static const _prefsKeyGrade = 'device_grade';
  static const _prefsKeyRefresh = 'max_refresh_rate';
  static const _prefsKeyWifiAware = 'wifi_aware_supported';
  static const _prefsKeyCpu = 'cpu_score';
  static const _prefsKeyBuffer = 'min_buffer_size';
  static const _prefsKeyModel = 'device_model';
  static const _prefsKeyManufacturer = 'device_manufacturer';
  static const _prefsKeyOsVersion = 'device_os_version';
  static const _prefsKeyApiLevel = 'device_api_level';

  /// Check if first-launch profiling has been done.
  static Future<bool> isProfileComplete() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsKeyDone) == true;
  }

  /// Full device profiling — run ONCE on first launch ever.
  /// Takes ~200ms for CPU benchmark + native calls.
  static Future<DeviceProfile> fullDeviceProfile() async {
    // 1. CPU benchmark — run in a separate isolate so the UI thread stays free
    final cpuScore = await compute(_runCpuBenchmark, null);

    // 2. Get display + device info from native (500ms timeout — emulator may stall)
    double refreshRate = 60.0;
    int minBufferSize = 1024;
    String deviceModel = 'unknown';
    String manufacturer = '';
    String osVersion = 'unknown';
    int apiLevel = 0;
    try {
      final info = await _channel
          .invokeMethod<Map>('getDeviceState')
          .timeout(const Duration(milliseconds: 500));
      if (info != null) {
        refreshRate = (info['refreshRate'] as num?)?.toDouble() ?? 60.0;
        deviceModel = info['model'] as String? ?? 'unknown';
        manufacturer = info['manufacturer'] as String? ?? '';
        osVersion = info['osVersion'] as String? ?? 'unknown';
        apiLevel = (info['apiLevel'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {
      // Use defaults
    }

    // 3. Check Wi-Fi Aware support (500ms timeout — emulator may stall)
    bool wifiAwareSupported = false;
    try {
      final wifiChannel = WifiAwareChannel();
      wifiAwareSupported = await wifiChannel
          .isSupported()
          .timeout(const Duration(milliseconds: 500));
    } catch (_) {
      // Not supported
    }

    // 4. Determine grade
    final grade = _computeGrade(
      cpuScore: cpuScore,
      refreshRate: refreshRate,
      minBufferSize: minBufferSize,
    );

    final profile = DeviceProfile(
      grade: grade,
      maxRefreshRate: refreshRate,
      wifiAwareSupported: wifiAwareSupported,
      cpuScore: cpuScore,
      minBufferSize: minBufferSize,
    );

    // 5. Persist
    await _persistProfile(profile);
    await _persistDeviceIdentity(
      model: deviceModel,
      manufacturer: manufacturer,
      osVersion: osVersion,
      apiLevel: apiLevel,
    );

    return profile;
  }

  /// Load cached profile from SharedPreferences.
  static Future<DeviceProfile> loadCachedProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final gradeName = prefs.getString(_prefsKeyGrade) ?? 'mid';
      return DeviceProfile(
        grade: DeviceGrade.values.firstWhere(
          (g) => g.name == gradeName,
          orElse: () => DeviceGrade.mid,
        ),
        maxRefreshRate: prefs.getDouble(_prefsKeyRefresh) ?? 60.0,
        wifiAwareSupported: prefs.getBool(_prefsKeyWifiAware) ?? false,
        cpuScore: prefs.getInt(_prefsKeyCpu) ?? 0,
        minBufferSize: prefs.getInt(_prefsKeyBuffer) ?? 1024,
      );
    } catch (_) {
      return DeviceProfile.fallback();
    }
  }

  /// Quick runtime check — call on every launch and before visualizer sessions.
  /// Takes <50ms.
  static Future<RuntimeState> quickCheck() async {
    try {
      final info = await _channel
          .invokeMethod<Map>('getDeviceState')
          .timeout(const Duration(milliseconds: 500));
      if (info == null) return RuntimeState.normal();

      return RuntimeState(
        batteryLevel: (info['batteryLevel'] as num?)?.toDouble() ?? 1.0,
        isLowPowerMode: info['lowPowerMode'] as bool? ?? false,
        thermalState: _parseThermal(info['thermalState'] as String?),
        micGranted: false, // checked separately via permission_handler
        isCharging: info['isCharging'] as bool? ?? false,
        batteryStatus: info['batteryStatus'] as String? ?? 'unknown',
        pluggedType: info['pluggedType'] as String? ?? 'none',
        batteryCurrentMa: (info['batteryCurrentMa'] as num?)?.toDouble(),
        batteryTempC: (info['batteryTempC'] as num?)?.toDouble(),
        batteryVoltageMv: (info['batteryVoltageMv'] as num?)?.toInt(),
        batteryChargeMah: (info['batteryChargeMah'] as num?)?.toDouble(),
        batteryCapacityMah: (info['batteryCapacityMah'] as num?)?.toDouble(),
      );
    } catch (_) {
      return RuntimeState.normal();
    }
  }

  /// CPU benchmark: run a DSP-like computation loop for 200ms.
  /// Returns the number of iterations completed (higher = faster CPU).
  /// Takes a dummy parameter so it works as a compute() entry point.
  static int _runCpuBenchmark(void _) {
    final stopwatch = Stopwatch()..start();
    int iterations = 0;
    final random = Random(42); // deterministic seed

    // Simulate FFT-like workload: arrays of trig operations
    while (stopwatch.elapsedMilliseconds < 200) {
      // Simulate one FFT frame: 512 samples of trig ops
      double sum = 0;
      for (int i = 0; i < 512; i++) {
        final angle = random.nextDouble() * 3.14159;
        sum += sin(angle) * cos(angle * 0.5);
      }
      // Prevent optimizer from removing the loop
      if (sum.isNaN) break;
      iterations++;
    }
    stopwatch.stop();
    return iterations;
  }

  /// Determine DeviceGrade from benchmark results.
  static DeviceGrade _computeGrade({
    required int cpuScore,
    required double refreshRate,
    required int minBufferSize,
  }) {
    // CPU score thresholds (empirical, will be tuned)
    // LOW: < 100 iterations, MID: 100-300, HIGH: > 300
    int points = 0;

    if (cpuScore > 300) {
      points += 2;
    } else if (cpuScore > 100) {
      points += 1;
    }

    if (refreshRate >= 90) {
      points += 2;
    } else if (refreshRate >= 60) {
      points += 1;
    }

    if (points >= 3) return DeviceGrade.high;
    if (points >= 1) return DeviceGrade.mid;
    return DeviceGrade.low;
  }

  static Future<void> _persistProfile(DeviceProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKeyGrade, profile.grade.name);
    await prefs.setDouble(_prefsKeyRefresh, profile.maxRefreshRate);
    await prefs.setBool(_prefsKeyWifiAware, profile.wifiAwareSupported);
    await prefs.setInt(_prefsKeyCpu, profile.cpuScore);
    await prefs.setInt(_prefsKeyBuffer, profile.minBufferSize);
    await prefs.setBool(_prefsKeyDone, true);
  }

  static Future<void> _persistDeviceIdentity({
    required String model,
    required String manufacturer,
    required String osVersion,
    required int apiLevel,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKeyModel, model);
    await prefs.setString(_prefsKeyManufacturer, manufacturer);
    await prefs.setString(_prefsKeyOsVersion, osVersion);
    await prefs.setInt(_prefsKeyApiLevel, apiLevel);
  }

  /// Returns cached device identity (model, manufacturer, os_version, api_level).
  /// If not yet cached (user upgraded from older build), fetches from native and caches.
  static Future<Map<String, String>> loadDeviceIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    var model = prefs.getString(_prefsKeyModel);

    // Not yet cached — fetch from native and persist
    if (model == null) {
      try {
        final info = await _channel
            .invokeMethod<Map>('getDeviceState')
            .timeout(const Duration(milliseconds: 500));
        if (info != null) {
          await _persistDeviceIdentity(
            model: info['model'] as String? ?? 'unknown',
            manufacturer: info['manufacturer'] as String? ?? '',
            osVersion: info['osVersion'] as String? ?? 'unknown',
            apiLevel: (info['apiLevel'] as num?)?.toInt() ?? 0,
          );
        }
      } catch (_) {}
      // Re-read after potential persist
      model = prefs.getString(_prefsKeyModel);
    }

    return {
      'model': model ?? 'unknown',
      'manufacturer': prefs.getString(_prefsKeyManufacturer) ?? '',
      'os_version': prefs.getString(_prefsKeyOsVersion) ?? 'unknown',
      'api_level': (prefs.getInt(_prefsKeyApiLevel) ?? 0).toString(),
    };
  }

  static ThermalState _parseThermal(String? s) {
    switch (s) {
      case 'serious':
        return ThermalState.serious;
      case 'critical':
        return ThermalState.critical;
      case 'fair':
        return ThermalState.fair;
      default:
        return ThermalState.nominal;
    }
  }
}

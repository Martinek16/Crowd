import 'package:equatable/equatable.dart';

/// Thermal state of the device.
enum ThermalState {
  nominal,
  fair,
  serious,
  critical,
  unknown;

  static ThermalState fromString(String? value) {
    switch (value) {
      case 'nominal':
        return ThermalState.nominal;
      case 'fair':
        return ThermalState.fair;
      case 'serious':
        return ThermalState.serious;
      case 'critical':
        return ThermalState.critical;
      default:
        return ThermalState.unknown;
    }
  }
}

/// Network connectivity type.
enum NetworkType {
  wifi,
  cellular,
  none,
  unknown;

  static NetworkType fromString(String? value) {
    switch (value) {
      case 'wifi':
        return NetworkType.wifi;
      case 'cellular':
        return NetworkType.cellular;
      case 'none':
        return NetworkType.none;
      default:
        return NetworkType.unknown;
    }
  }
}

/// Immutable snapshot of device hardware/OS state.
class DeviceState extends Equatable {
  /// Whether battery saver / low power mode is active.
  final bool lowPowerMode;

  /// Current thermal state reported by the OS.
  final ThermalState thermalState;

  /// Screen brightness as 0.0–1.0.
  final double brightness;

  /// Display refresh rate in Hz (e.g. 60, 90, 120).
  final double refreshRate;

  /// Current network connectivity type.
  final NetworkType networkType;

  /// Whether the app is in the foreground.
  final bool isForeground;

  /// Whether the screen is on (Android-specific, always true on iOS).
  final bool isScreenOn;

  const DeviceState({
    this.lowPowerMode = false,
    this.thermalState = ThermalState.nominal,
    this.brightness = 1.0,
    this.refreshRate = 60.0,
    this.networkType = NetworkType.unknown,
    this.isForeground = true,
    this.isScreenOn = true,
  });

  factory DeviceState.fromMap(Map<dynamic, dynamic> map) {
    return DeviceState(
      lowPowerMode: (map['lowPowerMode'] as bool?) ?? false,
      thermalState: ThermalState.fromString(map['thermalState'] as String?),
      brightness: (map['brightness'] as num?)?.toDouble() ?? 1.0,
      refreshRate: (map['refreshRate'] as num?)?.toDouble() ?? 60.0,
      networkType: NetworkType.fromString(map['networkType'] as String?),
      isForeground: (map['isForeground'] as bool?) ?? true,
      isScreenOn: (map['isScreenOn'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'lowPowerMode': lowPowerMode,
      'thermalState': thermalState.name,
      'brightness': brightness,
      'refreshRate': refreshRate,
      'networkType': networkType.name,
      'isForeground': isForeground,
      'isScreenOn': isScreenOn,
    };
  }

  DeviceState copyWith({
    bool? lowPowerMode,
    ThermalState? thermalState,
    double? brightness,
    double? refreshRate,
    NetworkType? networkType,
    bool? isForeground,
    bool? isScreenOn,
  }) {
    return DeviceState(
      lowPowerMode: lowPowerMode ?? this.lowPowerMode,
      thermalState: thermalState ?? this.thermalState,
      brightness: brightness ?? this.brightness,
      refreshRate: refreshRate ?? this.refreshRate,
      networkType: networkType ?? this.networkType,
      isForeground: isForeground ?? this.isForeground,
      isScreenOn: isScreenOn ?? this.isScreenOn,
    );
  }

  /// Whether the device is in a power-constrained state.
  bool get isPowerConstrained =>
      lowPowerMode ||
      thermalState == ThermalState.serious ||
      thermalState == ThermalState.critical;

  @override
  List<Object?> get props => [
        lowPowerMode,
        thermalState,
        brightness,
        refreshRate,
        networkType,
        isForeground,
        isScreenOn,
      ];

  @override
  String toString() =>
      'DeviceState(power: $lowPowerMode, thermal: ${thermalState.name}, '
      'brightness: ${brightness.toStringAsFixed(2)}, refresh: ${refreshRate.toStringAsFixed(0)}Hz, '
      'network: ${networkType.name}, fg: $isForeground, screen: $isScreenOn)';
}

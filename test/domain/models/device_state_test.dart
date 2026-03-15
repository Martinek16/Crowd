import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/domain/models/device_state.dart';

void main() {
  group('ThermalState', () {
    test('fromString maps correctly', () {
      expect(ThermalState.fromString('nominal'), ThermalState.nominal);
      expect(ThermalState.fromString('fair'), ThermalState.fair);
      expect(ThermalState.fromString('serious'), ThermalState.serious);
      expect(ThermalState.fromString('critical'), ThermalState.critical);
      expect(ThermalState.fromString(null), ThermalState.unknown);
      expect(ThermalState.fromString('garbage'), ThermalState.unknown);
    });
  });

  group('NetworkType', () {
    test('fromString maps correctly', () {
      expect(NetworkType.fromString('wifi'), NetworkType.wifi);
      expect(NetworkType.fromString('cellular'), NetworkType.cellular);
      expect(NetworkType.fromString('none'), NetworkType.none);
      expect(NetworkType.fromString(null), NetworkType.unknown);
    });
  });

  group('DeviceState', () {
    test('default constructor creates sensible defaults', () {
      const state = DeviceState();
      expect(state.lowPowerMode, false);
      expect(state.thermalState, ThermalState.nominal);
      expect(state.brightness, 1.0);
      expect(state.refreshRate, 60.0);
      expect(state.networkType, NetworkType.unknown);
      expect(state.isForeground, true);
      expect(state.isScreenOn, true);
    });

    test('fromMap parses native data correctly', () {
      final state = DeviceState.fromMap({
        'lowPowerMode': true,
        'thermalState': 'serious',
        'brightness': 0.5,
        'refreshRate': 120.0,
        'networkType': 'wifi',
        'isForeground': false,
        'isScreenOn': false,
      });

      expect(state.lowPowerMode, true);
      expect(state.thermalState, ThermalState.serious);
      expect(state.brightness, 0.5);
      expect(state.refreshRate, 120.0);
      expect(state.networkType, NetworkType.wifi);
      expect(state.isForeground, false);
      expect(state.isScreenOn, false);
    });

    test('fromMap handles missing/null values gracefully', () {
      final state = DeviceState.fromMap({});
      expect(state.lowPowerMode, false);
      expect(state.thermalState, ThermalState.unknown);
      expect(state.brightness, 1.0);
      expect(state.isForeground, true);
    });

    test('toMap roundtrips correctly', () {
      const original = DeviceState(
        lowPowerMode: true,
        thermalState: ThermalState.fair,
        brightness: 0.75,
        refreshRate: 90.0,
        networkType: NetworkType.cellular,
        isForeground: false,
        isScreenOn: true,
      );

      final map = original.toMap();
      final restored = DeviceState.fromMap(map);

      expect(restored, original);
    });

    test('copyWith creates modified copy', () {
      const original = DeviceState();
      final modified = original.copyWith(lowPowerMode: true, brightness: 0.3);

      expect(modified.lowPowerMode, true);
      expect(modified.brightness, 0.3);
      // Unchanged fields
      expect(modified.thermalState, ThermalState.nominal);
      expect(modified.refreshRate, 60.0);
    });

    test('equality works correctly', () {
      const a = DeviceState(lowPowerMode: true);
      const b = DeviceState(lowPowerMode: true);
      const c = DeviceState(lowPowerMode: false);

      expect(a, b);
      expect(a, isNot(c));
    });

    test('isPowerConstrained detects constrained states', () {
      expect(const DeviceState().isPowerConstrained, false);
      expect(const DeviceState(lowPowerMode: true).isPowerConstrained, true);
      expect(
        const DeviceState(thermalState: ThermalState.serious).isPowerConstrained,
        true,
      );
      expect(
        const DeviceState(thermalState: ThermalState.critical).isPowerConstrained,
        true,
      );
      expect(
        const DeviceState(thermalState: ThermalState.fair).isPowerConstrained,
        false,
      );
    });
  });
}

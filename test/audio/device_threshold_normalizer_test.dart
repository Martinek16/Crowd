// test/audio/device_threshold_normalizer_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/device_threshold_normalizer.dart';

void main() {
  test('hot-mic stream raises osfTrigger above the floor', () {
    final n = DeviceThresholdNormalizer(osfFloor: 0.78);
    for (var i = 0; i < 400; i++) {
      n.update(osf: 0.9, subBass: 0.6); // consistently loud device
    }
    expect(n.osfTrigger, greaterThan(0.78));
  });

  test('quiet-mic stream lowers osfTrigger toward floor but never below it', () {
    final n = DeviceThresholdNormalizer(osfFloor: 0.78);
    for (var i = 0; i < 400; i++) {
      n.update(osf: 0.10, subBass: 0.05); // consistently quiet device
    }
    expect(n.osfTrigger, greaterThanOrEqualTo(0.78));
  });

  test('subBassTrigger tracks the device range and respects its floor', () {
    final n = DeviceThresholdNormalizer(subBassFloor: 0.30);
    for (var i = 0; i < 400; i++) {
      n.update(osf: 0.5, subBass: 0.8);
    }
    expect(n.subBassTrigger, greaterThanOrEqualTo(0.30));
  });

  test('seed makes triggers usable from the first frame', () {
    final n = DeviceThresholdNormalizer(osfFloor: 0.78);
    n.seed(osfBaseline: 0.2, osfMax: 0.9);
    expect(n.osfTrigger, closeTo(0.2 + (0.9 - 0.2) * 0.85, 1e-9));
  });

  test('silent-room stream keeps both triggers at their floors', () {
    final n = DeviceThresholdNormalizer(osfFloor: 0.78, subBassFloor: 0.30);
    for (var i = 0; i < 400; i++) {
      n.update(osf: 0.0, subBass: 0.0);
    }
    expect(n.osfTrigger, 0.78);
    expect(n.subBassTrigger, 0.30);
  });

  test('reset returns triggers to their floors after a hot-mic stream', () {
    final n = DeviceThresholdNormalizer(osfFloor: 0.78, subBassFloor: 0.30);
    for (var i = 0; i < 400; i++) {
      n.update(osf: 0.9, subBass: 0.8);
    }
    n.reset();
    expect(n.osfTrigger, 0.78);
    expect(n.subBassTrigger, 0.30);
  });
}

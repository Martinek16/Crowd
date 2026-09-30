import 'package:crowd/audio/analyzed_noise_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('noiseFloorFromConfig (ng_floor_rms)', () {
    test('missing key keeps the current floor (dark: the fixed 0.020)', () {
      expect(noiseFloorFromConfig({}, kScreenNoiseFloorRms), kScreenNoiseFloorRms);
      expect(noiseFloorFromConfig({'ng_floor_rms': null}, 0.01), 0.01);
      expect(noiseFloorFromConfig({'ng_floor_rms': double.nan}, 0.01), 0.01);
    });

    test('a configured floor is taken, clamped to [0.0005, 0.05]', () {
      expect(noiseFloorFromConfig({'ng_floor_rms': 0.003}, 0.02), 0.003);
      expect(noiseFloorFromConfig({'ng_floor_rms': 0}, 0.02), 0.0005);
      expect(noiseFloorFromConfig({'ng_floor_rms': -1}, 0.02), 0.0005);
      expect(noiseFloorFromConfig({'ng_floor_rms': 3}, 0.02), 0.05);
      expect(noiseFloorFromConfig({'ng_floor_rms': double.infinity}, 0.02), 0.02);
    });
  });
}

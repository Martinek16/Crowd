import 'package:crowd/core/dsp_params.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pll_tempo_inject reaches the native plugin, default off', () {
    expect(DspParams.nativeKeys.contains('pll_tempo_inject'), isTrue);
    expect(DspParams.pllTempoInject.defaultValue, 0);
    expect(DspParams.nativeConfigMap().containsKey('pll_tempo_inject'), isTrue);
  });
}

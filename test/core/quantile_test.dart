import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/beta_telemetry_service.dart';

void main() {
  test('nearest-rank quantile', () {
    expect(quantile(const [], 0.5), 0.0);
    expect(quantile(const [7.0], 0.1), 7.0);

    final ten = [for (int i = 1; i <= 10; i++) i.toDouble()];
    expect(quantile(ten, 0.0), 1.0);
    expect(quantile(ten, 0.10), 2.0);
    expect(quantile(ten, 0.50), 6.0);
    expect(quantile(ten, 1.0), 10.0);
  });

  test('swap gap binned in beats, not milliseconds', () {
    // 140 BPM — one beat is 428.6 ms.
    expect(swapGapBin(429, 140), 0);   // 1 beat
    expect(swapGapBin(857, 140), 1);   // 2 beats
    expect(swapGapBin(1286, 140), 2);  // 3 beats
    expect(swapGapBin(1714, 140), 3);  // 4 beats
    expect(swapGapBin(5000, 140), 4);  // 11.7 beats -> 5+

    // Sub-beat gaps fold into bin 1 rather than underflowing.
    expect(swapGapBin(50, 140), 0);
    expect(swapGapBin(0, 140), 0);

    // The same wall-clock gap is a different musical gap at a different tempo.
    expect(swapGapBin(860, 70), 0);
    expect(swapGapBin(860, 140), 1);
    expect(swapGapBin(860, 210), 2);
  });

  test('withheld-swap counts serialise deterministically', () {
    expect(formatBlockCounts(const {}), '');
    expect(formatBlockCounts(const {'pg': 12}), 'pg:12');
    // Insertion order must not change the string, or two identical windows
    // would read as different ones in the webapp.
    expect(formatBlockCounts(const {'up': 3, 'pg': 12, 'abs': 1}),
        formatBlockCounts(const {'abs': 1, 'pg': 12, 'up': 3}));
    expect(formatBlockCounts(const {'up': 3, 'pg': 12, 'abs': 1}),
        'abs:1;pg:12;up:3');
  });
}

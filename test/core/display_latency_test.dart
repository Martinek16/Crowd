import 'package:crowd/core/display_latency.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a decision belongs to the first frame that starts building after it', () {
    final m = DisplayLatencyMeter()..decision(1000);
    // A frame that started before the decision cannot show it.
    m.frame(buildStartWallUs: 900, rasterFinishWallUs: 5000);
    expect(m.samples, 0);
    m.frame(buildStartWallUs: 1200, rasterFinishWallUs: 13000);
    expect(m.samples, 1);
    expect(m.stats()!.p50, 12.0);
  });

  test('two decisions before one frame both land on it; later frames take nothing', () {
    final m = DisplayLatencyMeter()
      ..decision(1000)
      ..decision(3000);
    m.frame(buildStartWallUs: 4000, rasterFinishWallUs: 20000);
    m.frame(buildStartWallUs: 21000, rasterFinishWallUs: 36000);
    expect(m.samples, 2);
    expect(m.stats()!.p50, anyOf(17.0, 19.0));
  });

  test('a decision the screen never drew (> 1 s) is not a latency', () {
    final m = DisplayLatencyMeter()..decision(0);
    m.frame(buildStartWallUs: 2000000, rasterFinishWallUs: 2010000);
    expect(m.samples, 0);
    expect(m.stats(), isNull);
  });

  test('frame age: impossible values (clock jumps) are not samples', () {
    final m = DisplayLatencyMeter()
      ..frameAge(40)
      ..frameAge(60)
      ..frameAge(-5)
      ..frameAge(99999);
    expect(m.ageStats()!.p50, anyOf(40.0, 60.0));
    expect(m.ageStats()!.p95, 60.0);
  });

  test('p95 comes from the slow tail, not the mean', () {
    final m = DisplayLatencyMeter();
    for (var i = 0; i < 20; i++) {
      final d = i * 100000;
      m.decision(d);
      m.frame(buildStartWallUs: d + 1, rasterFinishWallUs: d + (i >= 18 ? 80000 : 10000));
    }
    expect(m.stats()!.p50, 10.0);
    expect(m.stats()!.p95, 80.0);
  });
}

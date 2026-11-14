import 'package:crowd/core/supabase_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SupabaseService.capEvents', () {
    test('returns original list if length <= maxCount', () {
      final events = List.generate(10, (i) => {'t': i * 100, 'e': 'test_$i'});
      final capped = SupabaseService.capEvents(events, maxCount: 20);
      expect(capped.length, 10);
      expect(capped.first['e'], 'test_0');
      expect(capped.last['e'], 'test_9');
    });

    test('downsamples long lists preserving head and tail', () {
      final events = List.generate(2000, (i) => {'t': i * 100, 'e': 'event_$i'});
      final capped = SupabaseService.capEvents(events, maxCount: 1000);

      // maxCount + 1 (the marker entry)
      expect(capped.length, 1001);

      // First 200 preserved exactly
      expect(capped.first['e'], 'event_0');
      expect(capped[199]['e'], 'event_199');

      // Marker entry
      expect(capped[200]['e'], 'events_downsampled');
      expect(capped[200]['total'], 2000);
      expect(capped[200]['retained'], 1000);

      // Tail (last 800) preserved
      expect(capped[201]['e'], 'event_1200');
      expect(capped.last['e'], 'event_1999');
    });

    test('handles empty list safely', () {
      final events = <Map<String, dynamic>>[];
      final capped = SupabaseService.capEvents(events, maxCount: 500);
      expect(capped, isEmpty);
    });

    test('preserves protected anomalies and incidents from the middle of long sessions', () {
      final events = List.generate(2000, (i) => {'t': i * 100, 'e': 'beat_sample'});
      // Inject anomalies into the middle section (e.g. index 500 and 600)
      events[500] = {'t': 50000, 'e': 'cadence_drop', 'pct': 40};
      events[600] = {'t': 60000, 'e': 'watchdog', 'action': 'restart'};
      events[700] = {'t': 70000, 'e': 'swap_drought', 'gap_ms': 8500};

      final capped = SupabaseService.capEvents(events, maxCount: 1000);
      final eventTypes = capped.map((e) => e['e']).toSet();

      expect(eventTypes.contains('cadence_drop'), isTrue);
      expect(eventTypes.contains('watchdog'), isTrue);
      expect(eventTypes.contains('swap_drought'), isTrue);
    });
  });
}

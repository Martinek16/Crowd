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

    test('bounds mid-session beat_sample rows and says how it thinned them', () {
      // 4 h session: 1440 beat_sample rows (one per 10 s) among other events.
      final events = <Map<String, dynamic>>[
        for (var i = 0; i < 200; i++) {'t': i, 'e': 'swap'},
        for (var i = 0; i < 1440; i++) {'t': 10000 + i * 10000, 'e': 'beat_sample', 'i': i},
        for (var i = 0; i < 1000; i++) {'t': 20000000 + i, 'e': 'swap'},
      ];
      final out = SupabaseService.capEvents(events, maxCount: 1200, maxMidBeatSamples: 400);
      final samples = out.where((e) => e['e'] == 'beat_sample').toList();
      expect(samples.length, lessThanOrEqualTo(400));
      expect(samples.length, greaterThan(300));
      final marker = out.firstWhere((e) => e['e'] == 'beat_samples_thinned');
      expect(marker['total'], 1440);
      expect(marker['every'], 4);
      expect(marker['kept'], samples.length);
      // evenly spread, in order
      expect(samples.first['i'], 0);
      expect(samples.last['i'], greaterThan(1400));
      // head and tail untouched
      expect(out.take(200).every((e) => e['e'] == 'swap'), isTrue);
      expect(out.last['t'], 20000999);
    });

    test('keeps every beat_sample when there are few', () {
      final events = <Map<String, dynamic>>[
        for (var i = 0; i < 200; i++) {'t': i, 'e': 'swap'},
        for (var i = 0; i < 300; i++) {'t': 10000 + i * 10000, 'e': 'beat_sample'},
        for (var i = 0; i < 1000; i++) {'t': 9000000 + i, 'e': 'swap'},
      ];
      final out = SupabaseService.capEvents(events);
      expect(out.where((e) => e['e'] == 'beat_sample').length, 300);
      expect(out.any((e) => e['e'] == 'beat_samples_thinned'), isFalse);
    });
  });
}

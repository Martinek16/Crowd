import 'dart:typed_data';

import 'package:crowd/features/group_mode/careful_signal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CarefulSignal', () {
    test('round-trips, and off is the empty heartbeat of an older app', () {
      expect(CarefulSignal.decode(CarefulSignal.encode(careful: true)), isTrue);
      expect(CarefulSignal.encode(careful: false), isEmpty);
      expect(CarefulSignal.decode(CarefulSignal.encode(careful: false)), isFalse);
    });

    test('junk never turns it on by accident', () {
      expect(CarefulSignal.decode(Uint8List(0)), isFalse);
      expect(CarefulSignal.decode(Uint8List.fromList([0x00])), isFalse);
      expect(CarefulSignal.decode(Uint8List.fromList([0xFE])), isFalse);
      // Other bits are ignored, the careful bit still reads.
      expect(CarefulSignal.decode(Uint8List.fromList([0xFF])), isTrue);
    });
  });

  group('CarefulAggregator', () {
    test('one flagged guest makes the show careful; none does not', () {
      final a = CarefulAggregator();
      expect(a.anyActive(0), isFalse);
      a.report('g1', false, 0);
      expect(a.anyActive(0), isFalse);
      a.report('g2', true, 0);
      expect(a.anyActive(1000), isTrue);
    });

    test('the flag lapses when the guest goes silent', () {
      final a = CarefulAggregator()..report('g', true, 0);
      expect(a.anyActive(CarefulAggregator.expireAfterMs), isTrue);
      expect(a.anyActive(CarefulAggregator.expireAfterMs + 1), isFalse);
    });

    test('a re-sent flag keeps it alive; an unflagged heartbeat clears it', () {
      final a = CarefulAggregator();
      for (var t = 0; t <= 60000; t += CarefulAggregator.guestResendMs) {
        a.report('g', true, t);
        expect(a.anyActive(t), isTrue);
      }
      a.report('g', false, 61000);
      expect(a.anyActive(61000), isFalse);
    });

    test('two guests: the show stays careful until both are gone', () {
      final a = CarefulAggregator()
        ..report('a', true, 0)
        ..report('b', true, 10000);
      a.remove('a');
      expect(a.anyActive(15000), isTrue);
      expect(a.anyActive(10000 + CarefulAggregator.expireAfterMs + 1), isFalse);
    });

    test('sender-chosen keys cannot grow it without bound', () {
      final a = CarefulAggregator();
      for (var i = 0; i < CarefulAggregator.maxTracked * 3; i++) {
        a.report('x$i', true, 0);
      }
      expect(a.anyActive(0), isTrue);
      a.clear();
      expect(a.anyActive(0), isFalse);
    });
  });
}

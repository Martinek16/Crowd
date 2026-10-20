import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/grid_flip_floor.dart';
import 'package:crowd/features/visualizer/visual_state_machine.dart';

void main() {
  group('GridFlipFloor', () {
    test('floor constant matches VisualStateMachine photosensitivity floor (334ms)', () {
      final floor = GridFlipFloor();
      expect(floor.minGapMs, equals(VisualStateMachine.kPhotosensitivityFloorMs));
      expect(floor.minGapMs, equals(334));
    });

    test('dark-launch default: off by default, passes flips through', () {
      final floor = GridFlipFloor();
      expect(floor.enabled, isFalse);

      // Offer flip at t = 100
      expect(floor.offer(target: false, current: true, nowMs: 100), isFalse);
      // Immediate second flip at t = 142 (42ms gap) passes through because disabled
      expect(floor.offer(target: true, current: false, nowMs: 142), isTrue);
      expect(floor.deferred, equals(0));
      expect(floor.cancelled, equals(0));
    });

    test('remote config toggles enabled flag', () {
      final floor = GridFlipFloor();
      expect(floor.enabled, isFalse);

      floor.applyRemoteConfig({'gs_flip_floor_enabled': 1.0});
      expect(floor.enabled, isTrue);

      floor.applyRemoteConfig({'gs_flip_floor_enabled': 0.0});
      expect(floor.enabled, isFalse);
    });

    test('enabled: first flip commits immediately', () {
      final floor = GridFlipFloor()..applyRemoteConfig({'gs_flip_floor_enabled': 1.0});

      expect(floor.offer(target: false, current: true, nowMs: 1000), isFalse);
      expect(floor.deferred, equals(0));
      expect(floor.cancelled, equals(0));
    });

    test('enabled: second flip under 334ms is deferred and released at floor', () {
      final floor = GridFlipFloor()..applyRemoteConfig({'gs_flip_floor_enabled': 1.0});

      // First flip at 1000ms: true -> false
      expect(floor.offer(target: false, current: true, nowMs: 1000), isFalse);

      // Second flip attempt at 1050ms (+50ms): false -> true (under 334ms floor)
      expect(floor.offer(target: true, current: false, nowMs: 1050), isNull);
      expect(floor.deferred, equals(1));

      // Tick before floor: at 1200ms (+200ms from last flip) -> still null
      expect(floor.tick(current: false, nowMs: 1200), isNull);

      // Tick at 1334ms (exactly +334ms from 1000ms) -> releases deferred target true!
      expect(floor.tick(current: false, nowMs: 1334), isTrue);

      // Next tick -> nothing pending
      expect(floor.tick(current: true, nowMs: 1350), isNull);
    });

    test('enabled: rapid A->B->A inside floor cancels without any strobe', () {
      final floor = GridFlipFloor()..applyRemoteConfig({'gs_flip_floor_enabled': 1.0});

      // t = 1000: initial flip to showing A (true)
      expect(floor.offer(target: true, current: false, nowMs: 1000), isTrue);

      // t = 1042 (+42ms): grid attempts flip to B (false) -> deferred
      expect(floor.offer(target: false, current: true, nowMs: 1042), isNull);
      expect(floor.deferred, equals(1));

      // t = 1109 (+67ms later, +109ms from flip): grid flips back to A (true) -> cancelled!
      expect(floor.offer(target: true, current: true, nowMs: 1109), isNull);
      expect(floor.cancelled, equals(1));

      // t = 1334: floor elapses, nothing should flip because target is already shown
      expect(floor.tick(current: true, nowMs: 1334), isNull);
      expect(floor.tick(current: true, nowMs: 1500), isNull);
    });

    test('reset clears all deferred targets and counters', () {
      final floor = GridFlipFloor()..applyRemoteConfig({'gs_flip_floor_enabled': 1.0});

      expect(floor.offer(target: false, current: true, nowMs: 1000), isFalse);
      expect(floor.offer(target: true, current: false, nowMs: 1050), isNull);
      expect(floor.deferred, equals(1));

      floor.reset();

      // Enabled state is preserved (it is config)
      expect(floor.enabled, isTrue);
      expect(floor.deferred, equals(0));
      expect(floor.cancelled, equals(0));
      expect(floor.tick(current: false, nowMs: 2000), isNull);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

void main() {
  group('swapOnDownbeat', () {
    test('a swap just before the bar line belongs to the downbeat', () {
      // The fire lead puts 91.6 % of swaps in phase 0.75-1.0 (session
      // 8509c4eb). At phase 0.9 of beat 3 of 4, the beat being announced is
      // beat 0 of the next bar.
      expect(
        swapOnDownbeat(phase: 0.9, beatInBar: 3, beatsPerBar: 4),
        isTrue,
      );
      // The old reading — beatInBar == 0 — called this beat 3, not a downbeat.
      expect(3 == 0, isFalse);
    });

    test('a swap just after the bar line still belongs to the downbeat', () {
      expect(
        swapOnDownbeat(phase: 0.05, beatInBar: 0, beatsPerBar: 4),
        isTrue,
      );
    });

    test('the half beat is the boundary', () {
      // Exactly 0.5 already counts as the next beat.
      expect(swapOnDownbeat(phase: 0.5, beatInBar: 3, beatsPerBar: 4), isTrue);
      expect(
        swapOnDownbeat(phase: 0.499, beatInBar: 3, beatsPerBar: 4),
        isFalse,
      );
    });

    test('every other beat of the bar is not a downbeat', () {
      for (final beat in [0, 1, 2]) {
        expect(
          swapOnDownbeat(phase: 0.9, beatInBar: beat, beatsPerBar: 4),
          isFalse,
          reason: 'phase 0.9 of beat $beat announces beat ${beat + 1}',
        );
      }
      for (final beat in [1, 2, 3]) {
        expect(
          swapOnDownbeat(phase: 0.1, beatInBar: beat, beatsPerBar: 4),
          isFalse,
        );
      }
    });

    test('a stride-2 cadence scores 0 % or 50 %, never 3 %', () {
      // The failure the artifact hid: with one swap every other beat the
      // measurement can only land on two values, so 2.9 % could never have
      // been real.
      var onPhase = 0;
      var offPhase = 0;
      for (var beat = 0; beat < 64; beat += 2) {
        if (swapOnDownbeat(
            phase: 0.9, beatInBar: (beat - 1) % 4, beatsPerBar: 4)) {
          onPhase++;
        }
        if (swapOnDownbeat(
            phase: 0.9, beatInBar: beat % 4, beatsPerBar: 4)) {
          offPhase++;
        }
      }
      expect(onPhase / 32, 0.5);
      expect(offPhase / 32, 0.0);
    });

    test('other bar lengths work', () {
      expect(swapOnDownbeat(phase: 0.8, beatInBar: 2, beatsPerBar: 3), isTrue);
      expect(swapOnDownbeat(phase: 0.8, beatInBar: 5, beatsPerBar: 6), isTrue);
      expect(swapOnDownbeat(phase: 0.8, beatInBar: 4, beatsPerBar: 6), isFalse);
    });

    test('no bar information is never a downbeat', () {
      expect(swapOnDownbeat(phase: 0.9, beatInBar: -1, beatsPerBar: 4), isFalse);
      expect(swapOnDownbeat(phase: 0.9, beatInBar: 0, beatsPerBar: 0), isFalse);
    });

    test('a phase outside 0..1 is folded, not trusted', () {
      expect(swapOnDownbeat(phase: 1.9, beatInBar: 3, beatsPerBar: 4), isTrue);
      expect(swapOnDownbeat(phase: -0.1, beatInBar: 3, beatsPerBar: 4), isTrue);
      expect(swapOnDownbeat(phase: -0.6, beatInBar: 3, beatsPerBar: 4), isFalse);
    });
  });
}

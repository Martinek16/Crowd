import 'dart:io';

import 'package:crowd/features/visualizer/visual_state_machine.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

/// Code-level WCAG floor under `se_beat_refractory`.
///
/// The live config has `se_beat_refractory = 0` on 1.4.9–1.5.2, which makes
/// `beatRefractoryBlocks` a constant `false` and leaves `_commitUnifiedSwap` —
/// 71–97 % of all colour swaps depending on the version — with no rate guard at
/// all. [absoluteFloorBlocks] is the floor a config row cannot delete.
void main() {
  final source = File(
    'lib/features/visualizer/visualizer_effects.dart',
  ).readAsStringSync();

  group('the floor value', () {
    test('is the 3 Hz photosensitivity constant, not the old 4 Hz 250 ms', () {
      expect(VisualStateMachine.kPhotosensitivityFloorMs, 334);
      expect(VisualStateMachine.kPhotosensitivityFloorMs,
          greaterThanOrEqualTo(334));
      // Whitespace-agnostic: the repo checks out with CRLF line endings.
      expect(
        RegExp(r'static const int _absoluteMinSwapGapMs\s*=\s*'
                r'VisualStateMachine\.kPhotosensitivityFloorMs;')
            .hasMatch(source),
        isTrue,
      );
    });

    test('is not remote-configurable', () {
      // A remote key writing this field would reintroduce exactly the
      // se_beat_refractory failure mode.
      expect(source.contains("'se_absolute_min_gap"), isFalse);
      expect(source.contains('_absoluteMinSwapGapMs ='), isTrue);
      expect(
        RegExp(r'_absoluteMinSwapGapMs\s*=').allMatches(source).length,
        1,
        reason: 'exactly one assignment — the const declaration',
      );
    });

    test('the sibling defaults were raised with it', () {
      for (final path in const <String>[
        'lib/audio/swap_color_gate.dart',
        'lib/audio/unified_beat_chain.dart',
        'lib/audio/textural_novelty.dart',
      ]) {
        final src = File(path).readAsStringSync();
        expect(src, contains('absoluteMinGapMs = 334'), reason: path);
        expect(src.contains('absoluteMinGapMs = 250'), isFalse, reason: path);
      }
    });
  });

  group('absoluteFloorBlocks', () {
    test('blocks anything closer than the floor', () {
      for (var gap = 0; gap < 334; gap += 37) {
        expect(
          absoluteFloorBlocks(nowMs: 10000 + gap, lastColorSwapMs: 10000),
          isTrue,
          reason: 'gap=$gap',
        );
      }
    });

    test('admits exactly at the floor and beyond', () {
      expect(absoluteFloorBlocks(nowMs: 10334, lastColorSwapMs: 10000), isFalse);
      expect(absoluteFloorBlocks(nowMs: 99999, lastColorSwapMs: 10000), isFalse);
    });

    test('exempts the first swap of a session so power-on still lights up', () {
      // The watchdog fires on the first analyzed frame with _lastColorSwapMs
      // still 0; blocking that leaves the show dark at power-on.
      expect(absoluteFloorBlocks(nowMs: 1, lastColorSwapMs: 0), isFalse);
      expect(absoluteFloorBlocks(nowMs: 1, lastColorSwapMs: -1), isFalse);
    });

    test('a 10-call burst inside 100 ms yields one swap and nine blocks', () {
      var lastSwapMs = 0;
      var swaps = 0;
      var blocks = 0;
      for (var i = 0; i < 10; i++) {
        final nowMs = 50000 + i * 10;
        if (absoluteFloorBlocks(nowMs: nowMs, lastColorSwapMs: lastSwapMs)) {
          blocks++;
        } else {
          swaps++;
          lastSwapMs = nowMs;
        }
      }
      expect(swaps, 1);
      expect(blocks, 9);
    });

    test('caps the sustained rate at 3 Hz over a long run', () {
      var lastSwapMs = 0;
      var swaps = 0;
      // Ask every 10 ms for 10 s — 1000 requests.
      for (var nowMs = 1; nowMs <= 10000; nowMs += 10) {
        if (!absoluteFloorBlocks(nowMs: nowMs, lastColorSwapMs: lastSwapMs)) {
          swaps++;
          lastSwapMs = nowMs;
        }
      }
      // 10 s at a 334 ms floor: at most 30 swaps (the first one is the exempt
      // session opener).
      expect(swaps, lessThanOrEqualTo(31));
      expect(swaps / 10.0, lessThanOrEqualTo(3.1));
    });
  });

  group('every commit path calls it', () {
    for (final fn in const <String>[
      '_commitUnifiedSwap',
      '_commitTexturalSwap',
      '_commitWatchdogSwap',
    ]) {
      test(fn, () {
        final start =
            RegExp('(void|bool) $fn\\(').firstMatch(source)?.start ?? -1;
        expect(start, greaterThan(0), reason: '$fn not found');
        // The guard must sit before the body mutates _lastColorSwapMs.
        final mutate = source.indexOf('_lastColorSwapMs = nowMs;', start);
        final guard = source.indexOf('_absoluteFloorBlocks(nowMs)', start);
        expect(guard, greaterThan(0));
        expect(guard, lessThan(mutate), reason: '$fn: guard must precede commit');
      });
    }

    test('the block reason is logged so blocks.abs is visible', () {
      expect(source, contains("_logBlock('abs')"));
      expect(
        RegExp(r"_logBlock\('abs'\)").allMatches(source).length,
        3,
        reason: 'one per commit path',
      );
    });
  });
}

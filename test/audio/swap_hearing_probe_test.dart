import 'package:crowd/audio/swap_hearing_probe.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [probe] frame by frame (20 ms) from [fromMs] to [toMs], with onset
/// edges on the frames nearest [onsets] and regular edges nearest [regular].
List<SwapHearing> run(
  SwapHearingProbe probe, {
  required double fromMs,
  required double toMs,
  List<double> onsets = const [],
  List<double> regular = const [],
  Map<double, String> swaps = const {},
  double leadMs = 80,
}) {
  final out = <SwapHearing>[];
  bool hit(List<double> ts, double t) => ts.any((o) => (o - t).abs() < 10);
  for (var t = fromMs; t <= toMs; t += 20) {
    out.addAll(probe.onFrame(
      nowMs: t,
      onset: hit(onsets, t),
      regular: hit(regular, t),
    ));
    for (final e in swaps.entries) {
      if ((e.key - t).abs() < 10) {
        probe.noteSwap(beatMs: t + leadMs, path: e.value);
      }
    }
  }
  return out;
}

void main() {
  group('SwapHearingProbe', () {
    test('a swap with an onset on its beat is heard, offset measured', () {
      final p = SwapHearingProbe();
      // Swap committed at 1000 for the beat at 1080; onset at 1100 (+20).
      final r = run(p,
          fromMs: 0,
          toMs: 2000,
          onsets: [1100],
          regular: [1100],
          swaps: {1000: 'in'});
      expect(r, hasLength(1));
      expect(r.single.path, 'in');
      expect(r.single.onset, isTrue);
      expect(r.single.regular, isTrue);
      expect(r.single.offsetMs, closeTo(20, 1e-9));
    });

    test('a swap in silence is not heard and has no offset', () {
      final p = SwapHearingProbe();
      final r = run(p, fromMs: 0, toMs: 2000, swaps: {1000: 'co'});
      expect(r.single.onset, isFalse);
      expect(r.single.regular, isFalse);
      expect(r.single.offsetMs.isNaN, isTrue);
    });

    test('an onset outside the heard window is not heard but still measured', () {
      final p = SwapHearingProbe();
      // Beat at 1080, onset at 1240: +160, inside the search, outside heard.
      final r = run(p,
          fromMs: 0, toMs: 2000, onsets: [1240], swaps: {1000: 'in'});
      expect(r.single.onset, isFalse);
      expect(r.single.offsetMs, closeTo(160, 1e-9));
    });

    test('an onset BEFORE the swap was committed still counts for its beat', () {
      final p = SwapHearingProbe();
      // Onset at 1040, swap committed at 1060 for the beat at 1140: -100.
      final r = run(p,
          fromMs: 0, toMs: 2000, onsets: [1040], swaps: {1060: 'in'});
      expect(r.single.offsetMs, closeTo(-100, 1e-9));
      expect(r.single.onset, isFalse, reason: '|−100| > 80');
    });

    test('an irregular onset is heard as onset, not as regular', () {
      final p = SwapHearingProbe();
      final r = run(p,
          fromMs: 0, toMs: 2000, onsets: [1080], swaps: {1000: 'fw'});
      expect(r.single.onset, isTrue);
      expect(r.single.regular, isFalse);
    });

    test('the nearest onset wins when two are in range', () {
      final p = SwapHearingProbe();
      final r = run(p,
          fromMs: 0, toMs: 2000, onsets: [900, 1060], swaps: {1000: 'in'});
      expect(r.single.offsetMs, closeTo(-20, 1e-9));
    });

    test('resolution waits for the search window to close', () {
      final p = SwapHearingProbe();
      p.noteSwap(beatMs: 1000, path: 'in');
      expect(p.onFrame(nowMs: 1240, onset: false, regular: false), isEmpty);
      expect(p.onFrame(nowMs: 1250, onset: false, regular: false), hasLength(1));
      expect(p.onFrame(nowMs: 1300, onset: false, regular: false), isEmpty,
          reason: 'a swap is resolved once');
    });

    test('many swaps resolve in order, each against its own beat', () {
      final p = SwapHearingProbe();
      // Beats every 500 ms; onsets only on every second one.
      final swaps = {for (var i = 0; i < 8; i++) 1000.0 + 500 * i: 'in'};
      final onsets = [for (var i = 0; i < 8; i += 2) 1080.0 + 500 * i];
      final r = run(p,
          fromMs: 0, toMs: 6000, onsets: onsets, swaps: swaps);
      expect(r.map((h) => h.onset).toList(),
          [true, false, true, false, true, false, true, false]);
    });

    test('reset drops pending swaps and onset history', () {
      final p = SwapHearingProbe();
      p.onFrame(nowMs: 1000, onset: true, regular: true);
      p.noteSwap(beatMs: 1000, path: 'in');
      p.reset();
      expect(p.onFrame(nowMs: 2000, onset: false, regular: false), isEmpty);
      p.noteSwap(beatMs: 2000, path: 'in');
      final r = p.onFrame(nowMs: 2300, onset: false, regular: false);
      expect(r.single.offsetMs.isNaN, isTrue,
          reason: 'the onset before the reset must not be found');
    });

    test('a non-finite beat is ignored, not resolved as NaN forever', () {
      final p = SwapHearingProbe();
      p.noteSwap(beatMs: double.nan, path: 'in');
      expect(p.onFrame(nowMs: 1e9, onset: false, regular: false), isEmpty);
    });
  });
}

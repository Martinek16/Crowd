// test/features/visualizer/startup_band_test.dart
//
// §4.2-b on the live path (se_startup_band).
//
// What the owner sees, 15. 9. 2026: "na zacetku je menjal na vsako, potem pa
// prestavi". Every damper on this path requires a LOCKED clock — the phase
// guard, the colour fold and the downbeat anchor all test it — so before the
// lock the colour swaps on every fired beat, and at the lock three of them
// engage at once and the cadence steps down.
//
// These tests try to break the floor rather than confirm it: the default must
// be byte-identical to today, it must never speed anything up, it must do
// nothing without a tempo, and it must stop the moment the clock locks — the
// settled path owns the cadence from there.
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

SwapEffect _on() =>
    SwapEffect()..applyRemoteConfig(<String, dynamic>{'se_startup_band': 1.0});

void main() {
  group('se_startup_band — the start-up sits in the settled band', () {
    test('default off: the start-up is byte-identical to today', () {
      final eff = SwapEffect();
      for (var bpm = 40.0; bpm <= 240.0; bpm += 5.0) {
        expect(eff.startupStrideFloor(bpm: bpm, locked: false, current: 1), 1,
            reason: 'bpm=$bpm changed with the flag off');
      }
    });

    test('an explicit 0 is the same as never setting it', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_startup_band': 0.0});
      expect(eff.startupStrideFloor(bpm: 128, locked: false, current: 1), 1);
    });

    test('unlocked and fast: the stride is raised into the 560 ms band', () {
      // 128 BPM = 469 ms a beat, under the band, so a colour on every beat is
      // outside the band the settled state lives in. Stride 2 = 938 ms.
      final eff = _on();
      expect(eff.startupStrideFloor(bpm: 128, locked: false, current: 1), 2);
    });

    test('unlocked and slow: nothing to raise, the beat is already in band',
        () {
      // 90 BPM = 667 ms, already past 560, so the floor must not touch it.
      final eff = _on();
      expect(eff.startupStrideFloor(bpm: 90, locked: false, current: 1), 1);
    });

    test('it only ever RAISES — a settled stride is never cut', () {
      final eff = _on();
      for (final bpm in <double>[60, 90, 120, 128, 174, 200]) {
        for (final cur in <int>[1, 2, 4, 8]) {
          final n = eff.startupStrideFloor(bpm: bpm, locked: false, current: cur);
          expect(n, greaterThanOrEqualTo(cur),
              reason: 'bpm=$bpm current=$cur became $n — the floor sped the '
                  'colour up');
        }
      }
    });

    test('with no tempo it does nothing — the first seconds are unchanged', () {
      // Before the measure answers there is no tempo to put in a band, and
      // inventing one would be a cadence built on a guess.
      final eff = _on();
      expect(eff.startupStrideFloor(bpm: 0, locked: false, current: 1), 1);
      expect(eff.startupStrideFloor(bpm: -1, locked: false, current: 1), 1);
    });

    test('once locked the floor is gone — the settled path owns the cadence',
        () {
      final eff = _on();
      expect(eff.startupStrideFloor(bpm: 128, locked: true, current: 1), 1,
          reason: 'the start-up rule outlived the start-up');
    });

    test('it agrees with the band the settled path uses, at every tempo', () {
      // The whole point is ONE band, not a second one that happens to be
      // near it. Any tempo where these two disagree is a step by another name.
      final eff = _on();
      for (var bpm = 40.0; bpm <= 240.0; bpm += 1.0) {
        final settled = eff.strideForBpm(bpm, 1);
        final startup = eff.startupStrideFloor(bpm: bpm, locked: false, current: 1);
        expect(startup, settled, reason: 'bpm=$bpm: $startup against $settled');
      }
    });

    test('a moved band moves the start-up with it', () {
      // §12.4: the key that tunes the settled band must tune this too, or the
      // two drift apart the first time the band is touched in the field.
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'se_startup_band': 1.0,
          'se_stride_band_min_ms': 900.0,
        });
      // 90 BPM = 667 ms: inside the old band, under the new one.
      expect(eff.startupStrideFloor(bpm: 90, locked: false, current: 1), 2);
    });
  });
}

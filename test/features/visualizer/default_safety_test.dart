// test/features/visualizer/default_safety_test.dart
//
// §12.6 — the compile-time default is the only value guaranteed to run.
//
// Remote config is an improvement, not a precondition. A build compiled without
// --dart-define-from-file reads no config, misses nothing (there is nothing to
// miss), warns nobody, and runs on Dart defaults for its whole life. 1.6.0+42
// was such a build: `se_pulse_gain = 0` sat in every dsp_version_config row
// while the phone drew `lerp(palette, white, t)` with t up to 0.27, because the
// compile-time default was the A/B value 0.30 and the row never arrived.
//
// So the question this file asks of the render path is the one §12.6 states:
// **if configuration never comes, is this the value I want?**
//
// §14.-1 mutation check, done 2026-09-13: setting `_pulseGain` back to 0.30
// fails the first group; setting `FlashLimiter._enabled` back to false fails
// the second. Both were confirmed red for the right reason, then reverted.
import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('no config at all: the drawn colour is the palette colour', () {
    test('the per-beat whitening pulse is off at every confidence', () {
      final eff = SwapEffect();
      for (var c = 0.0; c <= 1.0; c += 0.05) {
        expect(eff.pulseGainAt(c), 0.0, reason: 'confidence=$c');
      }
    });

    test('an empty config map leaves it off — absent is not zero by accident',
        () {
      final eff = SwapEffect()..applyRemoteConfig(<String, dynamic>{});
      expect(eff.pulseGainAt(1.0), 0.0);
    });

    test('the A/B value still reaches it when a row actually arrives', () {
      // The lever is not removed, only its unsafe resting position. Without
      // this the fix would read as "the pulse was deleted", and the next person
      // would re-add the constant rather than set the column.
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_pulse_gain': 0.30});
      expect(eff.pulseGainAt(1.0), 0.30);
    });
  });

  group('no config at all: the photosensitivity guard is armed', () {
    test('FlashLimiter defaults to enabled', () {
      expect(FlashLimiter().enabled, isTrue);
    });

    test('remote fl_enabled = 0 cannot disable it (MS-08 un-bypassable)', () {
      final notices = <String>[];
      final fl = FlashLimiter()
        ..onSafetyNotice = notices.add
        ..applyRemoteConfig(<String, dynamic>{'fl_enabled': 0});
      expect(fl.enabled, isTrue);
      expect(notices, isNotEmpty);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/device_threshold_normalizer.dart';

DeviceThresholdNormalizer _on({Map<String, dynamic> extra = const {}}) =>
    DeviceThresholdNormalizer()
      ..applyRemoteConfig({'dtn_ext_enabled': 1, ...extra});

/// Feeds [frames] identical frames of the extension signals.
void _feed(
  DeviceThresholdNormalizer d, {
  required int frames,
  double clarity = 0.0,
  double? nativeConf,
  double rms = 0.05,
}) {
  for (var i = 0; i < frames; i++) {
    d.update(
        osf: 0.3, subBass: 0.1, clarity: clarity, nativeConf: nativeConf, rms: rms);
  }
}

void main() {
  group('DTN extension — dark launch + activation', () {
    test('disabled by default: extActive never true', () {
      final d = DeviceThresholdNormalizer();
      _feed(d, frames: 2000, clarity: 0.2, nativeConf: 0.1, rms: 0.01);
      expect(d.extActive, isFalse);
    });

    test('min-sample count gates activation (default 300)', () {
      final d = _on();
      _feed(d, frames: 299, clarity: 0.2, nativeConf: 0.1);
      expect(d.extActive, isFalse);
      _feed(d, frames: 1, clarity: 0.2, nativeConf: 0.1);
      expect(d.extActive, isTrue);
    });

    test('dtn_min_samples clamped to [50, 3000]', () {
      final fast = _on(extra: {'dtn_min_samples': 1}); // → 50
      _feed(fast, frames: 49);
      expect(fast.extActive, isFalse);
      _feed(fast, frames: 1);
      expect(fast.extActive, isTrue);

      final slow = _on(extra: {'dtn_min_samples': 999999}); // → 3000
      _feed(slow, frames: 2999);
      expect(slow.extActive, isFalse);
      _feed(slow, frames: 1);
      expect(slow.extActive, isTrue);
    });

    test('reset clears samples and distributions', () {
      final d = _on();
      _feed(d, frames: 400, clarity: 0.8, nativeConf: 0.5, rms: 0.001);
      expect(d.extActive, isTrue);
      d.reset();
      expect(d.extActive, isFalse);
      // Distributions cleared → triggers back at their floors.
      expect(d.clarityTrigger, 0.25);
      expect(d.nativeConfTrigger, 0.08);
    });
  });

  group('DTN extension — triggers', () {
    test('weak-clarity device: trigger lands well below the static 0.45', () {
      final d = _on();
      // Device whose clarity never exceeds ~0.30 (baseline ~0.10 via mix).
      for (var i = 0; i < 2000; i++) {
        d.update(osf: 0.3, subBass: 0.1, clarity: i % 8 == 0 ? 0.30 : 0.08);
      }
      // baseline ≈ 0.11, max ≈ 0.30 → trigger ≈ 0.11 + 0.19·0.85 ≈ 0.27.
      expect(d.clarityTrigger, lessThan(0.35));
      expect(d.clarityTrigger, greaterThanOrEqualTo(0.25)); // abs floor holds
    });

    test('clarity trigger never sinks below its configured floor', () {
      final d = _on(extra: {'dtn_clar_floor': 0.10});
      _feed(d, frames: 2000, clarity: 0.01);
      expect(d.clarityTrigger, 0.10);
      // Floor key clamp: garbage 5.0 clamps to 0.45.
      final g = _on(extra: {'dtn_clar_floor': 5.0});
      _feed(g, frames: 100, clarity: 0.01);
      expect(g.clarityTrigger, 0.45);
    });

    test('native-conf trigger follows the session distribution + floor', () {
      final d = _on();
      // The limbo class: raw conf hovers at ~0.13 with rare 0.2 peaks.
      for (var i = 0; i < 2000; i++) {
        d.update(
            osf: 0.3, subBass: 0.1, nativeConf: i % 10 == 0 ? 0.20 : 0.13);
      }
      // Device-relative floor sits inside the observed band — below the
      // static 0.40 gate that this device could never clear.
      expect(d.nativeConfTrigger, lessThan(0.25));
      expect(d.nativeConfTrigger, greaterThanOrEqualTo(0.08));
    });

    test('null nativeConf frames do not move the conf distribution', () {
      final a = _on();
      final b = _on();
      _feed(a, frames: 500, nativeConf: 0.5);
      _feed(b, frames: 500, nativeConf: null);
      expect(a.nativeConfTrigger, greaterThan(b.nativeConfTrigger));
      expect(b.nativeConfTrigger, 0.08); // untouched floor
    });

    test('nf abs-min trigger sits just above the quietest observed rms', () {
      final d = _on();
      // Music at 0.05 with occasional true-quiet dips to 0.002.
      for (var i = 0; i < 3000; i++) {
        d.update(osf: 0.3, subBass: 0.1, rms: i % 50 == 0 ? 0.002 : 0.05);
      }
      final t = d.nfAbsMinTrigger;
      expect(t, greaterThanOrEqualTo(0.0005)); // clamp floor
      expect(t, lessThanOrEqualTo(0.005));     // clamp cap
      expect(t, greaterThan(0.002),
          reason: 'trigger must sit above the raw min (percentile toward baseline)');
    });

    test('one dead frame cannot pin the nf min at zero forever', () {
      final d = _on();
      d.update(osf: 0.3, subBass: 0.1, rms: 0.0); // dead frame at start
      _feed(d, frames: 5000, rms: 0.05);          // healthy session after
      // The min bleeds back toward the baseline, so the trigger recovers
      // above the hard clamp floor instead of staying pinned at it.
      expect(d.nfAbsMinTrigger, greaterThan(0.0005));
    });

    test('RELAX-ONLY: a loud device can never tighten a gate', () {
      // Regression 2026-07-28. A phone that is merely loud has every session
      // percentile sitting high; if the raw trigger were used directly it
      // would RAISE the floors and starve detection on exactly the devices
      // that were working. The nf-abs-min consumer had this bug.
      final d = _on(extra: {'dtn_min_samples': 50});
      for (var i = 0; i < 3000; i++) {
        d.update(
          osf: 0.3,
          subBass: 0.1,
          clarity: 0.95,     // way above the static 0.45 gate
          nativeConf: 0.90,  // way above the static 0.40 gate
          rms: 0.40,         // never quiet -> high relative nf floor
        );
      }
      expect(d.extActive, isTrue);
      // Raw triggers are all above the static floors...
      expect(d.clarityTrigger, greaterThan(0.45));
      expect(d.nativeConfTrigger, greaterThan(0.40));
      expect(d.nfAbsMinTrigger, greaterThan(0.0012));
      // ...yet every effective floor is exactly the static one.
      expect(d.clarityFloor(0.45), 0.45);
      expect(d.nativeConfFloor(0.40), 0.40);
      expect(d.nfAbsMin(0.0012), 0.0012);
    });

    test('relax-only still LOWERS the floor on a weak device', () {
      final d = _on(extra: {'dtn_min_samples': 50});
      for (var i = 0; i < 3000; i++) {
        d.update(
            osf: 0.3, subBass: 0.1, clarity: 0.10, nativeConf: 0.12, rms: 0.002);
      }
      expect(d.clarityFloor(0.45), lessThan(0.45));
      expect(d.nativeConfFloor(0.40), lessThan(0.40));
      expect(d.nfAbsMin(0.0012), lessThanOrEqualTo(0.0012));
    });

    test('inactive extension returns the static floors bit-exact', () {
      final off = DeviceThresholdNormalizer();
      _feed(off, frames: 3000, clarity: 0.01, nativeConf: 0.01, rms: 0.001);
      expect(off.clarityFloor(0.45), 0.45);
      expect(off.nativeConfFloor(0.40), 0.40);
      expect(off.nfAbsMin(0.0012), 0.0012);
    });

    test('percentile keys are clamped', () {
      final d = _on(extra: {'dtn_clar_percentile': 99.0}); // → 0.99
      for (var i = 0; i < 1000; i++) {
        d.update(osf: 0.3, subBass: 0.1, clarity: i % 4 == 0 ? 0.6 : 0.1);
      }
      // At pct 0.99 the trigger sits essentially at the running max, no
      // higher — an unclamped 99 would explode past it.
      expect(d.clarityTrigger, lessThanOrEqualTo(0.6 + 1e-9));
    });
  });
}

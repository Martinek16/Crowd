// issue-119: fe_fade — beat flash + slow fade. Written to break it: no short
// blink, no strobe above 2.5 rises/s at any tempo, dark in silence, off
// without a dimmable torch, bit-exact legacy when the flag is off.
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/flash_fade.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

MusicalFrame _f(int t,
        {bool pulse = true,
        bool beat = false,
        bool down = false,
        bool drop = false,
        bool silent = false,
        double bpm = 120,
        double energy = 0.7}) =>
    MusicalFrame(
        nowMs: t, isSilent: silent, isConfidentPulse: pulse, beatEdge: beat,
        downbeatEdge: down, dropEdge: drop, bpm: bpm, barPhase: 0,
        energy: energy, subBass: 0.3, spectralCentroid: 0.5,
        brightnessEnv: 0.8);

final _s =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);

FlashEffect _fx({bool fade = true, bool dimmable = true}) => FlashEffect()
  ..applyRemoteConfig({'fe_fade': fade ? 1 : 0, 'fe_tempo_stride': 1})
  ..setTorchDimmable(dimmable);

/// Frames every 16 ms for [ms] at [bpm]; beat edges on the grid, downbeat
/// every 4th. Returns the level trace and the attack times.
(List<double>, List<int>) _play(FlashEffect fx, double bpm, int ms,
    {int t0 = 1000}) {
  final levels = <double>[];
  final attacks = <int>[];
  final beatMs = 60000 / bpm;
  var nextBeat = t0.toDouble();
  var beatN = 0;
  var prev = 0.0;
  for (var t = t0; t < t0 + ms; t += 16) {
    final beat = t >= nextBeat;
    final down = beat && beatN % 4 == 0;
    if (beat) {
      nextBeat += beatMs;
      beatN++;
    }
    fx.onMusicalFrame(_f(t, beat: beat, down: down, bpm: bpm), _s);
    final l = fx.torchLevel;
    if (l > prev + 0.2) attacks.add(t);
    prev = l;
    levels.add(l);
  }
  return (levels, attacks);
}

void main() {
  group('FlashFade (pure)', () {
    test('level: peak at attack, monotonic fall, 0 at the end of the fade', () {
      final f = FlashFade()..applyRemoteConfig({'fe_fade': 1});
      f.attack(1000, bpm: 120, energy: 1);
      expect(f.level(1000), closeTo(1.0, 1e-9));
      var prev = 2.0;
      for (var t = 1000; t <= 2000; t += 10) {
        final l = f.level(t);
        expect(l, lessThanOrEqualTo(prev));
        prev = l;
      }
      // 120 BPM, loud: 1.5 beats × 0.8 / 1.05 ≈ 571 ms.
      final end = 1000 + f.fadeMsFor(120, 1, energy: 1);
      expect(f.fadeMsFor(120, 1, energy: 1), closeTo(571, 2));
      expect(f.level(end - 150), greaterThan(0));
      expect(f.level(end), 0);
    });

    test('fade length follows tempo and stays inside its clamp', () {
      final f = FlashFade();
      expect(f.fadeMsFor(120, 1), 750);
      expect(f.fadeMsFor(60, 1), 1500);
      expect(f.fadeMsFor(40, 1), 1600); // max
      expect(f.fadeMsFor(200, 2), 900); // 2-beat stride above 150
      expect(f.fadeMsFor(400, 1), 450); // min
      expect(f.fadeMsFor(0, 1), 900); // unknown tempo
    });

    test('energy: quiet fades longer and dimmer, loud shorter and brighter',
        () {
      final f = FlashFade();
      expect(f.fadeMsFor(120, 1, energy: 0), greaterThan(f.fadeMsFor(120, 1)));
      expect(f.fadeMsFor(120, 1, energy: 1), lessThan(f.fadeMsFor(120, 1)));
      expect(f.fadeMsFor(120, 1, energy: 0.5), 750);
      final q = FlashFade()..attack(0, bpm: 120, energy: 0);
      final l = FlashFade()..attack(0, bpm: 120, energy: 1);
      expect(q.level(0), lessThan(l.level(0)));
    });

    test('sensitivity fe_fade_energy_gain: 0 = one flash; clamped', () {
      final flat = FlashFade()..applyRemoteConfig({'fe_fade_energy_gain': 0});
      expect(flat.fadeMsFor(120, 1, energy: 0),
          flat.fadeMsFor(120, 1, energy: 1));
      final a = FlashFade()..applyRemoteConfig({'fe_fade_energy_gain': 0});
      a.attack(0, bpm: 120, energy: 0);
      final b = FlashFade()..applyRemoteConfig({'fe_fade_energy_gain': 0});
      b.attack(0, bpm: 120, energy: 1);
      expect(a.level(0), closeTo(b.level(0), 1e-9));
      final wide = FlashFade()..applyRemoteConfig({'fe_fade_energy_gain': 99});
      expect(wide.lookEnergy(0.75), 1.0);
      expect(wide.lookEnergy(0.4), closeTo(0.3, 1e-9));
    });

    test('clock stepping back holds the level, never jumps dark', () {
      final f = FlashFade()..attack(5000, bpm: 120, energy: 0.5);
      expect(f.level(4990), greaterThan(0.5));
    });

    test('config is clamped', () {
      final f = FlashFade()
        ..applyRemoteConfig({
          'fe_fade': 1,
          'fe_fade_beats': 99,
          'fe_fade_gap_ms': 10,
          'fe_fade_min_ms': -5,
          'fe_fade_max_ms': 1e9,
        });
      expect(f.enabled, isTrue);
      expect(f.fadeBeats, 3.0);
      expect(f.minGapMs, 334);
      expect(f.fadeMsFor(120, 1), 1500);
      f.applyRemoteConfig({'fe_fade': double.nan});
      expect(f.enabled, isTrue, reason: 'NaN keeps the previous value');
    });

    test('quantise: ≤ 8 steps, clean 0 at the tail', () {
      expect(quantiseTorchLevel(0.04, 100), 0);
      expect(quantiseTorchLevel(1.0, 100), 1.0);
      expect(quantiseTorchLevel(0.5, 100), 0.5);
      expect(quantiseTorchLevel(0.5, 3), closeTo(2 / 3, 1e-9));
      expect(quantiseTorchLevel(double.nan, 8), 0);
    });
  });

  group('FlashEffect with fe_fade', () {
    test('every beat up to 150 BPM, a fade that does not blink short', () {
      final fx = _fx();
      final (levels, attacks) = _play(fx, 120, 8000);
      // 16 beats in 8 s; the first may be lost to stride counting, never more.
      expect(attacks.length, inInclusiveRange(15, 16));
      // The torch is still glowing when the next beat lands: no dark gap
      // inside a beat run longer than a quarter beat.
      var darkRun = 0;
      var maxDark = 0;
      for (final l in levels.skip(10)) {
        darkRun = l == 0 ? darkRun + 16 : 0;
        if (darkRun > maxDark) maxDark = darkRun;
      }
      expect(maxDark, lessThanOrEqualTo(125));
    });

    test('never more than 2.5 rises per second, at any tempo', () {
      for (final bpm in [60.0, 100.0, 140.0, 151.0, 175.0, 200.0, 240.0]) {
        final (_, attacks) = _play(_fx(), bpm, 10000);
        for (var i = 1; i < attacks.length; i++) {
          expect(attacks[i] - attacks[i - 1], greaterThanOrEqualTo(400 - 16),
              reason: '$bpm BPM');
        }
        expect(attacks.length, lessThanOrEqualTo(26), reason: '$bpm BPM');
      }
    });

    test('above 150 BPM: every 2nd beat, on the downbeat', () {
      final (_, attacks) = _play(_fx(), 176, 6000);
      // 176 BPM → 17.6 beats in 6 s → ~9 flashes.
      expect(attacks.length, inInclusiveRange(8, 9));
      expect(attacks.first, 1000, reason: 'first downbeat flashes');
    });

    test('silence: no new flash; the last fade ends, then stays dark', () {
      final fx = _fx();
      _play(fx, 120, 4000);
      var prev = fx.torchLevel;
      for (var t = 5000; t < 8000; t += 16) {
        fx.onMusicalFrame(_f(t, silent: true), _s);
        expect(fx.torchLevel, lessThanOrEqualTo(prev), reason: 't=$t');
        prev = fx.torchLevel;
        if (t > 5000 + 750) expect(fx.torchLevel, 0, reason: 't=$t');
      }
    });

    test('NO PULSE with fe_no_pulse_off: dark; without: slow soft glow', () {
      final off = _fx()..applyRemoteConfig({'fe_no_pulse_off': 1});
      _play(off, 120, 3000);
      for (var t = 4000; t < 9000; t += 16) {
        off.onMusicalFrame(_f(t, pulse: false), _s);
      }
      expect(off.torchLevel, 0);

      final glow = _fx();
      _play(glow, 120, 3000);
      var maxL = 0.0;
      var rises = 0;
      var prev = glow.torchLevel;
      for (var t = 4000; t < 10000; t += 16) {
        glow.onMusicalFrame(_f(t, pulse: false), _s);
        final l = glow.torchLevel;
        if (t > 5000 && l > maxL) maxL = l;
        if (l > prev + 0.2) rises++;
        prev = l;
      }
      expect(maxL, lessThanOrEqualTo(0.45 + 1e-9), reason: 'soft');
      expect(rises, inInclusiveRange(2, 5), reason: '≥ 1.5 s apart');
    });

    test('no dimmable torch: fade off, legacy on/off levels only', () {
      final fx = _fx(dimmable: false);
      expect(fx.fadeActive, isFalse);
      final (levels, _) = _play(fx, 120, 4000);
      expect(levels.every((l) => l == 0 || l == 1), isTrue);
    });

    test('flag off: identical active trace to a FlashEffect without the key',
        () {
      final a = _fx(fade: false);
      final b = FlashEffect()..applyRemoteConfig({'fe_tempo_stride': 1});
      final ta = <bool>[];
      final tb = <bool>[];
      for (var t = 1000; t < 9000; t += 16) {
        final beat = (t - 1000) % 496 == 0;
        final f = _f(t, beat: beat, down: beat && (t - 1000) % 1984 == 0);
        a.onMusicalFrame(f, _s);
        b.onMusicalFrame(f, _s);
        ta.add(a.active);
        tb.add(b.active);
      }
      expect(ta, tb);
    });

    test('group follower: host rising edge starts a local fade, falling none',
        () {
      final fx = _fx();
      expect(fx.applyExternalTorchState(true, 1000), isTrue);
      expect(fx.torchLevel, greaterThan(0.5));
      expect(fx.applyExternalTorchState(false, 1300), isFalse);
      expect(fx.applyExternalTorchState(true, 1350), isFalse,
          reason: 'gap 400 ms');
      expect(fx.applyExternalTorchState(false, 1400), isFalse);
      expect(fx.applyExternalTorchState(true, 1500), isTrue);
    });

    test('group host: the sync bit has an edge on every attack (QA major)',
        () {
      final fx = _fx();
      var rises = 0;
      var prev = false;
      final beatMs = 500;
      for (var t = 1000; t < 9000; t += 16) {
        final beat = (t - 1000) % beatMs < 16;
        fx.onMusicalFrame(
            _f(t, beat: beat, down: beat && (t - 1000) % 2000 < 16), _s);
        final bit = fx.syncTorchBit;
        if (bit && !prev) rises++;
        prev = bit;
      }
      expect(rises, inInclusiveRange(15, 16));
    });

    test('135–150 BPM: every 2nd beat, evenly (no jitter drops)', () {
      for (final bpm in [135.0, 142.0, 150.0]) {
        final (_, attacks) = _play(_fx(), bpm, 8000);
        final gaps = [
          for (var i = 1; i < attacks.length; i++) attacks[i] - attacks[i - 1]
        ];
        final beatMs = 60000 / bpm;
        for (final g in gaps) {
          expect(g, closeTo(2 * beatMs, 20), reason: '$bpm BPM');
        }
      }
    });

    test('flag off: syncTorchBit is the torch state', () {
      final fx = _fx(fade: false);
      _play(fx, 120, 3000);
      expect(fx.syncTorchBit, fx.active);
    });

    test('reset clears the fade', () {
      final fx = _fx();
      _play(fx, 120, 2000);
      fx.reset();
      expect(fx.torchLevel, 0);
    });
  });
}

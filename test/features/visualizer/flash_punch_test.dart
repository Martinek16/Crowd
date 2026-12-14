// issue-128: fe_punch — data-driven dual-band accent selection, tempo-scaled
// hold/fade/ON-OFF punch schedule, 360 ms hard floor, 2-bar half-time
// step-down, NO PULSE grace without blind keep-alive, whole-bar group
// inversion, and 4-bit syncTick byte 75 accent mask. Written to break it.
import 'package:crowd/audio/grid_descriptor.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/flash_punch.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

MusicalFrame _f(
  int t, {
  bool pulse = true,
  bool beat = false,
  bool down = false,
  bool drop = false,
  bool silent = false,
  double bpm = 120,
  double energy = 0.7,
  double lowBand = 0.0,
  double highBand = 0.0,
}) =>
    MusicalFrame(
      nowMs: t,
      isSilent: silent,
      isConfidentPulse: pulse,
      beatEdge: beat,
      downbeatEdge: down,
      dropEdge: drop,
      bpm: bpm,
      barPhase: 0,
      energy: energy,
      subBass: lowBand,
      lowBand: lowBand,
      highBand: highBand,
      spectralCentroid: 0.5,
      brightnessEnv: 0.8,
    );

final _s =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);

FlashEffect _fx({
  bool punch = true,
  int steps = 100,
  Map<String, dynamic> extra = const {},
}) =>
    FlashEffect()
      ..applyRemoteConfig({
        'fe_punch': punch ? 1 : 0,
        'fe_tempo_stride': 1,
        'fe_no_pulse_off': 1,
        'fe_no_pulse_grace_ms': 8000,
        ...extra,
      })
      ..setTorchLevelSteps(steps);

/// Run [bars] bars of a 4-beat musical pattern through [FlashEffect] and
/// return `(selectedPositionsAfterWarmup, finalMask, minGapMs)`.
({Set<int> hitPositions, int mask, int minGapMs}) _runPattern({
  required double bpm,
  required List<double> low,
  required List<double> high,
  int bars = 10,
  int deviceSteps = 100,
}) {
  final fx = _fx(steps: deviceSteps);
  final beatMs = (60000.0 / bpm).round();
  final attackTimes = <int>[];
  final hitPositions = <int>{};
  var prevLevel = 0.0;

  for (var bar = 0; bar < bars; bar++) {
    for (var pos = 0; pos < 4; pos++) {
      final t = 1000 + (bar * 4 + pos) * beatMs;
      fx.onMusicalFrame(
        _f(
          t,
          beat: true,
          down: pos == 0,
          bpm: bpm,
          lowBand: low[pos],
          highBand: high[pos],
        ),
        _s,
      );
      final pending = fx.takePendingTorchLevel();
      if (pending != null) {
        if (pending > prevLevel) {
          attackTimes.add(t);
          if (bar >= 4) hitPositions.add(pos);
        }
        prevLevel = pending;
      }
      // Mid-beat frame to advance decay schedule cleanly.
      final midT = t + (beatMs ~/ 2);
      fx.onMusicalFrame(_f(midT, beat: false, bpm: bpm), _s);
      final midLvl = fx.tickPunchSchedule(midT);
      if (midLvl != null) prevLevel = midLvl;
    }
  }

  var minGap = 1 << 30;
  for (var i = 1; i < attackTimes.length; i++) {
    final g = attackTimes[i] - attackTimes[i - 1];
    if (g < minGap) minGap = g;
  }
  return (hitPositions: hitPositions, mask: fx.syncAccentMask, minGapMs: minGap);
}

void main() {
  group('FlashPunch (pure)', () {
    test('tempo-scaled hold, fade, and non-dimmable ON formulas', () {
      final p = FlashPunch()..applyRemoteConfig({'fe_punch': 1});

      // Fast gap 500 ms (120 BPM stride 1):
      // hold = clamp(50, 60, 150) = 60 ms; accent = clamp(90, 60, 180) = 90 ms
      // fade = clamp(225, 250, 900) = 250 ms
      // on/off = clamp(60 + 75 = 135, 150, 300) = 150 ms
      expect(p.holdMsFor(500), 60);
      expect(p.holdMsFor(500, accentOrDrop: true), 90);
      expect(p.fadeMsFor(500), 250);
      expect(p.onOffMsFor(60, 250), 150);

      // Medium gap 1000 ms (120 BPM stride 2):
      // hold = 100 ms; accent = 150 ms; fade = 450 ms; on/off = 235 ms
      expect(p.holdMsFor(1000), 100);
      expect(p.holdMsFor(1000, accentOrDrop: true), 150);
      expect(p.fadeMsFor(1000), 450);
      expect(p.onOffMsFor(100, 450), 235);

      // Slow gap 2900 ms (WWRY 82 BPM, 4 beats):
      // hold = 150 ms; accent = 180 ms; fade = 900 ms; on/off = 300 ms (max)
      expect(p.holdMsFor(2900), 150);
      expect(p.holdMsFor(2900, accentOrDrop: true), 180);
      expect(p.fadeMsFor(2900), 900);
      expect(p.onOffMsFor(180, 900), 300);

      // Dimmable schedule has ≤ 6 steps and ends at nowMs + hold + fadeMs.
      p.attack(1000, deviceSteps: 100, bpm: 120, beatsToNext: 2, energy: 1.0);
      expect(p.schedule.length, inInclusiveRange(3, FlashPunch.kMaxSteps + 1));
      expect(p.schedule.first, const TorchStep(1000, 1.0));
      expect(p.schedule.last, const TorchStep(1000 + 100 + 450, 0.0));

      // Non-dimmable schedule: exact 2 steps (nowMs -> 1.0, nowMs + onMs -> 0.0).
      final pOnOff = FlashPunch()..applyRemoteConfig({'fe_punch': 1});
      pOnOff.attack(2000, deviceSteps: 1, bpm: 120, beatsToNext: 2);
      expect(pOnOff.schedule, const [
        TorchStep(2000, 1.0),
        TorchStep(2235, 0.0),
      ]);
    });

    test('advance() fires ONLY on step boundaries (no per-frame setLevel flood)',
        () {
      final p = FlashPunch()..applyRemoteConfig({'fe_punch': 1});
      p.attack(1000, deviceSteps: 100, bpm: 120, beatsToNext: 2, energy: 1.0);
      var nativeCalls = 1; // initial attack
      for (var t = 1000; t <= 2000; t += 16) {
        if (p.advance(t) != null) nativeCalls++;
      }
      expect(nativeCalls, equals(p.schedule.length));
      expect(nativeCalls, lessThanOrEqualTo(6));
    });

    test('config clamps enforce 360 ms hard floor and ignore NaN', () {
      final p = FlashPunch()
        ..applyRemoteConfig({
          'fe_punch': 1,
          'fe_accent_thresh': 9.0,
          'fe_hold_frac': 0.9,
          'fe_hold_min_ms': 5,
          'fe_hold_max_ms': 999,
          'fe_fade_frac': 9.0,
          'fe_punch_fade_min_ms': 10,
          'fe_punch_fade_max_ms': 99999,
          'fe_punch_gap_ms': 100,
          'fe_punch_no_pulse_grace_ms': -50,
          'fe_torch_lead_ms': 500,
        });
      expect(p.enabled, isTrue);
      expect(p.accent.threshold, 2.50);
      expect(p.holdFrac, 0.25);
      expect(p.holdMinMs, 30);
      expect(p.holdMaxMs, 250);
      expect(p.fadeFrac, 0.85);
      expect(p.fadeMinMs, 100);
      expect(p.fadeMaxMs, 2000);
      expect(p.minGapMs, 360);
      expect(p.noPulseGraceMs, 0);
      expect(p.torchLeadMs, 150);

      p.applyRemoteConfig({'fe_punch': double.nan, 'fe_fade_frac': double.nan});
      expect(p.enabled, isTrue);
      expect(p.fadeFrac, 0.85);
    });

    test('DROP fallback: 2-bar burst steps down to half-time for 1 bar, recovers',
        () {
      final p = FlashPunch()..applyRemoteConfig({'fe_punch': 1});
      final hits = <bool>[];
      // 16 beats at 120 BPM (4 bars) with no accent standout (mask == 0).
      for (var b = 0; b < 16; b++) {
        hits.add(p
            .evaluateBeat(
              bpm: 120,
              downbeat: b % 4 == 0,
              section: FlashSection.drop,
            )
            .hit);
      }
      // Bars 1–2 (beats 0..7): every beat hits (8 consecutive).
      expect(hits.sublist(0, 8), everyElement(isTrue));
      // Bar 3 (beats 8..11): half-time (every 2nd beat: true, false, true, false).
      expect(hits.sublist(8, 12), [true, false, true, false]);
      // Bar 4 (beats 12..15): recovered back to every beat.
      expect(hits.sublist(12, 16), everyElement(isTrue));
    });

    test('AccentSelector commits changes ONLY on bar boundary with hysteresis',
        () {
      final s = FlashAccentSelector();
      // Warmup 3 bars of WWRY -> pos 2 selected (mask 0b0100).
      for (var bar = 0; bar < 3; bar++) {
        for (var p = 0; p < 4; p++) {
          s.onBeat(
            pos: p,
            lowEnergy: p < 2 ? 0.9 : 0.1,
            highEnergy: p == 2 ? 0.95 : 0.1,
          );
        }
      }
      expect(s.mask, 0x04);
      // Mid-bar beats (pos 1, 2, 3) with completely flat signal must NOT flip mask.
      for (var p = 1; p < 4; p++) {
        expect(s.onBeat(pos: p, lowEnergy: 0.5, highEnergy: 0.5), 0x04,
            reason: 'no mid-bar flip at pos $p');
      }
    });

    test('clock stepping backward holds current level, never jumps dark', () {
      final p = FlashPunch()..applyRemoteConfig({'fe_punch': 1});
      p.attack(5000, deviceSteps: 100, energy: 1.0);
      expect(p.advance(4900), isNull);
      expect(p.currentLevel, 1.0);
    });
  });

  group('Musical pattern tests (WWRY, Rock, House, Ballad, 170 BPM DnB)', () {
    test('We Will Rock You (82 BPM, bum-bum-CLAP): selects ONLY clap (pos 2)',
        () {
      final res = _runPattern(
        bpm: 82,
        low: [0.90, 0.90, 0.10, 0.05],
        high: [0.10, 0.10, 0.95, 0.05],
      );
      expect(res.mask, 0x04, reason: 'bit 2 = CLAP');
      expect(res.hitPositions, {2});
      expect(res.minGapMs, greaterThanOrEqualTo(360));
    });

    test('Rock 4/4 (120 BPM, kick 1&3, snare 2&4): selects snare (pos 1 & 3)',
        () {
      final res = _runPattern(
        bpm: 120,
        low: [0.85, 0.25, 0.85, 0.25],
        high: [0.10, 0.92, 0.10, 0.92],
      );
      expect(res.mask, 0x0A, reason: 'bits 1 & 3 = snare on 2 & 4');
      expect(res.hitPositions, {1, 3});
      expect(res.minGapMs, greaterThanOrEqualTo(360));
    });

    test('House four-on-the-floor (128 BPM): no standout -> section stride',
        () {
      final res = _runPattern(
        bpm: 128,
        low: [0.90, 0.90, 0.90, 0.90],
        high: [0.30, 0.30, 0.30, 0.30],
      );
      expect(res.mask, 0, reason: 'flat profile -> fallback to section stride');
      // Default normal section = stride 2 -> pos 0 & 2.
      expect(res.hitPositions, {0, 2});
      expect(res.minGapMs, greaterThanOrEqualTo(360));
    });

    test('Slow ballad (68 BPM, strong downbeat): selects downbeat (pos 0)', () {
      final res = _runPattern(
        bpm: 68,
        low: [0.85, 0.20, 0.25, 0.20],
        high: [0.30, 0.25, 0.25, 0.25],
      );
      expect(res.mask, 0x01, reason: 'bit 0 = downbeat');
      expect(res.hitPositions, {0});
      expect(res.minGapMs, greaterThanOrEqualTo(360));
    });

    test('170 BPM DnB (breakbeat snare 2&4): selects 1&3, ≥ 360 ms enforced',
        () {
      final res = _runPattern(
        bpm: 170,
        low: [0.85, 0.20, 0.45, 0.20],
        high: [0.15, 0.95, 0.15, 0.95],
      );
      expect(res.mask, 0x0A, reason: 'bits 1 & 3 = DnB snare');
      expect(res.hitPositions, {1, 3});
      expect(res.minGapMs, greaterThanOrEqualTo(360));
    });
  });

  group('FlashEffect + Group Mode + syncTick byte 75', () {
    test('syncTick byte 75 encodes/decodes 4-bit accent mask without collision',
        () {
      for (var mask = 0; mask < 16; mask++) {
        final b = encodeSyncTickByte75(
          showingA: true,
          torchOn: true,
          torchStateValid: true,
          flashAccentMask: mask,
        );
        final d = decodeSyncTickByte75(b);
        expect(d.showingA, isTrue);
        expect(d.torchOn, isTrue);
        expect(d.torchStateValid, isTrue);
        expect(d.flashAccentMask, mask);
      }
      // Non-Flash host: accent mask must decode as 0.
      final legacy = encodeSyncTickByte75(
        showingA: false,
        torchOn: false,
        torchStateValid: false,
        flashAccentMask: 0x0F,
      );
      expect(decodeSyncTickByte75(legacy).flashAccentMask, 0);
    });

    test('never violates 360 ms hard floor at any tempo (60–240 BPM)', () {
      for (final bpm in [60.0, 100.0, 128.0, 150.0, 175.0, 220.0]) {
        final fx = _fx(steps: 100);
        final beatMs = 60000 / bpm;
        var nextBeat = 1000.0;
        var beatN = 0;
        final attacks = <int>[];
        var prevLevel = 0.0;
        for (var t = 1000; t < 11000; t += 16) {
          final beat = t >= nextBeat;
          final down = beat && beatN % 4 == 0;
          if (beat) {
            nextBeat += beatMs;
            beatN++;
          }
          fx.onMusicalFrame(
            _f(t, beat: beat, down: down, drop: true, bpm: bpm),
            _s,
          );
          final pending = fx.takePendingTorchLevel();
          if (pending != null) {
            if (pending > prevLevel) {
              attacks.add(t);
            }
            prevLevel = pending;
          }
        }
        expect(attacks.length, greaterThan(4), reason: '$bpm BPM');
        for (var i = 1; i < attacks.length; i++) {
          expect(attacks[i] - attacks[i - 1], greaterThanOrEqualTo(360 - 16),
              reason: '$bpm BPM');
        }
      }
    });

    test('NO PULSE: 1.5 s grace without blind keep-alive, then clean OFF', () {
      final fx = _fx(steps: 100);
      fx.onMusicalFrame(_f(1000, beat: true, down: true), _s);
      var prevLevel = fx.takePendingTorchLevel() ?? 0.0;
      expect(prevLevel, greaterThan(0.5));

      var newRises = 0;
      for (var t = 1016; t < 6000; t += 16) {
        fx.onMusicalFrame(_f(t, pulse: false), _s);
        final lvl = fx.tickPunchSchedule(t);
        if (lvl != null) {
          if (lvl > prevLevel) newRises++;
          prevLevel = lvl;
        }
      }
      expect(newRises, 0, reason: 'no blind keep-alive toggling in punch mode');
      expect(fx.torchLevel, 0.0);
      expect(fx.active, isFalse);
    });

    test('whole-bar group inversion: even bars host/normal, odd bars inverted',
        () {
      final host = _fx(steps: 100)
        ..groupHalfSplit = true
        ..groupHalfInverted = false;
      final normalClient = _fx(steps: 100);
      final invClient = _fx(steps: 100);

      final hostBars = <int>{};
      final normalBars = <int>{};
      final invBars = <int>{};

      for (var b = 0; b < 16; b++) {
        final t = 1000 + b * 500;
        final bar = b ~/ 4;
        final down = b % 4 == 0;
        host.onMusicalFrame(_f(t, beat: true, down: down, bpm: 120), _s);
        final hLvl = host.takePendingTorchLevel();
        if (hLvl != null && hLvl > 0) hostBars.add(bar);

        final bit = host.syncTorchBit;
        final mask = host.syncAccentMask;
        if (normalClient.applyExternalTorchState(
          bit,
          t,
          split: true,
          inverted: false,
          downbeat: down,
          bpm: 120,
          accentMask: mask,
        )) {
          normalBars.add(bar);
        }
        if (invClient.applyExternalTorchState(
          bit,
          t,
          split: true,
          inverted: true,
          downbeat: down,
          bpm: 120,
          accentMask: mask,
        )) {
          invBars.add(bar);
        }

        host.onMusicalFrame(_f(t + 360, beat: false, bpm: 120), _s);
        expect(host.syncTorchBit, isFalse);
        normalClient.applyExternalTorchState(false, t + 360,
            split: true, inverted: false);
        invClient.applyExternalTorchState(false, t + 360,
            split: true, inverted: true);
      }

      expect(hostBars, {0, 2});
      expect(normalBars, {0, 2});
      expect(invBars, {1, 3});
      expect(normalBars.intersection(invBars), isEmpty);
    });

    test('flag off: bit-exact identical trace to FlashEffect without fe_punch',
        () {
      final a = _fx(punch: false);
      final b = FlashEffect()
        ..applyRemoteConfig({
          'fe_tempo_stride': 1,
          'fe_no_pulse_off': 1,
          'fe_no_pulse_grace_ms': 8000,
        });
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
  });
}

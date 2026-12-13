// issue-112: Pulse and Flash report each visible beat event through
// VisualizerEffect.onVisualEvent, exactly once per event, with the right path
// tag — and never when nothing changed on screen. Basic does not use the hook.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

MusicalFrame _f(int t,
        {bool pulse = true,
        bool beat = false,
        bool down = false,
        double bpm = 120,
        double lead = 0}) =>
    MusicalFrame(
        nowMs: t, isSilent: false, isConfidentPulse: pulse, beatEdge: beat,
        downbeatEdge: down, dropEdge: false, bpm: bpm, barPhase: 0, energy: 0.7,
        subBass: 0.3, spectralCentroid: 0.5, brightnessEnv: 0.8, leadMs: lead);

/// 60 fps frames at 120 BPM on a locked grid through onAnalyzedAudio (the
/// path that runs the anticipator). Returns the events and the beat count.
(List<(String, double)>, int) _drive(VisualizerEffect fx, VisualizerSettings st,
    {int beats = 40}) {
  final events = <(String, double)>[];
  fx.onVisualEvent = (p, l) => events.add((p, l));
  const beatMs = 500.0;
  const frameMs = 1000.0 / 60.0;
  var t = 0.0;
  var prevPhase = 0.0;
  var n = 0;
  while (t < beats * beatMs) {
    final phase = (t % beatMs) / beatMs;
    final onGrid = phase < prevPhase;
    if (onGrid) n++;
    prevPhase = phase;
    fx.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.6,
          onset: onGrid ? 0.9 : 0.0,
          bands: const [0.4, 0.3, 0.2, 0.1, 0.1, 0.1],
          rms: 0.08,
          peak: 0.3,
          timestamp: t.round(),
        ),
        normalizedEnv: 0.6,
        normalizedOnset: onGrid ? 0.9 : 0.0,
        normalizedRms: 0.5,
        bpm: 120,
        bpmConfidence: 0.85,
        beatPhase: phase,
        isBeat: onGrid,
        spectralCentroid: 0.5,
        energyLevel: 0.6,
        energyProfile: EnergyProfile.intense,
        gainFactor: 1.0,
        gatedOnset: onGrid ? 0.9 : 0.0,
        msToNextBeat: beatMs - (t % beatMs),
        beatClockState: BeatConfidence.locked,
        clarity: 0.9,
        gridTrust: 0.9,
      ),
      t.round(),
      st,
    );
    t += frameMs;
  }
  return (events, n);
}

void main() {
  final flashS =
      VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);
  final pulseS =
      VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.pulse);

  test('Flash: one fx event per on/off change, none on held beats', () {
    final fx = FlashEffect()..applyRemoteConfig({'fe_no_pulse_off': 0});
    final events = <(String, double)>[];
    fx.onVisualEvent = (p, l) => events.add((p, l));
    var changes = 0;
    var prev = fx.active;
    for (var i = 0; i < 40; i++) {
      fx.onMusicalFrame(_f(1000 + i * 500, beat: true, down: i % 4 == 0), flashS);
      if (fx.active != prev) changes++;
      prev = fx.active;
    }
    expect(changes, greaterThan(5));
    expect(events.length, changes);
    expect(events.every((e) => e.$1 == 'fx' && e.$2 == 0), isTrue);
  });

  test('Flash: keep-alive toggles in NO PULSE are tagged fxk', () {
    final fx = FlashEffect()..applyRemoteConfig({'fe_no_pulse_off': 0});
    final paths = <String>[];
    fx.onVisualEvent = (p, _) => paths.add(p);
    for (var t = 1000; t < 12000; t += 100) {
      fx.onMusicalFrame(_f(t, pulse: false), flashS);
    }
    expect(paths, isNotEmpty);
    expect(paths.every((p) => p == 'fxk'), isTrue);
  });

  test('Flash: no hook set is safe', () {
    final fx = FlashEffect();
    expect(
        () => fx.onMusicalFrame(_f(1000, beat: true, down: true), flashS),
        returnsNormally);
  });

  test('Pulse: every spawned ring reports one pu event', () {
    final px = PulseEffectV2();
    final paths = <String>[];
    px.onVisualEvent = (p, _) => paths.add(p);
    for (var i = 0; i < 40; i++) {
      px.onMusicalFrame(_f(1000 + i * 500, beat: true, down: i % 4 == 0), pulseS);
    }
    expect(paths, isNotEmpty);
    expect(paths.every((p) => p == 'pu'), isTrue);
  });

  test('Pulse: NO PULSE ambient rings are not beat events', () {
    final px = PulseEffectV2();
    final paths = <String>[];
    px.onVisualEvent = (p, _) => paths.add(p);
    for (var t = 1000; t < 20000; t += 100) {
      px.onMusicalFrame(_f(t, pulse: false), pulseS);
    }
    expect(paths, isEmpty);
  });

  group('anticipator lead reaches the hook (onAnalyzedAudio path)', () {
    test('Pulse, anticipator on: every ring carries the configured lead', () {
      final px = PulseEffectV2()
        ..applyRemoteConfig({'ant_enabled': 1, 'ant_lead_ms': 75});
      // Smooth Pulse skips beats while its ring cap is full, so the count is
      // not one per beat — but never more than one per beat.
      final (ev, beats) = _drive(px, pulseS);
      expect(ev, isNotEmpty);
      expect(ev.length, lessThanOrEqualTo(beats + 1));
      expect(ev.every((e) => e.$1 == 'pu' && e.$2 == 75), isTrue);
    });

    test('Pulse, anticipator off: reactive rings carry lead 0', () {
      final px = PulseEffectV2()..applyRemoteConfig({'ant_enabled': 0});
      final (ev, beats) = _drive(px, pulseS);
      expect(ev, isNotEmpty);
      expect(ev.length, lessThanOrEqualTo(beats + 1));
      expect(ev.every((e) => e.$2 == 0), isTrue);
    });

    test('Pulse sharp, anticipator on: lead carried, stride 1 at 120 BPM', () {
      final px = PulseEffectV2()
        ..applyRemoteConfig({'ant_enabled': 1, 'ant_lead_ms': 60, 'pe_sharp': 1});
      final (ev, beats) = _drive(px, pulseS);
      expect(ev.length, greaterThan(beats ~/ 2));
      expect(ev.every((e) => e.$1 == 'pu' && e.$2 == 60), isTrue);
    });

    test('Flash, anticipator on: every beat toggle carries the lead', () {
      final fx = FlashEffect()
        ..applyRemoteConfig(
            {'ant_enabled': 1, 'ant_lead_ms': 75, 'fe_no_pulse_off': 0});
      final (ev, _) = _drive(fx, flashS);
      final beatEv = ev.where((e) => e.$1 == 'fx').toList();
      expect(beatEv, isNotEmpty);
      expect(beatEv.every((e) => e.$2 == 75), isTrue);
    });

    test('Flash tempo stride, anticipator on: lead carried', () {
      final fx = FlashEffect()
        ..applyRemoteConfig({
          'ant_enabled': 1,
          'ant_lead_ms': 75,
          'fe_no_pulse_off': 0,
          'fe_tempo_stride': 1,
        });
      final (ev, _) = _drive(fx, flashS);
      final beatEv = ev.where((e) => e.$1 == 'fx').toList();
      expect(beatEv, isNotEmpty);
      expect(beatEv.every((e) => e.$2 == 75), isTrue);
    });
  });

  // issue-123: with shc_enabled the conductor's edge is already the
  // ShowClock's lead early; the effect must report that lead (0 would make the
  // hearing probe read a correct early event as ~lead late) and must not add
  // its own anticipation on top (the conductor path never runs it).
  group('MusicalFrame.leadMs is reported (ShowClock edges)', () {
    List<(String, double)> run(VisualizerEffect fx, VisualizerSettings st) {
      final ev = <(String, double)>[];
      fx.onVisualEvent = (p, l) => ev.add((p, l));
      for (var i = 0; i < 16; i++) {
        final t = 1000 + i * 500;
        if (fx is PulseEffectV2) {
          fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0, lead: 82), st);
        } else if (fx is FlashEffect) {
          fx.onMusicalFrame(_f(t, beat: true, down: i % 4 == 0, lead: 82), st);
        }
      }
      return ev;
    }

    final cases = <String, VisualizerEffect Function()>{
      'Pulse': () => PulseEffectV2()..applyRemoteConfig({'ant_enabled': 1}),
      'Pulse sharp': () => PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'ant_enabled': 1}),
      'Pulse sharp adapt': () => PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_adapt': 1}),
      'Flash': () => FlashEffect()
        ..applyRemoteConfig({'fe_no_pulse_off': 0, 'ant_enabled': 1}),
      'Flash stride': () => FlashEffect()
        ..applyRemoteConfig({'fe_no_pulse_off': 0, 'fe_tempo_stride': 1}),
      'Flash fade': () => FlashEffect()
        ..applyRemoteConfig({'fe_no_pulse_off': 0, 'fe_fade': 1})
        ..setTorchDimmable(true),
    };
    for (final c in cases.entries) {
      test('${c.key}: every beat event carries frame.leadMs exactly', () {
        final fx = c.value();
        final st = fx is FlashEffect ? flashS : pulseS;
        final ev = run(fx, st).where((e) => e.$1 == 'pu' || e.$1 == 'fx');
        expect(ev, isNotEmpty);
        expect(ev.every((e) => e.$2 == 82), isTrue, reason: ev.toString());
      });
    }
  });
}

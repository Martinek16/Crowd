// issue-112: Pulse and Flash report each visible beat event through
// VisualizerEffect.onVisualEvent, exactly once per event, with the right path
// tag — and never when nothing changed on screen. Basic does not use the hook.
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

MusicalFrame _f(int t,
        {bool pulse = true, bool beat = false, bool down = false, double bpm = 120}) =>
    MusicalFrame(
        nowMs: t, isSilent: false, isConfidentPulse: pulse, beatEdge: beat,
        downbeatEdge: down, dropEdge: false, bpm: bpm, barPhase: 0, energy: 0.7,
        subBass: 0.3, spectralCentroid: 0.5, brightnessEnv: 0.8);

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
}

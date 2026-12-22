// `hcx_enabled` (dark): beatless passages change colour only on a harmonic
// change (new note / chord) and are otherwise still; beat-ful music and a dead
// harmonic branch are left to the legacy gauntlet. Written to break it:
// the frozen-colour failure of calm_enabled is pinned by the rhythmic cases.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'dart:ui';

import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

final _settings =
    VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);

// Fleet row 46 keys that shape the legacy gauntlet, plus the hcx arm.
Map<String, dynamic> _cfg(bool hcx, {double still = 60000}) => {
      'se_sustained_grace': 3.0,
      'se_weak_grace_beats': 12.0,
      'se_wd_respect_hold': 1.0,
      'se_live_onset_real': 1.0,
      'se_onset_refresh_frac': 0.35,
      'se_watchdog_max_hold_ms': 4500.0,
      'hcx_enabled': hcx ? 1.0 : 0.0,
      'hcx_max_still_ms': still,
    };

/// Plays [seconds] at 60 Hz. [beatMs] > 0: a regular OSF hit every beatMs.
/// [chordsAtS]: seconds at which one harmonic-change edge fires. [entropy]:
/// chroma entropy fed (0 = harmonic branch dead / missing).
Map<String, List<int>> _play(
  SwapEffect eff, {
  required int seconds,
  double beatMs = 0,
  Set<int> chordsAtS = const {},
  double entropy = 0.5,
  double rms = 0.08,
  double jitterMs = 0,
  double pauseEveryMs = 0,
  int beatUntilS = 1 << 20,
}) {
  final swaps = <int>[];
  final paths = <int>[];
  var t = 0.0;
  eff.onSwapPath = (p) {
    swaps.add(t.round());
    if (p == 'hcx') paths.add(t.round());
  };
  const frameMs = 1000.0 / 60.0;
  final chordFrames = {for (final s in chordsAtS) (s * 60)};
  var frame = 0;
  var next = beatMs;
  var k = 0;
  while (t < seconds * 1000) {
    // Deterministic +-jitterMs around a regular beat.
    var hit = false;
    if (beatMs > 0 && t >= next && t < beatUntilS * 1000) {
      hit = true;
      k++;
      next = beatMs * (k + 1) + jitterMs * ((k * 7919) % 11 - 5) / 5;
    }
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.5,
          onset: hit ? 0.9 : 0.0,
          bands: const [0.3, 0.3, 0.2, 0.1, 0.1, 0.1],
          rms: pauseEveryMs > 0 && t % pauseEveryMs > pauseEveryMs - 300
              ? 0.001
              : rms,
          peak: 0.3,
          timestamp: t.round(),
          nativeOsf: hit ? 0.9 : 0.05,
          chromaEntropy: entropy,
        ),
        normalizedEnv: 0.5,
        normalizedOnset: hit ? 0.9 : 0.0,
        normalizedRms: 0.5,
        bpm: beatMs > 0 ? 60000 / beatMs : 100,
        bpmConfidence: 0.85,
        beatPhase: beatMs > 0 ? (t % beatMs) / beatMs : 0,
        isBeat: hit,
        spectralCentroid: 0.4,
        energyLevel: 0.5,
        energyProfile: EnergyProfile.moderate,
        gainFactor: 1.0,
        gatedOnset: hit ? 0.9 : 0.0,
        beatClockState: BeatConfidence.locked,
        clarity: 0.5,
        gridTrust: 0.5,
        isHarmonicChangeEdge: chordFrames.contains(frame),
      ),
      t.round(),
      _settings,
    );
    t += frameMs;
    frame++;
  }
  return {'all': swaps, 'hcx': paths};
}

int _after(List<int> t, int ms) => t.where((x) => x >= ms).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dark by default: no hcx swap without the flag', () {
    final r = _play(SwapEffect()..applyRemoteConfig(_cfg(false)),
        seconds: 40, chordsAtS: {10, 20, 30});
    expect(r['hcx'], isEmpty);
  });

  test('beatless held note: zero colour changes after start-up', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(true));
    final r = _play(eff, seconds: 40);
    expect(_after(r['all']!, 8000), 0, reason: '${r['all']}');
  });

  test('new chord in a beatless passage: one change on each, nothing between',
      () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(true));
    final r = _play(eff, seconds: 40, chordsAtS: {12, 22, 32});
    final late = r['all']!.where((x) => x >= 8000).toList();
    expect(r['hcx']!.length, 3, reason: '${r['hcx']}');
    expect(late, r['hcx'], reason: 'only hcx swaps after start-up: $late');
  });

  test('two chords closer than the min gap: the second is ignored', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(true));
    final r = _play(eff, seconds: 30, chordsAtS: {12, 13});
    expect(r['hcx']!.length, 1, reason: '${r['hcx']}');
  });

  test('speech-like (no chord edges): colour stands still', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(true));
    final r = _play(eff, seconds: 40, entropy: 0.95);
    expect(_after(r['all']!, 8000), 0, reason: '${r['all']}');
  });

  test('short pauses (speech, a dying note) do not hand off to the watchdog',
      () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(true));
    final r = _play(eff, seconds: 40, entropy: 0.95, pauseEveryMs: 3000);
    expect(_after(r['all']!, 8000), 0, reason: '${r['all']}');
  });

  test('a short breakdown after a beat stays on the legacy paths', () {
    final off = _play(SwapEffect()..applyRemoteConfig(_cfg(false)),
        seconds: 38, beatMs: 500, beatUntilS: 24, chordsAtS: {34});
    final on = _play(SwapEffect()..applyRemoteConfig(_cfg(true)),
        seconds: 38, beatMs: 500, beatUntilS: 24, chordsAtS: {34});
    expect(on['hcx'], isEmpty);
    expect(on['all'], off['all']);
  });

  test('a long beatless stretch after a beat is taken over', () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(true));
    final r = _play(eff,
        seconds: 70, beatMs: 500, beatUntilS: 20, chordsAtS: {55, 62});
    expect(r['hcx']!.length, 2, reason: '${r['hcx']}');
  });

  test('NEVER-FREEZE: regular drum beat keeps changing colour as without hcx',
      () {
    final off = _play(SwapEffect()..applyRemoteConfig(_cfg(false)),
        seconds: 40, beatMs: 500);
    final on = _play(SwapEffect()..applyRemoteConfig(_cfg(true)),
        seconds: 40, beatMs: 500);
    expect(_after(off['all']!, 8000), greaterThan(5));
    expect(_after(on['all']!, 8000), _after(off['all']!, 8000),
        reason: 'hcx must not touch music with a beat');
    expect(on['hcx'], isEmpty);
  });

  test('dead harmonic branch (entropy missing): legacy behaviour unchanged', () {
    final off = _play(SwapEffect()..applyRemoteConfig(_cfg(false)),
        seconds: 40, entropy: 0.0);
    final on = _play(SwapEffect()..applyRemoteConfig(_cfg(true)),
        seconds: 40, entropy: 0.0);
    expect(on['all'], off['all']);
  });

  test('safety valve: a misread beat cannot freeze the colour past still ms',
      () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(true, still: 8000));
    final r = _play(eff, seconds: 60);
    expect(_after(r['all']!, 8000), greaterThan(0),
        reason: 'the never-freeze net must get the frame back');
  });

  test('a loose (jittery) drum beat is not treated as beatless', () {
    final off = _play(SwapEffect()..applyRemoteConfig(_cfg(false)),
        seconds: 40, beatMs: 500, jitterMs: 25);
    final on = _play(SwapEffect()..applyRemoteConfig(_cfg(true)),
        seconds: 40, beatMs: 500, jitterMs: 25);
    expect(_after(on['all']!, 8000), _after(off['all']!, 8000));
  });

  test('clarity thresholds and still caps are clamped', () {
    final eff = SwapEffect()
      ..applyRemoteConfig({
        ..._cfg(true),
        'hcx_strong_clarity': 9.0,
        'hcx_weak_clarity': -1.0,
        'hcx_max_still_ms': 1.0,
        'hcx_weak_still_ms': 1e9,
      });
    final r = _play(eff, seconds: 30);
    // weak threshold clamped to 0.0: nothing counts as beatless.
    expect(r['hcx'], isEmpty);
    expect(eff.debugHcxActive, isFalse);
  });

  test('a chord change in a beatless passage blends softly, never a hard cut',
      () {
    final eff = SwapEffect()..applyRemoteConfig(_cfg(true));
    const a = Color(0xFF00FF00), b = Color(0xFF0000FF);
    _play(eff, seconds: 20, chordsAtS: {12});
    expect(eff.debugHcxActive, isTrue);
    final rec = PictureRecorder();
    final canvas = Canvas(rec);
    void frame() => eff.paint(canvas, const Size(10, 10), a, b, _settings, 100);
    // Settle on the current side, then force the next colour and watch it move.
    for (var i = 0; i < 40; i++) {
      frame();
    }
    final before = eff.debugFillColour;
    eff.debugForceSwap();
    frame();
    final early = eff.debugFillColour;
    for (var i = 0; i < 25; i++) {
      frame();
    }
    final after = eff.debugFillColour;
    expect(after, isNot(before));
    // One 100 ms frame into an 1.8 s glide is still close to the old colour.
    expect((early.g - before.g).abs() + (early.b - before.b).abs(),
        lessThan(0.2));
  });
}

// issue-131: Flash `fe_kick_anchor` — ON edge on the kick, not the clap.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/accent_selector.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/flash_stride.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

/// Feed [bars] bars of a 4-slot pattern into [sel]. [low]/[high] per slot.
void _feed(AccentSelector sel, int bars, List<double> low, List<double> high,
    {int startPos = 0}) {
  for (var i = 0; i < bars * 4; i++) {
    final p = (startPos + i) % 4;
    sel.onBeat(pos: p, lowEnergy: low[p], highEnergy: high[p]);
  }
}

MusicalFrame _frame(int t, int beatIdx,
        {double bpm = 128, int parity = -1, int pos = -1, bool beat = true}) =>
    MusicalFrame(
      nowMs: t,
      isSilent: false,
      isConfidentPulse: true,
      beatEdge: beat,
      downbeatEdge: beat && beatIdx % 4 == 0,
      dropEdge: false,
      bpm: bpm,
      barPhase: 0,
      energy: 0.7,
      subBass: 0.3,
      spectralCentroid: 0.5,
      brightnessEnv: 0.8,
      beatIdx: beatIdx,
      hasSharedAccent: true,
      kickParity: parity,
      kickPos: pos,
    );

final _s =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);

/// Beat indices at which the torch turned ON.
List<int> _onEdges(FlashEffect fx, int beats,
    {double bpm = 128, int parity = -1, int pos = -1, int offset = 0}) {
  final beatMs = 60000 / bpm;
  final out = <int>[];
  var was = fx.torchOn;
  for (var i = 0; i < beats; i++) {
    final t = 10000 + (i * beatMs).round();
    fx.onMusicalFrame(
        _frame(t, i + offset, bpm: bpm, parity: parity, pos: pos), _s);
    // a few non-beat frames between beats
    for (var k = 1; k < 4; k++) {
      fx.onMusicalFrame(
          _frame(t + (beatMs * k / 4).round(), i + offset,
              bpm: bpm, parity: parity, pos: pos, beat: false),
          _s);
    }
    if (fx.torchOn && !was) out.add(i + offset);
    was = fx.torchOn;
  }
  return out;
}

void main() {
  group('AccentSelector kick anchor', () {
    test('EDM four-on-the-floor + clap on 2 & 4 -> kick parity 0', () {
      final sel = AccentSelector();
      // Kick equal on every beat; clap (high band) on positions 1 and 3.
      // Clap also leaks a bit of low end.
      _feed(sel, 6, [0.80, 0.85, 0.80, 0.85], [0.20, 0.70, 0.20, 0.70]);
      expect(sel.mask, isNot(0)); // clap stands out in the high band
      expect(sel.kickParity, 0);
    });

    test('clap read on 1 & 3 (grid shifted by one) -> kick parity 1', () {
      final sel = AccentSelector();
      _feed(sel, 6, [0.85, 0.80, 0.85, 0.80], [0.70, 0.20, 0.70, 0.20]);
      expect(sel.kickParity, 1);
    });

    test('rock: kick 1 & 3, snare 2 & 4 -> parity 0', () {
      final sel = AccentSelector();
      _feed(sel, 6, [0.9, 0.3, 0.9, 0.3], [0.2, 0.8, 0.2, 0.8]);
      expect(sel.kickParity, 0);
    });

    test('ballad: one strong kick on beat 2 of the counted bar -> kickPos 1',
        () {
      final sel = AccentSelector();
      _feed(sel, 6, [0.3, 0.9, 0.3, 0.3], [0.3, 0.3, 0.3, 0.3]);
      expect(sel.kickPos, 1);
      expect(sel.kickParity, 1);
    });

    test('flat material (no kick/clap contrast) stays unknown', () {
      final sel = AccentSelector();
      _feed(sel, 8, [0.5, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]);
      expect(sel.kickParity, -1);
      expect(sel.kickPos, -1);
    });

    test('needs two bars to switch; one odd bar does not flip it', () {
      final sel = AccentSelector();
      _feed(sel, 6, [0.8, 0.85, 0.8, 0.85], [0.2, 0.7, 0.2, 0.7]);
      expect(sel.kickParity, 0);
      // One bar of reversed material: EMA moves a little, no flip.
      _feed(sel, 1, [0.85, 0.8, 0.85, 0.8], [0.7, 0.2, 0.7, 0.2]);
      expect(sel.kickParity, 0);
    });

    test('a lasting reversal does switch (with hysteresis), reset clears', () {
      final sel = AccentSelector();
      _feed(sel, 6, [0.8, 0.85, 0.8, 0.85], [0.2, 0.7, 0.2, 0.7]);
      _feed(sel, 12, [0.85, 0.8, 0.85, 0.8], [0.7, 0.2, 0.7, 0.2]);
      expect(sel.kickParity, 1);
      sel.reset();
      expect(sel.kickParity, -1);
      expect(sel.kickPos, -1);
    });

    test('garbage energies (NaN / negative) never produce an anchor', () {
      final sel = AccentSelector();
      for (var i = 0; i < 40; i++) {
        sel.onBeat(pos: i % 4, lowEnergy: double.nan, highEnergy: -1);
      }
      expect(sel.kickParity, -1);
      expect(sel.kickPos, -1);
    });

    test('fe_kick_margin is clamped', () {
      final sel = AccentSelector()..applyRemoteConfig({'fe_kick_margin': 99});
      // Margin clamped to 0.60: a strong rock pattern still qualifies.
      _feed(sel, 8, [1.0, 0.1, 1.0, 0.1], [0.1, 1.0, 0.1, 1.0]);
      expect(sel.kickParity, 0);
    });
  });

  group('FlashStride kick anchor', () {
    test('off by default: anchor ignored', () {
      final st = FlashStride()..applyRemoteConfig({'fe_tempo_stride': 1});
      expect(st.kickAnchor, isFalse);
      st.onBeat(bpm: 128, downbeat: true, drop: false, beatIdx: 0, kickParity: 1);
      expect(st.lastAnchor, -1);
    });

    test('state is a pure function of beatIdx - anchor', () {
      final st = FlashStride()
        ..applyRemoteConfig({'fe_tempo_stride': 1, 'fe_kick_anchor': 1});
      final states = [
        for (var i = 0; i < 8; i++)
          st.onBeat(
              bpm: 128,
              downbeat: i % 4 == 0,
              drop: false,
              beatIdx: i,
              kickParity: 1)
      ];
      // stride 2 at 128 BPM, anchor 1: ON on 1-2, 5-6.
      expect(states, [false, true, true, false, false, true, true, false]);
    });

    test('unknown anchor falls back to the legacy downbeat count', () {
      final a = FlashStride()
        ..applyRemoteConfig({'fe_tempo_stride': 1, 'fe_kick_anchor': 1});
      final b = FlashStride()..applyRemoteConfig({'fe_tempo_stride': 1});
      for (var i = 0; i < 12; i++) {
        final sa = a.onBeat(
            bpm: 128, downbeat: i % 4 == 0, drop: false, beatIdx: i);
        final sb = b.onBeat(bpm: 128, downbeat: i % 4 == 0, drop: false);
        expect(sa, sb, reason: 'beat $i');
      }
    });

    test('bar lock keeps its own path (anchor not used)', () {
      final st = FlashStride()
        ..applyRemoteConfig({
          'fe_tempo_stride': 1,
          'fe_kick_anchor': 1,
          'fe_stride_bar_lock': 1,
        });
      st.onBeat(bpm: 128, downbeat: true, drop: false, beatIdx: 0, kickParity: 1);
      expect(st.lastAnchor, -1);
    });
  });

  group('FlashEffect with fe_kick_anchor', () {
    FlashEffect fx({bool anchor = true}) => FlashEffect()
      ..applyRemoteConfig({
        'fe_tempo_stride': 1,
        'fe_no_pulse_off': 0,
        if (anchor) 'fe_kick_anchor': 1,
      });

    test('128 BPM, kick parity 1: every ON edge lands on an odd beat', () {
      final ons = _onEdges(fx(), 32, parity: 1);
      expect(ons, isNotEmpty);
      expect(ons.every((b) => b.isOdd), isTrue, reason: '$ons');
    });

    test('128 BPM, kick parity 0: ON edges on even beats', () {
      final ons = _onEdges(fx(), 32, parity: 0, offset: 3);
      expect(ons, isNotEmpty);
      expect(ons.every((b) => b.isEven), isTrue, reason: '$ons');
    });

    test('170 BPM (bar hold): ON edges on the kick position', () {
      final ons = _onEdges(fx(), 48, bpm: 170, pos: 2);
      expect(ons, isNotEmpty);
      expect(ons.every((b) => b % 4 == 2), isTrue, reason: '$ons');
    });

    test('60 BPM (1-beat hold): ON on kick parity, holds >= 700 ms', () {
      final ons = _onEdges(fx(), 24, bpm: 60, parity: 1);
      expect(ons, isNotEmpty);
      expect(ons.every((b) => b.isOdd), isTrue, reason: '$ons');
    });

    test('anchor flip mid-show never makes a hold shorter than 700 ms', () {
      final f = fx();
      const bpm = 128.0;
      const beatMs = 60000 / bpm;
      var last = fx().torchOn;
      var lastChange = -100000;
      var minGap = 1 << 30;
      for (var i = 0; i < 64; i++) {
        final t = 10000 + (i * beatMs).round();
        final parity = (i ~/ 8).isEven ? 0 : 1; // flips every 2 bars
        f.onMusicalFrame(_frame(t, i, bpm: bpm, parity: parity), _s);
        if (f.torchOn != last) {
          if (lastChange > 0) minGap = minGap < t - lastChange ? minGap : t - lastChange;
          lastChange = t;
          last = f.torchOn;
        }
      }
      expect(minGap, greaterThanOrEqualTo(700));
    });

    test('flag off: identical to the legacy stride', () {
      final a = _onEdges(fx(anchor: false), 32, parity: 1, pos: 2);
      final b = _onEdges(fx(anchor: false), 32);
      expect(a, b);
      expect(a, isNotEmpty);
    });

    test('anchor on: a drop off the kick slot still lights', () {
      final st = FlashStride()
        ..applyRemoteConfig({'fe_tempo_stride': 1, 'fe_kick_anchor': 1});
      // anchor 1, beat 3 is an OFF slot without a drop.
      expect(
          st.onBeat(bpm: 128, downbeat: false, drop: false, beatIdx: 3, kickParity: 1),
          isFalse);
      expect(
          st.onBeat(bpm: 128, downbeat: true, drop: true, beatIdx: 4, kickParity: 1),
          isTrue);
    });
  });
}

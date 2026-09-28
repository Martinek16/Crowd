// test/audio/evidence_gate_test.dart — evidence_gate: confirmation, A/B/C/D,
// the snap back and the D freeze.
//
// Written to break it: a beat resolved before its window closed, a fill
// mistaken for a breakdown, D reached without passing C, a silent frame that
// leaves the gate in A, and a confirmation counted from an onset a whole beat
// away.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/evidence_gate.dart';

const double _frame = 20; // ms per audio frame, as on the device
const double _beat = 469; // 128 BPM

EvidenceGate _on() => EvidenceGate()..enabled = true;

/// Runs [ms] of frames. [onsetAt] returns true on the frame that carries a
/// REGULAR onset (BeatPresence.regularEdge); [beatAt] true on the frame that is
/// a predicted beat.
void _run(
  EvidenceGate g, {
  required double fromMs,
  required double ms,
  bool Function(double t)? onsetAt,
  bool Function(double t)? beatAt,
  bool silent = false,
  double intensity = 0.5,
}) {
  for (var t = fromMs; t < fromMs + ms; t += _frame) {
    final on = onsetAt?.call(t) ?? false;
    g.onFrame(
      nowMs: t,
      regularOnset: on,
      onsetEdge: on,
      silent: silent,
      isBeat: beatAt?.call(t) ?? false,
      intensity: intensity,
    );
  }
}

/// A predicted beat every [_beat] ms from 1000 ms, snapped to the frame grid.
bool _beatGrid(double t) {
  final k = ((t - 1000) / _beat).round();
  if (k < 0) return false;
  final want = 1000 + k * _beat;
  return (t - want).abs() < _frame / 2;
}

void main() {
  _attributionTests();
  test('off: always A, no stride, no dim, no freeze', () {
    final g = EvidenceGate();
    _run(g, fromMs: 0, ms: 20000, beatAt: _beatGrid);
    expect(g.state, EgState.hears);
    expect(g.strideOverride, isNull);
    expect(g.colourFrozen, isFalse);
    expect(g.holdTempo, isFalse);
    expect(g.brightnessScale, 1.0);
  });

  test('an onset on every beat keeps it in A', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 20000, beatAt: _beatGrid, onsetAt: _beatGrid);
    expect(g.state, EgState.hears);
    expect(g.confirmedBeats, greaterThan(30));
    expect(g.confirmedBeats, g.beats);
  });

  test('an onset half a beat off the grid confirms nothing — and re-phases', () {
    final g = _on();
    _run(g,
        fromMs: 0,
        ms: 20000,
        beatAt: _beatGrid,
        onsetAt: (t) => _beatGrid(t - _beat / 2));
    // No PREDICTION was ever confirmed: the grid is half a beat out.
    expect(g.confirmedBeats, 0);
    // But the music is regular, so the heard chain brings it back to A and
    // asks the caller to snap the phase — the grid was wrong, not the music.
    expect(g.state, EgState.hears);
    expect(g.takeSnap(), isTrue);
    expect(g.heardPeriodMs, closeTo(_beat, _frame));
  });

  test('a beat is not resolved before its window closes', () {
    final g = _on();
    // One predicted beat at 1000 ms, an onset 60 ms later — inside a 70 ms
    // window, so the answer must be "confirmed", but only once 1070 ms passed.
    g.onFrame(nowMs: 1000, regularOnset: false, silent: false, isBeat: true);
    expect(g.beats, 0, reason: 'resolved too early');
    g.onFrame(nowMs: 1040, regularOnset: true, silent: false, isBeat: false);
    expect(g.beats, 0);
    g.onFrame(nowMs: 1080, regularOnset: false, silent: false, isBeat: false);
    expect(g.beats, 1);
    expect(g.confirmedBeats, 1);
  });

  test('two bars of a fill stay in B, the third bar goes to C', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 8000, beatAt: _beatGrid, onsetAt: _beatGrid);
    expect(g.state, EgState.hears);
    // 8 beats with no onset — the fill window is 8 beats, so still B.
    _run(g, fromMs: 8000, ms: 8 * _beat - 40, beatAt: _beatGrid);
    expect(g.state, EgState.filling, reason: 'beats since ${g.beatsSinceConfirm}');
    // The 9th unconfirmed beat tips it into C.
    _run(g, fromMs: 8000 + 8 * _beat - 40, ms: 2 * _beat, beatAt: _beatGrid);
    expect(g.state, EgState.noBeat);
    expect(g.strideOverride, 8);
    expect(g.holdTempo, isTrue);
    expect(g.brightnessScale, 1.0,
        reason: 'C at ordinary loudness must not dim — see quietIntensity');
    expect(g.colourFrozen, isFalse, reason: 'C still changes colour');
  });

  test('C becomes D after ~8 bars in a QUIET room', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 8000, beatAt: _beatGrid, onsetAt: _beatGrid,
        intensity: 0.6);
    _run(g, fromMs: 8000, ms: 40 * _beat, beatAt: _beatGrid, intensity: 0.2);
    expect(g.state, EgState.quiet);
    expect(g.colourFrozen, isTrue);
    expect(g.strideOverride, isNull, reason: 'nothing to stride in D');
    expect(g.holdTempo, isTrue);
  });

  test('one quiet frame is not silence; 1.5 s of it is', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 8000, beatAt: _beatGrid, onsetAt: _beatGrid);
    expect(g.state, EgState.hears);
    // A bare kick leaves most frames under the floor. One must change nothing.
    g.onFrame(nowMs: 8000, regularOnset: false, silent: true, isBeat: false);
    expect(g.state, EgState.hears, reason: 'flickered on one quiet frame');
    _run(g, fromMs: 8020, ms: 1400, silent: true);
    expect(g.state, EgState.hears);
    _run(g, fromMs: 9420, ms: 400, silent: true);
    expect(g.state, EgState.quiet);
    expect(g.colourFrozen, isTrue);
  });

  test('two confirmations in a row come back to A and arm the snap', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 8000, beatAt: _beatGrid, onsetAt: _beatGrid,
        intensity: 0.6);
    _run(g, fromMs: 8000, ms: 40 * _beat, beatAt: _beatGrid, intensity: 0.2);
    expect(g.state, EgState.quiet);
    expect(g.takeSnap(), isFalse, reason: 'no snap on the way down');
    final back = 8000 + 40 * _beat;
    _run(g, fromMs: back, ms: 3 * _beat, beatAt: _beatGrid, onsetAt: _beatGrid);
    expect(g.state, EgState.hears);
    expect(g.takeSnap(), isTrue);
    expect(g.takeSnap(), isFalse, reason: 'one shot only');
  });

  test('one lucky confirmation is not enough to leave C', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 8000, beatAt: _beatGrid, onsetAt: _beatGrid);
    _run(g, fromMs: 8000, ms: 12 * _beat, beatAt: _beatGrid);
    expect(g.state, EgState.noBeat);
    final t = 8000 + 12 * _beat;
    // A single confirmed beat: one in the bar, streak 1 — still not A.
    _run(g,
        fromMs: t,
        ms: _beat,
        beatAt: _beatGrid,
        onsetAt: (x) => _beatGrid(x) && x < t + _beat);
    expect(g.state, isNot(EgState.hears));
  });

  test('reset clears the state, not the counters', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 8000, beatAt: _beatGrid, onsetAt: _beatGrid);
    final n = g.beats;
    g.reset();
    expect(g.state, EgState.hears);
    expect(g.beats, n);
    expect(g.beatsSinceConfirm, 0);
  });

  test('remote config clamps, and D stays behind C', () {
    final g = EvidenceGate();
    g.applyRemoteConfig({
      'evidence_gate': 1,
      'eg_window_ms': 9999,
      'eg_confirm_min': 99,
      'eg_quiet_beats': 8,
      'eg_stride': 0,
      'eg_dim': 0.0,
      'eg_silence_ms': 10,
      'eg_return_onsets': 99,
      'eg_quiet_i': 9.0,
      'eg_chain_tol': 9.0,
    });
    expect(g.enabled, isTrue);
    expect(g.windowMs, 150.0);
    expect(g.confirmsPerBar, 4);
    expect(g.quietBeats, greaterThan(g.fillBeats));
    expect(g.calmStride, 2);
    expect(g.dim, 0.3);
    expect(g.silenceMs, 200.0);
    expect(g.returnOnsets, 6);
    expect(g.quietIntensity, 0.9);
    expect(g.chainTol, 0.3);
    expect(g.fillBeats, 8, reason: 'eg_fill_beats comes from DspParams now');
  });

  test('one onset confirms only the beat inside its window', () {
    final g = _on();
    // Two predicted beats 250 ms apart, one regular onset on the first: the
    // second is 250 ms away, well outside the 70 ms window.
    g.onFrame(nowMs: 1000, regularOnset: true, silent: false, isBeat: true);
    g.onFrame(nowMs: 1250, regularOnset: false, silent: false, isBeat: true);
    g.onFrame(nowMs: 1400, regularOnset: false, silent: false, isBeat: false);
    expect(g.beats, 2);
    expect(g.confirmedBeats, 1);
  });

  test('a silent frame never records an onset', () {
    final g = _on();
    g.onFrame(nowMs: 1000, regularOnset: true, silent: true, isBeat: true);
    g.onFrame(nowMs: 1100, regularOnset: false, silent: false, isBeat: false);
    expect(g.confirmedBeats, 0);
  });

  // ── after the +89/+90 field test ───────────────────────────────────────────

  test('loud and beat-less stays C, never D, and does not dim', () {
    final g = _on();
    // Build a median: 32 beats of ordinary music at intensity 0.5.
    _run(g, fromMs: 0, ms: 32 * _beat, beatAt: _beatGrid, onsetAt: _beatGrid,
        intensity: 0.5);
    expect(g.state, EgState.hears);
    // Now a riser: no kick to confirm, but LOUDER than the median.
    _run(g, fromMs: 32 * _beat, ms: 40 * _beat, beatAt: _beatGrid,
        intensity: 0.9);
    expect(g.state, EgState.noBeat, reason: 'a riser is not a rest');
    expect(g.colourFrozen, isFalse);
    expect(g.strideOverride, 8);
    expect(g.roomQuiet, isFalse);
    expect(g.brightnessScale, 1.0, reason: 'brightness must follow it up');
  });

  test('the same stretch, quiet, does reach D and dims', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 32 * _beat, beatAt: _beatGrid, onsetAt: _beatGrid,
        intensity: 0.5);
    _run(g, fromMs: 32 * _beat, ms: 40 * _beat, beatAt: _beatGrid,
        intensity: 0.15);
    expect(g.state, EgState.quiet);
    expect(g.colourFrozen, isTrue);
    expect(g.brightnessScale, lessThan(1.0));
  });

  test('two regular onsets at a NEW tempo return to A without the old grid',
      () {
    final g = _on();
    _run(g, fromMs: 0, ms: 32 * _beat, beatAt: _beatGrid, onsetAt: _beatGrid,
        intensity: 0.5);
    _run(g, fromMs: 32 * _beat, ms: 40 * _beat, beatAt: _beatGrid,
        intensity: 0.2);
    expect(g.state, EgState.quiet);
    // A new song at 100 BPM. The old grid keeps predicting 128, so NO
    // prediction can be confirmed — only the heard chain can carry it back.
    const newBeat = 600.0;
    final t0 = 32 * _beat + 40 * _beat;
    var back = -1.0;
    for (var k = 0; k < 6 && back < 0; k++) {
      final t = t0 + k * newBeat;
      g.onFrame(
        nowMs: t,
        regularOnset: false,
        onsetEdge: true,
        silent: false,
        isBeat: false,
        intensity: 0.5,
      );
      if (g.state == EgState.hears) back = t - t0;
    }
    expect(back, greaterThanOrEqualTo(0.0), reason: 'never came back');
    expect(back, lessThanOrEqualTo(3000.0), reason: 'took ${back}ms');
    expect(g.takeSnap(), isTrue);
    expect(g.heardPeriodMs, closeTo(newBeat, 1.0));
    // And it must STAY in A: the old accounting is void, so the next frames
    // must not fall straight back through the C test (that flapped at ~20 Hz).
    var flips = 0;
    var prev = g.state;
    for (var k = 0; k < 40; k++) {
      g.onFrame(
        nowMs: t0 + back + 20.0 * k,
        regularOnset: false,
        silent: false,
        isBeat: false,
        intensity: 0.5,
      );
      if (g.state != prev) flips++;
      prev = g.state;
    }
    expect(flips, 0, reason: 'state flapped $flips times after the return');
    expect(g.state, EgState.hears);
  });

  test('a single regular onset, or two far apart, do not return', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 32 * _beat, beatAt: _beatGrid, onsetAt: _beatGrid,
        intensity: 0.5);
    _run(g, fromMs: 32 * _beat, ms: 40 * _beat, beatAt: _beatGrid,
        intensity: 0.2);
    final t0 = 32 * _beat + 40 * _beat;
    g.onFrame(
        nowMs: t0, regularOnset: false, onsetEdge: true, silent: false,
        isBeat: false);
    expect(g.state, isNot(EgState.hears), reason: 'one onset is not a chain');
    // 1.4 s apart — over chainMaxGapMs, so the run restarts instead of ending
    // the stretch.
    g.onFrame(
        nowMs: t0 + 1400, regularOnset: false, onsetEdge: true, silent: false,
        isBeat: false);
    expect(g.state, isNot(EgState.hears));
    expect(g.heardPeriodMs, 0.0);
  });

  test('a chain needs FOUR onsets a consistent period apart', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 32 * _beat, beatAt: _beatGrid, onsetAt: _beatGrid,
        intensity: 0.5);
    _run(g, fromMs: 32 * _beat, ms: 40 * _beat, beatAt: _beatGrid,
        intensity: 0.2);
    expect(g.state, EgState.quiet);
    final t0 = 32 * _beat + 40 * _beat;
    void edge(double t) => g.onFrame(
          nowMs: t,
          regularOnset: false,
          onsetEdge: true,
          silent: false,
          isBeat: false,
          intensity: 0.5,
        );
    edge(t0);            // 1st — no gap yet
    edge(t0 + 600);      // 2nd — one gap, run = 1
    expect(g.state, isNot(EgState.hears));
    edge(t0 + 1200);     // 3rd — two gaps agree, run = 2, still one short
    expect(g.state, isNot(EgState.hears));
    edge(t0 + 1800);     // 4th — three gaps agree, run = 3
    expect(g.state, EgState.hears);
    expect(g.heardPeriodMs, closeTo(600, 1));
  });

  test('onsets at an inconsistent period never return', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 32 * _beat, beatAt: _beatGrid, onsetAt: _beatGrid,
        intensity: 0.5);
    _run(g, fromMs: 32 * _beat, ms: 40 * _beat, beatAt: _beatGrid,
        intensity: 0.2);
    var t = 32 * _beat + 40 * _beat;
    // 330, 700, 350, 800, … every gap plausible, none agreeing with the last.
    for (final gap in [330.0, 700.0, 350.0, 800.0, 380.0, 900.0, 320.0]) {
      t += gap;
      g.onFrame(
        nowMs: t,
        regularOnset: false,
        onsetEdge: true,
        silent: false,
        isBeat: false,
        intensity: 0.2,
      );
      expect(g.state, isNot(EgState.hears), reason: 'returned on gap $gap');
    }
  });
}

/// The attribution added on 2026-09-28 (logging only, no behaviour change).
///
/// The +93 field session sat in C for 54 % of its length with a locked clock
/// and a confident tempo, and nothing in the telemetry could say which test
/// failed — the gate changes the stride rather than blocking a swap, so `blk`
/// stayed empty. These are the numbers that close that hole.
void _attributionTests() {
  group('attribution', () {
    EvidenceGate gate() => EvidenceGate()..enabled = true;

    test('a beat that misses by placement is not a beat that missed by silence',
        () {
      final g = gate();
      const beatMs = 500.0;
      // A regular onset 120 ms after the predicted beat — outside the 70 ms
      // window, well inside 4x it. This is the shape of a systematic lead.
      g.onFrame(nowMs: beatMs, regularOnset: false, silent: false, isBeat: true);
      g.onFrame(
          nowMs: beatMs + 120, regularOnset: true, silent: false, isBeat: false);
      g.onFrame(
          nowMs: beatMs + 400, regularOnset: false, silent: false, isBeat: false);

      expect(g.nearMisses, 1, reason: 'the onset was there, 120 ms off');
      expect(g.lastMissOffsetMs, closeTo(120, 1));
      expect(g.missOffsetMeanMs, closeTo(120, 1));
    });

    test('silence leaves no miss offset at all', () {
      final g = gate();
      g.onFrame(nowMs: 500, regularOnset: false, silent: false, isBeat: true);
      g.onFrame(nowMs: 900, regularOnset: false, silent: false, isBeat: false);
      expect(g.nearMisses, 0);
      expect(g.lastMissOffsetMs.isNaN, isTrue);
      expect(g.missOffsetMeanMs.isNaN, isTrue);
    });

    test('every state carries a reason, and the counters add up', () {
      final g = gate();
      var t = 0.0;
      for (var i = 0; i < 40; i++) {
        t += 100;
        g.onFrame(
            nowMs: t, regularOnset: false, silent: false, isBeat: i % 5 == 0);
      }
      expect(g.lastReason, isNot('init'));
      expect(g.reasonCounts, isNotEmpty);
      // Nine reasons at most, and every key is one of the documented ones.
      const known = {
        'a_bar', 'a_streak', 'a_chain', 'a_cold',
        'b_fill', 'c_deaf', 'c_miss', 'd_silent', 'd_quiet',
      };
      expect(g.reasonCounts.keys.toSet().difference(known), isEmpty);
    });

    test('resetCounters clears the readout without moving the state', () {
      final g = gate();
      for (var i = 0; i < 30; i++) {
        g.onFrame(
            nowMs: i * 100.0,
            regularOnset: false,
            silent: false,
            isBeat: i % 5 == 0);
      }
      final before = g.state;
      g.resetCounters();
      expect(g.reasonCounts, isEmpty);
      expect(g.nearMisses, 0);
      expect(g.state, before, reason: 'a readout must not be a reset');
    });
  });
}

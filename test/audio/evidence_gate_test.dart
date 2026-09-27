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
}) {
  for (var t = fromMs; t < fromMs + ms; t += _frame) {
    g.onFrame(
      nowMs: t,
      regularOnset: onsetAt?.call(t) ?? false,
      silent: silent,
      isBeat: beatAt?.call(t) ?? false,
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

  test('an onset half a beat off the grid confirms nothing', () {
    final g = _on();
    _run(g,
        fromMs: 0,
        ms: 20000,
        beatAt: _beatGrid,
        onsetAt: (t) => _beatGrid(t - _beat / 2));
    expect(g.confirmedBeats, 0);
    expect(g.state, EgState.quiet);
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
    expect(g.brightnessScale, lessThan(1.0));
    expect(g.colourFrozen, isFalse, reason: 'C still changes colour');
  });

  test('C becomes D after ~8 bars, and D freezes the colour', () {
    final g = _on();
    _run(g, fromMs: 0, ms: 8000, beatAt: _beatGrid, onsetAt: _beatGrid);
    _run(g, fromMs: 8000, ms: 40 * _beat, beatAt: _beatGrid);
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
    _run(g, fromMs: 0, ms: 8000, beatAt: _beatGrid, onsetAt: _beatGrid);
    _run(g, fromMs: 8000, ms: 40 * _beat, beatAt: _beatGrid);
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
      'eg_fill_beats': 32,
      'eg_quiet_beats': 8,
      'eg_stride': 0,
      'eg_dim': 0.0,
      'eg_silence_ms': 10,
    });
    expect(g.enabled, isTrue);
    expect(g.windowMs, 150.0);
    expect(g.confirmsPerBar, 4);
    expect(g.fillBeats, 32);
    expect(g.quietBeats, greaterThan(g.fillBeats));
    expect(g.calmStride, 2);
    expect(g.dim, 0.3);
    expect(g.silenceMs, 200.0);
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
}

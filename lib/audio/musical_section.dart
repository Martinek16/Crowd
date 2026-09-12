import 'dart:math';
import 'audio_analyzer.dart';
import '../core/dsp_params.dart';

/// Coarse song-section state. Fed into downstream effects / the palette
/// rotation trigger. Intentionally coarse — we detect only transitions
/// that meaningfully change *what the visual should do*, not fine musical
/// structure (which would require offline analysis).
enum MusicalSection {
  /// Normal flow — beats arriving at a stable BPM, no big energy swings.
  steady,

  /// Energy rising over several bars — classic pre-drop tension. Visuals
  /// can intensify (brighter, wider palettes) in anticipation.
  buildup,

  /// Sudden energy/sub-bass jump — the drop. Good trigger for palette
  /// rotation or one-shot "impact" accents.
  drop,

  /// RMS has dropped below the break threshold for several bars. Good
  /// trigger for subtle / slow effects (low intensity).
  breakSection,
}

/// Lightweight musical-section classifier. Not a full structure parser —
/// just watches the medium-term energy + sub-bass envelopes for the four
/// inflections above, using hysteresis to avoid flapping.
class MusicalSectionDetector {
  bool timeBased = false;
  int? _lastTime;
  MusicalSection _state = MusicalSection.steady;
  double _slowEnergy = 0.0;  // long EMA (~8 s)
  double _fastEnergy = 0.0;  // short EMA (~0.5 s)
  double _slowRms = 0.0;
  // Genuinely long RMS baseline (τ ≈ 8 s). `_slowRms` settles inside a second,
  // so a break measured against it stops looking like one as soon as it starts.
  double _baseRms = 0.0;
  int _breakBarsAccum = 0;
  int _buildupBarsAccum = 0;
  int _prevBarIndex = -1;
  int _lastDropMs = 0;

  /// Current section.
  MusicalSection get state => _state;

  /// True while the medium-term energy is clearly falling — the fast envelope
  /// has dropped below the slow one by the same margin [_state] uses for
  /// buildups, but in the opposite direction. Fires at the *start* of a fade
  /// (breakdown intro, song outro), several bars before the RMS accumulator
  /// promotes the state to [MusicalSection.breakSection]. The `_slowEnergy`
  /// guard keeps it false in near-silence, which is handled separately by the
  /// analyzer's silence hysteresis.
  bool get isEnergyFalling =>
      _slowEnergy > 0.08 && (_fastEnergy - _slowEnergy) < -0.03;

  /// `true` on the exact frame we transitioned to `drop`. Consumers use
  /// this as an edge trigger (palette rotate, style auto-advance).
  bool _justDropped = false;
  bool consumeDropEdge() {
    final v = _justDropped;
    _justDropped = false;
    return v;
  }

  /// Drive the classifier from a single analyzed frame.
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs) => process(
      energyLevel: a.energyLevel, rawRms: a.raw.rms,
      subBass: a.raw.bands.isEmpty ? 0 : a.raw.bands[0],
      barIndex: a.barIndex, nowMs: nowMs);

  void process({required double energyLevel, required double rawRms,
      required double subBass, required int barIndex, required int nowMs}) {
    final dt = _lastTime == null ? 1000 / 60 : (nowMs - _lastTime!).clamp(0, 200);
    _lastTime = nowMs;
    double alpha(double a) => timeBased ? 1 - pow(1 - a, dt * 60 / 1000).toDouble() : a;
    // Slow / fast energy envelopes — same idea as the built-in `_smoothEnergy`
    // but with *very* different time constants so we can see the difference
    // between them (= onset of a section transition).
    final slowAlpha = alpha(0.02); // τ ≈ 1 s at 60 Hz
    final fastAlpha = alpha(0.25); // τ ≈ 70 ms
    _slowEnergy = _slowEnergy * (1 - slowAlpha) + energyLevel * slowAlpha;
    _fastEnergy = _fastEnergy * (1 - fastAlpha) + energyLevel * fastAlpha;
    _slowRms = _slowRms * (1 - slowAlpha) + rawRms * slowAlpha;
    final baseAlpha = alpha(0.0025); // τ ≈ 8 s at 60 Hz
    _baseRms = _baseRms * (1 - baseAlpha) + rawRms * baseAlpha;

    final energyDelta = _fastEnergy - _slowEnergy;


    // Break: long stretch of low RMS relative to the long-term RMS.
    //
    // The legacy test asks whether the instantaneous RMS is below 1.5x its own
    // running average, which is true except on a big transient — measured
    // break_pct 0.7 across every 1.4.7 session, i.e. the app believed 70 % of
    // ordinary music was a breakdown. `ms_break_strict` inverts the comparison
    // to what the knob's description always claimed: RMS must sit a factor
    // BELOW the long baseline. Same knob direction (higher = harder to enter).
    final breakRmsMult = DspParams.msBreakRmsMult.value;
    final breakBars = DspParams.msBreakMinBars.intValue;
    final strict = DspParams.msBreakStrict.value >= 0.5;
    final isBreaklike = strict
        ? _baseRms > 0.005 && rawRms * breakRmsMult < _baseRms
        : _slowRms > 0.005 && rawRms < _slowRms * breakRmsMult;

    // Buildup: energy rising monotonically for several bars.
    final isBuilding = energyDelta > 0.03 && _fastEnergy > _slowEnergy * 1.1;

    // Drop: large positive energy delta + sub-bass spike. The threshold
    // on `nowMs - _lastDropMs` prevents a single drop from retriggering
    // on subsequent frames while the delta is still elevated.
    final dropEnergy = DspParams.msDropEnergyDelta.value;
    final dropSubBass = DspParams.msDropSubBassDelta.value;
    final isDrop = energyDelta > dropEnergy &&
        subBass > dropSubBass &&
        (nowMs - _lastDropMs) > 2000; // 2 s debounce

    // Advance bar-counted accumulators on bar boundaries.
    // We rely on the BeatClock's bar index reaching us via the analyzed
    // audio (piped through AnalyzedAudio in a follow-up edit).

    if (barIndex != _prevBarIndex) {
      _prevBarIndex = barIndex;
      if (isBreaklike) {
        _breakBarsAccum++;
      } else {
        _breakBarsAccum = 0;
      }
      if (isBuilding) {
        _buildupBarsAccum++;
      } else {
        _buildupBarsAccum = 0;
      }
    }

    // State transitions with minimum-bar hysteresis.
    if (isDrop) {
      if (_state != MusicalSection.drop) _justDropped = true;
      _state = MusicalSection.drop;
      _lastDropMs = nowMs;
      _buildupBarsAccum = 0;
      _breakBarsAccum = 0;
      return;
    }
    // Drop decays back to steady after ~4 s.
    if (_state == MusicalSection.drop && (nowMs - _lastDropMs) > 4000) {
      _state = MusicalSection.steady;
    }

    if (_breakBarsAccum >= breakBars) {
      _state = MusicalSection.breakSection;
      return;
    }
    if (_buildupBarsAccum >= 4) {
      _state = MusicalSection.buildup;
      return;
    }
    // Neither break nor buildup active — settle back to steady.
    if (_state == MusicalSection.breakSection && !isBreaklike) {
      _state = MusicalSection.steady;
    }
    if (_state == MusicalSection.buildup && !isBuilding) {
      _state = MusicalSection.steady;
    }
  }

  void reset() {
    _lastTime = null;
    _state = MusicalSection.steady;
    _slowEnergy = 0.0;
    _fastEnergy = 0.0;
    _slowRms = 0.0;
    _baseRms = 0.0;
    _breakBarsAccum = 0;
    _buildupBarsAccum = 0;
    _prevBarIndex = -1;
    _lastDropMs = 0;
    _justDropped = false;
  }
}

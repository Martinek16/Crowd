import 'dart:typed_data';

import '../common/models.dart';
import 'audio_analyzer.dart';

/// Automatically recommends an [EffectStyle] based on live audio characteristics.
///
/// The selector is **event-driven**: in steady sections it holds the current
/// pick, and only re-evaluates aggressively when the [AudioContextTracker]
/// reports a transition event (big novelty spike, fade-out, etc.). Between
/// events it still tracks a smoothed score for each style, but switching is
/// gated by a hysteresis interval that adapts to the song's dynamic range.
///
/// Scoring honours:
///   • BPM + bassRatio + centroid + energy + [EnergyProfile]  (classic)
///   • [BeatConfidence] — prefers non-beat styles when searching
///   • onsetDensity                                           (vocal/ambient)
///   • HPR (harmonic-percussive proxy)                        (vocal/ambient)
///   • [AnalyzedAudio.fadingOut]                              (free switch)
///   • [AnalyzedAudio.rmsDynamicRange]                        (hysteresis scale)
///
/// [EffectStyle.flash] is deliberately excluded from auto-selection — the
/// phone torch + full-screen flash are intrusive and must remain an explicit
/// user choice.
///
/// Runs in O(1) per frame. Only `_scores[0..3]` is allocated at construction.
class EffectAutoSelector {
  // EffectStyle order (from common/models.dart): basic, pulse, flow, flash.
  static const int _styleCount = 4;
  static const int _idxBasic = 0;
  static const int _idxPulse = 1;
  static const int _idxFlow = 2;

  // Smoothed scores per style (indexed by EffectStyle.index).
  final Float64List _scores = Float64List(_styleCount);

  // Timing state.
  int _timeSinceSwitchMs = 0;
  int _timeLeadingMs = 0;
  int _lastLeaderIdx = _idxBasic;
  int _currentIdx = _idxBasic;

  // ── Hysteresis bounds (adaptively picked per frame) ──────────────────────
  static const int _minSwitchIntervalLowMs = 8000;    // dynamic song / after event
  static const int _minSwitchIntervalDefaultMs = 20000;
  static const int _minSwitchIntervalHighMs = 35000;  // very stable / ambient
  static const int _leadRequiredMs = 5000;
  static const double _leadMarginRequired = 0.10; // 10% over runner-up

  /// Music confidence below which the selector keeps the current pick.
  static const double _musicGateMin = 0.30;

  /// Minimum signal RMS — avoids updating scores during near-silence.
  static const double _minRms = 0.01;

  /// Current recommendation.
  EffectStyle get recommended => EffectStyle.values[_currentIdx];

  /// Diagnostic: current internal smoothed scores (basic, pulse, flow, flash).
  List<double> get scoreSnapshot =>
      [_scores[0], _scores[1], _scores[2], _scores[3]];

  /// Feed one frame of analysis and update the recommendation.
  EffectStyle update({
    required AnalyzedAudio analyzed,
    required double musicConfidence,
    required double dtMs,
  }) {
    _timeSinceSwitchMs += dtMs.round();

    // Hold the current pick when no music is detected or signal is too weak.
    // (Fade-out is handled below — it is a legitimate transition cue.)
    if ((musicConfidence < _musicGateMin || analyzed.raw.rms < _minRms) &&
        !analyzed.fadingOut) {
      return recommended;
    }

    final bands = analyzed.raw.bands;
    double totalBands = 0.0;
    for (int i = 0; i < bands.length; i++) {
      totalBands += bands[i];
    }
    final bassRatio = (totalBands > 0.001 && bands.length >= 2)
        ? (bands[0] + bands[1]) / totalBands
        : 0.0;

    final bpm = analyzed.bpm;
    final centroid = analyzed.spectralCentroid;
    final energy = analyzed.energyLevel;
    final profile = analyzed.energyProfile;
    final beatState = analyzed.beatClockState;
    final hpr = analyzed.hpr;
    final onsetDensity = analyzed.onsetDensity;
    final rangeDyn = analyzed.rmsDynamicRange;

    final beatLocked = beatState == BeatConfidence.locked;
    final beatSearching = beatState == BeatConfidence.searching;

    // --- Score each auto-selectable style ---------------------------------

    // Basic (Swap) — balanced default for mid-tempo, mid-brightness mixes.
    // Penalised when no beat is found: Swap depends on beat cadence.
    double sBasic = 1.0;
    if (profile == EnergyProfile.moderate) sBasic += 0.6;
    if (centroid > 0.40 && centroid < 0.70) sBasic += 0.3;
    if (beatLocked) sBasic += 0.4;
    if (beatSearching) sBasic -= 0.7;

    // Pulse — calm, slower tempo, bass-rich but not overwhelming, OR
    // a beat-less vocal / ambient section (high HPR, low onset density).
    double sPulse = 0.4;
    if (profile == EnergyProfile.calm) sPulse += 1.3;
    if (bassRatio > 0.25 && bpm > 0 && bpm < 110) sPulse += 0.8;
    if (bpm > 0 && bpm < 100) sPulse += 0.5;
    if (energy < 0.35) sPulse += 0.4;
    // Beat-independent boosts — the key improvement for vocal / ambient music.
    if (beatSearching && onsetDensity < 1.5) sPulse += 0.9;
    if (hpr > 1.3 && onsetDensity < 2.5) sPulse += 0.7;

    // Flow (Bars) — bass-dominant and energetic, or high onset density even
    // without BPM lock (rhythmic but off-grid material).
    double sFlow = 0.4;
    if (bassRatio > 0.30) sFlow += 1.5;
    if (profile == EnergyProfile.intense && bpm > 0 && bpm < 135) sFlow += 0.6;
    if (bassRatio > 0.35 && energy > 0.5) sFlow += 0.5;
    // Rhythmic without BPM — Flow handles off-grid material gracefully.
    if (onsetDensity > 3.5 && bassRatio > 0.22) sFlow += 0.6;
    if (rangeDyn > 0.12 && energy > 0.45) sFlow += 0.4;

    // Flash — excluded from auto-pick; score stays at 0.
    const double sFlash = 0.0;

    // Smooth scores (~3 s time constant at 30 Hz).
    const double alpha = 0.01;
    _scores[_idxBasic] = _scores[_idxBasic] * (1 - alpha) + sBasic * alpha;
    _scores[_idxPulse] = _scores[_idxPulse] * (1 - alpha) + sPulse * alpha;
    _scores[_idxFlow] = _scores[_idxFlow] * (1 - alpha) + sFlow * alpha;
    _scores[3] = _scores[3] * (1 - alpha) + sFlash * alpha;

    // --- Find top + runner-up --------------------------------------------
    int topIdx = 0;
    int runnerIdx = 1;
    if (_scores[runnerIdx] > _scores[topIdx]) {
      topIdx = 1;
      runnerIdx = 0;
    }
    for (int i = 2; i < _styleCount; i++) {
      if (_scores[i] > _scores[topIdx]) {
        runnerIdx = topIdx;
        topIdx = i;
      } else if (_scores[i] > _scores[runnerIdx]) {
        runnerIdx = i;
      }
    }

    // Leader hold time.
    if (topIdx == _lastLeaderIdx) {
      _timeLeadingMs += dtMs.round();
    } else {
      _lastLeaderIdx = topIdx;
      _timeLeadingMs = 0;
    }

    // --- Decide switch ----------------------------------------------------
    // Adaptive min-interval: shorter for dynamic songs, longer for stable
    // ones. Also bypassed when a transition event has opened the switch
    // window, or when the song is fading out (imminent song change).
    final minInterval = _adaptiveMinInterval(rangeDyn, onsetDensity);
    final windowOpen =
        analyzed.transitionWindowOpen || analyzed.fadingOut;
    final intervalSatisfied =
        windowOpen || _timeSinceSwitchMs >= minInterval;

    if (topIdx != _currentIdx &&
        topIdx != 3 && // never auto-pick Flash
        intervalSatisfied &&
        _timeLeadingMs >= _leadRequiredMs) {
      final topScore = _scores[topIdx];
      final runnerScore = _scores[runnerIdx];
      final margin = runnerScore > 0.001
          ? (topScore - runnerScore) / runnerScore
          : 1.0;
      if (margin >= _leadMarginRequired) {
        _currentIdx = topIdx;
        _timeSinceSwitchMs = 0;
      }
    }

    return recommended;
  }

  /// Returns the minimum interval (ms) between auto-switches given the
  /// current song character.
  int _adaptiveMinInterval(double rangeDyn, double onsetDensity) {
    if (rangeDyn > 0.15 || onsetDensity > 4.5) {
      return _minSwitchIntervalLowMs;
    }
    if (onsetDensity < 1.0 && rangeDyn < 0.05) {
      return _minSwitchIntervalHighMs;
    }
    return _minSwitchIntervalDefaultMs;
  }

  /// Align the selector to an initial style (e.g. the user's last manual pick).
  void setInitial(EffectStyle style) {
    final idx = style.index.clamp(0, _styleCount - 1);
    // Never initialise on Flash (auto-pick should never live there).
    _currentIdx = idx == 3 ? _idxBasic : idx;
    _lastLeaderIdx = _currentIdx;
    _timeSinceSwitchMs = 0;
    _timeLeadingMs = 0;
  }

  void reset() {
    _scores.fillRange(0, _styleCount, 0.0);
    _timeSinceSwitchMs = 0;
    _timeLeadingMs = 0;
    _lastLeaderIdx = _idxBasic;
    _currentIdx = _idxBasic;
  }
}

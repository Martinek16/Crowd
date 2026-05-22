import 'dart:math';

/// States of the [VisualStateMachine] lifecycle.
enum VisualState {
  /// Ready to accept a new trigger.
  idle,

  /// Trigger accepted — intensity is held at peak for at least [VisualStateMachine.minHoldMs].
  /// This prevents flicker from back-to-back triggers.
  hold,

  /// Minimum hold has elapsed — intensity decays exponentially toward zero.
  decay,
}

/// Audio-reactive visual event state machine.
///
/// Manages the idle → hold → decay lifecycle for beat-driven visual effects.
///
/// ### Key guarantees
/// - **Anti-flicker hold**: peak intensity stays in [hold] for at least [minHoldMs].
/// - **Retriggers**: strong new peaks (or when the prior pulse has decayed enough)
///   can fire again before full [idle], so discrete events (e.g. successive claps)
///   are not lost while a short animation is finishing.
/// - **Minimum hold**: intensity is held at [peakIntensity] for at least [minHoldMs]
///   before the decay phase starts, ensuring the visual is always perceptible.
/// - **Confidence scaling**: [trigger] accepts a [peakIntensity] so that weak
///   detections produce dimmer visuals rather than being dropped entirely.
///
/// ### Usage
/// ```dart
/// // In onAnalyzedAudio — request a trigger when audio warrants it:
/// if (audio.isPulse || audio.isBeat || audio.isFallbackPulse) {
///   final triggered = _vsm.trigger(audio.pulseConfidence.clamp(0.5, 1.0));
///   if (triggered) _doDiscreteAction(); // e.g. swap color, spawn wave
/// }
///
/// // In paint() — advance state and read current intensity:
/// final intensity = _vsm.advance(deltaTimeMs);
/// ```
class VisualStateMachine {
  /// Hard floor on flash rate to comply with WCAG 2.3.1 (max 3 Hz).
  /// 1000 ms / 3 Hz = 333.3 ms → rounded up to 334 ms.
  /// SwapEffect uses this as its _dynamicMinGap floor; other effects may use
  /// it to enforce a safe minimum hold before re-triggering.
  static const int kPhotosensitivityFloorMs = 334;

  /// Exponential decay rate constant k in exp(−k × dt_seconds).
  /// Higher → faster decay. Default k=4 gives ~250ms half-life.
  final double decayK;

  int _defaultMinHoldMs;
  int _minHoldMs;

  /// Current minimum hold duration in milliseconds.
  int get minHoldMs => _minHoldMs;

  /// Override the baseline min-hold (used by remote config).
  /// Value is clamped to [80, 2000]. Effects that need WCAG 2.3.1 compliance
  /// (FlashEffect) are constructed with [kPhotosensitivityFloorMs] as the
  /// baseline, so lowering below that floor is the effect's responsibility.
  void setMinHoldMs(int ms) {
    final clamped = ms.clamp(80, 2000);
    _defaultMinHoldMs = clamped;
    if (_minHoldMs < clamped) _minHoldMs = clamped;
  }

  VisualStateMachine({int minHoldMs = 400, this.decayK = 4.0})
      : _defaultMinHoldMs = minHoldMs,
        _minHoldMs = minHoldMs;

  /// Last BeatClock confidence reported via [updateBpmHold].  Used by
  /// [trigger] to suppress weak initial triggers in ambient / noisy passages.
  double _lastConfidence = 1.0;

  /// Low-confidence cutoff for both the time-based hold fallback and the
  /// false-onset rejection in [trigger].  0.30 is one tick above
  /// BeatClock's "drifting" floor so the gate kicks in just before lock loss.
  static const double _lowConfidenceCutoff = 0.30;

  /// Adapt minimum hold to detected BPM so at most one trigger fires per beat.
  ///
  /// Sets hold to 62% of the beat interval, clamped to [_defaultMinHoldMs, 1000ms].
  /// At 120 BPM (500ms): hold = 310ms. At 80 BPM: hold = 465ms.
  /// Only applies when [confidence] > 0.28 to avoid bad-lock artifacts.
  ///
  /// At low confidence (no BPM lock OR confidence below cutoff) the BPM-derived
  /// hold would be tied to a wrong tempo, which produces flicker on ambient
  /// / acoustic / spoken content. Fall back to a generous fixed hold (max of
  /// 700 ms and the effect's baseline) so the visual "breathes" instead.
  void updateBpmHold(double bpm, double confidence) {
    _lastConfidence = confidence;
    if (bpm > 0 && confidence > 0.28) {
      final beatMs = 60000.0 / bpm;
      _minHoldMs = (beatMs * 0.62).round().clamp(_defaultMinHoldMs, 1000);
    } else if (confidence < _lowConfidenceCutoff) {
      // Beat untrusted — long hold over a fixed time, not over a beat we
      // don't believe in.  700 ms ≈ 86 BPM; comfortable breath-rate ambient.
      _minHoldMs = _defaultMinHoldMs > 700 ? _defaultMinHoldMs : 700;
    } else {
      _minHoldMs = _defaultMinHoldMs;
    }
  }

  VisualState _state = VisualState.idle;
  double _intensity = 0.0;
  double _holdElapsedMs = 0.0;

  /// Current intensity [0–1]. Effects should use this to modulate brightness/scale.
  double get intensity => _intensity;

  /// True when the machine is idle and ready for a new trigger.
  bool get isIdle => _state == VisualState.idle;

  /// True when intensity is actively being held at peak (not yet decaying).
  bool get isHolding => _state == VisualState.hold;

  /// Request a trigger with [peakIntensity] in [0–1].
  ///
  /// When [VisualState.idle], always accepts.
  ///
  /// When already in [hold] or [decay], a **new** strong event can still fire:
  /// otherwise a second clap / beat while the first animation is finishing
  /// is silently dropped (felt as "nothing happens the second time").
  /// Retrigger when either the new peak is strong enough, or the previous
  /// pulse has already decayed below [retriggerBelowIntensity].
  ///
  /// [allowRetrigger]: when false, only [VisualState.idle] accepts a trigger
  /// (passed per call so hot reload never leaves a stale non-nullable field
  /// unreadable on cached effect instances).
  bool trigger(
    double peakIntensity, {
    bool allowRetrigger = true,
    double retriggerMinPeak = 0.42,
    double retriggerBelowIntensity = 0.38,
  }) {
    final clamped = peakIntensity.clamp(0.3, 1.0);
    if (_state == VisualState.idle) {
      // Reject weak triggers when the beat is untrusted.  Without this, room
      // noise / transient hi-hats / cough-and-chair-scrape fire visuals on
      // every random onset.  At high confidence the BeatClock pipeline has
      // already vetted the trigger so this gate is a no-op.
      if (_lastConfidence < _lowConfidenceCutoff && peakIntensity < 0.55) {
        return false;
      }
      _enterHold(clamped);
      return true;
    }
    if (allowRetrigger &&
        (_state == VisualState.hold || _state == VisualState.decay)) {
      if (clamped >= retriggerMinPeak || _intensity < retriggerBelowIntensity) {
        _enterHold(clamped);
        return true;
      }
    }
    return false;
  }

  void _enterHold(double clamped) {
    _state = VisualState.hold;
    _holdElapsedMs = 0.0;
    _intensity = clamped;
  }

  /// Advance the state machine by [deltaTimeMs] elapsed milliseconds.
  ///
  /// Call this every paint frame. Returns the current intensity [0–1].
  double advance(double deltaTimeMs) {
    switch (_state) {
      case VisualState.idle:
        break;

      case VisualState.hold:
        _holdElapsedMs += deltaTimeMs;
        if (_holdElapsedMs >= _minHoldMs) {
          _state = VisualState.decay;
        }
        break;

      case VisualState.decay:
        final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
        _intensity *= exp(-decayK * dt);
        if (_intensity < 0.02) {
          _intensity = 0.0;
          _state = VisualState.idle;
        }
        break;
    }
    return _intensity;
  }

  /// Reset to idle. Call from each effect's [reset()] method.
  void reset() {
    _state = VisualState.idle;
    _intensity = 0.0;
    _holdElapsedMs = 0.0;
    _minHoldMs = _defaultMinHoldMs;
  }
}

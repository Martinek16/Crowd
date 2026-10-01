import 'dart:math';
import 'dart:typed_data';
import '../common/models.dart' show EffectStyle;
import 'audio_context_tracker.dart';
import 'audio_features.dart';
import 'beat_clock.dart';
import 'beat_detector.dart';
import 'auto_gain.dart';
import 'effect_auto_selector.dart';
import 'music_gate.dart';
import 'pulse_detector.dart';
import 'venue_calibrator.dart';

export 'beat_clock.dart' show BeatConfidence;
export 'venue_calibrator.dart' show CalibrationSettings, VenueProfile;

/// Energy profile classification for the current audio.
enum EnergyProfile { calm, moderate, intense }

/// Enriched audio data produced by [AudioAnalyzer].
///
/// Contains both raw and processed audio features including
/// BPM detection, beat phase, auto-gain normalization, and
/// spectral analysis — everything effects need to react intelligently.
class AnalyzedAudio {
  /// Original raw audio features from native DSP.
  final AudioFeatures raw;

  /// Auto-gain normalized envelope (0–1).
  final double normalizedEnv;

  /// Auto-gain normalized onset (0–1).
  final double normalizedOnset;

  /// Auto-gain normalized RMS (0–1).
  final double normalizedRms;

  /// Detected BPM (0 = not yet detected).
  final double bpm;

  /// Confidence in BPM detection (0–1).
  final double bpmConfidence;

  /// Current position within the beat cycle (0–1).
  /// 0.0 = on the beat, 0.5 = halfway between beats.
  final double beatPhase;

  /// True when a beat is happening right now.
  final bool isBeat;

  /// Spectral centroid — brightness of the sound (0–1).
  /// Low = dark/bassy, High = bright/trebly.
  /// Now computed on raw FFT bins in native layer (much more accurate).
  final double spectralCentroid;

  /// Overall energy level (0–1).
  final double energyLevel;

  /// Classified energy profile.
  final EnergyProfile energyProfile;

  /// Current auto-gain factor.
  final double gainFactor;

  /// Number of onset timestamps in the IOI histogram buffer (0–24).
  /// Used by the debug overlay to show IOI detection progress.
  final int onsetBufferCount;

  /// Noise-floor-gated onset (0–1).
  ///
  /// Same as [normalizedOnset] but multiplied by the venue noise-floor
  /// gating mask so values below the ambient noise floor are suppressed.
  /// Effects should prefer this over [normalizedOnset] for fallback triggers
  /// to avoid false positives from crowd chatter and HVAC rumble.
  final double gatedOnset;

  /// Smooth tempo pulse derived purely from PLL beat phase — no onset dependency.
  ///
  /// Value: sin²(beatPhase × π) → 1.0 exactly on the beat, 0.0 halfway between beats.
  /// Zero when BPM is not yet established (bpmConfidence < 0.15).
  ///
  /// Unlike [isBeat] (a discrete event that can fire on noisy transients), this
  /// is a continuous 0–1 oscillator that follows the detected tempo even in loud
  /// or reverberant venues. Effects in noisy environments should prefer this
  /// over [isBeat] to drive tempo-locked animations without random flashing.
  final double phaseIntensity;

  // ── PulseDetector outputs ─────────────────────────────────────────────────

  /// Raw energy delta: normalizedRms − shortMovingAvg(normalizedRms, ~0.5s).
  /// Positive = audio is getting louder. Drives [isPulse] detection.
  final double energyDelta;

  /// Weighted pulse confidence 0–1 from [PulseDetector].
  /// Combines energy delta strength, spectral flux strength, and timing consistency.
  final double pulseConfidence;

  /// True when [PulseDetector] detected a confident pulse (dual-condition gate +
  /// anti-spam cleared). Use alongside [isBeat] for visual triggers.
  final bool isPulse;

  /// True when the fallback timer synthesises a pulse because no real pulse
  /// has arrived for >1 s. Intensity should be scaled by [energyLevel].
  final bool isFallbackPulse;

  /// Median inter-pulse interval from [PulseDetector] in milliseconds.
  /// Defaults to 500ms until at least two pulses have been seen.
  final double medianPulseIntervalMs;

  // ── Beat-aligned pulse filter ─────────────────────────────────────────────

  /// True when [isPulse] is detected AND it falls within the beat-alignment window.
  ///
  /// Unlike [isPulse] (which fires on any rhythmic transient), this is filtered
  /// by proximity to the predicted beat time so pre-beat and post-beat instruments
  /// do not trigger effects at the wrong moment.
  ///
  /// The alignment window narrows as [bpmConfidence] increases:
  ///   conf > 0.65 → ±85ms,  conf > 0.35 → ±130ms,  conf < 0.35 → ±220ms.
  ///
  /// Use [isOnBeatPulse] instead of [isPulse] in effects when BPM is established.
  final bool isOnBeatPulse;

  /// Milliseconds until the next predicted beat. 0.0 when BPM is unknown.
  /// 0.0 also means "a beat is happening right now".
  final double msToNextBeat;

  /// Flywheel clock confidence state — how reliably the continuous phase
  /// oscillator is locked to the music tempo.
  ///
  /// [BeatConfidence.locked]:    5+ consecutive confirmed beats, tight lock.
  /// [BeatConfidence.drifting]:  tracking with some missed beats or drift.
  /// [BeatConfidence.searching]: tempo lost, resetting aggressively.
  final BeatConfidence beatClockState;

  /// Flywheel clock phase (0–1). Advances continuously, even during breakdowns.
  /// Supplements [beatPhase] with hysteresis-filtered confidence states.
  final double flywheelPhase;

  /// Smoothed music-vs-speech confidence (0–1).
  ///
  /// 1.0 = strong sustained bass → clearly music; 0.0 = mid-band-dominant →
  /// likely speech or crowd chatter. Used internally to damp onset gating
  /// during non-music and exposed for effects that want to visually react.
  final double musicConfidence;

  /// Auto-picked [EffectStyle] recommendation based on current audio traits.
  ///
  /// Null until the selector has produced a stable recommendation. Consumers
  /// should treat null as "no preference — keep user's manual pick".
  /// Flash is never recommended automatically (intrusive torch/flash).
  final EffectStyle? recommendedEffect;

  /// Spectral + volume novelty score (0 ≈ steady, >0.13 usually = section change).
  /// Computed from dual-EMA deltas of [spectralCentroid] and [raw.rms].
  final double spectralNovelty;

  /// Onsets per second over the last ~4 s (rhythmic activity independent
  /// of whether a BPM lock exists). High = rhythmic music; near zero = ambient.
  final double onsetDensity;

  /// "Harmonic-percussive" proxy: ratio of slow-EMA onset to fast-EMA onset.
  /// Large (>1.3) → smooth/sustained (vocals, ambient, pads).
  /// Small (<0.7) → bursty (percussion-driven).
  final double hpr;

  /// Max − min RMS over the last ~10 s window. Indicates whether the song is
  /// dynamic (verse/chorus contrast) vs flat (tech-house groove).
  final double rmsDynamicRange;

  /// True when the signal has been steadily decaying below its long-term
  /// average for ~2.5 s — i.e. a fade-out or end-of-song.
  final bool fadingOut;

  /// True for exactly one frame when a transition event has been detected
  /// (novelty spike past threshold, respecting a 3 s cooldown).
  final bool transitionEvent;

  /// True for up to ~2 s after a transition event. While open, the effect
  /// selector is allowed to switch without waiting for the full hysteresis.
  final bool transitionWindowOpen;

  const AnalyzedAudio({
    required this.raw,
    required this.normalizedEnv,
    required this.normalizedOnset,
    required this.normalizedRms,
    required this.bpm,
    required this.bpmConfidence,
    required this.beatPhase,
    required this.isBeat,
    required this.spectralCentroid,
    required this.energyLevel,
    required this.energyProfile,
    required this.gainFactor,
    this.onsetBufferCount = 0,
    this.gatedOnset = 0.0,
    this.phaseIntensity = 0.0,
    this.energyDelta = 0.0,
    this.pulseConfidence = 0.0,
    this.isPulse = false,
    this.isFallbackPulse = false,
    this.medianPulseIntervalMs = 500.0,
    this.isOnBeatPulse = false,
    this.msToNextBeat = 0.0,
    this.beatClockState = BeatConfidence.searching,
    this.flywheelPhase = 0.0,
    this.musicConfidence = 0.5,
    this.recommendedEffect,
    this.spectralNovelty = 0.0,
    this.onsetDensity = 0.0,
    this.hpr = 1.0,
    this.rmsDynamicRange = 0.0,
    this.fadingOut = false,
    this.transitionEvent = false,
    this.transitionWindowOpen = false,
  });

  /// Silent/zero analyzed audio for initialization.
  factory AnalyzedAudio.zero() {
    return AnalyzedAudio(
      raw: AudioFeatures.zero(),
      normalizedEnv: 0,
      normalizedOnset: 0,
      normalizedRms: 0,
      bpm: 0,
      bpmConfidence: 0,
      beatPhase: 0,
      isBeat: false,
      spectralCentroid: 0.5,
      energyLevel: 0,
      energyProfile: EnergyProfile.calm,
      gainFactor: 1.0,
      onsetBufferCount: 0,
      phaseIntensity: 0.0,
    );
  }
}

/// Central audio analysis brain.
///
/// Combines [BeatDetector], [AutoGain], and [PulseDetector] with spectral
/// centroid and energy classification to produce [AnalyzedAudio] from raw
/// [AudioFeatures].
class AudioAnalyzer {
  final BeatDetector _beatDetector = BeatDetector();
  final AutoGain _autoGain = AutoGain();
  final PulseDetector _pulseDetector = PulseDetector();
  final VenueCalibrator _venueCalibrator = VenueCalibrator();
  final BeatClock _beatClock = BeatClock();
  final MusicGate _musicGate = MusicGate();
  final EffectAutoSelector _effectSelector = EffectAutoSelector();
  final AudioContextTracker _context = AudioContextTracker();

  // Previous beat phase — used to detect phase crossings (isBeat fallback).
  double _prevPhase = 0.0;

  // Energy level smoothing
  double _smoothEnergy = 0.0;

  // Spectral centroid smoothing (only used as fallback when native centroid unavailable)
  double _smoothCentroid = 0.5;

  // Hysteresis state for energy profile
  EnergyProfile _currentProfile = EnergyProfile.calm;

  // Rolling energy average — O(1) circular buffer (was O(n) List.removeAt + sum loop).
  // 1200 slots ≈ 30 seconds at 40 Hz.
  static const int _energyHistorySize = 1200;
  final Float64List _energyRing = Float64List(_energyHistorySize);
  int _energyRingHead = 0;
  int _energyRingCount = 0;
  double _rollingEnergySum = 0.0;
  double _rollingEnergyAvg = 0.2;

  // ── Fallback timer ────────────────────────────────────────────────────────
  // Tracks ms elapsed since the last confident pulse. When >1000ms, synthetic
  // fallback pulses fire at medianPulseIntervalMs (or 500ms default).
  int _msSinceLastPulse = 0;
  double _fallbackAccumulatorMs = 0.0;
  int _lastTimestampMs = 0;

  /// Process raw audio features and produce enriched analysis.
  AnalyzedAudio analyze(AudioFeatures features) {
    // 1. Auto-gain normalization
    final agResult = _autoGain.process(
      features.rms,
      features.peak,
      features.env,
      features.onset,
    );

    // 1b. Venue calibration — samples ambient noise for the first ~5 s and
    //     auto-tunes AutoGain target, onset sensitivity, and BPM decay base.
    //     Zero user interaction required: calibration runs silently on startup.
    if (_venueCalibrator.process(features.rms)) {
      _applyCalibration(_venueCalibrator.settings);
    }

    // 1c. Noise floor gate — smooth 0→1 ramp that suppresses onset signal
    //     below the ambient noise floor.  Reduces false BPM detections from
    //     sustained crowd chatter or HVAC rumble. Gate formula:
    //       mask = ((rms / noiseFloor) - 0.8) / 0.5   clamped [0, 1]
    //     Opens fully once signal is 1.3× the noise floor (~2 dB SNR).
    final nf = _venueCalibrator.settings.noiseFloor;
    final snr = features.rms / (nf + 0.001);
    final noiseFloorMask = ((snr - 0.8) / 0.5).clamp(0.0, 1.0);

    // 1d. Music gate — damps onset sensitivity when the signal is
    //     speech-dominant (mid-bands) rather than music (sustained bass).
    //     Combined with the noise-floor mask so speech in a quiet bar no
    //     longer triggers false beats.  Music → 1.0 (unchanged), speech → 0.5.
    final musicConf = _musicGate.process(features.bands, features.rms);
    final gatingMask = noiseFloorMask * (0.5 + 0.5 * musicConf);

    // 2. Beat detection — use native mel-weighted OSF when available (more accurate
    // than spectral flux: bass/kick weighted 4×, pink-noise treble decay, running-max
    // normalized). Fall back to sub-bass-boosted onset for older builds / simulator.
    final double onsetForDetector;
    if (features.nativeOsf != null) {
      // Native OSF is already mel-weighted and normalized; apply gating mask only.
      onsetForDetector = (features.nativeOsf! * gatingMask).clamp(0.0, 1.0);
    } else {
      // Fallback: reinforce onset with sub-bass energy (bands[0]).
      final subBassBoost = features.bands.isNotEmpty
          ? (features.bands[0] * 0.45).clamp(0.0, 0.5)
          : 0.0;
      onsetForDetector =
          ((agResult.normalizedOnset + subBassBoost) * gatingMask).clamp(0.0, 1.0);
    }
    _beatDetector.process(
      onsetForDetector,
      agResult.normalizedEnv,
      features.timestamp,
    );

    // 3. Spectral centroid — prefer native FFT-based, fallback to band estimation
    double centroid;
    if (features.spectralCentroid != null) {
      // Use native centroid (computed on raw FFT bins, much more accurate).
      // Smoothing rate adapts to signal activity:
      //   active audio  → fast follow (0.18) so timbre changes register quickly
      //   near silence  → gentle return to 0.5 (0.005) to avoid stale brightness
      // Using RMS delta magnitude avoids the asymmetric-lag issue that occurred
      // with a hard loud/silent threshold (0.2 vs 0.005).
      final rawCentroid = features.spectralCentroid!;
      final rmsDelta = (agResult.normalizedRms - 0.02).clamp(0.0, 1.0);
      final smoothRate = 0.005 + rmsDelta * 0.175; // 0.005 @ silence → 0.18 @ full signal
      if (agResult.normalizedRms > 0.02) {
        _smoothCentroid += (rawCentroid - _smoothCentroid) * smoothRate;
      } else {
        _smoothCentroid += (0.5 - _smoothCentroid) * 0.005;
      }
      centroid = _smoothCentroid;
    } else {
      // Fallback: estimate from 3+ bands
      centroid = _computeSpectralCentroidFallback(features.bands);
    }

    // 4. Energy level (smoothed mix of RMS and envelope)
    final rawEnergy =
        (agResult.normalizedRms * 0.6 + agResult.normalizedEnv * 0.4);
    if (rawEnergy > _smoothEnergy) {
      _smoothEnergy =
          _smoothEnergy * 0.75 + rawEnergy * 0.25; // Fast attack
    } else {
      _smoothEnergy =
          _smoothEnergy * 0.92 + rawEnergy * 0.08; // Gradual release
    }

    // 5. Update rolling energy average — O(1) circular buffer.
    // Subtract the slot we're about to overwrite, add the new value.
    if (_energyRingCount >= _energyHistorySize) {
      _rollingEnergySum -= _energyRing[_energyRingHead];
    } else {
      _energyRingCount++;
    }
    _energyRing[_energyRingHead] = _smoothEnergy;
    _rollingEnergySum += _smoothEnergy;
    _energyRingHead = (_energyRingHead + 1) % _energyHistorySize;
    if (_energyRingCount >= 40) {
      _rollingEnergyAvg = _rollingEnergySum / _energyRingCount;
    }

    // 6. Classify energy profile with hysteresis (relative thresholds)
    _currentProfile = _classifyEnergyWithHysteresis(_smoothEnergy);

    // ── Prefer native DSP tempo fields when available ─────────────────────────
    // Native resonant filter bank + PLL are more stable than Dart IOI histogram,
    // especially during musical breakdowns where no discrete onsets are present.
    // Threshold lowered from 0.25 → 0.12 so the native filter bank is preferred
    // ~2× earlier in a session, before the Dart IOI histogram has enough onsets.
    final nativeBpm = features.nativeTempoBpm;
    final nativeConf = features.nativeTempoConf;

    final double effectiveBpm;
    final double effectiveConf;
    if (nativeBpm != null && nativeConf != null && nativeConf > 0.12) {
      // Native confidence is usable — prefer resonant filter bank result.
      effectiveBpm = nativeBpm;
      effectiveConf = nativeConf;
    } else if (nativeBpm != null &&
        nativeConf != null &&
        _beatDetector.bpmConfidence > nativeConf) {
      // Dart IOI is more confident (e.g. early warmup); keep it.
      effectiveBpm = _beatDetector.bpm;
      effectiveConf = _beatDetector.bpmConfidence;
    } else {
      // Fallback: Dart IOI only.
      effectiveBpm = _beatDetector.bpm;
      effectiveConf = _beatDetector.bpmConfidence;
    }

    // PLL beat phase is continuous and never freezes — always prefer over IOI phase.
    final effectivePhase =
        features.nativeBeatPhase ?? _beatDetector.beatPhase;

    // ── Phase-crossing beat detection ──────────────────────────────────────────
    // When BPM is established, derive isBeat from the phase oscillator crossing 0
    // rather than from onset events. This decouples beat events from noisy
    // transients so loud venues with crowd chatter cannot trigger false flashes.
    //
    // Priority:
    //   1. nativeIsBeat (PLL hardware event)        — always used on device
    //   2. phaseCrossed (Dart phase wrap detection)  — when BPM conf ≥ 0.15
    //   3. _beatDetector.isBeat                      — last resort fallback
    // Note: BeatClock flywheel (computed below) provides beatClockState and
    // flywheelPhase for confidence-aware filtering in effects; it does not
    // override nativeIsBeat on device (nativeIsBeat is always non-null there).
    final phaseCrossed = _prevPhase > 0.75 && effectivePhase < 0.25;
    _prevPhase = effectivePhase;

    final effectiveIsBeat = features.nativeIsBeat ??
        (effectiveBpm > 0 && effectiveConf > 0.15
            ? phaseCrossed
            : _beatDetector.isBeat);

    // ── Phase intensity — smooth tempo oscillator, zero onset dependency ───────
    // cos²(phase × π): peaks at 1.0 exactly on the beat (phase=0), falls to
    // 0.0 at mid-cycle (phase=0.5). Provides effects with a noise-immune
    // continuous tempo pulse.
    final phaseIntensity = effectiveConf > 0.15 && effectiveBpm > 0
        ? pow(cos(effectivePhase * pi), 2).toDouble()
        : 0.0;

    // ── PulseDetector ─────────────────────────────────────────────────────────
    // Feed low-band-weighted energy (kick/bass focused) instead of flat RMS.
    // bands[0]=sub-bass(20-60Hz), [1]=bass(60-250Hz), [2]=low-mid(250-600Hz)
    // Weighting: 50% sub-bass, 30% bass, 20% low-mid → hi-hats barely register.
    final bands = features.bands;
    final lowBandEnergy = bands.length >= 3
        ? (bands[0] * 0.50 + bands[1] * 0.30 + bands[2] * 0.20).clamp(0.0, 1.0)
        : agResult.normalizedRms;

    // spectralFlux may be null on old builds / simulator — fall back to gatedOnset.
    final double fluxForDetector = features.spectralFlux != null
        ? features.spectralFlux!.clamp(0.0, 1.0)
        : (agResult.normalizedOnset * gatingMask).clamp(0.0, 1.0);

    final pulseResult = _pulseDetector.detect(
      lowBandEnergy,
      fluxForDetector,
      features.timestamp,
      beatPhase: effectivePhase,
      bpmConfidence: effectiveConf,
    );

    // ── Fallback timer ────────────────────────────────────────────────────────
    // Compute elapsed ms since last analyze() call (bounded to avoid huge jumps).
    final deltaMs = (_lastTimestampMs > 0)
        ? (features.timestamp - _lastTimestampMs).clamp(0, 200).toDouble()
        : 0.0;
    _lastTimestampMs = features.timestamp;

    if (pulseResult.isPulse) {
      _msSinceLastPulse = 0;
      _fallbackAccumulatorMs = 0.0;
    } else {
      _msSinceLastPulse += deltaMs.round();
    }

    bool isFallbackPulse = false;
    if (_msSinceLastPulse > 1000) {
      _fallbackAccumulatorMs += deltaMs;
      final interval =
          pulseResult.medianIntervalMs > 0 ? pulseResult.medianIntervalMs : 500.0;
      if (_fallbackAccumulatorMs >= interval) {
        isFallbackPulse = true;
        _fallbackAccumulatorMs -= interval;
      }
    } else {
      _fallbackAccumulatorMs = 0.0;
    }

    // ── BeatClock flywheel ────────────────────────────────────────────────────
    // Continuous phase oscillator with hysteresis-based confidence states.
    // Supplements the native PLL — provides stable beat confidence even when
    // native tempo confidence is still warming up.
    _beatClock.update(
      dtMs: deltaMs.clamp(1.0, 200.0),
      onsetStrength: features.nativeOsf ?? onsetForDetector,
      nativePhaseHint: features.nativeBeatPhase,
      nativeIsBeat: features.nativeIsBeat ?? false,
      ioiBpm: _beatDetector.bpm,
      ioisConf: _beatDetector.bpmConfidence,
      nowMs: features.timestamp,
    );

    // ── Beat-aligned pulse filter ─────────────────────────────────────────────
    // isOnBeatPulse: a pulse that lands within the beat-alignment window.
    // The window shrinks as confidence grows so only truly on-beat transients
    // pass through — pre/post-beat instruments are filtered out at the source.
    final beatIntervalCalc =
        effectiveBpm > 0 ? (60000.0 / effectiveBpm) : 0.0;
    final msToNextBeatCalc = beatIntervalCalc > 0
        ? ((1.0 - effectivePhase) * beatIntervalCalc)
        : 0.0;
    final msSinceBeatCalc = beatIntervalCalc > 0
        ? (effectivePhase * beatIntervalCalc)
        : 0.0;
    // Window: 85ms at high confidence, 130ms at medium, 220ms at low.
    final beatWindowMs = effectiveConf > 0.65
        ? 85.0
        : (effectiveConf > 0.35 ? 130.0 : 220.0);
    final isOnBeatPulse = pulseResult.isPulse &&
        (effectiveBpm == 0 ||
            msSinceBeatCalc < beatWindowMs ||
            msToNextBeatCalc < beatWindowMs * 0.65);

    // ── Musical context tracker ───────────────────────────────────────────────
    // Updates cheap higher-level signals (novelty, onset density, HPR, fade-out,
    // transition events). All O(1) per frame. Must run before the selector so
    // the selector can react to transition events on the same frame.
    _context.process(
      rms: features.rms,
      centroid: centroid.clamp(0.0, 1.0),
      normalizedOnset: agResult.normalizedOnset,
      dtMs: deltaMs,
    );

    // ── Effect auto-selector ──────────────────────────────────────────────────
    // Build an interim AnalyzedAudio view so the selector can read the fields
    // it needs.  The selector returns the currently recommended effect with
    // hysteresis applied, or simply keeps the last recommendation.
    final interim = AnalyzedAudio(
      raw: features,
      normalizedEnv: agResult.normalizedEnv,
      normalizedOnset: agResult.normalizedOnset,
      normalizedRms: agResult.normalizedRms,
      bpm: effectiveBpm,
      bpmConfidence: effectiveConf,
      beatPhase: effectivePhase,
      isBeat: effectiveIsBeat,
      spectralCentroid: centroid.clamp(0.0, 1.0),
      energyLevel: _smoothEnergy.clamp(0.0, 1.0),
      energyProfile: _currentProfile,
      gainFactor: agResult.gain,
      beatClockState: _beatClock.confidence,
      spectralNovelty: _context.spectralNovelty,
      onsetDensity: _context.onsetDensity,
      hpr: _context.hpr,
      rmsDynamicRange: _context.rmsDynamicRange,
      fadingOut: _context.fadingOut,
      transitionEvent: _context.transitionEventThisFrame,
      transitionWindowOpen: _context.transitionWindowOpen,
    );
    final recommended = _effectSelector.update(
      analyzed: interim,
      musicConfidence: musicConf,
      dtMs: deltaMs,
    );

    return AnalyzedAudio(
      raw: features,
      normalizedEnv: agResult.normalizedEnv,
      normalizedOnset: agResult.normalizedOnset,
      normalizedRms: agResult.normalizedRms,
      bpm: effectiveBpm,
      bpmConfidence: effectiveConf,
      beatPhase: effectivePhase,
      isBeat: effectiveIsBeat,
      spectralCentroid: centroid.clamp(0.0, 1.0),
      energyLevel: _smoothEnergy.clamp(0.0, 1.0),
      energyProfile: _currentProfile,
      gainFactor: agResult.gain,
      onsetBufferCount: _beatDetector.onsetBufferCount,
      gatedOnset: (agResult.normalizedOnset * gatingMask).clamp(0.0, 1.0),
      phaseIntensity: phaseIntensity,
      energyDelta: pulseResult.energyDelta,
      pulseConfidence: pulseResult.confidence,
      isPulse: pulseResult.isPulse,
      isFallbackPulse: isFallbackPulse,
      medianPulseIntervalMs: pulseResult.medianIntervalMs,
      isOnBeatPulse: isOnBeatPulse,
      msToNextBeat: msToNextBeatCalc,
      beatClockState: _beatClock.confidence,
      flywheelPhase: _beatClock.phase,
      musicConfidence: musicConf,
      recommendedEffect: recommended,
      spectralNovelty: _context.spectralNovelty,
      onsetDensity: _context.onsetDensity,
      hpr: _context.hpr,
      rmsDynamicRange: _context.rmsDynamicRange,
      fadingOut: _context.fadingOut,
      transitionEvent: _context.transitionEventThisFrame,
      transitionWindowOpen: _context.transitionWindowOpen,
    );
  }

  /// Pre-computed (i * step + step/2) coefficients for the standard 6-band layout.
  /// step = 1/6; values: 1/12, 3/12, 5/12, 7/12, 9/12, 11/12.
  static const List<double> _centroidCoeffs6 = [
    1.0 / 12.0,
    3.0 / 12.0,
    5.0 / 12.0,
    7.0 / 12.0,
    9.0 / 12.0,
    11.0 / 12.0,
  ];

  /// Fallback spectral centroid from band energies (when native centroid unavailable).
  double _computeSpectralCentroidFallback(List<double> bands) {
    if (bands.isEmpty) return 0.5;

    double total = 0;
    double weighted = 0;

    if (bands.length == 6) {
      for (int i = 0; i < 6; i++) {
        total += bands[i];
        weighted += bands[i] * _centroidCoeffs6[i];
      }
    } else {
      final step = 1.0 / bands.length;
      final halfStep = step / 2;
      for (int i = 0; i < bands.length; i++) {
        total += bands[i];
        weighted += bands[i] * (i * step + halfStep);
      }
    }

    if (total < 0.001) return 0.5;
    final raw = (weighted / total).clamp(0.0, 1.0);

    // Smooth
    if (total > 0.005) {
      _smoothCentroid += (raw - _smoothCentroid) * 0.15;
    } else {
      _smoothCentroid += (0.5 - _smoothCentroid) * 0.005;
    }
    return _smoothCentroid;
  }

  /// Classify energy with hysteresis using relative thresholds.
  /// Thresholds adapt to the 30-second rolling energy average.
  EnergyProfile _classifyEnergyWithHysteresis(double energy) {
    // Relative thresholds based on rolling average
    // This works correctly even when AutoGain is at extremes
    final avg = _rollingEnergyAvg.clamp(0.05, 0.8);
    final calmToModerate = avg * 0.8;
    final moderateToCalm = avg * 0.6; // hysteresis
    final moderateToIntense = avg * 1.8;
    final intenseToModerate = avg * 1.4; // hysteresis

    switch (_currentProfile) {
      case EnergyProfile.calm:
        if (energy >= calmToModerate) return EnergyProfile.moderate;
        return EnergyProfile.calm;

      case EnergyProfile.moderate:
        if (energy >= moderateToIntense) return EnergyProfile.intense;
        if (energy < moderateToCalm) return EnergyProfile.calm;
        return EnergyProfile.moderate;

      case EnergyProfile.intense:
        if (energy < intenseToModerate) return EnergyProfile.moderate;
        return EnergyProfile.intense;
    }
  }

  // ── Venue calibration API ──────────────────────────────────────────────────

  /// Calibration progress from 0.0 (started) to 1.0 (complete).
  double get calibrationProgress => _venueCalibrator.calibrationProgress;

  /// True once the 5-second ambient noise scan has finished.
  bool get isCalibrated => _venueCalibrator.isCalibrated;

  /// Detected venue loudness profile. Meaningful only after [isCalibrated].
  VenueProfile get venueProfile => _venueCalibrator.venueProfile;

  /// Calibrated settings (gain target, onset sensitivity, BPM decay, noise floor).
  /// Returns safe defaults before [isCalibrated].
  CalibrationSettings get calibrationSettings => _venueCalibrator.settings;

  /// Apply calibrated settings to AutoGain and BeatDetector.
  void _applyCalibration(CalibrationSettings s) {
    _autoGain.setTargetRms(s.gainTarget);
    _beatDetector.setSensitivity(s.onsetSensitivityMultiplier);
    _beatDetector.setBpmDecayBase(s.bpmDecayBase);
  }

  /// Seed the auto-effect selector with the user's last manual pick so the
  /// first recommendation doesn't jump away from it.
  void seedEffectSelector(EffectStyle style) {
    _effectSelector.setInitial(style);
  }

  /// Reset all state (e.g. when audio restarts).
  void reset() {
    _beatDetector.reset();
    _autoGain.reset();
    _pulseDetector.reset();
    _venueCalibrator.reset();
    _beatClock.reset();
    _musicGate.reset();
    _effectSelector.reset();
    _context.reset();
    _smoothEnergy = 0.0;
    _smoothCentroid = 0.5;
    _prevPhase = 0.0;
    _currentProfile = EnergyProfile.calm;
    _energyRing.fillRange(0, _energyHistorySize, 0.0);
    _energyRingHead = 0;
    _energyRingCount = 0;
    _rollingEnergySum = 0.0;
    _rollingEnergyAvg = 0.2;
    _msSinceLastPulse = 0;
    _fallbackAccumulatorMs = 0.0;
    _lastTimestampMs = 0;
  }
}

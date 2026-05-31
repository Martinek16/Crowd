import 'dart:math';
import 'dart:typed_data';
import 'audio_features.dart';
import 'beat_clock.dart';
import 'beat_detector.dart';
import 'auto_gain.dart';
import 'musical_section.dart' show MusicalSection, MusicalSectionDetector;
import 'pipeline_watchdog.dart';
import 'visual_boredom_detector.dart';

export 'visual_boredom_detector.dart' show RotateUrgency;
export 'pipeline_watchdog.dart' show WatchdogState;
import 'pulse_detector.dart';
import 'venue_calibrator.dart';

export 'beat_clock.dart' show BeatConfidence;
export 'musical_section.dart' show MusicalSection;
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

  /// Smoothed BPM velocity in BPM/second from [BeatClock].
  /// Positive = tempo accelerating, negative = slowing down.
  /// Zero when BPM is not established or BeatClock is in searching state.
  /// Useful for telemetry and improving [msToNextBeat] lookahead accuracy.
  final double bpmVelocity;

  /// Adaptive onset detection threshold at the time of this frame (0–1).
  /// Logged in beat_sample events — rises when venue is noisy, falls when quiet.
  /// A consistently high value (>0.5) means many real beats are being filtered out.
  final double onsetThreshold;

  /// Current bar counter from [BeatClock] (0 at session start / re-lock).
  final int barIndex;

  /// Beat position within the current bar, 0-indexed. 0 = downbeat.
  final int beatInBar;

  /// `true` on the frame we cross beat 0 of a new bar (downbeat).
  final bool isDownbeat;

  /// Coarse section classification (steady / buildup / drop / breakSection).
  final MusicalSection musicalSection;

  /// `true` on the exact frame the section transitioned to [MusicalSection.drop].
  /// Consumers (palette rotator, style auto-advance) should act once on the
  /// rising edge.
  final bool isDropEdge;

  /// Perceptually-compressed beat strength (0–1).
  ///
  /// Unlike [pulseConfidence] or raw energy, this is normalised against a
  /// running peak so weak beats in quiet passages still read as lively.
  /// On a confirmed beat event this value jumps to at least 0.55 (0.35 for
  /// pure fallback pulses) and decays exponentially between events with a
  /// ~220ms half-life. Use this as the primary driver for beat-reactive
  /// visuals that should never "freeze" during weak sections.
  final double beatIntensity;

  /// Liveness state of the analysis pipeline this frame.
  ///
  /// [WatchdogState.ok] is the normal case. [WatchdogState.suspicious]
  /// means the watchdog noticed something off (cooldown after a recent
  /// reset, or the native plugin briefly froze). [WatchdogState.recoveringSoftReset]
  /// means the analyzer just performed a soft-reset on this exact frame —
  /// effects should hold their current visual one beat to avoid a flash.
  final WatchdogState pipelineState;

  /// True on frames where the native audio plugin appears frozen (frame
  /// timestamps stopped advancing while wall-clock kept moving). The owner
  /// of the plugin handle should consider re-initialising it.
  final bool pluginFrozen;

  /// Phase 7 boredom-detector hint. The visual rotator should call
  /// [AudioAnalyzer.notifyVisualRotation] whenever it actually rotates so
  /// the detector's stale-state timers reset.
  final RotateUrgency visualRotateHint;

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
    this.bpmVelocity = 0.0,
    this.onsetThreshold = 0.0,
    this.barIndex = 0,
    this.beatInBar = 0,
    this.isDownbeat = false,
    this.musicalSection = MusicalSection.steady,
    this.isDropEdge = false,
    this.beatIntensity = 0.0,
    this.pipelineState = WatchdogState.ok,
    this.pluginFrozen = false,
    this.visualRotateHint = RotateUrgency.none,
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
  final MusicalSectionDetector _sectionDetector = MusicalSectionDetector();
  final PipelineWatchdog _watchdog = PipelineWatchdog();
  final VisualBoredomDetector _boredom = VisualBoredomDetector();

  /// Visual rotators must call this whenever they actually swap the visual
  /// so the boredom detector's stale-state timers reset.
  void notifyVisualRotation(int nowMs) => _boredom.notifyRotation(nowMs);

  /// Wire a callback that fires each time TransientGuard rejects an off-beat
  /// native PLL event. Lets callers (e.g. BetaTelemetryService) count guard
  /// activations without creating an audio→telemetry dependency.
  void setTransientGuardRejectCallback(void Function()? cb) {
    _beatClock.onTransientGuardReject = cb;
  }
  int _prevBeatInBar = 0;

  // Previous beat phase — used to detect phase crossings (isBeat fallback).
  double _prevPhase = 0.0;

  // Energy level smoothing
  double _smoothEnergy = 0.0;

  // ── Per-device sub-bass baseline (Phase 4) ───────────────────────────────
  // Some phone/earbud mics roll off below ~120 Hz, so bands[0] is chronically
  // small on them. We track the mean bands[0] / totalBandEnergy ratio over a
  // sliding window and, when it drops below a healthy baseline (~0.18), boost
  // the sub-bass weight in lowBandEnergy so kicks can still reach the
  // PulseDetector. The boost is continuous — no thresholded on/off flip.
  double _subBassRatioEma = 0.22; // typical healthy value on full-range mics
  static const double _subBassRatioAlpha = 0.004; // ~7s half-life at 30 Hz
  static const double _subBassHealthyBaseline = 0.18;

  // ── Perceptual beat intensity tracker (Phase 3) ──────────────────────────
  // Rolling peak of a composite "loudness of a hit" signal. Used to normalize
  // weak beats against recent peaks so visuals stay lively in quiet passages.
  // Attack is instant (max with current); release is slow so peaks linger for
  // several seconds. Half-life ≈ 4s.
  double _peakComposite = 0.0;
  double _peakReleasePerSec = 0.173; // ln(2)/4 ≈ 0.173/s
  // Current beatIntensity (0–1). Set on confirmed beat events, decays between.
  double _beatIntensity = 0.0;
  // Decay half-life between beats (ms). Chosen so visual ring-out remains
  // visible ~one full beat at 120 BPM (500ms period).
  double _beatIntensityHalfLifeMs = 220.0;
  // Floor applied to a confirmed real beat so weak kicks still feel present.
  double _beatIntensityFloor = 0.55;
  // Floor applied to fallback/synthetic beats (quieter by design).
  double _beatIntensityFallbackFloor = 0.35;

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

  // ── Saturation detection ──────────────────────────────────────────────────
  // AutoGain at its minimum (0.5) means the mic hardware is likely saturating.
  // Counted in consecutive frames so brief peaks don't trigger false reports.
  int _gainFloorFrames = 0;
  static const int _gainFloorSaturationFrames = 90; // ~3s at 30 Hz

  // ── Tunable analyzer parameters (remote configurable) ────────────────────
  double _ngKnee          = 0.8;   // SNR ratio where the gate starts to open
  double _ngSlope         = 0.5;   // SNR range over which the gate ramps to 1
  double _subBassBoost    = 0.45;  // fallback onset sub-bass multiplier
  double _energyAttack    = 0.25;  // rising energy smoothing
  double _energyRelease   = 0.08;  // falling energy smoothing
  double _beatConfMin     = 0.30;  // min conf for phase-crossing beat
  double _phaseIntConfMin = 0.15;  // min conf to emit phaseIntensity
  double _pulseWinHi      = 85.0;  // beat-alignment window at high conf (ms)
  double _pulseWinMid     = 130.0; // beat-alignment window at mid conf (ms)
  double _pulseWinLo      = 220.0; // beat-alignment window at low conf (ms)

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

    // 1b2. Saturation detection — if AutoGain is pinned at its minimum floor
    //      for ≥3 seconds, the microphone hardware is likely saturating.
    //      The gain getter returns the raw multiplier; _minGain = 0.5.
    if (agResult.gain <= 0.51) {
      _gainFloorFrames++;
    } else {
      _gainFloorFrames = 0;
    }

    // 1c. Noise floor gate — smooth 0→1 ramp that suppresses onset signal
    //     below the ambient noise floor.  Reduces false BPM detections from
    //     sustained crowd chatter or HVAC rumble. Gate formula:
    //       mask = ((rms / noiseFloor) - 0.8) / 0.5   clamped [0, 1]
    //     Opens fully once signal is 1.3× the noise floor (~2 dB SNR).
    //
    //     When calibration is unreliable (music was already playing during the
    //     5-second ambient scan), the recorded noiseFloor reflects music RMS,
    //     not ambient noise. Using it would clamp gatingMask to ~40% for the
    //     entire session, weakening beat detection. Fall back to a conservative
    //     ambient default (0.015) so the gate stays open during real audio.
    final nf = _venueCalibrator.isCalibrationReliable
        ? _venueCalibrator.settings.noiseFloor
        : 0.015;
    final snr = features.rms / (nf + 0.001);
    final gatingMask = ((snr - _ngKnee) / _ngSlope).clamp(0.0, 1.0);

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
          ? (features.bands[0] * _subBassBoost).clamp(0.0, 0.5)
          : 0.0;
      onsetForDetector =
          ((agResult.normalizedOnset + subBassBoost) * gatingMask).clamp(0.0, 1.0);
    }
    _beatDetector.process(
      onsetForDetector,
      agResult.normalizedEnv,
      features.timestamp,
      nativeBpmHint: features.nativeTempoBpm,
      nativeConfHint: features.nativeTempoConf,
      isSilent: gatingMask < 0.15,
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
          _smoothEnergy * (1.0 - _energyAttack) + rawEnergy * _energyAttack;
    } else {
      _smoothEnergy =
          _smoothEnergy * (1.0 - _energyRelease) + rawEnergy * _energyRelease;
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
    // Match [BeatClock]'s wrap band (≈0.90→0.15) so `isBeat` from phase does
    // not fire ~80 ms earlier than the flywheel — that skew caused perceived
    // lag / early swaps vs the kick when native PLL events were sparse.
    final phaseCrossed = _prevPhase >= 0.88 && effectivePhase < 0.18;
    _prevPhase = effectivePhase;

    // ── BeatClock flywheel (MOVED EARLIER) ────────────────────────────────────
    // Previously the flywheel was updated after effectiveIsBeat was computed,
    // so its fresh beat-fired signal could never participate in the isBeat
    // fallback chain. Updating it here lets the flywheel act as a live last-
    // resort source of rhythmic pulses during weak-beat passages / breakdowns.
    // [softPassage] still uses the previous-frame section + current smoothed
    // energy — unchanged semantics.
    // Cap the reported frame delta to 80ms (≈12.5 Hz). A gap larger than
    // that almost always means a dropped audio callback / GC pause; letting
    // it through would lurch the flywheel forward by up to a full beat and
    // compound the peak-decay/fallback math. Treat it as "advance by one
    // slow frame" rather than "advance by the entire gap".
    final rawDelta = (_lastTimestampMs > 0)
        ? (features.timestamp - _lastTimestampMs).toDouble()
        : 0.0;
    final deltaMs = rawDelta.clamp(0.0, 80.0);
    _lastTimestampMs = features.timestamp;

    final softPassage = _sectionDetector.state == MusicalSection.breakSection ||
        (_smoothEnergy < 0.17 &&
            _sectionDetector.state != MusicalSection.buildup &&
            _sectionDetector.state != MusicalSection.drop);

    // ── Spectral kick classifier ──────────────────────────────────────────────
    // Compute bass ratio = (sub-bass + bass) / total band energy.
    // Kick drums: bass-heavy → ratio 0.35–0.70.
    // Claps / applause: broadband or treble-heavy → ratio 0.05–0.25.
    // This weight is applied only to the onsetStrength seen by the locked-state
    // phase corrector; searching/drifting states remain unaffected so the clock
    // can still lock onto weaker or spectrally unusual rhythmic sources.
    //
    // Weight mapping (linear clamp):
    //   bassRatio < 0.18  →  weight 0.45  (likely clap — reduce correction)
    //   bassRatio = 0.30  →  weight 1.00  (clearly kick-like — full correction)
    //   bassRatio > 0.30  →  weight 1.00  (clamped)
    double spectralKickWeight = 1.0;
    final kickBands = features.bands;
    if (kickBands.length >= 6) {
      final bassE = kickBands[0] + kickBands[1];
      final totalE = bassE + kickBands[2] + kickBands[3] + kickBands[4] + kickBands[5];
      if (totalE > 0.002) {
        final bassRatio = bassE / totalE;
        // Clamp: below 0.18 = capped at 0.45 weight; above 0.30 = full weight.
        spectralKickWeight = ((bassRatio - 0.18) / 0.12 * 0.55 + 0.45).clamp(0.45, 1.0);
      }
    }

    // Section-aware threshold boost: during breaks, raise the locked-onset
    // threshold so sporadic off-beat transients (hand-claps, rimshots) are less
    // likely to perturb a well-established beat grid.
    final sectionThreshBoost = _sectionDetector.state == MusicalSection.breakSection
        ? 0.12   // break: harder to disturb the locked clock
        : _sectionDetector.state == MusicalSection.drop
        ? -0.05  // drop: slightly more sensitive on strong beats
        : 0.0;

    _beatClock.update(
      dtMs: deltaMs.clamp(1.0, 80.0),
      onsetStrength: features.nativeOsf ?? onsetForDetector,
      nativePhaseHint: features.nativeBeatPhase,
      nativeIsBeat: features.nativeIsBeat ?? false,
      ioiBpm: _beatDetector.bpm,
      ioisConf: _beatDetector.bpmConfidence,
      nowMs: features.timestamp,
      softPassage: softPassage,
      spectralKickWeight: spectralKickWeight,
      sectionThreshBoost: sectionThreshBoost,
      // Native resonant-filter tempo hints — used inside BeatClock to do
      // consensus voting against the IOI histogram (agree → boost blend,
      // strong disagreement → suppress). Safe to pass null; BeatClock
      // falls back to legacy IOI-only behaviour when either is missing.
      nativeBpm: features.nativeTempoBpm,
      nativeBpmConf: features.nativeTempoConf,
      // Sub-bass (20-60Hz) kick energy — used to learn which beat of the bar is
      // the musical downbeat so the bar counter anchors beat 0 to it.
      downbeatAccent: features.bands.isNotEmpty ? features.bands[0] : 0.0,
    );

    // When the flywheel still trusts the grid (not searching) and native PLL
    // phase exists, allow phase-crossing beats slightly below the usual conf
    // floor so soft passages do not fall through to IOI isBeat (often sparse).
    final relaxedConfFloor = (_beatClock.confidence != BeatConfidence.searching &&
            features.nativeBeatPhase != null &&
            effectiveBpm > 0)
        ? (_beatConfMin - 0.07).clamp(0.18, _beatConfMin)
        : _beatConfMin;

    // ── Unified timing confidence (v1.1.2) ──────────────────────────────────
    // Root cause of "basic effect swaps too often / too rarely / freezes":
    // the effects layer reads AnalyzedAudio.bpmConfidence, which historically
    // carried only the raw native PLL tempo confidence (~0.25-0.32 on real
    // devices) — below every effect gate threshold (0.62/0.40/0.28). The robust
    // BeatClock flywheel state already knows when the grid is locked, but that
    // certainty was never propagated to the effects. We fuse the two here so a
    // locked flywheel lifts confidence into the band the gates expect, while a
    // searching flywheel keeps it low. Internal beat-detection paths keep using
    // effectiveConf unchanged — this only affects the field effects consume.
    final double stateConf = _beatClock.confidence == BeatConfidence.locked
        ? 0.85
        : (_beatClock.confidence == BeatConfidence.drifting ? 0.55 : 0.20);
    final double unifiedConf =
        effectiveConf > stateConf ? effectiveConf : stateConf;

    // Fallback chain:
    //   1. Native PLL beat event (hardware-accurate when present).
    //   2. Dart phase-crossing when BPM conf passes the (relaxed) floor.
    //   3. BeatClock flywheel — fires on its own phase wrap and keeps the
    //      beat pulse alive through breakdowns / weak-beat passages where
    //      both native PLL and IOI have gone quiet. This directly addresses
    //      the "detection freezes for a few beats" reports.
    //   4. Legacy BeatDetector.isBeat — last resort for very early frames.
    bool effectiveIsBeat;
    if (features.nativeIsBeat != null) {
      effectiveIsBeat = features.nativeIsBeat!;
    } else if (effectiveBpm > 0 && effectiveConf > relaxedConfFloor) {
      effectiveIsBeat = phaseCrossed;
    } else if (_beatClock.bpm > 0 &&
        _beatClock.confidence != BeatConfidence.searching) {
      effectiveIsBeat = _beatClock.didBeatFire;
    } else {
      effectiveIsBeat = _beatDetector.isBeat;
    }

    // ── Phase intensity — smooth tempo oscillator, zero onset dependency ───────
    // cos²(phase × π): peaks at 1.0 exactly on the beat (phase=0), falls to
    // 0.0 at mid-cycle (phase=0.5). Provides effects with a noise-immune
    // continuous tempo pulse.
    final cosVal = cos(effectivePhase * pi);
    final phaseIntensity = effectiveConf > _phaseIntConfMin && effectiveBpm > 0
        ? cosVal * cosVal
        : 0.0;

    // ── PulseDetector ─────────────────────────────────────────────────────────
    // Feed low-band-weighted energy (kick/bass focused) instead of flat RMS.
    // bands[0]=sub-bass(20-60Hz), [1]=bass(60-250Hz), [2]=low-mid(250-600Hz)
    // Baseline weighting: 50/30/20. On devices whose sub-bass band is
    // chronically weak (phone mics, earbuds) the 0.50 weight under-represents
    // kicks; the Phase 4 compensation below boosts bands[0] up to ~0.70.
    final bands = features.bands;

    // Update per-device sub-bass ratio EMA. Skip frames with negligible
    // total energy so silence doesn't pull the baseline toward zero.
    if (bands.length >= 6) {
      var total = 0.0;
      for (int i = 0; i < bands.length; i++) {
        total += bands[i];
      }
      if (total > 0.02) {
        final inst = (bands[0] / total).clamp(0.0, 1.0);
        _subBassRatioEma = _subBassRatioEma * (1.0 - _subBassRatioAlpha) +
            inst * _subBassRatioAlpha;
      }
    }
    // Boost factor: 1.0 at the healthy baseline, grows up to 1.4× when the
    // device's sub-bass is only ~60% of healthy. Never below 1.0 so full-
    // range mics are left untouched.
    final subBassBoost = _subBassRatioEma < _subBassHealthyBaseline
        ? (1.0 + (_subBassHealthyBaseline - _subBassRatioEma) * 2.2)
            .clamp(1.0, 1.4)
        : 1.0;
    final wSub = (0.50 * subBassBoost).clamp(0.50, 0.70);
    final wBass = 0.30;
    final wLow = (1.0 - wSub - wBass).clamp(0.10, 0.20);

    final lowBandEnergy = bands.length >= 3
        ? (bands[0] * wSub + bands[1] * wBass + bands[2] * wLow)
            .clamp(0.0, 1.0)
        : agResult.normalizedRms;

    // spectralFlux may be null on old builds / simulator — fall back to gatedOnset.
    final double fluxForDetector = features.spectralFlux != null
        ? features.spectralFlux!.clamp(0.0, 1.0)
        : (agResult.normalizedOnset * gatingMask).clamp(0.0, 1.0);

    // Sub-bass dominance: kick/bass energy vs mid+high bands. Layered hi-hat
    // rolls push mid/high bands up without matching sub-bass, so a value <1
    // means the spectrum is cymbal-dominated and non-strong pulses should be
    // suppressed. Default 1.0 when the 6-band layout isn't available.
    double subBassDominance = 1.0;
    if (bands.length >= 6) {
      final lowE = bands[0] + bands[1] * 0.5;
      final upperE = bands[3] + bands[4] + bands[5];
      subBassDominance = upperE > 0.001
          ? (lowE / upperE).clamp(0.0, 4.0)
          : 2.0;
    }

    final pulseResult = _pulseDetector.detect(
      lowBandEnergy,
      fluxForDetector,
      features.timestamp,
      beatPhase: effectivePhase,
      bpmConfidence: effectiveConf,
      beatFlywheelLocked: _beatClock.confidence == BeatConfidence.locked,
      subBassDominance: subBassDominance,
      isSaturating: isSaturating,
    );

    // ── Fallback timer ────────────────────────────────────────────────────────
    // deltaMs & _beatClock.update have already been applied above (moved
    // earlier so the flywheel beat-fired signal can feed effectiveIsBeat).
    // Threshold lowered 1000 → 700 ms: on tracks with sparse transients the
    // old 1 s gap was long enough for a full visual freeze to be noticed
    // before synthetic pulses started. 700 ms still avoids retriggering
    // during normal silent gaps between pulses.
    if (pulseResult.isPulse) {
      _msSinceLastPulse = 0;
      _fallbackAccumulatorMs = 0.0;
    } else {
      _msSinceLastPulse += deltaMs.round();
    }

    bool isFallbackPulse = false;
    if (_msSinceLastPulse > 700) {
      _fallbackAccumulatorMs += deltaMs;
      // Prefer the flywheel's current beat period when it has a BPM lock —
      // that way fallback pulses track the music instead of the median of
      // recent pulses, which may be stale after a tempo change.
      final flywheelIntervalMs =
          _beatClock.bpm > 0 ? (60000.0 / _beatClock.bpm) : 0.0;
      final interval = flywheelIntervalMs > 0
          ? flywheelIntervalMs
          : (pulseResult.medianIntervalMs > 0
              ? pulseResult.medianIntervalMs
              : 500.0);
      if (_fallbackAccumulatorMs >= interval) {
        isFallbackPulse = true;
        _fallbackAccumulatorMs -= interval;
      }
    } else {
      _fallbackAccumulatorMs = 0.0;
    }

    // ── Beat-aligned pulse filter ─────────────────────────────────────────────
    // isOnBeatPulse: a pulse that lands within the beat-alignment window.
    // The window shrinks as confidence grows so only truly on-beat transients
    // pass through — pre/post-beat instruments are filtered out at the source.
    final beatIntervalCalc =
        effectiveBpm > 0 ? (60000.0 / effectiveBpm) : 0.0;

    // Velocity-adjusted lookahead: if BPM is drifting (e.g. DJ pitch-bend),
    // project the BPM forward by half the remaining beat interval so the
    // predicted next-beat time accounts for in-flight tempo change.
    // Correction is capped at ±8 BPM to avoid overcorrection on noisy frames.
    // Only applied when BeatClock has a reliable velocity reading (not searching).
    final bpmVel = _beatClock.bpmVelocity;
    final double msToNextBeatCalc;
    if (beatIntervalCalc <= 0) {
      msToNextBeatCalc = 0.0;
    } else {
      final timeToNextMs = (1.0 - effectivePhase) * beatIntervalCalc;
      if (_beatClock.confidence != BeatConfidence.searching &&
          bpmVel.abs() > 0.2) {
        // Project BPM at the midpoint of the remaining interval.
        final projectedBpm =
            (effectiveBpm + bpmVel * (timeToNextMs / 2000.0)).clamp(60.0, 220.0);
        final projectedInterval = 60000.0 / projectedBpm;
        msToNextBeatCalc = (1.0 - effectivePhase) * projectedInterval;
      } else {
        msToNextBeatCalc = timeToNextMs;
      }
    }
    final msSinceBeatCalc = beatIntervalCalc > 0
        ? (effectivePhase * beatIntervalCalc)
        : 0.0;
    // Beat-alignment window: tighter at high confidence, looser at low.
    final beatWindowMs = effectiveConf > 0.65
        ? _pulseWinHi
        : (effectiveConf > 0.35 ? _pulseWinMid : _pulseWinLo);
    final isOnBeatPulse = pulseResult.isPulse &&
        (effectiveBpm == 0 ||
            msSinceBeatCalc < beatWindowMs ||
            msToNextBeatCalc < beatWindowMs * 0.65);

    // Detect a downbeat edge so effects / palette rotators can react once.
    final currentBeatInBar = _beatClock.beatInBar;
    final isDownbeatEdge =
        effectiveIsBeat && currentBeatInBar == 0 && _prevBeatInBar != 0;
    _prevBeatInBar = currentBeatInBar;

    // ── Pipeline watchdog ─────────────────────────────────────────────────
    // Wall-clock for the watchdog: derived from features.timestamp so unit
    // tests (which feed synthetic monotonic timestamps) behave deterministically
    // without bringing DateTime.now() into the analyzer.
    final beatLocked = _beatClock.confidence == BeatConfidence.locked ||
        _beatClock.confidence == BeatConfidence.drifting;
    final verdict = _watchdog.tick(WatchdogInput(
      nowMs: features.timestamp,
      frameTimestampMs: features.timestamp,
      rms: agResult.normalizedRms,
      noiseGate: _ngKnee,
      bpmConfidence: _beatClock.confidence == BeatConfidence.locked
          ? 0.85
          : (_beatClock.confidence == BeatConfidence.drifting ? 0.55 : 0.2),
      msSinceLastPulse: _msSinceLastPulse,
      medianPulseIntervalMs: pulseResult.medianIntervalMs,
      beatClockLocked: beatLocked,
    ));
    if (verdict.softResetRequested) {
      // Targeted flush: histograms only. Slow-adapting EMAs (sub-bass
      // baseline, gain target) are preserved so we don't lose 30 s of
      // venue calibration on a single poisoned lock.
      _pulseDetector.reset();
      _msSinceLastPulse = 0;
      _fallbackAccumulatorMs = 0.0;
    }

    // ── Phase 3: perceptual beat intensity ────────────────────────────────
    // Normalise "how hard this hit feels" against the running peak so a weak
    // kick after a quiet passage still drives visuals. Composite = low-band
    // plus positive energy delta (both kick and flux-spike contributions).
    final composite = (lowBandEnergy * 0.6 +
            (pulseResult.energyDelta > 0 ? pulseResult.energyDelta : 0.0) *
                0.4)
        .clamp(0.0, 1.0);
    // Instant attack, slow release. Uses frame-accurate dt.
    final releaseFactor =
        exp(-_peakReleasePerSec * (deltaMs / 1000.0));
    _peakComposite = (_peakComposite * releaseFactor < composite)
        ? composite
        : _peakComposite * releaseFactor;
    // Event flag: confirmed rhythmic hit this frame.
    final hasBeatEvent =
        effectiveIsBeat || isOnBeatPulse || isFallbackPulse;
    if (hasBeatEvent) {
      final relative = _peakComposite > 0.01
          ? (composite / _peakComposite).clamp(0.0, 1.0)
          : 0.0;
      // Perceptual compression: exponent 0.45 boosts small relative values
      // (e.g. 0.15 raw → 0.43 perceived) while leaving 1.0 at 1.0.
      final perceived = pow(relative, 0.45).toDouble();
      // Higher floor for real beats so any confirmed hit is visually felt;
      // fallback-only frames get a lower floor so a truly silent gap still
      // reads as quiet-with-pulse rather than fake-loud.
      final floor = isFallbackPulse && !(effectiveIsBeat || isOnBeatPulse)
          ? _beatIntensityFallbackFloor
          : _beatIntensityFloor;
      final target = perceived < floor ? floor : perceived;
      if (target > _beatIntensity) {
        _beatIntensity = target.clamp(0.0, 1.0);
      } else {
        // Partial lift — blend toward the event value so back-to-back weak
        // hits don't stutter between floor and decay tail.
        _beatIntensity =
            (_beatIntensity * 0.5 + target * 0.5).clamp(0.0, 1.0);
      }
    } else if (_beatIntensity > 0.0) {
      // Exponential decay between events.
      final decay = exp(-ln2 * (deltaMs / _beatIntensityHalfLifeMs));
      _beatIntensity = (_beatIntensity * decay).clamp(0.0, 1.0);
      if (_beatIntensity < 0.002) _beatIntensity = 0.0;
    }

    // Build a provisional analyzed frame (with defaults for section fields)
    // and feed it to the section detector. The detector needs `energyLevel`
    // and the new barIndex, which are already set — it does not need the
    // `musicalSection` field to be populated.
    final provisional = AnalyzedAudio(
      raw: features,
      normalizedEnv: agResult.normalizedEnv,
      normalizedOnset: agResult.normalizedOnset,
      normalizedRms: agResult.normalizedRms,
      bpm: effectiveBpm,
      bpmConfidence: unifiedConf, // v1.1.2: fused native PLL + flywheel state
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
      bpmVelocity: _beatClock.bpmVelocity,
      onsetThreshold: _beatDetector.adaptiveOnsetThreshold,
      barIndex: _beatClock.barIndex,
      beatInBar: currentBeatInBar,
      isDownbeat: isDownbeatEdge,
      beatIntensity: _beatIntensity,
      pipelineState: verdict.state,
      pluginFrozen: verdict.pluginFrozen,
    );
    _sectionDetector.onAnalyzedAudio(provisional, features.timestamp);
    final isDrop = _sectionDetector.consumeDropEdge();

    // ── Visual boredom detector ──────────────────────────────────────────
    // Run after the section detector so the drop edge is final.
    final boredomVerdict = _boredom.tick(BoredomInput(
      nowMs: features.timestamp,
      beatIntensity: _beatIntensity,
      profile: _currentProfile,
      isDropEdge: isDrop,
    ));

    // Re-emit with the section fields populated.
    return AnalyzedAudio(
      raw: provisional.raw,
      normalizedEnv: provisional.normalizedEnv,
      normalizedOnset: provisional.normalizedOnset,
      normalizedRms: provisional.normalizedRms,
      bpm: provisional.bpm,
      bpmConfidence: provisional.bpmConfidence,
      beatPhase: provisional.beatPhase,
      isBeat: provisional.isBeat,
      spectralCentroid: provisional.spectralCentroid,
      energyLevel: provisional.energyLevel,
      energyProfile: provisional.energyProfile,
      gainFactor: provisional.gainFactor,
      onsetBufferCount: provisional.onsetBufferCount,
      gatedOnset: provisional.gatedOnset,
      phaseIntensity: provisional.phaseIntensity,
      energyDelta: provisional.energyDelta,
      pulseConfidence: provisional.pulseConfidence,
      isPulse: provisional.isPulse,
      isFallbackPulse: provisional.isFallbackPulse,
      medianPulseIntervalMs: provisional.medianPulseIntervalMs,
      isOnBeatPulse: provisional.isOnBeatPulse,
      msToNextBeat: provisional.msToNextBeat,
      beatClockState: provisional.beatClockState,
      flywheelPhase: provisional.flywheelPhase,
      bpmVelocity: provisional.bpmVelocity,
      onsetThreshold: provisional.onsetThreshold,
      barIndex: provisional.barIndex,
      beatInBar: provisional.beatInBar,
      isDownbeat: provisional.isDownbeat,
      musicalSection: _sectionDetector.state,
      isDropEdge: isDrop,
      beatIntensity: provisional.beatIntensity,
      pipelineState: provisional.pipelineState,
      pluginFrozen: provisional.pluginFrozen,
      visualRotateHint: boredomVerdict.urgency,
    );
  }

  /// True when AutoGain has been at its minimum floor for ≥3 consecutive seconds,
  /// indicating the microphone hardware is likely saturating (e.g. near a speaker).
  bool get isSaturating => _gainFloorFrames >= _gainFloorSaturationFrames;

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

  /// True when the calibration window captured actual ambient noise.
  /// False if music was already loud when calibration started.
  bool get isCalibrationReliable => _venueCalibrator.isCalibrationReliable;

  /// Apply calibrated settings to AutoGain and BeatDetector.
  /// Apply tuned DSP parameters fetched from [dsp_version_config] in Supabase.
  ///
  /// Only non-null fields are applied — null means "use hard-coded default".
  /// Call once after construction, before the first audio frame. Values are
  /// also fanned out to child DSP components (BeatClock, PulseDetector,
  /// AutoGain) and registered in [DspParams] so learners can nudge them.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    // BeatDetector
    final threshBase = (cfg['thresh_base'] as num?)?.toDouble();
    if (threshBase != null) _beatDetector.setBaseThreshold(threshBase);

    final decayDefault = (cfg['bpm_decay_default'] as num?)?.toDouble();
    if (decayDefault != null) _beatDetector.setBpmDecayBase(decayDefault);

    final snapWin = (cfg['phase_snap_win'] as num?)?.toDouble();
    if (snapWin != null) _beatDetector.setPhaseSnapWindow(snapWin);

    final phaseCorr = (cfg['phase_correction'] as num?)?.toDouble();
    if (phaseCorr != null) _beatDetector.setPhaseCorrection(phaseCorr);

    final maxMissed = (cfg['bpm_max_missed'] as num?)?.toInt();
    if (maxMissed != null) _beatDetector.setMaxMissedBeats(maxMissed);

    // AudioAnalyzer-level parameters
    _ngKnee          = (cfg['aa_ng_knee']         as num?)?.toDouble() ?? _ngKnee;
    _ngSlope         = (cfg['aa_ng_slope']        as num?)?.toDouble() ?? _ngSlope;
    _subBassBoost    = (cfg['aa_sub_bass_boost']  as num?)?.toDouble() ?? _subBassBoost;
    _energyAttack    = (cfg['aa_energy_attack']   as num?)?.toDouble() ?? _energyAttack;
    _energyRelease   = (cfg['aa_energy_release']  as num?)?.toDouble() ?? _energyRelease;
    _beatConfMin     = (cfg['aa_beat_conf_min']   as num?)?.toDouble() ?? _beatConfMin;
    _phaseIntConfMin = (cfg['aa_phase_int_conf']  as num?)?.toDouble() ?? _phaseIntConfMin;
    _pulseWinHi      = (cfg['aa_pulse_win_hi']    as num?)?.toDouble() ?? _pulseWinHi;
    _pulseWinMid     = (cfg['aa_pulse_win_mid']   as num?)?.toDouble() ?? _pulseWinMid;
    _pulseWinLo      = (cfg['aa_pulse_win_lo']    as num?)?.toDouble() ?? _pulseWinLo;
    _beatIntensityFloor         = (cfg['aa_beat_intensity_floor']          as num?)?.toDouble() ?? _beatIntensityFloor;
    _beatIntensityFallbackFloor = (cfg['aa_beat_intensity_fallback_floor'] as num?)?.toDouble() ?? _beatIntensityFallbackFloor;
    _beatIntensityHalfLifeMs    = (cfg['aa_beat_intensity_halflife_ms']    as num?)?.toDouble() ?? _beatIntensityHalfLifeMs;
    _peakReleasePerSec          = (cfg['aa_peak_release_per_sec']          as num?)?.toDouble() ?? _peakReleasePerSec;

    // Fan out to child DSP components.
    _beatClock.applyRemoteConfig(cfg);
    _pulseDetector.applyRemoteConfig(cfg);
    _autoGain.applyRemoteConfig(cfg);
  }

  void _applyCalibration(CalibrationSettings s) {
    _autoGain.setTargetRms(s.gainTarget);
    _beatDetector.setSensitivity(s.onsetSensitivityMultiplier);
    _beatDetector.setBpmDecayBase(s.bpmDecayBase);
  }

  /// Reset all state (e.g. when audio restarts).
  void reset() {
    _beatDetector.reset();
    _autoGain.reset();
    _pulseDetector.reset();
    _venueCalibrator.reset();
    _beatClock.reset();
    _sectionDetector.reset();
    _prevBeatInBar = 0;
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
    _gainFloorFrames = 0;
    _peakComposite = 0.0;
    _beatIntensity = 0.0;
    _watchdog.reset();
    _boredom.reset();
  }
}

import 'gap_bridge.dart';
import 'gap_tempo_hold.dart';
import 'dart:math';
import 'dart:typed_data';
import '../core/dsp_params.dart' show cfgDouble;
import 'audio_features.dart';
import 'beat_clock.dart';
import 'beat_detector.dart';
import 'auto_gain.dart';
import 'musical_section.dart' show MusicalSection, MusicalSectionDetector;
import 'pipeline_watchdog.dart';
import 'visual_boredom_detector.dart';

export 'visual_boredom_detector.dart' show RotateUrgency;
export 'pipeline_watchdog.dart' show WatchdogState;
import 'clarity_estimator.dart';
import 'degradation_index.dart';
import 'device_threshold_normalizer.dart';
import 'half_tempo_guard.dart';
import 'attack_detector.dart';
import 'beat_explanation.dart';
import 'beat_ml_tracker.dart';
import 'buildup_drop_detector.dart';
import 'harmonic_change_gate.dart';
import 'hypermeter_tracker.dart';
import 'master_clock_feed.dart';
import 'single_master_clock.dart';
import 'structure_classifier.dart';
import 'unified_musical_state.dart';
import 'pulse_periodicity.dart';
import 'tempo_consensus.dart';
import 'tempo_support_gate.dart';
import 'tempo_jump_hold.dart';
import 'tempo_range_fold.dart';
import 'tempo_dwell.dart';
import 'octave_release.dart';
import 'bank_veto.dart';
import 'beat_presence.dart';
import 'bp_tempo_hold.dart';
import 'native_octave_guard.dart';
import 'no_sub_bass.dart';
import 'noise_floor_gate.dart';
import 'pulse_detector.dart';
import 'tempo_floor_guard.dart';
import 'venue_calibrator.dart';
import 'acoustic_clipping_reconstructor.dart';
import 'muffled_mic_compensator.dart';
import 'vocal_scream_gate.dart';
import 'drop_recovery.dart';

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

  /// Beats per bar from [BeatClock] (3–8, default 4). Lets consumers compute
  /// the next beat's bar position for bar-anchored stride/cadence decisions.
  final int beatsPerBar;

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

  /// Continuous clarity of the beat this frame (0..1) from [ClarityEstimator].
  /// High = loud + tempo-confident. Gates the low-confidence swap behaviour.
  final double clarity;

  /// Trust in the inherited tempo grid (0..1). High shortly after a lock,
  /// decays over time. Enables grid-driven swaps through soft passages.
  final double gridTrust;

  /// Device-normalized OSF trigger this frame (>= absolute floor).
  final double osfTrigger;

  /// Device-normalized sub-bass trigger this frame (>= absolute floor).
  final double subBassTrigger;

  // ── SNR-gate observability (Phase 0 instrumentation, no behavior change) ──
  // These mirror the internal gate chain so telemetry can bucket gate health
  // by loudness. WHY: the quiet-music "doesn't move" bug is an SNR-discrimination
  // problem — we need to see snr/mask/noiseFloor vs. rms dB in the field before
  // changing the gate. Purely observational; nothing here feeds back into DSP.

  /// Signal-to-noise ratio driving the gate this frame: rms / (noiseFloor+eps).
  final double gateSnr;

  /// The 0–1 gating mask applied to the onset this frame (0 = fully suppressed).
  final double gatingMask;

  /// Noise-floor estimate used by the gate this frame (post adapt/fallback).
  final double gateNoiseFloor;

  /// Margin of snr above the gate knee this frame (snr − knee). Negative = below
  /// the knee (onset fully suppressed).
  final double gateKneeMargin;

  /// Acoustic degradation index (0 = close/sharp, 1 = far/smeared) from
  /// [DegradationIndex]. Hard 0.0 while dgi_enabled is off — downstream
  /// consumers apply `threshold · (1 − relief · index)` so 0 is a no-op.
  final double degradationIndex;

  // ── Tempo-source observability (2026-07-29, telemetry only) ──────────────
  // Field sessions park the grid at the BPM clamp (~190) for whole sessions
  // while reporting an EXCELLENT lock, which reads on screen as rushing. Two
  // estimators can commit that octave — the native resonator bank and the
  // Dart IOI histogram — and the uploaded telemetry could not tell them
  // apart, so the octave could only be guessed at. These two fields close
  // that gap. Purely observational: nothing downstream reads them.

  /// True when the BPM source arbiter is currently using the NATIVE resonant
  /// filter bank; false when it fell back to the Dart IOI histogram.
  final bool bpmSourceIsNative;

  /// The Dart IOI histogram's own BPM this frame, regardless of which source
  /// the arbiter picked. Comparing it against [bpm] shows which estimator
  /// carries an octave error.
  final double dartBpm;

  /// The Dart IOI detector's own beat phase (0 = its beat) — the onset-led
  /// phase that exists before any clock locks (`fast_start`, 2026-09-26).
  final double dartBeatPhase;

  /// NativeOctaveGuard's latch this frame. It is the one arbiter exit that
  /// ignores confidence entirely, so a session can refuse the native source
  /// while its confidence is the best of the evening — which is exactly what
  /// session bdc246db (2026-09-22) did, at conf_raw 0.249 and src_nat 0.025.
  /// Without this bit the refusal is invisible in telemetry.
  final bool nativeOctaveSuspect;

  /// Which test latched the guard: `jit`, `x2`, `x15`, `any` or `high`.
  /// Empty while it has never latched.
  final String nativeOctaveReason;

  /// The native filter bank's tempo this frame whether or not the arbiter is
  /// using it. 0 when native reports nothing.
  final double nativeBpmRaw;

  /// RAW tempo-estimator confidence for this frame — the arbiter's winning
  /// source (native PLL or Dart IOI), before the flywheel state is fused in.
  ///
  /// [bpmConfidence] is deliberately NOT this value: it is
  /// `max(rawConf, {locked 0.85, drifting 0.55, searching 0.20})`, so every
  /// threshold between 0.20 and 0.55 placed on it only asks "is the clock not
  /// searching?" and every threshold between 0.55 and 0.85 only asks "is it
  /// locked?". Consumers that want to know how well the TEMPO is actually
  /// measured (rather than how the state machine feels) must read this.
  final int beatSerial;
  final double liveConf;

  /// The gated onset in the SAME domain the onset detector adapts in —
  /// `nativeOsf * gatingMask` when native OSF exists, else the sub-bass-boosted
  /// fallback. This is literally the value [onsetThreshold] is learned from.
  ///
  /// [gatedOnset] is a DIFFERENT signal: AutoGain-normalized `features.onset`
  /// times the same mask. Comparing that one against [onsetThreshold] compares
  /// two unrelated scales — see `se_onset_domain_fix`.
  final double gatedOsf;

  /// Beats per accent group as measured by [AccentProfile] — how many beats
  /// pass between two hits of the main drum. 0 = no verdict, the consumer must
  /// fall back to its own cadence rule.
  final int accentCycle;

  /// Position of THIS frame's beat inside the accent group: 0 = the accent beat
  /// itself. -1 while [accentCycle] is 0.
  final int accentPhase;

  /// Loudest accent slot over the mean of all slots. 1.0 = flat, no pattern.
  /// Reported even when no verdict was adopted, so telemetry can see how close
  /// the material came to one.
  final double accentContrast;

  /// True when on-device BeatML is active and driving tempo/phase.
  final bool bmlActive;

  /// The beat model's reading as it came (0 = none): tempo not folded into
  /// the allowed range.
  final double modelRawBpm;
  final double modelRawConf;

  /// issue-147: grows when the gap bridge puts the beat grid down anew.
  final int gridAnchor;

  /// True during a short pre-drop breath / micro-silence detected by
  /// [BuildupDropDetector] (`bdd_enabled`). Always false when dark-launched off.
  final bool isPreDropBreath;

  /// Unified Phase 1 musical state snapshot (`ums_enabled`, issue-145).
  final UnifiedMusicalState? unifiedState;

  /// True on the frame `SingleMasterClock.screenPhase` crossed a beat.
  final bool smcScreenBeatEdge;

  /// True on the frame `SingleMasterClock.torchPhase` crossed a beat.
  final bool smcTorchBeatEdge;

  /// Fractional `SingleMasterClock.torchPhase` in `[0, 1)`.
  final double smcTorchPhase;

  /// True when `SingleMasterClock` (`smc_enabled`) is active and initialized.
  final bool smcActive;

  /// The master clock has a beat to show; [smcHold]: sound but no beat yet at
  /// the start, the first colour stands.
  final bool smcLocked;

  /// The master clock heard its beat lately and there is sound. A noise gate
  /// that learns the level takes even, quiet music for the room (audit 190: a
  /// show stood for 15 s); with this it stays open.
  bool get smcHeard => smcLocked && bpmConfidence >= 0.85 && raw.rms >= 0.005;
  final bool smcHold;

  /// The first beat of the bar ([beatInBar] 0) is certain.
  final bool smcBarSure;

  /// Number of the last beat the screen / the torch is due to have shown, and
  /// how long before the heard beat (ms) each of them fires.
  final int smcScreenBeat;
  final int smcTorchBeat;
  final double smcScreenLeadMs;
  final double smcTorchLeadMs;

  /// True on the frame `HarmonicChangeGate` (`hcg_enabled`) fires a calm chord
  /// crossfade (`xi > max(0.28, mu + 1.8*sigma)` and `chromaEntropy <= 0.88`).
  final bool isHarmonicChangeEdge;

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
    this.beatsPerBar = 4,
    this.isDownbeat = false,
    this.musicalSection = MusicalSection.steady,
    this.isDropEdge = false,
    this.beatIntensity = 0.0,
    this.pipelineState = WatchdogState.ok,
    this.pluginFrozen = false,
    this.visualRotateHint = RotateUrgency.none,
    this.clarity = 0.0,
    this.gridTrust = 0.0,
    this.osfTrigger = 0.78,
    this.subBassTrigger = 0.30,
    this.gateSnr = 0.0,
    this.gatingMask = 0.0,
    this.gateNoiseFloor = 0.0,
    this.gateKneeMargin = 0.0,
    this.degradationIndex = 0.0,
    this.bpmSourceIsNative = false,
    this.dartBpm = 0.0,
    this.dartBeatPhase = 0.0,
    this.nativeOctaveSuspect = false,
    this.nativeOctaveReason = '',
    this.nativeBpmRaw = 0.0,
    this.beatSerial = 0,
    this.liveConf = 0.0,
    this.gatedOsf = 0.0,
    this.accentCycle = 0,
    this.accentPhase = -1,
    this.accentContrast = 0.0,
    this.bmlActive = false,
    this.modelRawBpm = 0,
    this.modelRawConf = 0,
    this.gridAnchor = 0,
    this.isPreDropBreath = false,
    this.unifiedState,
    this.smcScreenBeatEdge = false,
    this.smcTorchBeatEdge = false,
    this.smcTorchPhase = 0.0,
    this.smcActive = false,
    this.smcLocked = false,
    this.smcHold = false,
    this.smcBarSure = false,
    this.smcScreenBeat = 0,
    this.smcTorchBeat = 0,
    this.smcScreenLeadMs = 0.0,
    this.smcTorchLeadMs = 0.0,
    this.isHarmonicChangeEdge = false,
  });

  AnalyzedAudio copyWith({
    AudioFeatures? raw,
    double? normalizedEnv,
    double? normalizedOnset,
    double? normalizedRms,
    double? bpm,
    double? bpmConfidence,
    double? beatPhase,
    bool? isBeat,
    double? spectralCentroid,
    double? energyLevel,
    EnergyProfile? energyProfile,
    double? gainFactor,
    int? onsetBufferCount,
    double? gatedOnset,
    double? phaseIntensity,
    double? energyDelta,
    double? pulseConfidence,
    bool? isPulse,
    bool? isFallbackPulse,
    double? medianPulseIntervalMs,
    bool? isOnBeatPulse,
    double? msToNextBeat,
    BeatConfidence? beatClockState,
    double? flywheelPhase,
    double? bpmVelocity,
    double? onsetThreshold,
    int? barIndex,
    int? beatInBar,
    int? beatsPerBar,
    bool? isDownbeat,
    MusicalSection? musicalSection,
    bool? isDropEdge,
    double? beatIntensity,
    WatchdogState? pipelineState,
    bool? pluginFrozen,
    RotateUrgency? visualRotateHint,
    double? clarity,
    double? gridTrust,
    double? osfTrigger,
    double? subBassTrigger,
    double? gateSnr,
    double? gatingMask,
    double? gateNoiseFloor,
    double? gateKneeMargin,
    double? degradationIndex,
    bool? bpmSourceIsNative,
    double? dartBpm,
    double? dartBeatPhase,
    bool? nativeOctaveSuspect,
    String? nativeOctaveReason,
    double? nativeBpmRaw,
    int? beatSerial,
    double? liveConf,
    int? accentCycle,
    int? accentPhase,
    double? accentContrast,
    double? gatedOsf,
    bool? bmlActive,
    bool? isPreDropBreath,
    UnifiedMusicalState? unifiedState,
    bool? smcScreenBeatEdge,
    bool? smcTorchBeatEdge,
    double? smcTorchPhase,
    bool? smcActive,
    bool? smcLocked,
    bool? smcHold,
    bool? isHarmonicChangeEdge,
  }) => AnalyzedAudio(
    raw: raw ?? this.raw,
    normalizedEnv: normalizedEnv ?? this.normalizedEnv,
    normalizedOnset: normalizedOnset ?? this.normalizedOnset,
    normalizedRms: normalizedRms ?? this.normalizedRms,
    bpm: bpm ?? this.bpm,
    bpmConfidence: bpmConfidence ?? this.bpmConfidence,
    beatPhase: beatPhase ?? this.beatPhase,
    isBeat: isBeat ?? this.isBeat,
    spectralCentroid: spectralCentroid ?? this.spectralCentroid,
    energyLevel: energyLevel ?? this.energyLevel,
    energyProfile: energyProfile ?? this.energyProfile,
    gainFactor: gainFactor ?? this.gainFactor,
    onsetBufferCount: onsetBufferCount ?? this.onsetBufferCount,
    gatedOnset: gatedOnset ?? this.gatedOnset,
    phaseIntensity: phaseIntensity ?? this.phaseIntensity,
    energyDelta: energyDelta ?? this.energyDelta,
    pulseConfidence: pulseConfidence ?? this.pulseConfidence,
    isPulse: isPulse ?? this.isPulse,
    isFallbackPulse: isFallbackPulse ?? this.isFallbackPulse,
    medianPulseIntervalMs: medianPulseIntervalMs ?? this.medianPulseIntervalMs,
    isOnBeatPulse: isOnBeatPulse ?? this.isOnBeatPulse,
    msToNextBeat: msToNextBeat ?? this.msToNextBeat,
    beatClockState: beatClockState ?? this.beatClockState,
    flywheelPhase: flywheelPhase ?? this.flywheelPhase,
    bpmVelocity: bpmVelocity ?? this.bpmVelocity,
    onsetThreshold: onsetThreshold ?? this.onsetThreshold,
    barIndex: barIndex ?? this.barIndex,
    beatInBar: beatInBar ?? this.beatInBar,
    beatsPerBar: beatsPerBar ?? this.beatsPerBar,
    isDownbeat: isDownbeat ?? this.isDownbeat,
    musicalSection: musicalSection ?? this.musicalSection,
    isDropEdge: isDropEdge ?? this.isDropEdge,
    beatIntensity: beatIntensity ?? this.beatIntensity,
    pipelineState: pipelineState ?? this.pipelineState,
    pluginFrozen: pluginFrozen ?? this.pluginFrozen,
    visualRotateHint: visualRotateHint ?? this.visualRotateHint,
    clarity: clarity ?? this.clarity,
    gridTrust: gridTrust ?? this.gridTrust,
    osfTrigger: osfTrigger ?? this.osfTrigger,
    subBassTrigger: subBassTrigger ?? this.subBassTrigger,
    gateSnr: gateSnr ?? this.gateSnr,
    gatingMask: gatingMask ?? this.gatingMask,
    gateNoiseFloor: gateNoiseFloor ?? this.gateNoiseFloor,
    gateKneeMargin: gateKneeMargin ?? this.gateKneeMargin,
    degradationIndex: degradationIndex ?? this.degradationIndex,
    bpmSourceIsNative: bpmSourceIsNative ?? this.bpmSourceIsNative,
    dartBpm: dartBpm ?? this.dartBpm,
    dartBeatPhase: dartBeatPhase ?? this.dartBeatPhase,
    nativeOctaveSuspect: nativeOctaveSuspect ?? this.nativeOctaveSuspect,
    nativeOctaveReason: nativeOctaveReason ?? this.nativeOctaveReason,
    nativeBpmRaw: nativeBpmRaw ?? this.nativeBpmRaw,
    beatSerial: beatSerial ?? this.beatSerial,
    liveConf: liveConf ?? this.liveConf,
    accentCycle: accentCycle ?? this.accentCycle,
    accentPhase: accentPhase ?? this.accentPhase,
    accentContrast: accentContrast ?? this.accentContrast,
    gatedOsf: gatedOsf ?? this.gatedOsf,
    bmlActive: bmlActive ?? this.bmlActive,
    modelRawBpm: modelRawBpm,
    modelRawConf: modelRawConf,
      gridAnchor: gridAnchor,
    isPreDropBreath: isPreDropBreath ?? this.isPreDropBreath,
    unifiedState: unifiedState ?? this.unifiedState,
    smcScreenBeatEdge: smcScreenBeatEdge ?? this.smcScreenBeatEdge,
    smcTorchBeatEdge: smcTorchBeatEdge ?? this.smcTorchBeatEdge,
    smcTorchPhase: smcTorchPhase ?? this.smcTorchPhase,
    smcActive: smcActive ?? this.smcActive,
    smcLocked: smcLocked ?? this.smcLocked,
    smcHold: smcHold ?? this.smcHold,
    smcBarSure: smcBarSure,
    smcScreenBeat: smcScreenBeat,
    smcTorchBeat: smcTorchBeat,
    smcScreenLeadMs: smcScreenLeadMs,
    smcTorchLeadMs: smcTorchLeadMs,
    isHarmonicChangeEdge: isHarmonicChangeEdge ?? this.isHarmonicChangeEdge,
  );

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

/// Pure decision for the tempo dwell guard's fast path: true when a >=25 %
/// tempo change may propagate immediately instead of having to persist ~2.5 s.
///
/// The shipped 0.45 bar was calibrated against the NATIVE PLL, whose windowed
/// confidence EMA lives at 0.14-0.29 — so on that source the bypass was the
/// exception. It is now the rule. Session 3dda6199 (1.5.0, 23 min) ran at
/// `src_nat` 0.125, i.e. the Dart IOI detector was the tempo source, and its
/// confidence plateaus at 0.85 while locked. The EMA therefore sits far above
/// 0.45 for the whole session and every large change waves straight through:
/// 17 bypasses against 1 proper commit, and 32 logged `bpm_jump` events at an
/// average confidence of 0.81.
///
/// The jumps are not an octave problem — 0 of 32 were near 2.0 and only 10 near
/// 1.5; 19 sat between 1.15 and 1.40, a non-harmonic re-pick of the tempo that
/// no octave machinery can fold. The guard that exists for exactly this was
/// simply never closed.
///
/// Raising [bypassConf] above the detector's plateau restores the dwell for the
/// Dart source. Cost: a genuine song change needs ~2.5 s to propagate instead
/// of one frame.
bool dwellBypassesDwell({
  required double confEma,
  required double bypassConf,
}) =>
    confEma >= bypassConf;

/// Central audio analysis brain.
///
/// Combines [BeatDetector], [AutoGain], and [PulseDetector] with spectral
/// centroid and energy classification to produce [AnalyzedAudio] from raw
/// [AudioFeatures].
class AudioAnalyzer {
  bool _unifiedClock = false;
  bool _dropBandCombo = false;
  bool get dropBandCombo => _dropBandCombo;

  /// `show_fresh_analyzer` (issue-3, dark): the NEXT show starts on a new
  /// analyzer (compiled defaults, no learned state) instead of this one.
  /// Read by [AudioReactiveController.beginShow] on the outgoing analyzer, so it
  /// takes effect from the show after the one whose row set it.
  bool get freshPerShow => _freshPerShow;
  bool _freshPerShow = false;

  /// BeatClock locks taken through `bc_same_tempo_prior` (telemetry).
  int get priorLocks => _beatClock.priorLocks;
  bool _timeBased = false;
  int _beatSerial = 0, _canonicalLastBeatMs = -10000;
  int _timeFrameMs = -1;
  List<double>? _prevBands;
  bool _vocalFilterEnabled = false;

  final BeatDetector _beatDetector = BeatDetector();
  final AutoGain _autoGain = AutoGain();
  final PulseDetector _pulseDetector = PulseDetector();
  final VenueCalibrator _venueCalibrator = VenueCalibrator();
  final BeatClock _beatClock = BeatClock();

  /// §13.4 — cumulative confirmation evidence from the clock, for telemetry.
  /// "The clock will not lock" has two causes (no native beat, or onset
  /// strength under the confirm threshold) and they are indistinguishable
  /// without the split.
  int get clockConfirms => _beatClock.confirmsTotal;
  int get clockMisses => _beatClock.missesTotal;
  int get clockConfirmsNative => _beatClock.confirmsByNative;
  int get clockConfirmsOnset => _beatClock.confirmsByOnset;

  /// The flywheel's own phase, NOT the one that times a colour swap (that is
  /// `AnalyzedAudio.beatPhase`). Exposed so the offline harness can measure the
  /// two against each other — they are not the same grid.
  double get clockPhase => _beatClock.phase;
  final MusicalSectionDetector _sectionDetector = MusicalSectionDetector();
  final PipelineWatchdog _watchdog = PipelineWatchdog();
  final VisualBoredomDetector _boredom = VisualBoredomDetector();
  final ClarityEstimator _clarity = ClarityEstimator();
  final DeviceThresholdNormalizer _deviceThresholds = DeviceThresholdNormalizer();
  final AcousticClippingReconstructor _clippingReconstructor = AcousticClippingReconstructor();
  final MuffledMicCompensator _muffledMic = MuffledMicCompensator();
  final VocalScreamGate _vocalScreamGate = VocalScreamGate();
  final DropRecoveryController _dropRecovery = DropRecoveryController();
  final BuildupDropDetector buildupDrop = BuildupDropDetector();
  final SingleMasterClock masterClock = SingleMasterClock();
  late final MasterClockFeed clockFeed = MasterClockFeed(masterClock);

  /// How steady the hits that can be heard are (`TempoSureness`), from the
  /// frame before: whoever measures it sets it. 1 = not measured.
  double heardSureness = 1;
  final MusicalStateEngine musicalStateEngine = MusicalStateEngine();
  final HarmonicChangeGate harmonicGate = HarmonicChangeGate();
  final StructureClassifier structureClassifier = StructureClassifier();
  final HypermeterTracker hypermeter = HypermeterTracker();
  double _prevSmcKickEnergy = 0.0;

  AcousticClippingReconstructor get clippingReconstructor => _clippingReconstructor;
  MuffledMicCompensator get muffledMic => _muffledMic;
  VocalScreamGate get vocalScreamGate => _vocalScreamGate;
  DropRecoveryController get dropRecovery => _dropRecovery;

  /// Visual rotators must call this whenever they actually swap the visual
  /// so the boredom detector's stale-state timers reset.
  void notifyVisualRotation(int nowMs) => _boredom.notifyRotation(nowMs);

  /// Feed one measured grid-vs-music offset sample (goff, ms — positive =
  /// grid late vs music) into the BeatClock's closed-loop phase bias.
  /// Measured at the gated-onset rising edge in SwapEffect; no-op unless
  /// bc_bias_enabled.
  void addGridOffsetSample(double offsetMs) =>
      _beatClock.gridPhaseBias.addSample(offsetMs);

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

  // No-sub-bass mode (2026-07-27, dark-launched nsb_enabled). Extends the
  // continuous sub-bass-deficit compensation from the PulseDetector weights
  // to the BeatClock inputs: spectral kick ratio + downbeat accent blend
  // toward bands[1]/flux by k = nsb_blend · deficit. See no_sub_bass.dart.
  bool _nsbEnabled = false;   // nsb_enabled
  double _nsbBlend = 0.7;     // nsb_blend, clamp [0, 1]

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
  // Saturation countermeasure (2026-07-27, dark-launched sat_enabled). The
  // limiter flattens OSF peaks, so while saturating the grid must COAST on
  // the last good tempo instead of chasing them: BeatClock's native steer and
  // onset phase correction are scaled by [_satGainMult]. A/B expectation:
  // goff variance in loud sessions drops.
  // Railed-IOI guard (2026-07-29, dark-launched aa_railed_ioi_guard). See
  // BeatDetector.isRailed: a histogram pinned at its clamp is not evidence.
  bool _railedIoiGuard = false;
  bool _railedIoiNow = false;

  /// Telemetry: true on frames where the IOI histogram was disqualified for
  /// sitting at its clamp.
  bool get railedIoi => _railedIoiNow;

  bool _satEnabled = false;      // sat_enabled
  double _satGainMult = 0.5;     // sat_gain_mult, clamp [0.2, 1.0]
  // Hard time bound on the countermeasure. Saturation is NOT a transient in
  // real use: with a speaker close to the phone AutoGain sits at its floor
  // for the WHOLE session, so an unbounded gain cut leaves the grid
  // permanently unable to correct and it drifts late/early — the opposite of
  // the intent. After this long the gain returns to normal even while still
  // saturating: a flattened peak is still better evidence than none.
  double _satMaxHoldMs = 4000;   // sat_max_hold_ms, clamp [500, 20000]
  int _satOnsetMs = -1;

  /// Effective phase-correction gain multiplier for BeatClock. Pure so the
  /// time bound is unit-testable without driving AutoGain to its floor.
  static double saturationGainMult({
    required bool enabled,
    required bool saturating,
    required double msSinceOnset,
    required double maxHoldMs,
    required double mult,
  }) {
    if (!enabled || !saturating) return 1.0;
    if (maxHoldMs > 0 && msSinceOnset >= maxHoldMs) return 1.0;
    return mult;
  }

  // ── Tunable analyzer parameters (remote configurable) ────────────────────
  double _ngKnee          = 0.8;   // SNR ratio where the gate starts to open
  double _ngSlope         = 0.5;   // SNR range over which the gate ramps to 1
  bool   _silentState     = false; // hysteresis state for BeatDetector isSilent
  // Deploy-polish 2026-07-03: bound the noise floor used for the SNR gate by
  // the LIVE tracked rms minimum. The 0.015 fallback (and a loud unreliable
  // calibration) pins gatingMask to 0 at ~1m listening distance (rms
  // 0.003–0.008), starving BeatDetector of onsets so BeatClock never gets an
  // IOI to lock on. min(baseNf, tracked*mult) leaves near-speaker behaviour
  // unchanged; true silence still masks to 0 via _nfAbsMin.
  final NoiseFloorGate _nfTracker = NoiseFloorGate();
  bool   _nfAdaptEnabled  = true;
  double _nfFloorMult     = 1.5;
  double _nfAbsMin        = 0.0012;
  // Previous frame's softPassage — BeatDetector.process runs before the
  // section detector updates, so it consumes a one-frame-lagged value (same
  // semantics as BeatClock's "previous-frame section" note below).
  bool   _prevSoftPassage = false;
  double _subBassBoost    = 0.45;  // fallback onset sub-bass multiplier
  double _energyAttack    = 0.25;  // rising energy smoothing
  double _energyRelease   = 0.08;  // falling energy smoothing
  double _beatConfMin     = 0.30;  // min conf for phase-crossing beat
  double _phaseIntConfMin = 0.15;  // min conf to emit phaseIntensity
  double _pulseWinHi      = 85.0;  // beat-alignment window at high conf (ms)
  double _pulseWinMid     = 130.0; // beat-alignment window at mid conf (ms)
  double _pulseWinLo      = 130.0; // beat-alignment window at low conf (ms) — tightened 2026-06-22 (rollback: ship aa_pulse_win_lo=220.0)

  // BPM source arbiter (2026-07-06). The old selector flipped between native
  // filter-bank BPM and Dart IOI BPM on a single threshold (nativeConf > 0.12);
  // when nativeConf hovers at that line and the two sources disagree (e.g.
  // native 92 vs Dart 138 = 3:2 alias) the output ping-pongs every 100-300 ms
  // (sessions 9410564c/f5089cf5: 70-96 bpm_jumps/min, exact two-value flap).
  // Schmitt trigger + min-dwell keeps one source until the evidence is real.
  bool _bpmSrcHystEnabled = true;   // aa_bpm_src_hyst_enabled
  bool _useNativeBpm      = false;  // arbiter state: current source
  int  _lastBpmSrcSwitchMs = 0;
  // Arbiter decisions compare a smoothed confidence, not the raw per-frame
  // value: nativeConf hovers noisily around ~0.12 on real music, so a raw
  // enter threshold above the hover band (0.18) left whole sessions on the
  // jittery Dart IOI tempo (2d352089/20b2f7e2: on-beat 44% vs v1.2.2's
  // 90-96%). The EMA filters the hover noise, letting the thresholds sit at
  // the v1.2.2 operating point (enter 0.12) without re-opening the flap.
  double _nativeConfEma = 0.0;
  // Re-entry bar after a LIMBO exit (session 11f52ea2, 2026-07-07): with the
  // limbo escape exiting below 0.12 and normal entry above 0.12 there is no
  // dead band — an EMA hovering at ~0.118-0.132 ping-ponged the source every
  // few seconds (src_nat 0→0.7→0 per window, grid retuning ±5 BPM). A limbo
  // exit means native at this conf level was stale/wrong, so re-trusting it
  // requires stronger evidence (0.18); a successful entry resets to 0.12.
  double _nativeReenterThresh = 0.12;
  // Native-tempo freshness tracking (session 2b2e5d2f, 2026-07-07): the limbo
  // escape's premise is "low-conf native = STALE native" (Kotlin re-blends
  // only at raw conf > 0.3). But a transient EMA dip on a LIVE native tempo
  // also satisfied it, and Dart IOI was railed at its 192-BPM clamp all
  // session (clamped intervals agree with each other → artificially high
  // dartConf), so the arbiter flapped 100↔192 every few seconds (6.3
  // bpm_jumps/min). Track when native was last actually refreshed so the
  // escape only fires on a genuinely stale value.
  int _lastNativeFreshMs = -1;
  double _lastNativeBpmSeen = -1.0;
  // Latest raw native tempo, for telemetry only — never a decision input.
  double _nativeBpmSeen = 0.0;

  /// Octave check on the native tempo, independent of its confidence
  /// (session d3c08138 — see module header). Dark-launched: noct_enabled.
  final NativeOctaveGuard _nativeOctaveGuard = NativeOctaveGuard();

  // Tempo dwell guard state — see the guard block after the source arbiter.
  // Kill switch: aa_tempo_dwell_enabled.
  bool _tempoDwellEnabled = true;   // aa_tempo_dwell_enabled
  // aa_dwell_bypass_conf. Smoothed confidence at or above which a >=25 % tempo
  // change skips the dwell entirely. 0.45 is the shipped value and keeps the
  // behaviour bit-exact; see [dwellBypassesDwell] for why it needs raising once
  // the Dart detector, not the native PLL, is the tempo source.
  double _dwellBypassConf = 0.45;
  /// The dwell guard itself. Its state used to be five fields here.
  final TempoDwell _dwell = TempoDwell();

  /// `bex_oct_release` — see octave_release.dart.
  final OctaveRelease _octRelease = OctaveRelease();

  /// `bank_veto`: the v2 bank overrules a harmonic-wrong published tempo.
  final BankVeto _bankVeto = BankVeto();
  int get bankVetoes => _bankVeto.vetoes;
  int get bankVetoBackoffs => _bankVeto.backoffs;

  /// `tc_consensus`: two agreeing detectors outvote the published tempo.
  final TempoConsensus _consensus = TempoConsensus();
  int get consensusOverrides => _consensus.overrides;

  /// `tjh_*` — see [TempoJumpHold]. Public for the telemetry poll.
  final TempoJumpHold jumpHold = TempoJumpHold();

  /// `trf_enabled` — see [TempoRangeFold]. Public for the telemetry poll.
  final TempoRangeFold rangeFold = TempoRangeFold();

  /// `tsg_enabled` — see [TempoSupportGate]. Public for the telemetry poll.
  final TempoSupportGate supportGate = TempoSupportGate();

  /// (bank, ioi, bex, period) BPM the consensus saw on the last frame.
  (double, double, double, double) _lastVoters = (0, 0, 0, 0);
  (double, double, double, double) get lastTempoVoters => _lastVoters;
  bool _lastConsensusAgreed = false;

  /// True when `tc_consensus` set the tempo on the last frame.
  bool get lastConsensusAgreed => _lastConsensusAgreed;

  /// `tc_period`: the OSF pulse periodicity over 4 s, measured every 500 ms
  /// only while it votes.
  final PulsePeriodicity _period = PulsePeriodicity(400);
  double _periodNextMs = -1;
  double _periodBpm = 0;
  double _periodLagMs = 0;
  double _periodClarity = 0;
  double get periodBpm => _periodBpm;

  /// The periodicity's best lag before the 90–180 fold (ms; 0 = none).
  double get periodLagMs => _periodLagMs;
  double get periodClarity => _periodClarity;

  /// `bp_tempo_hold`: no new tempo while the drums are out. Its own beat
  /// presence, fed from the same native OSF as the effect's.
  final BeatPresence _bpPresence = BeatPresence();
  final BpTempoHold _bpHold = BpTempoHold();
  int get bpHolds => _bpHold.holds;
  bool get bpHolding => _bpHold.holding;

  /// `bph_v2` releases: the hold hit its bar ceiling, or the measured onset
  /// period said the held tempo was wrong. Both 0 while the flag is off, which
  /// is what makes them the A/B read.
  int get bpCapReleases => _bpHold.capReleases;
  int get bpMissReleases => _bpHold.missReleases;
  int get bpAliasReleases => _bpHold.aliasReleases;
  bool _bpWasHolding = false;

  /// Held tempi released by `bex_oct_release` (telemetry).
  int get octReleases => _octRelease.releases;


  // Floor-collapse guard (dark-launched, tfg_enabled). Suppresses breakdown-
  // driven drops toward the BPM floor by holding the committed tempo until
  // energy returns. Its holds fold into _dwellHoldFrames.
  final TempoFloorGuard _tempoFloorGuard = TempoFloorGuard();

  /// Half-tempo guard (2026-07-18): folds a doubled native/IOI grid back to
  /// the true tempo from on-grid onset support parity (see module header).
  /// Exposed for telemetry/diagnostics.
  final HalfTempoGuard halfTempoGuard = HalfTempoGuard();

  /// On-device BeatML (INT8 ONNX, issue-140, dark `bml_tempo_src`).
  final BeatMlTracker bmlTracker = BeatMlTracker();
  final GapBridge gapBridge = GapBridge();
  final GapTempoHold gapTempoHold = GapTempoHold();

  // ── §6.5: the explanatory measure as a tempo source ──────────────────────
  //
  // The measure estimates the period FROM THE EVENTS. A pinned cell, a
  // saturated 200 BPM and a stale native reading cannot win it by construction,
  // because they have to explain the attacks that actually arrived.
  //
  // Its own attack detector, deliberately: `atk_enabled` gates what attacks do
  // to the SWAPS, and this is measurement, not behaviour. The detector is pure
  // and cheap (§4.3 on `nativeOsf`), and running it here costs one pass.
  final AttackDetector _bexAttacks = AttackDetector()
    ..applyRemoteConfig(<String, dynamic>{'atk_enabled': 1});
  final BeatExplanation _bex = BeatExplanation();
  BeatExplanationResult? _bexResult;
  int _bexLastDecisionMs = -1 << 40;
  bool _bexTempoSrc = false;

  int _bexSourceFrames = 0;
  bool _bexWasSource = false;
  double _bexHeldBpm = 0;
  double _bexHeldConf = 0;
  bool _bexHeldFresh = false;
  int _bexHeldFrames = 0;
  int _bexFrames = 0;
  double _bexHoldMaxMs = 0.0;
  double _silenceFlushMs = 0.0;
  int _bexUnstableElapsedMs = 0;
  int _silenceElapsedMs = 0;
  int get silenceElapsedMs => _silenceElapsedMs;
  int _lastBexTimestamp = -1;

  /// Telemetry: cumulative frames where the dwell guard held the committed BPM.
  int get tempoDwellHoldFrames => _dwell.holdFrames;

  /// Telemetry: cumulative large tempo changes committed after the dwell.
  int get tempoDwellCommits => _dwell.commits;

  /// Telemetry: cumulative large changes passed on sustained high confidence.
  int get tempoDwellBypasses => _dwell.bypasses;

  /// §15.40 — how many times the guard let go of a tempo nothing backed.
  int get tempoDwellReleases => _dwell.releases;

  /// Hysteretic silence state: the SNR gate has been shut long enough that no
  /// audio is reaching the pipeline. Opens again at gatingMask >= 0.20.
  bool get isSilent => _silentState;

  /// §6.5 telemetry: the measure's own answer, whatever the arbiter did with it.
  double get bexBpm => _bexResult?.bpm ?? 0;
  double get bexScore => _bexResult?.score ?? 0;
  double get bexPrecision => _bexResult?.precision ?? 0;
  bool get bexStable => _bexResult?.stable ?? false;

  /// Whether the measure was the tempo SOURCE on the last frame.
  bool get bexIsTempoSource => _bexWasSource;

  /// Whether that source was a HELD value rather than a fresh answer.
  ///
  /// "The measure decided" and "the measure decided a while ago and nothing
  /// has replaced it" are different states, and a share drifting toward the
  /// second is the signal that the material stopped being explainable.
  bool get bexIsHeld => _bexWasSource && !_bexHeldFresh;

  /// Frames served from the held value rather than a fresh one.
  int get bexHeldFrames => _bexHeldFrames;

  /// Share of frames in which the measure was the tempo SOURCE, 0..1.
  double get bexSourceShare => _bexFrames == 0 ? 0 : _bexSourceFrames / _bexFrames;

  /// Telemetry: current BPM source per the hysteresis arbiter.
  bool get bpmSourceIsNative => _useNativeBpm;

  /// Telemetry: EMA-smoothed native tempo confidence the arbiter compares.
  double get nativeConfEma => _nativeConfEma;

  /// Telemetry: Dart IOI detector confidence (the arbiter's fallback source).
  double get dartBpmConfidence => _beatDetector.bpmConfidence;

  /// Telemetry: Dart IOI detector BPM — lets analysis compare the two tempo
  /// sources when the arbiter picked the wrong one.
  double get dartBpm => _beatDetector.bpm;

  /// Telemetry: the RAW native filter-bank tempo, whether or not the arbiter is
  /// currently using it. 0 when native reports nothing.
  ///
  /// Without this the guards on the native source cannot be evaluated at all:
  /// the moment the arbiter leaves native, `avg_bpm` follows the Dart estimate,
  /// so `avg_bpm / dbpm` is 1.0 by construction and the telemetry can no longer
  /// show whether native was wrong or whether a guard fired on nothing. That
  /// blind spot is exactly what made the first `noct_high_ratio` session
  /// unreadable (3dda6199: src_nat 0.59 -> 0.035 with no way to see why).
  double get nativeBpmRaw => _nativeBpmSeen;

  // Native PLL beat gate (quick-win 2026-06-22). When enabled, a native
  // `nativeIsBeat` tick only counts as a beat if either unified timing
  // confidence or smoothed clarity clears its floor — otherwise the pipeline
  // HOLDs (no swap) instead of pulsing through ambient/silent passages where
  // the PLL keeps ticking with no musical beat ("effect changes with no beat").
  bool   _nativeGateEnabled = true;   // dark-launch: ship aa_native_gate_enabled=0.0
  double _nativeGateConf    = 0.40;   // raw native PLL tempo-conf floor
  double _nativeGateClarity = 0.45;   // _clarity.clarity floor

  // Degradation index (2026-07-27, dark-launched dgi_enabled). Fuses gateSnr,
  // OSF peak sharpness and clarity into one slow 0–1 index; consumers relieve
  // their thresholds proportionally. Index is hard 0.0 while disabled, so all
  // relief terms below are bit-exact no-ops under the dark launch.
  final DegradationIndex _degradation = DegradationIndex();
  double _dgiNativeRelief = 0.30;  // dgi_native_relief, clamp [0, 0.5]
  double _dgiOnsetRelief  = 0.15;  // dgi_onset_relief,  clamp [0, 0.3]

  /// Telemetry / effects: current acoustic degradation index (0 close/sharp,
  /// 1 far/smeared). 0.0 while dgi_enabled is off.
  double get degradationIndex => _degradation.index;

  /// Process raw audio features and produce enriched analysis.
  AnalyzedAudio analyze(AudioFeatures features) {
    final frameDt = _timeFrameMs < 0 ? 1000 / 60 :
        (features.timestamp - _timeFrameMs).clamp(0, 200).toDouble();
    _timeFrameMs = features.timestamp;
    double alpha(double a) => _timeBased ? 1 - pow(1 - a, frameDt * 60 / 1000).toDouble() : a;
    // 1. Auto-gain normalization
    final agResult = _autoGain.process(
      features.rms,
      features.peak,
      features.env,
      features.onset,
      dtMs: _timeBased ? frameDt : null,
    );

    // 1b. Venue calibration — samples ambient noise for the first ~5 s and
    //     auto-tunes AutoGain target, onset sensitivity, and BPM decay base.
    //     Zero user interaction required: calibration runs silently on startup.
    if (_venueCalibrator.process(features.rms,
        nowMs: features.timestamp.toDouble())) {
      _applyCalibration(_venueCalibrator.settings);
    }

    // 1b2. Saturation detection — if AutoGain is pinned at its minimum floor
    //      for ≥3 seconds, the microphone hardware is likely saturating.
    //      The gain getter returns the raw multiplier; _minGain = 0.5.
    if (agResult.gain <= 0.51) {
      _gainFloorFrames++;
      // Stamp the instant saturation is first declared, so the countermeasure
      // below can be time-bounded from its onset rather than running forever.
      if (_gainFloorFrames == _gainFloorSaturationFrames) {
        _satOnsetMs = features.timestamp;
      }
    } else {
      _gainFloorFrames = 0;
      _satOnsetMs = -1;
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
    _nfTracker.update(features.rms, features.timestamp.toDouble());
    // Unreliable startup calibration: prefer a floor re-sampled from a real
    // mid-session quiet window (vcal_recal_*, dark-launched) over the blind
    // 0.015 fallback. Null until the first window completes / flag off.
    final baseNf = _venueCalibrator.isCalibrationReliable
        ? _venueCalibrator.settings.noiseFloor
        : (_venueCalibrator.recalNoiseFloor ?? 0.015);
    // Device parity (dtn_ext_*): the abs-min under the live tracked floor is
    // self-normalized to this device's quietest observed rms once active —
    // relax-only, so a session that never goes quiet can never RAISE the
    // floor and close the gate.
    final nfAbsMinEff = _deviceThresholds.nfAbsMin(_nfAbsMin);
    final nf = _nfAdaptEnabled
        ? min(baseNf, max(_nfTracker.floor * _nfFloorMult, nfAbsMinEff))
        : baseNf;
    final snr = features.rms / (nf + 0.001);
    final rawGatingMask = ((snr - _ngKnee) / _ngSlope).clamp(0.0, 1.0);

    // Muffled mic evaluation (occlusion / pocket detection)
    final rawOrFallbackCentroid = features.spectralCentroid ?? _computeSpectralCentroidFallback(features.bands);
    final mmcRes = _muffledMic.process(
      bands: features.bands,
      spectralCentroid: rawOrFallbackCentroid,
      nowMs: features.timestamp.toDouble(),
    );
    final gatingMask = max(rawGatingMask, mmcRes.noiseGateRelaxation);

    // 2. Beat detection — use native mel-weighted OSF when available (more accurate
    // than spectral flux: bass/kick weighted 4×, pink-noise treble decay, running-max
    // normalized). Fall back to sub-bass-boosted onset for older builds / simulator.
    // §6.5: feed the measure. One detector pass on the raw native OSF — the
    // same signal §4.3 is defined on, before the venue gate, because the rule
    // has its own absolute floor and gating it twice would move it.
    final bexNow = features.timestamp;
    final bexOsf = features.nativeOsf;
    if (bexOsf != null) {
      final hit = _bexAttacks.ingest(tUs: bexNow * 1000, osf: bexOsf);
      if (hit != null) {
        _bex.addAttack(hit.tUs, strength: hit.strength);
      }
    }
    if (bexNow - _bexLastDecisionMs >= 250) {
      _bexLastDecisionMs = bexNow;
      final r = _bex.best(bexNow * 1000);
      if (r != null) _bexResult = r;
    }

    double onsetForDetector;
    if (features.nativeOsf != null) {
      // Native OSF is already mel-weighted and normalized; apply gating mask only.
      onsetForDetector = (features.nativeOsf! * gatingMask).clamp(0.0, 1.0);
    } else {
      // Fallback: reinforce onset with sub-bass energy (bands[0] or effectiveSubBass).
      final effectiveSubBass = _muffledMic.enabled ? mmcRes.effectiveSubBass : (features.bands.isNotEmpty ? features.bands[0] : 0.0);
      final subBassBoost = (effectiveSubBass * _subBassBoost).clamp(0.0, 0.5);
      onsetForDetector =
          ((agResult.normalizedOnset + subBassBoost) * gatingMask).clamp(0.0, 1.0);
    }

    // Acoustic Clipping Reconstructor (extreme SPL / saturated mic)
    final acrRes = _clippingReconstructor.process(
      rms: features.rms,
      peak: features.peak,
      env: agResult.normalizedEnv,
      onset: onsetForDetector,
      bands: features.bands,
      nowMs: features.timestamp.toDouble(),
    );
    onsetForDetector = acrRes.onset;
    final double effectiveEnv = acrRes.env;

    // Crowd Vocal & Scream Gate (breakdowns / cheering rejection)
    final vsgRes = _vocalScreamGate.process(
      bands: features.bands,
      onset: onsetForDetector,
      nowMs: features.timestamp.toDouble(),
    );
    onsetForDetector = vsgRes.suppressedOnset;
    
    // Ignore singing when searching for pulse (vocal/percussive separation).
    // If the onset is driven by a melody/vocal, it only excites 1-2 bands.
    // Suppress the onset if it's not a broadband attack.
    if (features.bands.length >= 3) {
      int rising = 0;
      final double riseThreshold = 0.15;
      if (_prevBands != null && _prevBands!.length == features.bands.length) {
        for (var i = 0; i < features.bands.length; i++) {
          if (features.bands[i] - _prevBands![i] > riseThreshold) rising++;
        }
      }
      _prevBands = List.of(features.bands);
      if (_vocalFilterEnabled && rising < 2 && onsetForDetector > 0.0) {
        onsetForDetector *= 0.1; // heavily suppress non-broadband onsets
      }
    }
    // Silence hysteresis: enter silent below 0.15, exit only at ≥0.20.
    // Without the dead band, a single loud frame (crowd shout, clap) during
    // a breakdown flips the detector out of silent mode for one frame and
    // burns a missed-beat count, decaying confidence mid-break.
    if (_silentState) {
      if (gatingMask >= 0.20) _silentState = false;
    } else if (gatingMask < 0.15) {
      _silentState = true;
    }
    _beatDetector.process(
      onsetForDetector,
      effectiveEnv,
      features.timestamp,
      nativeBpmHint: features.nativeTempoBpm,
      nativeConfHint: features.nativeTempoConf,
      isSilent: _silentState,
      isSoftPassage: _prevSoftPassage,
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
          _smoothEnergy * (1.0 - alpha(_energyAttack)) + rawEnergy * alpha(_energyAttack);
    } else {
      _smoothEnergy =
          _smoothEnergy * (1.0 - alpha(_energyRelease)) + rawEnergy * alpha(_energyRelease);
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

    // Railed-IOI guard (aa_railed_ioi_guard, 2026-07-29). Computed once here
    // so the arbiter below and the BeatClock feed above agree on it.
    _railedIoiNow = _railedIoiGuard && _beatDetector.isRailed;

    double effectiveBpm;
    // Not final: §6.5's seam below may replace both after the arbiter has
    // chosen, which is what "one seam" means.
    double effectiveConf;
    if (_bpmSrcHystEnabled) {
      // Schmitt trigger on the SMOOTHED confidence: enter native above 0.12,
      // leave below 0.08. Inside the dead band the current source is kept,
      // and any switch is rate-limited to one per 3 s — a hovering nativeConf
      // can no longer flap the output between disagreeing tempo estimates,
      // while the EMA still lets the arbiter reach the native source at the
      // ~0.12 level real music actually produces.
      final nativeUsable =
          nativeBpm != null && nativeConf != null && nativeBpm > 0;
      _nativeBpmSeen = nativeUsable ? nativeBpm : 0.0;
      final nowMs = features.timestamp;
      if (!nativeUsable) {
        _useNativeBpm = false;
      } else {
        _nativeConfEma += (nativeConf - _nativeConfEma) * 0.05;
        // Freshness: raw conf above the Kotlin re-blend gate (0.3) or an
        // actually moving BPM value both prove the native estimate is live.
        if (nativeConf > 0.3 ||
            (nativeBpm - _lastNativeBpmSeen).abs() > 0.5) {
          _lastNativeFreshMs = nowMs;
        }
        _lastNativeBpmSeen = nativeBpm;
        final dartRailed = _beatDetector.isRailed;
        // Octave check runs every frame, not only on switch-eligible ones, so
        // the evidence counters see the whole session.
        _nativeOctaveGuard.update(
          nativeBpm: nativeBpm,
          dartBpm: _beatDetector.bpm,
          dartConf: _beatDetector.bpmConfidence,
          dartRailed: dartRailed,
          nowMs: nowMs.toDouble(),
        );
        final octaveSuspect = _nativeOctaveGuard.suspect;
        if (nowMs - _lastBpmSrcSwitchMs > 3000) {
          if (!_useNativeBpm &&
              !octaveSuspect &&
              _nativeConfEma > _nativeReenterThresh) {
            _useNativeBpm = true;
            _lastBpmSrcSwitchMs = nowMs;
            _nativeReenterThresh = 0.12;
          } else if (_useNativeBpm) {
            final dartConf = _beatDetector.bpmConfidence;
            final weak = _nativeConfEma < 0.08 && dartConf > _nativeConfEma;
            // Limbo escape (2026-07-07, session 0c7c3266): the native tempo
            // froze at 189.4 BPM for a whole 16-min session with its conf EMA
            // stuck in [0.08, 0.12) — above the exit floor so we never left,
            // below the enter threshold so the value was never re-validated.
            // Kotlin only re-blends nativeTempoBpm at raw conf > 0.3, so a
            // low-conf native BPM is also a STALE one. When the EMA sits in
            // that band and the Dart IOI conf is decisively higher, hand the
            // grid back to Dart. Re-entry then needs the raised bar (0.18,
            // see _nativeReenterThresh) — session 11f52ea2 showed a 0.12/0.12
            // enter/exit pair ping-pongs when the EMA hovers at the line.
            // Two extra guards (session 2b2e5d2f): (a) native must be truly
            // STALE — no re-blend/movement for 10 s — so a transient EMA dip
            // on a live tempo cannot trigger the escape; (b) a Dart IOI
            // pinned at its clamp rail is not a credible alternative — its
            // confidence is an artifact of the clamp collapsing all fast
            // intervals onto one value.
            // Ground-truth staleness (2026-07-27): native_stale_enabled builds
            // publish the actual re-blend staleness bit — use it when present
            // instead of inferring from conf/BPM movement. Fallback keeps the
            // heuristic for older builds and while the flag is dark.
            final nativeStale = features.nativeTempoStale ??
                (_lastNativeFreshMs < 0 ||
                    nowMs - _lastNativeFreshMs > 10000);
            final limbo = nativeStale &&
                !dartRailed &&
                _nativeConfEma < 0.12 &&
                dartConf > 2.5 * _nativeConfEma;
            // Octave escape: unlike weak/limbo this ignores confidence — a
            // halved native tempo stays confident and live, which is exactly
            // why the other two exits never fired in session d3c08138.
            if (weak || limbo || octaveSuspect) {
              _useNativeBpm = false;
              _lastBpmSrcSwitchMs = nowMs;
              if (limbo) _nativeReenterThresh = 0.18;
            }
          }
        }
      }
      // A railed histogram must never win the arbiter: it is at the clamp, so
      // it is definitively wrong, whereas native is at least tracking
      // something. Mirrors the existing `dartRailed` bar in the limbo escape.
      if ((_useNativeBpm || _railedIoiNow) && nativeUsable) {
        effectiveBpm = nativeBpm;
        effectiveConf = nativeConf;
      } else {
        effectiveBpm = _beatDetector.bpm;
        effectiveConf = _beatDetector.bpmConfidence;
      }
    } else if (nativeBpm != null && nativeConf != null && nativeConf > 0.12) {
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

    // ── §6.5: the measure decides the tempo, when it has a takeable answer ──
    //
    // ONE seam, under one flag. Everything downstream — swaps, grid, effects —
    // reads the tempo from here, so this is the whole switch, and the revert is
    // the flag. The octave guards below still fold what comes out: the measure
    // PROPOSES a period, the guards may move it by whole octaves and nothing
    // else (§6.5-b).
    //
    // Takeable means stable (§6.5-f): the same period for eight decisions with
    // the score above its floor. A held tone and applause never reach it; music
    // reaches it in 2.75-4.5 s.
    // **The source changes on EVIDENCE, never on the absence of it** (owner,
    // 2026-09-14). When the measure has no takeable answer the tempo does NOT
    // fall back to the old arbiter — it HOLDS the last accepted value until a
    // new one arrives.
    //
    // What the owner hears as stopping is not a bad source, it is a CHANGING
    // one. Measured on session 56c7ab48: the measure was the source in 63 % of
    // frames and the arbiter in the rest, and the fused tempo averaged 149.3
    // while both estimators sat near 128. The average of two answers is not an
    // answer.
    //
    // The risk this accepts, named: if the material changes and the measure
    // never becomes stable again, the held tempo is stale until it does. On
    // every material measured so far it becomes stable within 2.75-4.5 s, and
    // `bex_hold` is in the telemetry so a drift toward held-forever is seen.
    // Soft-passage signal (breakdown / falling energy). Computed here so the
    // BEX hold timeout and floor-collapse guard below can consult it; also reused
    // for the isBeat fallback logic further down. Inputs (_smoothEnergy, section
    // state) do not change again this frame — section detector updates at frame end.
    final softPassage = _sectionDetector.state == MusicalSection.breakSection ||
        _sectionDetector.isEnergyFalling ||
        (_smoothEnergy < 0.17 &&
            _sectionDetector.state != MusicalSection.buildup &&
            _sectionDetector.state != MusicalSection.drop);
    final isQuietOrSilent = features.rms < 0.004 || _silentState;
    final altActive = features.rms >= 0.004 &&
        ((_beatDetector.bpmConfidence >= 0.45 && !_beatDetector.isRailed) ||
            ((features.nativeBankConf ?? 0.0) >= 0.25));
    final pauseBexHoldTimer =
        (isQuietOrSilent && (_silenceFlushMs <= 0 || _silenceElapsedMs < _silenceFlushMs)) ||
        (softPassage && !altActive);

    final dtMs = (_lastBexTimestamp > 0 && features.timestamp > _lastBexTimestamp)
        ? (features.timestamp - _lastBexTimestamp).clamp(0, 200)
        : 20;
    _lastBexTimestamp = features.timestamp;

    if (isQuietOrSilent) {
      _silenceElapsedMs += dtMs;
    } else {
      _silenceElapsedMs = 0;
    }

    // Track transition flush: when silence exceeds the threshold (and not in an
    // in-song soft passage / breakdown, unless silence is very long >= 5000ms),
    // clear stale BEX fitting history, held BPM, and Dwell state.
    // Note: in prolonged silence (track gap), energy falling and low energy
    // are naturally true, but a track break has zero attacks/onsets for >= 1.5s.
    final trackGapFlush = _silenceFlushMs > 0 &&
        _silenceElapsedMs >= _silenceFlushMs &&
        (_sectionDetector.state != MusicalSection.breakSection || _silenceElapsedMs >= 5000);
    if (trackGapFlush) {
      _bex.reset();
      _bexResult = null;
      _bexHeldBpm = 0.0;
      _bexHeldConf = 0.0;
      _bexUnstableElapsedMs = 0;
      _bexLastDecisionMs = bexNow;
      if (_tempoDwellEnabled) {
        _dwell.reset();
      }
      if (_bpHold.noStaleJump) {
        _bpHold.reset();
        _bpWasHolding = false;
      }
      // issue-111: a fold octave from the last song must not carry into the next.
      rangeFold.reset();
      // issue-115: nor may the last song's tempo hold back the next one's.
      supportGate.reset();
      bmlTracker.reset();
      clockFeed.reset(newShow: false);
      gapBridge.reset();
      gapTempoHold.reset();
    }

    _bexFrames++;
    final bexTake = _bexResult;
    if (_bexTempoSrc) {
      if (!trackGapFlush && bexTake != null && bexTake.stable && bexTake.bpm > 0) {
        _bexHeldBpm = bexTake.bpm;
        // Its own score is the honest confidence: it decided the answer.
        _bexHeldConf = bexTake.score.clamp(0.0, 1.0);
        _bexHeldFresh = true;
        _bexUnstableElapsedMs = 0;
      } else {
        _bexHeldFresh = false;
        if (!pauseBexHoldTimer) {
          _bexUnstableElapsedMs += dtMs;
        }
        if (_bexHoldMaxMs > 0 && _bexUnstableElapsedMs >= _bexHoldMaxMs) {
          _bexHeldBpm = 0.0;
          _bexHeldConf = 0.0;
        }
      }
      if (_bexHeldBpm > 0) {
        effectiveBpm = _bexHeldBpm;
        effectiveConf = _bexHeldConf;
        _bexSourceFrames++;
        _bexWasSource = true;
        if (!_bexHeldFresh) _bexHeldFrames++;
      } else {
        _bexWasSource = false;
      }
    } else {
      _bexWasSource = false;
      _bexUnstableElapsedMs = 0;
    }

    // ── Half-tempo guard fold (2026-07-18) ───────────────────────────────────
    // When the guard has concluded the grid is doubled (onset support on every
    // second grid beat only — see half_tempo_guard.dart), halve the fused
    // output. The same factor is applied to BeatClock's tempo hints below so
    // the flywheel re-locks at the true tempo instead of fighting the fold.
    final htgFold = halfTempoGuard.foldFactor;
    var rawSourceBpmForHtg = effectiveBpm; // unfolded winner, for release band
    if (htgFold != 1.0 && effectiveBpm > 0) {
      effectiveBpm = effectiveBpm * htgFold;
    }

    // ── Tempo dwell guard (2026-07-10) ────────────────────────────────────────
    // Fleet analysis v1.2.4 (15 sessions, 746 bpm_jumps over 608 min): only 8%
    // of jumps are octave flips; 68% are 3:2 / 4:3 metrical aliases, and 77-87%
    // occur while the NATIVE PLL is the tempo source at raw conf ≈ 0.13 —
    // below the Kotlin re-blend gate (0.3), so an aliased native tempo is never
    // re-validated at the source. Per-source guards (octave stickiness in
    // BeatDetector, the arbiter hysteresis above) cannot see these. This guard
    // sits on the FUSED output: a ≥25% tempo change (the same gate the
    // bpm_jump finding uses) at weak confidence must persist ~2.5 s (staying
    // within ±8% of the pending value) before it propagates; a confident
    // change (conf ≥ 0.45, above both native trust gates) passes immediately.
    // Small changes (<25%) track freely so DJ pitch-bends stay live, and an
    // A→B→A flap resolves back to A without ever emitting B.
    if (_tempoDwellEnabled && effectiveBpm > 0 && !trackGapFlush) {
      // The guard itself lives in `TempoDwell` (pure, offline-testable). The
      // three legs of the ecdfe899 fault — overlapping alias bands, a committed
      // value protected without ever having earned it, and evidence that reset
      // instead of accumulating — are each behind their own flag there, all off
      // by default, so an ablation can say which one moved what.
      effectiveBpm = _dwell.decide(
        candidateBpm: effectiveBpm,
        conf: effectiveConf,
        nowMs: features.timestamp,
        // Leg D needs the INDEPENDENT sources, not the fused number it is
        // already being handed: the question is whether anyone still stands
        // behind the committed tempo, and the fused candidate is one voice.
        support: <double>[
          _bexResult?.bpm ?? 0.0,
          _beatDetector.bpm,
          features.nativeTempoBpm ?? 0.0,
        ],
        floorGuardHolds: _tempoFloorGuard.shouldHold(
          candidateBpm: effectiveBpm,
          committedBpm: _dwell.committedBpm,
          softPassage: softPassage,
          nowMs: features.timestamp.toDouble(),
        ),
        clarity: _clarity.clarity,
      );
    } else {
      _dwell.reset();
    }

    // bex_oct_release: BEX live + IOI agree on an octave of what is held.
    final octRel = _octRelease.onFrame(
      nowMs: features.timestamp.toDouble(),
      heldBpm: effectiveBpm,
      bexLiveBpm: _bexResult?.bpm ?? 0.0,
      ioiBpm: _beatDetector.bpm,
      ioiConf: _beatDetector.bpmConfidence,
      ioiRailed: _beatDetector.isRailed,
      nativeBankBpm: features.nativeBankBpm ?? 0.0,
    );
    if (octRel != null) {
      effectiveBpm = octRel;
      if (_bexHeldBpm > 0) _bexHeldBpm = octRel;
      _dwell.adopt(octRel);
      if (_bpHold.noStaleJump) _bpHold.adopt(octRel);
    }

    // bank_veto: only the v2 bank is trusted this far (the 5-BPM bank sat on
    // 85 for 128 in 2def916a).
    final veto = _bankVeto.onFrame(
      nowMs: features.timestamp.toDouble(),
      publishedBpm: effectiveBpm,
      bankBpm: features.nativeBankBpm ?? 0.0,
      bankConf: features.nativeBankConf ?? 0.0,
    );
    if (veto != null) {
      effectiveBpm = veto;
      if (_bexHeldBpm > 0) _bexHeldBpm = veto;
      _dwell.adopt(veto);
      if (_bpHold.noStaleJump) _bpHold.adopt(veto);
    }

    // bp_tempo_hold: a bar of beat presence closes → remember / hold.
    if (_bpPresence.onFrame(
      nowMs: features.timestamp.toDouble(),
      osf: features.nativeOsf ?? 0.0,
      silent: features.rms < 0.004,
    )) {
      // bph_v2 needs the three INDEPENDENT sources (the same three TempoDwell
      // leg D consults) plus what BeatPresence actually heard over the bar —
      // its period is grid-free and tempo-free, so it is the one witness that
      // cannot be talked into the held tempo. Ignored while bph_v2 is off.
      _bpHold.onBar(
        _bpPresence.presence,
        effectiveBpm,
        bankBpm: features.nativeBankBpm ?? 0.0,
        ioiBpm: _beatDetector.bpm,
        bexBpm: _bexResult?.bpm ?? 0.0,
        measuredPeriodMs: _bpPresence.periodMs,
        regularInBar: _bpPresence.regularInBar,
      );
    }
    // While held, only the OUTPUT is the held tempo — dwell / BEX / IOI keep
    // measuring underneath. At the release: a harmonic of the held tempo
    // (1, 2, ½, 3:2, 4:3 …) is the same song mis-measured on the breakdown →
    // keep the held one and seed the dwell with it; anything else is a new
    // song → the measured value stands at once. (Seeding the dwell during
    // the hold made a new song after a drum-less intro adapt slowly:
    // 2def916a D.R.E. 95 → 81 %, 63f72239 71 → 65 %.)
    final holding = _bpHold.holding;
    if (holding) {
      effectiveBpm = _bpHold.heldBpm;
    } else if (_bpWasHolding && effectiveBpm > 0) {
      final held = _bpHold.heldBpm;
      final r = effectiveBpm / held;
      // No 4:3 / 3:4: D.R.E. (93) after DYWC (129) is 0.72 — a new song
      // read as "3:4" kept 129 into it (95 → 81 %). The field errors seen
      // are 2x and 3:2.
      const harmonics = [1.0, 2.0, 0.5, 1.5, 2 / 3];
      if (held > 0 && harmonics.any((m) => (r / m - 1).abs() <= 0.04)) {
        effectiveBpm = held;
        if (_bexHeldBpm > 0) _bexHeldBpm = held;
        _dwell.adopt(held);
      }
    }
    _bpWasHolding = holding;

    // tc_consensus: last word on the tempo — two independent detectors that
    // agree outvote whatever the chain above published (BEX's held value, a
    // bp_tempo_hold). The held values follow, so the chain does not pull the
    // published tempo back the moment the pair drops out.
    if (_consensus.enabled && _consensus.periodVoter) {
      final now = features.timestamp.toDouble();
      _period.onFrame(nowMs: now, osf: features.nativeOsf ?? 0.0);
      if (now >= _periodNextMs && _period.filled >= _period.capacity) {
        _periodNextMs = now + 500;
        final (c, lag) = _period.measure(_period.capacity);
        _periodClarity = c;
        _periodLagMs = lag;
        _periodBpm = PulsePeriodicity.foldedBpm(lag);
      }
    }
    final unfoldedPublished = (htgFold != 1.0 && effectiveBpm > 0)
        ? effectiveBpm / htgFold
        : effectiveBpm;
    final agreed = _consensus.onFrame(
      nowMs: features.timestamp.toDouble(),
      published: unfoldedPublished,
      bankBpm: features.nativeBankBpm ?? 0.0,
      ioiBpm: _beatDetector.bpm,
      ioiRailed: _beatDetector.isRailed,
      bexBpm: _bexResult?.bpm ?? 0.0,
      bexStable: _bexResult?.stable ?? false,
      periodBpm: _periodBpm,
      periodClarity: _periodClarity,
      bexHeldBpm: _bexHeldBpm,
    );
    if (agreed != null) {
      final foldedAgreed = htgFold != 1.0 ? agreed * htgFold : agreed;
      final overridden = effectiveBpm;
      effectiveBpm = foldedAgreed;
      if (_bexHeldBpm > 0) _bexHeldBpm = agreed;
      _dwell.adopt(foldedAgreed);
      // In the published (folded) domain, where the veto acted.
      _bankVeto.notifyOverridden(
        features.timestamp.toDouble(),
        agreedBpm: foldedAgreed,
        overriddenBpm: overridden,
      );
      if (_bpHold.noStaleJump) _bpHold.adopt(foldedAgreed);
      rawSourceBpmForHtg = agreed;
    }
    // Voters as this frame saw them, for the `bpm_jump` row (issue-92): which
    // detector moved the tempo cannot be read off from/to alone.
    _lastVoters = (
      features.nativeBankBpm ?? 0.0,
      _beatDetector.bpm,
      _bexResult?.bpm ?? 0.0,
      _periodBpm,
    );
    _lastConsensusAgreed = agreed != null;

    // tjh_* (issue-92, dark): a stable published tempo gives way to a 3:2 / 4:3
    // jump only once the jump has held. Last word, after tc_consensus.
    effectiveBpm = jumpHold.onFrame(
        nowMs: features.timestamp.toDouble(), bpm: effectiveBpm);

    // tsg_enabled (issue-115, dark): a lone detector may not move the tempo
    // while the current one has more detectors behind it. Skipped while the
    // half-tempo guard has folded (the voters are unfolded then). Bit-exact off.
    if (supportGate.enabled) {
      if (htgFold == 1.0) {
        effectiveBpm = supportGate.onFrame(
          nowMs: features.timestamp.toDouble(),
          bpm: effectiveBpm,
          voters: <double>[
            features.nativeTempoBpm ?? 0.0,
            features.nativeBankBpm ?? 0.0,
            _beatDetector.isRailed ? 0.0 : _beatDetector.bpm,
            _bexResult?.bpm ?? 0.0,
            _periodClarity >= _consensus.periodMinClarity ? _periodBpm : 0.0,
          ],
        );
      } else {
        supportGate.reset();
      }
    }

    // trf_enabled (issue-111, dark): no later stage may publish a tempo outside
    // the detector rails; fold it back by octaves. Bit-exact when off or in range.
    // Skipped while the half-tempo guard has folded: htg owns the octave then,
    // and its release check rebuilds the raw tempo as effectiveBpm / htgFold.
    if (htgFold == 1.0) {
      effectiveBpm = rangeFold.fold(effectiveBpm,
          minBpm: _beatDetector.minBpm, maxBpm: _beatDetector.maxBpm);
    } else {
      rangeFold.reset(); // the octave memory must not outlive an htg episode
    }

    // issue-140 (dark bml_tempo_src): BeatML (INT8 ONNX) overrides
    // tempo and phase when fresh and confident. Bit-exact when off or absent.
    bmlTracker.masterLeads = masterClock.enabled;
    bmlTracker.onFrame(
      nowMs: features.timestamp.toDouble(),
      bmlBpm: features.bmlBpm,
      bmlConf: features.bmlConf,
      bmlBeatAgeMs: features.bmlBeatAgeMs,
      bmlDownAgeMs: features.bmlDownAgeMs,
      bmlRunMs: features.bmlRunMs,
      bass: features.bands.isNotEmpty ? features.bands[0] : 0.0,
    );
    if (bmlTracker.active) {
      effectiveBpm = bmlTracker.bpm;
      if (bmlTracker.conf > effectiveConf) {
        effectiveConf = bmlTracker.conf;
      }
    }

    // issue-147 (dark bml_bridge): the seconds after a gap.
    gapBridge.onFrame(
      nowMs: features.timestamp.toDouble(),
      bass: features.bands.isNotEmpty ? features.bands[0] : 0.0,
      bpm: effectiveBpm,
      modelBpm: bmlTracker.active ? bmlTracker.bpm : null,
      // Sure = confident and read plainly, not folded from eighths.
      modelSure: bmlTracker.active &&
          bmlTracker.conf >= 0.7 &&
          (bmlTracker.rawBpm - bmlTracker.bpm).abs() <= 0.08 * bmlTracker.bpm,
    );
    final bridged = gapBridge.active && bmlTracker.tempoSrc;
    if (bridged) effectiveBpm = gapBridge.bpm;

    // issue-172 (dark fe_gap_keep_tempo): the tempo from before a hole.
    final kept = gapTempoHold.onFrame(
      nowMs: features.timestamp.toDouble(),
      bpm: effectiveBpm,
      sure: _beatClock.confidence == BeatConfidence.locked,
      modelBpm: features.bmlBpm,
      modelConf: features.bmlConf,
    );
    if (kept != null) effectiveBpm = kept;

    // PLL beat phase is continuous and never freezes — always prefer over IOI phase.
    var effectivePhase = bridged
        ? gapBridge.phase
        : bmlTracker.active
            ? bmlTracker.phase
            : (features.nativeBeatPhase ?? _beatDetector.beatPhase);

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

    // softPassage (breakdown / falling-energy) is computed earlier, before the
    // tempo dwell guard, so the floor-collapse guard can consult it. It extends
    // to the *start* of a fade (isEnergyFalling): a decreasing volume is almost
    // always a breakdown or outro, so the lock is protected from the first
    // quiet bar onward rather than after several bars of breakSection.
    _prevSoftPassage = softPassage;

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
    // No-sub-bass blend factor. Uses the previous frame's ratio EMA (updated
    // later in this function) — irrelevant at its ~7 s half-life. k = 0 when
    // the flag is off or the device is healthy → bit-exact legacy below.
    final nsbK = _nsbEnabled
        ? _nsbBlend *
            nsbDeficit(
              ratioEma: _subBassRatioEma,
              healthyBaseline: _subBassHealthyBaseline,
            )
        : 0.0;

    double spectralKickWeight = 1.0;
    final kickBands = features.bands;
    if (kickBands.length >= 6) {
      final bassE = kickBands[0] + kickBands[1];
      final totalE = bassE + kickBands[2] + kickBands[3] + kickBands[4] + kickBands[5];
      if (totalE > 0.002) {
        // No-sub-bass reweighting (nsb_*): with nothing below ~100 Hz the
        // legacy ratio pins the weight at 0.45 for the whole session —
        // permanently weakened phase correction. Blend toward bands[1]+flux
        // kick evidence by the continuous deficit.
        final bassRatio = nsbKickBassRatio(
          legacyRatio: bassE / totalE,
          band1: kickBands[1],
          totalE: totalE,
          flux: features.spectralFlux ?? 0.0,
          k: nsbK,
        );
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

    final bool isCalmOrBreak = _silentState || softPassage ||
        _sectionDetector.state == MusicalSection.breakSection;
    final dropSubBass = (_dropBandCombo && features.bands.length > 1)
        ? max(features.bands[0], (features.bands[0] + features.bands[1]) * 0.7)
        : (features.bands.isNotEmpty ? features.bands[0] : 0.0);
    final dropRms = _dropBandCombo
        ? max(features.rms, agResult.normalizedEnv)
        : features.rms;
    final dropRes = _dropRecovery.process(
      subBass: dropSubBass,
      rms: dropRms,
      isCalmOrBreakdown: isCalmOrBreak,
      nowMs: features.timestamp.toDouble(),
    );
    if (dropRes.triggered) {
      _beatClock.snapToPhase(0.0);
    }

    final double? effectiveNativeOsf = features.nativeOsf != null
        ? ((_clippingReconstructor.enabled && acrRes.isClipping
                ? acrRes.onset
                : features.nativeOsf!) *
            (_vocalScreamGate.enabled && vsgRes.isScream
                ? vsgRes.suppressionFactor
                : 1.0))
            .clamp(0.0, 1.0)
        : null;

    _beatClock.update(
      dtMs: deltaMs.clamp(1.0, 80.0),
      authoritativeBpm: _unifiedClock ? effectiveBpm : null,
      onsetStrength: _unifiedClock ? onsetForDetector : (effectiveNativeOsf ?? onsetForDetector),
      // Half-tempo fold: while folded the native PLL runs at 2× our grid, so
      // its phase advances twice per beat and its beat edges land on both the
      // true and the phantom beats. Its phase steer must remain muted so it
      // cannot steer the flywheel back to 2x. But a native beat tick near the
      // true downbeat (phase < 0.22 or > 0.78) confirms the structural beat,
      // allowing BeatClock to lock instead of starving in drifting.
      nativePhaseHint: htgFold == 1.0 ? features.nativeBeatPhase : null,
      nativeIsBeat: htgFold == 1.0
          ? (features.nativeIsBeat ?? false)
          : ((features.nativeIsBeat ?? false) &&
              (_beatClock.phase < 0.22 || _beatClock.phase > 0.78)),
      ioiBpm: _beatDetector.bpm * htgFold,
      // A histogram pinned at its own clamp is not evidence — feeding it here
      // put the flywheel in a tug-of-war (native steering toward 110 while the
      // railed IOI blend pulled toward 192, session 07-29 09:51: searching
      // 12.4 %, locked 0.82). Zero confidence disables the blend outright;
      // BeatClock's own relock gate then falls back to its conservative count.
      ioisConf: _railedIoiNow ? 0.0 : _beatDetector.bpmConfidence,
      nowMs: features.timestamp,
      softPassage: softPassage,
      spectralKickWeight: spectralKickWeight,
      sectionThreshBoost: sectionThreshBoost,
      // Native resonant-filter tempo hints — used inside BeatClock to do
      // consensus voting against the IOI histogram (agree → boost blend,
      // strong disagreement → suppress). Safe to pass null; BeatClock
      // falls back to legacy IOI-only behaviour when either is missing.
      // Half-tempo fold applies here too so the consensus vote sees the
      // folded tempo, not the doubled source value.
      nativeBpm: features.nativeTempoBpm == null
          ? null
          : features.nativeTempoBpm! * htgFold,
      nativeBpmConf: features.nativeTempoConf,
      nativeSalience: features.nativeSalience,
      // Sub-bass (20-60Hz) kick energy — used to learn which beat of the bar is
      // the musical downbeat so the bar counter anchors beat 0 to it. At weak
      // sub-bass (nsb_*) the accent source blends toward bands[1] (60-250 Hz).
      downbeatAccent: features.bands.length >= 2
          ? nsbDownbeatAccent(
              band0: features.bands[0],
              band1: features.bands[1],
              k: nsbK,
            )
          : (features.bands.isNotEmpty ? features.bands[0] : 0.0),
      // Silence flag — used only by the music-anchored warm-up gate to hold the
      // fast-lock window until the first non-silent frame (silent lead-in).
      isSilent: _silentState,
      // Saturation countermeasure: coast the grid on flattened-limiter frames,
      // but only for a bounded window after onset (see _satMaxHoldMs).
      phaseCorrGainMult: saturationGainMult(
        enabled: _satEnabled,
        saturating: isSaturating,
        msSinceOnset: _satOnsetMs >= 0
            ? (features.timestamp - _satOnsetMs).toDouble()
            : 0.0,
        maxHoldMs: _satMaxHoldMs,
        mult: _satGainMult,
      ),
    );

    if (_unifiedClock) {
      effectiveBpm = _beatClock.bpm;
      effectivePhase = _beatClock.phase;
    }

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

    _clarity.update(
      snr: gatingMask,
      bpmConfidence: unifiedConf,
      state: _beatClock.confidence,
      dtMs: deltaMs,
    );

    // Degradation index (dgi_*). Raw OSF on purpose — the gate must not
    // flatten the very distribution whose sharpness we measure. The onset-
    // threshold relief reaches BeatDetector on the NEXT frame (process()
    // already ran); irrelevant at the index's ≤ dgi_max_step_per_s slew.
    _degradation.update(
      snr: snr,
      osf: features.nativeOsf ?? agResult.normalizedOnset,
      clarity: _clarity.clarity,
      dtMs: deltaMs <= 0 ? 25.0 : deltaMs,
      isSilent: _silentState,
    );
    _beatDetector.degradationThreshMult =
        1.0 - _dgiOnsetRelief * _degradation.index;

    final subBassNow = features.bands.isNotEmpty ? features.bands[0] : 0.0;
    _deviceThresholds.update(
      osf: features.nativeOsf ?? 0.0,
      subBass: subBassNow,
      // dtn_ext_* session-percentile extension inputs (device parity).
      clarity: _clarity.clarity,
      nativeConf: features.nativeTempoConf,
      rms: features.rms,
    );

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
      final bool rawNativeTick = features.nativeIsBeat!;
      final bool nativeTick = htgFold == 1.0
          ? rawNativeTick
          : (rawNativeTick &&
              (_beatClock.phase < 0.22 || _beatClock.phase > 0.78));
      // Gate the raw native tick on LIVE evidence, not the flywheel lock state.
      // A coasting PLL keeps unifiedConf high through a beat-less passage, so
      // unifiedConf cannot tell a real beat from coast-through-silence — only
      // live signals can. Trust the grid when the native PLL is itself confident
      // (raw tempo conf) OR clarity (energy×conf EMA) shows live grid energy.
      // Both collapse when the music drops out, so ambient/breakdown ticks HOLD.
      final double rawNativeConf = features.nativeTempoConf ?? 0.0;
      // Degradation relief: in far/smeared acoustics the same evidence is
      // worth more — lower both floors proportionally (no-op at index 0).
      final dgiRelief = 1.0 - _dgiNativeRelief * _degradation.index;
      // Device parity (dtn_ext_*): floors self-normalized to this device's
      // own clarity / native-conf distributions, relax-only (see
      // DeviceThresholdNormalizer._relax). Inactive or flag off keeps the
      // static floors bit-exact.
      final confFloor = _deviceThresholds.nativeConfFloor(_nativeGateConf);
      final clarFloor = _deviceThresholds.clarityFloor(_nativeGateClarity);
      final bool gridTrusted = rawNativeConf >= confFloor * dgiRelief ||
          _clarity.clarity >= clarFloor * dgiRelief;
      effectiveIsBeat =
          (_nativeGateEnabled && nativeTick) ? gridTrusted : nativeTick;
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
    if (_unifiedClock) {
      effectiveIsBeat = !_silentState && _beatClock.didBeatFire &&
          features.timestamp - _canonicalLastBeatMs >= 0.65 * 60000 / effectiveBpm;
    }
    if (dropRes.triggered) {
      effectivePhase = 0.0;
      effectiveIsBeat = true;
    }
    if (effectiveIsBeat) {
      _canonicalLastBeatMs = features.timestamp;
      _beatSerial++;
    }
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
          !_unifiedClock && bpmVel.abs() > 0.2) {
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

    _sectionDetector.process(energyLevel: _smoothEnergy, rawRms: features.rms,
        subBass: dropSubBass,
        barIndex: _beatClock.barIndex, nowMs: features.timestamp);
    final highEnergy = bands.length >= 6 ? (bands[4] + bands[5]) * 0.5 : 0.0;
    final bddRes = buildupDrop.process(
      nowMs: features.timestamp.toDouble(),
      rawRms: features.rms,
      subBass: dropSubBass,
      highEnergy: highEnergy,
      spectralCentroid: centroid.clamp(0.0, 1.0),
    );

    // ── SingleMasterClock (issue-145, `smc_enabled`) ──────────────────────
    final nowD = features.timestamp.toDouble();
    final smcKickEnergy = bands.length >= 2
        ? (0.60 * dropSubBass + 0.40 * bands[1]).clamp(0.0, 1.0)
        : dropSubBass;
    final smcKickRise = (smcKickEnergy - _prevSmcKickEnergy).clamp(0.0, 1.0);
    _prevSmcKickEnergy = smcKickEnergy;
    if (masterClock.enabled) {
      clockFeed.onFrame(
        nowMs: nowD,
        rms: features.rms,
        modelBpm: features.bmlBpm,
        modelConf: features.bmlConf,
        modelBeatAgeMs: features.bmlBeatAgeMs,
        modelDownAgeMs: features.bmlDownAgeMs,
        trackerBpm: bmlTracker.active ? bmlTracker.bpm : null,
        trackerBeatAgeMs: bmlTracker.bpm > 0
            ? bmlTracker.phase * 60000.0 / bmlTracker.bpm
            : 0.0,
        trackerHalfBeats: bmlTracker.halfBeats(nowD),
        fold: bmlTracker.foldToRange,
        minConf: bmlTracker.minConf,
        beatsPerBar: _beatClock.beatsPerBar,
        sub: bands.isNotEmpty ? bands[0] : 0.0,
        bass: bands.length > 1 ? bands[1] : 0.0,
        sureness: heardSureness,
      );
      if (clockFeed.doubts) bmlTracker.reset();
      if (masterClock.kicks && smcKickRise >= 0.22 && smcKickEnergy >= 0.45) {
        masterClock.fuseDspKickOnset(
          kickStrength: smcKickEnergy,
          nowMs: nowD,
        );
      }
    }
    // The beat itself is published without any lead; the lead is in the two
    // beat numbers only, so nobody can take it twice.
    final smcActive = clockFeed.leads(nowD);
    final smcLocked = smcActive && clockFeed.locked(nowD);
    final smcBar = smcLocked ? masterClock.beatInBar : -1;
    final publishedBpm = smcLocked ? masterClock.bpm : effectiveBpm;
    final publishedPhase =
        smcLocked ? masterClock.beatPhaseFrac : effectivePhase;
    final publishedMsToNext =
        smcLocked ? masterClock.msToNextBeat : msToNextBeatCalc;

    // ── Phase 2: HypermeterTracker, StructureClassifier, HarmonicChangeGate ─
    final bmlDownEdge =
        features.bmlDownAgeMs != null &&
        features.bmlDownAgeMs! >= 0.0 &&
        features.bmlDownAgeMs! <= 45.0;
    final phraseRes = hypermeter.process(
      nowMs: nowD,
      isDownbeatEdge: bmlDownEdge || isDownbeatEdge,
      beatInBar: currentBeatInBar,
      beatPhase: publishedPhase,
      subBass: dropSubBass,
      bands: bands,
      onset: onsetForDetector,
      harmonicFlux: features.harmonicFlux,
      beatsPerBar: _beatClock.beatsPerBar,
    );
    final midBandEnergy = bands.length >= 5
        ? ((bands[2] + bands[3] + 0.5 * bands[4]) / 2.5).clamp(0.0, 1.0)
        : 0.0;
    final stcRes = structureClassifier.process(
      nowMs: nowD,
      rawRms: features.rms,
      subBass: dropSubBass,
      midBandEnergy: midBandEnergy,
      highEnergy: highEnergy,
      spectralCentroid: centroid.clamp(0.0, 1.0),
      bpm: publishedBpm > 0 ? publishedBpm : 120.0,
      tensionMemory: musicalStateEngine.state.tensionMemory,
      beatsToBoundary: phraseRes.beatsToBoundary,
      phraseConfidence: phraseRes.phraseConfidence,
      breathElapsedSec: musicalStateEngine.breathElapsedSec,
    );

    // ── UnifiedMusicalState (issue-145, `ums_enabled`) ────────────────────
    final UnifiedMusicalState? unifiedState = musicalStateEngine.enabled
        ? musicalStateEngine.update(
            nowMs: nowD,
            rawRms: features.rms,
            subBass: dropSubBass,
            highEnergy: highEnergy,
            spectralCentroid: centroid.clamp(0.0, 1.0),
            bpm: publishedBpm > 0 ? publishedBpm : 120.0,
            bmlConfidence:
                (features.bmlConf != null && features.bmlConf! > 0)
                    ? features.bmlConf!
                    : effectiveConf,
            bankSalience: features.nativeSalience ?? 0.0,
            clockPhaseVariance: masterClock.phaseVariance,
            phraseProgress: phraseRes.phraseProgress,
            beatsToBoundary: phraseRes.beatsToBoundary,
            phraseConfidence: phraseRes.phraseConfidence,
            harmonicFlux: features.harmonicFlux,
            chromaEntropy: features.chromaEntropy,
            externalTension:
                structureClassifier.enabled ? stcRes.tensionRaw : null,
            outroScore:
                structureClassifier.enabled ? stcRes.outroScore : null,
            preDropScore:
                structureClassifier.enabled ? stcRes.preDropScore : null,
          )
        : null;

    final harmonicChangeEdge = harmonicGate.process(
      nowMs: nowD,
      harmonicFlux: features.harmonicFlux,
      chromaEntropy: features.chromaEntropy,
      pulseConfidence: unifiedState?.pulseConfidence ?? effectiveConf,
      beatPeriodSec: unifiedState?.beatPeriodSec ??
          (publishedBpm > 0 ? 60.0 / publishedBpm : 0.5),
    );

    final resolvedSection = unifiedState != null
        ? switch (unifiedState.section) {
            UnifiedSection.buildup || UnifiedSection.preDropBreath =>
              MusicalSection.buildup,
            UnifiedSection.drop => MusicalSection.drop,
            UnifiedSection.introCalm ||
            UnifiedSection.outro ||
            UnifiedSection.silence => MusicalSection.breakSection,
            UnifiedSection.groove => MusicalSection.steady,
          }
        : buildupDrop.enabled
            ? switch (bddRes.state) {
                BddState.buildup || BddState.preDropBreath =>
                  MusicalSection.buildup,
                BddState.drop => MusicalSection.drop,
                BddState.steady => _sectionDetector.state == MusicalSection.breakSection
                    ? MusicalSection.breakSection
                    : MusicalSection.steady,
              }
            : _sectionDetector.state;
    final isDrop = _sectionDetector.consumeDropEdge() ||
        dropRes.triggered ||
        bddRes.dropEdge ||
        (unifiedState?.isDropEdge ?? false);
    final preDropBreathNow = unifiedState != null
        ? unifiedState.section == UnifiedSection.preDropBreath
        : bddRes.isPreDropBreath;

    // Half-tempo guard evidence step: judged on the FINAL fused values of this
    // frame (folded bpm, flywheel phase, gated onset). The decision feeds the
    // NEXT frame's htgFold — one frame of latency is irrelevant at 30–60 Hz.
    rawSourceBpmForHtg = (htgFold != 1.0 && effectiveBpm > 0)
        ? effectiveBpm / htgFold
        : effectiveBpm;
    halfTempoGuard.step(
      nowMs: features.timestamp.toDouble(),
      bpm: effectiveBpm,
      rawSourceBpm: rawSourceBpmForHtg,
      locked: _beatClock.confidence == BeatConfidence.locked,
      drifting: _beatClock.confidence == BeatConfidence.drifting,
      phase: _beatClock.phase,
      gatedOnset: (agResult.normalizedOnset * gatingMask).clamp(0.0, 1.0),
    );

    // ── Visual boredom detector ──────────────────────────────────────────
    // Run after the section detector so the drop edge is final.
    final boredomVerdict = _boredom.tick(BoredomInput(
      nowMs: features.timestamp,
      beatIntensity: _beatIntensity,
      profile: _currentProfile,
      isDropEdge: isDrop,
    ));

    return AnalyzedAudio(
      raw: features,
      normalizedEnv: agResult.normalizedEnv,
      normalizedOnset: agResult.normalizedOnset,
      normalizedRms: agResult.normalizedRms,
      bpm: publishedBpm,
      bpmConfidence: smcLocked
          ? (clockFeed.fresh(nowD) ? max(effectiveConf, 0.85) : 0.55)
          : smcActive
              ? min(unifiedConf, 0.20)
              : unifiedConf, // v1.1.2: fused native PLL + flywheel state
      beatPhase: publishedPhase,
      isBeat: smcLocked ? masterClock.screenBeatEdge : effectiveIsBeat,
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
      msToNextBeat: publishedMsToNext,
      beatClockState: smcActive
          ? (smcLocked ? BeatConfidence.locked : BeatConfidence.searching)
          : _beatClock.confidence,
      flywheelPhase: _beatClock.phase,
      bpmVelocity: _beatClock.bpmVelocity,
      onsetThreshold: _beatDetector.adaptiveOnsetThreshold,
      barIndex: _beatClock.barIndex,
      beatInBar: smcBar >= 0 ? smcBar : currentBeatInBar,
      beatsPerBar: _beatClock.beatsPerBar,
      isDownbeat: isDownbeatEdge,
      beatIntensity: _beatIntensity,
      pipelineState: verdict.state,
      pluginFrozen: verdict.pluginFrozen,
      clarity: _clarity.clarity,
      gridTrust: _clarity.gridTrust,
      osfTrigger: _deviceThresholds.osfTrigger,
      subBassTrigger: _deviceThresholds.subBassTrigger,
      // Phase 0: snapshot the gate internals computed above (snr/mask/nf) so
      // telemetry can correlate gate health with loudness. Observational only.
      gateSnr: snr,
      gatingMask: gatingMask,
      gateNoiseFloor: nf,
      gateKneeMargin: snr - _ngKnee,
      degradationIndex: _degradation.index,
      bpmSourceIsNative: _useNativeBpm,
      dartBpm: _beatDetector.bpm,
      dartBeatPhase: _beatDetector.beatPhase,
      nativeOctaveSuspect: _nativeOctaveGuard.suspect,
      nativeOctaveReason: _nativeOctaveGuard.suspectReason,
      nativeBpmRaw: _nativeBpmSeen,
      beatSerial: _beatSerial,
      musicalSection: resolvedSection,
      isDropEdge: isDrop,
      visualRotateHint: boredomVerdict.urgency,
      liveConf: effectiveConf,
      gatedOsf: onsetForDetector,
      accentCycle: _beatClock.accentProfile.cycle,
      accentPhase: _beatClock.accentProfile.phase,
      accentContrast: _beatClock.accentProfile.contrast,
      bmlActive: bmlTracker.active || (gapBridge.active && bmlTracker.tempoSrc),
      modelRawBpm: features.bmlBpm ?? 0,
      modelRawConf: features.bmlConf ?? 0,
      gridAnchor: gapBridge.anchors,
      isPreDropBreath: preDropBreathNow,
      unifiedState: unifiedState,
      smcScreenBeatEdge: smcLocked && masterClock.screenBeatEdge,
      smcTorchBeatEdge: smcLocked && masterClock.torchBeatEdge,
      smcTorchPhase: smcLocked ? masterClock.torchPhaseFrac : 0.0,
      smcActive: smcActive,
      smcLocked: smcLocked,
      smcBarSure: smcLocked && masterClock.barSure,
      smcHold: smcActive && clockFeed.holding(nowD),
      smcScreenBeat: masterClock.screenBeat,
      smcTorchBeat: masterClock.torchBeat,
      smcScreenLeadMs: masterClock.screenLeadTotalSec * 1000,
      smcTorchLeadMs: masterClock.torchLeadTotalSec * 1000,
      isHarmonicChangeEdge: harmonicChangeEdge,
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
    final dbc = (cfg['drop_band_combo'] as num?)?.toDouble();
    if (dbc != null) _dropBandCombo = dbc >= 0.5;
    final fresh = cfgDouble(cfg, 'show_fresh_analyzer');
    if (fresh != null) _freshPerShow = fresh >= 0.5;
    _unifiedClock = (cfg['aa_unified_clock'] as num? ?? 0) >= 0.5;
    _timeBased = (cfg['aa_time_based'] as num? ?? 0) >= 0.5;
    _sectionDetector.timeBased = _timeBased;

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

    final confAccept = (cfg['conf_accept'] as num?)?.toDouble();
    if (confAccept != null) _beatDetector.setConfAcceptFloor(confAccept);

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
    final aaNativeGate = (cfg['aa_native_gate_enabled'] as num?)?.toDouble();
    if (aaNativeGate != null) _nativeGateEnabled = aaNativeGate >= 0.5;
    final srcHyst = (cfg['aa_bpm_src_hyst_enabled'] as num?)?.toDouble();
    if (srcHyst != null) _bpmSrcHystEnabled = srcHyst >= 0.5;
    final dwellBypassConf = (cfg['aa_dwell_bypass_conf'] as num?)?.toDouble();
    if (dwellBypassConf != null) {
      _dwellBypassConf = dwellBypassConf.clamp(0.30, 1.0);
      _dwell.bypassConf = _dwellBypassConf;
    }
    final tempoDwell = (cfg['aa_tempo_dwell_enabled'] as num?)?.toDouble();
    if (tempoDwell != null) _tempoDwellEnabled = tempoDwell >= 0.5;
    _dwell.applyRemoteConfig(cfg);
    _nativeGateConf    = (cfg['aa_native_gate_conf']    as num?)?.toDouble() ?? _nativeGateConf;
    _nativeGateClarity = (cfg['aa_native_gate_clarity'] as num?)?.toDouble() ?? _nativeGateClarity;
    _beatIntensityFloor         = (cfg['aa_beat_intensity_floor']          as num?)?.toDouble() ?? _beatIntensityFloor;
    _beatIntensityFallbackFloor = (cfg['aa_beat_intensity_fallback_floor'] as num?)?.toDouble() ?? _beatIntensityFallbackFloor;
    _beatIntensityHalfLifeMs    = (cfg['aa_beat_intensity_halflife_ms']    as num?)?.toDouble() ?? _beatIntensityHalfLifeMs;
    _peakReleasePerSec          = (cfg['aa_peak_release_per_sec']          as num?)?.toDouble() ?? _peakReleasePerSec;
    // Adaptive noise floor (deploy-polish 2026-07-03). aa_nf_adapt_enabled=0
    // restores the pure calibrator/0.015 floor.
    final nfAdapt = (cfg['aa_nf_adapt_enabled'] as num?)?.toDouble();
    if (nfAdapt != null) _nfAdaptEnabled = nfAdapt >= 0.5;
    final nfMult = (cfg['aa_nf_floor_mult'] as num?)?.toDouble();
    if (nfMult != null) _nfFloorMult = nfMult.clamp(1.0, 3.0);
    final nfAbsMin = (cfg['aa_nf_abs_min'] as num?)?.toDouble();
    if (nfAbsMin != null) _nfAbsMin = nfAbsMin.clamp(0.0005, 0.005);
    final railedGuard = (cfg['aa_railed_ioi_guard'] as num?)?.toDouble();
    if (railedGuard != null) _railedIoiGuard = railedGuard >= 0.5;
    final vf = (cfg['vocal_filter_enabled'] as num?)?.toDouble();
    if (vf != null) _vocalFilterEnabled = vf >= 0.5;

    // Saturation countermeasure 2026-07-27 (dark-launched, default OFF).
    final satEnabled = (cfg['sat_enabled'] as num?)?.toDouble();
    if (satEnabled != null) _satEnabled = satEnabled >= 0.5;
    _satGainMult = ((cfg['sat_gain_mult'] as num?)?.toDouble() ?? _satGainMult)
        .clamp(0.2, 1.0);
    _satMaxHoldMs =
        ((cfg['sat_max_hold_ms'] as num?)?.toDouble() ?? _satMaxHoldMs)
            .clamp(500.0, 20000.0);
    // No-sub-bass mode 2026-07-27 (dark-launched, default OFF).
    final nsbEnabled = (cfg['nsb_enabled'] as num?)?.toDouble();
    if (nsbEnabled != null) _nsbEnabled = nsbEnabled >= 0.5;
    _nsbBlend =
        ((cfg['nsb_blend'] as num?)?.toDouble() ?? _nsbBlend).clamp(0.0, 1.0);
    // Degradation index 2026-07-27 (dark-launched dgi_enabled, default OFF).
    _degradation.applyRemoteConfig(cfg);
    _dgiNativeRelief =
        ((cfg['dgi_native_relief'] as num?)?.toDouble() ?? _dgiNativeRelief)
            .clamp(0.0, 0.5);
    _dgiOnsetRelief =
        ((cfg['dgi_onset_relief'] as num?)?.toDouble() ?? _dgiOnsetRelief)
            .clamp(0.0, 0.3);

    // SP1 — clarity estimator decay + device-threshold normalizer tuning.
    _clarity.gridDecayMs         = (cfg['clar_grid_trust_decay_ms'] as num?)?.toDouble() ?? _clarity.gridDecayMs;
    _deviceThresholds.percentile = (cfg['dtn_osf_percentile']       as num?)?.toDouble() ?? _deviceThresholds.percentile;
    _deviceThresholds.osfFloor   = (cfg['dtn_osf_floor']            as num?)?.toDouble() ?? _deviceThresholds.osfFloor;
    // dtn_ext_* session-percentile extension 2026-07-27 (dark-launched).
    _deviceThresholds.applyRemoteConfig(cfg);

    // Fan out to child DSP components.
    halfTempoGuard.applyRemoteConfig(cfg);
    _bex.applyRemoteConfig(cfg);
    _octRelease.applyRemoteConfig(cfg);
    _bankVeto.applyRemoteConfig(cfg);
    _consensus.applyRemoteConfig(cfg);
    jumpHold.applyRemoteConfig(cfg);
    rangeFold.applyRemoteConfig(cfg);
    supportGate.applyRemoteConfig(cfg);
    bmlTracker.applyRemoteConfig(cfg);
    gapBridge.applyRemoteConfig(cfg);
    gapTempoHold.applyRemoteConfig(cfg);
    _bpHold.applyRemoteConfig(cfg);
    final bexSrc = (cfg['bex_tempo_src'] as num?)?.toDouble();
    if (bexSrc != null) _bexTempoSrc = bexSrc >= 0.5;
    final bexHoldMax = (cfg['bex_hold_max_ms'] as num?)?.toDouble();
    if (bexHoldMax != null) {
      _bexHoldMaxMs = bexHoldMax <= 0.0 ? 0.0 : bexHoldMax.clamp(0.0, 60000.0);
    }
    final silFlush = (cfg['aa_silence_flush_ms'] as num?)?.toDouble();
    if (silFlush != null) {
      _silenceFlushMs = silFlush <= 0.0 ? 0.0 : silFlush.clamp(0.0, 30000.0);
    }
    _nativeOctaveGuard.applyRemoteConfig(cfg);
    _tempoFloorGuard.applyRemoteConfig(cfg);
    _venueCalibrator.applyRemoteConfig(cfg);
    _beatDetector.applyRemoteConfig(cfg);
    _beatDetector.tempoOctaveArbiter.applyRemoteConfig(cfg);
    _beatClock.applyRemoteConfig(cfg);
    _pulseDetector.applyRemoteConfig(cfg);
    _autoGain.applyRemoteConfig(cfg);
    _clippingReconstructor.applyRemoteConfig(cfg);
    _muffledMic.applyRemoteConfig(cfg);
    _vocalScreamGate.applyRemoteConfig(cfg);
    _dropRecovery.applyRemoteConfig(cfg);
    buildupDrop.applyRemoteConfig(cfg);
    masterClock.applyRemoteConfig(cfg);
    musicalStateEngine.applyRemoteConfig(cfg);
    harmonicGate.applyRemoteConfig(cfg);
    structureClassifier.applyRemoteConfig(cfg);
    hypermeter.applyRemoteConfig(cfg);
  }

  void _applyCalibration(CalibrationSettings s) {
    _autoGain.setTargetRms(s.gainTarget);
    _beatDetector.setSensitivity(s.onsetSensitivityMultiplier);
    _beatDetector.setBpmDecayBase(s.bpmDecayBase);
  }

  /// Reset all state (e.g. when audio restarts).
  void reset() {
    _beatSerial = 0; _canonicalLastBeatMs = -10000; _timeFrameMs = -1;
    _beatDetector.reset();
    _autoGain.reset();
    _clippingReconstructor.reset();
    _muffledMic.reset();
    _vocalScreamGate.reset();
    _dropRecovery.reset();
    buildupDrop.reset();
    clockFeed.reset();
    heardSureness = 1;
    musicalStateEngine.reset();
    harmonicGate.reset();
    structureClassifier.reset();
    hypermeter.reset();
    _prevSmcKickEnergy = 0.0;
    _pulseDetector.reset();
    _venueCalibrator.reset();
    _nfTracker.reset();
    _bpPresence.reset();
    _bpHold.reset();
    _bankVeto.reset();
    _consensus.reset();
    jumpHold.reset();
    rangeFold.reset();
    supportGate.reset();
    bmlTracker.reset();
    _period.reset();
    _periodNextMs = -1;
    _periodBpm = 0;
    _periodLagMs = 0;
    _periodClarity = 0;
    _beatClock.reset();
    _degradation.reset();
    _sectionDetector.reset();
    _tempoFloorGuard.reset();
    halfTempoGuard.reset();
    _nativeOctaveGuard.reset();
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
    _satOnsetMs = -1;
    _peakComposite = 0.0;
    _beatIntensity = 0.0;
    _silentState = false;
    _prevSoftPassage = false;
    _watchdog.reset();
    _boredom.reset();
    _bexUnstableElapsedMs = 0;
    _silenceElapsedMs = 0;
    _lastBexTimestamp = -1;
  }
}

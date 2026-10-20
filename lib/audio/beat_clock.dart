import 'dart:typed_data';
import '../core/dsp_params.dart';

import 'accent_profile.dart';
import 'grid_phase_bias.dart';
import 'transient_guard.dart';

// Continuous flywheel BPM clock with hysteresis-based confidence states.
//
// Runs independently of onset detection — phase advances every frame
// so beat events fire even during musical breakdowns with no transients.
//
// Three confidence states with asymmetric hysteresis (see defaults in class):
//   locked → drifting: 6 consecutive missed crossings (tunable)
//   drifting → locked: 5 consecutive confirmed crossings
//   drifting → searching: 10 consecutive misses; searching → drifting: 2–4 confirms

/// Confidence level of the [BeatClock]'s tempo lock.
enum BeatConfidence {
  /// Strongly phase-locked: 5+ consecutive confirmed beats, low phase error.
  /// Use tightest filtering — pre/post-beat transients blocked.
  locked,

  /// Tracking but uncertain: some missed beats or phase drift detected.
  /// Use medium filtering — near-beat pulses only.
  drifting,

  /// Lost tracking: 8+ consecutive missed beats. Resetting aggressively.
  /// Use widest filtering — all trigger sources active.
  searching,
}

/// Continuous flywheel BPM clock.
///
/// Call [update] once per audio analysis frame. Returns true when a beat fires.
/// Exposes [confidence], [phase], and [bpm] for downstream consumers.
class BeatClock {
  // Transient guard — prevents single loud claps/applause from disturbing
  // the established beat grid while locked. Requires [TransientGuard._required]
  // prior off-beat events before allowing full phase correction.
  final _transientGuard = TransientGuard();

  /// Which beat of a repeating group carries the main drum (ap_enabled, dark).
  /// Fed the same per-beat accent as the downbeat anchor below, but it MEASURES
  /// the group length instead of assuming [_beatsPerBar]. Public so the
  /// analyzer can publish its verdict and fan config out to it.
  final AccentProfile accentProfile = AccentProfile();

  /// Closed-loop integral phase bias (dark-launched, bc_bias_enabled).
  /// Fed goff samples by AudioAnalyzer.addGridOffsetSample; applied each
  /// frame after the proportional corrections below.
  final GridPhaseBias gridPhaseBias = GridPhaseBias();

  /// Optional callback fired each time TransientGuard rejects an off-beat
  /// native PLL event. Wired by AudioAnalyzer to BetaTelemetryService so that
  /// the audio layer does not depend on the telemetry layer directly.
  void Function()? onTransientGuardReject;
  BeatConfidence _confidence = BeatConfidence.searching;
  double _phase = 0.0;   // 0–1, 0.0 = on the beat
  double _bpm = 120.0;
  double _prevBpm = 0.0;       // BPM at previous frame (for velocity calculation)
  double _bpmVelocity = 0.0;   // smoothed BPM change rate in BPM/second (+ = accelerating)

  int _missedBeats = 0;
  int _confirmedBeats = 0;

  int _lastBeatMs = 0;
  double _prevPhase = 0.0;

  // Captures the most recent [update] return so downstream consumers (e.g.
  // AudioAnalyzer.effectiveIsBeat) can read the flywheel beat event without
  // threading a second return channel through every call site.
  bool _lastBeatFired = false;

  // Counts consecutive frames that fired via the synthetic phase-wrap path
  // while in [BeatConfidence.searching]. Used to keep visuals alive during
  // extended low-confidence passages without promoting the state machine.
  int _syntheticBeatsInSearching = 0;

  // ── Bar counting (P2) ─────────────────────────────────────────────────────
  // `_beatInBar` cycles 0..beatsPerBar-1. A new beat (phase rollover) bumps
  // it by one; when it wraps, `_barIndex` increments. Bar 0 / beat 0 is by
  // definition the first detected beat. On state transitions to searching
  // the phase is unreliable so we pause counting until locked again.
  int _beatsPerBar = 4;
  int _beatInBar = 0;
  int _barIndex = 0;

  // ── Bass-accent downbeat anchoring (A) ─────────────────────────────────────
  // The bar counter above is arbitrary: beat 0 is simply the first beat after
  // lock, with no relation to the musical downbeat. That makes `isDownbeat`
  // (and every effect gate built on it) land on a random beat of the bar, and
  // it can sit on the off-beat — the root cause of "swaps on the wrong beat".
  //
  // Fix (non-destructive): keep a per-slot EMA of the bass/kick accent sampled
  // at each beat. In real dance music the musical downbeat carries the loudest
  // kick, so once a slot is *consistently* the loudest we rotate the bar label
  // so that slot becomes beat 0. Tempo, phase and lock logic are untouched —
  // we only relabel which beat we call the downbeat. Gated behind clear-winner
  // margin + multi-bar stability so noise can't flip the alignment.
  bool _downbeatAnchorEnabled = true;
  // Per-slot EMA of bass accent, indexed by current beatInBar label (max 8).
  final Float64List _beatAccent = Float64List(8);
  // EMA smoothing for the per-slot accent (per beat occurrence).
  double _accentAlpha = 0.25;
  // Winning slot must exceed the mean accent by this factor to count as a
  // clear downbeat candidate (avoids reacting to small slot-to-slot noise).
  double _accentMargin = 1.30;
  // Consecutive bars the same slot must win before we rotate the labels.
  int _accentStableBarsNeeded = 3;
  int _accentWinnerCandidate = -1;
  int _accentWinnerStableBars = 0;

  // ── Tunable parameters (remotely configurable via dsp_version_config) ────
  // Defaults match the original hard-coded values.
  // Range widened 60→40 so slow ballads / ambient / downtempo (≈45–55 BPM)
  // can lock tempo. Below 40 we treat as "no rhythm" and let searching state
  // gate visual swaps.
  // Max restored toward the original 200: a 160 cap stranded real genres
  // (DnB/footwork ~170–180 BPM) and made IOI/flywheel fight the clamp — felt
  // like “no lock”.  Octave doubling (90→180) is handled by the IOI histogram
  // + beat detector; fleet [dsp_version_config] can still lower via bc_bpm_max.
  double _bpmClampMin   = 40.0;
  double _bpmClampMax   = 200.0;
  // IOI blend weights
  double _blendLocked   = 0.03;
  double _blendDrifting = 0.08;
  double _blendSearching = 0.30;
  // Native PLL phase steering
  double _steerLocked   = 0.05;
  double _steerDrifting = 0.15;
  double _steerSearching = 0.30;
  // Onset phase correction
  double _corrLocked    = 0.08;
  double _corrDrifting  = 0.25;
  double _corrSearching = 0.50;
  // Onset strength threshold for phase correction
  // Locked threshold lowered 0.55→0.50: 6/19 sessions were in quiet venues
  // where beats may not reach 0.55 normalised amplitude, causing the locked
  // detector to under-count good beats and become unnecessarily unstable.
  double _onsetThreshLocked   = 0.50;
  double _onsetThreshDrifting = 0.45;
  double _onsetThreshSearching = 0.35;
  // Refractory as fraction of beat period
  double _refractoryPct = 0.55;
  // State machine transition thresholds (tuned vs legacy 3 / 5 / 8 / 4):
  // - locked→drifting: 8 misses — raised from 6 so short breakdowns / vocal
  //   sections (4 s at 120 BPM) don't demote an otherwise good lock.
  // - drifting→locked: 4 confirms — reduced from 5 for faster visual re-lock;
  //   guarded by confirmOnsetThresh=0.45 so noise bursts can't false-lock.
  int _missLockedToDrifting    = 8;
  int _missDriftingToSearching = 10;
  int _confirmDriftingToLocked = 4;
  // Default lowered 4 → 2 so tempo re-locks within ~1 s at 120 BPM instead of
  // ~2 s. Guarded by [_minIoiConfForFastRelock] below so noise bursts cannot
  // false-lock: when IOI confidence is low we require the legacy 4-beat gate.
  int _confirmSearchingToDrifting = 2;
  // Minimum IOI confidence required to accept the fast (2-beat) path.
  // Below this we fall back to the conservative 4-beat confirm count.
  // Slightly below 0.30 so typical venue IOI (~0.25–0.28) can still exit
  // searching quickly without waiting for 4 beats.
  double _minIoiConfForFastRelock = 0.24;
  // Onset confirmation threshold (for confirmed/missed counting)
  double _confirmOnsetThresh = 0.45;
  // Soft-passage: subtract from confirm threshold (breakdowns / quiet vocals).
  double _softPassageConfirmDelta = 0.10;
  // Extra missed beats required for state demotion when [softPassage] is true.
  int _softPassageMissBonus = 3;
  // Locked onset correction scale when native PLL does not agree (snare vs kick grid).
  double _lockedCorrDisagreeScale = 0.38;
  double _phaseAnchor = 0.0;
  // Confirmation window, as a fraction of the beat period. 0 = off: the onset
  // branch at :683 is evaluated on the single ~21 ms frame the phase crossing
  // lands in, while `onsetStrength` (gatedOsf) is a one-frame impulse that is
  // above 0.28 on only 3.5–7.3 % of frames. The two have to coincide exactly or
  // the branch cannot fire at all — golden trace b3_124_house replays with
  // confirmsByOnset == 0 against confirmsByNative == 162. A window admits the
  // impulse on either side of the crossing instead.
  double _confirmWindowFrac = 0.0;
  double _lastStrongOnsetMs = -1e9;
  // Time of the miss that a late onset is still allowed to convert, or < 0 when
  // there is none pending.
  double _pendingMissMs = -1.0;
  bool _pendingMissDecremented = false;
  int _priorHitsBeforeMiss = 0;

  // ── nat_salience_lock (dark, default off) ───────────────────────────────
  // Lock is currently reachable on material that has no beat in it: replayed
  // offline, 90 s of pink noise reaches `locked` 97.8 % of the time and fires
  // 146 colour swaps. Neither native confidence nor onset confirmation stops
  // it — pink noise produces onsets at every lag, so a grid of ANY tempo gets
  // confirmed. The tempo bank does know the difference, but only in a quantity
  // it never published: the winner against the MEAN of the bank.
  // Measured (tools/native_sim.dart, golden WAVs): pink 1.11, speech 1.84,
  // open-hat 2.69, house 4.13, plain kick 10.2-21.2. The default sits between
  // speech and the weakest music, with a 0.4 hysteresis band so a passage that
  // dips does not flap the state.
  bool _salienceLock = false;
  double _salienceMin = 2.30;
  // Smoothed, because the per-frame ratio is noisy. ~1 s at the 21 ms feature
  // rate. 0 = nothing seen yet, which never gates.
  double _salienceEma = 0.0;
  bool _salienceSeen = false;

  // Velocity smoothing alpha
  double _velocityAlpha = 0.08;

  // ── Native↔IOI consensus voting ─────────────────────────────────────────
  // When the IOI histogram BPM and the native resonant-filter BPM agree
  // within ±[_consensusAgreeBpm] BPM and both have usable confidence, we
  // multiply the IOI blend weight by [_consensusBoost] for that frame so
  // BeatClock converges faster on the agreed-upon tempo. When they strongly
  // disagree (> [_consensusDisagreeBpm]) AND both reach [_consensusMinConf],
  // the IOI blend for the frame is suppressed (×[_consensusSuppress]) so
  // a single noisy histogram peak cannot drag the flywheel off tempo.
  // Defaults are conservative — disagreement gate only fires when both
  // sources are confident, so warmup behaviour is unchanged.
  double _consensusAgreeBpm    = 3.0;
  double _consensusDisagreeBpm = 10.0;
  double _consensusMinConf     = 0.35;
  double _consensusBoost       = 2.0;
  double _consensusSuppress    = 0.25;

  // ── Octave-jump gate (BeatClock-level) ──────────────────────────────────
  // BeatDetector already has octave stickiness inside the IOI histogram
  // ([_resolveHistogramPeak]). Mirror that one frame later, here, so a
  // noisy ioiBpm that still slipped past the histogram gate cannot drag a
  // locked clock by 2× per frame. When locked and the proposed blend would
  // be a clean 1/2× or 2× jump, require ioisConf >= [_octaveJumpMinConf]
  // before accepting it.
  double _octaveJumpMinConf = 0.65;

  // ── Fast warm-up after reset ────────────────────────────────────────────
  // The first [_warmupMs] of a session typically contain pre-show silence,
  // crowd noise, then the opening kick. During this window we use a smaller
  // confirm count to reach `locked` so the visual stops feeling "asleep" on
  // the first 1–2 bars. After the window expires the normal counts apply.
  // Set to 0 via remote config to disable.
  int _warmupMs = 8000;
  int _warmupConfirmDriftingToLocked = 3;
  int _msSinceReset = 0;

  // ── Music-anchored warm-up (dark-launched, default OFF) ─────────────────
  // Problem observed in telemetry: a pre-show silent lead-in (e.g. 10 s of
  // silence before the first track starts) consumes the warm-up window while
  // there is nothing to lock onto. By the time music begins, [_msSinceReset]
  // has already passed [_warmupMs], so the fast-lock help is gone exactly when
  // it is needed — the opening bars feel "asleep".
  //
  // When enabled (`bc_warmup_music_anchored >= 0.5`), the warm-up clock does
  // not start until the first non-silent frame is seen. Mid-song breaks do NOT
  // re-extend it: once music has been observed the clock runs to completion.
  // Default OFF preserves the legacy reset-anchored behaviour bit-for-bit.
  bool _warmupMusicAnchored = false;
  bool _warmupMusicSeen = false;

  /// `bc_same_tempo_prior` (2026-09-26, dark). After the clock falls to
  /// searching, the first hypothesis is "the same tempo as before" (±3 %): if
  /// it holds, 3 confirmed beats lock straight away instead of walking
  /// searching → drifting → locked. A new tempo takes the existing path.
  /// Golden t4 (8 s break, same grid): the clock needed ~3 s in drifting
  /// after the beat returned although the tempo never changed.
  bool _sameTempoPrior = false;
  double _priorBpm = 0;
  int _priorHits = 0; // confirmations since the return, searching or drifting

  /// Locks taken through the same-tempo prior — `prior_lock` telemetry.
  int get priorLocks => _priorLocks;
  int _priorLocks = 0;
  static const double _priorTol = 0.03;
  static const int _priorConfirms = 3;

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _bpmClampMin   = (cfg['bc_bpm_min']    as num?)?.toDouble() ?? _bpmClampMin;
    _bpmClampMax   = (cfg['bc_bpm_max']    as num?)?.toDouble() ?? _bpmClampMax;
    _blendLocked   = (cfg['bc_blend_locked']    as num?)?.toDouble() ?? _blendLocked;
    _blendDrifting = (cfg['bc_blend_drifting']  as num?)?.toDouble() ?? _blendDrifting;
    _blendSearching = (cfg['bc_blend_searching'] as num?)?.toDouble() ?? _blendSearching;
    _steerLocked   = (cfg['bc_steer_locked']    as num?)?.toDouble() ?? _steerLocked;
    _steerDrifting = (cfg['bc_steer_drifting']  as num?)?.toDouble() ?? _steerDrifting;
    _steerSearching = (cfg['bc_steer_searching'] as num?)?.toDouble() ?? _steerSearching;
    _corrLocked    = (cfg['bc_corr_locked']    as num?)?.toDouble() ?? _corrLocked;
    _corrDrifting  = (cfg['bc_corr_drifting']  as num?)?.toDouble() ?? _corrDrifting;
    _corrSearching = (cfg['bc_corr_searching'] as num?)?.toDouble() ?? _corrSearching;
    _onsetThreshLocked   = (cfg['bc_onset_thresh_locked']    as num?)?.toDouble() ?? _onsetThreshLocked;
    _onsetThreshDrifting = (cfg['bc_onset_thresh_drifting']  as num?)?.toDouble() ?? _onsetThreshDrifting;
    _onsetThreshSearching = (cfg['bc_onset_thresh_searching'] as num?)?.toDouble() ?? _onsetThreshSearching;
    _refractoryPct = (cfg['bc_refractory_pct'] as num?)?.toDouble() ?? _refractoryPct;
    _missLockedToDrifting    = (cfg['bc_miss_locked']    as num?)?.toInt() ?? _missLockedToDrifting;
    _missDriftingToSearching = (cfg['bc_miss_drifting']  as num?)?.toInt() ?? _missDriftingToSearching;
    _confirmDriftingToLocked    = (cfg['bc_confirm_drifting']  as num?)?.toInt() ?? _confirmDriftingToLocked;
    _confirmSearchingToDrifting = (cfg['bc_confirm_searching'] as num?)?.toInt() ?? _confirmSearchingToDrifting;
    _minIoiConfForFastRelock    = (cfg['bc_fast_relock_conf']  as num?)?.toDouble() ?? _minIoiConfForFastRelock;
    _confirmOnsetThresh = (cfg['bc_confirm_onset'] as num?)?.toDouble() ?? _confirmOnsetThresh;
    _softPassageConfirmDelta = (cfg['bc_soft_confirm_delta'] as num?)?.toDouble() ?? _softPassageConfirmDelta;
    _softPassageMissBonus = (cfg['bc_soft_miss_bonus'] as num?)?.toInt() ?? _softPassageMissBonus;
    _lockedCorrDisagreeScale = (cfg['bc_locked_corr_disagree'] as num?)?.toDouble() ?? _lockedCorrDisagreeScale;
    _phaseAnchor = (cfg['bc_phase_anchor'] as num?)?.toDouble() ?? _phaseAnchor;
    final cwf = (cfg['bc_confirm_window_frac'] as num?)?.toDouble();
    if (cwf != null) _confirmWindowFrac = cwf <= 0 ? 0.0 : cwf.clamp(0.02, 0.35);
    final nsl = (cfg['nat_salience_lock'] as num?)?.toDouble();
    if (nsl != null) _salienceLock = nsl >= 0.5;
    final nsm = (cfg['nat_salience_min'] as num?)?.toDouble();
    if (nsm != null) _salienceMin = nsm.clamp(1.0, 6.0);
    _velocityAlpha      = (cfg['bc_velocity_alpha'] as num?)?.toDouble() ?? _velocityAlpha;
    _consensusAgreeBpm    = (cfg['bc_consensus_agree_bpm']    as num?)?.toDouble() ?? _consensusAgreeBpm;
    _consensusDisagreeBpm = (cfg['bc_consensus_disagree_bpm'] as num?)?.toDouble() ?? _consensusDisagreeBpm;
    _consensusMinConf     = (cfg['bc_consensus_min_conf']     as num?)?.toDouble() ?? _consensusMinConf;
    _consensusBoost       = (cfg['bc_consensus_boost']        as num?)?.toDouble() ?? _consensusBoost;
    _consensusSuppress    = (cfg['bc_consensus_suppress']     as num?)?.toDouble() ?? _consensusSuppress;
    _octaveJumpMinConf    = (cfg['bc_octave_min_conf']        as num?)?.toDouble() ?? _octaveJumpMinConf;
    _warmupMs                       = (cfg['bc_warmup_ms']                  as num?)?.toInt() ?? _warmupMs;
    _warmupConfirmDriftingToLocked  = (cfg['bc_warmup_confirm_drifting']    as num?)?.toInt() ?? _warmupConfirmDriftingToLocked;
    final warmupAnchored = (cfg['bc_warmup_music_anchored'] as num?)?.toDouble();
    if (warmupAnchored != null) _warmupMusicAnchored = warmupAnchored >= 0.5;
    final stp = (cfg['bc_same_tempo_prior'] as num?)?.toDouble();
    if (stp != null) _sameTempoPrior = stp >= 0.5;
    final bpb = (cfg['ms_beats_per_bar'] as num?)?.toInt();
    if (bpb != null && bpb >= 3 && bpb <= 8) _beatsPerBar = bpb;
    // `as bool?` on a double precision column is always null, so this flag
    // could never be switched off from the fleet (fixed 2026-09-21).
    _downbeatAnchorEnabled =
        cfgBool(cfg, 'bc_downbeat_anchor') ?? _downbeatAnchorEnabled;
    _accentAlpha = (cfg['bc_accent_alpha'] as num?)?.toDouble() ?? _accentAlpha;
    _accentMargin = (cfg['bc_accent_margin'] as num?)?.toDouble() ?? _accentMargin;
    _accentStableBarsNeeded = (cfg['bc_accent_stable_bars'] as num?)?.toInt() ?? _accentStableBarsNeeded;
    _transientGuard.applyRemoteConfig(cfg);
    gridPhaseBias.applyRemoteConfig(cfg);
    accentProfile.applyRemoteConfig(cfg);
  }

  BeatConfidence get confidence => _confidence;

  // ── §13.4 applied to the clock: the confirmation path had no counter ──────
  //
  // Session 2240e19d sat in `searching` for 101 s on a metronomic 120 BPM
  // click while the IOI tempo held 119.4 at confidence 0.98. The state machine
  // needs 2 (or 4) CONFIRMED crossings to leave `searching`, and a crossing is
  // confirmed by `nativeIsBeat || onsetStrength > confirmThresh`. Neither
  // branch is counted anywhere, and `good`/`bad` cannot stand in: they only
  // increment once `isBeat` has already fired, which is the very thing that
  // was not happening.
  //
  // Cumulative and monotonic; the logger takes per-window deltas, so a state
  // transition resetting the internal counters does not erase the evidence.
  int _confirmsTotal = 0;
  int _missesTotal = 0;
  int _confirmsByNative = 0;
  int _confirmsByOnset = 0;

  /// Crossings corroborated, since the session began.
  int get confirmsTotal => _confirmsTotal;

  /// Crossings that arrived with neither corroboration.
  int get missesTotal => _missesTotal;

  /// Of [confirmsTotal], how many the native PLL vouched for …
  int get confirmsByNative => _confirmsByNative;

  /// … and how many came from onset strength alone. The split is the whole
  /// point: "the clock will not lock" has two very different causes and they
  /// are indistinguishable without it.
  int get confirmsByOnset => _confirmsByOnset;
  double get phase => _phase;
  double get bpm => _bpm;

  /// Current beat number within the bar (0-indexed). Beat 0 is the downbeat.
  int get beatInBar => _beatInBar;

  /// Monotonically increasing bar counter since [reset] / last re-lock.
  int get barIndex => _barIndex;

  /// `true` on the beat (phase just crossed 0) at `beatInBar == 0`.
  /// Use as a trigger for extra-strong accents in effects.
  bool get isDownbeat => _beatInBar == 0;

  /// Configured bar length (read-only; adjusted via [applyRemoteConfig]).
  int get beatsPerBar => _beatsPerBar;

  /// Smoothed BPM velocity in BPM per second.
  /// Positive = tempo accelerating, negative = slowing down.
  /// Zero when not yet tracking or confidence is too low to trust.
  /// Magnitude rarely exceeds ±10 BPM/s in real DJ sets.
  double get bpmVelocity => _bpmVelocity;

  /// 0→1 ramp as we approach the next predicted beat.
  /// Starts 80ms before beat fires, reaches 1.0 at beat point.
  ///
  /// Previously returned 0 during [BeatConfidence.searching] which caused a
  /// visible freeze in effects driven by this ramp. Now emits an attenuated
  /// ramp (×0.35) when the flywheel has a BPM established — the phase is
  /// still the best prediction we have, so visuals should breathe with it
  /// rather than snap off entirely. Returns 0 only when BPM is unknown.
  double get preBeatRamp {
    if (_bpm <= 0) return 0.0;
    const double windowMs = 80.0;
    final periodMs = 60000.0 / _bpm;
    final windowPhase = (windowMs / periodMs).clamp(0.0, 0.35);
    final startPhase = 1.0 - windowPhase;
    if (_phase < startPhase) return 0.0;
    final ramp = ((_phase - startPhase) / windowPhase).clamp(0.0, 1.0);
    if (_confidence == BeatConfidence.searching) return ramp * 0.35;
    return ramp;
  }

  /// True when within 50ms of the next predicted beat.
  /// During searching we still return true when a BPM is available so
  /// downstream effects keep their anticipation behaviour alive.
  bool get isPreBeat {
    if (_bpm <= 0) return false;
    const double anticipationMs = 50.0;
    final periodMs = 60000.0 / _bpm;
    final preBeatPhase = 1.0 - (anticipationMs / periodMs).clamp(0.0, 0.3);
    return _phase >= preBeatPhase;
  }

  /// True while the fast-lock warm-up window is still open. Mirrors the exact
  /// gate used to pick the reduced drifting→locked confirm count. Exposed for
  /// tests and diagnostics: with the music-anchored gate on, a silent lead-in
  /// keeps this true instead of expiring before the first note.
  bool get warmupActive => _warmupMs > 0 && _msSinceReset < _warmupMs;

  /// Visual intensity multiplier based on confidence state:
  /// locked=1.0, drifting=0.75, searching=0.55 (was 0.40 — the visible
  /// drop to 40% at every brief loss of lock was perceived by users as a
  /// freeze, even when BPM was still being tracked by the flywheel).
  double get confidenceScale {
    switch (_confidence) {
      case BeatConfidence.locked:    return 1.00;
      case BeatConfidence.drifting:  return 0.75;
      case BeatConfidence.searching: return 0.55;
    }
  }

  /// True on the frame the flywheel fired a beat (either phase wrap or
  /// native PLL event). Mirrors the [update] return so consumers that do
  /// not capture the call result still have access to the signal.
  bool get didBeatFire => _lastBeatFired;

  /// Count of consecutive synthetic (phase-wrap) beats fired while in
  /// [BeatConfidence.searching]. Exposed for telemetry / learner so repeated
  /// searching-state firings can be correlated with missed-onset tracks.
  int get syntheticBeatsInSearching => _syntheticBeatsInSearching;

  bool _pendingSnapBeat = false;

  /// Forces instantaneous phase snap (e.g. from DropRecoveryController).
  void snapToPhase([double targetPhase = 0.0]) {
    _phase = targetPhase.clamp(0.0, 1.0);
    if (_phase >= 1.0) _phase = 0.0;
    if (targetPhase == 0.0) {
      _pendingSnapBeat = true;
    }
  }

  /// Update the flywheel clock. Call once per audio analysis frame.
  ///
  /// Returns `true` if a beat fired this frame.
  ///
  /// [dtMs]            — elapsed ms since last call (clamped 1–200ms internally).
  /// [onsetStrength]   — mel-weighted OSF 0–1 ([AudioFeatures.nativeOsf] preferred).
  /// [nativePhaseHint] — PLL phase from native layer (null when unavailable).
  /// [nativeIsBeat]    — whether the native PLL fired a beat this frame.
  /// [ioiBpm]          — Dart IOI histogram BPM (0 = not yet detected).
  /// [ioisConf]        — IOI confidence 0–1.
  /// [nowMs]           — current timestamp in milliseconds.
  /// [softPassage]     — breakdown / quiet vocal context: easier confirmations,
  ///                     slower demotion to searching (see plan: fewer freezes).
  /// [nativeBpm]       — resonant filter bank BPM hint (0 / null = unavailable).
  /// [nativeBpmConf]   — confidence 0–1 for [nativeBpm].
  ///                     When both nativeBpm and ioiBpm agree (±~3 BPM) the
  ///                     IOI blend is boosted; when they strongly disagree
  ///                     and both are confident, the blend is suppressed.
  ///                     Backward-compatible: omit to keep legacy IOI-only
  ///                     behaviour.
  bool update({
    required double dtMs,
    double? authoritativeBpm,
    required double onsetStrength,
    double? nativePhaseHint,
    bool nativeIsBeat = false,
    required double ioiBpm,
    required double ioisConf,
    required int nowMs,
    bool softPassage = false,
    // Spectral kick classifier weight (0.45–1.0).
    // Computed by AudioAnalyzer from bass/(total) band ratio.  Applied only
    // when locked to dampen non-kick transients (claps, rimshots, vocals)
    // without reducing sensitivity in searching/drifting states where we need
    // to detect any rhythmic source to find the tempo.
    double spectralKickWeight = 1.0,
    // Per-frame onset-threshold modifier from MusicalSection context.
    // Positive = raise threshold (break: protect established grid from
    // sporadic transients).  Negative = lower threshold (drop: more responsive).
    double sectionThreshBoost = 0.0,
    double? nativeBpm,
    double? nativeBpmConf,
    // Tempo-bank salience from the native side (`nat_salience_lock`). Null on
    // builds that do not publish it — the gate then never fires.
    double? nativeSalience,
    // Bass/kick accent for this frame (e.g. sub-bass band energy, 0–1+).
    // Sampled at each beat to learn which beat of the bar carries the loudest
    // kick → the musical downbeat. 0 = no signal (legacy behaviour preserved).
    double downbeatAccent = 0.0,
    // Analyzer silence flag for this frame. Only consulted when the
    // music-anchored warm-up is enabled: the warm-up clock stays frozen until
    // the first non-silent frame so a silent lead-in cannot burn the window.
    bool isSilent = false,
    // Saturation countermeasure (sat_* keys, dark-launched in AudioAnalyzer):
    // when the mic hardware limiter is squashing the signal, OSF peaks are
    // flattened and native PLL anchors wander — chasing them walks the grid
    // off the beat. This multiplier (< 1.0 while saturating) scales BOTH the
    // native steer and the onset phase correction so the flywheel coasts on
    // the last good tempo instead. 1.0 = legacy behaviour, bit-identical.
    double phaseCorrGainMult = 1.0,
  }) {
    final dt = dtMs.clamp(1.0, 200.0);
    // Track time-since-reset for the warm-up gate; clamp avoids overflow on
    // long sessions (32-bit ms hits ~24 days, well beyond any session).
    // When music-anchored, hold the clock at 0 until music first appears so a
    // pre-show silent lead-in does not consume the fast-lock window.
    if (_warmupMusicAnchored && !_warmupMusicSeen && !isSilent) {
      _warmupMusicSeen = true;
    }
    final warmupClockRunning = !_warmupMusicAnchored || _warmupMusicSeen;
    if (_warmupMs > 0 && _msSinceReset < _warmupMs * 2 && warmupClockRunning) {
      _msSinceReset += dt.round();
    }

    if (nativeSalience != null) {
      _salienceSeen = true;
      _salienceEma = _salienceEma * 0.95 + nativeSalience * 0.05;
    }

    // ── Consensus voting between IOI and native BPM ──────────────────────────
    // Compute a multiplier for the IOI blend weight (1.0 = unchanged). When
    // both sources exist and are usable: agreement boosts, strong disagreement
    // suppresses. When native is missing or low-confidence, multiplier stays
    // at 1.0 and we behave exactly like the legacy path.
    double blendMul = 1.0;
    if (nativeBpm != null && nativeBpm > 0 &&
        nativeBpmConf != null && nativeBpmConf >= _consensusMinConf &&
        ioiBpm > 0 && ioisConf >= _consensusMinConf) {
      final diff = (nativeBpm - ioiBpm).abs();
      if (diff <= _consensusAgreeBpm) {
        blendMul = _consensusBoost;
      } else if (diff >= _consensusDisagreeBpm) {
        blendMul = _consensusSuppress;
      }
    }

    // ── BPM tracking ─────────────────────────────────────────────────────────
    // Searching: aggressively adopt IOI BPM.
    // Locked/drifting: gentle blend only when IOI is confident.
    if (_confidence == BeatConfidence.searching) {
      if (ioiBpm > 0 && ioisConf > 0.1) {
        final b = (_blendSearching * blendMul).clamp(0.05, 0.60);
        _bpm = _bpm * (1.0 - b) + ioiBpm * b;
      }
    } else if (ioiBpm > 0 && ioisConf > 0.4) {
      // Octave-jump gate: refuse to blend a clean 1/2× or 2× jump from a
      // confidently locked tempo unless the IOI confidence is high enough to
      // overrule the existing lock. Mirrors BeatDetector._resolveHistogramPeak
      // stickiness one stage further down the pipeline.
      final allowBlend = !(_confidence == BeatConfidence.locked &&
          _bpm > 0 &&
          ioisConf < _octaveJumpMinConf &&
          _isOctaveOf(ioiBpm, _bpm));
      if (allowBlend) {
        final base = _confidence == BeatConfidence.locked ? _blendLocked : _blendDrifting;
        // Cap blend at 0.40 to keep the locked state from snapping in a single
        // frame even when consensus is high — protects against a brief native+IOI
        // co-incidence on a wrong octave.
        final b = (base * blendMul).clamp(0.005, 0.40);
        _bpm = _bpm * (1.0 - b) + ioiBpm * b;
      }
    }
    if (authoritativeBpm != null && authoritativeBpm.isFinite && authoritativeBpm > 0) {
      _bpm = authoritativeBpm;
    }
    _bpm = _bpm.clamp(_bpmClampMin, _bpmClampMax);

    // ── BPM velocity (BPM/second) ─────────────────────────────────────────────
    // Tracks how quickly tempo is changing so downstream consumers can improve
    // lookahead predictions (e.g. msToNextBeat during gradual DJ tempo shifts).
    // Only computed when confidence is not searching — in searching state the
    // BPM can jump by ±30 BPM in one frame as the histogram converges, making
    // raw velocity meaningless noise.
    if (_confidence != BeatConfidence.searching && _prevBpm > 0 && dt > 0) {
      final rawVelocity = (_bpm - _prevBpm) / (dt / 1000.0);
      // Heavy smoothing — we want trend, not frame-to-frame noise.
      _bpmVelocity = _bpmVelocity * (1.0 - _velocityAlpha) + rawVelocity * _velocityAlpha;
    } else if (_confidence == BeatConfidence.searching) {
      // Reset velocity on loss of lock so stale values don't pollute re-lock.
      _bpmVelocity *= 0.80;
    }
    _prevBpm = _bpm;

    // ── Phase advance ─────────────────────────────────────────────────────────
    final periodMs = 60000.0 / _bpm;
    _prevPhase = _phase;
    _phase += dt / periodMs;

    // ── Native PLL phase steering ─────────────────────────────────────────────
    // Gently steer flywheel phase toward the native PLL to stay in sync.
    // Steering strength increases as confidence decreases.
    if (nativePhaseHint != null) {
      double err = nativePhaseHint - _phase;
      if (err > 0.5) err -= 1.0;   // wrap to [-0.5, 0.5]
      if (err < -0.5) err += 1.0;
      final steer = _confidence == BeatConfidence.locked ? _steerLocked
          : _confidence == BeatConfidence.drifting ? _steerDrifting
          : _steerSearching;
      _phase += err * steer * phaseCorrGainMult;
    }

    // ── Onset-based phase correction ──────────────────────────────────────────
    // On strong kicks/beats: pull phase toward the nearest beat boundary.
    //
    // Effective threshold includes two runtime modifiers:
    //   • sectionThreshBoost: raised during breaks (sporadic transients should
    //     not disturb a stable grid), slightly lowered during drops.
    //   • spectralKickWeight: applied to the onset signal so non-bass-dominant
    //     transients (claps, rimshots, vocals) present a weaker effective onset
    //     to the locked-state phase corrector.  Not applied in searching/drifting
    //     so the clock can still lock onto spectrally unusual rhythmic sources.
    final onsetThreshBase = _confidence == BeatConfidence.locked
        ? (_onsetThreshLocked + sectionThreshBoost).clamp(0.30, 0.75)
        : _confidence == BeatConfidence.drifting ? _onsetThreshDrifting
        : _onsetThreshSearching;
    final effectiveOnset = _confidence == BeatConfidence.locked
        ? onsetStrength * spectralKickWeight
        : onsetStrength;
    if (effectiveOnset > onsetThreshBase) {
      final distToCurrent = _phase;          // distance to 0.0 (current beat)
      final distToNext = 1.0 - _phase;       // distance to 1.0→0.0 (next beat)
      final phaseError = distToCurrent <= distToNext
          ? -distToCurrent   // pull toward current beat
          : distToNext;      // push forward toward next beat
      var corrStrength = _confidence == BeatConfidence.locked ? _corrLocked
          : _confidence == BeatConfidence.drifting ? _corrDrifting
          : _corrSearching;
      if (_confidence == BeatConfidence.locked) {
        var pllAgrees = nativeIsBeat;
        // Transient guard: if the native PLL fired but the flywheel is far
        // from a beat boundary, this is likely a sudden loud transient (clap,
        // applause) rather than a real beat.  Require the same transient to
        // recur at a similar phase at least [_transientGuard._required] prior
        // times before letting it apply full phase correction.
        // This implements the "2 before, switch on 3rd" user requirement.
        var suspicious = false;
        if (pllAgrees) {
          final onExpectedBeat = _phase < 0.15 || _phase > 0.85;
          if (!onExpectedBeat) {
            suspicious = true;
            pllAgrees = _transientGuard.confirmAndRecord(nowMs, _phase);
            if (!pllAgrees) onTransientGuardReject?.call();
          }
        }
        // Original promotion path (skip when we already flagged as suspicious
        // to prevent the phase-hint from re-enabling a demoted transient).
        if (!pllAgrees && !suspicious && nativePhaseHint != null) {
          var hintErr = nativePhaseHint - _phase;
          if (hintErr > 0.5) hintErr -= 1.0;
          if (hintErr < -0.5) hintErr += 1.0;
          pllAgrees = hintErr.abs() < 0.14;
        }
        if (!pllAgrees) {
          corrStrength *= _lockedCorrDisagreeScale;
        }
      }
      _phase += phaseError * corrStrength * phaseCorrGainMult;
    }

    // ── Closed-loop grid bias (integral leg) ─────────────────────────────────
    // Cancels the steady-state offset the proportional corrections above
    // leave behind (goff median −83 ms in the field). No-op unless
    // bc_bias_enabled and goff samples are flowing.
    _phase += gridPhaseBias.phaseStep(
      dtMs: dt,
      periodMs: periodMs,
      nowMs: nowMs.toDouble(),
      locked: _confidence == BeatConfidence.locked,
    );

    // ── Phase wrap ────────────────────────────────────────────────────────────
    if (_phase >= 1.0) _phase -= 1.0;
    if (_phase < 0.0) _phase += 1.0;

    // ── Beat detection ────────────────────────────────────────────────────────
    // A beat fires when phase wraps (0.9 → <0.15) or the native PLL fires.
    // Both paths share the same refractory window.
    final refractory = (periodMs * _refractoryPct).clamp(280.0, 900.0);
    final msSinceLast = nowMs - _lastBeatMs;
    final refractoryOk = msSinceLast > refractory;
    final phaseCrossed = _pendingSnapBeat || (_prevPhase >= 0.90 && _phase < 0.15);
    _pendingSnapBeat = false;

    bool beatFired = false;
    if (refractoryOk && (phaseCrossed || nativeIsBeat)) {
      beatFired = true;
      _lastBeatMs = nowMs;
      // Advance bar counter on every confirmed beat. Only count when we
      // have at least drifting confidence — otherwise the "beat" might be
      // a false positive and we would desync the bar offset.
      if (_confidence != BeatConfidence.searching) {
        _beatInBar += 1;
        bool barWrapped = false;
        if (_beatInBar >= _beatsPerBar) {
          _beatInBar = 0;
          _barIndex += 1;
          barWrapped = true;
        }
        // Record the bass accent of the beat that just fired into its slot.
        if (_downbeatAnchorEnabled && downbeatAccent > 0.0) {
          _beatAccent[_beatInBar] =
              _beatAccent[_beatInBar] * (1.0 - _accentAlpha) +
                  downbeatAccent * _accentAlpha;
        }
        // Same evidence, different question: the anchor asks "which slot of a
        // 4-bar is loudest", this asks "how long is the group at all". Fed
        // unconditionally of the anchor flag so the two can be A/B'd apart.
        accentProfile.onBeat(
            accent: downbeatAccent, nowMs: nowMs.toDouble());
        // At each bar boundary, in a stable lock, consider re-anchoring beat 0
        // to the loudest-kick slot.
        if (barWrapped &&
            _downbeatAnchorEnabled &&
            _confidence == BeatConfidence.locked) {
          _maybeAnchorDownbeat();
        }
        _syntheticBeatsInSearching = 0;
      } else {
        // Track synthetic firings so diagnostics / learner can see how long
        // we've been relying on the flywheel without real confirmations.
        _syntheticBeatsInSearching++;
      }
    }

    // ── Confidence state machine ──────────────────────────────────────────────
    // Confirmed: phase crossed AND (native beat OR strong onset corroborates).
    // Missed:    phase crossed AND neither native beat NOR strong onset.
    final confirmThresh = (_confirmOnsetThresh - (softPassage ? _softPassageConfirmDelta : 0.0))
        .clamp(0.28, 0.55);
    final missBonus = softPassage ? _softPassageMissBonus : 0;
    final missLocked = _missLockedToDrifting + missBonus;
    final missSearching = _missDriftingToSearching + missBonus;

    final strongOnset = onsetStrength > confirmThresh;
    if (strongOnset) _lastStrongOnsetMs = nowMs.toDouble();
    final windowMs = _confirmWindowFrac > 0 ? periodMs * _confirmWindowFrac : 0.0;
    // Late half of the window: a strong onset arriving after the crossing turns
    // the provisional miss that crossing recorded back into a confirmation
    // (restoring any leaky-counter decrement so the net change for the beat is
    // +1 instead of -1 + 1 = 0).
    if (!phaseCrossed &&
        windowMs > 0 &&
        strongOnset &&
        _pendingMissMs >= 0 &&
        nowMs - _pendingMissMs <= windowMs) {
      _pendingMissMs = -1.0;
      _missesTotal--;
      if (_missedBeats > 0) _missedBeats--;
      final tempoCorroborated = ((nativeBpm == null || nativeBpm <= 0) ||
              ((nativeBpmConf ?? 0.0) >= _consensusMinConf &&
                  (nativeBpm - _bpm).abs() <= _consensusDisagreeBpm)) &&
          onsetStrength > _octaveJumpMinConf &&
          (spectralKickWeight > 0.45 || _confirmsByNative > 0);
      if (_pendingMissDecremented && tempoCorroborated) {
        _confirmedBeats++;
      }
      _pendingMissDecremented = false;
      if (_priorBpm > 0 && tempoCorroborated) {
        _priorHits = _priorHitsBeforeMiss + 1;
      }
      _confirmsTotal++;
      _confirmsByOnset++;
      _confirmedBeats++;
      if (tempoCorroborated) _lastStrongOnsetMs = -1e9;
    }

    if (phaseCrossed) {
      final confirmed = nativeIsBeat ||
          strongOnset ||
          (windowMs > 0 && nowMs - _lastStrongOnsetMs <= windowMs);
      if (confirmed) {
        if (_priorBpm > 0) _priorHits++;
        _confirmsTotal++;
        if (nativeIsBeat) {
          _confirmsByNative++;
        } else {
          _confirmsByOnset++;
        }
        _confirmedBeats++;
        _missedBeats = 0;
        _pendingMissMs = -1.0;
        _pendingMissDecremented = false;
        if (windowMs > 0 && (nativeBpm == null || nativeBpm <= 0)) {
          _lastStrongOnsetMs = -1e9;
        }
      } else {
        _priorHitsBeforeMiss = _priorHits;
        _priorHits = 0;
        _missesTotal++;
        _missedBeats++;
        _pendingMissMs = nowMs.toDouble();
        // Leaky counter: one miss subtracts 1 instead of resetting to 0.
        // At 64% confirm rate, the old full-reset required ~39 beats for 6
        // consecutive (≈17 s at 135 BPM); this brings it to ~21 beats (≈9 s).
        // False-lock protection is maintained: random 50% noise has zero net
        // gain per beat, so it never accumulates to the confirm threshold.
        if (_confirmedBeats > 0) {
          _confirmedBeats--;
          _pendingMissDecremented = true;
        } else {
          _pendingMissDecremented = false;
        }
      }
    } else if (nativeIsBeat) {
      // Native fired between crossings (phase slightly off) — still a confirmation.
      if (_priorBpm > 0) _priorHits++;
      _confirmsTotal++;
      _confirmsByNative++;
      _confirmedBeats++;
      _missedBeats = 0;
    }

    // Warm-up shortcut: during the first [_warmupMs] after a reset, allow a
    // slightly faster path into `locked` so the visual stops feeling "asleep"
    // on the opening bars. Falls back to the configured count after warmup.
    final confirmDriftingToLocked = (_warmupMs > 0 && _msSinceReset < _warmupMs)
        ? (_warmupConfirmDriftingToLocked < _confirmDriftingToLocked
            ? _warmupConfirmDriftingToLocked
            : _confirmDriftingToLocked)
        : _confirmDriftingToLocked;

    // Salience gate. Enters at [_salienceMin], leaves 0.4 below it, so a
    // passage that dips cannot flap the state back and forth.
    final salienceGated = _salienceLock && _salienceSeen;
    final salienceCanLock = !salienceGated || _salienceEma >= _salienceMin;
    final salienceHoldsLock =
        !salienceGated || _salienceEma >= _salienceMin - 0.4;

    switch (_confidence) {
      case BeatConfidence.locked:
        if (_missedBeats >= missLocked || !salienceHoldsLock) {
          _confidence = BeatConfidence.drifting;
          _missedBeats = 0;
          _confirmedBeats = 0;
          _pendingMissMs = -1.0;
          _pendingMissDecremented = false;
          _priorHitsBeforeMiss = 0;
        }
        break;
      case BeatConfidence.drifting:
        // The normal searching -> drifting step usually fires after 2
        // confirmations, before the prior's 3 — so the prior is checked here
        // too, on the confirmations counted since the return.
        if (_priorShortcut()) break;
        if (salienceCanLock && _confirmedBeats >= confirmDriftingToLocked) {
          _priorBpm = 0;
          _confidence = BeatConfidence.locked;
          _missedBeats = 0;
          _confirmedBeats = 0;
          _pendingMissMs = -1.0;
          _pendingMissDecremented = false;
          _priorHitsBeforeMiss = 0;
        } else if (_missedBeats >= missSearching) {
          _priorBpm = _bpm;
          _priorHits = 0;
          _confidence = BeatConfidence.searching;
          _missedBeats = 0;
          _confirmedBeats = 0;
          _pendingMissMs = -1.0;
          _pendingMissDecremented = false;
          _priorHitsBeforeMiss = 0;
          // Lost the beat — reset bar alignment so a fresh lock starts
          // the next bar at beat 0 rather than carrying an old offset.
          _beatInBar = 0;
          // Accent history is tied to the old (now-lost) grid; clear it so the
          // next lock re-learns the downbeat from scratch.
          for (var i = 0; i < _beatAccent.length; i++) {
            _beatAccent[i] = 0.0;
          }
          _accentWinnerCandidate = -1;
          _accentWinnerStableBars = 0;
          // Bias estimate belongs to the lost grid/song; a fresh lock must
          // re-measure from zero.
          gridPhaseBias.reset();
          // The accent slot labels are indices into the grid we just lost.
          accentProfile.reset();
        }
        break;
      case BeatConfidence.searching:
        if (_priorShortcut()) break;
        // Fast re-lock path (2 confirmations) requires usable IOI confidence
        // so a pair of random transients cannot falsely promote the state.
        // Otherwise fall back to a conservative 4-beat gate.
        final fastRelockAllowed = ioisConf >= _minIoiConfForFastRelock;
        final confirmsNeeded = fastRelockAllowed
            ? _confirmSearchingToDrifting
            : (_confirmSearchingToDrifting < 4 ? 4 : _confirmSearchingToDrifting);
        if (_confirmedBeats >= confirmsNeeded) {
          _confidence = BeatConfidence.drifting;
          _missedBeats = 0;
          _confirmedBeats = 0;
          _pendingMissMs = -1.0;
          _pendingMissDecremented = false;
          _priorHitsBeforeMiss = 0;
          _syntheticBeatsInSearching = 0;
        }
        break;
    }

    _lastBeatFired = beatFired;
    return beatFired;
  }

  /// `bc_same_tempo_prior`: lock at once when the returning music is the
  /// tempo the clock lost (±3 %) and has been confirmed [_priorConfirms]
  /// times. Once the clock locks by any path the prior is spent.
  bool _priorShortcut() {
    if (!_sameTempoPrior || _priorBpm <= 0) return false;
    if ((_bpm / _priorBpm - 1).abs() > _priorTol ||
        _priorHits < _priorConfirms) {
      return false;
    }
    _confidence = BeatConfidence.locked;
    _missedBeats = 0;
    _confirmedBeats = 0;
    _pendingMissMs = -1.0;
    _pendingMissDecremented = false;
    _priorHitsBeforeMiss = 0;
    _syntheticBeatsInSearching = 0;
    _priorBpm = 0;
    _priorHits = 0;
    _priorLocks++;
    return true;
  }

  /// Re-anchor `beat 0` to the bar slot carrying the loudest kick accent.
  ///
  /// Called only at a bar boundary while `locked`. Finds the slot whose accent
  /// EMA most exceeds the bar mean; if it is a clear winner ([_accentMargin])
  /// and stays the winner for [_accentStableBarsNeeded] bars, rotates the bar
  /// labels (and the accent history) so that slot becomes beat 0. Tempo/phase
  /// are untouched — this only relabels the downbeat.
  void _maybeAnchorDownbeat() {
    final n = _beatsPerBar;
    if (n < 2) return;
    // Require every slot to have accumulated some accent so the comparison is
    // meaningful (a full bar of beats has been observed).
    var sum = 0.0;
    var winner = 0;
    var winnerVal = -1.0;
    for (var i = 0; i < n; i++) {
      final v = _beatAccent[i];
      if (v <= 0.0) return; // not enough data yet
      sum += v;
      if (v > winnerVal) {
        winnerVal = v;
        winner = i;
      }
    }
    final mean = sum / n;
    // No clear winner this bar → reset the stability streak but keep history.
    if (mean <= 0.0 || winnerVal < mean * _accentMargin) {
      _accentWinnerCandidate = -1;
      _accentWinnerStableBars = 0;
      return;
    }
    // Already aligned: loudest slot is the downbeat. Nothing to do.
    if (winner == 0) {
      _accentWinnerCandidate = -1;
      _accentWinnerStableBars = 0;
      return;
    }
    // Track multi-bar stability of the same winning slot.
    if (winner == _accentWinnerCandidate) {
      _accentWinnerStableBars++;
    } else {
      _accentWinnerCandidate = winner;
      _accentWinnerStableBars = 1;
    }
    if (_accentWinnerStableBars < _accentStableBarsNeeded) return;

    // Rotate labels by -winner so the loud slot becomes beat 0. Apply the same
    // rotation to the accent history so the EMAs stay aligned with new labels.
    final rotated = Float64List(8);
    for (var j = 0; j < n; j++) {
      rotated[j] = _beatAccent[(j + winner) % n];
    }
    for (var j = 0; j < n; j++) {
      _beatAccent[j] = rotated[j];
    }
    _beatInBar = (_beatInBar - winner + n) % n;
    _accentWinnerCandidate = -1;
    _accentWinnerStableBars = 0;
  }

  /// Reset all state (call when audio restarts).
  void reset() {
    _pendingSnapBeat = false;
    _confidence = BeatConfidence.searching;
    _priorBpm = 0;
    _priorHits = 0;
    _phase = 0.0;
    _salienceEma = 0.0;
    _salienceSeen = false;
    _bpm = 120.0;
    _prevBpm = 0.0;
    _bpmVelocity = 0.0;
    _missedBeats = 0;
    _confirmedBeats = 0;
    _lastBeatMs = 0;
    _prevPhase = 0.0;
    _lastStrongOnsetMs = -1e9;
    _pendingMissMs = -1.0;
    _pendingMissDecremented = false;
    _priorHitsBeforeMiss = 0;
    _beatInBar = 0;
    _barIndex = 0;
    _lastBeatFired = false;
    _syntheticBeatsInSearching = 0;
    _msSinceReset = 0;
    _warmupMusicSeen = false;
    for (var i = 0; i < _beatAccent.length; i++) {
      _beatAccent[i] = 0.0;
    }
    _accentWinnerCandidate = -1;
    _accentWinnerStableBars = 0;
    _transientGuard.reset();
    gridPhaseBias.reset();
    accentProfile.reset();
  }

  /// True when [candidate] BPM is approximately half or double of [base].
  /// Mirrors the octave-jump test in BeatDetector._resolveHistogramPeak so
  /// the BeatClock recognises the same set of "octave traps".
  static bool _isOctaveOf(double candidate, double base) {
    if (base <= 0 || candidate <= 0) return false;
    final r = candidate / base;
    return (r > 1.7 && r < 2.3) || (r > 0.43 && r < 0.58);
  }
}

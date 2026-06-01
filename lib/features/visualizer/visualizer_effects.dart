import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../../common/models.dart';
import '../../common/constants.dart';
import '../../audio/audio_features.dart';
import '../../audio/audio_analyzer.dart';
import '../../audio/signal_memory.dart';
import '../../core/beta_telemetry_service.dart';
import '../../audio/beat_drift_monitor.dart';
import '../../audio/beat_twin_detector.dart';
import 'acoustic_evidence.dart';
import 'main_beat_gate.dart';
import 'swap_cadence.dart';
import 'timing/beat_scheduler_gate.dart';
import 'visual_state_machine.dart';

// Shared exponential approximation helper (avoids import of dart:math exp everywhere)
double _expDecay(double k, double dt) => exp(-k * dt);

/// Central beat trigger selector — single place that decides when an effect fires.
///
/// Three confidence tiers ensure effects are always on-beat:
///
/// **High confidence (>0.52)**: Only time-based phase crossings trigger.
///   Pre/post-beat instruments are completely ignored. Visual is precisely on-beat.
///
/// **Medium confidence (0.28–0.52)**: Phase crossings OR pulses that are within
///   the beat-alignment window ([AnalyzedAudio.isOnBeatPulse]).
///   Works well during warmup or when music has less prominent beats.
///
/// **Low confidence (<0.28)**: All trigger sources used to find the groove.
///   [isKick] only active here — ghost kicks don't pollute high-confidence mode.
///
/// [isFallbackPulse] always passes in all tiers (synthetic pulse during silence).
bool _beatTrigger(AnalyzedAudio a, {bool beatEdge = false, bool isKick = false}) {
  // a.isBeat is already a one-shot phase crossing (fires once per beat cycle).
  final edge = beatEdge || a.isBeat;
  // Flywheel locked during warmup (bpmConf 0.28–0.52) → use high-confidence
  // filtering immediately, without waiting for native confidence to climb.
  final highConf = a.bpmConfidence > 0.52 ||
      (a.beatClockState == BeatConfidence.locked && a.bpmConfidence > 0.28);
  if (highConf) {
    return edge || a.isFallbackPulse;
  } else if (a.bpmConfidence > 0.28) {
    return edge || a.isOnBeatPulse || a.isFallbackPulse;
  } else {
    return a.isPulse || edge || a.isFallbackPulse || isKick;
  }
}

abstract class VisualizerEffect {
  /// Legacy: called with raw audio features.
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings);

  /// New: called with enriched analyzed audio (BPM, beat phase, auto-gain).
  /// Default implementation delegates to onAudio for backwards compatibility.
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    onAudio(a.raw, nowMs, settings);
  }

  /// [deltaTimeMs] is the elapsed time since the previous paint call in
  /// milliseconds, as measured by the render ticker. Effects must use this
  /// value for smoothing to remain frame-rate independent.
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs);
  void reset();

  /// Release resources (e.g. sensor subscriptions). No-op by default.
  void dispose() {}
}

// ──────────────────────────────────────────────────────────────
// SWAP — Instant color snap on beat: exactly color A or color B, never a mix.
// ──────────────────────────────────────────────────────────────────────────────

class SwapEffect extends VisualizerEffect {
  bool _showingA = true;

  /// Which solid colour is currently shown (A or B). Exposed so the render
  /// loop can detect a swap and wake from its idle repaint rate — between
  /// swaps this effect draws a constant fill, so nothing else changes.
  bool get isShowingA => _showingA;

  double _smoothSubBass = 0.0;     // short-term EMA (~300ms time constant) for kick detection
  double _recentSubBassAvg = 0.0;  // medium-term EMA (~1s time constant) for relative kick significance
  int _lastAudioTimestampMs = 0;   // previous frame timestamp for dt-based EMA
  final _fillPaint = Paint();

  /// One rising edge per beat cycle — avoids counting the same PLL beat across
  /// many consecutive feature frames as multiple swaps.
  bool _beatHeld = false;

  /// Previous BeatClock flywheel phase — used to detect phase crossings when
  /// native PLL misses a beat (steady-state fallback).
  double _prevFlywheelPhase = 0.0;

  /// BPM-aware dynamic minimum gap between color swaps.
  /// Set in onAnalyzedAudio to 78% of the beat interval so only one swap
  /// per beat is physically possible (replaces the old static 220ms floor).
  /// Floor is 350ms (≈ 2.86 Hz) to stay below the WCAG 2.3.1 3 Hz limit.
  int _dynamicMinGap = 350;

  /// Last color swap timestamp for gap enforcement.
  int _lastColorSwapMs = 0;

  /// Optional hook invoked after every actual color swap. Wired to
  /// [AudioAnalyzer.notifyVisualRotation] so the boredom detector's
  /// stale-state timers reset whenever the visual really rotates.
  void Function(int nowMs)? onRotation;

  /// Optional diagnostic hooks for swap-trigger logging (see
  /// SessionEventLogger.logSwap / logSwapBlocked). Cheap — Map insert
  /// behind an if-null check. No effect when null.
  void Function(String path)?   onSwapPath;
  void Function(String reason)? onSwapBlocked;

  /// Optional hook fired at the exact moment a swap commits, carrying the
  /// beat-grid phase and downbeat flag so the consistency histogram can be
  /// built (SessionEventLogger.logSwapPhase). No effect when null.
  void Function(double phase, bool isDownbeat)? onSwapPhase;

  void _logPath(String p)   { final cb = onSwapPath;    if (cb != null) cb(p); }
  void _logBlock(String r)  { final cb = onSwapBlocked; if (cb != null) cb(r); }
  void _logPhase(AnalyzedAudio a) {
    final cb = onSwapPhase;
    if (cb != null) cb(a.beatPhase, a.isDownbeat);
  }

  /// Tracked for dynamic min gap and trigger-mode selection.
  double _bpm = 0.0;
  double _bpmConfidence = 0.0;

  /// Previous BeatClock state — used to detect lock-loss transitions so
  /// SwapCadence can be reset to `full` instead of inheriting halfTime/
  /// barOnly from the previous song. Initialised to searching so the first
  /// real lock does not look like a transition.
  BeatConfidence _prevBeatClockState = BeatConfidence.searching;

  // ── Bug 1 fix: freeze escape ──────────────────────────────────────────────
  // Tracks how long the screen has been frozen (no color swap) while music
  // is audible. After 3 s the warmupBlock is overridden so low-confidence
  // pulses can break the freeze. Without this, a BPM dropout during a
  // breakdown or TV-reverb section leaves the screen stuck on one color.
  int _frozenMs = 0;
  // Lowered 3000 → 1500 → 1200 ms after telemetry showed persistent freeze events.
  // 1200 ms balances: fast enough escape on dropout, slow enough to avoid false
  // pulse triggers on short transients.
  int _freezeEscapeMs = 1200; // ms before escape activates
  // Hard-freeze multiplier: a normal freeze-escape (>= _freezeEscapeMs) still
  // honors Step D off-beat discipline so the rescue swap lands on the flywheel
  // grid; only a *persistent* freeze (>= _freezeEscapeMs * _freezeHardMult)
  // breaks the phase gate unconditionally. Stops the "freeze then jump off-grid"
  // regression where a single PLL-miss gap forced an off-phase isBeat swap.
  double _freezeHardMult = 2.0;

  // ── Bug 2 fix: kick refractory ────────────────────────────────────────────
  // Adds a per-kick cooldown separate from _dynamicMinGap.
  // TV-speaker reverb tails can trigger bands[0] spikes 80–150 ms after the
  // real kick, making _smoothSubBass chase the tail and re-arm the kick
  // detector prematurely. A 200 ms minimum gap between kick-triggered swaps
  // prevents these reverb echoes from causing double-flashes.
  int _lastKickSwapMs = 0;
  int _kickRefractoryMs = 200;

  // ── FPS tracking ─────────────────────────────────────────────────────────
  // EMA of render frame time (ms), updated in paint(), read in onAnalyzedAudio()
  // to damp visual swap rate when the device struggles to render at full speed.
  // Initialised to 16ms (≈60 Hz) so the system starts in the non-degraded state.
  double _avgFrameMs = 16.0;

  // ── Silence transition tracking ──────────────────────────────────────────
  // Detects the frame when silence ends (pre-drop tension → drop hit). On that
  // transition we reset cadence to full and clear the freeze counter so the
  // first drop beat fires with maximum visual response and no throttling.
  bool _wasSilent = false;

  // ── Prolonged searching tracker ───────────────────────────────────────────
  // Accumulates ms spent consecutively in searching state. Resets to 0 on any
  // transition out of searching. High value + low stability = ambient or
  // no-beat music → apply a stricter gap floor to prevent flicker on every
  // ambient note.
  int _searchingMs = 0;

  // ── OSF slope gate ────────────────────────────────────────────────────────
  // Suppresses pulse-path swaps during the decay phase of sustained notes
  // (pads, bass, singing). Only allows pulse triggers when OSF is rising or
  // near its peak (attack/peak phase). Threshold: drops faster than -0.04/frame
  // are classified as decay and blocked on the pulse path.
  double _prevOsf = 0.0;
  static const double _osfSlopeThresh = -0.04;

  // ── Tunable parameters (remotely configurable via dsp_version_config) ─────
  double _gapFloorSearchingMs = 600.0;
  double _gapFloorLockedMs    = 350.0;
  double _beatGapMultiplier   = 0.78;
  double _kickBoostMax        = 0.20;
  double _warmupConfThresh    = 0.28;
  double _pulseConfThresh     = 0.60;
  double _flywheelHigh        = 0.85;
  double _flywheelLow         = 0.15;

  // ── Presence damping ─────────────────────────────────────────────────────
  // When acoustic presence drops below [_presenceDampThresh], the minimum gap
  // between swaps grows proportionally. This makes the visual calm down as the
  // music fades: "music gets quiet → lights get quiet." Applied multiplicatively
  // to _dynamicMinGap so the BPM-aware gap is still the baseline.
  // At presence=0.0 the multiplier reaches (1 + thresh * scale) ≈ 2.8×.
  double _presenceDampThresh = 0.60;
  double _presenceDampScale  = 3.0;

  // ── Freeze escape energy threshold ───────────────────────────────────────
  // Raised 0.12 → 0.25 so low-level venue noise (crowd hum, stage rumble)
  // during a pre-drop silence no longer accumulates the freeze counter and
  // triggers spurious swaps during a tension build.
  double _freezeEscapeEnergyThresh = 0.25;

  // ── P0 force-swap bypass thresholds ───────────────────────────────────────
  // When the beat is unambiguously loud (native OSF + bpm confidence +
  // sub-bass all high), SwapEffect bypasses `_dynamicMinGap` and the VSM
  // hold so the user always sees a swap on every strong kick.
  // Floor is 334 ms (= 3 Hz) — at WCAG 2.3.1 limit. Even though color
  // changes are not strictly covered by the flash rule, 4 Hz (250 ms)
  // testing showed users perceive it as "changes too often". 3 Hz is
  // the perceptual sweet spot: snappy on hard kicks, not stroboscopic.
  double _strongOsfThresh = 0.78;
  // Lowered 0.55 → 0.40 after real-device telemetry (TC53E, 2026-05) showed
  // avg_conf in the 0.25–0.32 band for the entire session — the force-swap
  // bypass with conf>0.55 effectively never fired. OSF (0.78) and sub-bass
  // (0.30) remain strict so we still gate on acoustic evidence, not just BPM.
  double _strongConfThresh = 0.40;
  double _strongSubBassThresh = 0.30;
  // Raised 250 → 334 ms (4 Hz → 3 Hz). Real-device feedback showed P0 firing
  // at 4 Hz on dense drum'n'bass / DJ pitch-up read as "changes too much".
  double _strongMinGapMs = 334.0;

  // ── v1.1.0 absolute swap-rate floor ───────────────────────────────────────
  // Hard floor enforced on EVERY swap path — main, force, pre-schedule,
  // freeze-escape, side. No matter what the music does, no two colour
  // changes can happen closer than this gap.  Direct response to user
  // feedback: "naj cetrt sekunde vedno mora ostati ta barva, potem pa
  // sele lahko zamenja".  250 ms = 4 Hz; below WCAG 2.3.1's 3 Hz flash
  // floor for luminance, but for *colour* swaps (no luminance change)
  // 4 Hz is the perceptual sweet spot.  Tunable via remote config so we
  // can experiment with 200/300/400 without rebuilding.
  final int _absoluteMinSwapGapMs = 250;

  // ── P1 pre-scheduling ─────────────────────────────────────────────────────
  // When BeatClock is confident, we know when the next beat will land. The
  // paint loop has a measurable latency between `trigger` and on-screen
  // pixels (audio-to-pixel ≈ 20–80 ms depending on the device). If we fire
  // the swap `systemLatencyMs` before the beat, the user perceives the
  // colour change exactly on the downbeat. Guarded by `_scheduledForBeat`
  // so we never double-fire for the same upcoming beat.
  double _preScheduleMaxMs = 120.0;
  /// Target A2V delay — learned from `ps_system_latency_ms` / DspLearner; see [_psFireWindowWidthMs].
  double _systemLatencyMs = 40.0;
  /// Width of the "fire now" band (ms).  Wider = fewer 30Hz frames that skip
  /// the window entirely (avoids one-beat-late feel).  Remote: `ps_fire_window_ms`.
  /// 38 ms > 30 Hz frame period (33 ms) so no beat can slip through the gap.
  double _psFireWindowWidthMs = 38.0;
  /// Nudge added to [\_systemLatencyMs] for on-device tuning. Positive = fire
  /// slightly earlier (less perceived *lag*); negative = later.  `ps_schedule_bias_ms`.
  double _psScheduleBiasMs = 0.0;
  int _lastScheduledBeatIndex = -1;
  int _beatIndex = 0;

  // ── Groove follower ───────────────────────────────────────────────────────
  // "Not every loud moment is a beat, and often there is no loud beat at all,
  // only rhythm."  The groove follower makes SwapEffect keep moving with the
  // music in that regime by (1) allowing flywheel-only swaps while the PLL is
  // searching but the tempo was recently stable, and (2) triggering the force
  // path on OSF peaks that are large **relative to the recent local average**
  // even if they are below the absolute `seStrongOsf` threshold.  Both gates
  // reuse the ring-less EMA already computed in this class — no new buffers,
  // no allocations, no extra DSP cost per frame.
  bool _grooveEnabled = true;
  double _grooveIntensityScale = 0.55;
  double _grooveMinStability = 0.45;
  double _relOsfMult = 1.6;

  /// Long-window OSF EMA (τ ≈ 2 s) — forms the denominator of the relative
  /// loudness check.  Updated once per frame; cost: one multiply + one add.
  double _osfLongEma = 0.0;

  // ── Beat-phase proximity gate ────────────────────────────────────────────
  // "Is this candidate close enough to the actual beat to be musical?"  Any
  // non-PLL-edge trigger (strong bypass, pulse heuristics, flywheel groove)
  // must land within [±_phaseProximity] of phase 0 / 1 or it is rejected.
  // This is the single biggest defence against snare / hi-hat over-firing.
  double _phaseProximity = 0.18;

  // ── Off-beat discipline (D) ──────────────────────────────────────────────
  // When the grid is locked, a beat-swap candidate (PLL edge OR flywheel
  // fallback) must also sit near the authoritative PLL beat phase (≈0). A real
  // PLL edge is at phase 0 by construction, so this is a no-op for genuine
  // beats — it only rejects off-beat impostors: a loud backbeat that trips
  // native `isBeat`, or a flywheel dragged onto the snare. This is the gate
  // that makes "swaps only on the beat, never the off-beat" actually hold.
  // Remote-toggle se_strict_onbeat (default on); emergencies always bypass.
  bool _strictOnBeat = true;

  // ── Cadence regulator ────────────────────────────────────────────────────
  // Tracks recent swap rate and drops the cadence to half-time or bar-only
  // when the music is busy enough that per-beat swaps feel like flicker.
  // Zero cost when cadence == full (just one boolean + one integer read).
  final SwapCadenceRegulator _cadence = SwapCadenceRegulator();

  // ── v1.1.0 Phase 2: predict-correct beat scheduler (shadow mode) ──────────
  // Observes BPM + onset edges from AnalyzedAudio and runs the new phase-
  // locked scheduler **in parallel** with the existing swap pipeline.  Its
  // ticks are reported to BetaTelemetryService.onV2WouldSwap so we can
  // compare gate cadence against actual swaps in session reports.  The gate
  // does NOT block, force, or otherwise alter the visual — pure observation.
  // Promoted to the active path once telemetry confirms gate cadence ≪
  // current swap_count under octave-error conditions.
  final BeatSchedulerGate _v2Gate = BeatSchedulerGate();

  // ── Acoustic evidence ─────────────────────────────────────────────────────
  // Tracks whether audio is actually present right now.  Every predictive
  // swap path (flywheel fallback, pre-schedule, strong-relative) consults
  // this before firing so the flywheel can't fabricate beats during silence
  // and so masked passages still get predictive rescue.
  final AcousticEvidence _evidence = AcousticEvidence();

  // Minimum acoustic presence for standard predictive paths.  Below this we
  // refuse to flywheel-fallback or pre-schedule; the screen will freeze
  // gracefully instead of flashing into silence.  Kept as a field (rather
  // than a constant) so it can be tuned per device later if needed.
  final double _evidencePresenceMin = 0.35;

  // ── Main-beat gate ────────────────────────────────────────────────────────
  // Rate floor: side swaps must be ≥ sideGapBeats × beat interval apart
  // (default 1.0 = at most one swap per beat).  Downbeats / drops bypass
  // the side rule inside [MainBeatGate.allow].
  final MainBeatGate _mainBeatGate = MainBeatGate();

  // ── Beat-twin similarity gate ─────────────────────────────────────────────
  // Passive helper: only consulted when a *side* beat candidate is on the
  // table.  Holds a small ring of recent beats and answers "is the side
  // strong enough (loudness + IOI) to deserve a swap?".  When false we
  // hold the colour through the side, so the visual swaps only on the
  // main pulse.  No per-frame cost; updated once per confirmed swap.
  final BeatTwinDetector _twinDetector = BeatTwinDetector();

  // ── Beat drift monitor ───────────────────────────────────────────────────
  // Compares predicted vs actual PLL beat times. When drift accumulates
  // beyond the perceptual lock-loss floor, we drop cadence to full so the
  // visual stops chasing the old grid. Updated once per real beat fire.
  final BeatDriftMonitor _driftMonitor = BeatDriftMonitor();
  // Last frame's predicted beat-fire time (nowMs + msToNextBeat). 0 means
  // we have no current prediction (searching, between beats, or right
  // after a beat fired — reset on edge so we don't double-count).
  int _predictedNextBeatMs = 0;

  // ── Equal-spacing smoother (Item B) ──────────────────────────────────────
  // Tracks last 3 inter-swap gaps. When the ratio max/min is high (clusters
  // followed by long droughts) we apply a small, bounded multiplier on
  // [_dynamicMinGap] — at most 1.15× — so the next swap is delayed slightly,
  // smoothing the visual rhythm. Capped low so we can NEVER block a real
  // beat for more than ~50 ms past its natural fire time, preserving the
  // "no zatikanje" guarantee.
  final List<int> _recentGaps = <int>[];
  static const int _recentGapsMax = 3;
  int _prevSwapMsForSpacing = 0;

  /// 1.0 = even, up to 1.15 when the recent gaps are clustered. Conservative
  /// by design: tiny correction is enough to nudge the cadence and large
  /// corrections risk skipping legitimate beats.
  double _spacingMultiplier() {
    if (_recentGaps.length < _recentGapsMax) return 1.0;
    var mn = _recentGaps[0], mx = _recentGaps[0];
    for (final g in _recentGaps) {
      if (g < mn) mn = g;
      if (g > mx) mx = g;
    }
    if (mn <= 0) return 1.0;
    final ratio = mx / mn;
    if (ratio < 1.5) return 1.0;              // already even enough
    if (ratio < 2.5) return 1.05;             // mildly clustered
    return 1.15;                              // very clustered — cap
  }

  void _recordSpacing(int nowMs) {
    if (_prevSwapMsForSpacing > 0) {
      final gap = nowMs - _prevSwapMsForSpacing;
      if (gap > 0 && gap < 5000) {            // ignore long droughts (silence)
        _recentGaps.add(gap);
        if (_recentGaps.length > _recentGapsMax) _recentGaps.removeAt(0);
      } else {
        _recentGaps.clear();                  // reset across silences
      }
    }
    _prevSwapMsForSpacing = nowMs;
  }

  // ── v1.0.8 isRhythmLocked + isBeatImminent + N-beat countdown (Item C) ───
  // Rhythm lock: native conf ≥ 0.62 AND ≥ 8 consecutive solid beats AND
  // ≤ 2 predicted beats without acoustic onset evidence. Reset aggressively
  // on any signal of trouble (lock loss, silence, drift) so the visual can
  // never get stuck behind a stale lock signal. This drives the optional
  // countdown that calms the visual on rock-solid fast music.
  int _consecutiveLockedBeats     = 0;
  int _predictedBeatsWithoutOnset = 0;
  /// Tolerance counter for low-confidence beats.  Resetting
  /// `_consecutiveLockedBeats` on a SINGLE low-conf frame causes flapping
  /// when bpmConfidence oscillates around its threshold (0.62) — typical
  /// during vocal-led bars in otherwise locked music.  We tolerate up to
  /// 2 consecutive low-conf beats before declaring the lock lost.
  int _lowConfBeatStreak = 0;
  static const int _lowConfBeatTolerance = 3;

  bool get _isRhythmLocked =>
      _bpmConfidence >= 0.62 &&
      _consecutiveLockedBeats >= 8 &&
      _predictedBeatsWithoutOnset <= 2;

  /// Per-BPM hold length for the rhythm-locked countdown. INTENTIONALLY
  /// conservative vs the v1.0.8 SQL plan (2/4/8/16) — the user's explicit
  /// constraint is "do not get stuck or repeat", so we cap N at 2 and only
  /// activate above 180 BPM (v1.1.2: raised from 130), where per-beat swaps
  /// genuinely approach flicker. <180 BPM falls back to N=1 (no hold).
  /// Hysteretic countdown-N: BPM oscillating across the 180 boundary used
  /// to flip N every frame (1⇄2), which swaps the "every beat" vs "every
  /// other beat" rule mid-song.  We keep the last committed N and require
  /// ±4 BPM margin + 300 ms hold before flipping.  Exits to N=1 instantly
  /// when rhythm unlocks (safe direction: avoids being stuck on N=2).
  int _lastCountdownN = 1;
  int _lastCountdownFlipMs = 0;
  static const int _countdownHoldMs = 300;
  static const double _countdownBpmMargin = 4.0;
  int _countdownN(int nowMs) {
    if (!_isRhythmLocked) {
      _lastCountdownN = 1;
      return 1;
    }
    // Target N at the raw threshold; we only commit it through hysteresis.
    // v1.1.2: raised 130 → 180 BPM.  At 130 BPM a beat is 461 ms — per-beat
    // swaps are nowhere near flicker (250 ms floor = 240 BPM), so the old
    // threshold dropped every other clear beat for all normal dance/pop/rock
    // tempos once v1.1.2's unified confidence made `_isRhythmLocked` engage
    // reliably.  Only genuinely fast tempos (>180 BPM, beat < 333 ms) now hold
    // every other beat; everything below swaps on every clear beat.
    final desired = _bpm < 180 ? 1 : 2;
    if (desired == _lastCountdownN) return _lastCountdownN;
    // Require BPM clearly past the boundary in the direction of the flip.
    final crossedUp =
        _lastCountdownN == 1 && _bpm >= 180 + _countdownBpmMargin;
    final crossedDown =
        _lastCountdownN == 2 && _bpm < 180 - _countdownBpmMargin;
    if (!(crossedUp || crossedDown)) return _lastCountdownN;
    if (nowMs - _lastCountdownFlipMs < _countdownHoldMs) return _lastCountdownN;
    _lastCountdownN = desired;
    _lastCountdownFlipMs = nowMs;
    return _lastCountdownN;
  }

  /// Beats counted while in the current swap "hold" window. Reset to 0 on
  /// every actual swap. Compared against _countdownN().
  int _beatsSinceSwap = 0;

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _freezeEscapeMs    = (cfg['se_freeze_escape_ms']    as num?)?.toInt()    ?? _freezeEscapeMs;
    _freezeHardMult    = (cfg['se_freeze_hard_mult']    as num?)?.toDouble() ?? _freezeHardMult;
    _kickRefractoryMs  = (cfg['se_kick_refractory_ms']  as num?)?.toInt()    ?? _kickRefractoryMs;
    _gapFloorSearchingMs = (cfg['se_gap_floor_searching'] as num?)?.toDouble() ?? _gapFloorSearchingMs;
    _gapFloorLockedMs  = (cfg['se_gap_floor_locked']    as num?)?.toDouble() ?? _gapFloorLockedMs;
    _beatGapMultiplier = (cfg['se_beat_gap_mult']       as num?)?.toDouble() ?? _beatGapMultiplier;
    _kickBoostMax      = (cfg['se_kick_boost_max']      as num?)?.toDouble() ?? _kickBoostMax;
    _warmupConfThresh  = (cfg['se_warmup_conf_thresh']  as num?)?.toDouble() ?? _warmupConfThresh;
    _pulseConfThresh   = (cfg['se_pulse_conf_thresh']   as num?)?.toDouble() ?? _pulseConfThresh;
    _flywheelHigh      = (cfg['se_flywheel_high']       as num?)?.toDouble() ?? _flywheelHigh;
    _flywheelLow       = (cfg['se_flywheel_low']        as num?)?.toDouble() ?? _flywheelLow;
    _strongOsfThresh     = (cfg['se_strong_osf']        as num?)?.toDouble() ?? _strongOsfThresh;
    _strongConfThresh    = (cfg['se_strong_conf']       as num?)?.toDouble() ?? _strongConfThresh;
    _strongSubBassThresh = (cfg['se_strong_sub_bass']   as num?)?.toDouble() ?? _strongSubBassThresh;
    // Hard floor: post-swap blanking must never drop below 100ms regardless of remote config.
    _strongMinGapMs      = ((cfg['se_strong_min_gap']    as num?)?.toDouble() ?? _strongMinGapMs).clamp(100.0, 800.0);
    _preScheduleMaxMs    = (cfg['ps_max_ms']            as num?)?.toDouble() ?? _preScheduleMaxMs;
    _systemLatencyMs     = (cfg['ps_system_latency_ms'] as num?)?.toDouble() ?? _systemLatencyMs;
    _psFireWindowWidthMs = (cfg['ps_fire_window_ms']     as num?)?.toDouble() ?? _psFireWindowWidthMs;
    _psScheduleBiasMs   = (cfg['ps_schedule_bias_ms']  as num?)?.toDouble() ?? _psScheduleBiasMs;
    if (_psFireWindowWidthMs < 10) _psFireWindowWidthMs = 10;
    if (_psFireWindowWidthMs > 80) _psFireWindowWidthMs = 80;
    if (_psScheduleBiasMs < -20) _psScheduleBiasMs = -20;
    if (_psScheduleBiasMs > 30)  _psScheduleBiasMs = 30;
    // Groove follower — zero extra DSP cost, so defaults are "enabled".
    final grooveEnabled  = (cfg['se_groove_enabled']    as num?)?.toDouble();
    if (grooveEnabled != null) _grooveEnabled = grooveEnabled >= 0.5;
    _grooveIntensityScale = (cfg['se_groove_intensity_scale'] as num?)?.toDouble() ?? _grooveIntensityScale;
    _grooveMinStability   = (cfg['se_groove_min_stability']   as num?)?.toDouble() ?? _grooveMinStability;
    _relOsfMult           = (cfg['se_rel_osf_mult']           as num?)?.toDouble() ?? _relOsfMult;
    _phaseProximity       = (cfg['se_phase_proximity']        as num?)?.toDouble() ?? _phaseProximity;
    final strictOnBeat    = (cfg['se_strict_onbeat']          as num?)?.toDouble();
    if (strictOnBeat != null) _strictOnBeat = strictOnBeat >= 0.5;
    _presenceDampThresh  = (cfg['se_presence_damp_thresh']  as num?)?.toDouble() ?? _presenceDampThresh;
    _presenceDampScale   = (cfg['se_presence_damp_scale']   as num?)?.toDouble() ?? _presenceDampScale;
    _freezeEscapeEnergyThresh = (cfg['se_freeze_escape_energy'] as num?)?.toDouble() ?? _freezeEscapeEnergyThresh;
    _signalMemory.applyRemoteConfig(cfg);
    _cadence.applyRemoteConfig(cfg);
    _evidence.applyRemoteConfig(cfg);
    _mainBeatGate.applyRemoteConfig(cfg);
    _twinDetector.applyRemoteConfig(cfg);
    _driftMonitor.applyRemoteConfig(cfg);
  }

  /// Runtime quality multiplier applied to all gap floors. Driven by
  /// [DeviceChecker.quickCheck] battery + thermal state at session start.
  ///
  /// * 1.0 (default) — normal device, normal battery
  /// * 1.5         — battery < 15% or low-power mode or thermal serious
  /// * 2.5         — thermal critical or battery < 5%
  ///
  /// Higher multiplier = longer cooldown between swaps = fewer paint
  /// triggers per second = lower CPU + GPU + battery use. Visual still
  /// reacts to beats, just at a calmer cadence — better than throttling
  /// frame rate or dimming brightness, both of which are more noticeable.
  void setRuntimeQualityMultiplier(double mult) {
    final m = mult.clamp(1.0, 3.0);
    _gapFloorLockedMs    = (350.0 * m).clamp(350.0, 1200.0);
    _gapFloorSearchingMs = (600.0 * m).clamp(600.0, 2000.0);
    _strongMinGapMs      = (334.0 * m).clamp(334.0, 1000.0);
  }

  /// Musical minimum gap for non-emergency bypass paths (P0 strong-beat, P1
  /// pre-schedule, sleep-wake).  Prevents a second swap from landing visibly
  /// before the next beat after a primary swap has just fired.
  ///
  /// Returns max(beatInterval × 0.75, _strongMinGapMs).  At ≤120 BPM this
  /// raises the floor above WCAG so a force-swap cannot land mid-beat after a
  /// main-path swap.  At >130 BPM WCAG dominates (already ~90% of the beat
  /// interval).  Emergencies — drop edge, boredom force, freeze escape — are
  /// expected to call sites that already bypass this floor explicitly.
  int _bypassMinGapMs() {
    // v1.1.0: absolute 250 ms floor is the final ceiling here.  Even at
    // 240 BPM (oktav-error territory) beatInterval × 0.75 = 187 ms, which
    // is exactly the "barva za moment pa nazaj" symptom the user reported.
    if (_bpm <= 0) return max(_strongMinGapMs.toInt(), _absoluteMinSwapGapMs);
    final beatInterval = 60000.0 / _bpm;
    return max(
      max((beatInterval * 0.75).round(), _strongMinGapMs.toInt()),
      _absoluteMinSwapGapMs,
    );
  }

  /// Classifies a swap candidate as a "main" beat (anchor that should
  /// always fire) vs a "side" beat (subject to [MainBeatGate] side-gap).
  /// Drop edges always count as main.  When we
  /// have no bar info yet (BeatClock searching), every PLL edge is treated
  /// as main so the gate effectively no-ops during warmup — this keeps
  /// the existing search-to-lock behaviour unchanged.
  bool _isMainBeat(AnalyzedAudio a, {bool preScheduleNext = false}) {
    if (a.isDropEdge) return true;
    final hasBarInfo = a.beatClockState != BeatConfidence.searching;
    if (!hasBarInfo) return true;
    if (preScheduleNext) {
      // Pre-schedule predicts the NEXT beat — its bar position is the one
      // that will actually be visible when the pre-fired swap lands.
      final nextBeatInBar = (a.beatInBar + 1) & 3;
      return nextBeatInBar == 0;
    }
    return a.isDownbeat;
  }

  /// True when [phase] is within [_phaseProximity] of either beat edge (0 or
  /// 1).  Cheap (two compares).  Used to reject triggers that land in the
  /// middle of the beat interval — those are almost always subdivisions.
  bool _onBeatPhase(double phase) =>
      phase < _phaseProximity || phase > (1.0 - _phaseProximity);

  /// Phase used for **subdivision / pulse alignment** in SwapEffect.
  ///
  /// [AnalyzedAudio.beatPhase] tracks the native / Dart PLL oscillator that
  /// also drives [AnalyzedAudio.isBeat].  [AnalyzedAudio.flywheelPhase] comes
  /// from [BeatClock], which applies onset-based phase nudges so strong
  /// snares / fills can pull it **away** from the PLL grid while the user
  /// still hears the kick on the PLL timeline.  Gating groove / pulses on
  /// flywheel-only phase therefore produced colour swaps on backbeats when
  /// the arrangement got busier — the classic user report.
  ///
  /// Policy: when [BeatClock] is [locked] and BPM confidence is decent, align
  /// to [beatPhase].  When [searching], trust [flywheelPhase] (PLL phase is
  /// often garbage).  In [drifting], prefer [beatPhase] once confidence is
  /// warm enough, else fall back to the flywheel.
  double _beatAlignmentPhase(AnalyzedAudio a) {
    if (a.beatClockState == BeatConfidence.searching) {
      return a.flywheelPhase;
    }
    // When locked, always use beatPhase — the PLL grid is authoritative.
    // The old 0.42 bar caused flywheelPhase to be used at avg_conf 0.25–0.32,
    // which lets the flywheel drift onto backbeats and produce off-beat swaps
    // (the exact symptom the comment above warns about).
    if (a.beatClockState == BeatConfidence.locked) {
      return a.beatPhase;
    }
    return a.bpmConfidence >= 0.34 ? a.beatPhase : a.flywheelPhase;
  }

  final VisualStateMachine _vsm =
      VisualStateMachine(minHoldMs: 150, decayK: 5.5);

  /// Tracks BPM stability over the last ~2 seconds.
  /// When [SignalMemory.isInSteadyState] is true, only the PLL beat edge
  /// triggers color swaps — heuristic pulses are suppressed so that stable
  /// music produces consistent, beat-locked color alternation.
  final SignalMemory _signalMemory = SignalMemory();

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    final onsetT = AppConstants.onsetForSensitivity(0.5);
    final envT = AppConstants.envForSensitivity(0.5);
    final trigger = f.onset >= onsetT || f.env >= envT;
    final peakIntensity = f.env.clamp(0.2, 1.0) * 0.55;
    final gapOk = nowMs - _lastColorSwapMs >= _dynamicMinGap;
    // v1.1.0 absolute floor (see [_absoluteMinSwapGapMs]).
    final floorOk = nowMs - _lastColorSwapMs >= _absoluteMinSwapGapMs;
    if (trigger && gapOk && floorOk && _vsm.trigger(peakIntensity)) {
      _lastColorSwapMs = nowMs;
      _showingA = !_showingA;
      onRotation?.call(nowMs);
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) return;

    _bpm = a.bpm;
    _bpmConfidence = a.bpmConfidence;

    // Detect lock-loss transition (locked/drifting → searching). Reset cadence
    // to full so the next groove does not inherit a stale halfTime/barOnly.
    if (_prevBeatClockState != BeatConfidence.searching &&
        a.beatClockState == BeatConfidence.searching) {
      _cadence.notifyLockLost(nowMs);
      _driftMonitor.reset();
      // v1.1.0 Phase 2: reset shadow gate on lock-loss so a stale anchor from
      // the previous song doesn't poison the next groove's tick cadence.
      _v2Gate.reset();
      _predictedNextBeatMs = 0;
      // v1.0.8 escape: clear rhythm-lock counters so the countdown
      // disengages immediately when BeatClock loses lock. Prevents
      // "zatikanje": stale lock holding the visual across a tempo change.
      _consecutiveLockedBeats     = 0;
      _predictedBeatsWithoutOnset = 0;
      _lowConfBeatStreak          = 0;
      _beatsSinceSwap             = 0;
    }
    _prevBeatClockState = a.beatClockState;

    // v1.1.0 Phase 2 shadow observation.  The gate ingests BPM + onset
    // edges and decides — using TempoLock + BeatPhasePredictor — when a
    // "clean" tick would fire.  We only record the decision; the swap
    // pipeline below is unchanged.  Cheap: one EMA-style update + one int
    // compare per call.
    if (_v2Gate.onFrame(a, nowMs) != null) {
      BetaTelemetryService.onV2WouldSwap();
    }

    // Sample drift on the PLL beat rising edge: compare the prediction we
    // recorded last frame to where the beat actually landed.  Reset the
    // prediction so the next frame's msToNextBeat seeds a fresh sample.
    if (a.isBeat && !_beatHeld && _predictedNextBeatMs > 0) {
      _driftMonitor.recordBeat(
        predictedMs: _predictedNextBeatMs,
        actualMs: nowMs,
      );
      _predictedNextBeatMs = 0;
    }
    // Re-seed prediction whenever BeatClock has a forward estimate. The
    // sample on the next edge will compare actual_fire_ms - this value.
    if (a.beatClockState != BeatConfidence.searching && a.msToNextBeat > 0) {
      _predictedNextBeatMs = nowMs + a.msToNextBeat.round();
    }
    // When drift crosses the lock-loss floor, drop cadence so the visual
    // stops chasing the old grid while BeatClock decides whether to
    // re-lock.  Cadence reset is cheap and reversible — no risk if the
    // monitor is wrong, just a brief return to per-beat swaps.
    if (_driftMonitor.lockLost) {
      _cadence.notifyLockLost(nowMs);
      _driftMonitor.reset();
    }

    // Frame delta — reused by kick-detector EMAs AND the acoustic-evidence
    // EMAs below.  Computing it here (before the force-swap block) means
    // early returns from the force-swap path still record evidence for the
    // next frame; otherwise evidence would freeze whenever a force-swap
    // fired, which is precisely when we most want it updated.
    final dtMsAudio = (_lastAudioTimestampMs > 0)
        ? (a.raw.timestamp - _lastAudioTimestampMs).clamp(1, 200).toDouble()
        : 25.0;

    // Acoustic-evidence update.  Cheap (two exp()s, two multiplies, two adds)
    // and runs once per frame.  After this call, [_evidence.isSilent],
    // [_evidence.isPlaying] and [_evidence.isMasked] are up to date.
    _evidence.update(a, nowMs, dtMsAudio);
    BetaTelemetryService.onPresenceSample(_evidence.presence);

    // Silence→playing transition: music resumed after genuine silence (e.g. the
    // 4-bar drop anticipation that ends with the kick). Reset cadence to full and
    // clear the freeze counter so the first loud hit after silence gets maximum
    // visual response without cadence throttling or freeze-escape overhead.
    if (_wasSilent && !_evidence.isSilent) {
      _cadence.notifyLockLost(nowMs);
      _frozenMs = 0;
      // v1.0.8 escape: silence-to-music transition resets the countdown so
      // the first audible beat after a break always swaps immediately.
      _beatsSinceSwap = 0;
      _predictedBeatsWithoutOnset = 0;
      _recentGaps.clear();
      _prevSwapMsForSpacing = 0;
      // Sleep-mode wake swap: fire an immediate color flip the instant music
      // resumes. The silence was the "hold" period — the visual should respond
      // as soon as audio returns, before the beat detector has had time to fire.
      // Gap guard prevents double-swap if this path is somehow re-entered quickly.
      // v1.1.0: absolute floor enforced alongside _strongMinGapMs.
      if (nowMs - _lastColorSwapMs > _strongMinGapMs &&
          nowMs - _lastColorSwapMs >= _absoluteMinSwapGapMs) {
        _lastColorSwapMs = nowMs;
        _showingA = !_showingA;
        onRotation?.call(nowMs);
        _vsm.trigger(1.0);
        _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
        _mainBeatGate.record(nowMs);
        BetaTelemetryService.onColorSwap();
        _recordSpacing(nowMs);
        _logPath('sw');
        _logPhase(a);
      }
    }
    _wasSilent = _evidence.isSilent;

    // Prolonged searching tracker: count consecutive ms in searching state.
    // Resets to 0 whenever BeatClock transitions out (drifting or locked),
    // so this only reflects the CURRENT uninterrupted search episode.
    if (a.beatClockState == BeatConfidence.searching) {
      _searchingMs = (_searchingMs + dtMsAudio.toInt()).clamp(0, 30000);
    } else {
      _searchingMs = 0;
    }

    final evidencePresent = _evidence.presence >= _evidencePresenceMin;
    // True when: audio is playing, we have a BPM, and no real PLL beat edge for
    // >1.5 beat periods (vocal bridge / soft mix).  Used to trust flywheel and
    // light on-beat pulses so the screen does not sit still for 3–4 beats.
    final pllMasked =
        _bpm > 0 && _evidence.isMasked(nowMs, _bpm) && evidencePresent;

    // ── P0 Force-swap bypass ──────────────────────────────────────────────────
    // When we see an unambiguously strong beat (high native OSF + confident BPM
    // + clear sub-bass), bypass VSM hold and _dynamicMinGap.  The visual must
    // respond to every obvious kick — otherwise users feel the app "ignored"
    // it.  Absolute 180 ms floor between forced swaps; still safe because
    // SwapEffect changes color rather than strobes luminance.
    final osf = a.raw.nativeOsf ?? 0.0;
    final osfSlope = osf - _prevOsf; // positive = attack, negative = decay
    _prevOsf = osf;
    final subBass = a.raw.bands.isNotEmpty ? a.raw.bands[0] : 0.0;

    // Update the long-window OSF EMA used by the relative-loudness gate.  A
    // fixed 2 s time constant keeps this cheap (one exp already in the frame
    // delta block above would cost more than just picking a small constant)
    // and stable across the 30/45/60 Hz feature rates.
    _osfLongEma = _osfLongEma * 0.985 + osf * 0.015;
    // "Strong enough vs the song's own loudness": fires on OSF spikes that
    // are 1.6× (default) the local average even if they never cross the
    // absolute seStrongOsf threshold.  This is what lets quiet ambient /
    // vocal / downtempo music still land a guaranteed swap on its own peaks.
    final osfIsRelativeSpike = _osfLongEma > 0.02 &&
        osf > _osfLongEma * _relOsfMult &&
        osf > 0.35; // hard floor so mic hiss cannot satisfy the ratio

    final strongAbsolute = osf > _strongOsfThresh &&
        a.bpmConfidence > _strongConfThresh &&
        subBass > _strongSubBassThresh;
    // Relative path is gentler: it only needs a beat + confidence, not the
    // full sub-bass + absolute-OSF evidence.  Enabled by the groove flag.
    // MUST be close to the actual beat phase — otherwise the relative spike
    // is almost certainly a snare / hat subdivision pretending to be a beat.
    // Evidence requirement is cheap redundancy (osf > 0.35 already implies
    // audio) but makes the intent of this branch explicit: "only when we
    // truly hear a spike on-beat".  Prevents edge cases where isolated mic
    // pops during venue silence ever hit this path.
    // Relative OSF groove: **disabled while BeatClock is locked**.  At lock
    // the grid is trustworthy; this path was still firing on snare / clap
    // spikes that coincided with `isBeat` jitter.  Groove stays active in
    // drifting / searching where we need the extra help.
    final strongRelative = _grooveEnabled &&
        a.beatClockState != BeatConfidence.locked &&
        osfIsRelativeSpike &&
        a.bpmConfidence > _strongConfThresh * 0.8 &&
        _onBeatPhase(_beatAlignmentPhase(a)) &&
        !_evidence.isSilent;
    // Off-beat discipline (D): when locked, even an absolute-strong kick must
    // land on-beat. strongRelative already checks phase; this extends the same
    // guard to strongAbsolute so a loud mid-beat hit can't force an off-beat
    // swap. No-op while searching/drifting (phase unreliable) and for drops.
    final forceOnBeatOk = !_strictOnBeat ||
        a.beatClockState != BeatConfidence.locked ||
        _onBeatPhase(a.beatPhase);
    final strongBeat =
        a.isBeat && (strongAbsolute || strongRelative) && forceOnBeatOk;
    // A musical drop is an even stronger reason to swap — treat its edge as a
    // guaranteed force-swap regardless of the per-frame DSP gates. The
    // boredom detector's force hint is a *backstop*: it only fires when the
    // visual has been stuck for 60 s (hard ceiling) or 30 s + sustained
    // energy. Treat it the same as a drop edge so the gates can't swallow
    // the very rotation the backstop is requesting.
    final boredomForce = a.visualRotateHint == RotateUrgency.force;
    final forceNow = strongBeat || a.isDropEdge || boredomForce;
    // Force / drop path must never be throttled by SwapCadence — when the
    // regulator is in halfTime or barOnly it was skipping obvious kicks and
    // reads as a "stuck" or missed beat.  Cadence still applies to the
    // non-bypass PLL + heuristic path below.
    //
    // During searching state the beat grid is unknown, so the strongRelative
    // path can fire on every loud transient (snare, hi-hat, reverb tail) at
    // only the 180ms floor.  Apply the same conservative 600ms floor used by
    // the normal heuristic path so unclear-beat music doesn't produce rapid
    // random colour changes.  Drop edges and boredom-force are excluded — they
    // are musically unambiguous and must always fire immediately.
    // Floor selection:
    //   • Searching state (no reliable grid) → conservative search floor
    //   • Emergencies (drop edge / boredom force) → WCAG-only (must fire)
    //   • Strong beat with a known grid → musical floor (≥75% of beat
    //     interval) so a P0 swap cannot land mid-beat after a recent
    //     main-path swap. This is the "double color" fix.
    final isEmergency = a.isDropEdge || boredomForce;
    final forceMinGapMs = (!isEmergency &&
            a.beatClockState == BeatConfidence.searching)
        ? _gapFloorSearchingMs.toInt()
        : (isEmergency ? _strongMinGapMs.toInt() : _bypassMinGapMs());
    if (forceNow &&
        (nowMs - _lastColorSwapMs) > forceMinGapMs &&
        (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs) {
      _lastColorSwapMs = nowMs;
      _frozenMs = 0;
      _showingA = !_showingA;
      onRotation?.call(nowMs);
      _beatHeld = a.isBeat;
      _lastAudioTimestampMs = a.raw.timestamp;
      _prevFlywheelPhase = a.flywheelPhase;
      _beatIndex += 1;
      _lastScheduledBeatIndex = _beatIndex;
      // Prime the VSM so it reports a hold/decay in paint() too.
      _vsm.trigger(1.0);
      _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
      // Record to MainBeatGate so a subsequent "side" beat respects the
      // side-gap after this force-swap too.
      _mainBeatGate.record(nowMs);
      _twinDetector.recordBeat(
        osfPeak: a.raw.nativeOsf ?? 0.0,
        nowMs: nowMs,
        isDownbeat: a.isDownbeat,
      );
      // Latency measurement: `a.raw.timestamp` is the mic/PLL timestamp;
      // `nowMs` is when our Dart-side paint pipeline observed it. The
      // difference is a lower bound on audio-to-pixel latency.
      BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
      BetaTelemetryService.onColorSwap();
      BetaTelemetryService.onForceSwap();
      _recordSpacing(nowMs);
      _beatsSinceSwap = 0;
      _logPath('P0');
      _logPhase(a);
      return;
    }

    // ── P1 Pre-schedule ───────────────────────────────────────────────────────
    // When BeatClock is confident and knows the next beat is within our
    // lookahead window minus system latency, fire a swap NOW so the paint
    // lands ON the beat rather than after it. Guarded by `_lastScheduledBeatIndex`
    // so a single upcoming beat is only pre-fired once.
    //
    // Acoustic-evidence gate:
    //   • `evidencePresent` guards the *normal* path — we must actually
    //     hear music before predicting. This is the single biggest defence
    //     against phantom swaps after a song ends.
    //   • `maskedRescuePath` opens a secondary window when BeatClock has
    //     dropped to `drifting` but audio is clearly present and no PLL
    //     beat has fired for > 1.5 beat periods.  This is the exact state
    //     of a vocal-only bridge or a quiet breakdown — letting the flywheel
    //     keep predicting here prevents the "freeze for 2 bars" problem
    //     the user described.
    if (_evidence.isSilent) {
      // Music has stopped; do not flywheel the screen.
      BetaTelemetryService.onEvidenceSilentSkip();
    } else {
      // `locked` state IS the timing quality signal — BeatClock's flywheel has
      // established a stable grid.  Adding a bpmConfidence floor (was 0.55,
      // briefly 0.40) is double-gating the wrong metric: bpmConfidence comes
      // from the native PLL and stays at 0.25–0.32 on real devices even when the
      // clock is solidly locked.  Result: pre-schedule never fired and effects
      // landed ~40 ms late (full A2V latency) for the entire session.  The
      // rescue paths (maskedRescuePath, searchingMaskedRescue) have never
      // required bpmConfidence — normalPath should be consistent.
      // Safety nets already in place: evidencePresent gate, _driftMonitor,
      // _mainBeatGate (180 ms floor), and _beatIndex de-dup.
      final normalPath = a.beatClockState == BeatConfidence.locked && evidencePresent;
      final maskedRescuePath = a.beatClockState == BeatConfidence.drifting &&
          _signalMemory.stabilityScore >= 0.48 &&
          pllMasked;
      // Searching but tempo was stable recently and PLL is masked — carry
      // prediction through vocal bridges without freezing until groove unlocks.
      final searchingMaskedRescue = a.beatClockState == BeatConfidence.searching &&
          _grooveEnabled &&
          _signalMemory.stabilityScore >= 0.50 &&
          _bpm > 0 &&
          pllMasked;
      if ((normalPath || maskedRescuePath || searchingMaskedRescue) &&
          a.msToNextBeat > 0 &&
          a.msToNextBeat < _preScheduleMaxMs) {
      // Fire when [msToNextBeat] is within
      //   [effLatency - _psFireWindowWidthMs, effLatency]
      // so 30–40 Hz feature rates do not skip the 16ms-wide window that used
      // to make swaps land a frame late.  [effLatency] = system + schedule bias.
      final effLatency =
          _systemLatencyMs + _psScheduleBiasMs; // e.g. bias +3 → less *lag*
      final fireLo = (effLatency - _psFireWindowWidthMs).clamp(0.0, 200.0);
      // SwapCadence is intentionally NOT applied to pre-schedule — it was
      // skipping musically valid predicted beats.  Rate is still capped by
      // MainBeatGate + phase proximity + acoustic evidence.
      // Main-beat gate: the gate is evaluated at the *expected beat
      // arrival time* (nowMs + msToNextBeat), not at the pre-schedule
      // call time.  Without this shift the gate would see a gap of
      // (beatInterval − systemLatency) — slightly less than one beat
      // interval — and reject every side-beat pre-schedule at the
      // default sideGapBeats of 1.0, pushing us back onto the higher-
      // latency main-path fire.  Using the predicted arrival time makes
      // the gate coherent: "will this swap, when it appears, still be
      // at least sideGapBeats away from the previous swap?"
      final nextIsMainForGate = _isMainBeat(a, preScheduleNext: true);
      final predictedFireMs = nowMs + a.msToNextBeat.round();
      final preScheduleMainOk = maskedRescuePath ||
          searchingMaskedRescue ||
          _mainBeatGate.allow(
            isMain: nextIsMainForGate,
            bpm: _bpm,
            nowMs: predictedFireMs,
          );
      if (!preScheduleMainOk && !nextIsMainForGate) {
        BetaTelemetryService.onMainBeatSideReject();
      }
      if (a.msToNextBeat <= effLatency &&
          a.msToNextBeat >= fireLo &&
          preScheduleMainOk &&
          _beatIndex != _lastScheduledBeatIndex &&
          (nowMs - _lastColorSwapMs) > _bypassMinGapMs() &&
          (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs) {
        _lastColorSwapMs = nowMs;
        _frozenMs = 0;
        _showingA = !_showingA;
        onRotation?.call(nowMs);
        _beatIndex += 1;
        _lastScheduledBeatIndex = _beatIndex;
        _lastAudioTimestampMs = a.raw.timestamp;
        _prevFlywheelPhase = a.flywheelPhase;
        _vsm.trigger(0.85);
        _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
        _mainBeatGate.record(nowMs);
        // Pre-schedule fires for the *next* beat, so isDownbeat must reflect
        // that beat's bar position, not the current one.
        _twinDetector.recordBeat(
          osfPeak: a.raw.nativeOsf ?? 0.0,
          nowMs: nowMs,
          isDownbeat: _isMainBeat(a, preScheduleNext: true),
        );
        BetaTelemetryService.onColorSwap();
        BetaTelemetryService.onPreSchedule();
        if (maskedRescuePath || searchingMaskedRescue) {
          BetaTelemetryService.onMaskedRescue();
        }
        _recordSpacing(nowMs);
        _beatsSinceSwap = 0;
        _logPath('P1');
        _logPhase(a);
        return;
      }
      }
    }
    // Advance beat index on the rising edge of isBeat so upcoming schedule
    // logic has a stable "beat number" for de-duplication.
    if (a.isBeat && !_beatHeld) {
      _beatIndex += 1;
    }

    // Sub-bass kick detector — only active at low confidence as fallback.
    // At high confidence, kick IS the beat and isBeat handles it cleanly.
    // Bug 2 fix: gate isKick with per-kick refractory so reverb tails
    // (80–150ms after the real kick) cannot re-arm the detector and double-fire.
    //
    // Frame-rate-independent EMA: alpha = 1 - exp(-dt / τ) keeps the time
    // constant τ fixed at 300ms regardless of whether the device runs at 30Hz
    // or 60Hz. Without this, a 60Hz device has 2× higher kick sensitivity
    // than a 30Hz device for identical audio input.
    final dtMs = dtMsAudio;
    _lastAudioTimestampMs = a.raw.timestamp;
    final shortAlpha = 1.0 - exp(-dtMs / 300.0); // τ = 300ms
    final longAlpha  = 1.0 - exp(-dtMs / 1000.0); // τ = 1000ms
    _smoothSubBass    = _smoothSubBass    * (1.0 - shortAlpha) + a.raw.bands[0] * shortAlpha;
    final kickRefractoryOk = nowMs - _lastKickSwapMs >= _kickRefractoryMs;
    final isKick = kickRefractoryOk &&
        a.raw.bands[0] > _smoothSubBass * 1.8 &&
        a.raw.bands[0] > 0.10;

    // Medium-term EMA: slower window (~1s) for contextual sub-bass level.
    _recentSubBassAvg = _recentSubBassAvg * (1.0 - longAlpha) + a.raw.bands[0] * longAlpha;

    // Beat as one shot per 0→1 edge so the same beat does not toggle twice.
    final beatEdge = a.isBeat && !_beatHeld;
    _beatHeld = a.isBeat;

    // v1.0.8 rhythm-lock bookkeeping.
    //   • Every confident PLL beat edge advances the "consecutive" counter
    //     and clears the predicted-without-onset penalty (real onset arrived).
    //   • A low-confidence or missing beat decays both counters quickly so
    //     the lock signal can never persist across a tempo change.
    //   • Count beats since last actual swap so the countdown gate can fire.
    if (beatEdge) {
      _beatsSinceSwap++;
      if (a.bpmConfidence >= 0.62 &&
          a.beatClockState == BeatConfidence.locked) {
        _lowConfBeatStreak = 0;
        if (_consecutiveLockedBeats < 1000) _consecutiveLockedBeats++;
      } else {
        _lowConfBeatStreak++;
        if (_lowConfBeatStreak >= _lowConfBeatTolerance) {
          _consecutiveLockedBeats = 0;
        }
      }
      if (_predictedBeatsWithoutOnset > 0) _predictedBeatsWithoutOnset--;
    }

    // Flywheel beat edge: fires when BeatClock phase wraps (≥0.85 → <0.15)
    // and native PLL did NOT fire this frame. Used as a safety-net in steady
    // state so a single native miss does not freeze the screen for a full beat.
    // Only active when BeatClock is locked or drifting — never when searching
    // (searching = tempo uncertain → flywheel phase is unreliable), UNLESS
    // the groove path is enabled and SignalMemory says the tempo was stable
    // very recently.  In that case we allow the flywheel to keep carrying
    // the visual through a quiet passage rather than letting the screen
    // freeze for several seconds.
    final flywheelCrossed = _prevFlywheelPhase >= _flywheelHigh && a.flywheelPhase < _flywheelLow;
    _prevFlywheelPhase = a.flywheelPhase;
    final searching = a.beatClockState == BeatConfidence.searching;
    // Stability read is O(1) — SignalMemory maintains running sums.
    final grooveAllowsSearching = _grooveEnabled &&
        _signalMemory.stabilityScore >= _grooveMinStability;
    // Evidence guard: flywheelCrossed fires once per beat period purely
    // from the clock; without this check it would happily swap colours
    // forever in silence.  The `isSilent` veto is strict ("really no
    // audio"), while `evidencePresent` is a softer "audio is clearly
    // here" threshold — one keeps us from firing on noise-floor mic
    // hiss, the other avoids freezing in quiet-but-real passages.
    final flywheelEvidenceOk = !_evidence.isSilent && evidencePresent;
    // When locked, only accept flywheel rescue if **PLL phase** is also near a
    // beat boundary — otherwise BeatClock's onset nudge made the flywheel
    // wrap on a backbeat while the audible kick stayed on the PLL grid.
    // If we are already in [pllMasked] (no PLL edges for 1.5+ beats) but
    // energy is clearly present, the kick grid is inaudible — trust the flywheel.
    // Raised energy gate 0.08 → 0.15 AND added evidencePresent: at 0.08, crowd
    // hum and vocal-only bridges satisfied the threshold and produced phantom
    // swaps during quiet sections. 0.15 + evidencePresent requires both a real
    // signal floor AND audible musical content.
    final flywheelAgreesWithPll = a.beatClockState != BeatConfidence.locked ||
        _onBeatPhase(a.beatPhase) ||
        (pllMasked && a.energyLevel > 0.15 && evidencePresent);
    final flywheelFallback = flywheelCrossed &&
        !a.isBeat && // only when native PLL missed
        (!searching || grooveAllowsSearching) &&
        flywheelEvidenceOk &&
        flywheelAgreesWithPll;
    if (flywheelCrossed && !a.isBeat && !flywheelEvidenceOk) {
      // Counted for telemetry so we can see how often silence gating
      // actually prevents phantom visual swaps in the wild.
      BetaTelemetryService.onEvidenceSilentSkip();
    }
    // True when this specific swap is being driven only by the flywheel
    // (no PLL beat, no heuristic pulse).  Used further below to tone the
    // visual intensity down so quiet-music grooves feel appropriate rather
    // than loud.
    final isGrooveSwap = flywheelFallback &&
        osf < _strongOsfThresh * 0.7 &&
        a.pulseConfidence < _pulseConfThresh;

    // BPM-aware minimum gap: 78% of beat interval → at most one swap per beat.
    // Floor is 350ms (≈ 2.86 Hz) when BPM is known, 600ms when searching.
    //
    // The higher searching floor (600ms ≈ 1.67 Hz) prevents cluster storms
    // in noisy environments where multiple transients (kick, snare, hi-hat)
    // arrive within one beat period and each independently satisfies the
    // low-confidence trigger condition. Without the higher floor, the gap of
    // 350ms allows up to 2.85 Hz firing — visible as rapid random flickering.
    // 600ms keeps the visual rate at ≤ 1.67 Hz while the system finds the beat.
    //
    // Flywheel not-searching → use BPM even during native confidence warmup.
    final useBpmForGap = (_bpm > 0 && _bpmConfidence > 0.28) ||
        (_bpm > 0 && a.beatClockState != BeatConfidence.searching);
    final beatIntervalMs = useBpmForGap ? (60000.0 / _bpm) : 450.0;
    // Ambient mode: if BeatClock has been searching for >5 s with no stable tempo
    // (stabilityScore < 0.20), the music probably has no clear beat (ambient,
    // spoken word, quiet intro). Apply a 2.5× stricter gap floor so every
    // ambient note doesn't trigger a visual swap. Resets automatically when
    // BeatClock finds a stable tempo (_searchingMs resets to 0 on state change).
    final prolongedAmbient = a.beatClockState == BeatConfidence.searching &&
        _searchingMs > 5000 &&
        _signalMemory.stabilityScore < 0.20;
    // Floor adapts to BeatClock confidence: tighter when BPM is known,
    // conservative when searching to suppress noisy-environment flickering.
    // In prolonged-ambient mode, floor is raised further to ~1500ms.
    final gapFloorMs = a.beatClockState == BeatConfidence.searching
        ? (prolongedAmbient
            ? (_gapFloorSearchingMs * 2.5).clamp(600.0, 2000.0)
            : _gapFloorSearchingMs)
        : _gapFloorLockedMs;
    // Contextual kick boost: shorten cooldown up to _kickBoostMax % for kicks
    // that are significantly louder than the recent average (e.g. the first
    // kick after a quiet buildup). WCAG 2.3.1 floor is preserved by the clamp.
    final subBassBoost = _subBassRelativeBoost(a);
    // Presence-based damping: as music energy fades the visual swap rate follows.
    // Multiplier 1.0 at normal presence; up to ~2.8× as presence approaches 0.
    final presenceDamp = _evidence.presence < _presenceDampThresh
        ? 1.0 + (_presenceDampThresh - _evidence.presence) * _presenceDampScale
        : 1.0;
    // FPS-based damping: when the device is struggling to render at the target
    // frame rate, reduce swap frequency so the visual stays smooth and legible.
    // Thresholds: <30fps → 1.5×, <20fps → 2×, <15fps → 3× longer gaps.
    final fpsDamp = _avgFrameMs > 66.0 ? 3.0
        : _avgFrameMs > 50.0 ? 2.0
        : _avgFrameMs > 33.0 ? 1.5
        : 1.0;
    // Equal-spacing nudge (Item B). Bounded to 1.0–1.15× so this can only
    // smooth a clustered cadence — it can never delay a real beat enough
    // to skip it. Combines multiplicatively with the existing dampers.
    final spacingDamp = _spacingMultiplier();
    // Confidence damp (v1.1.1 follow-up): when BPM confidence is low, the
    // detector is flapping between octaves and the beat grid is unreliable.
    // Stretch the min-gap so we don't over-fire on each false onset. Bounded
    // to 1.0–1.4× so high-confidence music is untouched.
    final confidenceDamp = _bpmConfidence < 0.20 ? 1.4
        : _bpmConfidence < 0.30 ? 1.2
        : 1.0;
    _dynamicMinGap =
        (beatIntervalMs * _beatGapMultiplier * (1.0 - subBassBoost * _kickBoostMax)
                * presenceDamp * fpsDamp * spacingDamp * confidenceDamp)
            .clamp(gapFloorMs, 1800.0) // raised cap 900→1800 to allow damping range
            .toInt();

    // BPM-aware VSM hold: ensures VSM also blocks re-triggers within the beat.
    _vsm.updateBpmHold(_bpm, _bpmConfidence);

    var peakIntensity = a.isFallbackPulse
        ? a.energyLevel.clamp(0.2, 0.5)
        : (a.pulseConfidence > 0 ? a.pulseConfidence : a.energyLevel)
            .clamp(0.4, 1.0);
    // Groove swap: flywheel-only trigger on quiet rhythmic content.  We flip
    // the color but with a softer peak so the transition feels more like a
    // natural "next beat" than a forceful kick.  Applied *before* the
    // downbeat accent so a downbeat-on-groove still feels a touch stronger
    // than the surrounding grooves, just like in real music.
    if (isGrooveSwap) {
      peakIntensity = (peakIntensity * _grooveIntensityScale).clamp(0.2, 1.0);
    }
    // Downbeat accent: a locked beat that lands on bar position 0 gets a small
    // intensity boost so the resulting swap feels slightly more decisive than
    // the preceding off-downbeat swaps. Clamped to 1.0 so we never exceed the
    // peak window the state machine is tuned for.
    if (a.isDownbeat) {
      peakIntensity = (peakIntensity + 0.15).clamp(0.0, 1.0);
    }

    // ── Signal stability gate ─────────────────────────────────────────────────
    // Track BPM consistency over the last ~2 seconds. When the tempo has been
    // stable and confident (steady state), suppress the heuristic pulse path
    // entirely — only the PLL beat edge triggers swaps. This eliminates the
    // random-looking color changes that occur when heuristic pulses (snare,
    // hi-hat anticipations) fire at different phases than the real beat edge.
    _signalMemory.update(a.bpm, a.bpmConfidence);
    final inSteadyState = _signalMemory.isInSteadyState;

    final elapsedMs = nowMs - _lastColorSwapMs;

    // Beat path: primary = native/PLL beat edge; secondary = flywheel fallback
    // when native missed exactly one beat (avoids 1-beat screen freeze in
    // steady state where the heuristic pulse path is suppressed).
    final wantsBeatSwap = (beatEdge || flywheelFallback) && elapsedMs >= _dynamicMinGap;

    // When [pllMasked] (no PLL edge for 1.5+ beats but music present), re-enable
    // a narrow on-beat pulse path even in steady state so the colour layer does
    // not freeze for several beats.  [maskPulse] gates that path to audible energy.
    final maskPulse = pllMasked && a.energyLevel > 0.10;
    // OSF slope gate: block pulse swaps during the decay phase of sustained
    // notes (pads, vocals, slow bass). Exempt: isKick (sub-bass attack is
    // inherently a rising event), maskPulse (rescue path when PLL is masked),
    // and searching state (no grid, trust the pulse to find the beat).
    final osfOnAttack = osfSlope > _osfSlopeThresh ||
        isKick ||
        maskPulse ||
        a.beatClockState == BeatConfidence.searching;
    final wantsPulseSwap = osfOnAttack &&
        (!inSteadyState || maskPulse) &&
        _swapPulseTrigger(a, isKick: isKick, pllAudibleDropout: maskPulse) &&
        elapsedMs >= _dynamicMinGap;

    // ── Bug 1 fix: freeze escape ──────────────────────────────────────────────
    // Count elapsed ms since the last color swap while music is audible.
    // Threshold raised 0.12 → _freezeEscapeEnergyThresh (default 0.25) so
    // low-level venue noise (crowd hum, stage reverb) during a pre-drop silence
    // no longer drives the counter up and triggers spurious swaps.
    // isSilent provides a second veto even when energy briefly spikes above
    // the threshold (e.g. a single clap in an otherwise silent passage).
    if (a.energyLevel > _freezeEscapeEnergyThresh && !_evidence.isSilent && _lastColorSwapMs > 0) {
      _frozenMs = nowMs - _lastColorSwapMs;
    } else if (a.energyLevel <= _freezeEscapeEnergyThresh || _evidence.isSilent) {
      _frozenMs = 0; // quiet or silent → reset counter
    }
    // Escape activates on TIME + audibility alone (line 1129 already gates the
    // counter on energy + not-silent + prior swap). The previous gate also
    // required [wantsPulseSwap], but in steady state that path needs maskPulse
    // (PLL silent for 1.5+ beats). When beats are CLEAR but [a.bpmConfidence]
    // dips below 0.28 mid-session, lockedPllBeat=false → vsmPeak (~0.40) falls
    // under retriggerMinPeak (0.42) → the VSM silently drops the swap →
    // _frozenMs accumulates indefinitely → visual freezes forever because the
    // pulse-path gate never opens. Decoupling lets every must-fire bypass
    // (cadence / mbg / twin / countdown / warmup) honour the timeout regardless
    // of which candidate (beat or pulse) is currently eligible.
    final freezeEscapeActive = _frozenMs >= _freezeEscapeMs;
    // Persistent freeze: only this breaks Step D off-beat discipline. A normal
    // freeze-escape still honors the phase gate so the rescue lands on-grid.
    final freezeEscapeHard = _frozenMs >= (_freezeEscapeMs * _freezeHardMult);

    // Warmup gate: before steady state AND confidence is low, suppress
    // heuristic pulse swaps (they fire chaotically). PLL beat edge is always
    // allowed — it is already a clean, filtered signal from the native layer.
    // Exception: freeze escape overrides the gate after 3 s of frozen + audio.
    // Exception: [maskPulse] — PLL is present but inaudible; on-beat pulses are gated.
    final warmupBlock = !inSteadyState &&
        _bpmConfidence < _warmupConfThresh &&
        !freezeEscapeActive &&
        !maskPulse;
    final allowedPulseSwap = !warmupBlock && wantsPulseSwap;

    // Arm kick refractory whenever a kick is detected — regardless of whether
    // it triggered a swap — so reverb tails cannot re-arm it immediately after.
    if (isKick) {
      _lastKickSwapMs = nowMs;
    } else if (!kickRefractoryOk && a.raw.bands[0] > _smoothSubBass * 1.8 && a.raw.bands[0] > 0.10) {
      // A kick was detected but blocked by refractory — record for telemetry.
      BetaTelemetryService.onKickRefractory();
    }

    // Record freeze escape trigger before the swap gate.
    if (freezeEscapeActive) BetaTelemetryService.onFreezeEscape();

    // Pulse path must also clear the beat-phase proximity gate — the kick
    // detector, hat anticipations, etc. often fire in the middle of the
    // beat interval, which to the eye is subdivision flicker.  PLL beat
    // edge path (`wantsBeatSwap`) is exempt because it IS the beat edge.
    final pulsePhaseOk = a.beatClockState == BeatConfidence.searching ||
        _onBeatPhase(_beatAlignmentPhase(a)) ||
        (maskPulse && a.isOnBeatPulse);
    final phaseAllowsPulse = !allowedPulseSwap || pulsePhaseOk;

    // Cadence: throttles heuristic + flywheel-only swaps when the recent
    // swap density is high.  Native PLL rising edges while **locked** are
    // exempt — the user perceives those as the ground truth grid; skipping
    // them felt like random misses even at clear tempo.
    final cadenceAllowsSwap = freezeEscapeActive ||
        (beatEdge && a.beatClockState == BeatConfidence.locked) ||
        (flywheelFallback && a.beatClockState == BeatConfidence.locked) ||
        (flywheelFallback && pllMasked) ||
        _cadence.allow(
          beatInBar: a.beatInBar,
          hasBarInfo: a.beatClockState != BeatConfidence.searching,
          isDownbeat: a.isDownbeat,
          nowMs: nowMs,
        );

    // Main-beat-first gate: hard floor on swap rate.  Exemptions:
    //   • Freeze escape — the visual must break out after 3 s of
    //     silence regardless of which bar position we are on.
    //   • Flywheel fallback — PLL missed this beat; the flywheel is
    //     precisely *trying* to cover that miss.  Letting the gate
    //     reject this would mean the missed beat freezes the visual
    //     for a full beat period, which is the exact "lag" symptom
    //     the gate was supposed to prevent.
    //   • Downbeats and drop edges (via isMain = true inside the gate).
    final currentIsMainForGate = _isMainBeat(a);
    final mainBeatAllowsSwap = freezeEscapeActive ||
        flywheelFallback ||
        _mainBeatGate.allow(
          isMain: currentIsMainForGate,
          bpm: _bpm,
          nowMs: nowMs,
        );
    // Twin-similarity gate: blocks side-beat swaps when recent sides are
    // markedly weaker / off-tempo vs mains (typical hi-hat, ghost snare).
    // Mains, freeze-escape and flywheel-fallback bypass — same exemption
    // shape as MainBeatGate so the two gates compose without surprises.
    final twinAllowsSide = currentIsMainForGate ||
        freezeEscapeActive ||
        flywheelFallback ||
        _twinDetector.sideAllowed;
    if (!mainBeatAllowsSwap &&
        !currentIsMainForGate &&
        (wantsBeatSwap || allowedPulseSwap)) {
      // Only count a reject if a swap would otherwise have been attempted,
      // to avoid inflating the counter on frames where no candidate exists.
      BetaTelemetryService.onMainBeatSideReject();
    }

    // v1.0.8 N-beat countdown (Item C). Active ONLY when the rhythm is
    // verifiably locked AND the BPM is fast enough that per-beat swaps feel
    // like flicker. Holds for (N-1) beats then releases the next swap on
    // the Nth beat — always on the beat, never off-grid. Bypassed by every
    // "must-fire" path: freeze escape, drop edge, boredom force, flywheel
    // rescue, force/strong absolute. Pre-schedule and P0 already returned
    // earlier so we only need to gate the standard wantsBeatSwap path here.
    final n = _countdownN(nowMs);
    final countdownActive = n > 1;
    // Phase-flip prevention: the countdown gate intentionally fires every Nth
    // beat. The natural intent is "swap on mains, skip sides" — but the gate
    // itself is rhythmically indifferent, it only counts beat edges. If a main
    // beat is silently dropped downstream (VSM hold/decay, cadence rejection,
    // …) `_beatsSinceSwap` is NOT reset and keeps incrementing, so on the very
    // next beat — which is a SIDE — the countdown is satisfied and the side
    // sneaks through every other gate (MBG side gap is already ≥1 beat).
    // Result: the swap pattern jumps onto the off-beats for a bar or two until
    // another miss bumps it back. The user perceives this as "stalling and
    // then flipping rhythm". Requiring `currentIsMainForGate` here keeps the
    // countdown anchored to actual main-beat positions; sides simply wait. In
    // `searching` state `_isMainBeat` returns true for every beat, so this
    // tightening has no effect until bar info is available — exactly when we
    // want phase discipline. Freeze-escape (after 1200 ms frozen) still fires
    // on any beat so the visual cannot get permanently stuck on a missed-main
    // chain.
    final countdownAllows = !countdownActive ||
        freezeEscapeActive ||
        a.isDropEdge ||
        boredomForce ||
        flywheelFallback ||
        (_beatsSinceSwap >= n && currentIsMainForGate);

    // Locked PLL beat: drive VSM at full peak so min-hold / decay never
    // swallows a clear grid beat (felt as lag or "stuck").
    // Threshold lowered 0.45 → 0.28 (matches _beatTrigger locked+highConf pattern).
    // At avg_conf 0.25–0.32, the 0.45 bar meant vsmPeak was always peakIntensity
    // (~0.40), which is below retriggerMinPeak (0.42) — locked beats were silently
    // dropped by the VSM if the previous swap was still in hold/early-decay.
    final lockedPllBeat = beatEdge &&
        a.beatClockState == BeatConfidence.locked &&
        a.bpmConfidence >= 0.28;
    // Freeze escape also drives the VSM at full peak. Without this, the rescue
    // beat survives every other gate (cadence/mbg/twin/countdown/warmup all
    // honour freezeEscapeActive) and then still gets swallowed by VSM hold/decay
    // when peakIntensity < retriggerMinPeak — the exact silent-drop that kept
    // the visual stuck while beats were clearly firing.
    final vsmPeak = (lockedPllBeat || freezeEscapeActive) ? 1.0 : peakIntensity;

    // ── Predictive defer (v1.1.1 follow-up) ───────────────────────────────
    // If a real PLL beat is imminent (< 150 ms ahead) and we are locked, do
    // NOT let a heuristic pulse / flywheel fallback fire RIGHT BEFORE it —
    // that "off-beat" fire would then block the real beat via min-beat-gap
    // (observed up to 13 mbg/min). PLL beat edge (wantsBeatSwap with isBeat)
    // is exempt because it IS the beat. Freeze-escape is exempt because
    // it's an emergency unfreeze. Pre-schedule (P1) already returned earlier
    // so this only catches pl / fw / fe-eligible candidates.
    final predictiveDefer = !freezeEscapeActive &&
        !beatEdge &&
        a.beatClockState == BeatConfidence.locked &&
        a.msToNextBeat > 0 &&
        a.msToNextBeat < 150;

    // ── Off-beat discipline (D) ───────────────────────────────────────────
    // A beat-swap candidate (PLL edge OR flywheel fallback) is only honoured
    // while locked if the authoritative PLL beat phase agrees it is on-beat. A
    // genuine PLL edge is at beatPhase ≈ 0, so this is a no-op for real beats;
    // it rejects only off-beat impostors (backbeat tripping isBeat, or a
    // flywheel fallback dragged onto the snare). Emergencies bypass.
    final strictBeatOk = !_strictOnBeat ||
        !wantsBeatSwap ||
        a.beatClockState != BeatConfidence.locked ||
        _onBeatPhase(a.beatPhase) ||
        a.isDropEdge ||
        freezeEscapeHard ||
        boredomForce;

    // ── Block reason logging (Item A) ─────────────────────────────────────
    // Only count a block when a candidate ACTUALLY existed and a single
    // specific gate refused it. Multi-gate rejections are credited to the
    // first failing gate (priority order: countdown → cadence → main-beat
    // → twin → phase → off-beat → defer → vsm) so analytics don't double-count.
    final hasCandidate = wantsBeatSwap || allowedPulseSwap;
    if (hasCandidate) {
      if (!countdownAllows) {
        _logBlock('nrl');
      } else if (!cadenceAllowsSwap) {
        _logBlock('cad');
      } else if (!mainBeatAllowsSwap) {
        _logBlock('mbg');
      } else if (!twinAllowsSide) {
        _logBlock('twn');
      } else if (!phaseAllowsPulse) {
        _logBlock('phs');
      } else if (!strictBeatOk) {
        _logBlock('off');
      } else if (predictiveDefer) {
        _logBlock('def');
      } else if (nowMs - _lastColorSwapMs < _dynamicMinGap) {
        // Defensive: gap is enforced inside wantsBeatSwap/wantsPulseSwap so
        // this branch should rarely fire, but if it does we want to see it.
        _logBlock('gap');
      }
    }

    if ((wantsBeatSwap || allowedPulseSwap) &&
        phaseAllowsPulse &&
        cadenceAllowsSwap &&
        mainBeatAllowsSwap &&
        twinAllowsSide &&
        countdownAllows &&
        strictBeatOk &&
        !predictiveDefer &&
        (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs &&
        _vsm.trigger(vsmPeak)) {
      _lastColorSwapMs = nowMs;
      _frozenMs = 0; // reset freeze counter after a successful swap
      _showingA = !_showingA;
      onRotation?.call(nowMs);
      _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
      _mainBeatGate.record(nowMs);
      _twinDetector.recordBeat(
        osfPeak: a.raw.nativeOsf ?? 0.0,
        nowMs: nowMs,
        isDownbeat: a.isDownbeat,
      );
      // Sample audio→visual latency for [DspLearner] — the audio frame's
      // timestamp reflects when the mic/PLL detected the beat; `nowMs` is
      // when the Dart side acted on it. Difference = end-to-end latency.
      if (wantsBeatSwap && a.isBeat) {
        BetaTelemetryService.onLatencySample(
            (nowMs - a.raw.timestamp).toDouble());
      }
      BetaTelemetryService.onColorSwap();
      _recordSpacing(nowMs);
      _beatsSinceSwap = 0;
      // Path attribution: beat edge wins over heuristic pulse; flywheel
      // rescue and freeze escape are distinguished from the normal PLL beat.
      if (freezeEscapeActive) {
        _logPath('fe');
      } else if (beatEdge) {
        _logPath('P2');
      } else if (flywheelFallback) {
        _logPath('fw');
      } else {
        _logPath('pl');
      }
      _logPhase(a);
    } else if (flywheelFallback && !a.isBeat) {
      // Track flywheel-only fires that DID NOT result in a swap (gated out)
      // as predicted-without-onset for rhythm-lock decay. Caps at 8 so the
      // counter cannot pin _isRhythmLocked permanently false on a stale value.
      if (_predictedBeatsWithoutOnset < 8) _predictedBeatsWithoutOnset++;
    }

    // Brightness pulse for events that shouldn't flip colors: fallback pulses
    // (breakdown/silence) and warmup-period heuristic triggers.
    // Fallback/warmup events intentionally do nothing visually in SwapEffect.
    // The screen stays on the current color — no brightness pulse, no flip.
  }

  /// How much louder this sub-bass hit is vs. the recent medium-term average.
  /// Returns 0.0 (no boost) – 1.0 (3 × above average).
  double _subBassRelativeBoost(AnalyzedAudio a) {
    if (_recentSubBassAvg < 0.01) return 0.0;
    return ((a.raw.bands[0] / _recentSubBassAvg) - 1.0).clamp(0.0, 2.0) / 2.0;
  }

  /// Heuristic pulse triggers for when the PLL beat edge is absent.
  ///
  /// FallbackPulse is intentionally excluded — it is handled separately as a
  /// brightness pulse so it never flips the color sequence.
  ///
  /// At high confidence (> 0.52): PLL beats handle everything via beatEdge.
  ///
  /// At medium confidence (0.28–0.52): restrict to pulses within ±60ms of
  ///   the predicted beat (beatPhase < 0.12 or > 0.88 at the current BPM).
  ///   The ±130ms window of [isOnBeatPulse] is intentionally NOT used here
  ///   because pre/post-beat instruments (snare anticipations, claps) within
  ///   that wider window cause early swaps that then block the real beat.
  ///
  /// At low confidence (< 0.28): all pulse sources, including kick detector.
  ///
  /// [pllAudibleDropout]: high BPM confidence but no PLL edge for 1.5+ beats
  /// (vocal) — allow narrow on-beat [isOnBeatPulse] so steady-state does not
  /// freeze the colour layer for several beats.
  bool _swapPulseTrigger(AnalyzedAudio a, {bool isKick = false, bool pllAudibleDropout = false}) {
    // When the flywheel is locked AND BPM is at least partially known, treat
    // as high confidence. This tightens filtering during the warmup window
    // (native bpmConfidence 0.28–0.52) without changing fully-locked behavior.
    final flywheelLocked = a.beatClockState == BeatConfidence.locked;
    final highConf = a.bpmConfidence > 0.52 ||
        (flywheelLocked && a.bpmConfidence > _warmupConfThresh);

    if (highConf && !pllAudibleDropout) {
      return false;
    }
    if (highConf && pllAudibleDropout) {
      final nearBeat = a.beatPhase < 0.10 || a.beatPhase > 0.90;
      return a.isOnBeatPulse && nearBeat;
    }
    if (a.bpmConfidence > _warmupConfThresh) {
      // Tighter than ±120 ms at 120 BPM (~±14 % of a beat) — was 0.12/0.88,
      // which let snare-backbeats through too often in medium-confidence builds.
      final nearBeat = a.beatPhase < 0.09 || a.beatPhase > 0.91;
      return a.isPulse && nearBeat;
    }
    // Low confidence: pulse sources active, but require meaningful pulse
    // confidence to avoid false triggers from hi-hat transients and crowd
    // noise. The 0.60 threshold accepts pulses that are clearly stronger
    // than the ambient floor while still allowing beat-finding behavior.
    // isKick bypasses the confidence check — a prominent sub-bass hit is
    // an unambiguous event even when the BPM grid is not yet established.
    return (a.isPulse && a.pulseConfidence >= _pulseConfThresh) || isKick;
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    // Track render frame time for FPS-aware gap damping in onAnalyzedAudio.
    // Clamp: ignore app-backgrounded stalls (>200ms) and first-frame zero.
    if (deltaTimeMs > 0 && deltaTimeMs < 200) {
      _avgFrameMs = _avgFrameMs * 0.9 + deltaTimeMs * 0.1;
    }
    _vsm.advance(deltaTimeMs);

    _fillPaint.color = _showingA ? a : b;
    c.drawRect(Offset.zero & s, _fillPaint);
  }

  @override
  void reset() {
    _showingA = true;
    _smoothSubBass = 0.0;
    _recentSubBassAvg = 0.0;
    _beatHeld = false;
    _lastColorSwapMs = 0;
    _dynamicMinGap = 350;
    _bpm = 0.0;
    _bpmConfidence = 0.0;
    _frozenMs = 0;
    _lastKickSwapMs = 0;
    _prevFlywheelPhase = 0.0;
    // Seed EMA at a neutral baseline so the relative-spike gate does not fire
    // on every early transient while the 2-second τ EMA settles from zero.
    // At 0.0, osfIsRelativeSpike fires when osf > 0.02 * 1.6 = 0.032 —
    // essentially any sound. At 0.25 it requires osf > 0.40, which matches
    // what the absolute strongOsfThresh (0.78) is designed to guard against.
    _osfLongEma = 0.25;
    _prevOsf = 0.0;
    _avgFrameMs = 16.0;
    _wasSilent = false;
    _searchingMs = 0;
    _prevBeatClockState = BeatConfidence.searching;
    _vsm.reset();
    _signalMemory.reset();
    _cadence.reset();
    _evidence.reset();
    _mainBeatGate.reset();
    _twinDetector.reset();
    _driftMonitor.reset();
    _v2Gate.reset();
    _predictedNextBeatMs = 0;
    _recentGaps.clear();
    _prevSwapMsForSpacing = 0;
    _consecutiveLockedBeats     = 0;
    _predictedBeatsWithoutOnset = 0;
    _lowConfBeatStreak          = 0;
    _beatsSinceSwap             = 0;
    _lastCountdownN             = 1;
    _lastCountdownFlipMs        = 0;
  }
}

// ──────────────────────────────────────────────────────────────
// PULSE — Soft, borderless rings that bloom out from the center on
//         the beat. Each ring is a feathered (blurred) luminous
//         band — no hard outline — that fades in, peaks mid-travel
//         and fades out. Kept deliberately sparse (few rings) so it
//         reads as a calm pulse, not a busy sonar. Two knobs shape
//         it: speed (how fast rings travel & clear) and thickness
//         (band width).
// ──────────────────────────────────────────────────────────────

class _PulseWave {
  final int startMs;
  final double intensity; // 0.3–1.0
  final int lifetimeMs;   // captured at spawn — fixed, so the ring runs its
                          // full journey at a constant speed independent of any
                          // later BPM changes. Decoupled "fire and forget".
  final double bandScale; // captured thickness multiplier (tempo + spectrum)
  final bool accent;      // bar downbeat — bigger, brighter shockwave
  _PulseWave(this.startMs, this.intensity, this.lifetimeMs, this.bandScale,
      this.accent);
}

class PulseEffectV2 extends VisualizerEffect {
  final List<_PulseWave> _waves = [];
  int _maxWaves = 3; // dynamic — scales with BPM, kept low so it stays calm
  int _lifetimeMs = 800; // ring travel time in ms (scaled by _speed)
  double _impactFlash = 0.0; // brief center bloom on beat
  double _centroid = 0.5;    // smoothed spectral centroid (bass=thick, treble=thin)
  final _bgPaint = Paint();
  final _ringPaint = Paint()..style = PaintingStyle.stroke;
  final _flashPaint = Paint();

  // ── Tunable parameters (remotely configurable via dsp_version_config) ─
  // Each knob has a distinct, visible effect on the ring shape:
  double _centroidLerp  = 0.12; // how fast band width tracks spectral brightness
  double _impactDecayK  = 14.0; // center bloom decay speed
  double _speed         = 1.0;  // expansion speed: higher = rings travel out & clear faster
  double _thickness     = 1.0;  // ring band width multiplier (soft band, no hard edge)

  final VisualStateMachine _vsm =
      VisualStateMachine(minHoldMs: 220, decayK: 5.5);

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _centroidLerp = (cfg['pe_centroid_lerp']  as num?)?.toDouble() ?? _centroidLerp;
    _impactDecayK = (cfg['pe_impact_decay_k'] as num?)?.toDouble() ?? _impactDecayK;
    _speed        = (cfg['pe_speed']     as num?)?.toDouble() ?? _speed;
    _thickness    = (cfg['pe_thickness'] as num?)?.toDouble() ?? _thickness;
    final minHold = (cfg['pe_min_hold_ms'] as num?)?.toInt();
    if (minHold != null) _vsm.setMinHoldMs(minHold);
  }

  void _spawnWave(int nowMs, double intensity, {bool accent = false}) {
    // Never cull a ring that is still travelling — that would make it vanish
    // mid-screen and look like a stutter. If we are already at the cap, just
    // skip this beat; the on-screen rings finish their journey naturally.
    if (_waves.length >= _maxWaves) return;
    // Thickness is dictated by the sound, captured once at spawn:
    //   • beat length — slow tempo (long gap between beats) → thick, heavy
    //     rings; fast tempo → thin, snappy rings.
    //   • spectral centroid — bass-heavy → thicker; treble-heavy → thinner.
    //   • intensity — louder hits → a bit fatter.
    final beatLengthFactor = (_lifetimeMs / 600.0).clamp(0.6, 1.6);
    final centroidScale = 1.0 - _centroid * 0.30;
    var bandScale = beatLengthFactor * centroidScale * (0.85 + intensity * 0.4);
    if (accent) bandScale *= 1.4;
    _waves.add(_PulseWave(nowMs, intensity, _lifetimeMs, bandScale, accent));
    _impactFlash = accent ? (intensity * 1.25).clamp(0.0, 1.0) : intensity;
  }

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    final hasTrigger = f.onset >= AppConstants.onsetForSensitivity(0.5) ||
        f.env >= AppConstants.envForSensitivity(0.5);
    if (hasTrigger && _vsm.trigger(f.env.clamp(0.3, 1.0))) {
      _spawnWave(nowMs, _vsm.intensity);
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) return;

    // Smooth centroid — bass (low) = thick rings, treble (high) = thin rings
    _centroid += (a.spectralCentroid - _centroid) * _centroidLerp;

    // Dynamic ring count and lifetime scale with BPM, capped by device quality level.
    // qualityLevel: 0=safe(max 3), 1=balanced(max 5), 2=high(max 8)
    if (a.bpm > 0 && a.bpmConfidence > 0.2) {
      // Deliberately few rings — calmer, easier to read than a dense sonar.
      final maxByQuality = settings.qualityLevel == 0 ? 1
                         : settings.qualityLevel == 1 ? 2
                         : 2;
      _maxWaves = (a.bpm / 70).round().clamp(1, maxByQuality);
      // Travel time set just under one beat so each ring finishes its journey
      // off-screen right before the next beat spawns the following one — one
      // clean ring per beat, no overlap and no skipped beats.
      final beatMs = 60000 / a.bpm;
      _lifetimeMs = (beatMs * 0.92 / _speed).round().clamp(360, 950);
    }

    final intensity = (a.normalizedEnv * 0.55 + a.normalizedRms * 0.45).clamp(0.3, 1.0);
    final peakIntensity = a.isFallbackPulse
        ? (intensity * 0.6).clamp(0.2, 0.7)
        : (a.pulseConfidence > 0 ? a.pulseConfidence : intensity).clamp(0.3, 1.0);

    // BPM-aware hold prevents multiple waves spawning from the same beat.
    _vsm.updateBpmHold(a.bpm, a.bpmConfidence);

    // Beat-priority trigger: at high confidence only confirmed beats spawn waves.
    // This prevents a kick + snare + hi-hat from spawning 3 waves per beat.
    if (_beatTrigger(a) && _vsm.trigger(peakIntensity)) {
      // The bar downbeat gets an accented shockwave — thicker and brighter —
      // so the musical structure (every 4th beat) reads visually.
      final isAccent = a.isDownbeat &&
          a.beatClockState != BeatConfidence.searching &&
          a.bpmConfidence >= 0.35;
      _spawnWave(nowMs, _vsm.intensity, accent: isAccent);
    }
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
    _vsm.advance(deltaTimeMs);
    _impactFlash *= _expDecay(_impactDecayK, dt);

    // Background — solid colour A.
    _bgPaint.color = a;
    c.drawRect(Offset.zero & s, _bgPaint);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final center = Offset(s.width * 0.5, s.height * 0.5);

    // Base soft-band size in px; each wave scales this by its own captured
    // bandScale (tempo + spectrum + accent), and the thickness knob.
    final bandUnit = s.shortestSide * 0.06 * _thickness;

    // Center bloom on beat — soft radial glow with no hard edge.
    if (_impactFlash > 0.01) {
      final fr = s.shortestSide * (0.06 + 0.06 * _impactFlash);
      _flashPaint.shader = ui.Gradient.radial(center, fr, [
        b.withValues(alpha: (_impactFlash * 0.85).clamp(0.0, 1.0)),
        b.withValues(alpha: 0.0),
      ]);
      c.drawCircle(center, fr, _flashPaint);
    }

    // Constant travel distance: every ring expands just past the far corner so
    // it always flows fully off-screen. Kept independent of intensity so the
    // motion is steady and predictable rather than stopping at varying radii.
    final exitR = sqrt(s.width * s.width + s.height * s.height) / 2.0 * 1.12;

    _waves.removeWhere((wave) {
      final progress = ((nowMs - wave.startMs) / wave.lifetimeMs).clamp(0.0, 1.0);
      if (progress >= 1.0) return true;

      // Linear, constant-velocity expansion from the center straight out past
      // the edge — no deceleration, so the ring never appears to stall.
      final r = progress * exitR;

      // Fade in over the first 12%, stay full through the middle, fade out only
      // in the last 18% as the ring leaves the screen. The band is clearly
      // visible for almost its entire travel — no mid-screen disappearance.
      final fadeIn = (progress / 0.12).clamp(0.0, 1.0);
      final fadeOut = ((1.0 - progress) / 0.18).clamp(0.0, 1.0);
      final peakA = wave.accent ? 0.95 : (0.55 + wave.intensity * 0.4);
      final alpha = (fadeIn * fadeOut * peakA).clamp(0.0, 1.0);
      if (alpha < 0.01) return false;

      // Half-width grows slightly as the wave expands (the shockwave broadens
      // as it travels out) — a more dynamic look than a fixed band.
      final half = (bandUnit * wave.bandScale * (0.8 + progress * 0.5))
          .clamp(bandUnit * 0.4, s.shortestSide * 0.24);

      // Asymmetric shockwave: a short, crisp leading edge and a long luminous
      // trailing tail toward the center — like an expanding wavefront with a
      // comet glow behind it, not a symmetric ring. Both ends still ramp to
      // alpha 0, so it stays truly borderless (no outline, no colour fringe).
      final outerLead = half * 0.7;  // short leading edge
      final innerTail = half * 2.0;  // long trailing glow toward center
      final outer = r + outerLead;
      final tailStop = ((r - innerTail) / outer).clamp(0.0, 1.0);
      final peakStop = (r / outer).clamp(0.0, 1.0);
      // Trailing tail keeps a little colour partway down for depth.
      final tailA = (alpha * 0.35).clamp(0.0, 1.0);
      _ringPaint
        ..style = PaintingStyle.fill
        ..maskFilter = null
        ..shader = ui.Gradient.radial(center, outer, [
          b.withValues(alpha: 0.0),
          b.withValues(alpha: tailA),
          b.withValues(alpha: alpha),
          b.withValues(alpha: 0.0),
        ], [
          tailStop,
          (tailStop + peakStop) / 2.0,
          peakStop,
          1.0,
        ]);
      c.drawCircle(center, outer, _ringPaint);

      return false;
    });
  }

  @override
  void reset() {
    _waves.clear();
    _maxWaves = 3;
    _lifetimeMs = 800;
    _impactFlash = 0.0;
    _centroid = 0.5;
    _vsm.reset();
  }
}

// ──────────────────────────────────────────────────────────────
// FLOW — Sensor-driven crowd energy visualizer.
//        Uses accelerometer (crowd energy + raised hands),
//        gyroscope (color hue shift, filtered), and
//        magnetometer (spatial zone: left / center / right).
//        Audio is intentionally ignored — this effect works
//        even when the microphone is off or unavailable.
// ──────────────────────────────────────────────────────────────

class BarsEffect extends VisualizerEffect {
  // ── Phase / animation ──────────────────────────────────────
  double _phase = 0.0;

  // ── Accelerometer ──────────────────────────────────────────
  // Smoothed crowd energy: 0.0 (still) → 1.0 (intense movement)
  double _crowdEnergy = 0.0;
  // Raw magnitude for raised-hands detection (baseline tracks calm state)
  double _accelMagSmooth = 9.8;  // slow baseline (person walking ~9.8–11)
  // Raised-hands flash: decays after detection
  double _raisedHandsPulse = 0.0;
  // Tilt for blob drift
  double _tiltX = 0.0;
  double _tiltZ = 0.0;

  // ── Gyroscope ─────────────────────────────────────────────
  // Accumulated hue shift from rotation (filtered: ignore < threshold)
  double _hueShift = 0.0;        // 0.0 → 1.0 (wraps)
  static const double _gyroThreshold = 0.3; // rad/s — ignores micro-tremor

  // ── Magnetometer ──────────────────────────────────────────
  // Spatial zone: -1.0 = left, 0.0 = center, +1.0 = right
  // Relative — calibrated to first reading so orientation doesn't matter
  double _spatialZone = 0.0;
  double? _magXBaseline;         // set on first reading

  // ── Color ─────────────────────────────────────────────────
  double _colorPhase = 0.0;

  // ── Sensor subscriptions ───────────────────────────────────
  StreamSubscription<AccelerometerEvent>?  _accelSub;
  StreamSubscription<GyroscopeEvent>?      _gyroSub;
  StreamSubscription<MagnetometerEvent>?   _magSub;

  final _bgPaint        = Paint();
  final _blobPaint      = Paint();
  final _flashPaint     = Paint();

  BarsEffect() {
    _initSensors();
  }

  void _initSensors() {
    // Accelerometer — crowd energy + raised hands + tilt
    try {
      _accelSub = accelerometerEventStream().listen((e) {
        // Magnitude of total acceleration vector
        final mag = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);

        // Very slow baseline — adapts only to calm state, not to movement
        // α=0.01: ~100 samples to adapt, so shaking doesn't sink in
        _accelMagSmooth += (mag - _accelMagSmooth) * 0.01;

        // Deviation: clamp to 4.0 so light shaking (2-3 m/s² above baseline)
        // gives 50-75% energy; hard shaking hits 100%
        final deviation = (mag - _accelMagSmooth).clamp(0.0, 4.0);
        final energyTarget = (deviation / 4.0).clamp(0.0, 1.0);

        // Fast rise (α=0.35), slow decay (α=0.06) — snappy, lingers
        if (energyTarget > _crowdEnergy) {
          _crowdEnergy += (energyTarget - _crowdEnergy) * 0.35;
        } else {
          _crowdEnergy += (energyTarget - _crowdEnergy) * 0.06;
        }

        // Raised hands: total magnitude spike > 16 m/s² (hard upward throw)
        if (mag > 16.0 && _raisedHandsPulse < 0.4) {
          _raisedHandsPulse = 1.0;
        }

        // Tilt: moderate smoothing for blob drift
        _tiltX += (e.x - _tiltX) * 0.08;
        _tiltZ += (e.z - _tiltZ) * 0.06;
      });
    } catch (_) {}

    // Gyroscope — hue shift when phone rotates (all axes, filtered)
    try {
      _gyroSub = gyroscopeEventStream().listen((e) {
        final totalRot = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
        if (totalRot > _gyroThreshold) {
          // Dominant axis determines sign (left vs right feel different)
          final sign = e.z.abs() > e.x.abs() ? e.z.sign : e.x.sign;
          _hueShift = (_hueShift + sign * totalRot * 0.003) % 1.0;
          if (_hueShift < 0) _hueShift += 1.0;
        }
      });
    } catch (_) {}

    // Magnetometer — spatial zone relative to first reading
    // ±20 µT ≈ ~90° turn — enough for clear zone change
    try {
      _magSub = magnetometerEventStream().listen((e) {
        _magXBaseline ??= e.x;
        final delta = (e.x - _magXBaseline!).clamp(-20.0, 20.0);
        final zoneTarget = delta / 20.0;
        _spatialZone += (zoneTarget - _spatialZone) * 0.06;
      });
    } catch (_) {}
  }

  // Audio callbacks — Flow ignores audio intentionally
  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {}

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {}

  @override
  void paint(Canvas c, Size s, Color colorA, Color colorB,
      VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);

    // Phase: barely moves when still (0.10 rad/s), sweeps fast when active (0.80)
    _phase += dt * (0.10 + _crowdEnergy * 0.70);

    // Raised-hands pulse decays (~400ms half-life)
    _raisedHandsPulse *= _expDecay(2.5, dt);

    // Color phase: still ~25s/cycle, active ~4s/cycle
    _colorPhase = (_colorPhase + dt * (0.04 + _crowdEnergy * 0.22)) % 1.0;

    // Hue shift (gyroscope) blended in
    final blendBase = (_colorPhase + _hueShift) % 1.0;
    final colorBlend = (sin(blendBase * 2 * pi) + 1) / 2;

    final cx = s.width / 2;
    final cy = s.height / 2;

    // Spatial offset: blobs shift up to 25% screen width left/right
    final spatialOffsetX = _spatialZone * s.width * 0.25;

    final colA = Color.lerp(colorA, colorB, colorBlend)!;
    final colB = Color.lerp(colorB, colorA, colorBlend)!;

    // Background: very dark when still, visibly tinted when active
    final tint = Color.lerp(colA, colB, 0.5)!;
    _bgPaint.color =
        Color.lerp(Colors.black, tint, 0.05 + _crowdEnergy * 0.14)!;
    c.drawRect(Offset.zero & s, _bgPaint);

    // Blob radius: dramatic range — 0.38 (still) to 0.82 (full energy)
    final baseR = s.longestSide * (0.38 + _crowdEnergy * 0.44);

    // Alpha: also scales strongly with energy so still = dim, active = vivid
    final baseAlpha = 0.45 + _crowdEnergy * 0.45;

    // Tilt drift: stronger response so phone lean is clearly visible
    final driftX = (_tiltX / 9.8) * s.width  * 0.22 + spatialOffsetX;
    final driftY = (_tiltZ / 9.8) * s.height * 0.16;

    // ── Blob A — primary color ────────────────────────────────
    final aPos = Offset(
      cx + sin(_phase * 0.73) * s.width  * 0.36 + driftX,
      cy + cos(_phase * 0.51) * s.height * 0.40 + driftY,
    );
    _blob(c, s, aPos, baseR, colA, baseAlpha);

    // ── Blob B — secondary color ──────────────────────────────
    final bPos = Offset(
      cx + sin(_phase * 0.67 + 2.09) * s.width  * 0.38 + driftX,
      cy + cos(_phase * 0.89 + 1.15) * s.height * 0.36 + driftY,
    );
    _blob(c, s, bPos, baseR * 0.88, colB, baseAlpha * 0.92);

    // ── Blob C — mixed, smaller ───────────────────────────────
    final mPos = Offset(
      cx + sin(_phase * 1.13 + 4.19) * s.width  * 0.26 + driftX,
      cy + cos(_phase * 0.61 + 2.80) * s.height * 0.30 + driftY,
    );
    _blob(c, s, mPos, baseR * 0.52,
        Color.lerp(colA, colB, 0.5)!, baseAlpha * 0.78);

    // ── Raised-hands flash — white radial burst from top ──────
    if (_raisedHandsPulse > 0.02) {
      _flashPaint.shader = ui.Gradient.radial(
        Offset(cx + spatialOffsetX, s.height * 0.15),
        s.longestSide * (0.25 + _raisedHandsPulse * 0.35),
        [
          Colors.white.withValues(alpha: (_raisedHandsPulse * 0.55).clamp(0.0, 1.0)),
          Colors.white.withValues(alpha: 0.0),
        ],
      );
      c.drawRect(Offset.zero & s, _flashPaint);
    }
  }

  void _blob(Canvas c, Size s, Offset pos, double radius, Color color, double alpha) {
    _blobPaint.shader = ui.Gradient.radial(
      pos, radius,
      [color.withValues(alpha: alpha.clamp(0.0, 1.0)), color.withValues(alpha: 0.0)],
    );
    c.drawRect(Offset.zero & s, _blobPaint);
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _gyroSub?.cancel();
    _magSub?.cancel();
    _accelSub = null;
    _gyroSub  = null;
    _magSub   = null;
  }

  @override
  void reset() {
    _phase             = 0.0;
    _crowdEnergy       = 0.0;
    _accelMagSmooth    = 9.8;
    _raisedHandsPulse  = 0.0;
    _tiltX             = 0.0;
    _tiltZ             = 0.0;
    _hueShift          = 0.0;
    _spatialZone       = 0.0;
    _magXBaseline      = null;
    _colorPhase        = 0.0;
  }
}

// ──────────────────────────────────────────────────────────────
// FLASH — Minimal bar-synced flash (like Basic, but rarer)
//         Fires ONE decisive flash on the bar downbeat (the "big"
//         beat) — at most once per 4-beat bar — so the screen
//         changes on tempo without stroboscopic per-beat flicker.
//         Drops always punch through. While BeatClock is still
//         searching (no bar position) it falls back to a fixed
//         every-Nth-beat grid. Torch mirrors the screen flash.
// ──────────────────────────────────────────────────────────────

class FlashEffect extends VisualizerEffect {
  bool active = false;    // torch state (on/off) — phase-driven
  bool _screenOn = false; // screen state: purely binary, no fade
  double _energy = 0.0;  // smoothed section energy — drives flash brightness
  int _beatCount = 0;
  double _energyScale = 1.0;

  static final _blackPaint = Paint()..color = const Color(0xFF000000);
  final _flashPaint = Paint();

  // ── Tunable parameters (remotely configurable via dsp_version_config) ─
  // Min BeatClock confidence before we trust the bar position for downbeat
  // gating. Below this we don't know where the downbeat is, so we use the
  // fixed every-Nth-beat fallback instead.
  double _beatConfMin  = 0.35;
  // Fallback cadence when bar info is unavailable (BeatClock searching):
  // fire once every N beats. 4 = one flash per 4-beat bar — same feel as the
  // downbeat path so the rate stays consistent across lock/unlock.
  int _flashEveryNBeats = 4;

  // minHoldMs = photosensitivity floor (≤3 Hz, WCAG 2.3.1).
  // Was 180 ms — that allowed up to 5 flashes/second, too aggressive.
  final VisualStateMachine _vsm = VisualStateMachine(
    minHoldMs: VisualStateMachine.kPhotosensitivityFloorMs,
    decayK: 5.5,
  );

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _beatConfMin = (cfg['fe_beat_conf_min']  as num?)?.toDouble() ?? _beatConfMin;
    final everyN = (cfg['fe_flash_every_n'] as num?)?.toInt();
    if (everyN != null) _flashEveryNBeats = everyN.clamp(1, 8);
  }

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    final onsetT = AppConstants.onsetForSensitivity(0.5);
    final envT = AppConstants.envForSensitivity(0.5);
    if ((f.onset >= onsetT || f.env >= envT) && _vsm.trigger(0.7)) {
      _screenOn = true;
      active = true;
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) {
      _energy += (0.0 - _energy) * 0.06;
      return;
    }

    _energy += (a.normalizedEnv * 0.6 + a.normalizedRms * 0.4 - _energy) * 0.15;

    _energyScale = switch (a.energyProfile) {
      EnergyProfile.calm     => 0.75,
      EnergyProfile.moderate => 1.00,
      EnergyProfile.intense  => 1.25,
    };

    final flashIntensity = a.isFallbackPulse
        ? (0.28 * _energyScale).clamp(0.15, 0.50)
        : ((0.25 + a.energyLevel * 0.45) * _energyScale).clamp(0.18, 0.70);

    _vsm.updateBpmHold(a.bpm, a.bpmConfidence);

    // Minimal cadence: flash only on the "big" beat — the bar downbeat — so
    // the screen changes at most once per 4-beat bar. One decisive pulse on
    // tempo reads far easier than a per-beat strobe. Drops always punch
    // through. While BeatClock is still searching we have no bar position, so
    // we fall back to a fixed every-Nth-beat grid at the same rate.
    if (_beatTrigger(a)) {
      _beatCount++;
      final hasBarInfo = a.beatClockState != BeatConfidence.searching &&
          a.bpmConfidence >= _beatConfMin;
      final isBigBeat = a.isDropEdge ||
          (hasBarInfo ? a.isDownbeat : (_beatCount % _flashEveryNBeats == 0));
      if (isBigBeat && _vsm.trigger(flashIntensity)) {
        _screenOn = true; // stays on until VSM hold ends in paint()
      }
    }

    // Torch mirrors the screen flash — on for the big-beat pulse, off otherwise.
    active = _screenOn;
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings,
      double deltaTimeMs) {
    _vsm.advance(deltaTimeMs);

    // Screen turns OFF the instant VSM hold ends — no decay, no fade.
    // This is what makes it binary: screen was on during hold, off from now on.
    if (_screenOn && !_vsm.isHolding) {
      _screenOn = false;
    }
    active = _screenOn; // keep torch in sync the frame the flash ends

    // Solid black base.
    c.drawRect(Offset.zero & s, _blackPaint);

    // Screen: fixed brightness while on, completely dark otherwise.
    // Brightness scales slightly with section energy so loud sections feel punchier.
    if (_screenOn) {
      final alpha = (0.50 + _energy * 0.15).clamp(0.40, 0.65);
      _flashPaint.color = Colors.white.withValues(alpha: alpha);
      c.drawRect(Offset.zero & s, _flashPaint);
    }
  }

  @override
  void reset() {
    active = false;
    _screenOn = false;
    _energy = 0.0;
    _beatCount = 0;
    _energyScale = 1.0;
    _vsm.reset();
  }
}

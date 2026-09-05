import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../../common/models.dart';
import '../../common/constants.dart';
import '../../common/color_safety.dart';
import '../../audio/audio_features.dart';
import '../../audio/audio_analyzer.dart';
import '../../audio/adaptive_fire_lead.dart';
import '../../audio/signal_memory.dart';
import '../../audio/unified_beat_chain.dart';
import '../../audio/color_metronome.dart';
import '../../audio/textural_novelty.dart';
import '../../audio/regime_hysteresis.dart';
import '../../audio/beat_anticipator.dart';
import '../../audio/swap_color_gate.dart';
import '../../audio/onset_density_cadence.dart';
import '../../audio/onset_peak_goff.dart';
import '../../audio/noise_floor_gate.dart';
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

// ── Clarity-gated low-SNR beat trigger tunables ───────────────────────────
// Module-level (not instance fields) on purpose: [beatTrigger] is a top-level
// function shared by every effect (PulseEffectV2, FlashEffect, …), so its tuning
// is global to the function rather than per-instance. Per-effect fields would
// duplicate the same values and remote-config wiring across all callers. Remote
// config keys are noted below; a single setter applies them (see remote config wiring).
double clarHighClarity = 0.5;   // remote: clar_high_clarity
double clarGridTrustMin = 0.5;  // remote: clar_grid_trust_min
bool clarEnabled = true;        // remote: clar_enabled
// Proportional degradation relief on both low-tier floors above (2026-07-30).
// remote: clar_dgi_relief. 0.0 = no-op, which is the dark-launch default.
double clarDgiRelief = 0.0;

/// Apply the [beatTrigger] tunables. These are module-level globals shared by
/// every effect, so the wiring must NOT live on one effect: it used to sit in
/// `SwapEffect.applyRemoteConfig`, which meant a session started directly in
/// Pulse or Flash never applied `clar_*` at all and silently ran Dart defaults
/// (visualizer_screen only configures the effect it actually builds). Called
/// once from the config fetch, independent of the selected style.
void applyBeatTriggerRemoteConfig(Map<String, dynamic> cfg) {
  final en = (cfg['clar_enabled'] as num?)?.toDouble();
  if (en != null) clarEnabled = en >= 0.5;
  clarHighClarity =
      ((cfg['clar_high_clarity'] as num?)?.toDouble() ?? clarHighClarity)
          .clamp(0.0, 1.0);
  clarGridTrustMin =
      ((cfg['clar_grid_trust_min'] as num?)?.toDouble() ?? clarGridTrustMin)
          .clamp(0.0, 1.0);
  clarDgiRelief =
      ((cfg['clar_dgi_relief'] as num?)?.toDouble() ?? clarDgiRelief)
          .clamp(0.0, 0.6);
}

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
bool beatTrigger(AnalyzedAudio a, {bool beatEdge = false, bool isKick = false}) {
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
  }
  // Low tier (<0.28): clarity-gated. "Raje nič kot off-beat."
  if (!clarEnabled) {
    return a.isPulse || edge || a.isFallbackPulse || isKick; // legacy behaviour
  }
  // Degradation relief (clar_dgi_relief). At distance the same music yields
  // lower clarity AND lower gridTrust, so these two fixed floors quietly retire
  // Pulse and Flash exactly when they are hardest to hit — while Basic keeps
  // firing, because UnifiedBeatChain already relieves its own fire-clarity floor
  // by dgi_fire_relief. Same proportional rule here so all effects degrade
  // together instead of only one surviving. a.degradationIndex is hard 0.0
  // unless dgi_enabled, and the relief defaults to 0.0, so this is a no-op
  // until the field turns it on.
  final relief = 1.0 - clarDgiRelief * a.degradationIndex;
  if (a.clarity >= clarHighClarity * relief) {
    return a.isPulse || edge || a.isFallbackPulse || isKick; // onset-driven
  }
  if (a.gridTrust >= clarGridTrustMin * relief) {
    return edge; // grid-driven: predicted beat edge only
  }
  return false; // HOLD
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

/// True when a swap at [nowMs] is at least [minGapMs] after the previous swap
/// at [lastSwapMs]. A negative [lastSwapMs] (no prior swap) always allows.
/// Pure — the perceptual rate limiter that replaces stride beat-dropping.
bool minGapAllowsSwap({
  required double nowMs,
  required double lastSwapMs,
  required double minGapMs,
}) {
  if (lastSwapMs < 0) return true;
  return (nowMs - lastSwapMs) >= minGapMs;
}

/// True when [phase] (0–1 beat cycle) lies within [prox] of a beat edge
/// (0 or 1). Pure — shared by SwapEffect's subdivision reject and the
/// unified-path mid-beat phase guard.
bool onBeatPhaseWithin(double phase, double prox) =>
    phase <= prox || phase >= 1.0 - prox;

/// Pure decision for the unified-path mid-beat phase guard: true when a
/// chain FIRE's colour swap must be DEFERRED (demoted to a brightness pulse)
/// because the authoritative grid phase sits mid-beat. Only a LOCKED clock is
/// judged — searching/drifting phase is not trustworthy enough to withhold
/// colour on. An explicit PLL beat edge ([isBeat]) always passes.
bool phaseGuardDefers({
  required bool enabled,
  required bool locked,
  required bool isBeat,
  required double phase,
  required double prox,
}) =>
    enabled && locked && !isBeat && !onBeatPhaseWithin(phase, prox);

/// Pure decision for committing a parked phase-guard swap: true when the
/// current frame is a grid edge ([isBeat] or phase within [prox] of an edge)
/// OR the pending swap has waited longer than [expiryBeats] beat intervals
/// (never-freeze: the colour must not be withheld indefinitely when the
/// chain's schedule and the grid disagree persistently).
bool phaseGuardCommitDue({
  required bool isBeat,
  required double phase,
  required double prox,
  required double nowMs,
  required double pendingSinceMs,
  required double beatMs,
  required double expiryBeats,
}) {
  if (isBeat || onBeatPhaseWithin(phase, prox)) return true;
  return beatMs > 0 && (nowMs - pendingSinceMs) >= beatMs * expiryBeats;
}

/// True when the free-run coast schedule [nextMs] is due as of [nowMs],
/// allowing an emit up to [toleranceMs] early so a 30 Hz frame boundary
/// cannot skip the predicted-beat window. Pure — the never-freeze scheduler.
bool freeRunDue({
  required double nowMs,
  required double nextMs,
  required double toleranceMs,
}) =>
    nowMs >= (nextMs - toleranceMs);

/// Advance a free-run schedule [nextMs] by whole [stepMs] increments until it
/// is in the future of [nowMs]. If it has fallen more than [maxCoastSteps]
/// steps behind (e.g. the app was backgrounded) it resyncs to one step ahead
/// rather than looping to catch up. A non-positive [stepMs] yields a 1 ms
/// nudge. Pure.
double freeRunAdvance({
  required double nowMs,
  required double nextMs,
  required double stepMs,
  required double maxCoastSteps,
}) {
  if (stepMs <= 0) return nowMs + 1.0;
  if (nowMs - nextMs > stepMs * maxCoastSteps) return nowMs + stepMs;
  var next = nextMs;
  while (next <= nowMs) {
    next += stepMs;
  }
  return next;
}

class SwapEffect extends VisualizerEffect {
  bool _showingA = true;

  /// Which solid colour is currently shown (A or B). Exposed so the render
  /// loop can detect a swap and wake from its idle repaint rate — between
  /// swaps this effect draws a constant fill, so nothing else changes.
  bool get isShowingA => _showingA;

  /// Group client follower mode. When true the local swap decision gauntlet
  /// (cadence, main-beat gate, gap floors, VSM …) is bypassed entirely and the
  /// shown colour is driven only by the host's authoritative swap state via
  /// [applyHostSwap]. This keeps every joined device on the SAME colour at the
  /// SAME time — the local state machines diverge otherwise because they key
  /// off local wall-clock timing and locally-accumulated history.
  bool followerMode = false;

  /// Mirror the host's current A/B colour. Called on each sync tick in
  /// follower mode. The render loop detects the [isShowingA] change and
  /// repaints on the next frame, so no explicit invalidate is needed.
  void applyHostSwap(bool showingA) {
    _showingA = showingA;
  }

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
  void Function(double phase, bool isDownbeat, String snrBucket)? onSwapPhase;

  /// Optional hook fired when a swap candidate is rejected by off-beat
  /// discipline (a skipped predicted grid beat). Wired to
  /// SessionEventLogger.logSwapHold. No effect when null.
  void Function(String snrBucket)? onSwapHold;

  /// Optional hook fired at the same instant as [onSwapPhase], carrying the raw
  /// signals the SwapQualityMonitor needs to convert phase → signed ms and to
  /// measure beat-coverage: live bpm, bpm confidence, and beat-clock lock state.
  /// Additive and independent of [onSwapPhase]. No effect when null.
  void Function(double phase, double bpm, double conf, bool locked)?
      onSwapQuality;

  void _logPath(String p)   { final cb = onSwapPath;    if (cb != null) cb(p); }
  void _logBlock(String r)  { final cb = onSwapBlocked; if (cb != null) cb(r); }
  void _logPhase(AnalyzedAudio a) {
    final cb = onSwapPhase;
    if (cb != null) cb(a.beatPhase, a.isDownbeat, _snrBucket(a));
    final qc = onSwapQuality;
    if (qc != null) {
      qc(a.beatPhase, a.bpm, a.bpmConfidence,
          a.beatClockState == BeatConfidence.locked);
    }
  }
  void _logHold(AnalyzedAudio a) {
    final cb = onSwapHold;
    if (cb != null) cb(_snrBucket(a));
  }

  // SP1 SNR-bucket thresholds (remote-tunable in Task 7) over the clarity
  // signal: ≥_clarLoudSnr → 'loud', ≤_clarQuietSnr → 'quiet', else 'mid'.
  // ignore: prefer_final_fields — intentionally mutable; Task 7 wires remote config.
  double _clarQuietSnr = 0.35;
  // ignore: prefer_final_fields — intentionally mutable; Task 7 wires remote config.
  double _clarLoudSnr  = 0.65;
  String _snrBucket(AnalyzedAudio a) =>
      a.clarity >= _clarLoudSnr ? 'loud' : (a.clarity <= _clarQuietSnr ? 'quiet' : 'mid');

  /// Tracked for dynamic min gap and trigger-mode selection.
  double _bpm = 0.0;
  double _bpmConfidence = 0.0;

  // ── Unified beat chain (emission redesign 2026-06-29) ─────────────────────
  // Single FIRE/COAST/RESET causal gate that replaces the ~8 overlapping swap
  // paths once validated. Dark-launch: OFF by default (unlike other flags) so
  // it CANNOT change ship behaviour until the on-device A/B test passes. When
  // enabled it becomes the SOLE swap authority and the legacy gauntlet below is
  // bypassed. See docs/specs/2026-06-29-unified-beat-chain-spec.md.
  // A/B TEST 2026-06-29: temporarily ON for on-device testing. BEFORE STORE
  // SHIP either revert to false OR set se_unified_chain_enabled=0.0 in the
  // remote dsp config so the legacy gauntlet stays the ship baseline until the
  // A/B comparison passes.
  bool _unifiedChainEnabled = true;
  final UnifiedBeatChain _unifiedChain = UnifiedBeatChain();

  /// Telemetry: chain's sustained-weak suspension state (beat-less passage).
  bool get weakDrought => _unifiedChain.weakDrought;

  // ── Textural novelty (beat-less effect timing, 2026-06-29) ────────────────
  // Streaming Foote-style novelty that derives *segment length* from timbral
  // change when the beat path is NOT authoritative (BeatClock searching, audio
  // present). Replaces the arbitrary freeze-escape timer in exactly that
  // beat-less window. Dark-launch: OFF by default — must not change ship
  // behaviour until the on-device A/B passes. Rebuilt from remote tx_* config.
  // See docs/specs/plans/2026-06-29-textural-novelty-cadence-plan.md.
  // A/B TEST 2026-06-30: temporarily ON for on-device testing (B3). BEFORE
  // STORE SHIP either revert to false OR publish se_textural_novelty_enabled=0.0
  // in the remote dsp config for this app_version so the legacy/unified baseline
  // stays the ship behaviour until the tx-vs-txm A/B confirms the change.
  bool _texturalNoveltyEnabled = true;
  TexturalNovelty _texturalNovelty = TexturalNovelty();
  double _txMinHoldMs = 6000;
  double _txMaxHoldMs = 24000;
  int _txRing = 64;
  double _txPeakK = 2.0;
  double _txTakeoverHoldMs = 2000;

  // ── Global never-freeze watchdog (2026-07-02) ─────────────────────────────
  // Hard product mandate: the visual must never stand still, from session
  // start to session end. Every regime hole left by the authorities above —
  // textural min-hold at takeover, unified-chain RESET while drifting with
  // low bpm confidence, regime flapping, and true silence (which every other
  // path deliberately holds through) — is capped here: if no colour swap has
  // happened for [_watchdogMaxHoldMs], ONE gentle swap fires and the clock
  // rearms. It also fires on the very first analyzed frame so the visual is
  // alive at power-on even before any music plays. Runs BEFORE the rms floor
  // in onAnalyzedAudio so silence cannot starve it. Path tag 'wd'.
  bool _watchdogEnabled = true;
  double _watchdogMaxHoldMs = 7000;
  // Route the "drifting but bpmConf below the chain's RESET floor" regime to
  // the textural path (the chain would hold with no schedule = nobody fires).
  bool _beatlessLowConfEnabled = true;
  // Beat intervals of zero onset activity after which loudness alone stops
  // counting as a live beat (held-note guard). 0 = off. se_sustained_grace.
  double _sustainedGraceBeats = 0;
  // Beat-relative tolerance for the chain's drought-refresh onset test.
  // 0 = legacy (reuse the emission window). se_onset_refresh_frac.
  double _onsetRefreshFrac = 0;
  // Let a deliberate chain hold suppress the watchdog rescue. se_wd_respect_hold.
  bool _wdRespectHold = false;
  // Feed the chain a REAL spectral onset (gated-onset rising edge) instead of
  // `a.isBeat`. se_live_onset_real. `a.isBeat` is a native-PLL / flywheel tick
  // gated on tempo confidence or clarity — both stay high through a held note,
  // so the tick keeps arriving on the grid, keeps refreshing the guard's onset
  // clock, and the held-note guard above can never arm. Same class of leak as
  // gridTrust (2026-07-07) and clarity (2026-07-29), one layer further out.
  bool _liveOnsetReal = false;
  // Count only onsets near the grid beat as beat evidence. se_ongrid_evidence.
  // Off-grid notes carry no information about the beat, yet on the legacy path
  // each one refreshes the evidence clock, so the drought never engages and the
  // colour keeps moving through beat-less passages.
  bool _onGridEvidence = false;
  // Time hysteresis on that chain↔textural boundary (dark-launched,
  // rgm_hyst_enabled) — conf hovering at kChainResetBpmConf must not flap
  // the regime every few frames. See lib/audio/regime_hysteresis.dart.
  final RegimeHysteresis _regimeHysteresis = RegimeHysteresis();
  // Degradation relief on the chain's fire-clarity floor (dgi_fire_relief).
  // a.degradationIndex is hard 0.0 unless dgi_enabled — then this is a no-op.
  double _dgiFireRelief = 0.30;

  // ── Anticipation + pulse/colour hierarchy (basic-effect redesign 2026-07-02) ─
  // Phase 1: fire the chain's FIRE this many ms BEFORE the predicted beat.
  // Compensates the ~70–100 ms mic→pixel pipeline and biases toward audio-lead,
  // which AV-synchrony perception tolerates ~3× better than vision-lag (window
  // ≈ −50 ms..+150 ms; humans anticipate with −20..−80 ms mean asynchrony).
  double _fireLeadMs = 40;
  // Closed-loop anticipation (2026-07-06): the measured goff drifts per
  // session/device (−37..−90 ms observed) while the lead above is fixed, so
  // the perceived alignment varies. When enabled, the chain lead is derived
  // from the smoothed goff so every device converges on the same validated
  // fire-before-onset distance (~85 ms). Falls back to [_fireLeadMs] until
  // enough goff samples have arrived. se_lead_auto_enabled=0 restores the
  // fixed lead.
  // 2026-07-06 A/B: was flipped OFF as a phase-smear suspect, but the smear
  // proved to be the BPM source-selector flap (fixed by the arbiter
  // hysteresis, sessions 2d352089/20b2f7e2: jumps 96/min -> <1/min). With the
  // tempo stable the closed loop is safe again and is needed: without it the
  // goff drifts uncorrected through the session (-39 -> -92 ms observed).
  // se_lead_auto_enabled=0 turns it back off remotely.
  bool _leadAutoEnabled = true;
  final AdaptiveFireLead _adaptiveLead = AdaptiveFireLead();
  // Loopback self-calibration (2026-07-07): measured UNREPORTED input latency
  // for this device (loopback median − HAL estimate). The goff closed loop is
  // blind to this error — late timestamps shift grid and onsets together — so
  // it must enter as a constant lead term on top of the adaptive lead.
  // 0 until the user runs the calibration; se_lat_cal_enabled=0 kills it.
  double _calLatencyLeadRawMs = 0;
  bool _latCalEnabled = true;
  // Ceiling on the measured correction (se_lat_cal_max_ms). 150 ms covers a
  // normal phone; a HAL that reports no input latency at all can measure far
  // more, and capping that silently leaves the show late by the remainder.
  double _latCalMaxMs = 150.0;

  set calibrationLatencyLeadMs(double v) {
    _calLatencyLeadRawMs = v.isFinite ? v : 0.0;
  }

  // Clamped where it is used, not where it is set, so the ceiling and the
  // measurement may arrive in either order.
  double get _calLatencyLeadMs =>
      _calLatencyLeadRawMs.clamp(-30.0, _latCalMaxMs);

  // ── Group-mode shared fire lead (gs_shared_lead_enabled, dark-launched) ───
  // In a group every phone runs its own closed loop and converges on its own
  // lead, so members fire at visibly different instants despite sharing one
  // SP2 beat grid. The host publishes its effective lead in GridDescriptor;
  // clients adopt it within ±[_sharedLeadMaxDevMs] of their own and freeze
  // their local adaptation (samples are dropped, so the EMA cannot drift
  // while the host is the authority). Null = solo / old host / flag off →
  // bit-exact legacy behaviour.
  bool _sharedLeadEnabled = false;
  double _sharedLeadMaxDevMs = 30.0;
  double? _hostFireLeadMs;

  /// Install (or clear) the host's fire lead for this frame. Called by the
  /// client group path each time a grid descriptor arrives; passing null
  /// restores fully local adaptation.
  set hostFireLeadMs(double? v) {
    _hostFireLeadMs = (v != null && v.isFinite) ? v : null;
  }

  /// True while the host lead is actually driving this effect — the local
  /// AdaptiveFireLead is frozen in this state.
  bool get sharedLeadActive => _sharedLeadEnabled && _hostFireLeadMs != null;

  /// Smoothed decision->commit delay (ms) measured by the commit-lag leg, 0
  /// before the first sample. Telemetry only: without it the field cannot tell
  /// an afl_lag arm that never engaged from one whose correction hit its
  /// ceiling — both look identical in swap_quality.
  double get commitLagMs => _adaptiveLead.emaLagMs ?? 0.0;

  /// The lead this effect feeds the chain right now (ms). The host publishes
  /// this value to the group; it always reports the LOCAL loop's lead so a
  /// host can never echo a client's adopted value back into the group.
  double get effectiveFireLeadMs =>
      (_leadAutoEnabled ? _adaptiveLead.effectiveLead(_fireLeadMs) : _fireLeadMs) +
      (_latCalEnabled ? _calLatencyLeadMs : 0.0);
  // Beats of continuous weak evidence (tier below FIRE) after which the chain
  // stops forcing on-grid fires — a beat-less solo keeps the flywheel locked,
  // and without this the visual strobed through it. se_weak_grace_beats.
  double _weakGraceBeats = 6.0;
  // Phase 2: brightness (VSM) pulses on EVERY chain FIRE, but the COLOUR only
  // swaps every [_colorStrideBeats] beats. Deploy-polish 2026-07-03: stride
  // 1 (colour on every fire) — half-beat rejection moved to the tempo-relative
  // min-gap below, and at stride 1 parity flips (swapping on the "other"
  // alternate beats after a missed fire) are structurally impossible. The
  // stride machinery stays as a remote dark-launch lever (se_color_stride_*).
  bool _colorStrideEnabled = true;
  int _colorStrideBeats = 1;
  int _beatsSinceColorSwap = 0;
  // Tempo-relative colour min-gap: a FIRE inside minGapFrac x beat interval
  // since the last colour swap cannot be a real beat boundary (mid-beat
  // "half-beat" glitch) — it is demoted to a brightness pulse instead.
  // _lastColorSwapMs is also written by the textural/watchdog commits, so
  // those paths participate automatically. Does NOT fix a 2x octave lock
  // (beatMs halves with the doubled bpm) — that is the native octave fix.
  bool _colorMinGapEnabled = true;
  double _colorMinGapFrac = 0.7;
  // Fast-lock colour folding (2026-07-06): when the grid locks at a doubled
  // tempo (octave error slips past the native fix — e.g. 192 for 96), colour
  // would swap every ~312 ms and read as chaos. Folding requires
  // ceil(fold/beatMs) fires per colour swap so the colour cadence never drops
  // below the fold window; every withheld fire still pulses brightness.
  // DEFAULT 0 = OFF: hard product mandate 2026-07-06 — the effect must fire
  // on EVERY beat, never every other, and any fold window high enough to
  // catch a 192 octave lock (~312 ms) also folds legitimate fast tempi
  // (158+ BPM). Octave locks are fixed at the source (native octave fix +
  // adaptive OSF); this stays as a remote emergency lever only
  // (se_color_fold_min_ms, e.g. 320 folds only >187 BPM grids).
  double _colorFoldMinMs = 0;
  // Suspend the fold while the grid is not locked (se_fold_locked_only, dark
  // launch OFF). The fold divides by the DETECTED tempo, and before lock that
  // estimate is routinely the double octave — session d02e5897 opened at
  // 169.9 BPM avg, which folds to stride 2 and turns most of the first 30 s
  // into brightness-only pulses (10 pulses vs 7 swaps in the first window).
  // Folding on a tempo we do not yet trust is folding on noise; the searching
  // gap floor and the min-gap fraction still bound the rate.
  bool _foldLockedOnly = false;
  // Bar-anchored colour cadence (2026-08-03, dark launch se_color_anchor_downbeat,
  // DEFAULT OFF). When on AND the grid is locked, the colour swaps on a
  // downbeat-anchored grid at a minimum stride of 2 (every other beat) instead
  // of on every FIRE. Fixes the random 1-or-2-beat gaps the evidence-first FIRE
  // pattern produces (cov_reg 0.49, session 295ada5b): the colour rides a
  // regular in-bar subdivision, not whichever beats happened to have onset
  // evidence. Evidence-first is preserved — only fired beats swap, we pick a
  // regular subset; the liveness rescue + 7 s watchdog keep NEVER-FREEZE. When
  // unlocked or bar position is unknown it reverts to the plain fire-count
  // stride, so an unreliable bar never drives the cadence.
  bool _colorAnchorDownbeat = false;
  static const int _colorAnchorMinStride = 2;
  // The min-stride-2 floor above was measured to hold the colour rate at
  // 0.45-0.54 swaps/beat in every 1.4.4-1.4.7 session, i.e. the colour changes
  // on every OTHER tempo beat at every tempo. Owner call 2026-08-14: at normal
  // tempi that reads as skipping; the floor should only bite when a beat is
  // genuinely too short to watch. 0.0 = legacy (floor always 2); a non-zero
  // value drops the floor to 1 whenever a beat is at least this long. 320 ms
  // = 187.5 BPM, which leaves ~95 % of measured windows on every-beat colour
  // while still folding a 192-BPM octave lock.
  double _colorAnchorFoldMs = 0.0;
  // Adaptive replacement for the fixed rms<0.005 silence gate: tracks the
  // running noise floor and opens on dynamics above it, so a phone ~1m from
  // the speaker (rms 0.003–0.008) keeps feeding the chain while true silence
  // and steady ambient noise still gate out. se_rms_gate_enabled=0 restores
  // the legacy fixed threshold.
  final NoiseFloorGate _rmsGate = NoiseFloorGate();
  bool _rmsGateEnabled = true;
  // How far the fill is lerped toward white at pulse peak (VSM intensity 1.0).
  // 0.30 reads as a clear per-beat brightness flash without washing out the
  // palette; decays with the VSM (hold 150 ms, k=5.5 → ~0.17 by the next beat
  // at 126 BPM). Remote-tunable via se_pulse_gain (0.0 disables).
  double _pulseGain = 0.30;
  // Dark launch (se_pulse_saturate): spend the pulse on HSV value headroom
  // instead of mixing the fill toward white, so the palette keeps its chroma.
  // See ColorSafety.brightenPreservingSaturation for the measured motivation.
  bool _pulseSaturate = false;
  // Warm-up softening of the brightness pulse (se_pulse_warmup_floor).
  // Field report 2026-08-14: "at the start it changes brightness too hard, it
  // looks like different shades are flickering." Before the grid is trusted the
  // chain fires at irregular intervals, so each pulse is an isolated brightness
  // STEP (the VSM has no attack — it jumps to peak in one frame) instead of part
  // of a rhythm, and at gain 0.30 the white mix also visibly desaturates the
  // fill, which is what reads as a shade change. Scaling only the pulse
  // AMPLITUDE with grid confidence keeps every fire visible — the colour swap,
  // the cadence and the watchdog are untouched, so NEVER-FREEZE is unaffected —
  // while the step stays small until the tempo is actually established. This is
  // deliberately not a hold or a settle window: those were tried and retired
  // 2026-07-31 because they had no correct release signal. A continuous ramp on
  // confidence needs none. 1.0 = inert (legacy behaviour).
  double _pulseWarmupFloor = 1.0;

  /// Pulse gain at a given grid [confidence]: [_pulseGain] scaled down while the
  /// grid is still unconfident, ramping linearly back to full at
  /// [_warmupConfThresh]. Pure — the paint loop passes the live confidence.
  double pulseGainAt(double confidence) {
    if (_pulseWarmupFloor >= 1.0) return _pulseGain;
    final t = (confidence / _warmupConfThresh).clamp(0.0, 1.0);
    return _pulseGain * (_pulseWarmupFloor + (1.0 - _pulseWarmupFloor) * t);
  }

  // ── Mid-beat phase guard (2026-07-18) ────────────────────────────────────
  // Telemetry (21 dni, sphase histogram): ~24 % of unified-chain colour swaps
  // landed mid-beat (grid phase 0.25–0.75). Two known sources: the chain's
  // internal schedule can drift from the authoritative BeatClock phase (the
  // forward pull is deliberately capped during re-syncs), and its 'ucm'
  // liveness rescues re-anchor to the wall clock — both commit colour at an
  // arbitrary phase. User-visible as "med beati ga nekaj zmoti in kar
  // zamenja". When enabled and the clock is LOCKED, a FIRE whose grid phase
  // sits mid-beat keeps its brightness pulse (every-beat mandate: the beat is
  // still FELT) but the colour swap is parked; it commits on the next grid
  // edge, or unconditionally after [_phaseGuardExpiryBeats] beat intervals
  // (never-freeze). Deferrals are counted in the blocks map as 'pg'.
  // A/B TEST 2026-07-18: ON for on-device testing. BEFORE STORE SHIP either
  // revert to false OR set se_phase_guard_enabled=0.0 in the remote config.
  bool _phaseGuardEnabled = true;
  double _phaseGuardProx = 0.25;
  double _phaseGuardExpiryBeats = 1.5;
  bool _pgPending = false;
  int _pgPendingSinceMs = 0;
  bool _pgPendingForced = false;
  // Companion fix (2026-07-18): the chain's 'ucm' liveness rescue re-anchors
  // its schedule to the grid (nowMs + msToNextBeat) instead of the wall clock,
  // so post-rescue fires land back ON the beat. Kill: se_ucm_grid_anchor=0.0.
  bool _ucmGridAnchor = true;

  // ── ucm→pulse demotion 2026-07-20 (unclear-beat colour churn) ────────────
  // v1.3.0 telemetry: 87 swaps/min typical at BPM p50 166 with only 51.6 %
  // good beats — in unclear passages a large share of colour swaps are
  // grid-forced 'ucm' fires with no live confirmation, read by users as
  // random churn. When enabled, such a FIRE keeps the brightness pulse
  // (EVERY-BEAT) but withholds the colour swap; after _ucmMaxHoldFires
  // forced fires without a colour swap, one forced fire swaps anyway
  // (never-freeze rescue, well under the 7 s watchdog at sane tempos).
  // Decision logic is the pure [ucmDemotesToPulse] in unified_beat_chain.dart.
  // Dark launch: Dart default OFF; enable via se_ucm_pulse_only=1.
  // A/B expectation: colour swaps/min ↓ in low-clarity windows, 'up' block
  // tag appears, 'ucm' share of colour swaps ↓, freeze%/wd unchanged.
  bool _ucmPulseOnly = false;
  int _ucmMaxHoldFires = 6;
  // Beat intervals without live evidence after which the chain tags an on-grid
  // FIRE as forced. 0 = legacy tier test, which gridTrust keeps permanently
  // false — see the doc on UnifiedBeatChain.step. se_forced_grace_beats.
  double _forcedGraceBeats = 0;

  // ── Metronomic colour cadence 2026-08-16 (cm_*, dark launch) ──────────────
  // While [ColorMetronome.active] it is the sole colour-rate authority for the
  // chain path: one swap every N grid beats, counted on the chain's `due` tick
  // so a drought in the onset detector can no longer withhold the colour. The
  // stride/gap/demotion gauntlet below is bypassed wholesale — leaving any of
  // it in place would reintroduce the bursts and the holes it exists to fix.
  final ColorMetronome _metronome = ColorMetronome();
  // A drop rarely lands on the tick frame, so it is latched until the next one
  // and spent there — an out-of-pattern swap still on the grid.
  bool _cmDropPending = false;

  /// Optional hook fired on a brightness-only beat pulse (chain FIRE that did
  /// NOT swap the colour because of the stride). Telemetry only.
  void Function()? onBeatPulse;

  /// Optional hook carrying the measured grid-vs-music offset (ms) sampled on
  /// gated-onset rising edges while locked. Positive = the onset arrived
  /// BEFORE the next grid beat (grid late vs music). Closes the "late" question
  /// with data instead of feel.
  void Function(double offsetMs)? onGridOffset;

  /// Previous frame's gated onset — rising-edge detector for [onGridOffset].
  double _prevGatedOnset = 0.0;

  /// Colour stride from measured note density (se_density_cadence, dark launch
  /// OFF ⇒ stride 1). Dense material (a piano running sixteenths) widens the
  /// cadence to the bar subdivision that fits; a backbeat leaves it at 1.
  final OnsetDensityCadence _densityCadence = OnsetDensityCadence();

  /// Threshold-free `goff` sampling (opg_enabled, dark launch OFF ⇒ the legacy
  /// rising edge still feeds the lead loop).
  final OnsetPeakGoff _peakGoff = OnsetPeakGoff();

  // ── Beatless energy pulses (2026-07-06) ──────────────────────────────────
  // In the textural (beatless) regime only the sparse novelty boundaries move
  // the screen — between them it reads dead even though music is audible.
  // Mirror the locked regime's pulse/colour hierarchy: every gated-onset
  // rising edge fires a brightness-only VSM pulse (no colour authority, no
  // _lastColorSwapMs touch), rate-limited so noisy onsets cannot strobe.
  bool _energyPulseEnabled = true;
  double _energyPulseMinGapMs = 300;
  int _lastEnergyPulseMs = 0;
  double _prevBeatlessOnset = 0.0;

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
  // Edge latch: freeze-escape telemetry must count episodes, not frames. Without
  // it onFreezeEscape() fired every frame while _frozenMs stayed >= the threshold
  // (a deferred swap keeps _frozenMs high), saturating the per-window counter.
  bool _freezeEscapeWasActive = false;
  // Lowered 3000 → 1500 → 1200 ms after telemetry showed persistent freeze events.
  // 1200 ms balances: fast enough escape on dropout, slow enough to avoid false
  // pulse triggers on short transients.
  int _freezeEscapeMs = 1200; // ms before escape activates
  // Freeze-escape gate (quick-win 2026-06-22). When enabled, the timed
  // freeze-escape rescue only fires if there is at least weak grid evidence
  // (a.clarity >= _freezeEscapeClarityMin); in genuinely beat-less ambient it
  // HOLDs instead of pulsing ~0.83 Hz with no beat. The persistent-freeze hard
  // escape (_freezeHardMult) stays UNgated as the ultimate anti-stuck safety.
  // Dark-launch: ship se_freeze_escape_gated=0.0 (off → legacy always-escape).
  bool   _freezeEscapeGated      = true;
  double _freezeEscapeClarityMin = 0.20;
  // Hard-freeze multiplier: a normal freeze-escape (>= _freezeEscapeMs) still
  // honors Step D off-beat discipline so the rescue swap lands on the flywheel
  // grid; only a *persistent* freeze (>= _freezeEscapeMs * _freezeHardMult)
  // breaks the phase gate unconditionally. Stops the "freeze then jump off-grid"
  // regression where a single PLL-miss gap forced an off-phase isBeat swap.
  double _freezeHardMult = 2.0;
  // Hard-freeze FORCE escape (2026-06-30). The gated escape + the phase-only
  // hard escape can ALL be suppressed during a LOUD but rhythmically-ambiguous
  // passage (sustained trumpet tone, atonal intro): clarity & gridTrust fall
  // below _freezeEscapeClarityMin → freezeEscapeActive=false → warmupBlock stays
  // up (pulse path dead) AND the VSM retrigger gate drops the swap. The screen
  // then freezes for seconds until the music itself regains a clear beat
  // (telemetry: freeze_pct→0.95, freeze_escapes=0). When enabled, a persistent
  // hard freeze forces ONE unconditional swap, bypassing every gate. Self-
  // limiting: genuine ambient keeps energy <= _freezeEscapeEnergyThresh which
  // resets _frozenMs to 0, so this can only fire on audible-but-stuck input.
  // Remote-killable via se_freeze_hard_force (>=0.5 on).
  bool _freezeHardForceEnabled = true;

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
  // When true, device-normalized trigger thresholds from AnalyzedAudio are
  // used instead of the absolute constants above. Defaults preserve legacy
  // behaviour on fresh/quiet devices (normalizer floors equal old constants).
  // Remote: dtn_enabled
  bool _dtnEnabled = true;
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
  /// Default 20 ms (2026-06-30) to address perceived swap-lag-behind-beat;
  /// remote-tunable within clamp [-20, 30].
  double _psScheduleBiasMs = 20.0;
  int _lastScheduledBeatIndex = -1;
  int _beatIndex = 0;

  // ── Locked free-run predictive coast (never-freeze, 2026-06-22) ────────────
  // Once BeatClock is LOCKED the tempo+phase are trusted, yet on devices where
  // the native PLL rarely fires (SM-G780G: is_beat 0.8–2.8%) the visual leans on
  // the flywheel cover — which the phase-agreement veto rejects whenever the PLL
  // phase estimate wanders, leaving >1.2 s holes that only the late, off-grid
  // freeze-escape rescues (114 escapes / 120 s observed). This is the classic
  // free-running PLL / "flywheel" used by causal beat trackers (BTrack, OBTAIN,
  // IRCAM causal tracker): when a beat is predicted due and no primary path
  // fired it, emit on the predicted grid so the cadence coasts through onset
  // gaps and NEVER stalls. It is a safety net (runs AFTER LGDP/v2), trusts
  // BeatClock's msToNextBeat for phase, extrapolates by the beat period when no
  // prediction arrives, and HOLDS in true silence (_evidence.isSilent). The
  // shared swap-gap dedups it against the primary paths, so it stays dormant
  // while they drive and only covers genuine misses. Dark-launch: ship
  // se_locked_free_run_enabled=0.0 (off → legacy flywheel-only + freeze-escape).
  bool   _lockedFreeRunEnabled = true;
  double _freeRunNextMs        = 0.0; // wall-clock of the next predicted emit
  final double _freeRunToleranceMs   = 12.0; // fire up to one frame early (avoids 30Hz window skip)
  final double _freeRunMaxCoastBeats = 8.0;  // resync if we fall this far behind (app paused, etc.)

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

  // ── Locked-grid direct path (LGDP, v1.1.5) ───────────────────────────────
  // Architectural inversion: once BeatClock is LOCKED, the beat grid (a real
  // PLL edge OR a flywheel-predicted edge covering a PLL miss) is treated as
  // the authoritative metronome and drives colour swaps DIRECTLY, bypassing
  // the multi-gate suppression gauntlet (VSM silent-drop, cadence, main-beat
  // side-gap, twin, countdown, warmup, predictive-defer).  The gauntlet was
  // tuned around `bpmConfidence`, which sits at 0.25–0.32 on real devices even
  // when solidly locked, so clear beats were dropped and the music had to be
  // loud before anything moved.  `locked` IS the trust signal.  Live audio
  // remains the authority: BeatDriftMonitor still unlocks on a tempo change
  // (reverting to the searching/heuristic path) and the silence veto still
  // prevents the grid from flashing colours over true silence.  Remote-toggle
  // se_locked_grid_drives (default on).
  bool _lockedGridDrives = true;

  // ── Musical swap cadence / stride (v1.1.5) ───────────────────────────────
  // Hitting EVERY beat is correct but visually exhausting on fast music: at
  // 128 BPM every-beat colour swaps land ~470 ms apart (~2.1 Hz) which reads
  // as flicker.  Instead of dropping beats at random (the old gauntlet's
  // failure mode), we swap on a MUSICAL subdivision of the locked grid — every
  // 1, 2 or 4 beats — chosen so the effective swap interval falls in a
  // comfortable ~500–1000 ms window, and anchored to the downbeat so the
  // pattern always lands on a strong beat ("1", or "1 & 3").  This reads as
  // intentional rhythm, not a miss.  Stride is a smooth function of tempo:
  //   • ≤ ~115 BPM (hiphop/rock/pop) → N=1 (every beat)
  //   • ~120–240 BPM (house/EDM/DnB) → N=2 (every 2nd beat = "1 & 3")
  //   • > 240 BPM                    → N=4
  // Genre is largely captured by tempo here (sparse 90-BPM hiphop vs dense
  // 128-BPM house land on different N automatically).  All values are remote-
  // tunable; _strideEnabled=false reverts to per-beat swaps.
  bool _strideEnabled = true;
  bool _strideAnchorDownbeat = true;
  // The shortest comfortable effective swap interval.  Below this we step the
  // stride up (skip to every 2nd/4th beat).  560 ms ⇒ the N=1→N=2 boundary
  // sits near 120 BPM.
  double _strideBandMinMs = 560.0;
  // Hysteresis half-width around the boundary so a BPM hovering near 120 does
  // not flip-flop between every-beat and every-2-beats.  ±40 ms ⇒ dead-band
  // roughly 100–120 BPM.
  double _strideHystMs = 40.0;
  // Current stride, persisted across frames so hysteresis has memory.
  int _currentStride = 1;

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

  // v2 grid rescue: when BeatClock demotes locked → drifting, LGDP turns off
  // and swaps fall back to the damped gauntlet — where steady music used to
  // intermittently lose beats for a few seconds until re-lock.  When enabled,
  // a v2 scheduler tick fires the swap directly during drifting (guards mirror
  // LGDP).  Remote-config kill switch: se_v2_rescue_enabled.
  bool _v2RescueEnabled = true;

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

  /// Musical swap stride: how many locked grid beats to span per colour swap
  /// so the effective rate stays in a comfortable ~500–1000 ms window instead
  /// of flickering at the raw beat rate on fast music.  Returns a power of two
  /// (1, 2, 4, 8).  Stateful: [_currentStride] carries the last value so the
  /// hysteresis dead-band has memory and a BPM hovering near the boundary does
  /// not flip-flop.  See the field docs on [_strideBandMinMs] for the mapping.
  int _musicalStride(double bpm) {
    if (bpm <= 0) return 1;
    final beat = 60000.0 / bpm;
    // Asymmetric thresholds create the hysteresis band: we only RAISE the
    // stride once a single step is clearly too fast (< bandMin − hyst), and
    // only LOWER it once a step down would still be clearly comfortable
    // (≥ bandMin + hyst).
    final raiseBelow = _strideBandMinMs - _strideHystMs;
    final lowerAbove = _strideBandMinMs + _strideHystMs;
    var n = _currentStride < 1 ? 1 : _currentStride;
    while (n < 8 && beat * n < raiseBelow) {
      n *= 2;
    }
    while (n > 1 && beat * (n ~/ 2) >= lowerAbove) {
      n ~/= 2;
    }
    _currentStride = n;
    return n;
  }

  /// Pure musical-stride calc for the shared grid (host steering). Same band /
  /// hysteresis as the reactive [_musicalStride] but does NOT mutate
  /// [_currentStride]. The host computes its grid stride from the detection
  /// stream while followerMode suppresses the reactive gauntlet, so this must be
  /// side-effect free and callable regardless of follower state. [current]
  /// carries the last committed stride so the band hysteresis still damps the
  /// 1↔2 flapping at the boundary. Uses the same (possibly remote-configured)
  /// band as the reactive path so toggling grid-follow on never jumps cadence.
  int strideForBpm(double bpm, int current) {
    if (bpm <= 0) return current < 1 ? 1 : current;
    final beat = 60000.0 / bpm;
    final raiseBelow = _strideBandMinMs - _strideHystMs;
    final lowerAbove = _strideBandMinMs + _strideHystMs;
    var n = current < 1 ? 1 : current;
    while (n < 8 && beat * n < raiseBelow) {
      n *= 2;
    }
    while (n > 1 && beat * (n ~/ 2) >= lowerAbove) {
      n ~/= 2;
    }
    // Downbeat-anchor parity (se_color_anchor_downbeat): the solo colour path
    // swaps at min every-other-beat when anchored, so the shared grid must
    // carry the same floor or a group show flips 2x faster than the same phone
    // solo — the exact cadence inconsistency the anchor exists to fix. Floor
    // applied AFTER the band loops so hysteresis can't undercut it; flag off =
    // byte-identical. A stride change bumps the grid epoch upstream, so every
    // follower re-anchors together.
    final floor = anchorMinStrideFor(bpm);
    if (_colorAnchorDownbeat && n < floor) {
      n = floor;
    }
    return n;
  }

  /// Downbeat-anchor stride floor at [bpm]. Stays [_colorAnchorMinStride] while
  /// a beat is shorter than [_colorAnchorFoldMs] (too fast to watch a colour on
  /// every beat), drops to 1 otherwise. Returns the legacy floor unchanged when
  /// the fold is off (0) or the tempo is unknown.
  @visibleForTesting
  int anchorMinStrideFor(double bpm) {
    if (_colorAnchorFoldMs <= 0 || bpm <= 0) return _colorAnchorMinStride;
    return (60000.0 / bpm) < _colorAnchorFoldMs ? _colorAnchorMinStride : 1;
  }

  /// True when the beat at bar position [beatInBar] is a "swap beat" under the
  /// current [stride].  Anchored to the downbeat: position 0 always swaps and
  /// swaps fall on every Nth beat from there (N=2 → beats 1 & 3 of a 4/4 bar,
  /// N=4 → the downbeat only).
  ///
  /// Why bar position instead of a free-running counter: the predictive path
  /// (P1, fires for the *next* beat) and the reactive path (LGDP, fires on the
  /// PLL edge) must agree on whether a given beat is a swap beat.  A counter is
  /// incremented at the edge but read by P1 before the edge, so the two paths
  /// disagreed and the cadence flapped between "every beat" (P1) and "every
  /// Nth" (LGDP) — read by the user as missed / irregular beats.  Bar position
  /// is the same absolute label for both paths, so the answer is identical and
  /// drift-proof; a missed beat self-heals onto the next correct bar slot.
  bool _strideSwapsBeat(int beatInBar, int stride) {
    if (stride <= 1) return true;
    if (beatInBar < 0) return true; // unknown bar position → never suppress
    return beatInBar % stride == 0;
  }

  // Perceptual min-gap (quick-win 2026-06-22). When enabled, replaces stride
  // beat-dropping: instead of discarding beats by bar position (which the user
  // perceives as "skipped beats"), a swap is only suppressed if it would land
  // sooner than _minGapMs after the previous swap. No beat is categorically
  // dropped — only rate-limited. Reuses _lastColorSwapMs (already updated at
  // every swap commit) as the previous-swap wall clock. Dark-launch: ship
  // se_min_gap_enabled=0.0 (off → legacy stride).
  bool   _minGapEnabled = true;
  double _minGapMs      = 330.0; // ~fastest comfortable colour-change rate

  // Grid-quantised min-gap (cadence fix 2026-06-22). The flat _minGapMs=330ms
  // above breaks at two ends of the tempo range:
  //   • Slow detect (133–140 BPM, beat 428–450ms): 330 < one beat, so the PLL
  //     edge (lg) and the flywheel cover (lf) both fire within one beat → swap
  //     BURSTS + CV 0.47–0.55.
  //   • Fast/octave-high detect (177 BPM, beat 339ms): 330 ≈ the beat, so any
  //     beat arriving <330ms after the last swap (normal jitter) is dropped at
  //     random → "skips several, then hits the main one" (live SM-G780G).
  // Fix: when a tempo grid exists, derive the gap from the beat interval and
  // QUANTISE to a whole number of beats. n = ceil(_gridQuantMinMs / beatMs) is
  // how many detected beats per swap needed to stay above the comfortable
  // minimum interval (so octave-high tempos auto-fold to half-time instead of
  // flickering). The gap is (n − _gridQuantMargin) × beatMs: the 0.40-beat
  // margin means a beat landing up to 40% early still passes (jitter-immune),
  // while a sub-beat at (n−1)×beatMs is reliably held. Clamped to the
  // _absoluteMinSwapGapMs anti-strobe floor. Searching (no grid) keeps the flat
  // gap. Dark-launch: ship se_grid_quant_enabled=0.0 (off → legacy flat 330ms).
  bool   _gridQuantEnabled = true;
  double _gridQuantMinMs   = 380.0; // comfortable min swap interval before folding to half-time
  double _gridQuantMargin  = 0.40;  // beats of early-jitter headroom (0 = exact beat, 1 = full beat)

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
    final lockedGridDrives = (cfg['se_locked_grid_drives']    as num?)?.toDouble();
    if (lockedGridDrives != null) _lockedGridDrives = lockedGridDrives >= 0.5;
    final strideEnabled    = (cfg['se_stride_enabled']        as num?)?.toDouble();
    if (strideEnabled != null) _strideEnabled = strideEnabled >= 0.5;
    final v2Rescue         = (cfg['se_v2_rescue_enabled']     as num?)?.toDouble();
    if (v2Rescue != null) _v2RescueEnabled = v2Rescue >= 0.5;
    final dtnEnabled       = (cfg['dtn_enabled']               as num?)?.toDouble();
    if (dtnEnabled != null) _dtnEnabled = dtnEnabled >= 0.5;
    // SP1 — clarity-gated low beat tier (module-level globals shared by
    // beatTrigger). Kept here so Basic is unchanged when it is the built effect;
    // visualizer_screen also calls it style-independently, and re-applying the
    // same cfg is idempotent.
    applyBeatTriggerRemoteConfig(cfg);
    _clarQuietSnr    = (cfg['clar_quiet_snr']      as num?)?.toDouble() ?? _clarQuietSnr;
    _clarLoudSnr     = (cfg['clar_loud_snr']       as num?)?.toDouble() ?? _clarLoudSnr;
    final strideAnchor     = (cfg['se_stride_anchor_downbeat'] as num?)?.toDouble();
    if (strideAnchor != null) _strideAnchorDownbeat = strideAnchor >= 0.5;
    _strideBandMinMs       = (cfg['se_stride_band_min_ms']    as num?)?.toDouble() ?? _strideBandMinMs;
    _strideHystMs          = (cfg['se_stride_hyst_ms']        as num?)?.toDouble() ?? _strideHystMs;
    _presenceDampThresh  = (cfg['se_presence_damp_thresh']  as num?)?.toDouble() ?? _presenceDampThresh;
    _presenceDampScale   = (cfg['se_presence_damp_scale']   as num?)?.toDouble() ?? _presenceDampScale;
    _freezeEscapeEnergyThresh = (cfg['se_freeze_escape_energy'] as num?)?.toDouble() ?? _freezeEscapeEnergyThresh;
    // Quick-wins 2026-06-22 — perceptual min-gap + freeze-escape clarity gate.
    final minGapEnabled = (cfg['se_min_gap_enabled'] as num?)?.toDouble();
    if (minGapEnabled != null) _minGapEnabled = minGapEnabled >= 0.5;
    _minGapMs = (cfg['se_min_gap_ms'] as num?)?.toDouble() ?? _minGapMs;
    // Cadence fix 2026-06-22 — grid-quantised (beat-relative) min-gap.
    final gridQuant = (cfg['se_grid_quant_enabled'] as num?)?.toDouble();
    if (gridQuant != null) _gridQuantEnabled = gridQuant >= 0.5;
    _gridQuantMinMs =
        ((cfg['se_grid_quant_min_ms'] as num?)?.toDouble() ?? _gridQuantMinMs)
            .clamp(200.0, 800.0);
    _gridQuantMargin =
        ((cfg['se_grid_quant_margin'] as num?)?.toDouble() ?? _gridQuantMargin)
            .clamp(0.1, 0.6);
    // Never-freeze 2026-06-22 — locked free-run predictive coast emitter.
    final freeRun = (cfg['se_locked_free_run_enabled'] as num?)?.toDouble();
    if (freeRun != null) _lockedFreeRunEnabled = freeRun >= 0.5;
    final freezeGated = (cfg['se_freeze_escape_gated'] as num?)?.toDouble();
    if (freezeGated != null) _freezeEscapeGated = freezeGated >= 0.5;
    final freezeHardForce = (cfg['se_freeze_hard_force'] as num?)?.toDouble();
    if (freezeHardForce != null) _freezeHardForceEnabled = freezeHardForce >= 0.5;
    // Unified beat chain 2026-06-29 — single FIRE/COAST/RESET emission gate.
    // Default OFF; only the remote flag (or A/B test build) turns it on.
    final unifiedChain = (cfg['se_unified_chain_enabled'] as num?)?.toDouble();
    if (unifiedChain != null) _unifiedChainEnabled = unifiedChain >= 0.5;
    // Mid-beat phase guard 2026-07-18. Kill: se_phase_guard_enabled=0.0.
    final phaseGuard = (cfg['se_phase_guard_enabled'] as num?)?.toDouble();
    if (phaseGuard != null) _phaseGuardEnabled = phaseGuard >= 0.5;
    _phaseGuardProx =
        ((cfg['se_phase_guard_prox'] as num?)?.toDouble() ?? _phaseGuardProx)
            .clamp(0.05, 0.45);
    _phaseGuardExpiryBeats =
        ((cfg['se_phase_guard_expiry'] as num?)?.toDouble() ??
                _phaseGuardExpiryBeats)
            .clamp(1.0, 4.0);
    // ucm grid re-anchor 2026-07-18. Kill: se_ucm_grid_anchor=0.0.
    final ucmAnchor = (cfg['se_ucm_grid_anchor'] as num?)?.toDouble();
    if (ucmAnchor != null) _ucmGridAnchor = ucmAnchor >= 0.5;
    // ucm→pulse demotion 2026-07-20. Enable: se_ucm_pulse_only=1.0 (Dart
    // default OFF). Max-hold clamped so a bad remote value can neither strobe
    // (min 2 fires) nor park the palette past the watchdog (max 16 fires).
    final ucmPulseOnly = (cfg['se_ucm_pulse_only'] as num?)?.toDouble();
    if (ucmPulseOnly != null) _ucmPulseOnly = ucmPulseOnly >= 0.5;
    final ucmMaxHold = (cfg['se_ucm_max_hold_fires'] as num?)?.toDouble();
    if (ucmMaxHold != null) {
      _ucmMaxHoldFires = ucmMaxHold.clamp(2.0, 16.0).round();
    }
    // Live-evidence basis for the forced tag 2026-08-15 (dark launch, 0 = inert).
    final forcedGrace = (cfg['se_forced_grace_beats'] as num?)?.toDouble();
    if (forcedGrace != null) _forcedGraceBeats = forcedGrace.clamp(0.0, 4.0);
    // Metronomic colour cadence 2026-08-16. Enable: cm_enabled=1.0.
    _metronome.applyRemoteConfig(cfg);
    // Textural novelty 2026-06-29 — beat-less segment-length swap path. Default
    // OFF; remote flag (or A/B build) turns it on. tx_* tune the detector and
    // rebuild it so a remote config change takes effect without a restart.
    final textural = (cfg['se_textural_novelty_enabled'] as num?)?.toDouble();
    if (textural != null) _texturalNoveltyEnabled = textural >= 0.5;
    final txMinHold = (cfg['tx_min_hold_ms'] as num?)?.toDouble();
    if (txMinHold != null) _txMinHoldMs = txMinHold.clamp(2000.0, 12000.0);
    final txMaxHold = (cfg['tx_max_hold_ms'] as num?)?.toDouble();
    if (txMaxHold != null) _txMaxHoldMs = txMaxHold.clamp(8000.0, 45000.0);
    final txRing = (cfg['tx_ring'] as num?)?.toDouble();
    if (txRing != null) _txRing = txRing.clamp(24.0, 128.0).round();
    final txPeakK = (cfg['tx_peak_k'] as num?)?.toDouble();
    if (txPeakK != null) _txPeakK = txPeakK.clamp(1.0, 4.0);
    final txTakeover = (cfg['tx_takeover_hold_ms'] as num?)?.toDouble();
    if (txTakeover != null) {
      _txTakeoverHoldMs = txTakeover.clamp(500.0, 6000.0);
    }
    if (textural != null ||
        txMinHold != null ||
        txMaxHold != null ||
        txRing != null ||
        txPeakK != null ||
        txTakeover != null) {
      _texturalNovelty = TexturalNovelty(
        ringCapacity: _txRing,
        emaAlpha: _texturalNovelty.emaAlpha,
        peakK: _txPeakK,
        minHoldMs: _txMinHoldMs,
        takeoverHoldMs: _txTakeoverHoldMs,
        maxHoldMs: _txMaxHoldMs,
        absoluteMinGapMs: _absoluteMinSwapGapMs.toDouble(),
      );
    }
    // Global never-freeze watchdog 2026-07-02. Keys parsed here so a future
    // migration can tune/kill it remotely (not yet in the Supabase select,
    // same as se_unified_chain_enabled / se_grid_quant_* — Dart default ON).
    final watchdog = (cfg['se_watchdog_enabled'] as num?)?.toDouble();
    if (watchdog != null) _watchdogEnabled = watchdog >= 0.5;
    final wdMaxHold = (cfg['se_watchdog_max_hold_ms'] as num?)?.toDouble();
    if (wdMaxHold != null) {
      _watchdogMaxHoldMs = wdMaxHold.clamp(3000.0, 20000.0);
    }
    final beatlessLowConf =
        (cfg['se_beatless_lowconf_enabled'] as num?)?.toDouble();
    if (beatlessLowConf != null) {
      _beatlessLowConfEnabled = beatlessLowConf >= 0.5;
    }
    // Regime hysteresis 2026-07-27 (rgm_* keys, dark-launched OFF).
    _regimeHysteresis.applyRemoteConfig(cfg);
    // Degradation-index fire relief 2026-07-27 (gated by dgi_enabled upstream).
    _dgiFireRelief =
        ((cfg['dgi_fire_relief'] as num?)?.toDouble() ?? _dgiFireRelief)
            .clamp(0.0, 0.5);
    // Anticipation + pulse/colour hierarchy 2026-07-02. Same dark-launch
    // pattern: parsed here, Dart defaults ON for test builds, not yet in the
    // Supabase select. se_fire_lead_ms=0 restores fully reactive firing;
    // se_color_stride_beats=1 (or _enabled=0) restores colour-on-every-beat.
    final fireLead = (cfg['se_fire_lead_ms'] as num?)?.toDouble();
    if (fireLead != null) _fireLeadMs = fireLead.clamp(0.0, 120.0);
    final colorStride = (cfg['se_color_stride_enabled'] as num?)?.toDouble();
    if (colorStride != null) _colorStrideEnabled = colorStride >= 0.5;
    final strideBeats = (cfg['se_color_stride_beats'] as num?)?.toDouble();
    if (strideBeats != null) {
      _colorStrideBeats = strideBeats.clamp(1.0, 16.0).round();
    }
    // se_pulse_gain=0 disables the per-beat brightness flash entirely.
    final pulseGain = (cfg['se_pulse_gain'] as num?)?.toDouble();
    if (pulseGain != null) _pulseGain = pulseGain.clamp(0.0, 0.6);
    // se_pulse_saturate=1 → the pulse brightens the colour instead of mixing it
    // toward white (chroma-preserving). Same gain, different delivery.
    final pulseSaturate = (cfg['se_pulse_saturate'] as num?)?.toDouble();
    if (pulseSaturate != null) _pulseSaturate = pulseSaturate >= 0.5;
    // se_pulse_warmup_floor<1 softens the brightness pulse while the grid is
    // unconfident; 1.0 (default) is inert.
    final pulseWarmupFloor = (cfg['se_pulse_warmup_floor'] as num?)?.toDouble();
    if (pulseWarmupFloor != null) {
      _pulseWarmupFloor = pulseWarmupFloor.clamp(0.2, 1.0);
    }
    // Deploy-polish 2026-07-03 — tempo-relative colour min-gap (half-beat
    // rejection) + adaptive rms gate. Same dark-launch pattern as above.
    final colorMinGap = (cfg['se_color_min_gap_enabled'] as num?)?.toDouble();
    if (colorMinGap != null) _colorMinGapEnabled = colorMinGap >= 0.5;
    final colorMinGapFrac = (cfg['se_color_min_gap_frac'] as num?)?.toDouble();
    if (colorMinGapFrac != null) {
      _colorMinGapFrac = colorMinGapFrac.clamp(0.0, 0.95);
    }
    // Android pipeline pass 2026-07-06 — closed-loop lead, colour folding,
    // beatless energy pulses. Same dark-launch pattern.
    final leadAuto = (cfg['se_lead_auto_enabled'] as num?)?.toDouble();
    if (leadAuto != null) _leadAutoEnabled = leadAuto >= 0.5;
    // Loopback latency calibration kill switch (2026-07-07). The offset value
    // itself is per-device (SharedPreferences), only the gate is remote.
    final latCal = (cfg['se_lat_cal_enabled'] as num?)?.toDouble();
    if (latCal != null) _latCalEnabled = latCal >= 0.5;
    final latCalMax = (cfg['se_lat_cal_max_ms'] as num?)?.toDouble();
    if (latCalMax != null) _latCalMaxMs = latCalMax.clamp(0.0, 400.0);
    // Group-mode shared fire lead 2026-07-27 (dark-launched, default OFF).
    final sharedLead = (cfg['gs_shared_lead_enabled'] as num?)?.toDouble();
    if (sharedLead != null) _sharedLeadEnabled = sharedLead >= 0.5;
    _sharedLeadMaxDevMs =
        ((cfg['gs_shared_lead_max_dev_ms'] as num?)?.toDouble() ??
                _sharedLeadMaxDevMs)
            .clamp(5.0, 100.0);
    // Sustained-weak grace (2026-07-07): beats of continuous weak evidence
    // before on-grid forcing pauses (trumpet-solo strobing). 0 = legacy.
    final weakGrace = (cfg['se_weak_grace_beats'] as num?)?.toDouble();
    if (weakGrace != null) _weakGraceBeats = weakGrace.clamp(0.0, 32.0);
    // Held-note guard 2026-07-29.
    final sustGrace = (cfg['se_sustained_grace'] as num?)?.toDouble();
    if (sustGrace != null) _sustainedGraceBeats = sustGrace.clamp(0.0, 32.0);
    final onsetRefresh = (cfg['se_onset_refresh_frac'] as num?)?.toDouble();
    if (onsetRefresh != null) {
      _onsetRefreshFrac = onsetRefresh.clamp(0.0, 0.5);
    }
    final wdHold = (cfg['se_wd_respect_hold'] as num?)?.toDouble();
    if (wdHold != null) _wdRespectHold = wdHold >= 0.5;
    final liveOnsetReal = (cfg['se_live_onset_real'] as num?)?.toDouble();
    if (liveOnsetReal != null) _liveOnsetReal = liveOnsetReal >= 0.5;
    final onGridEvidence = (cfg['se_ongrid_evidence'] as num?)?.toDouble();
    if (onGridEvidence != null) _onGridEvidence = onGridEvidence >= 0.5;
    final leadTarget =(cfg['se_lead_target_early_ms'] as num?)?.toDouble();
    if (leadTarget != null) {
      _adaptiveLead.targetTotalEarlyMs = leadTarget.clamp(40.0, 140.0);
    }
    // Commit-lag leg of the lead loop 2026-08-13 (dark launch, default OFF).
    final aflLag = (cfg['afl_lag_enabled'] as num?)?.toDouble();
    if (aflLag != null) _adaptiveLead.lagEnabled = aflLag >= 0.5;
    final aflLagMax = (cfg['afl_lag_max_ms'] as num?)?.toDouble();
    if (aflLagMax != null) _adaptiveLead.maxLagMs = aflLagMax.clamp(0.0, 120.0);
    // Beat-relative goff acceptance window 2026-08-14 (dark launch, 0 = inert).
    final aflWin = (cfg['afl_window_frac'] as num?)?.toDouble();
    if (aflWin != null) _adaptiveLead.sampleWindowFrac = aflWin.clamp(0.0, 0.5);
    // Long-run lead smoothing 2026-08-14 (dark launch, 0 = inert).
    final aflSlow = (cfg['afl_slow_alpha'] as num?)?.toDouble();
    if (aflSlow != null) _adaptiveLead.slowAlpha = aflSlow.clamp(0.0, 0.04);
    final colorFold = (cfg['se_color_fold_min_ms'] as num?)?.toDouble();
    if (colorFold != null) _colorFoldMinMs = colorFold.clamp(0.0, 800.0);
    // Fold only once the grid is locked 2026-08-14 (dark launch, default OFF).
    final foldLocked = (cfg['se_fold_locked_only'] as num?)?.toDouble();
    if (foldLocked != null) _foldLockedOnly = foldLocked >= 0.5;
    // Bar-anchored colour cadence 2026-08-03 (dark launch, default OFF).
    final anchorDb = (cfg['se_color_anchor_downbeat'] as num?)?.toDouble();
    if (anchorDb != null) _colorAnchorDownbeat = anchorDb >= 0.5;
    // Tempo-dependent anchor floor 2026-08-14 (dark launch, default 0 = inert).
    // Density-driven colour stride 2026-08-15 (dark launch, default OFF).
    _densityCadence.applyRemoteConfig(cfg);
    // Threshold-free goff sampling 2026-08-15 (dark launch, default OFF).
    _peakGoff.applyRemoteConfig(cfg);
    final anchorFold = (cfg['se_color_anchor_fold_ms'] as num?)?.toDouble();
    if (anchorFold != null) _colorAnchorFoldMs = anchorFold.clamp(0.0, 600.0);
    final energyPulse = (cfg['se_energy_pulse_enabled'] as num?)?.toDouble();
    if (energyPulse != null) _energyPulseEnabled = energyPulse >= 0.5;
    final energyPulseGap =
        (cfg['se_energy_pulse_min_gap_ms'] as num?)?.toDouble();
    if (energyPulseGap != null) {
      _energyPulseMinGapMs = energyPulseGap.clamp(150.0, 1000.0);
    }
    // se_rms_gate_enabled=0 restores the legacy fixed rms<0.005 silence gate.
    final rmsGate = (cfg['se_rms_gate_enabled'] as num?)?.toDouble();
    if (rmsGate != null) _rmsGateEnabled = rmsGate >= 0.5;
    final rmsGateAbsFloor = (cfg['se_rms_gate_abs_floor'] as num?)?.toDouble();
    if (rmsGateAbsFloor != null) {
      _rmsGate.absFloor = rmsGateAbsFloor.clamp(0.0003, 0.01);
    }
    final rmsGateOpenK = (cfg['se_rms_gate_open_k'] as num?)?.toDouble();
    if (rmsGateOpenK != null) _rmsGate.openK = rmsGateOpenK.clamp(1.2, 6.0);
    final rmsGateCloseK = (cfg['se_rms_gate_close_k'] as num?)?.toDouble();
    if (rmsGateCloseK != null) _rmsGate.closeK = rmsGateCloseK.clamp(1.0, 4.0);
    // Hysteresis requires closeK < openK; a bad remote pair must not latch.
    if (_rmsGate.closeK >= _rmsGate.openK) {
      _rmsGate.closeK = _rmsGate.openK * 0.6;
    }
    final rmsGateRiseTau = (cfg['se_rms_gate_rise_tau_ms'] as num?)?.toDouble();
    if (rmsGateRiseTau != null) {
      _rmsGate.riseTauMs = rmsGateRiseTau.clamp(2000.0, 60000.0);
    }
    _freezeEscapeClarityMin =
        (cfg['se_freeze_escape_clarity_min'] as num?)?.toDouble() ?? _freezeEscapeClarityMin;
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

  /// Commit a colour swap from the unified beat chain. Mirrors the canonical
  /// commit block used by the legacy paths so telemetry, cadence, the main-beat
  /// gate and the render-loop wake all behave identically — only the decision
  /// source differs. Path tag 'uc' distinguishes these in session logs; 'ucm'
  /// marks a swap forced by the chain's anti-freeze max-hold (coasted too long
  /// on weak evidence) so the A/B can see how often the freeze escape engages.
  void _commitUnifiedSwap(int nowMs, AnalyzedAudio a,
      {bool forced = false, String? path}) {
    _lastColorSwapMs = nowMs;
    _beatsSinceColorSwap = 0;
    _showingA = !_showingA;
    onRotation?.call(nowMs);
    _vsm.trigger(1.0);
    _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
    _mainBeatGate.record(nowMs);
    BetaTelemetryService.onColorSwap();
    // Audio-to-visual latency: `a.raw.timestamp` is the native epoch-ms stamp
    // of the frame; `nowMs` is wall-clock when we acted. The unified chain is
    // the live default swap authority, so without this the a2v telemetry stays
    // empty (every swap returns here before the P0/legacy latency sites).
    BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
    _recordSpacing(nowMs);
    _logPath(path ?? (forced ? 'ucm' : 'uc'));
    _logPhase(a);
    _sampleCommitLag(a);
  }

  /// Feed the closed loop the distance between where this swap was SCHEDULED
  /// to land (one fire lead before the grid beat) and where it actually
  /// committed. Only the unified chain is sampled — watchdog / textural /
  /// silence-wake commits are not lead-scheduled, so their offset is not lag.
  void _sampleCommitLag(AnalyzedAudio a) {
    if (!_leadAutoEnabled ||
        a.beatClockState != BeatConfidence.locked ||
        a.bpm <= 0) {
      return;
    }
    final beatMs = 60000.0 / a.bpm;
    var p = a.beatPhase % 1.0;
    if (p < 0) p += 1.0;
    // Fold to (−0.5, 0.5]: negative = committed before the grid beat.
    final offMs = (p <= 0.5 ? p : p - 1.0) * beatMs;
    _adaptiveLead.addLagSample(offMs + effectiveFireLeadMs);
  }

  /// Brightness-only beat pulse: a chain FIRE whose colour swap is withheld by
  /// the stride. The VSM still peaks so every beat is FELT, but the palette
  /// holds — this is what turns "colour chaos on every beat" into the industry
  /// pulse-per-beat / colour-per-phrase hierarchy. Deliberately does NOT touch
  /// _lastColorSwapMs, cadence, logSwap or the swap telemetry: pulses are not
  /// swaps, and routing them through logSwap would blind the drought metric.
  void _commitUnifiedPulse(int nowMs, AnalyzedAudio a) {
    _vsm.trigger(1.0);
    onBeatPulse?.call();
  }

  /// Commit a colour swap from the textural-novelty path. Identical bookkeeping
  /// to [_commitUnifiedSwap] so cadence, telemetry and the render wake behave
  /// the same; only the decision source (timbral boundary, no beat) differs.
  /// Path tag 'tx' = a real timbral-novelty boundary; 'txm' = a max-hold
  /// timeout (blind anti-freeze swap) — kept distinct so the B3 A/B can see
  /// whether textural is finding segment edges or just timing out.
  void _commitTexturalSwap(int nowMs, AnalyzedAudio a,
      {bool maxHoldForced = false}) {
    _lastColorSwapMs = nowMs;
    _beatsSinceColorSwap = 0;
    _showingA = !_showingA;
    onRotation?.call(nowMs);
    _vsm.trigger(1.0);
    _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
    _mainBeatGate.record(nowMs);
    BetaTelemetryService.onColorSwap();
    BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
    _recordSpacing(nowMs);
    _logPath(maxHoldForced ? 'txm' : 'tx');
    _logPhase(a);
  }

  /// Commit a colour swap from the global never-freeze watchdog. Same
  /// bookkeeping as [_commitUnifiedSwap] but with a softer VSM peak — it is a
  /// keep-alive, not a beat. Path tag 'wd' so session logs show exactly how
  /// often the safety net (rather than a musical decision) carried the visual.
  void _commitWatchdogSwap(int nowMs, AnalyzedAudio a) {
    _lastColorSwapMs = nowMs;
    _beatsSinceColorSwap = 0;
    _showingA = !_showingA;
    onRotation?.call(nowMs);
    _vsm.trigger(0.6);
    _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
    _mainBeatGate.record(nowMs);
    BetaTelemetryService.onColorSwap();
    BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
    _recordSpacing(nowMs);
    _logPath('wd');
    _logPhase(a);
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    // Follower mode (group client): the colour is driven solely by the host's
    // swap state via applyHostSwap(). Running the local decision gauntlet here
    // would make the client swap on its own timing and desync from the host.
    if (followerMode) return;

    // ── Global never-freeze watchdog ─────────────────────────────────────────
    // Absolute guarantee across ALL regimes (incl. true silence and startup):
    // no swap for _watchdogMaxHoldMs → one gentle swap now; first analyzed
    // frame of a session swaps immediately so the visual is alive at power-on.
    // Must sit BEFORE the rms floor below — near-silent frames return early
    // there and would otherwise starve the safety net. Seeds the chain's and
    // the textural path's fire clocks so neither double-fires right after.
    // Held-note exemption (2026-07-29): the chain's sustained-weak suspension
    // holds the colour ON PURPOSE through a beat-less passage — a long trumpet
    // note, a vocal, a drone. That is correct behaviour, not a freeze, and
    // interrupting it with a rescue swap is exactly the mid-tone colour change
    // the owner reported. The watchdog exists for when something is BROKEN;
    // while the chain is deliberately holding, let it hold. The moment real
    // beats return the drought clears and normal firing resumes, and the
    // startup case (_lastColorSwapMs <= 0) is never exempt.
    final deliberateHold = _wdRespectHold && _unifiedChain.weakDrought;
    if (_watchdogEnabled &&
        (_lastColorSwapMs <= 0 ||
            (!deliberateHold &&
                nowMs - _lastColorSwapMs >= _watchdogMaxHoldMs))) {
      _commitWatchdogSwap(nowMs, a);
      _unifiedChain.notePriorFire(nowMs.toDouble());
      _texturalNovelty.notePriorFire(nowMs.toDouble());
      return;
    }

    // Adaptive silence gate (deploy-polish 2026-07-03): noise-floor-relative
    // instead of the fixed 0.005 so distant/quiet playback (rms 0.003–0.008
    // at ~1m) still animates. Must stay BELOW the watchdog block above
    // (never-freeze invariant). se_rms_gate_enabled=0 → legacy threshold.
    final rmsGateOpen = _rmsGate.update(a.raw.rms, nowMs.toDouble());
    if (_rmsGateEnabled ? !rmsGateOpen : a.raw.rms < 0.005) return;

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
      _freeRunNextMs = 0.0; // drop the coast schedule; reseed on next lock
      // v1.0.8 escape: clear rhythm-lock counters so the countdown
      // disengages immediately when BeatClock loses lock. Prevents
      // "zatikanje": stale lock holding the visual across a tempo change.
      _consecutiveLockedBeats     = 0;
      _predictedBeatsWithoutOnset = 0;
      _lowConfBeatStreak          = 0;
      _beatsSinceSwap             = 0;
      // Phase guard: a parked swap from the lost grid is meaningless now.
      _pgPending = false;
    }
    _prevBeatClockState = a.beatClockState;

    // ── Grid-vs-music offset telemetry (anticipation phase 1) ────────────────
    // On each gated-onset rising edge while locked, measure where the REAL
    // musical onset sits relative to the internal grid. Positive = onset before
    // the next grid beat (grid late vs music), negative = onset just after a
    // grid beat (grid early). Aggregated per beat_sample as 'goff' — this is
    // the number that answers "beats feel late" objectively.
    // The same samples also feed the closed-loop lead adapter, so the goff
    // measurement must run even when no telemetry hook is attached.
    final bool onsetEdge = a.gatedOnset >= 0.5 && _prevGatedOnset < 0.5;
    _prevGatedOnset = a.gatedOnset;
    final bool gridTrusted =
        a.beatClockState != BeatConfidence.searching && a.bpm > 0;
    // Note density feeds the colour stride. Only measured on a tempo we trust —
    // a searching grid has no beat length to normalise against.
    if (gridTrusted) {
      if (onsetEdge) _densityCadence.onOnset();
      _densityCadence.update(
        nowMs: nowMs.toDouble(),
        beatMs: 60000.0 / a.bpm,
      );
    } else {
      _densityCadence.reset();
    }
    if (gridTrusted) {
      final beatMs = 60000.0 / a.bpm;
      // Where in the attack the offset is sampled decides whether the lead loop
      // sees the music or the detector threshold — see OnsetPeakGoff. Exactly
      // one of the two paths yields a sample per onset event.
      final peakToNext = _peakGoff.onFrame(
        onset: a.gatedOnset,
        msToNextBeat: a.msToNextBeat,
        nowMs: nowMs.toDouble(),
        beatMs: beatMs,
      );
      final double? toNext = _peakGoff.enabled
          ? peakToNext
          : (onsetEdge && a.msToNextBeat > 0 ? a.msToNextBeat : null);
      if (toNext != null) {
        final offset = toNext <= beatMs / 2 ? toNext : -(beatMs - toNext);
        // Freeze the local lead loop while the host drives it — otherwise the
        // EMA keeps chasing a target the chain is not using, and the moment the
        // group ends the visual would jump to a lead learned under someone
        // else's timing. GridPhaseBias still gets every sample: the grid is
        // local physics, only the LEAD is delegated.
        if (!sharedLeadActive) _adaptiveLead.addSample(offset, beatMs: beatMs);
        onGridOffset?.call(offset);
      }
    } else {
      _peakGoff.reset();
    }

    // v1.1.0 Phase 2 predict-correct gate.  Ingests BPM + onset edges and
    // decides — using TempoLock + BeatPhasePredictor — when a "clean" tick
    // fires.  Telemetry records every tick; the tick is additionally used
    // below as the v2 grid rescue path while BeatClock is drifting (see the
    // block after LGDP).  Cheap: one EMA-style update + one int compare.
    final v2Tick = _v2Gate.onFrame(a, nowMs);
    if (v2Tick != null) {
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
    // Presence telemetry is reported by the effect-independent instance in
    // visualizer_screen (v1.2.7 showed presence_avg=0 on non-swap styles
    // because only SwapEffect reported) — do NOT re-add the sample call here
    // or window means get double-counted while SwapEffect is active.
    _evidence.update(a, nowMs, dtMsAudio);

    // ── Immediate wake swap (startup / silence-resume) ──────────────────────
    // The instant audio is present after silence — or on the very first frame
    // of a session (no swap yet) — flip once now so the visual reacts without
    // waiting for a tempo lock or the textural min-hold. This ports the legacy
    // silence→music wake swap, which sits after the unified return and so never
    // ran with the chain on; it is what removes the "dead first seconds" at
    // startup. The anti-strobe floor still applies, and we seed the chain's
    // fire clock + reset textural so neither double-fires right after.
    if ((_wasSilent || _lastColorSwapMs <= 0) && !_evidence.isSilent) {
      final gapOk = _lastColorSwapMs <= 0 ||
          (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs;
      if (gapOk) {
        _commitUnifiedSwap(nowMs, a);
        _unifiedChain.notePriorFire(nowMs.toDouble());
        // The colour just moved outside the cadence — restart the bar phase
        // here so the metronome continues from this swap instead of firing
        // again on its own next beat.
        _metronome.notePhaseAnchor();
      }
      _wasSilent = false;
      _texturalNovelty.reset();
      return;
    }

    // ── Textural novelty (beat-less effect timing) ──────────────────────────
    // Governs ONLY the regime the beat path cannot: BeatClock searching with
    // audio present (ambient / drone / slow acoustic). There it derives the
    // segment length from timbral change and is the sole swap authority,
    // subsuming the freeze-escape timer. When the beat path IS authoritative
    // (locked) it resets and yields to the unified chain / legacy gauntlet, so
    // flag-off behaviour is byte-identical and there is no overlap.
    if (_texturalNoveltyEnabled) {
      // The beat chain is only a real authority when it can actually FIRE:
      // BeatClock past searching AND bpm confidence above its RESET floor.
      // Below that floor the chain holds with no schedule — routing that
      // regime here closes the "drifting + low conf = nobody fires" hole.
      // The bpmConf compare is debounced by RegimeHysteresis (no-op passthrough
      // unless rgm_hyst_enabled). bpm <= 0 feeds conf 0 so "no tempo" counts
      // as low-confidence evidence rather than freezing the streak.
      final confSideChain = !_beatlessLowConfEnabled ||
          _regimeHysteresis.update(
            bpmConf: a.bpm > 0 ? a.bpmConfidence : 0.0,
            threshold: kChainResetBpmConf,
            nowMs: nowMs.toDouble(),
          );
      final chainCanFire =
          a.beatClockState != BeatConfidence.searching && confSideChain;
      final beatless = !chainCanFire && !_evidence.isSilent;
      if (beatless) {
        // Fresh takeover (or re-entry after flapping): measure the hold
        // windows from the LAST ACTUAL swap, not from regime entry — the
        // regime-entry arm was what guaranteed a >=min-hold freeze at every
        // mid-song lock loss.
        if (_texturalNovelty.isFresh && _lastColorSwapMs > 0) {
          _texturalNovelty.notePriorFire(_lastColorSwapMs.toDouble());
        }
        final tr = _texturalNovelty.step(
          bands: a.raw.bands,
          spectralCentroid: a.raw.spectralCentroid,
          nowMs: nowMs.toDouble(),
          isSilent: false,
        );
        _wasSilent = _evidence.isSilent;
        if (tr.decision == TexturalDecision.fire) {
          _commitTexturalSwap(nowMs, a, maxHoldForced: tr.maxHoldForced);
        } else if (_energyPulseEnabled &&
            a.gatedOnset >= 0.5 &&
            _prevBeatlessOnset < 0.5 &&
            nowMs - _lastEnergyPulseMs >= _energyPulseMinGapMs) {
          // Between novelty boundaries the beatless regime used to hold a
          // static colour for seconds — pulse the brightness on musical
          // energy so the screen stays alive without any colour authority.
          _lastEnergyPulseMs = nowMs;
          _vsm.trigger(0.7);
          onBeatPulse?.call();
        }
        _prevBeatlessOnset = a.gatedOnset;
        return;
      }
      // Beat path is authoritative (or silent) → drop any stale segment state
      // so the next beat-less stretch compares fresh, and fall through.
      _texturalNovelty.reset();
      _prevBeatlessOnset = 0.0;
    }

    // ── Unified beat chain (emission redesign) ──────────────────────────────
    // When the dark-launch flag is on, ONE causal FIRE/COAST/RESET gate is the
    // sole swap authority: it consumes the already-trustworthy lock (bpm /
    // msToNextBeat / clarity / gridTrust) and the legacy 8-path gauntlet below
    // is skipped entirely. FIRE → swap, COAST/RESET → hold the current colour
    // ("raje nič kot off-beat"). Evidence + lock-state housekeeping above still
    // runs so flag-off behaviour is byte-identical.
    if (_unifiedChainEnabled) {
      // Parked phase-guard swap: commit on the first grid edge (or on expiry —
      // never-freeze). Lock loss drops the stale intent: the textural regime
      // owns searching and a parked mid-song colour flip from the old grid
      // would land at a meaningless time.
      if (_pgPending) {
        if (a.beatClockState == BeatConfidence.searching) {
          _pgPending = false;
        } else {
          final beatMs = a.bpm > 0 ? 60000.0 / a.bpm : 500.0;
          final due = phaseGuardCommitDue(
            isBeat: a.isBeat,
            phase: _beatAlignmentPhase(a),
            prox: _phaseGuardProx,
            nowMs: nowMs.toDouble(),
            pendingSinceMs: _pgPendingSinceMs.toDouble(),
            beatMs: beatMs,
            expiryBeats: _phaseGuardExpiryBeats,
          );
          final absOk = nowMs - _lastColorSwapMs >= _absoluteMinSwapGapMs;
          if (due && absOk) {
            _pgPending = false;
            _commitUnifiedSwap(nowMs, a, forced: _pgPendingForced);
            _unifiedChain.notePriorFire(nowMs.toDouble());
            _wasSilent = _evidence.isSilent;
            return;
          }
        }
      }
      final r = _unifiedChain.step(
        nowMs: nowMs.toDouble(),
        bpm: a.bpm,
        bpmConf: a.bpmConfidence,
        msToNextBeat: a.msToNextBeat,
        locked: a.beatClockState != BeatConfidence.searching,
        clarity: a.clarity,
        gridTrust: a.gridTrust,
        isSilent: _evidence.isSilent,
        absoluteMinGapMs: _absoluteMinSwapGapMs.toDouble(),
        // Group coherence: adopt the host's lead within ±maxDev of our own
        // (no-op returning the local lead whenever no host lead is installed).
        fireLeadMs: _sharedLeadEnabled
            ? sharedFireLead(
                localLeadMs: effectiveFireLeadMs,
                hostLeadMs: _hostFireLeadMs,
                maxDeviationMs: _sharedLeadMaxDevMs,
              )
            : effectiveFireLeadMs,
        weakGraceBeats: _weakGraceBeats,
        sustainedGraceBeats: _sustainedGraceBeats,
        onsetRefreshFrac: _onsetRefreshFrac,
        forcedGraceBeats: _forcedGraceBeats,
        liveOnset: _liveOnsetReal ? onsetEdge : a.isBeat,
        anchorForcedToGrid: _ucmGridAnchor,
        onGridEvidence: _onGridEvidence,
        fireClarity:
            kChainFireClarity * (1.0 - _dgiFireRelief * a.degradationIndex),
      );
      _wasSilent = _evidence.isSilent;

      // Metronomic cadence: count the grid tick whether or not the chain shows
      // it, then let the metronome — not the evidence — decide the colour.
      _cmDropPending = _cmDropPending || a.isDropEdge;
      var cmSwap = false;
      if (r.due) {
        cmSwap = _metronome.onTick(
          nowMs: nowMs.toDouble(),
          bpm: a.bpm,
          locked: a.beatClockState == BeatConfidence.locked,
          bpmConf: a.bpmConfidence,
          isDownbeat: a.isDownbeat,
          breakdown: a.musicalSection == MusicalSection.breakSection,
          dropEdge: _cmDropPending,
        );
        if (_metronome.active) _cmDropPending = false;
      }
      if (_metronome.active) {
        if (cmSwap) {
          // The metronome owns the RATE, not the instant: its tick is the
          // chain's lead-shifted `due`, which can land far from the grid edge
          // when the grid re-phases. Sessions 3dfdf2f2 / 7df10429 (1.4.9)
          // committed 97 % of colours on this path and never reached the
          // mid-beat guard below, so blocks.pg was 0 while 27 % of swaps sat
          // in the middle half of the beat and 44 % landed >60 ms late.
          if (phaseGuardDefers(
            enabled: _phaseGuardEnabled,
            locked: a.beatClockState == BeatConfidence.locked,
            isBeat: a.isBeat,
            phase: _beatAlignmentPhase(a),
            prox: _phaseGuardProx,
          )) {
            _pgPending = true;
            _pgPendingSinceMs = nowMs;
            _pgPendingForced = r.forced;
            _logBlock('pg');
            _commitUnifiedPulse(nowMs, a);
          } else {
            _commitUnifiedSwap(nowMs, a, path: 'cm');
          }
        } else if (r.decision == BeatChainDecision.fire) {
          _commitUnifiedPulse(nowMs, a);
        }
        return;
      }

      if (r.decision == BeatChainDecision.fire) {
        // Pulse/colour hierarchy: every FIRE pulses the brightness; the colour
        // swaps when both the stride and the tempo-relative min-gap agree.
        // The watchdog stays the colour-liveness floor (stride 1 → colour at
        // most one beat interval apart, far under the 7 s max-hold).
        _beatsSinceColorSwap++;
        // Fold the colour cadence when the locked tempo is too fast for a
        // colour-per-fire read — including a double-tempo octave lock (192
        // for 96 → beatMs ~312 < fold 380 → colour every 2nd fire = the true
        // musical beat). Brightness still pulses on every withheld fire.
        final foldStride =
            (_foldLockedOnly && a.beatClockState != BeatConfidence.locked)
                ? 1
                : colorFoldStride(bpm: a.bpm, foldMinMs: _colorFoldMinMs);
        final baseStride = _colorStrideEnabled ? _colorStrideBeats : 1;
        final densityStride = _densityCadence.stride;
        var effStride = foldStride > baseStride ? foldStride : baseStride;
        if (densityStride > effStride) effStride = densityStride;
        // Bar-anchored cadence (dark launch): when locked, swap on a downbeat-
        // anchored grid (min every-other-beat) so the colour rides a regular
        // subdivision instead of the random 1-or-2-beat gaps the evidence-first
        // FIRE pattern produces. Reverts to the plain fire-count stride when off
        // or unlocked. Evidence-first is preserved — only fired beats reach here.
        final strideOk =
            (_colorAnchorDownbeat && a.beatClockState == BeatConfidence.locked)
                ? anchoredStrideAllows(
                    beatInBar: a.beatInBar,
                    beatsPerBar: a.beatsPerBar,
                    desiredStride: effStride,
                    firesSinceSwap: _beatsSinceColorSwap,
                    minStride: anchorMinStrideFor(a.bpm),
                  )
                : _beatsSinceColorSwap >= effStride;
        final gapOk = !_colorMinGapEnabled ||
            colorSwapAllowed(
              nowMs: nowMs.toDouble(),
              lastColorSwapMs: _lastColorSwapMs.toDouble(),
              bpm: a.bpm,
              minGapFrac: _colorMinGapFrac,
            );
        if (strideOk && gapOk) {
          // ucm→pulse demotion (se_ucm_pulse_only, dark launch OFF): a FIRE
          // that is only grid-forced (weak live evidence, would log 'ucm')
          // pulses the brightness but holds the colour — "raje nič kot
          // off-beat" for the palette. The rescue bound below guarantees a
          // colour swap after _ucmMaxHoldFires forced fires, so quiet-but-real
          // music can never freeze the palette (watchdog stays the 7 s floor).
          if (ucmDemotesToPulse(
            enabled: _ucmPulseOnly,
            forced: r.forced,
            firesSinceColorSwap: _beatsSinceColorSwap,
            maxHoldFires: _ucmMaxHoldFires,
          )) {
            _logBlock('up');
            _commitUnifiedPulse(nowMs, a);
          } else
          // Mid-beat phase guard: a FIRE whose grid phase sits mid-beat keeps
          // the brightness pulse but parks the colour swap for the next edge.
          if (phaseGuardDefers(
            enabled: _phaseGuardEnabled,
            locked: a.beatClockState == BeatConfidence.locked,
            isBeat: a.isBeat,
            phase: _beatAlignmentPhase(a),
            prox: _phaseGuardProx,
          )) {
            _pgPending = true;
            _pgPendingSinceMs = nowMs;
            _pgPendingForced = r.forced;
            _logBlock('pg');
            _commitUnifiedPulse(nowMs, a);
          } else {
            _commitUnifiedSwap(nowMs, a, forced: r.forced);
          }
        } else {
          _commitUnifiedPulse(nowMs, a);
        }
      }
      return;
    }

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

    final osfThresh = _dtnEnabled ? a.osfTrigger : _strongOsfThresh;
    final subBassThresh = _dtnEnabled ? a.subBassTrigger : _strongSubBassThresh;
    final strongAbsolute = osf > osfThresh &&
        a.bpmConfidence > _strongConfThresh &&
        subBass > subBassThresh;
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
      // Musical stride for the beat P1 fires for — the *next* beat — so the
      // predictive path skips the same beats the reactive LGDP path would.
      // Without this, P1 fired every beat (ignoring stride) and only LGDP
      // throttled, so the visible rate flipped between paths.  Evaluated on the
      // next beat's bar position = (beatInBar + 1) mod beatsPerBar.
      final p1Stride = _strideEnabled ? _musicalStride(_bpm) : 1;
      final nextBeatInBar = a.beatsPerBar > 0
          ? (a.beatInBar + 1) % a.beatsPerBar
          : -1;
      final p1StrideAllows = _strideSwapsBeat(nextBeatInBar, p1Stride);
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
          p1StrideAllows &&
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
        BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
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

    // ── Locked Grid Direct Path (LGDP) ────────────────────────────────────────
    // When BeatClock is LOCKED, the grid drives the swap directly.  This sits
    // AFTER P0 (force) and P1 (pre-schedule) — those already returned for strong
    // beats and predicted-ahead beats — so LGDP catches the on-time PLL edge and
    // the flywheel cover for a missed PLL beat, the two cases the old gauntlet
    // kept dropping at clear tempo.  Guards kept (only these):
    //   • not silent           — never a metronome over true silence
    //   • on-beat phase         — reject off-beat impostors (backbeat/snare
    //                             jitter tripping isBeat); a flywheel fallback
    //                             already verified PLL-phase agreement upstream
    //   • absolute min gap 250  — WCAG 2.3.1 anti-strobe floor; also de-dups a
    //                             beatEdge that lands right after a P1 pre-fire
    // VSM is driven at full peak for a real edge so min-hold / decay can never
    // silently swallow a grid beat (the "stuck / lag" symptom); a flywheel-only
    // cover uses a softer peak so predicted fills don't read as loud as kicks.
    //
    // Musical stride: on fast tempos we swap on every Nth grid beat (anchored
    // to the downbeat) rather than every beat, so the colour rate stays
    // comfortable instead of flickering.  _beatsSinceSwap counts grid beats
    // since the last swap (reset to 0 below and in every other swap path);
    // the downbeat clause re-anchors the pattern to the bar so a missed beat
    // self-heals onto "1" rather than drifting onto an off-beat.
    // Bar-anchored stride (same decision P1 uses), evaluated on THIS beat's bar
    // position so the reactive fallback skips exactly the beats P1 would skip.
    // `_strideAnchorDownbeat` keeps the downbeat as a guaranteed swap when on.
    final bool strideAllows;
    if (_minGapEnabled) {
      // Perceptual rate limit: never drop a beat by bar position — only suppress
      // a swap that would land sooner than _minGapMs after the previous one.
      // _musicalStride is still called when stride is on so its internal
      // hysteresis state stays warm for the legacy (dark-launch) path.
      if (_strideEnabled) _musicalStride(_bpm);
      // Grid-quantised floor: when a tempo grid exists, derive the gap from the
      // beat interval and quantise to whole beats so the cadence is regular and
      // jitter-immune. Octave-high tempos fold to half-time instead of dropping
      // beats at random; the 0.40-beat margin absorbs detection jitter. Searching
      // keeps the flat perceptual gap (no reliable grid).
      final double effMinGapMs;
      if (_gridQuantEnabled &&
          _bpm > 0 &&
          a.beatClockState != BeatConfidence.searching) {
        final double beatMs = 60000.0 / _bpm;
        final int n = max(1, (_gridQuantMinMs / beatMs).ceil());
        effMinGapMs = max(
          _absoluteMinSwapGapMs.toDouble(),
          beatMs * (n - _gridQuantMargin),
        );
      } else {
        effMinGapMs = _minGapMs;
      }
      strideAllows = minGapAllowsSwap(
        nowMs: nowMs.toDouble(),
        lastSwapMs: _lastColorSwapMs.toDouble(),
        minGapMs: effMinGapMs,
      );
    } else {
      final swapStride = _strideEnabled ? _musicalStride(_bpm) : 1;
      strideAllows =
          (_strideAnchorDownbeat && a.isDownbeat) ||
          _strideSwapsBeat(a.beatInBar, swapStride);
    }
    if (_lockedGridDrives &&
        a.beatClockState == BeatConfidence.locked &&
        (beatEdge || flywheelFallback) &&
        strideAllows &&
        !_evidence.isSilent &&
        (!_strictOnBeat || _onBeatPhase(a.beatPhase) || flywheelFallback) &&
        (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs) {
      _lastColorSwapMs = nowMs;
      _frozenMs = 0;
      _showingA = !_showingA;
      onRotation?.call(nowMs);
      // Mark this beat handled so a later P1 cannot re-fire it; do NOT bump
      // _beatIndex itself — the rising-edge increment above already did that
      // for a real beatEdge.
      _lastScheduledBeatIndex = _beatIndex;
      _vsm.trigger(beatEdge ? 1.0 : 0.7);
      _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
      _mainBeatGate.record(nowMs);
      _twinDetector.recordBeat(
        osfPeak: a.raw.nativeOsf ?? 0.0,
        nowMs: nowMs,
        isDownbeat: a.isDownbeat,
      );
      if (beatEdge) {
        BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
      }
      BetaTelemetryService.onColorSwap();
      _recordSpacing(nowMs);
      _beatsSinceSwap = 0;
      _logPath(beatEdge ? 'lg' : 'lf');
      _logPhase(a);
      return;
    }

    // ── v2 grid rescue path ───────────────────────────────────────────────────
    // Fires ONLY while BeatClock is DRIFTING — the exact window where LGDP is
    // off and the gauntlet used to drop beats on steady music.  The predict-
    // correct scheduler (TempoLock + BeatPhasePredictor) keeps emitting equal-
    // spaced, onset-corrected ticks through short confidence dips, so its tick
    // carries the visual until BeatClock re-locks.  Guards mirror LGDP:
    // silence veto, audible evidence, musical stride, WCAG floor — plus a
    // half-beat de-dup so a P0/P1/LGDP swap on the same beat cannot double-fire.
    // Searching is excluded: the gate is reset on lock-loss (see above), so a
    // stale grid can never metronome across a song change.
    if (_v2RescueEnabled &&
        v2Tick != null &&
        a.beatClockState == BeatConfidence.drifting &&
        _v2Gate.isLocked &&
        !_evidence.isSilent &&
        evidencePresent &&
        strideAllows &&
        _v2Gate.bpm > 0 &&
        (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs &&
        (nowMs - _lastColorSwapMs) >= (60000.0 / _v2Gate.bpm) * 0.5) {
      _lastColorSwapMs = nowMs;
      _frozenMs = 0;
      _showingA = !_showingA;
      onRotation?.call(nowMs);
      _lastScheduledBeatIndex = _beatIndex;
      // Softer peak than a real edge — these are predicted fills, not kicks.
      _vsm.trigger(0.7);
      _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
      _mainBeatGate.record(nowMs);
      BetaTelemetryService.onColorSwap();
      _recordSpacing(nowMs);
      _beatsSinceSwap = 0;
      _logPath('v2');
      _logPhase(a);
      return;
    }

    // ── Locked free-run predictive coast (never-freeze) ───────────────────────
    // Safety net: when BeatClock is LOCKED but every primary path above declined
    // (sparse native PLL + phase-veto'd flywheel), emit on the predicted grid so
    // the cadence coasts through the onset gap instead of freezing until the
    // late, off-grid freeze-escape. Phase comes from BeatClock's msToNextBeat
    // (authoritative) and is coasted by the beat period when no fresh prediction
    // arrives. The shared grid-quant gap de-dups this against the primary paths,
    // so it stays dormant while they drive and only fills genuine misses. HOLDS
    // in true silence so it never metronomes over a quiet passage.
    if (_lockedFreeRunEnabled &&
        a.beatClockState == BeatConfidence.locked &&
        _bpm > 0 &&
        !_evidence.isSilent) {
      final double beatMs = 60000.0 / _bpm;
      final int n = max(1, (_gridQuantMinMs / beatMs).ceil());
      final double effGap = max(
        _absoluteMinSwapGapMs.toDouble(),
        beatMs * (n - _gridQuantMargin),
      );
      final double stepMs = beatMs * n;
      // Phase-lock the coast schedule to BeatClock when a fresh prediction is
      // available; seed it on first use and resync after a long gap.
      final double msToNext = a.msToNextBeat.toDouble();
      if (msToNext.isFinite && msToNext > 0) {
        final double predNext = nowMs + msToNext;
        if (_freeRunNextMs <= 0 ||
            (nowMs - _freeRunNextMs) > stepMs * _freeRunMaxCoastBeats) {
          _freeRunNextMs = predNext; // seed / resync
        } else if ((predNext - _freeRunNextMs).abs() < beatMs * 0.5) {
          _freeRunNextMs = predNext; // gentle phase correction toward the PLL
        }
      } else if (_freeRunNextMs <= 0) {
        _freeRunNextMs = nowMs + stepMs; // no prediction yet — coast
      }
      if (freeRunDue(
        nowMs: nowMs.toDouble(),
        nextMs: _freeRunNextMs,
        toleranceMs: _freeRunToleranceMs,
      )) {
        final bool gapOk = (nowMs - _lastColorSwapMs) >= effGap &&
            (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs;
        // Always advance past now so a missed window can't re-fire repeatedly.
        _freeRunNextMs = freeRunAdvance(
          nowMs: nowMs.toDouble(),
          nextMs: _freeRunNextMs,
          stepMs: stepMs,
          maxCoastSteps: _freeRunMaxCoastBeats,
        );
        if (gapOk) {
          _lastColorSwapMs = nowMs;
          _frozenMs = 0;
          _showingA = !_showingA;
          onRotation?.call(nowMs);
          _lastScheduledBeatIndex = _beatIndex;
          _vsm.trigger(0.7); // predicted fill — softer than a real edge
          _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
          _mainBeatGate.record(nowMs);
          BetaTelemetryService.onColorSwap();
          _recordSpacing(nowMs);
          _beatsSinceSwap = 0;
          _logPath('fr');
          _logPhase(a);
          return;
        }
      }
    }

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
    // Hard cap below one beat whenever a beat grid exists: stacked dampers
    // (presence × fps × spacing × confidence) could push 0.78 × interval past
    // a full beat interval, silently dropping every other beat while drifting —
    // the "works fine, then skips the same beats for a few seconds" symptom.
    // 0.92 leaves damping headroom but guarantees the gap can never swallow a
    // whole beat. Searching (no grid) keeps the wide 1800 ms cap.
    final gapCapMs = a.beatClockState == BeatConfidence.searching
        ? 1800.0
        : max(gapFloorMs, min(1800.0, beatIntervalMs * 0.92));
    _dynamicMinGap =
        (beatIntervalMs * _beatGapMultiplier * (1.0 - subBassBoost * _kickBoostMax)
                * presenceDamp * fpsDamp * spacingDamp * confidenceDamp)
            .clamp(gapFloorMs, gapCapMs)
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
    //
    // When the locked-grid direct path (LGDP) is active it OWNS every locked
    // beat swap (including its musical stride), and has already returned for
    // any beat it fired.  If we reach here while locked, LGDP deliberately
    // strided this beat out — so the gauntlet beat path must NOT fire it, or
    // the stride (anti-flicker) would be defeated.  The pulse path below stays
    // live as the masked-rescue / freeze-escape safety net.
    final lockedGridActive =
        _lockedGridDrives && a.beatClockState == BeatConfidence.locked;
    final wantsBeatSwap = !lockedGridActive &&
        (beatEdge || flywheelFallback) &&
        elapsedMs >= _dynamicMinGap;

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
    final bool freezeEscapeTimedOut = _frozenMs >= _freezeEscapeMs;
    // Gate the rescue on weak grid evidence so genuinely beat-less ambient
    // HOLDs instead of pulsing. freezeEscapeHard (below) stays ungated.
    // Grid evidence = instantaneous clarity OR gridTrust (stays high ~6s after
    // a real lock, decays to 0 in true silence). Without the gridTrust term a
    // brief mid-song clarity dip below the floor blocks the normal 1.2 s rescue,
    // so the color freezes until the 2.4 s hard escape ("stuck for a few seconds
    // then continues"). gridTrust bridges those dips while still holding through
    // genuine ambient, where both signals have decayed.
    final freezeEscapeActive = freezeEscapeTimedOut &&
        (!_freezeEscapeGated ||
            a.clarity >= _freezeEscapeClarityMin ||
            a.gridTrust >= _freezeEscapeClarityMin);
    // Persistent freeze: only this breaks Step D off-beat discipline. A normal
    // freeze-escape still honors the phase gate so the rescue lands on-grid.
    final freezeEscapeHard = _frozenMs >= (_freezeEscapeMs * _freezeHardMult);
    // Unconditional anti-stuck: a persistent hard freeze forces one swap past
    // every gate (warmupBlock, cadence, main-beat, twin, off-beat, VSM). Without
    // it a loud-but-ambiguous passage can freeze the screen for seconds because
    // freezeEscapeActive (gated on clarity) is the only key the lower gates honor.
    final hardForce = _freezeHardForceEnabled && freezeEscapeHard;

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

    // Record freeze escape trigger before the swap gate. Fire once per episode
    // (rising edge) — not every frame the condition holds — so the counter
    // reflects discrete escape events instead of frames-in-escape-state.
    // Count both the gated escape and the unconditional hard force so the
    // freeze_escapes metric no longer under-reports (it previously ignored the
    // hard path entirely, reading 0 even while the screen was visibly frozen).
    final escapeFiring = freezeEscapeActive || hardForce;
    if (escapeFiring && !_freezeEscapeWasActive) {
      BetaTelemetryService.onFreezeEscape();
    }
    _freezeEscapeWasActive = escapeFiring;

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
        _logHold(a);
      } else if (predictiveDefer) {
        _logBlock('def');
      } else if (nowMs - _lastColorSwapMs < _dynamicMinGap) {
        // Defensive: gap is enforced inside wantsBeatSwap/wantsPulseSwap so
        // this branch should rarely fire, but if it does we want to see it.
        _logBlock('gap');
      }
    }

    if ((wantsBeatSwap || allowedPulseSwap || hardForce) &&
        (phaseAllowsPulse || hardForce) &&
        (cadenceAllowsSwap || hardForce) &&
        (mainBeatAllowsSwap || hardForce) &&
        (twinAllowsSide || hardForce) &&
        (countdownAllows || hardForce) &&
        (strictBeatOk || hardForce) &&
        (!predictiveDefer || hardForce) &&
        (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs &&
        (_vsm.trigger(vsmPeak) || hardForce)) {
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
    // Per-beat brightness pulse: every chain FIRE triggers the VSM; rendering
    // its intensity here is what makes pulse-without-colour-swap visible at
    // all (previously the intensity was advanced but discarded, so brightness
    // pulses did nothing on screen).
    final pulse = _vsm.advance(deltaTimeMs);
    final base = _showingA ? a : b;
    final gain = pulseGainAt(_bpmConfidence);
    if (pulse > 0.01 && gain > 0) {
      final boost = pulse * gain;
      _fillPaint.color = _pulseSaturate
          ? ColorSafety.brightenPreservingSaturation(base, boost)
          : Color.lerp(base, const Color(0xFFFFFFFF), boost)!;
    } else {
      _fillPaint.color = base;
    }
    c.drawRect(Offset.zero & s, _fillPaint);
  }

  @override
  void reset() {
    _showingA = true;
    _smoothSubBass = 0.0;
    _recentSubBassAvg = 0.0;
    _beatHeld = false;
    _lastColorSwapMs = 0;
    _beatsSinceColorSwap = 0;
    _prevGatedOnset = 0.0;
    _densityCadence.reset();
    _peakGoff.reset();
    _adaptiveLead.reset();
    _hostFireLeadMs = null;
    _lastEnergyPulseMs = 0;
    _prevBeatlessOnset = 0.0;
    _dynamicMinGap = 350;
    _bpm = 0.0;
    _bpmConfidence = 0.0;
    _frozenMs = 0;
    _lastKickSwapMs = 0;
    _pgPending = false;
    _pgPendingSinceMs = 0;
    _pgPendingForced = false;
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
    _regimeHysteresis.reset();
    _mainBeatGate.reset();
    _twinDetector.reset();
    _driftMonitor.reset();
    _v2Gate.reset();
    _predictedNextBeatMs = 0;
    _freeRunNextMs = 0.0;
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
//         reads as a calm pulse, not a busy sonar.
//         Every ring carries the character of its own beat: strength
//         (env + perceptual beat intensity) sets its travel distance,
//         speed profile, brightness, lifetime and width, spectrum
//         sets its thickness, downbeats accent, drops shockwave —
//         so no two rings look alike unless the music repeats. All
//         variation is deterministic from the audio (never random):
//         phones in a group hear the same music and vary in unison.
//         Two remote knobs shape it globally: speed and thickness.
// ──────────────────────────────────────────────────────────────

class _PulseWave {
  final int startMs;
  final double intensity; // 0.3–1.0
  final int lifetimeMs;   // captured at spawn — fixed, so the ring runs its
                          // full journey at a constant speed independent of any
                          // later BPM changes. Decoupled "fire and forget".
  final double bandScale; // captured thickness multiplier (tempo + spectrum)
  final bool accent;      // bar downbeat — bigger, brighter shockwave
  // Per-ring character (2026-07-10): every value derives deterministically
  // from the sound at this ring's beat, so consecutive rings visibly differ —
  // a soft hi-hat spawns a small decelerating ripple that dissolves
  // mid-screen, a hard kick a fast full-screen wavefront. Deterministic
  // (never random) so a group of phones hearing the same music varies in
  // unison — the crowd stays one organism.
  final double strength;   // 0–1 perceived beat strength at spawn
  final double travelFrac; // fraction of the full exit radius this ring reaches
  final double ease;       // 1.0 = constant velocity, >1 = decelerating ripple
  _PulseWave(this.startMs, this.intensity, this.lifetimeMs, this.bandScale,
      this.accent, this.strength, this.travelFrac, this.ease);
}

class PulseEffectV2 extends VisualizerEffect {
  final List<_PulseWave> _waves = [];
  int _maxWaves = 3; // dynamic — scales with BPM, kept low so it stays calm
  int _lifetimeMs = 800; // ring travel time in ms (scaled by _speed)
  double _impactFlash = 0.0; // brief center bloom on beat
  double _centroid = 0.5;    // smoothed spectral centroid (bass=thick, treble=thin)
  double _subBass  = 0.0;    // smoothed sub-bass energy — kick weight fattens rings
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

  // Own instance on purpose: the fire/echo state is per-effect, so Pulse and
  // Flash can never consume each other's beats. Shared logic, separate state.
  final BeatAnticipator _anticipator = BeatAnticipator();

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _centroidLerp = (cfg['pe_centroid_lerp']  as num?)?.toDouble() ?? _centroidLerp;
    _impactDecayK = (cfg['pe_impact_decay_k'] as num?)?.toDouble() ?? _impactDecayK;
    _speed        = (cfg['pe_speed']     as num?)?.toDouble() ?? _speed;
    _thickness    = (cfg['pe_thickness'] as num?)?.toDouble() ?? _thickness;
    final minHold = (cfg['pe_min_hold_ms'] as num?)?.toInt();
    if (minHold != null) _vsm.setMinHoldMs(minHold);
    _anticipator.applyRemoteConfig(cfg);
  }

  void _spawnWave(int nowMs, double intensity,
      {bool accent = false, bool force = false, double? beatStrength}) {
    // Never cull a ring that is still travelling — that would make it vanish
    // mid-screen and look like a stutter. If we are already at the cap, just
    // skip this beat; the on-screen rings finish their journey naturally.
    // [force] (drop shockwave) may exceed the cap by one — the drop is the
    // musical climax and must never be visually skipped.
    if (!force && _waves.length >= _maxWaves) return;
    if (force && _waves.length > _maxWaves) return;
    // Perceived strength of THIS beat: blend of the VSM intensity (env/RMS
    // level) and the perceptually compressed beat strength. Everything below
    // derives from it, so each ring carries the character of its own hit.
    final strength = accent
        ? 1.0
        : (intensity * 0.4 + (beatStrength ?? intensity) * 0.6).clamp(0.0, 1.0);
    // Thickness is dictated by the sound, captured once at spawn:
    //   • beat length — slow tempo (long gap between beats) → thick, heavy
    //     rings; fast tempo → thin, snappy rings.
    //   • spectral centroid — bass-heavy → thicker; treble-heavy → thinner.
    //   • strength — harder hits → fatter.
    // Lifetime spans _maxWaves beats, so divide back to per-ring beat spacing —
    // otherwise high-energy (multi-ring, long-lifetime) sections would also
    // read as thicker, compounding two unrelated signals.
    final beatSpacingMs = _lifetimeMs / max(_maxWaves, 1);
    final beatLengthFactor = (beatSpacingMs / 600.0).clamp(0.6, 1.6);
    final centroidScale = 1.0 - _centroid * 0.30;
    final bassScale = 1.0 + _subBass * 0.35;
    var bandScale =
        beatLengthFactor * centroidScale * bassScale * (0.75 + strength * 0.5);
    if (accent) bandScale *= 1.4;
    // Travel + motion character:
    //   weak hit   → small ripple: reaches ~55% of the screen, decelerates
    //                (ease-out) and dissolves — energy visibly dissipating.
    //   strong hit → full wavefront: constant velocity past the far corner.
    // Weak ripples also live shorter, so quiet passages stay sparse and the
    // screen never crowds — density self-regulates with the music.
    final travelFrac = 0.55 + strength * 0.57; // 0.55 … 1.12
    final ease = 2.2 - strength * 1.2;         // 2.2 (ripple) … 1.0 (linear)
    final lifeMs =
        (_lifetimeMs * (0.65 + strength * 0.35)).round().clamp(300, 2400);
    _waves.add(_PulseWave(
        nowMs, intensity, lifeMs, bandScale, accent, strength, travelFrac, ease));
    // Pulse's visual-delivery event for telemetry. Without this only
    // SwapEffect fed swap_count, so every Pulse session scored 0/1.2 on the
    // webapp's "Swap activity" dimension with a false "Screen frozen" failure.
    BetaTelemetryService.onColorSwap();
    // Center bloom only on strong hits and downbeats — a bloom on every soft
    // ripple doubled the visual events per beat and read as busy. Soft hits
    // get just their small ring; the bloom stays reserved for moments that
    // deserve emphasis.
    if (accent) {
      _impactFlash = (intensity * 1.25).clamp(0.0, 1.0);
    } else if (strength >= 0.55) {
      _impactFlash = strength;
    }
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

    // Smooth sub-bass — kick-heavy music fattens the rings further.
    if (a.raw.bands.isNotEmpty) {
      _subBass += (a.raw.bands[0] - _subBass) * 0.10;
    }

    // Ring count: section energy decides density (calm 1 → intense 3),
    // capped by device quality so weak devices never overdraw.
    // qualityLevel: 0=safe(max 2), 1=balanced(max 3), 2=high(max 4)
    if (a.bpm > 0 && a.bpmConfidence > 0.2) {
      final maxByQuality = settings.qualityLevel == 0 ? 2
                         : settings.qualityLevel == 1 ? 3
                         : 4;
      final energyRings = switch (a.energyProfile) {
        EnergyProfile.calm     => 1,
        EnergyProfile.moderate => 2,
        EnergyProfile.intense  => 3,
      };
      _maxWaves = energyRings.clamp(1, maxByQuality);
      // Travel time spans [_maxWaves] beats so that many rings coexist evenly
      // spaced — calm music keeps the original one-clean-ring-per-beat look,
      // energetic sections read as a denser, flowing sonar. Louder audio also
      // pushes rings out a touch faster so loudness reads as visible speed.
      final beatMs = 60000 / a.bpm;
      // Buildups accelerate the rings ~18% — rising visual tension that
      // resolves on the drop (mirrors how the music itself builds).
      final buildupBoost =
          a.musicalSection == MusicalSection.buildup ? 1.18 : 1.0;
      final speedFactor =
          _speed * (0.85 + a.energyLevel * 0.30) * buildupBoost;
      _lifetimeMs =
          (beatMs * _maxWaves * 0.92 / speedFactor).round().clamp(360, 2400);
    }

    // Drop shockwave: the transition into a drop is the moment the crowd (and
    // the cameras) react to — fire one oversized, full-intensity accent ring
    // plus a maxed center bloom, bypassing the ring cap so it always shows.
    if (a.isDropEdge) {
      _spawnWave(nowMs, 1.0, accent: true, force: true);
      _impactFlash = 1.0;
    }

    final intensity = (a.normalizedEnv * 0.55 + a.normalizedRms * 0.45).clamp(0.3, 1.0);
    final peakIntensity = a.isFallbackPulse
        ? (intensity * 0.6).clamp(0.2, 0.7)
        : (a.pulseConfidence > 0 ? a.pulseConfidence : intensity).clamp(0.3, 1.0);

    // BPM-aware hold prevents multiple waves spawning from the same beat.
    _vsm.updateBpmHold(a.bpm, a.bpmConfidence);

    // Beat-priority trigger: at high confidence only confirmed beats spawn waves.
    // This prevents a kick + snare + hi-hat from spawning 3 waves per beat.
    //
    // The edge is anticipated (ant_*) so the ring starts travelling ~a lead
    // before the beat lands and READS on-beat after the mic→pixel latency —
    // the same compensation the unified chain gives Basic. Everything below
    // (wave spawning, accent, intensity envelope) is untouched: Pulse keeps
    // its own look, it just stops being a pipeline-latency late.
    final beatEdge = _anticipator.step(
      msToNextBeat: a.msToNextBeat,
      nowMs: nowMs.toDouble(),
      locked: a.beatClockState != BeatConfidence.searching,
      reactiveEdge: beatTrigger(a),
    );
    if (beatEdge && _vsm.trigger(peakIntensity)) {
      // The bar downbeat gets an accented shockwave — thicker and brighter —
      // so the musical structure (every 4th beat) reads visually.
      final isAccent = a.isDownbeat &&
          a.beatClockState != BeatConfidence.searching &&
          a.bpmConfidence >= 0.35;
      _spawnWave(nowMs, _vsm.intensity,
          accent: isAccent,
          beatStrength: a.beatIntensity > 0 ? a.beatIntensity : null);
    }
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
    _vsm.advance(deltaTimeMs);
    _impactFlash *= _expDecay(_impactDecayK, dt);

    // Background — colour A, breathing with the sub-bass. The smoothed bass
    // level (full 0–1 dynamics since band normalization) lifts the background
    // luminance by up to ~6%, so the whole screen surges gently with the
    // groove instead of sitting dead between rings. Continuous modulation of
    // a smoothed signal — no discrete flashes, photosensitivity-safe.
    final breathe = (_subBass * 0.06).clamp(0.0, 0.06);
    _bgPaint.color =
        breathe > 0.005 ? Color.lerp(a, const Color(0xFFFFFFFF), breathe)! : a;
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

    // Full travel distance: just past the far corner. Each ring reaches its
    // own travelFrac share of this (weak ripple ~55% … strong wavefront 112%).
    final exitR = sqrt(s.width * s.width + s.height * s.height) / 2.0 * 1.12;

    _waves.removeWhere((wave) {
      final ageMs = nowMs - wave.startMs;
      final progress = (ageMs / wave.lifetimeMs).clamp(0.0, 1.0);
      if (progress >= 1.0) return true;

      // Per-ring motion: strong hits expand at constant velocity straight past
      // the edge (never stall); weak hits decelerate (ease-out) and stop at
      // their shorter travelFrac — a ripple running out of energy. The long
      // dissolve below makes the stop read as intentional physics, not a
      // stutter.
      // Head start: the ring is born at 6% of the exit radius, not at r=0 —
      // together with the time-based fade-in below it is visible on the very
      // frame of the beat instead of growing out of an invisible point.
      final eased = 1.0 - pow(1.0 - progress, wave.ease).toDouble();
      final r = exitR * (0.06 + eased * (wave.travelFrac - 0.06));

      // Time-based fade-in: full brightness within 60 ms of the beat,
      // independent of ring lifetime. (Progress-based fade-in scaled with
      // lifetime — up to ~290 ms to full visibility on slow songs, which read
      // as the ring arriving late after the beat.) Fade-out window scales
      // with strength: strong full-travel waves stay crisp until the last 18%
      // (they exit the screen anyway); weak ripples dissolve gradually over
      // their final ~40% so their mid-screen stop is a soft vanish.
      final fadeIn = (ageMs / 60.0).clamp(0.0, 1.0);
      final fadeW = 0.18 + (1.0 - wave.strength) * 0.22;
      final fadeOut = ((1.0 - progress) / fadeW).clamp(0.0, 1.0);
      // Brightness spans a wide range so ring hierarchy is legible at a
      // glance: soft ripple ~0.35, hard kick ~0.90, downbeat accent 0.95.
      final peakA = wave.accent ? 0.95 : (0.35 + wave.strength * 0.55);
      final alpha = (fadeIn * fadeOut * peakA).clamp(0.0, 1.0);
      if (alpha < 0.01) return false;

      // Half-width grows slightly as the wave expands (the shockwave broadens
      // as it travels out) — a more dynamic look than a fixed band.
      final half = (bandUnit * wave.bandScale * (0.8 + progress * 0.5))
          .clamp(bandUnit * 0.4, s.shortestSide * 0.24);

      // Clean symmetric band: soft edge on both sides of the peak radius,
      // no trailing comet tail (the long inward glow read as smearing).
      // Alpha ramps 0 → peak → 0 over ±half, so the ring stays borderless
      // but compact — a simple, modern shape.
      final outer = r + half;
      final innerStop = ((r - half) / outer).clamp(0.0, 1.0);
      final peakStop = (r / outer).clamp(0.0, 1.0);
      _ringPaint
        ..style = PaintingStyle.fill
        ..maskFilter = null
        ..shader = ui.Gradient.radial(center, outer, [
          b.withValues(alpha: 0.0),
          b.withValues(alpha: alpha),
          b.withValues(alpha: 0.0),
        ], [
          innerStop,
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
    _subBass = 0.0;
    _vsm.reset();
    _anticipator.reset();
  }
}

// ──────────────────────────────────────────────────────────────
// FLOW ("tide") — Crowd-synchronised colour tide. The whole screen
//        is ONE solid colour that flows A → B → A over a two-bar
//        cycle, phase-locked to the analyzer's bar grid (barIndex /
//        beatInBar / beatPhase). Every phone hears the same music,
//        so every phone computes the same colour at the same musical
//        moment — the crowd sweeps in sync with NO networking.
//        Brightness flows as slowly as the colours do — a gentle
//        wave tied to the same cycle plus a very slow loudness
//        follow, with NO beat-rate changes (they read as annoying
//        flicker). Only a drop slams the screen bright with a
//        white-hot tint. The user's small influence: waving
//        the phone nudges the colour toward A or B, and moving
//        vigorously lifts the brightness — personal touch without
//        breaking the crowd-wide tide. One solid rect per frame.
// ──────────────────────────────────────────────────────────────

class BarsEffect extends VisualizerEffect {
  // ── Colour tide (bar-grid locked) ─────────────────────────────
  // Position in the A→B→A colour cycle, 0..1 over two bars.
  double _cyclePhase = 0.0;
  // Latest bar-grid target for _cyclePhase (valid when _gridLocked).
  double _targetPhase = 0.0;
  bool _gridLocked = false;
  double _cycleBeats = 8.0; // 2 bars × beatsPerBar, updated from the grid
  // ── Music dynamics ────────────────────────────────────────────
  double _energy = 0.0;      // slow-smoothed music level → base brightness
  double _bpm = 0.0;         // free-run tide rate when grid is available
  double _dropPunch = 0.0;   // drop slam (brightness + white tint)
  // ── User influence (small, additive) ──────────────────────────
  // Swing: -1 (left) … +1 (right) nudges the colour blend toward A/B.
  double _swing = 0.0;
  double _swingSmooth = 0.0;
  double _vigor = 0.0;       // overall motion vigor → brightness lift
  double _xBaseline = 0.0;   // gravity baselines (slow EMA)
  double _yBaseline = 0.0;

  StreamSubscription<AccelerometerEvent>? _accelSub;

  final _bgPaint   = Paint()..color = const Color(0xFF000000);
  final _fillPaint = Paint();

  BarsEffect() {
    _initSensor();
  }

  void _initSensor() {
    // UI-rate sampling (~15 Hz): plenty to track a 1–3 Hz hand wave while
    // costing far less battery than a game-rate (50 Hz) stream.
    try {
      _accelSub = accelerometerEventStream(
        samplingPeriod: SensorInterval.uiInterval,
      ).listen((e) {
        // Slow baselines (α=0.02) absorb gravity/steady tilt in a few
        // seconds, so only actual motion registers.
        _xBaseline += (e.x - _xBaseline) * 0.02;
        _yBaseline += (e.y - _yBaseline) * 0.02;
        final lateral = e.x - _xBaseline;  // left/right in portrait
        final vertical = e.y - _yBaseline; // up/down in portrait

        // Swing: ±6 m/s² of lateral waving = full colour nudge.
        final target = (lateral / 6.0).clamp(-1.0, 1.0);
        _swing += (target - _swing) * 0.30;

        // Vigor from either axis (wave OR jump): fast rise (α=0.30) so the
        // screen responds to the first move, slow decay (α=0.04) so the
        // lift lingers between moves.
        final motion = max(lateral.abs(), vertical.abs());
        final vigorTarget = (motion / 5.0).clamp(0.0, 1.0);
        if (vigorTarget > _vigor) {
          _vigor += (vigorTarget - _vigor) * 0.30;
        } else {
          _vigor += (vigorTarget - _vigor) * 0.04;
        }
      });
    } catch (_) {}
  }

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {}

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) {
      _energy += (0.0 - _energy) * 0.02; // fade to dim in silence
      _gridLocked = false;
      return;
    }
    // Base brightness tracks the music level VERY slowly (τ ≈ 2.5 s at
    // ~20 Hz) — it follows the song's loudness arc, never individual beats.
    final level = a.normalizedEnv * 0.6 + a.normalizedRms * 0.4;
    _energy += (level - _energy) * 0.02;
    _bpm = a.bpmConfidence > 0.25 ? a.bpm : 0.0;

    // Bar-grid anchor: (barIndex % 2) picks which half of the two-bar cycle
    // we are in, beatInBar + beatPhase the position inside the bar. Every
    // phone hearing the same music computes the same target → crowd sync.
    if (a.bpmConfidence >= 0.25 &&
        a.beatClockState != BeatConfidence.searching &&
        a.beatsPerBar > 0) {
      _cycleBeats = 2.0 * a.beatsPerBar;
      final beats =
          (a.barIndex % 2) * a.beatsPerBar + a.beatInBar + a.beatPhase;
      _targetPhase = (beats / _cycleBeats) % 1.0;
      _gridLocked = true;
    } else {
      _gridLocked = false;
    }

    if (a.isDropEdge) _dropPunch = 1.0;
    // Flow's visual-delivery event (per-beat breathing peak) — feeds the
    // same swap_count telemetry Basic uses so scoring sees the activity.
    if (beatTrigger(a)) BetaTelemetryService.onColorSwap();
  }

  @override
  void paint(Canvas c, Size s, Color colorA, Color colorB,
      VisualizerSettings settings, double deltaTimeMs) {
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);

    // Advance the colour tide. With the bar grid locked the phase free-runs
    // at the detected tempo and is gently pulled onto the shared grid target
    // (τ ≈ 0.3 s, shortest way around the circle) — smooth, never snaps.
    // Without a grid (breakdown / low confidence) it keeps flowing slowly
    // (one full A→B→A every ~12 s) so the screen is never frozen.
    final rate =
        _bpm > 0 ? (_bpm / 60.0) / _cycleBeats : 1.0 / 12.0;
    _cyclePhase = (_cyclePhase + dt * rate) % 1.0;
    if (_gridLocked) {
      var diff = _targetPhase - _cyclePhase;
      diff -= diff.roundToDouble(); // wrap to -0.5..0.5
      _cyclePhase = (_cyclePhase + diff * (1.0 - _expDecay(3.0, dt))) % 1.0;
    }

    // Smoothed envelopes.
    _swingSmooth += (_swing - _swingSmooth) * (1.0 - _expDecay(8.0, dt));
    _dropPunch *= _expDecay(3.0, dt);

    // Colour: cosine blend A→B→A over the cycle, plus the user's small
    // nudge — waving left leans the colour toward A, right toward B.
    final t = (0.5 - 0.5 * cos(2.0 * pi * _cyclePhase) +
            _swingSmooth * 0.18)
        .clamp(0.0, 1.0);
    var col = Color.lerp(colorA, colorB, t)!;
    if (_dropPunch > 0.01) {
      col = Color.lerp(col, Colors.white, _dropPunch * 0.45)!;
    }

    // Brightness flows the same slow way as the colours: a gentle wave tied
    // to the tide cycle (brightest on pure A / pure B, a touch dimmer at the
    // blend, ±0.05 over ~4 s) on top of a very slow loudness follow. No
    // beat-rate changes at all — only a drop punches visibly.
    final glowWave = 0.5 + 0.5 * cos(4.0 * pi * _cyclePhase);
    final alpha = (0.58 +
            _energy * 0.20 +
            glowWave * 0.05 +
            _vigor * 0.06 +
            _dropPunch * 0.20)
        .clamp(0.0, 1.0);

    // Solid dark base — dim at rest also saves OLED power.
    c.drawRect(Offset.zero & s, _bgPaint);
    _fillPaint.color = col.withValues(alpha: alpha);
    c.drawRect(Offset.zero & s, _fillPaint);
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _accelSub = null;
  }

  @override
  void reset() {
    _cyclePhase  = 0.0;
    _targetPhase = 0.0;
    _gridLocked  = false;
    _cycleBeats  = 8.0;
    _energy      = 0.0;
    _bpm         = 0.0;
    _dropPunch   = 0.0;
    _swing       = 0.0;
    _swingSmooth = 0.0;
    _vigor       = 0.0;
    _xBaseline   = 0.0;
    _yBaseline   = 0.0;
  }
}

// ──────────────────────────────────────────────────────────────
// FLASH — Beat-toggled flash (like Basic, but on/off instead of
//         color swap). Every Nth qualifying beat TOGGLES the flash
//         state, so the screen/torch holds steady between beats —
//         no stroboscopic pulses. A minimum toggle gap stretches
//         the cadence so it can never flicker faster than ~1.4 Hz
//         state changes (well under the WCAG 2.3.1 3 Hz limit).
//         Drops punch through the beat stride (but never the gap).
//         A silence watchdog turns the flash off so the torch
//         never stays lit when the music stops.
// ──────────────────────────────────────────────────────────────

class FlashEffect extends VisualizerEffect {
  bool active = false;    // torch state (on/off) — mirrors _screenOn
  bool _screenOn = false; // screen state: instant attack, short afterglow decay
  // Own instance (see PulseEffectV2): shared timing logic, per-effect state.
  // Flash's trust gate, stride and toggle-gap below are untouched — this only
  // moves WHEN the edge arrives, not which edges Flash chooses to act on.
  final BeatAnticipator _anticipator = BeatAnticipator();
  double _energy = 0.0;   // smoothed section energy — drives flash brightness
  double _lum = 0.0;      // rendered luminance: 1.0 on attack, exp decay to 0
  double _peakHold = 0.5; // peak brightness captured at the ON attack — the
                          // afterglow decays from THIS value, so a drop flash
                          // fades from its full 0.85 instead of stepping down
                          // to the normal peak the moment the state toggles off
  bool _dropFlash = false; // current ON state was punched in by a drop edge
  bool _togglePending = false; // stride hit blocked by the gap — fire on next beat
  int _beatCount = 0;
  int _lastToggleMs = 0;
  int _lastFrameMs = 0;
  int _silentMs = 0;

  static final _blackPaint = Paint()..color = const Color(0xFF000000);
  final _flashPaint = Paint();

  // Faint CROWD wordmark across the dark screen between flashes — the
  // audience-facing phone reads as the brand while it "looks off".
  static const _brandText = 'CROWD';
  TextPainter? _brand;
  double _brandForWidth = 0;
  double _brandScale = 0;
  int _brandAlphaQ = -1;

  // ── Tunable parameters (remotely configurable via dsp_version_config) ─
  // Toggle the flash state every N qualifying beats. 2 = on for one beat,
  // off for one beat — the same alternating feel as Basic's color swap.
  int _toggleEveryNBeats = 2;
  // Hard floor between state changes. 700 ms ≈ max 1.4 Hz toggling, which
  // stretches the cadence at fast tempos so it never strobes.
  int _minToggleGapMs = 700;
  // ── Trusted-beat gate (2026-07-18) ────────────────────────────────────────
  // "Vtripa preveč": beatTrigger's low/medium tiers pass heuristic pulses and
  // synthetic fallback pulses that are NOT grid beats. Each one advanced
  // _beatCount, so noisy audio pumped the stride and the state toggled at the
  // raw _minToggleGapMs floor — reading as erratic flicker instead of a
  // concert light locked to the music. With the gate ON, only grid-trusted
  // beats (clock past searching AND bpm confidence >= _trustConfMin) drive
  // the on/off cadence; untrusted triggers fall back to a slow keep-alive
  // toggle (>= _untrustedGapMs apart) so the effect still breathes through
  // beat-less passages (never-freeze). A/B TEST 2026-07-18: ON for on-device
  // testing. BEFORE STORE SHIP either revert to false OR set
  // fe_trust_gate=0.0 in the remote dsp config.
  bool _trustGateEnabled = true;
  double _trustConfMin = 0.28;
  int _untrustedGapMs = 1500;

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final everyN = (cfg['fe_flash_every_n'] as num?)?.toInt();
    if (everyN != null) _toggleEveryNBeats = everyN.clamp(1, 8);
    final gapMs = (cfg['fe_min_toggle_gap_ms'] as num?)?.toInt();
    if (gapMs != null) _minToggleGapMs = gapMs.clamp(334, 5000);
    // Trusted-beat gate 2026-07-18. Kill: fe_trust_gate=0.0.
    final trustGate = (cfg['fe_trust_gate'] as num?)?.toDouble();
    if (trustGate != null) _trustGateEnabled = trustGate >= 0.5;
    _anticipator.applyRemoteConfig(cfg);
    _trustConfMin =
        ((cfg['fe_trust_conf_min'] as num?)?.toDouble() ?? _trustConfMin)
            .clamp(0.0, 0.9);
    final untrustedGap = (cfg['fe_untrusted_gap_ms'] as num?)?.toInt();
    if (untrustedGap != null) _untrustedGapMs = untrustedGap.clamp(700, 10000);
  }

  @override
  void onAudio(AudioFeatures f, int nowMs, VisualizerSettings settings) {
    // Legacy path unused — toggling is driven by onAnalyzedAudio's beat grid.
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    final dt = _lastFrameMs == 0 ? 0 : (nowMs - _lastFrameMs).clamp(0, 250);
    _lastFrameMs = nowMs;

    // Silence watchdog: when the music stops, decay energy and after 1.5 s
    // force the flash OFF — the torch must never stay lit in silence.
    if (a.raw.rms < 0.005) {
      _energy += (0.0 - _energy) * 0.06;
      _silentMs += dt;
      if (_silentMs > 1500 && _screenOn) {
        _screenOn = false;
        _lastToggleMs = nowMs;
      }
      active = _screenOn;
      return;
    }
    _silentMs = 0;

    _energy += (a.normalizedEnv * 0.6 + a.normalizedRms * 0.4 - _energy) * 0.15;

    if (_anticipator.step(
      msToNextBeat: a.msToNextBeat,
      nowMs: nowMs.toDouble(),
      locked: a.beatClockState != BeatConfidence.searching,
      reactiveEdge: beatTrigger(a),
    )) {
      // Trusted-beat gate: only grid-trusted beats drive the concert cadence.
      // Untrusted triggers (heuristic pulses, fallback pulses, searching
      // clock) take the slow keep-alive path instead of pumping the stride.
      final trusted = !_trustGateEnabled ||
          (!a.isFallbackPulse &&
              a.beatClockState != BeatConfidence.searching &&
              a.bpmConfidence >= _trustConfMin);
      if (!trusted) {
        if (nowMs - _lastToggleMs >= _untrustedGapMs) {
          _screenOn = !_screenOn;
          _dropFlash = false;
          _lastToggleMs = nowMs;
          _togglePending = false;
          BetaTelemetryService.onColorSwap();
        }
        active = _screenOn;
        return;
      }
      _beatCount++;
      // Downbeat anchoring: when the screen is dark and the bar's strong beat
      // lands, turn ON now (gap permitting) even off-stride — over time the
      // flash locks to the musical structure instead of drifting onto weak
      // beats. Requires a trusted clock so noise can't fake downbeats.
      final downbeatAnchor = a.isDownbeat &&
          !_screenOn &&
          a.beatClockState != BeatConfidence.searching &&
          a.bpmConfidence >= 0.35;
      final strideHit = _beatCount % _toggleEveryNBeats == 0 ||
          a.isDropEdge ||
          downbeatAnchor;
      // A gap-blocked stride hit stays pending and fires on the next beat once
      // the gap expires — without this, fast tempos skipped a whole stride and
      // the cadence dropped to half (too little flashing at 170+ BPM).
      if (strideHit) _togglePending = true;
      // The gap is a hard photosensitivity floor — even drops respect it.
      if (_togglePending && nowMs - _lastToggleMs >= _minToggleGapMs) {
        _screenOn = !_screenOn;
        // A flash that lands on the drop transition gets extra brightness —
        // the biggest musical moment reads as the biggest visual one.
        _dropFlash = _screenOn && a.isDropEdge;
        _lastToggleMs = nowMs;
        _togglePending = false;
        // Flash's visual-delivery event (each on/off state change) — feeds the
        // same swap_count telemetry Basic uses so scoring sees the activity.
        BetaTelemetryService.onColorSwap();
      }
    }

    active = _screenOn;
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings,
      double deltaTimeMs) {
    // Solid black base.
    c.drawRect(Offset.zero & s, _blackPaint);

    // Luminance envelope: instant attack (strobe punch preserved), short
    // exponential afterglow on release (~250 ms tail) — reads as a real lamp
    // cooling down instead of a hard binary cut. A decay adds no extra
    // luminance transitions, so the photosensitivity cadence is unchanged.
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
    if (_screenOn) {
      _lum = 1.0;
    } else {
      _lum *= _expDecay(9.0, dt);
      if (_lum < 0.01) _lum = 0.0;
    }

    // Wordmark between flashes: barely-there white text spanning the width,
    // fading out as the flash comes on so the flash itself stays pure.
    final brandAlpha = 0.15 * (1.0 - _lum);
    if (brandAlpha > 0.01) _paintBrand(c, s, brandAlpha);

    if (_lum > 0.0) {
      // Peak brightness scales with section energy; a drop-edge flash gets a
      // clearly brighter burst so the climax stands out from the pattern. The
      // peak is captured while ON and held through the afterglow decay.
      if (_screenOn) {
        _peakHold =
            _dropFlash ? 0.85 : (0.50 + _energy * 0.15).clamp(0.40, 0.65);
      }
      // Subtle palette tint (~12% of colour A in the white) ties the strobe
      // to the show's colour identity without losing the white-flash feel.
      final tinted = Color.lerp(Colors.white, a, 0.12)!;
      _flashPaint.color = tinted.withValues(alpha: _peakHold * _lum);
      c.drawRect(Offset.zero & s, _flashPaint);
    }
  }

  /// Draws the CROWD wordmark centered on the screen, spanning ~86% of the
  /// width. Layout scale is cached per width; the TextPainter is rebuilt only
  /// when the quantized alpha changes (constant while the screen sits dark, a
  /// handful of cheap rebuilds during the ~250 ms afterglow fade).
  void _paintBrand(Canvas c, Size s, double alpha) {
    final q = (alpha * 50).round();
    if (_brandForWidth != s.width) {
      const probeSize = 10.0;
      final probe = TextPainter(
        text: const TextSpan(
          text: _brandText,
          style: TextStyle(
            fontSize: probeSize,
            fontWeight: FontWeight.w700,
            letterSpacing: probeSize * 0.35,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      _brandScale = probe.width > 0 ? (s.width * 0.86) / probe.width : 1.0;
      _brandForWidth = s.width;
      _brandAlphaQ = -1; // force rebuild at the new size
    }
    if (_brand == null || _brandAlphaQ != q) {
      final fontSize = 10.0 * _brandScale;
      _brand = TextPainter(
        text: TextSpan(
          text: _brandText,
          style: TextStyle(
            color: Colors.white.withValues(alpha: q / 50.0),
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            letterSpacing: fontSize * 0.35,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      _brandAlphaQ = q;
    }
    final tp = _brand!;
    tp.paint(
        c, Offset((s.width - tp.width) / 2, (s.height - tp.height) / 2));
  }

  @override
  void reset() {
    active = false;
    _screenOn = false;
    _anticipator.reset();
    _energy = 0.0;
    _lum = 0.0;
    _peakHold = 0.5;
    _dropFlash = false;
    _togglePending = false;
    _beatCount = 0;
    _lastToggleMs = 0;
    _lastFrameMs = 0;
    _silentMs = 0;
  }
}

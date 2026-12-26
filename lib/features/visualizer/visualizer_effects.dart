import '../../audio/fast_pace.dart';
import '../../audio/grid_flip_floor.dart';
import '../../audio/basic_show.dart';
import '../../audio/session_clock.dart';
import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../../common/models.dart';
import '../../common/color_safety.dart';
import '../../audio/audio_analyzer.dart';
import '../../audio/musical_conductor.dart';
import '../../audio/show_state.dart';
import '../../audio/unified_musical_state.dart';
import 'flash_limiter.dart';
import '../../core/beat_probe.dart';
import '../../core/dsp_params.dart';
import '../../audio/adaptive_fire_lead.dart';
import '../../audio/signal_memory.dart';
import '../../audio/unified_beat_chain.dart';
import '../../audio/color_metronome.dart';
import '../../audio/bar_cadence.dart';
import '../../audio/phase_source_selector.dart';
import '../../audio/show_clock.dart';
import '../../audio/density_heard.dart';
import '../../audio/pulse_state.dart';
import '../../audio/pulse_v2_engine.dart';
import '../../audio/heard_gate.dart';
import '../../audio/section_level.dart';
import '../../audio/beat_presence.dart';
import '../../audio/evidence_gate.dart';
import '../../audio/swap_hearing_probe.dart';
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
import 'visual_safety_seam.dart';
import 'flash_fade.dart';
import 'flash_punch.dart';
import 'pulse_ring_plan.dart';
import 'flash_stride.dart';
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
  /// Called with enriched analyzed audio (BPM, beat phase, auto-gain) at the
  /// feature rate.
  ///
  /// There used to be a second entry point here, `onAudio(AudioFeatures ...)`,
  /// with this method defaulting to it "for backwards compatibility". Nothing
  /// ever called it: every effect overrides this method, so the default body
  /// was unreachable and the four `onAudio` implementations behind it were
  /// dead — including a complete second swap gauntlet in SwapEffect that had
  /// silently stopped matching the live one.
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings);

  /// [deltaTimeMs] is the elapsed time since the previous paint call in
  /// milliseconds, as measured by the render ticker. Effects must use this
  /// value for smoothing to remain frame-rate independent.
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs);
  void reset();

  /// Milliseconds of the last visual color swap, 0 if no swap yet.
  int get lastColorSwapMs => 0;

  /// Release resources (e.g. sensor subscriptions). No-op by default.
  void dispose() {}

  /// This effect just became the one on screen.
  ///
  /// Effects are CACHED for the whole session, so a constructor is the wrong
  /// place to open anything that costs something while idle — it keeps running
  /// behind every other effect the user switches to. Pair with
  /// [onDeactivated]. No-op by default.
  void onActivated() {}

  /// This effect is no longer on screen. Release anything [onActivated] took;
  /// the object itself stays cached and must remain reusable.
  void onDeactivated() {}

  /// Telemetry only (issue-112): one visible beat event of a non-Basic effect
  /// — a Pulse ring, a Flash on/off change. [path] tags where it came from
  /// (`pu` ring, `fx` Flash beat toggle, `fxk` Flash keep-alive toggle);
  /// [leadMs] is how far ahead of its beat it was fired on purpose (the
  /// anticipator lead, 0 for a reactive edge). SwapEffect reports through its
  /// own swap hooks and never calls this. Decides nothing; null = no-op.
  void Function(String path, double leadMs)? onVisualEvent;

  @protected
  void emitVisualEvent(String path, double leadMs) {
    final cb = onVisualEvent;
    if (cb != null) cb(path, leadMs);
  }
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

/// True when [phase] sits inside the swap-commit window around a beat edge.
/// [prox] is the LEADING half (phase approaching 1.0 — the swap fires before
/// the beat), [proxLate] the TRAILING half (phase just past 0 — the swap fires
/// after the beat). Passing null for [proxLate] keeps the window symmetric.
///
/// The two halves are not perceptually equal: a colour that arrives early is
/// not noticed, one that arrives ~40 ms late is. The symmetric 0.25 window let
/// a swap commit up to a quarter beat AFTER the beat (139 ms at 108 BPM), which
/// is the late hump in swap_quality (16–18 % of swaps past +60 ms on 1.4.9).
bool commitWindowHit(double phase, double prox, double? proxLate) =>
    phase >= 1.0 - prox || phase <= (proxLate ?? prox);

/// Pure decision for the unified-path mid-beat phase guard: true when a
/// chain FIRE's colour swap must be DEFERRED (demoted to a brightness pulse)
/// because the authoritative grid phase sits mid-beat. Only a LOCKED clock is
/// judged — searching/drifting phase is not trustworthy enough to withhold
/// colour on. An explicit PLL beat edge ([isBeat]) always passes.
/// Which clock states the mid-beat phase guard is allowed to judge
/// (`se_pg_drifting`). Feeds [phaseGuardDefers]'s `locked` argument, which is a
/// scope switch and nothing else — the arithmetic below it, [commitWindowHit],
/// is pure phase and assumes no lock at all.
///
/// **Never searching, at any setting.** Measured on 1.6.2+61 (four sessions,
/// 2026-09-18), the swap-phase histogram by state — share landing in the two
/// on-grid buckets b6+b7, where chance is 25 %:
///
///     locked     65.5 %
///     drifting   49.4 %   clearly above chance
///     searching  29.3 %   indistinguishable from uniform (n = 75)
///
/// So a drifting grid carries real phase information and a searching one
/// carries none. Withholding colour on a searching phase would be withholding
/// on noise, which is how `se_uc_locked_only` produced a dead screen
/// (session d09df513: the watchdog was the only colour producer for 29 s).
/// `pulse_cap` (2026-09-26): may a brightness pulse fire while BarCadence
/// owns the colour? Session d5b04e8a: 3.22 visual events/s, 2 594 of them
/// pulses. The owner's rule: no more flashes than beats. At stride 1 every
/// beat already carries a colour change; at stride 2 or above 180 BPM the
/// brief asks for no pulses between the changes. So with the cap on: none.
/// A first version still allowed one per beat at stride 1 and left golden
/// house at 1.7 events/beat — the pulse lands a few ms before the swap of the
/// same beat. Pure; kept as a function so the rule has one home.
/// Issue 47: when [saturate] is true (se_pulse_saturate = 1), the mid-beat
/// reaction breathes via chroma-preserving saturation rather than white flash,
/// so intermediate beats remain visually active without strobing.
bool pulseCapAllows({required bool enabled, bool saturate = false}) =>
    !enabled || saturate;

bool pgGuardScope({
  required BeatConfidence state,
  required bool driftingEnabled,
}) =>
    state == BeatConfidence.locked ||
    (driftingEnabled && state == BeatConfidence.drifting);

/// The early half-width of the commit window, as a fraction of the beat
/// (`se_pg_window_lead`). Pure.
///
/// **The window is a FRACTION of the beat and the lead is MILLISECONDS, so they
/// coincide at exactly one tempo and diverge everywhere else.** Measured
/// 2026-09-19: the adaptive lead runs 77.7–90.7 ms (target
/// `se_lead_target_early_ms` = 90) and the window opens at `prox` = 0.15 of a
/// beat, so at 144 BPM the lead aims at phase 0.784 while the window does not
/// open until 0.850 — **27.5 ms outside the window it must pass through**. The
/// crossover sits at `60000 × prox / lead` ≈ **106 BPM**, and the locked median
/// is 132.6, so ≈90 % of locked time runs with the lead aimed where it will not
/// be accepted. Every such FIRE is parked by construction (75.3 % of locked
/// commits are parked) and then released by whichever comes first — the phase
/// crossing 0.85, landing early in b6, or the `isBeat` edge at phase ≈ 0,
/// landing late in b0. Two release triggers, two peaks, 52–104 ms apart. That
/// is the owner's "sometimes late, sometimes early": not instability, two
/// mechanisms disagreeing.
///
/// Enabled, the window is derived from the **effective lead**, not from the
/// target: the lead is adaptive, so a window pinned to the target would drift
/// out of contact with it the moment the loop moved. [marginMs] is the stated
/// distance by which the window must exceed the lead; it is named and
/// configurable rather than baked in, because it is the only thing keeping the
/// lead inside the window once both move.
///
/// The fractional clamp stays as the safety net. Over the live 80–192 BPM range
/// a 90 ms lead plus a 10 ms margin yields 0.133–0.320, so the clamp never
/// binds; it would first bind at a 211 ms beat, i.e. 284 BPM, far outside
/// `bpm_range_max` = 192.
///
/// Known dependency (recorded, not solved): the window now follows the lead,
/// and the lead follows `emaGoff`, which tracks `avg_thresh` at r = −0.707 —
/// partly a detector artefact rather than a physical offset. Lead and window
/// now move TOGETHER under a threshold excursion instead of apart, which is
/// better than the divergence it replaces but is not an independent control.
/// The positive lead floor (`afl_min_lead_ms`) is the protection.
double pgWindowProx({
  required bool enabled,
  required double leadMs,
  required double marginMs,
  required double beatMs,
  required double fallbackProx,
  double minProx = 0.05,
  double maxProx = 0.45,
}) {
  if (!enabled || !beatMs.isFinite || beatMs <= 0 || !leadMs.isFinite) {
    return fallbackProx;
  }
  final wanted = leadMs + marginMs;
  if (wanted <= 0) return fallbackProx;
  return (wanted / beatMs).clamp(minProx, maxProx);
}

bool phaseGuardDefers({
  required bool enabled,
  required bool locked,
  required bool isBeat,
  required double phase,
  required double prox,
  double? proxLate,
}) =>
    enabled && locked && !isBeat && !commitWindowHit(phase, prox, proxLate);

/// Pure decision for "did this grid tick carry a real onset?".
///
/// [threshold] is `BeatDetector.adaptiveOnsetThreshold`, a running median of
/// the gated native OSF. [gatedOsf] is that same signal this frame;
/// [gatedOnset] is the AutoGain-normalized envelope onset, which lives on a
/// different scale entirely. With [domainFix] off the legacy (mismatched)
/// comparison is kept bit-exact so the A/B has a baseline.
bool onsetConfirmedFor({
  required double gatedOsf,
  required double gatedOnset,
  required double threshold,
  required bool domainFix,
}) =>
    (domainFix ? gatedOsf : gatedOnset) >= threshold;

/// Which beat a colour swap committed at grid [phase] is actually FOR, reduced
/// to a downbeat test. [beatInBar] / [beatsPerBar] are BeatClock's live bar
/// counter; a negative [beatInBar] means no bar information.
///
/// Swaps commit with a fire lead, so they land BEFORE the beat they belong to:
/// session 8509c4eb (1.4.9, 2677 swaps) put 2451 of them — 91.6 % — in grid
/// phase 0.75–1.0. At that instant `BeatClock.beatInBar` still carries the
/// PREVIOUS beat's label, so reading `isDownbeat` there files a swap that lands
/// exactly on the downbeat as beat 3 of the bar before it. That is what `sdb`
/// 44 against `sob` 1482 (2.9 %) was measuring — an artifact, not a musical
/// fact: a stride-2 cadence in 4/4 can only score 0 % or 50 %, never 3 %.
///
/// Past the half beat the swap is for the NEXT beat, so the label has to be
/// advanced by one before the test. Telemetry only — no visual behaviour reads
/// this. `sdb` / `sob` are therefore NOT comparable across the 1.4.9 → 1.5.0
/// boundary; that is part of why the version was bumped.
bool swapOnDownbeat({
  required double phase,
  required int beatInBar,
  required int beatsPerBar,
}) {
  if (beatInBar < 0 || beatsPerBar <= 0) return false;
  var p = phase % 1.0;
  if (p < 0) p += 1.0;
  final beat = p >= 0.5 ? (beatInBar + 1) % beatsPerBar : beatInBar;
  return beat == 0;
}

/// Pure decision for the code-level WCAG 2.3.1 floor: true when committing a
/// colour swap at [nowMs] would land closer than [minGapMs] to the previous one.
///
/// Checked at every `_commit*` site and deliberately NOT remote-configurable.
/// `se_beat_refractory = 0` on the live config turned [beatRefractoryBlocks]
/// into a constant `false`, which left `_commitUnifiedSwap` — 71–97 % of all
/// colour depending on the version — with no rate guard at all. A safety limit
/// one SQL row can delete is not a safety limit.
///
/// Exception: the first swap of a session ([lastColorSwapMs] <= 0). There is no
/// previous colour to flash against, and the watchdog needs this to light the
/// show on the very first analyzed frame.
bool absoluteFloorBlocks({
  required int nowMs,
  required int lastColorSwapMs,
  int minGapMs = VisualStateMachine.kPhotosensitivityFloorMs,
}) =>
    lastColorSwapMs > 0 && nowMs - lastColorSwapMs < minGapMs;

/// Pure decision for the shared one-visual-event-per-beat floor: true when
/// [nowMs] still sits inside the beat that the previous visual event (colour
/// swap OR brightness pulse) already claimed. [frac] is `se_beat_refractory`
/// in beat intervals; 0 disables. Only a LOCKED clock is judged — on a
/// drifting grid the beat interval is not trustworthy enough to withhold on.
bool beatRefractoryBlocks({
  required double frac,
  required int nowMs,
  required int lastEventMs,
  required bool locked,
  required double bpm,
  double? maxMs,
}) {
  if (frac <= 0 || lastEventMs == 0 || !locked || bpm <= 0) return false;
  final window = (60000.0 / bpm) * frac;
  final effective = maxMs != null && maxMs > 0 ? min(window, maxMs) : window;
  return nowMs - lastEventMs < effective;
}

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
  double? proxLate,
}) {
  if (isBeat || commitWindowHit(phase, prox, proxLate)) return true;
  return beatMs > 0 && (nowMs - pendingSinceMs) >= beatMs * expiryBeats;
}

/// True when a parked colour swap may commit now without moving the
/// metronome's cadence off its stride grid.
///
/// The park is released on the first grid edge after it, which is often ONE
/// beat after the tick that parked it. The metronome keeps ticking on its own
/// schedule, so that one beat turns a 2,2,2 cadence into 3,1 — measured on the
/// golden replay of a3_128 (2026-09-23): stride never left {1,2} with
/// `cm_stride_two`, yet 6.3 % of the swap gaps were 3 beats, and 5 of the 7
/// sat between two consecutive parked commits at stride 2.
///
/// [sinceLastSwapMs] is the distance to the LAST COMMITTED SWAP, not to the
/// park. Measuring from the park was tried first and did not hold the cadence:
/// it keeps each release a whole number of strides from its own tick, which
/// says nothing once a previous release has already moved the pattern. The gap
/// the listener hears is between commits, so that is what the rule constrains
/// — at stride 2 the gap is then always even and a 3 cannot occur. Rounded to
/// whole beats because the commit window is a fraction of a beat wide on
/// either side of the edge.
bool parkParityAllows({
  required bool enabled,
  required int stride,
  required double sinceLastSwapMs,
  required double beatMs,
}) {
  if (!enabled || stride <= 1 || beatMs <= 0) return true;
  return (sinceLastSwapMs / beatMs).round() % stride == 0;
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

/// Shared main-beat stride for v180 effects (`Basic`, `Flash`, `Pulse`).
/// Keeps all rhythmic effects on the exact same step: stride 2 above 168 BPM
/// (WCAG <= 2.8 Hz safety) or when `preferStride2` is enabled at >= 55 BPM;
/// otherwise stride 1 (every main beat).
int unifiedBeatStride({required double bpm, required bool preferStride2}) {
  if (FlashLimiter.requiresHalfTimeStride(bpm)) return 2;
  if (preferStride2 && bpm >= 55.0) return 2;
  return 1;
}

class SwapEffect extends VisualizerEffect {
  /// [clock]: the screen's shared [ShowClock] (issue-123), so Pulse and Flash
  /// read the beat Basic swaps on; a private one otherwise (eval, replay).
  ///
  /// The telemetry counters start from the clock's: a SwapEffect recreated on
  /// a clock that already ran (memory-pressure eviction) must not report the
  /// clock's old resumes and flips as fresh coast_end / antiphase_flip /
  /// pr_flip events.
  SwapEffect({ShowClock? clock, SectionLevel? sectionLevel})
      : _clock = clock ?? ShowClock(),
        _sectionLevel = sectionLevel ?? SectionLevel(),
        _ownsSectionLevel = sectionLevel == null {
    _barResumes = _clock.barCadence.resumes;
    _apFlips = _clock.antiphase.flips;
    _prFlips = _clock.phaseResolver.flips;
    // A SwapEffect started its lead loop fresh before the loop moved into the
    // clock (memory-pressure eviction included). Keep that unless the show
    // shares one loop across effects (shc_lead_auto).
    if (!_clock.leadAuto) _clock.adaptiveLead.reset();
  }

  /// Basic's beat chain: BarCadence, the phase trackers, the anti-phase test,
  /// PhaseResolver. Basic drives it; see [ShowClock.tickBasic].
  final ShowClock _clock;
  ShowClock get showClock => _clock;
  BarCadence get _barCadence => _clock.barCadence;

  final BasicShow basicShow = BasicShow();
  BasicShow? groupBasicShow;
  int Function()? groupBasicTime;
  BasicShow get activeBasicShow => groupBasicShow ?? basicShow;
  bool get basicActive => groupBasicShow != null || (!followerMode && basicShow.enabled);

  bool _showingA = true;
  // issue-145: UnifiedMusicalState smooth slow-music crossfade & beat counter.
  bool _umsActive = false;
  bool _umsCalmActive = false;
  double _umsCalmMix = 0.0; // linear progress 0=A, 1=B (eased with cosine in paint)
  int _umsLastCalmGlideMs = -10000;
  int _umsBeatCounter = 0;

  /// Single write path for the shown colour — every visible flip goes through
  /// here, whoever decided it: the reactive commits, the shared host grid
  /// ([applyHostSwap]) or the basic show timeline in [paint].
  ///
  /// Counting the swap at the assignment instead of at each decision site is
  /// the fix for group sessions reporting `swap_count = 0` while the screen was
  /// demonstrably flipping ~1.15×/s (ee9e4edd / 67130eab, 2026-09-07): the host
  /// runs with `followerMode = _gridActiveHost`, which returns out of the
  /// reactive gauntlet before any of the `_commit*` paths — the only sites that
  /// used to report. A swap_count stuck at 0 made the report's swap_drought
  /// scanner fire 2830 s of "no visual swap while music playing" against a
  /// perfectly working show, and left group mode with no drought monitor at all.
  /// Same blind spot for the basic show.
  set _showing(bool v) {
    if (_showingA == v) return;
    _showingA = v;
    BetaTelemetryService.onColorSwap();
    onJumpSwap?.call(jumpSize, jumpHard);
  }

  // ── Section intensity → colour jump (sl_jump, 2026-09-26) ─────────────────
  // Only telemetry since 63f72239: every swap is a clean cut (no blend).
  final SectionLevel _sectionLevel;
  final bool _ownsSectionLevel;
  ({JumpSize size, bool hard, bool enabled})? _hostJump;

  bool get _jumpFromHost => followerMode && _hostJump != null;
  bool get jumpEnabled =>
      _jumpFromHost ? _hostJump!.enabled : _sectionLevel.enabled;
  JumpSize get jumpSize => _jumpFromHost ? _hostJump!.size : _sectionLevel.size;
  bool get jumpHard => _jumpFromHost ? _hostJump!.hard : _sectionLevel.hardCut;

  /// Sync byte 99 for group clients (host side).
  int get sectionLevelWire => _sectionLevel.toWire();

  /// Host's sync byte 99 (client side). 0 / absent ⇒ local decision.
  void applyHostJump(int wire) => _hostJump = SectionLevel.fromWire(wire);

  /// Diagnosis: the section level itself (slow intensity, drop flag).
  SectionLevel get sectionLevel => _sectionLevel;

  // Beat presence (2026-09-27, telemetry + brt_env input): how strongly a
  // regular kick is there, per bar, grid-free.
  final BeatPresence _beatPresence = BeatPresence();
  double get beatPresence => _beatPresence.presence;

  /// Once per bar of [BeatPresence].
  void Function(double presence)? onBeatPresence;

  /// Once per closed bar: intensity, trend, the size in force.
  void Function(double intensity, double trend, JumpSize size)? onSectionBar;

  // ── Evidence gate → colour rate (evidence_gate, 2026-09-27) ─────────────
  int _lastShadowStride = 0;

  /// The stride the evidence gate asks for (state C: two bars), null =
  /// BarCadence's tempo rule. Always null while `evidence_gate` is off. Group
  /// host: the shared grid's stride follows it too.
  bool get sectionStrideEnabled =>
      _evidenceGate.enabled ||
      _sectionLevel.dynEnabled ||
      _sectionLevel.dynDecrescendoEnabled ||
      _density.rateEnabled ||
      _densityCadence.enabled;
  int? get sectionStrideOverride {
    int? override = _evidenceGate.strideOverride ??
        // sl_dyn DROP: every beat (every 2nd above 170 BPM, the 3 Hz floor),
        // unless preferStride2 locks the baseline at 2 beats.
        ((_sectionLevel.dynRate == DynRate.drop && !_barCadence.preferStride2)
            ? SectionLevel.strideFor(JumpSize.large, _bpm, 4)
            : null) ??
        // sl_dyn QUIET / DECRESCENDO (Issue 51):
        (_sectionLevel.dynRate == DynRate.quiet
            ? SectionLevel.strideFor(JumpSize.small, _bpm, 4)
            : (_sectionLevel.isDecrescendo ? 2 : null)) ??
        // bl_dh_rate: a weak heard pulse slows the colour to every bar / two
        // bars on the same tempo grid (null = the tempo rule).
        _density.strideFor();
    if (_densityCadence.enabled && _densityCadence.stride > 1) {
      final minWiden = max(_barCadence.tempoStride, _densityCadence.stride);
      if (override == null || minWiden > override) {
        override = minWiden;
      }
    }
    return override;
  }

  /// `evidence_gate` (2026-09-27): what the app actually HEARD on the last
  /// beats decides the cadence, not the flywheel.
  final EvidenceGate _evidenceGate = EvidenceGate();

  /// `calm_enabled` (2026-09-30): PULSE or NO PULSE from what is heard. In NO
  /// PULSE only BarCadence's grid swaps pass, every 4th beat, never closer than
  /// four beats; watchdog, wake, fast start, textural and bl_heard hits are
  /// held, and the brightness dims by [_calmDim] (SPEC R1, R3).
  final PulseState _pulseState = PulseState();
  double _calmDim = 0.8;
  PulseState get pulseState => _pulseState;

  /// True when a swap on [path] may not change the colour now.
  /// `sl_dyn` QUIET: the section is a quiet part (SectionLevel); the show
  /// runs on the calm path — stride 4 on the bar, forced paths held, dimmer.
  bool get _dynQuiet => _sectionLevel.dynRate == DynRate.quiet;

  /// `calm_energy_thresh` (Issue 59, dark): quiet acoustic / piano passage detection.
  /// When music energy stays below this threshold in low-bass passages, triggers calm mode.
  double _calmEnergyThresh = 0.0;
  int _calmEnergyFrames = 0;
  bool _isCalmEnergy = false;
  int _calmEnergyEnteredMs = -1;

  @override
  int get lastColorSwapMs => _lastColorSwapMs;

  /// The calm path is on: PulseState's NO PULSE (`calm_enabled`), `sl_dyn`
  /// QUIET, or quiet acoustic passage (`_isCalmEnergy`). `bl_dh_rate` owns
  /// the rate when it is on, so PulseState stands aside then (one owner of
  /// the calm stride, work/issue-18.md).
  bool get _calmNow =>
      (_pulseState.calm && !_density.rateEnabled) || _dynQuiet || _isCalmEnergy;

  @visibleForTesting
  double get calmEnergyThresh => _calmEnergyThresh;

  /// SPEC R1 as Basic decides it (true = NO PULSE). Read by the show log.
  bool get isCalmNow => _calmNow;

  @visibleForTesting
  bool debugCalmBlocks(int nowMs, String path) => _calmBlocks(nowMs, path);

  @visibleForTesting
  int get debugBarCadenceStride => _barCadence.stride;

  /// `bl_dh_rate` below the tempo level: the grid edge itself is the swap —
  /// no heard-onset hits on top, no edge blocked for want of an onset.
  bool get _dhSlow {
    final l = _density.level;
    return l != null && l != DhLevel.tempo;
  }
  bool _prevCalmNow = false;
  DynRate _prevDyn = DynRate.normal;

  /// The shared show state (issue-148); null while `sst_enabled` is off.
  ShowState? showState;

  /// A drop this effect may show. With the shared state on, the detector's
  /// edge shows nothing; the beat alignment still follows every raw edge
  /// (issue-150: hiding those cost on-beat on the bench).
  bool _shownDrop(AnalyzedAudio a) => a.isDropEdge && showState == null;

  /// Already moved to the low side for this wait; and, after the first hit,
  /// how long the colour is cut instead of blended.
  bool _restingLow = false;
  double _cutMs = 0;

  /// Last frame without a beat (`scg_enabled`): the watchdog counts from here,
  /// or it fires on the very frame the beat is back, beside it.
  int _beatlessMs = 0;
  bool _restsInNoPulse = false; // [ShowState.noPulse], `se_wd_respect_hold`
  int _sharedMs = 0; // last frame with a shared state

  bool _calmBlocks(int nowMs, String path) {
    // The one change to the low side is what the wait itself asks for.
    if (path == 'rest') return false;
    final shared = showState;
    if (shared != null) {
      if (!shared.allowsChange(nowMs, _lastColorSwapMs)) return true;
      // Without a beat a change needs the grid; no net may make one up.
      if (shared.noForced && !shared.hit && path != 'bl') return true;
    }
    // bl_dh_rate below the tempo level holds the off-grid paths like the calm
    // path does — but only while the grid leads: a slower rate with random
    // swaps on top is not slower, and with no grid running those paths are
    // the show (holding them left 5–5.5 s holds to the watchdog).
    if (!_calmNow && !(_dhSlow && barCadenceLeads(nowMs))) return false;
    // sl_dyn QUIET and bl_dh_rate are MUSIC (CLAUDE.md rule 7): the watchdog
    // and the textural max-hold stay the never-freeze net — BarCadence may be
    // out of scope or past its coast exactly when the drums leave. Only
    // PulseState's NO PULSE (calm_enabled, while it owns the calm) holds them.
    final pulseHolds =
        (_pulseState.calm || _isCalmEnergy) && !_density.rateEnabled;
    if (!pulseHolds && (path == 'wd' || path == 'txm')) return false;
    if (path != 'bl') return true;
    if (_lastColorSwapMs <= 0 || !(_bpm > 0)) return false;
    // The calm stride itself minus ¼ beat (stride 2 below ~53 BPM).
    final st = _barCadence.stride > 0 ? _barCadence.stride : 4;
    return nowMs - _lastColorSwapMs < (st - 0.25) * 60000.0 / _bpm;
  }
  EgState get egState => _evidenceGate.state;

  /// Brightness multiplier the gate asks for (1.0 = normal).
  double get calmBrightnessScale =>
      _evidenceGate.brightnessScale * _heardBrt * (_calmNow ? _calmDim : 1.0);

  /// Every resolved beat: the state it left the gate in (window shares
  /// `eg_a`…`eg_d`), whether that beat was confirmed by a heard onset, the
  /// offset of the nearest regular onset when it was NOT (NaN = none within
  /// 4× the window) and the reason code behind the state (`init` while off).
  void Function(
    EgState state,
    bool confirmed,
    double missOffsetMs,
    String reason,
  )? onEgBeat;

  /// Telemetry only (2026-09-28): was each BarCadence swap heard? Resolved
  /// one search window after its beat — see [SwapHearingProbe].
  final SwapHearingProbe _hearing = SwapHearingProbe();
  void Function(SwapHearing h)? onSwapHeard;

  /// Every committed BarCadence swap: the phase source that steered it
  /// (`op` onset tracker, `pll` native PLL, `clk` Dart BeatClock, `fly` the
  /// analyzer's flywheel; with `bl_phase_live` also `nb` / `b01` / `osf` /
  /// `bass` / `free`), [BarCadence.strideWhy] and the fire lead it was
  /// scheduled with (ms).
  void Function(String phaseSrc, String strideWhy, double leadMs)? onBlSwap;

  /// Telemetry only: every BarCadence flywheel beat, at the instant the beat
  /// itself is expected (fire target + lead), and every frame with a heard
  /// onset (native OSF edge, native isBeat edge, BeatPresence regular edge)
  /// with the raw OSF value.
  void Function(double beatMs)? onBarBeat;
  void Function(bool osfEdge, bool nbEdge, bool regular, double osf)?
      onHeardOnset;

  /// Every pulse-clarity measurement (~2 per second): the clarity, the lag it
  /// peaked at (ms) and the `bl_dh_rate` shadow level as a stride (1 tempo,
  /// 2 half, 4 bar, 8 two bars; null before a full window), flag on or off.
  void Function(double clarity, double lagMs, int? stride)? onDensity;

  /// The heard-pulse meter (read-only: eval harness, telemetry).
  DensityHeard get densityHeard => _density;
  int _barBeats = 0;

  void _barBeatCheck() {
    if (_barCadence.beats == _barBeats) return;
    _barBeats = _barCadence.beats;
    onBarBeat?.call(_barCadence.lastBeatMs);
  }

  /// The gate changed state (`eg_state`).
  void Function(EgState from, EgState to)? onEgState;

  /// Once per closed bar: the stride in force — or, with `evidence_gate` off,
  /// the one it WOULD be (shadow) — and the level behind it.
  void Function(int stride, JumpSize level)? onStrideBar;

  /// The (shadow) stride changed: `sl_stride_chg` (the event name is kept so
  /// the webapp's history stays comparable).
  void Function(int from, int to, JumpSize level)? onStrideChange;

  void _strideShadowBar() {
    final level = _sectionLevel.strideLevel;
    final tempo = _barCadence.stride;
    // The stride in force, or — with the flag off — the one the calm mode
    // WOULD ask for. The override is null while the flag is off, so with the
    // flag off the shadow is the tempo rule.
    final st = sectionStrideOverride ?? tempo;
    if (st <= 0) return;
    onStrideBar?.call(st, level);
    if (_lastShadowStride > 0 && st != _lastShadowStride) {
      onStrideChange?.call(_lastShadowStride, st, level);
    }
    _lastShadowStride = st;
  }

  /// Every shown swap, with the jump it would render (logged even when off).
  void Function(JumpSize size, bool hard)? onJumpSwap;

  /// The colour to fill this frame: always exactly A or B, a clean cut.
  /// Owner, after 63f72239 (+85): the soft blend (OKLab, 80–200 ms) read as
  /// "blocky" on the phone — removed from every path. `sl_jump` keeps its
  /// telemetry (sl_hard / sl_soft = what it WOULD have drawn) only.
  Color _jumpBase(Color a, Color b, double deltaTimeMs) => _showingA ? a : b;

  /// Which solid colour is currently shown (A or B). Exposed so the render
  /// loop can detect a swap and wake from its idle repaint rate — between
  /// swaps this effect draws a constant fill, so nothing else changes.
  bool get isShowingA => _showingA;

  /// True while a per-swap brightness pulse is visibly decaying on screen.
  /// Bypasses the 4 fps idle throttle so the pulse decay renders smoothly
  /// at full vsync (60/120 fps) without stuttering or looking wooden.
  bool get isPulseAnimating => _pulseGain > 0.0 && _vsm.intensity > 0.01;

  /// True when the current audio frame or recent history indicates silence.
  bool get isSilent => _evidence.isSilent || _silentFrame;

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
  ///
  /// With [nowMs] and `gs_flip_floor_enabled` on, the change passes the
  /// shared-grid photosensitivity floor ([GridFlipFloor]): a flip inside 334 ms
  /// of the previous one waits (call [tickHostSwap] every frame) instead of
  /// strobing. Without [nowMs], or with the flag off, it writes straight
  /// through exactly as before.
  void applyHostSwap(bool showingA, {int? nowMs}) {
    if (_evidence.isSilent || _silentFrame) {
      return;
    }
    if (nowMs == null || !gridFlipFloor.enabled) {
      final was = _showingA;
      _showing = showingA;
      if (nowMs != null) {
        gridFlipFloor.offer(target: showingA, current: was, nowMs: nowMs);
      }
      return;
    }
    final v = gridFlipFloor.offer(
        target: showingA, current: _showingA, nowMs: nowMs);
    if (v != null) _showing = v;
  }

  /// Per-frame release of a flip [applyHostSwap] had to hold back.
  void tickHostSwap(int nowMs) {
    if (!gridFlipFloor.enabled) return;
    final v = gridFlipFloor.tick(current: _showingA, nowMs: nowMs);
    if (v != null) _showing = v;
  }

  /// Shared-grid flip floor (`gs_flip_floor_enabled`, dark).
  final GridFlipFloor gridFlipFloor = GridFlipFloor();




  /// BPM-aware dynamic minimum gap between color swaps.
  /// Set in onAnalyzedAudio to 78% of the beat interval so only one swap
  /// per beat is physically possible (replaces the old static 220ms floor).
  /// Floor is 350ms (≈ 2.86 Hz) to stay below the WCAG 2.3.1 3 Hz limit.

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

  /// §11.6 — `(beatInBar, parked)` for every committed colour swap.
  void Function(int beatInBar, bool parked)? onSwapBar;
  void Function(String reason)? onSwapBlocked;

  /// Every committed colour swap, on the AUDIO clock, with the lead that was
  /// actually applied to produce it.
  ///
  /// `audioTsMs` is `a.raw.timestamp` — the native stamp of the frame that
  /// caused the swap — NOT a wall-clock reading taken in the paint loop. The
  /// shadow grid's ticks live on that same clock, so this is the only pair of
  /// instants in the app that can be subtracted from each other at all.
  /// `appliedLeadMs` is what went into the chain this frame, so the musical
  /// instant the swap was aiming at is `audioTsMs - appliedLeadMs`.
  void Function(int audioTsMs, double appliedLeadMs)? onSwapAudioInstant;

  /// The lead handed to the chain on the most recent step (ms).
  double _appliedFireLeadMs = 0;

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

  /// Effective colour stride in force this frame — `ColorMetronome.stride` on
  /// the `cm` path, the folded/density/weak stride on the chain path. Both are
  /// tracked because either can own the cadence depending on the material.
  int _cadenceStride = 0;

  /// Fired when the effective colour stride changes. Marks the telemetry window
  /// so a cadence change is not misread as jitter: a window that holds half its
  /// gaps at one beat and half at two is bimodal by construction, and
  /// `swap_interval_cv` will report that as a large number even though the
  /// behaviour was correct. The windows are marked, never dropped — filtering is
  /// the reader's decision. After GridEngine this becomes an `epoch_id` change.
  void Function()? onCadenceChange;

  /// BarCadence transition telemetry (2026-09-26): `coast_start`,
  /// `coast_end`, `antiphase_flip`, `bl_regular`. See
  /// SessionEventLogger.logBarEvent.
  void Function(String event, Map<String, Object> fields)? onBarEvent;

  /// Onset-phase telemetry, once per BarCadence swap and whether or not
  /// `bl_onset_phase` is on (shadow): onset phase minus PLL phase (beats,
  /// −0.5…0.5), onset confidence, and whether it steered.
  void Function(double diff, double conf, bool trusted)? onOnsetPhase;

  /// Shadow onset candidates, once per BarCadence swap: name → confidence.
  void Function(Map<String, double> conf)? onOnsetCandidates;

  /// Raw grid (native PLL) phase at each BarCadence swap → `pll_sd`.
  void Function(double phase)? onPllPhase;

  void _noteCadence(int stride) {
    if (stride == _cadenceStride) return;
    // The first observation seeds the value; it is not a change.
    final seeded = _cadenceStride != 0;
    _cadenceStride = stride;
    if (seeded) onCadenceChange?.call();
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

  /// Musical-stride calculation for the shared grid, respecting [strideCap]
  /// and note density (OnsetDensityCadence).
  int gridStride(double bpm, int current) {
    if (_densityCadence.enabled && _densityCadence.stride > 1) {
      if (_calmNow && _densityCadence.stride < 2) return 2;
      return _densityCadence.stride;
    }
    if (_barCadence.strideCap && bpm > 0 && bpm <= _barCadence.capBpm) {
      if (_calmNow) return 2;
      return 1;
    }
    return strideForBpm(bpm, current);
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

  /// §4.2-b on the live path: the start-up runs in the SAME band as the
  /// settled cadence (dark launch `se_startup_band`).
  ///
  /// Every damper on this path requires a LOCKED clock — the phase guard, the
  /// colour fold and the downbeat anchor all test `beatClockState == locked`.
  /// Before the lock there is therefore nothing at all between a FIRE and a
  /// colour swap, and the cadence runs at one swap per fired beat; at the
  /// instant of the lock three dampers engage at once and the cadence STEPS
  /// down. That step is the visible thing: fast at the start, then it shifts.
  ///
  /// The floor removes the near half of it by putting the start-up inside the
  /// same 560 ms band the settled state uses, from the first swap that has a
  /// tempo to stand on. It only ever RAISES the stride, so it cannot speed
  /// anything up, and with no tempo (`bpm <= 0`) it does nothing at all — the
  /// first seconds of a session are unchanged by construction.
  ///
  /// It does NOT claim to remove the whole step: the settled cadence is 3.0-4.0
  /// beats because `pg` parks 40 % of the decisions (§6.2.3), and a start-up
  /// that imitated that would be imitating the defect the grid is there to
  /// remove.
  int startupStrideFloor({
    required double bpm,
    required bool locked,
    required int current,
  }) {
    if (!_startupBandEnabled || locked) return current;
    final n = strideForBpm(bpm, current);
    return n > current ? n : current;
  }

  /// `se_uc_locked_only` on the live path — may the chain commit a COLOUR in
  /// this clock state? See [_ucLockedOnly] for why the flag exists.
  ///
  /// `!_ucLockedOnly` is tested first so a null column is a short circuit and
  /// the locked path is byte-identical to today either way (the second term is
  /// true whenever the state is locked).
  bool ucColourAllowed(BeatConfidence state) =>
      !_ucLockedOnly || state == BeatConfidence.locked;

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
  double _beatAlignmentPhase(AnalyzedAudio a) => ShowClock.alignmentPhase(a);

  bool _usesBeatPhase(AnalyzedAudio a) => ShowClock.usesBeatPhase(a);

  /// Which phase BarCadence was fed ([onBlSwap]). `beatPhase` IS the native
  /// PLL phase unless `aa_unified_clock` hands it to the Dart BeatClock; the
  /// analyzer assigns it unchanged, so equality tells the two apart.
  String _phaseSource(AnalyzedAudio a, bool onsetSteer) {
    if (onsetSteer) return 'op';
    if (!_usesBeatPhase(a)) return 'fly';
    final n = a.raw.nativeBeatPhase;
    return n != null && n == a.beatPhase ? 'pll' : 'clk';
  }

  /// A committed BarCadence swap: register its beat for [_hearing] and report
  /// what drove it. [path]: `in` the grid is steering, `fw` the flywheel runs
  /// on its own (grid distrusted, or no crossing for 1.5 beats), `co` coast.
  /// Where the beat of the last grid or hit change came from (`bl_ps`), for
  /// the show log; also while Flash follows this Basic unseen.
  String lastPhaseSource = '';

  void _noteBlSwap(int nowMs, String path, String phaseSrc) {
    lastPhaseSource = phaseSrc;
    _hearing.noteSwap(beatMs: nowMs + _appliedFireLeadMs, path: path);
    onBlSwap?.call(phaseSrc, _barCadence.strideWhy, _appliedFireLeadMs);
  }

  int _prevSwapMsForSpacing = 0;
  // ── Equal-spacing smoother (Item B) ──────────────────────────────────────
  // Tracks last 3 inter-swap gaps. When the ratio max/min is high (clusters
  // followed by long droughts) we apply a small, bounded multiplier on
  // the swap min gap — at most 1.15× — so the next swap is delayed slightly,
  // smoothing the visual rhythm. Capped low so we can NEVER block a real
  // beat for more than ~50 ms past its natural fire time, preserving the
  // "no zatikanje" guarantee.
  final List<int> _recentGaps = <int>[];
  static const int _recentGapsMax = 3;
  // The shortest comfortable effective swap interval.  Below this we step the
  // stride up (skip to every 2nd/4th beat).  560 ms ⇒ the N=1→N=2 boundary
  // sits near 120 BPM.
  double _strideBandMinMs = 560.0;
  /// §4.2-b on the live path. Dark: 0 = the start-up is unchanged.
  bool _startupBandEnabled = false;
  // Hysteresis half-width around the boundary so a BPM hovering near 120 does
  // not flip-flop between every-beat and every-2-beats.  ±40 ms ⇒ dead-band
  // roughly 100–120 BPM.
  double _strideHystMs = 40.0;
  // ── Beat-phase proximity gate ────────────────────────────────────────────
  // "Is this candidate close enough to the actual beat to be musical?"  Any
  // non-PLL-edge trigger (strong bypass, pulse heuristics, flywheel groove)
  // must land within [±_phaseProximity] of phase 0 / 1 or it is rejected.
  // This is the single biggest defence against snare / hi-hat over-firing.
  // ── Cadence regulator ────────────────────────────────────────────────────
  // Tracks recent swap rate and drops the cadence to half-time or bar-only
  // when the music is busy enough that per-beat swaps feel like flicker.
  // Zero cost when cadence == full (just one boolean + one integer read).
  final SwapCadenceRegulator _cadence = SwapCadenceRegulator();
  // ── Acoustic evidence ─────────────────────────────────────────────────────
  // Tracks whether audio is actually present right now.  Every predictive
  // swap path (flywheel fallback, pre-schedule, strong-relative) consults
  // this before firing so the flywheel can't fabricate beats during silence
  // and so masked passages still get predictive rescue.
  final AcousticEvidence _evidence = AcousticEvidence();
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
  // ── v1.1.0 Phase 2: predict-correct beat scheduler (shadow mode) ──────────
  // Observes BPM + onset edges from AnalyzedAudio and runs the new phase-
  // locked scheduler **in parallel** with the existing swap pipeline.  Its
  // ticks are reported to BetaTelemetryService.onV2WouldSwap so we can
  // compare gate cadence against actual swaps in session reports.  The gate
  // does NOT block, force, or otherwise alter the visual — pure observation.
  // Promoted to the active path once telemetry confirms gate cadence ≪
  // current swap_count under octave-error conditions.
  final BeatSchedulerGate _v2Gate = BeatSchedulerGate();
  // Last frame's predicted beat-fire time (nowMs + msToNextBeat). 0 means
  // we have no current prediction (searching, between beats, or right
  // after a beat fired — reset on edge so we don't double-count).
  int _predictedNextBeatMs = 0;

  int _lastAudioTimestampMs = 0;   // previous frame timestamp for dt-based EMA

  /// One rising edge per beat cycle — avoids counting the same PLL beat across
  /// many consecutive feature frames as multiple swaps.
  bool _beatHeld = false;

  final _fillPaint = Paint();

  void _logBlock(String r)  { BeatProbe.instance.onBlock(r); BetaTelemetryService.onSwapBlocked(r); final cb = onSwapBlocked; if (cb != null) cb(r); }
  void _logPhase(AnalyzedAudio a) {
    final cb = onSwapPhase;
    if (cb != null) {
      // The beat this swap is FOR, not the one the clock has already left —
      // see [swapOnDownbeat] for the 2.9 % artifact this replaces.
      cb(
        a.beatPhase,
        swapOnDownbeat(
          phase: a.beatPhase,
          beatInBar: a.beatInBar,
          beatsPerBar: a.beatsPerBar,
        ),
        _snrBucket(a),
      );
    }
    final qc = onSwapQuality;
    if (qc != null) {
      qc(a.beatPhase, a.bpm, a.bpmConfidence,
          a.beatClockState == BeatConfidence.locked);
    }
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
  // Hold colour through musical gaps, breakdown pauses, or pre-drop silence. se_wd_gap_hold.
  bool _wdGapHold = false;
  double _wdGapMaxHoldMs = 25000.0;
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
  // Lives in the ShowClock since issue-123 step 4 (one loop for the show);
  // fed and read here exactly as the private instance was.
  AdaptiveFireLead get _adaptiveLead => _clock.adaptiveLead;
  // Quiet-level fire lead boost to cancel shallow-onset acoustic lag.
  // Dark-launch OFF (enabled remotely via afl_quiet_boost=1).
  bool _quietLeadBoostEnabled = false;
  double _quietLeadBoostMs = 25.0;
  double _quietRmsThresh = 0.18;
  double _lastAudioRms = 0.0;
  // Soft-attack fire lead compensation for non-bass/piano/acoustic attacks (Issue 51).
  // Dark-launch OFF (enabled remotely via bl_soft_attack_lead_ms > 0).
  double _softAttackLeadMs = 0.0;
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

  /// The part of the lead that belongs to the GROUP (ms).
  ///
  /// Anticipation of the beat: the same physical quantity on every phone in the
  /// room, and therefore the only part that may be compared across phones. This
  /// is what the host publishes and what the +/-[_sharedLeadMaxDevMs] guard
  /// judges. It always reports the LOCAL loop's lead, so a host can never echo
  /// a client's adopted value back into the group.
  double get sharedFireLeadMs {
    var lead = _leadAutoEnabled ? _adaptiveLead.effectiveLead(_fireLeadMs) : _fireLeadMs;
    if (_quietLeadBoostEnabled && _lastAudioRms > 0 && _lastAudioRms < _quietRmsThresh) {
      final quietFrac = (1.0 - (_lastAudioRms / _quietRmsThresh)).clamp(0.0, 1.0);
      lead += quietFrac * _quietLeadBoostMs;
    }
    if (_softAttackLeadMs > 0.0 && _clock.phaseSource != 'bass' && _clock.phaseSource != 'b01') {
      lead += _softAttackLeadMs;
    }
    return lead;
  }

  /// The part of the lead that belongs to THIS DEVICE (ms).
  ///
  /// The unreported input latency this phone measured for itself (§10.1). It is
  /// not a property of the music or of the group, and two phones are EXPECTED
  /// to differ here — that is the whole reason the measurement exists. It is
  /// never published and never judged; it is added locally, after the guard.
  double get deviceLeadOffsetMs => _latCalEnabled ? _calLatencyLeadMs : 0.0;

  /// The lead this effect feeds the chain right now (ms) — the two parts
  /// together.
  ///
  /// **The two were one number until 15. 9. 2026, and the guard judged the
  /// sum.** A phone with a 50 ms calibration offset and a phone with none have
  /// sums 50 ms apart even when their adaptive leads agree exactly, so the
  /// +/-30 ms guard rejected the host's lead and the shared-lead mechanism
  /// silently fell back to local adaptation — the failure it exists to prevent.
  /// The reverse is worse: two calibration offsets that happen to cancel let
  /// the guard ACCEPT a host lead that is genuinely far from this phone's own.
  /// A guard that judges a sum of two unrelated quantities judges neither.
  double get effectiveFireLeadMs => boundedLead(sharedFireLeadMs);

  /// True when local [AdaptiveFireLead] has converged and is not overridden by
  /// a group host's shared lead — safe to sample for per-device lead learning.
  bool get isFireLeadConverged =>
      _leadAutoEnabled && !sharedLeadActive && _adaptiveLead.isConverged;

  /// The two parts summed and bounded — the ONE place the ceiling is applied,
  /// because both the solo getter above and the group branch in [beatTrigger]
  /// route through it (§17.1).
  ///
  /// **Each term was clamped and the SUM was not.** `maxLeadMs` (120) governed
  /// only the closed-loop leg and `se_lat_cal_max_ms` (up to 400) only the
  /// calibration leg, so a stored 252 ms offset fired 292 ms early — straight
  /// through the gap between the two ceilings.
  ///
  /// The calibration is OPEN-LOOP with an offset that cannot be verified on one
  /// device without a camera, and the closed loop is structurally blind to the
  /// quantity it corrects: goff = (onset + L) − (grid + L), so a constant
  /// capture latency L is absent from the loop's error signal and no later
  /// stage corrects a wrong L. Unbounded-unverifiable and bounded-unverifiable
  /// are not the same risk. The bound is the loop's own — deliberately NOT a
  /// new lever, because a ceiling that needs its own tuning is the problem
  /// again one level up.
  @visibleForTesting
  double boundedLead(double sharedMs) => (sharedMs + deviceLeadOffsetMs)
      .clamp(_adaptiveLead.minLeadMs, _adaptiveLead.maxLeadMs);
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

  /// `se_silent_adaptive` (2026-10-01, dark): "silent" for BeatPresence and
  /// the evidence gate is the adaptive [_rmsGate] being shut (last frame's
  /// state; it is updated further down the frame) instead of raw rms < 0.004.
  /// Measured: at −26 dB the d1 groove reads raw rms 0.0014 with the native
  /// OSF crossing 0.55 on 4.6 % of frames — the same as at full level — yet
  /// every edge was dropped as "silent", `bl_heard` heard nothing and the
  /// colour held 13–30 s. The phone at night read rms p10 0.002. An absolute
  /// level depends on each phone's microphone; the adaptive gate follows the
  /// room's own floor (work/issue-7.md).
  bool _silentAdaptive = false;
  bool _silentFrame = false;
  // How far the fill is lerped toward white at pulse peak (VSM intensity 1.0).
  // Remote-tunable via se_pulse_gain; 0.0 disables the whitening entirely.
  //
  // §12.6 — the compile-time default is the only value that is guaranteed to
  // run. 0.30 was the tuned A/B value and it was wrong to leave here: every
  // dsp_version_config row on all 16 versions carries se_pulse_gain = 0, so
  // nothing ever wanted 0.30 in the field — but a build that reads no config
  // gets it anyway. 1.6.0+42 was such a build, and the measured drawn colour
  // was lerp(palette, white, t) with t up to 0.27, in direct breach of
  // §18.6-a. The safe value and the shipped value are now the same number.
  double _pulseGain = 0.0;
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
  /// Compile-time default of [_phaseGuardEnabled], as a numeric flag.
  ///
  /// Exposed so the session log can report the arm the app ACTUALLY ran, not
  /// only the value the server sent. When `se_phase_guard_enabled` is absent
  /// from the row the `pg` field is absent too, while the app still runs this
  /// default — §12.6: the code default is the only guaranteed value.
  static const double kPhaseGuardDefaultFlag = 1.0;

  bool _phaseGuardEnabled = kPhaseGuardDefaultFlag >= 0.5;
  double _phaseGuardProx = 0.25;

  /// `se_pg_window_lead` — derive the commit window from the effective lead in
  /// milliseconds instead of from a fixed fraction of the beat. See
  /// [pgWindowProx] for why the two units cannot both be right at more than one
  /// tempo. Dark launch OFF: off returns [_phaseGuardProx] unchanged.
  bool _pgWindowFollowsLead = false;

  /// `se_pg_lag_skip_parked` — exclude a parked commit from the lag sample.
  /// Dark launch OFF; see [_sampleCommitLag] for why it must not ship alone.
  bool _pgLagSkipParked = false;

  /// `se_pg_window_margin_ms` — how far the window must exceed the effective
  /// lead. Named rather than folded into a constant because it is the only
  /// thing that keeps an adaptive lead inside a window that follows it.
  double _pgWindowMarginMs = 10.0;

  /// Test seams for the G1 package — the flags are private because nothing in
  /// the app reads them, but a test that cannot see them cannot prove the dark
  /// launch is inert.
  @visibleForTesting
  bool get debugLagSkipParked => _pgLagSkipParked;

  @visibleForTesting
  bool get debugWdGapHold => _wdGapHold;

  @visibleForTesting
  double get debugMinLeadMs => _adaptiveLead.minLeadMs;

  /// The late half-width this frame would use — the seam for the
  /// symmetric-widening defect, which is invisible from outside otherwise.
  @visibleForTesting
  double? get debugProxLate => _pgWindowFollowsLead
      ? (_phaseGuardProxLate ?? _phaseGuardProx)
      : _phaseGuardProxLate;

  /// The LATE half-width to use this frame, in beat fractions.
  ///
  /// **It must never inherit the lead-derived early width.** [pgWindowProx]
  /// widens the EARLY side so the lead fits inside it, and `commitWindowHit`
  /// falls back to `proxLate ?? prox` — so passing the derived value while the
  /// late side is null widened BOTH sides symmetrically. That is not what G1
  /// was for, and it is measurably worse.
  ///
  /// Measured on four build-68 sessions, 2026-09-19, 606 locked windows. The
  /// late peak (`sphase` b0+b1) rose **monotonically with how much the derived
  /// prox grew**, which is the mechanism rather than a correlation:
  ///
  ///     band        prox today -> derived    b0+b1
  ///     < 106 BPM       0.150 -> 0.124       36.1 -> 37.4   (flat; narrower)
  ///     106-140         0.150 -> 0.196       18.3 -> 24.8   (+6.5)
  ///     > 140           0.150 -> 0.267       19.4 -> 36.5   (+17.1)
  ///
  /// The early side did its job in every band — b7 collapsed 26.0 -> 5.6 in the
  /// main band and 25.9 -> 4.3 in the fast one — so the fix is to stop the late
  /// side following it, not to undo the derivation.
  double? _effPhaseGuardProxLate(AnalyzedAudio a) => _pgWindowFollowsLead
      ? (_phaseGuardProxLate ?? _phaseGuardProx)
      : _phaseGuardProxLate;

  /// The early half-width to use this frame, in beat fractions.
  double _effPhaseGuardProx(AnalyzedAudio a) => pgWindowProx(
        enabled: _pgWindowFollowsLead,
        leadMs: effectiveFireLeadMs,
        marginMs: _pgWindowMarginMs,
        beatMs: a.bpm > 0 ? 60000.0 / a.bpm : 0.0,
        fallbackProx: _phaseGuardProx,
      );
  double _phaseGuardExpiryBeats = 1.5;

  // Trailing half of the commit window (se_phase_guard_prox_late). Null keeps
  // the window symmetric, i.e. exactly the 1.4.9 behaviour.
  double? _phaseGuardProxLate;
  /// `se_pg_drifting`. Lets the mid-beat guard judge a DRIFTING grid too — see
  /// [pgGuardScope] for why never a searching one.
  ///
  /// The pre-lock defect is the phase, not the rate: measured on 1.6.2+61, the
  /// unlocked cadence runs at 51.6 commits/min against the locked 44.2, so it
  /// is not fast — but 24.9 % of drifting swaps land in the middle half of the
  /// beat against 2.0 % locked. Every damper that would fix that is locked-only
  /// (this guard, the colour fold, the downbeat anchor), so before the lock
  /// there is nothing at all between a FIRE and a colour swap.
  ///
  /// This moves a mid-beat colour to the next grid edge rather than removing
  /// it: the park always commits, at the edge or at the bounded expiry, and the
  /// brightness still pulses where it was parked. That is the structural
  /// difference from [_ucLockedOnly], which took the colour away and left the
  /// screen standing still. Dark launch OFF.
  bool _pgDriftingEnabled = false;

  /// `cm_drifting`. Let the colour metronome own the cadence while DRIFTING,
  /// not only while locked. Today the start-up shows two different phases
  /// before the settled one: watchdog while searching, then the raw chain
  /// (`uc`) at every due beat while drifting — session e580b5e4 (1.6.6+73)
  /// drifted 5.8 → 14.9 s with `uc` bursts of 3 swaps/s at 187 BPM — and only
  /// then the metronome. With this on, drifting already runs the locked
  /// cadence, so the lock changes nothing visible. Scope via [pgGuardScope]:
  /// never searching, for the same reason the phase guard never judges it.
  /// The metronome keeps its own `minConf` floor, so a session that never
  /// locks (d09df513, conf 0.56–0.78) is served by it instead of going dark
  /// the way `se_uc_locked_only` did. Dark launch OFF.
  bool _cmDrifting = false;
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

  /// `cm_bar_lock`: one rule for when the colour changes — see [BarCadence].
  /// While it is in charge, the metronome tick, the chain's colour and the
  /// phase-guard park are all bypassed; the chain still pulses the brightness.
  /// Dark launch OFF.
  // BarCadence (strideCap, symmetryGuard on) lives in [_clock].

  // ── fast_start (2026-09-26, dark) ────────────────────────────────────────
  // Offline start-up (live 1.6.7 config): the Dart IOI tempo is there after
  // 0.3–1.9 s, the clock reaches drifting/locked after 1.4–13 s or not at
  // all in 15 s (b3_124_house, d2_120_calm, t2, x1, x2). Until then the old
  // path shows a watchdog swap, a chain swap and pulses, then BarCadence
  // starts over — the visible "two phases" at the start. With the flag:
  // colour A holds until the first Dart tempo, then BarCadence runs on the
  // Dart IOI tempo and phase; when the clock comes into scope the SAME
  // flywheel continues on the grid (no reset, the grid pulls it at its
  // normal gain). Watchdog and old path stay the never-freeze net: if no
  // Dart tempo arrives within [_fsDeadlineMs] the old start runs as before.
  bool _fastStart = false;
  static const int _fsDeadlineMs = 5000;
  int _fsFirstMs = -1;
  bool _fsStarted = false; // BarCadence has fired on the Dart tempo
  bool _fsHanded = false; // done: in scope once, or the deadline passed
  bool _fsParked = false; // set aside for a master clock with no beat yet

  /// One frame of the fast start. True = handled (the rest of the frame is
  /// skipped: no old-path swaps, no pulses). False = hand over for good.
  bool _fastStartFrame(AnalyzedAudio a, int nowMs) {
    if (!(_barLock && _metronome.enabled)) {
      _fsHanded = true;
      return false;
    }
    final state = a.beatClockState;
    // No `_evidence.isSilent` here: the evidence is updated further down
    // the frame, which a fast-start frame never reaches — a silent start
    // would freeze it "silent" and the hand-over could never happen. Silent
    // frames are already gone at the rms gate.
    final inScope = state != BeatConfidence.searching &&
        pgGuardScope(state: state, driftingEnabled: _cmDrifting) &&
        a.bpmConfidence >= _metronome.minConf;
    if (inScope) {
      // The clock is ready: let the frame through to the BarCadence block,
      // which marks the hand-over and carries the SAME flywheel on under the
      // grid. The wake swap and the beat-less path stand aside until then —
      // the regime debounce holds the chain "beat-less" for ~1.5 s after the
      // clock is ready (b3_124_house: textural pulses 1.2–2.5 s).
      return false;
    }
    final startBpm = a.dartBpm > 0 ? a.dartBpm : (a.bpm > 0 ? a.bpm : 0.0);
    final startPhase = a.dartBpm > 0 ? a.dartBeatPhase : a.beatPhase;
    if (startBpm > 0) {
      _barCadence.sectionStride = sectionStrideEnabled;
      _barCadence.overrideCapMs = _density.rateEnabled ? _density.capMs : 0;
      _barCadence.strideOverride = sectionStrideOverride;
      if (_clock.tickFastStart(
        a: a,
        nowMs: nowMs,
        phase: startPhase,
        bpm: startBpm,
        leadMs: _appliedFireLeadMs,
      )) {
        _fsStarted = true;
        _barNoteSwap(nowMs);
        _commitUnifiedSwap(nowMs, a, forced: true, path: 'fs');
      }
      return true;
    }
    // No Dart tempo yet: hold A until the deadline, then the old start.
    return _fsHolding(nowMs) || _fsStarted;
  }

  bool get _fsActive => _fastStart && !_fsHanded;
  int _firstFrameMs = -1;
  int _masterHeldMs = -1;
  bool _cfgApplied = false;
  /// Owner rule (2026-09-26, after +82 db56b7f2): while BarCadence leads —
  /// in scope, coasting, or the fast start running — the colour changes ONLY
  /// on its tick. The wake swap and the beat-less (textural) path stand
  /// aside; the watchdog stays as the never-freeze net only (it fires only
  /// after a 4.5 s hold, which a running BarCadence never leaves).
  bool barCadenceLeads(int nowMs) {
    if (!(_barLock && _metronome.enabled)) return false;
    if (_clock.masterHasBeat) return true;
    if (_fsActive && _fsStarted) return true;
    final activeMs = _clock.activeMs;
    if (activeMs < 0) return false;
    // In scope now (this or the previous frame) — even before the flywheel
    // has seen its first beat and counts as running.
    if (nowMs - activeMs <= 100) return true;
    // Coasting on the last tempo.
    final window = _barCadence.coastMs > 1000 ? _barCadence.coastMs : 1000;
    return _barCadence.running && nowMs - activeMs <= window;
  }

  /// fast_start is still holding colour A: no Dart tempo yet, deadline open.
  bool _fsHolding(int nowMs) {
    if (!_fastStart || _fsHanded || _fsStarted) return false;
    if (_fsFirstMs < 0) _fsFirstMs = nowMs;
    if (nowMs - _fsFirstMs >= _fsDeadlineMs) {
      _fsHanded = true;
      return false;
    }
    return true;
  }
  bool _pulseCap = false; // pulse_cap
  int _apFlips = 0;
  int _prFlips = 0; // bl_pr: PhaseResolver.flips already reported
  // Coast / re-adaptation telemetry.
  int _barResumes = 0;
  // src_mismatch episode (native PLL tempo vs arbiter tempo), counted even
  // with bl_src_consistency off so the field shows how often it happens.
  int _srcMismatchSinceMs = -1;
  double _srcMismatchRatio = 0;
  final List<int> _barRecentSwaps = <int>[];
  // The phase trackers, the anti-phase test, PhaseSourceSelector and
  // PhaseResolver live in [_clock] (issue-123).
  // bl_heard: no heard onset, no BarCadence swap.
  final HeardGate _heard = HeardGate();
  bool _heardOnset = false;
  bool _prevNatBeat = false;
  double _heardBrt = 1.0;

  // bl_dh_rate: how often BarCadence swaps follows the heard pulse. The
  // clarity and the shadow level are measured always (telemetry).
  final DensityHeard _density = DensityHeard();
  bool _barLock = false;
  /// `bl_heard_grid_lock` (issue-47): when true, forbids blh forced swaps
  /// while BarCadence actively leads the grid in CONFIDENT PULSE.
  bool _blhGridLock = false;

  @visibleForTesting
  bool get debugBlhGridLock => _blhGridLock;

  @visibleForTesting
  BarCadence get debugBarCadence => _barCadence;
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
  double _prevHeardBandE = 0.0;
  int _lastKickOnsetMs = -1;

  /// Colour stride from measured note density (se_density_cadence, dark launch
  /// OFF ⇒ stride 1). Dense material (a piano running sixteenths) widens the
  /// cadence to the bar subdivision that fits; a backbeat leaves it at 1.
  final OnsetDensityCadence _densityCadence = OnsetDensityCadence();

  /// se_weak_stride. Lets the evidence path share the metronome's weak-evidence
  /// stride floor (cm_weak_osf_knee). Session c77053b7 (2026-09-06, 1.4.9, 35
  /// min, quiet/jazz material) with the knee live on `cm` alone:
  ///
  ///     good ratio   uc/beat   cm/beat   total/beat
  ///     0.38          0.71      0.31        1.04
  ///     0.87          0.36      0.39        0.76
  ///
  /// r(good ratio, cm/beat) = +0.098 — the knee flattened its own path — but
  /// r(good ratio, uc/beat) = -0.285: the freed beats went straight to `uc`, so
  /// the total rate never moved. The detector's own threshold sinks on unclear
  /// material (r(good ratio, avg_thresh) = +0.514), manufacturing the onsets
  /// `uc` fires on. Damping the cadence is the safe end to fix; raising the
  /// threshold floor would re-create the stall this session was free of.
  bool _weakStrideEnabled = false;

  /// se_beat_refractory. At most one visual event per grid beat, whichever path
  /// reaches the screen first. Every cadence knob so far has been measured on
  /// swaps/beat, which is not what the eye counts: a swap withheld by the
  /// stride still calls `_vsm.trigger(1.0)`, so it becomes a white flash of the
  /// same weight. Over the three 2026-09-07 sessions (28 049 locked beats,
  /// median 124 BPM):
  ///
  ///     swaps/s 1.23 + pulses/s 1.14 = 2.37 visual events/s
  ///                                  = 1.15 per beat, one every 0.42 s
  ///
  /// More than one per beat, because `uc` and `cm` are independent controllers
  /// on one output and both may commit inside the same beat. `se_weak_stride`
  /// cut swaps/s by 20 % and the visual rate by 6 % for exactly this reason.
  /// This gate is the missing shared floor: fraction of a beat that must pass
  /// between any two visual events. The watchdog and the chain's anti-freeze
  /// max-hold are exempt, so the never-freeze mandate is untouched, and it is
  /// inert unless the grid is locked — without a trusted beat length there is
  /// nothing to take a fraction of. 0 = off.
  double _beatRefractoryFrac = 0.0;
  double? _beatRefractoryMaxMs;
  int _lastVisualEventMs = 0;

  /// se_grid_commit. The metronome owns the RATE, the grid owns the INSTANT:
  /// while locked, a ColorMetronome swap is parked and committed on the next
  /// grid edge instead of on the chain's lead-shifted `due`. Reuses the parked
  /// phase-guard machinery, including its never-freeze expiry.
  ///
  /// Sessions 3dfdf2f2 / 7df10429 (1.4.9) committed 97 % of colours on the `cm`
  /// path, where the mid-beat guard almost never triggered (`blocks.pg` = 0)
  /// while 27 % of swaps sat in the middle half of the beat and 44 % landed
  /// >60 ms late. Parked commits are counted as `blocks.gc` and land on path
  /// `cg`. Dark launch OFF.
  bool _gridCommit = false;
  bool _pgPendingGrid = false;

  /// True when the parked swap came from [ColorMetronome], so the commit that
  /// releases it can say so.
  ///
  /// Measured on 1.6.2 (20 sessions, 968 min locked, 2026-09-18): 28 775 of
  /// 42 566 commits — 67.6 % — were released parks, and every one of them
  /// logged as `uc`/`ucm` because the release site passes `path: null` and the
  /// fallback is the chain's own tag. `swaps.cm` counted 13 459, i.e. only the
  /// swaps the guard did NOT park, which reads as "the metronome owns a third
  /// of the colour" when it in fact originates ~99 % of it.
  ///
  /// A commit that loses its origin makes a cadence A/B unreadable — the same
  /// defect as the silence-wake swap, which also arrived here untagged.
  bool _pgFromMetronome = false;

  /// `cm_park_keep_parity` — hold a metronome park for an edge that keeps the
  /// stride grid instead of committing one beat off it. See [parkParityAllows].
  /// Dark launch OFF. Revert: cm_park_keep_parity = 0.
  bool _parkKeepParity = false;

  /// The metronome stride in force when the current park was taken. The stride
  /// can move while the park waits, and the parity that matters is the one the
  /// parked tick belonged to.
  int _pgPendingStride = 1;

  /// One `pp` tag per park rather than one per audio frame it is held.
  bool _pgParityLogged = false;

  /// se_onset_domain_fix. Which signal is compared against
  /// [AnalyzedAudio.onsetThreshold] when telling the ColorMetronome whether
  /// this grid tick carried a real onset.
  ///
  /// The threshold is a running median of `nativeOsf * gatingMask` (see
  /// BeatDetector._updateAdaptiveThreshold). The legacy comparison used
  /// `gatedOnset`, which is AutoGain-normalized `features.onset` times the same
  /// mask — a different signal on a different scale, so on every device that
  /// reports native OSF (i.e. all of them) the test compared two unrelated
  /// numbers. `cm_weak_osf_knee` rides on that test. 1 = compare in the OSF
  /// domain the threshold actually lives in. Dark launch OFF.
  bool _onsetDomainFix = false;

  /// se_hold_pulse. Whether a withheld colour still fires a full-amplitude
  /// brightness pulse. This is the flash the owner reports as "utripa
  /// prehitro": on 1.4.9 it ran at 1.14/s next to 1.23 swaps/s, so damping the
  /// colour cadence alone never reduced what the eye counts. 1 = the 1.4.9
  /// behaviour, 0 = a withheld colour is simply held.
  bool _holdPulse = true;

  /// se_uc_locked_only. Whether the chain's colour commit requires a LOCKED
  /// clock, exactly as [ColorMetronome.onTick] already does.
  ///
  /// The two gates in this file answer different questions with one variable
  /// name. The chain is handed `locked: state != searching` (the `step` call
  /// below), which inside the chain means "this frame is not the textural
  /// path's" — a ROUTING boundary, and the same `!= searching` the beatless
  /// test above uses. The metronome is handed `state == locked`, a question
  /// about TRUST. Between them sits drifting: the chain fires on every due beat
  /// there (`fireEveryBeatWhenLocked && locked`) while the metronome, the phase
  /// guard, the colour fold and the downbeat anchor are all off.
  ///
  /// Measured on 1.6.2+61, four sessions of 2026-09-18 (03f2af9a / 1b81af0b /
  /// 2a06c6ef / b88ff1eb, 204 min locked). Most of the pre-lock window is
  /// drifting, not searching — median 3.9 s against 1.3 s — and there `uc` is
  /// 79.3 % of commits at 51.6 commits/min, ABOVE the locked 44.2, with
  /// inter-swap cv 0.618 against 0.210 and 24.9 % of swaps in the middle half
  /// of the beat against 2.0 %. Searching is flat: its sphase is
  /// indistinguishable from uniform. So the start-up is not faster than the
  /// settled show, it is the same rate at a random phase.
  ///
  /// 1 = a FIRE that is not locked falls into the existing withheld-colour
  /// branch, i.e. it pulses the brightness and holds the palette. It adds no
  /// path: `strideOk && gapOk` already routes there. `se_weak_stride` (2026-09-06)
  /// tried to reach the same regime by RAISING the stride and drifting did not
  /// move (1.39 → 1.43 swaps/beat) — this takes the authority instead.
  ///
  /// Expect `swaps.uc` per minute in `clock != locked` windows to fall ~51.6 →
  /// under 10, `swaps.wd` to rise toward the 4500 ms ceiling of 13.3/min, and
  /// `ev_s` to stay near 1.44 because the withheld fires become pulses (the
  /// same transfer se_weak_stride measured: pulses/s 0.98 → 1.14). Locked
  /// windows must not move at all. Dark launch OFF.
  bool _ucLockedOnly = false;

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

  // Lowered 3000 → 1500 → 1200 ms after telemetry showed persistent freeze events.
  // 1200 ms balances: fast enough escape on dropout, slow enough to avoid false
  // pulse triggers on short transients.
  double _freezeEscapeClarityMin = 0.20;
  // Hard-freeze multiplier: a normal freeze-escape (>= _freezeEscapeMs) still
  // honors Step D off-beat discipline so the rescue swap lands on the flywheel
  // grid; only a *persistent* freeze (>= _freezeEscapeMs * _freezeHardMult)
  // breaks the phase gate unconditionally. Stops the "freeze then jump off-grid"
  // regression where a single PLL-miss gap forced an off-phase isBeat swap.


  // ── FPS tracking ─────────────────────────────────────────────────────────
  // EMA of render frame time (ms), updated in paint(), read in onAnalyzedAudio()
  // to damp visual swap rate when the device struggles to render at full speed.
  // Initialised to 16ms (≈60 Hz) so the system starts in the non-degraded state.

  // ── Silence transition tracking ──────────────────────────────────────────
  // Detects the frame when silence ends (pre-drop tension → drop hit). On that
  // transition we reset cadence to full and clear the freeze counter so the
  // first drop beat fires with maximum visual response and no throttling.
  bool _wasSilent = false;



  // ── Tunable parameters (remotely configurable via dsp_version_config) ─────
  double _warmupConfThresh    = 0.28;

  // ── Presence damping ─────────────────────────────────────────────────────
  // When acoustic presence drops below [_presenceDampThresh], the minimum gap
  // between swaps grows proportionally. This makes the visual calm down as the
  // music fades: "music gets quiet → lights get quiet." Applied multiplicatively
  // to the swap min gap so the BPM-aware gap is still the baseline.
  // At presence=0.0 the multiplier reaches (1 + thresh * scale) ≈ 2.8×.

  // ── Freeze escape energy threshold ───────────────────────────────────────
  // Raised 0.12 → 0.25 so low-level venue noise (crowd hum, stage rumble)
  // during a pre-drop silence no longer accumulates the freeze counter and
  // triggers spurious swaps during a tension build.

  // ── P0 force-swap bypass thresholds ───────────────────────────────────────
  // When the beat is unambiguously loud (native OSF + bpm confidence +
  // sub-bass all high), SwapEffect bypasses the swap min gap and the VSM
  // hold so the user always sees a swap on every strong kick.
  // Floor is 334 ms (= 3 Hz) — the WCAG 2.3.1 limit. Colour changes ARE
  // covered by the flash rule on this product: four of six shipping palettes
  // swap across ΔL 0.395–1.000, well past the 0.10 general-flash threshold
  // (table in `_absoluteMinSwapGapMs` below). 3 Hz is therefore the safety
  // ceiling, not just the perceptual sweet spot.
  // Lowered 0.55 → 0.40 after real-device telemetry (TC53E, 2026-05) showed
  // avg_conf in the 0.25–0.32 band for the entire session — the force-swap
  // bypass with conf>0.55 effectively never fired. OSF (0.78) and sub-bass
  // (0.30) remain strict so we still gate on acoustic evidence, not just BPM.
  // Raised 250 → 334 ms (4 Hz → 3 Hz). Real-device feedback showed P0 firing
  // at 4 Hz on dense drum'n'bass / DJ pitch-up read as "changes too much".

  // ── Absolute swap-rate floor (WCAG 2.3.1) ─────────────────────────────────
  // Hard floor on every swap path. Enforced at the three _commit* sites, so a
  // remote flag cannot remove it (the `se_beat_refractory = 0` lesson: that one
  // config value silently disabled the only guard _commitUnifiedSwap had).
  //
  // Raised 250 → 334 ms (4 Hz → 3 Hz) on 2026-09-13. The old comment claimed a
  // colour swap carries "no luminance change" and that 4 Hz was therefore safe.
  // Measured over the shipping palettes (WCAG sRGB relative luminance), that is
  // false for four of six — every swap on these is a general flash:
  //
  //   Glam  #FF00C0/#FFD000  ΔL 0.413    Rush  #FF1060/#00EAB0  ΔL 0.395
  //   Volt  #AEDD00/#B583FF  ΔL 0.274    Mono  #FFFFFF/#FFD9A0  ΔL 0.266
  //   Surf  #FF7A00/#00BFFF  ΔL 0.093    Barça #004D98/#A50044  ΔL 0.008
  //
  // Mono and Volt were corrected on 2026-09-13 (they were 1.000 and 0.630);
  // the floor is what protects the four that remain over the 0.10 threshold.
  //
  // WCAG counts a general flash at ΔL >= 0.10 over >25 % of the field of view;
  // a phone at arm's length in a dark room is far past 25 %. Field telemetry
  // confirmed the consequence: 4 swaps in 879 ms on Rush (1.4.9, 8 occurrences).
  // So the luminance floor applies and 334 ms is the correct value, not 250.
  //
  // Not remote-tunable by design — see FlashLimiter for the tunable layer.
  static const int _absoluteMinSwapGapMs =
      VisualStateMachine.kPhotosensitivityFloorMs;

  // ── P1 pre-scheduling ─────────────────────────────────────────────────────
  // When BeatClock is confident, we know when the next beat will land. The
  // paint loop has a measurable latency between `trigger` and on-screen
  // pixels (audio-to-pixel ≈ 20–80 ms depending on the device). If we fire
  // the swap `systemLatencyMs` before the beat, the user perceives the
  // colour change exactly on the downbeat. Guarded by `_scheduledForBeat`
  // so we never double-fire for the same upcoming beat.
  /// Target A2V delay — learned from `ps_system_latency_ms` / DspLearner; see [_psFireWindowWidthMs].
  /// Width of the "fire now" band (ms).  Wider = fewer 30Hz frames that skip
  /// the window entirely (avoids one-beat-late feel).  Remote: `ps_fire_window_ms`.
  /// 38 ms > 30 Hz frame period (33 ms) so no beat can slip through the gap.
  double _psFireWindowWidthMs = 38.0;
  /// Nudge added to [\_systemLatencyMs] for on-device tuning. Positive = fire
  /// slightly earlier (less perceived *lag*); negative = later.  `ps_schedule_bias_ms`.
  /// Default 20 ms (2026-06-30) to address perceived swap-lag-behind-beat;
  /// remote-tunable within clamp [-20, 30].
  double _psScheduleBiasMs = 20.0;


  /// Downbeat-anchor stride floor at [bpm]. Stays [_colorAnchorMinStride] while
  /// a beat is shorter than [_colorAnchorFoldMs] (too fast to watch a colour on
  /// every beat), drops to 1 otherwise. Returns the legacy floor unchanged when
  /// the fold is off (0) or the tempo is unknown.
  @visibleForTesting
  int anchorMinStrideFor(double bpm) {
    if (_colorAnchorFoldMs <= 0 || bpm <= 0) return _colorAnchorMinStride;
    return (60000.0 / bpm) < _colorAnchorFoldMs ? _colorAnchorMinStride : 1;
  }



  double _gridQuantMinMs   = 380.0; // comfortable min swap interval before folding to half-time
  double _gridQuantMargin  = 0.40;  // beats of early-jitter headroom (0 = exact beat, 1 = full beat)


  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    gridFlipFloor.applyRemoteConfig(cfg);
    basicShow.applyRemoteConfig(cfg);
    _sectionLevel.applyRemoteConfig(cfg);
    _evidenceGate.applyRemoteConfig(cfg);
    // eg_fill_beats comes from the central registry, not the module's own
    // prefix parse, so `remote_cfg n` counts it (see DspParams.egFillBeats).
    _evidenceGate.fillBeats = DspParams.egFillBeats.value.round();
    _cfgApplied = true;
    _warmupConfThresh  = (cfg['se_warmup_conf_thresh']  as num?)?.toDouble() ?? _warmupConfThresh;
    // Hard floor: post-swap blanking must never drop below 100ms regardless of remote config.
    _psFireWindowWidthMs = (cfg['ps_fire_window_ms']     as num?)?.toDouble() ?? _psFireWindowWidthMs;
    _psScheduleBiasMs   = (cfg['ps_schedule_bias_ms']  as num?)?.toDouble() ?? _psScheduleBiasMs;
    if (_psFireWindowWidthMs < 10) _psFireWindowWidthMs = 10;
    if (_psFireWindowWidthMs > 80) _psFireWindowWidthMs = 80;
    if (_psScheduleBiasMs < -20) _psScheduleBiasMs = -20;
    if (_psScheduleBiasMs > 30)  _psScheduleBiasMs = 30;
    // Groove follower — zero extra DSP cost, so defaults are "enabled".
    // SP1 — clarity-gated low beat tier (module-level globals shared by
    // beatTrigger). Kept here so Basic is unchanged when it is the built effect;
    // visualizer_screen also calls it style-independently, and re-applying the
    // same cfg is idempotent.
    applyBeatTriggerRemoteConfig(cfg);
    _clarQuietSnr = ((cfg['clar_quiet_snr'] as num?)?.toDouble() ?? _clarQuietSnr)
        .clamp(0.0, 1.0);
    _clarLoudSnr = ((cfg['clar_loud_snr'] as num?)?.toDouble() ?? _clarLoudSnr)
        .clamp(0.0, 1.0);
    _strideBandMinMs =
        ((cfg['se_stride_band_min_ms'] as num?)?.toDouble() ?? _strideBandMinMs)
            .clamp(200.0, 1000.0);
    final startupBand = (cfg['se_startup_band'] as num?)?.toDouble();
    if (startupBand != null) _startupBandEnabled = startupBand >= 0.5;
    _strideHystMs =
        ((cfg['se_stride_hyst_ms'] as num?)?.toDouble() ?? _strideHystMs)
            .clamp(0.0, 500.0);
    // Quick-wins 2026-06-22 — perceptual min-gap + freeze-escape clarity gate.
    // Cadence fix 2026-06-22 — grid-quantised (beat-relative) min-gap.
    _gridQuantMinMs =
        ((cfg['se_grid_quant_min_ms'] as num?)?.toDouble() ?? _gridQuantMinMs)
            .clamp(200.0, 800.0);
    _gridQuantMargin =
        ((cfg['se_grid_quant_margin'] as num?)?.toDouble() ?? _gridQuantMargin)
            .clamp(0.1, 0.6);
    // Never-freeze 2026-06-22 — locked free-run predictive coast emitter.
    // Unified beat chain 2026-06-29 — single FIRE/COAST/RESET emission gate.
    // Default OFF; only the remote flag (or A/B test build) turns it on.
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
    // Asymmetric commit window 2026-09-05. Revert: se_phase_guard_prox_late
    // = se_phase_guard_prox (0.25), which restores the symmetric window.
    final proxLate = (cfg['se_phase_guard_prox_late'] as num?)?.toDouble();
    if (proxLate != null) _phaseGuardProxLate = proxLate.clamp(0.0, 0.45);
    // Mid-beat guard in drifting 2026-09-19. Dark: 0 = locked-only, as today.
    final pgDrifting = (cfg['se_pg_drifting'] as num?)?.toDouble();
    if (pgDrifting != null) _pgDriftingEnabled = pgDrifting >= 0.5;
    // Metronome in drifting 2026-09-24. Dark: 0 = locked-only, as today.
    final cmDrifting = (cfg['cm_drifting'] as num?)?.toDouble();
    if (cmDrifting != null) _cmDrifting = cmDrifting >= 0.5;
    // Commit window follows the lead, 2026-09-19. Dark: 0 = fixed fraction.
    final pgWinLead = (cfg['se_pg_window_lead'] as num?)?.toDouble();
    if (pgWinLead != null) _pgWindowFollowsLead = pgWinLead >= 0.5;
    final pgWinMargin = (cfg['se_pg_window_margin_ms'] as num?)?.toDouble();
    if (pgWinMargin != null) {
      _pgWindowMarginMs = pgWinMargin.clamp(0.0, 60.0);
    }
    final pgLagSkip = (cfg['se_pg_lag_skip_parked'] as num?)?.toDouble();
    if (pgLagSkip != null) _pgLagSkipParked = pgLagSkip >= 0.5;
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
    // Park parity 2026-09-23. Enable: cm_park_keep_parity=1.0 (Dart default
    // OFF). Revert: cm_park_keep_parity=0.
    final parkParity = (cfg['cm_park_keep_parity'] as num?)?.toDouble();
    if (parkParity != null) _parkKeepParity = parkParity >= 0.5;
    // Metronomic colour cadence 2026-08-16. Enable: cm_enabled=1.0.
    _metronome.applyRemoteConfig(cfg);
    // BarCadence, the trackers, the anti-phase test, PhaseResolver,
    // PhaseSourceSelector, KickEdge, bl_op_warm.
    _clock.applyRemoteConfig(cfg);
    final blhLock = (cfg['bl_heard_grid_lock'] as num?)?.toDouble();
    if (blhLock != null) _blhGridLock = blhLock >= 0.5;
    final fs = (cfg['fast_start'] as num?)?.toDouble();
    if (fs != null) _fastStart = fs >= 0.5;
    _heard.applyRemoteConfig(cfg);
    _density.applyRemoteConfig(cfg);
    _pulseState.applyRemoteConfig(cfg);
    _silentAdaptive = cfgBool(cfg, 'se_silent_adaptive') ?? _silentAdaptive;
    final calmDim = cfgDouble(cfg, 'calm_dim');
    if (calmDim != null && calmDim.isFinite) _calmDim = calmDim.clamp(0.4, 1.0);
    final calmEnergy = cfgDouble(cfg, 'calm_energy_thresh');
    if (calmEnergy != null && calmEnergy.isFinite) {
      _calmEnergyThresh = calmEnergy.clamp(0.0, 0.80);
    }
    final pc = (cfg['pulse_cap'] as num?)?.toDouble();
    if (pc != null) _pulseCap = pc >= 0.5;
    final barLock = (cfg['cm_bar_lock'] as num?)?.toDouble();
    if (barLock != null) _barLock = barLock >= 0.5;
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
    final weakStride = (cfg['se_weak_stride'] as num?)?.toDouble();
    if (weakStride != null) _weakStrideEnabled = weakStride >= 0.5;
    final beatRefractory = (cfg['se_beat_refractory'] as num?)?.toDouble();
    if (beatRefractory != null) {
      _beatRefractoryFrac = beatRefractory.clamp(0.0, 1.0);
    }
    final refMax = (cfg['se_beat_refractory_max_ms'] as num?)?.toDouble();
    if (refMax != null) {
      _beatRefractoryMaxMs = refMax > 0 ? refMax.clamp(50.0, 500.0) : null;
    }
    final gridCommit = (cfg['se_grid_commit'] as num?)?.toDouble();
    if (gridCommit != null) _gridCommit = gridCommit >= 0.5;
    final onsetDomain = (cfg['se_onset_domain_fix'] as num?)?.toDouble();
    if (onsetDomain != null) _onsetDomainFix = onsetDomain >= 0.5;
    final holdPulse = (cfg['se_hold_pulse'] as num?)?.toDouble();
    if (holdPulse != null) _holdPulse = holdPulse >= 0.5;
    final ucLockedOnly = (cfg['se_uc_locked_only'] as num?)?.toDouble();
    if (ucLockedOnly != null) _ucLockedOnly = ucLockedOnly >= 0.5;
    // se_pulse_gain=0 disables the per-beat brightness flash entirely.
    final pulseGain = (cfg['se_pulse_gain'] as num?)?.toDouble();
    // Ceiling lowered 0.6 -> 0.3 on 2026-09-13 (§11.5).
    //
    // The flash limiter bounds ADMITS per sliding second; a viewer sees SWINGS
    // of the drawn luminance, and with a decaying source the two are not
    // one-to-one. At gain 0.60 that gap is reachable: measured 4 general
    // flashes in one sliding second at 250 ms and 300 ms pulse periods,
    // against a budget of 3. At 0.30 it is not reachable at ANY pulse rate —
    // the VSM cannot decay far enough between pulses to make a flash at all.
    //
    // Until the sliding-second bound is a guarantee rather than a measurement,
    // that unreachability is ENFORCED here rather than assumed. One row in one
    // table must not be able to open it. The gap itself stays written down in
    // `draw_gate_test.dart`; this clamp hides it from the field, not from us.
    if (pulseGain != null) _pulseGain = pulseGain.clamp(0.0, 0.3);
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
    final wdGapHold = (cfg['se_wd_gap_hold'] as num?)?.toDouble();
    if (wdGapHold != null) _wdGapHold = wdGapHold >= 0.5;
    final wdGapMax = (cfg['se_wd_gap_max_hold_ms'] as num?)?.toDouble();
    if (wdGapMax != null) _wdGapMaxHoldMs = wdGapMax.clamp(10000.0, 60000.0);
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
    // Positive floor under the adaptive lead, 2026-09-19. Default unchanged at
    // -80 so the build is inert; see AdaptiveFireLead.minLeadMs for the trade.
    final aflMinLead = (cfg['afl_min_lead_ms'] as num?)?.toDouble();
    if (aflMinLead != null) {
      _adaptiveLead.minLeadMs = aflMinLead.clamp(-80.0, 120.0);
    }
    final qlb = (cfg['afl_quiet_boost'] as num?)?.toDouble();
    if (qlb != null) _quietLeadBoostEnabled = qlb >= 0.5;
    final qlbMs = (cfg['afl_quiet_boost_ms'] as num?)?.toDouble();
    if (qlbMs != null) _quietLeadBoostMs = qlbMs.clamp(0.0, 60.0);
    final qlbThresh = (cfg['afl_quiet_rms_thresh'] as num?)?.toDouble();
    if (qlbThresh != null) _quietRmsThresh = qlbThresh.clamp(0.05, 0.40);
    final sal = (cfg['bl_soft_attack_lead_ms'] as num?)?.toDouble();
    if (sal != null) _softAttackLeadMs = sal.clamp(0.0, 50.0);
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
    final rmsGateHold = (cfg['se_rms_gate_hold_ms'] as num?)?.toDouble();
    if (rmsGateHold != null) _rmsGate.holdMs = rmsGateHold.clamp(500.0, 5000.0);
    _freezeEscapeClarityMin =
        ((cfg['se_freeze_escape_clarity_min'] as num?)?.toDouble() ??
                _freezeEscapeClarityMin)
            .clamp(0.0, 1.0);
    _signalMemory.applyRemoteConfig(cfg);
    _cadence.applyRemoteConfig(cfg);
    _evidence.applyRemoteConfig(cfg);
    _mainBeatGate.applyRemoteConfig(cfg);
    _twinDetector.applyRemoteConfig(cfg);
    _driftMonitor.applyRemoteConfig(cfg);
  }





  final VisualStateMachine _vsm =
      VisualStateMachine(minHoldMs: 150, decayK: 5.5);

  /// Test seam: fire the visual state machine the way a chain FIRE does.
  ///
  /// §11.5's test needs a pulse train without an audio pipeline behind it, and
  /// the pulse is precisely the drawing path the old painter-level guard could
  /// not see.
  @visibleForTesting
  void debugTriggerPulse() => _vsm.trigger(1.0);

  /// Tracks BPM stability over the last ~2 seconds.
  /// When [SignalMemory.isInSteadyState] is true, only the PLL beat edge
  /// triggers color swaps — heuristic pulses are suppressed so that stable
  /// music produces consistent, beat-locked color alternation.
  final SignalMemory _signalMemory = SignalMemory();

  /// Commit a colour swap from the unified beat chain. Mirrors the canonical
  /// commit block used by the legacy paths so telemetry, cadence, the main-beat
  /// gate and the render-loop wake all behave identically — only the decision
  /// source differs. Path tag 'uc' distinguishes these in session logs; 'ucm'
  /// marks a swap forced by the chain's anti-freeze max-hold (coasted too long
  /// on weak evidence) so the A/B can see how often the freeze escape engages.
  /// [parked] marks the deferred half of a phase-guard park: the substitute
  /// brightness pulse already claimed this beat's visual slot, so charging the
  /// colour for the refractory a second time deletes it. Session da0dee20
  /// (1.4.9, se_beat_refractory 0.9): 889 parked swaps, 862 killed on `rf`
  /// against only 82 `rfp` — 97 % of the colour the guard parked never landed.
  /// Native PLL tempo vs the published (arbiter) tempo. Tracks the episode for
  /// `src_mismatch` {r, ms} — only episodes of at least a second are logged.
  bool _srcAgree(AnalyzedAudio a, int nowMs) {
    // The PLL's own tempo when the build publishes it; the bank otherwise.
    final pll = a.raw.nativePllBpm ?? a.nativeBpmRaw;
    final ok = BarCadence.tempiAgree(pll, a.bpm, _barCadence.srcTol);
    if (!ok) {
      if (_srcMismatchSinceMs < 0) {
        _srcMismatchSinceMs = nowMs;
        _srcMismatchRatio = pll / a.bpm;
      }
    } else if (_srcMismatchSinceMs >= 0) {
      final ms = nowMs - _srcMismatchSinceMs;
      if (ms >= 1000) {
        onBarEvent?.call('src_mismatch', {
          'r': double.parse(_srcMismatchRatio.toStringAsFixed(3)),
          'ms': ms,
        });
      }
      _srcMismatchSinceMs = -1;
    }
    return ok;
  }

  bool _barPulseOk() {
    final ok = pulseCapAllows(enabled: _pulseCap, saturate: _pulseSaturate);
    if (!ok) _logBlock('pc');
    return ok;
  }

  /// Per-frame BarCadence telemetry while it is in charge: the end of a coast
  /// (or of a frame gap) and a fresh anti-phase flip.
  void _barTelemetry(int nowMs) {
    final cb = onBarEvent;
    if (_barCadence.resumes != _barResumes) {
      _barResumes = _barCadence.resumes;
      if (cb != null) {
        cb('coast_end', {
          'ms': _clock.coastedMs,
          'how': _barCadence.lastResumeNewSong ? 'new' : 'same',
        });
      }
    }
    final antiphase = _clock.antiphase;
    if (antiphase.flips != _apFlips) {
      _apFlips = antiphase.flips;
      if (cb != null) {
        cb('antiphase_flip', {
          'r': double.parse(antiphase.lastRatio.toStringAsFixed(2)),
          'v': antiphase.lastVotes,
          'why': _clock.apWhy,
        });
      }
    }
    final phaseRes = _clock.phaseResolver;
    if (phaseRes.flips != _prFlips) {
      _prFlips = phaseRes.flips;
      if (cb != null) {
        cb('pr_flip', {'k': phaseRes.k, 'n': _prFlips, 'src': phaseRes.leader});
      }
    }
  }

  /// `bl_regular`: after a loss of the grid, the time until four consecutive
  /// BarCadence swaps sit a whole stride apart (±10 %) again.
  void _barNoteSwap(int nowMs) {
    final lossMs = _clock.lossMs;
    if (lossMs < 0) {
      _barRecentSwaps.clear();
      return;
    }
    _barRecentSwaps.add(nowMs);
    if (_barRecentSwaps.length > 4) _barRecentSwaps.removeAt(0);
    final bpm = _barCadence.anchorBpm;
    final stride = _barCadence.stride;
    if (_barRecentSwaps.length < 4 || bpm <= 0 || stride <= 0) return;
    final want = stride * 60000.0 / bpm;
    for (var i = 1; i < 4; i++) {
      final g = _barRecentSwaps[i] - _barRecentSwaps[i - 1];
      if ((g - want).abs() > 0.1 * want) return;
    }
    onBarEvent?.call('bl_regular', {'ms': nowMs - lossMs});
    _clock.clearLoss();
    _barRecentSwaps.clear();
  }

  /// True when the colour actually changed.
  bool _commitUnifiedSwap(int nowMs, AnalyzedAudio a,
      {bool forced = false, String? path, bool parked = false}) {
    // fe_start_calm_s: until a sure tempo only the start steps change colour.
    // The first hit after a quiet part shows at once, sure tempo or not.
    if (path != 'rest' &&
        !(path == 'hit' && _clock.masterLeads) &&
        (_startHeld || (!followerMode && _clock.startStepRecent(nowMs)))) {
      _logBlock('start');
      return false;
    }
    final isGridSwap =
        (path == 'bl' && a.beatClockState != BeatConfidence.searching) ||
            path == 'fs';
    if ((_evidence.isSilent || (!isGridSwap && _silentFrame)) &&
        path != 'wd' &&
        path != 'blh' &&
        path != 'hit' &&
        path != 'rest' &&
        path != 'wk' &&
        path != 'fs' &&
        path != 'ums_bl' &&
        path != 'ums_dr') {
      _logBlock('sil');
      return false;
    }
    if (_heard.enabled &&
        path != 'wd' &&
        path != 'blh' &&
        path != 'hit' &&
        path != 'rest' &&
        path != 'wk' &&
        path != 'bl' &&
        path != 'fs' &&
        path != 'ums_bl' &&
        path != 'ums_dr' &&
        !_calmNow &&
        !_dhSlow &&
        !_heard.heardRecently(nowMs: nowMs.toDouble(), bpm: a.bpm)) {
      _logBlock('hd');
      return false;
    }
    final isUmsPath = path == 'ums_bl' || path == 'ums_dr';
    if (!isUmsPath && _calmBlocks(nowMs, path ?? (forced ? 'ucm' : 'uc'))) {
      _logBlock('calm');
      return false;
    }
    // evidence_gate D: nothing has been heard for ~8 bars. The colour stands
    // still and only the brightness moves — see the module header on why this
    // is an exception to never-freeze and not a hole in it.
    if (!isUmsPath && _evidenceGate.colourFrozen) {
      _logBlock('egd');
      return false;
    }
    if (!isUmsPath && !forced && !parked && _visualRefractoryBlocks(nowMs, a)) {
      _logBlock('rf');
      return false;
    }
    if (_absoluteFloorBlocks(nowMs)) {
      _logBlock('abs');
      return false;
    }
    // Beat-relative color refractory (Issue 45 / Issue 47 / Issue 54): prevents two color swaps
    // within the same beat interval (e.g. onset hit 'blh' followed by flywheel edge 'bl',
    // or rapid secondary triggers within 350 ms on a 600 ms beat).
    // When stride >= 2, consecutive-beat swaps (< 1.35 * beatPeriodMs) are strictly blocked
    // to prevent unwanted stuttering double swaps on every second beat.
    // When stride == 1, swaps closer than 0.75 * beatPeriodMs are strictly blocked so each
    // color change is held solidly until the NEXT beat arrives.
    final isSpecialSwap =
        path == 'wd' ||
        path == 'wk' ||
        path == 'hit' ||
        path == 'rest' ||
        isUmsPath;
    final effBpm = a.bpm > 0 ? a.bpm : a.dartBpm;
    if (_barLock &&
        _barCadence.symmetryGuard &&
        _lastColorSwapMs > 0 &&
        effBpm > 0 &&
        !isSpecialSwap) {
      final beatPeriodMs = 60000.0 / effBpm;
      // fe_fast_pace runs every beat on purpose.
      final wantStride2 = _barCadence.stride >= 2 ||
          (!_clock.fastPace &&
              _barCadence.preferStride2 &&
              effBpm >= _barCadence.preferStride2MinBpm);
      final strideMult = wantStride2 ? 1.35 : 0.75;
      final minColorGap = max(
        _absoluteMinSwapGapMs.toDouble(),
        beatPeriodMs * strideMult,
      );
      if ((nowMs - _lastColorSwapMs) < minColorGap) {
        _logBlock('b_gap');
        return false;
      }
    }
    if (path != 'rest') _clock.endStartSteps();
    _lastVisualEventMs = nowMs;
    _lastColorSwapMs = nowMs;
    _beatsSinceColorSwap = 0;
    _showing = !_showingA;
    if (path != 'bl') {
      _barCadence.noteExternalSwap(nowMs.toDouble(), bpm: a.bpm);
    }
    onRotation?.call(nowMs);
    if (!isUmsPath) {
      _vsm.trigger(1.0);
    }
    _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
    _mainBeatGate.record(nowMs);
    // Audio-to-visual latency: `a.raw.timestamp` is the native epoch-ms stamp
    // of the frame; `nowMs` is wall-clock when we acted. The unified chain is
    // the live default swap authority, so without this the a2v telemetry stays
    // empty (every swap returns here before the P0/legacy latency sites).
    BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
    onSwapAudioInstant?.call(a.raw.timestamp, _appliedFireLeadMs);
    _recordSpacing(nowMs);
    _logPath(path ?? (forced ? 'ucm' : 'uc'));
    BeatProbe.instance.onSwap(nowMs, path ?? (forced ? 'ucm' : 'uc'),
        path == 'bl'
            ? _barCadence.stride
            : (_metronome.active ? _metronome.stride : 0));
    // §11.6: the bar position of what actually landed, split by whether the
    // phase guard had parked it. Reported from the ONE place a colour is
    // committed, so no path can contribute to the count without contributing
    // to the distribution.
    onSwapBar?.call(a.beatInBar, parked);
    _logPhase(a);
    _sampleCommitLag(a, parked: parked);
    return true;
  }

  /// Feed the closed loop the distance between where this swap was SCHEDULED
  /// to land (one fire lead before the grid beat) and where it actually
  /// committed. Only the unified chain is sampled — watchdog / textural /
  /// silence-wake commits are not lead-scheduled, so their offset is not lag.
  ///
  /// A PARKED commit is excluded (`se_pg_lag_skip_parked`). The park is a
  /// deliberate deferral by the phase guard, not pipeline delay, and feeding it
  /// back is circular: the park raises the lag, the lag raises the lead, the
  /// higher lead aims further outside the commit window, and that produces more
  /// parks. Measured 2026-09-19: lag 43–49 ms against `afl_lag_max_ms` = 25, so
  /// half of a term that is mostly the guard's own deferral was already being
  /// returned to the lead. With the window following the lead ([pgWindowProx])
  /// the parks largely stop, and what remains is what the loop was always meant
  /// to measure — frame quantisation plus the work between decision and commit.
  ///
  /// **Do not enable this without `se_pg_window_lead`.** Alone it removes ~25 ms
  /// of lead that is crudely offsetting a real delay, and the show lands later.
  void _sampleCommitLag(AnalyzedAudio a, {bool parked = false}) {
    if (!_leadAutoEnabled ||
        (parked && _pgLagSkipParked) ||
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
    final beatPeriodMs = a.bpm > 0 ? (60000.0 / a.bpm) : 500.0;
    if (_lastColorSwapMs > 0 && (nowMs - _lastColorSwapMs) < 0.45 * beatPeriodMs) {
      _logBlock('swp_rf');
      return;
    }
    if (_visualRefractoryBlocks(nowMs, a)) {
      _logBlock('rfp');
      return;
    }
    _lastVisualEventMs = nowMs;
    _vsm.trigger(1.0);
    onBeatPulse?.call();
  }

  /// `fe_start_calm_s`. A follower's colour is the host's.
  bool get _startHeld => _clock.startHolding && !followerMode;

  /// Code-level WCAG floor for this instance — see [absoluteFloorBlocks].
  bool _absoluteFloorBlocks(int nowMs) => absoluteFloorBlocks(
        nowMs: nowMs,
        lastColorSwapMs: _lastColorSwapMs,
        minGapMs: _absoluteMinSwapGapMs,
      );

  /// True while this frame still sits inside the beat the previous visual event
  /// claimed. Locked grid only — see [_beatRefractoryFrac].
  bool _visualRefractoryBlocks(int nowMs, AnalyzedAudio a) => beatRefractoryBlocks(
        frac: _beatRefractoryFrac,
        nowMs: nowMs,
        lastEventMs: _lastVisualEventMs,
        locked: a.beatClockState == BeatConfidence.locked,
        bpm: a.bpm,
        maxMs: _beatRefractoryMaxMs,
      );

  /// Commit a colour swap from the textural-novelty path. Identical bookkeeping
  /// to [_commitUnifiedSwap] so cadence, telemetry and the render wake behave
  /// the same; only the decision source (timbral boundary, no beat) differs.
  /// Path tag 'tx' = a real timbral-novelty boundary; 'txm' = a max-hold
  /// timeout (blind anti-freeze swap) — kept distinct so the B3 A/B can see
  /// whether textural is finding segment edges or just timing out.
  void _commitTexturalSwap(int nowMs, AnalyzedAudio a,
      {bool maxHoldForced = false, bool startStep = false}) {
    if (_startHeld && !startStep) return;
    final path = startStep ? 'start' : (maxHoldForced ? 'txm' : 'tx');
    if (_calmBlocks(nowMs, path)) {
      _logBlock('calm');
      return;
    }
    if (_evidenceGate.colourFrozen) {
      _logBlock('egd');
      return;
    }
    if (_absoluteFloorBlocks(nowMs)) {
      _logBlock('abs');
      return;
    }
    _lastVisualEventMs = nowMs;
    _lastColorSwapMs = nowMs;
    _beatsSinceColorSwap = 0;
    _showing = !_showingA;
    // A held start step leaves the bar alone: noted every second it never
    // reaches its own edge, and the fast start gives up for the whole show.
    // The last step, after the release, is the one the grid counts on from.
    if (!(startStep && _clock.startHolding)) {
      _barCadence.noteExternalSwap(nowMs.toDouble(), bpm: a.bpm);
    }
    onRotation?.call(nowMs);
    _vsm.trigger(1.0);
    _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
    _mainBeatGate.record(nowMs);
    BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
    _recordSpacing(nowMs);
    _logPath(path);
    BeatProbe.instance.onSwap(nowMs, path, 0);
    _logPhase(a);
  }

  /// Commit a colour swap from the global never-freeze watchdog. Same
  /// bookkeeping as [_commitUnifiedSwap] but with a softer VSM peak — it is a
  /// keep-alive, not a beat. Path tag 'wd' so session logs show exactly how
  /// often the safety net (rather than a musical decision) carried the visual.
  void _commitWatchdogSwap(int nowMs, AnalyzedAudio a) {
    if (_startHeld) return;
    if (_calmBlocks(nowMs, 'wd')) {
      _logBlock('calm');
      return;
    }
    // The first-frame case (`_lastColorSwapMs <= 0`) is exempt inside
    // [_absoluteFloorBlocks], so power-on still lights the show immediately.
    if (_absoluteFloorBlocks(nowMs)) {
      _logBlock('abs');
      return;
    }
    _lastVisualEventMs = nowMs;
    _lastColorSwapMs = nowMs;
    _beatsSinceColorSwap = 0;
    _showing = !_showingA;
    _barCadence.noteExternalSwap(nowMs.toDouble(), bpm: a.bpm);
    onRotation?.call(nowMs);
    _vsm.trigger(0.6);
    _cadence.record(nowMs, bpm: _bpm, confidence: _bpmConfidence);
    _mainBeatGate.record(nowMs);
    BetaTelemetryService.onLatencySample((nowMs - a.raw.timestamp).toDouble());
    _recordSpacing(nowMs);
    _logPath('wd');
    BeatProbe.instance.onSwap(nowMs, 'wd', 0);
    _logPhase(a);
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    BeatProbe.instance.onFrame(a, nowMs);
    _clock.startFrame(a, nowMs);
    final bands = a.raw.bands;
    if (_sectionLevel.onFrame(
      nowMs: nowMs.toDouble(),
      rawRms: a.raw.rms,
      bassEnergy: bands.length > 1 ? bands[0] + bands[1] : 0.0,
      onset: a.gatedOnset,
      beatInBar: a.beatInBar,
      beatsPerBar: a.beatsPerBar,
      bpm: a.bpm,
    )) {
      onSectionBar?.call(
          _sectionLevel.intensity, _sectionLevel.trend, _sectionLevel.size);
      _strideShadowBar();
    }
    // se_silent_adaptive: the adaptive gate is updated HERE, once, on this
    // frame's rms — before the group / basic-show / follower / watchdog
    // returns below, which would otherwise leave it stale (shut for a whole
    // group session; shut on the first hit after a > 1.5 s gap). Flag off:
    // updated further down exactly as before.
    final bool? earlyGateOpen =
        (_silentAdaptive || followerMode) && _rmsGateEnabled
            ? _rmsGate.update(a.raw.rms, nowMs.toDouble())
            : null;
    final silentFrame =
        earlyGateOpen != null ? !earlyGateOpen : a.raw.rms < 0.004;
    _lastAudioRms = a.raw.rms;
    _silentFrame = silentFrame;
    if (_beatPresence.onFrame(
      nowMs: nowMs.toDouble(),
      osf: a.raw.nativeOsf ?? a.gatedOsf,
      silent: silentFrame,
    )) {
      onBeatPresence?.call(_beatPresence.presence);
    }
    // evidence_gate: was the predicted beat actually heard? Fed BeatPresence's
    // REGULAR onset (see its header for why a raw OSF edge is chance level).
    // Runs before every early return below (group, follower, rms gate) so the
    // state is never stale, and BEFORE the swap gauntlet so this frame's
    // decision already sees it.
    final egBefore = _evidenceGate.state;
    if (_evidenceGate.onFrame(
      nowMs: nowMs.toDouble(),
      regularOnset: _beatPresence.regularEdge,
      onsetEdge: _beatPresence.onsetEdge,
      silent: silentFrame,
      isBeat: a.isBeat,
      intensity: _sectionLevel.intensity,
    )) {
      onEgBeat?.call(
        _evidenceGate.state,
        _evidenceGate.beatsSinceConfirm == 0,
        _evidenceGate.lastMissOffsetMs,
        _evidenceGate.lastReason,
      );
    }
    for (final h in _hearing.onFrame(
      nowMs: nowMs.toDouble(),
      onset: _beatPresence.onsetEdge,
      regular: _beatPresence.regularEdge,
    )) {
      onSwapHeard?.call(h);
    }
    // bl_heard's onset: a native OSF edge (BeatPresence's), a native isBeat
    // edge, or a confirmed low-band kick rise / drop impact edge.
    final natBeat = a.raw.nativeIsBeat ?? false;
    final nbEdge = natBeat && !_prevNatBeat;
    final bandE = bands.length >= 2 ? bands[0] + bands[1] : 0.0;
    final kickRise = bandE - _prevHeardBandE;
    _prevHeardBandE = bandE;
    final kickOnset =
        (!_barCadence.symmetryGuard || !silentFrame) && kickRise >= 0.15;
    final double kickGapMs = _lastKickOnsetMs < 0
        ? double.infinity
        : (nowMs - _lastKickOnsetMs).toDouble();
    if (kickOnset) _lastKickOnsetMs = nowMs;
    final osfFloor = a.onsetThreshold > 0
        ? (a.onsetThreshold * 0.85).clamp(0.18, 0.30)
        : 0.30;
    final liveNbEdge = nbEdge &&
        (!_barCadence.symmetryGuard ||
            (!silentFrame &&
                ((a.raw.nativeOsf ?? a.gatedOsf) >= osfFloor ||
                    a.gatedOnset >= 0.45)));
    _heardOnset =
        _beatPresence.onsetEdge || liveNbEdge || kickOnset || _shownDrop(a);
    _prevNatBeat = natBeat;
    if (_heardOnset || _beatPresence.regularEdge) {
      onHeardOnset?.call(_beatPresence.onsetEdge, nbEdge,
          _beatPresence.regularEdge, a.raw.nativeOsf ?? a.gatedOsf);
    }
    _heard.onFrame(nowMs: nowMs.toDouble(), onset: _heardOnset);

    // ── issue-145: UnifiedMusicalState + SingleMasterClock direct path ────
    // Runs AFTER _beatPresence, _evidenceGate, and _heard.onFrame so hearing
    // telemetry (hoffr50 / hoffr_n / sgap) stays 100% live for webapp scoring.
    final ums = a.unifiedState;
    // Never beside the shared state: it leads, on the one clock (issue-177).
    if (ums != null && showState == null && !followerMode && !basicActive) {
      _umsActive = true;
      _bpm = a.bpm > 0 ? a.bpm : _bpm;
      _bpmConfidence = a.bpmConfidence;
      _appliedFireLeadMs = 62.0;
      _umsCalmActive = ums.section == UnifiedSection.introCalm ||
          ums.section == UnifiedSection.outro;
      if (ums.section == UnifiedSection.silence ||
          ums.section == UnifiedSection.preDropBreath) {
        // Hold colour cleanly during silence and pre-drop inhale.
        return;
      }
      if (ums.isDropEdge) {
        _umsCalmActive = false;
        _umsBeatCounter = 0;
        _commitUnifiedSwap(nowMs, a, path: 'ums_dr');
        return;
      }
      if (_umsCalmActive) {
        // Slow / non-rhythmic music: calm cosine crossfade in introCalm on
        // chord change (>= 3.5 s) or gentle phrase cadence (>= 6.5 s).
        // In outro, hold colour steadily while brightness fades out.
        if (ums.section == UnifiedSection.introCalm) {
          final sinceGlide = nowMs - _umsLastCalmGlideMs;
          final notSpeech = ums.chromaEntropy <= 0.88;
          final chordDue = a.isHarmonicChangeEdge && sinceGlide >= 3500;
          final phraseDue =
              notSpeech && ums.energy >= 0.12 && sinceGlide >= 6500;
          if (chordDue || phraseDue) {
            _umsLastCalmGlideMs = nowMs;
            _showing = !_showingA;
            _lastColorSwapMs = nowMs;
            _lastVisualEventMs = nowMs;
            _logPath('ums_bl');
          }
        }
        return;
      }
      // Groove / Buildup / Drop: strict, even A<->B swap on the shared main
      // beat stride from SingleMasterClock (never skipped by legacy gates).
      final beatHit = a.smcActive ? a.smcScreenBeatEdge : a.isBeat;
      if (beatHit && (ums.isRhythmic || ums.section == UnifiedSection.drop)) {
        _umsBeatCounter++;
        final stride = unifiedBeatStride(
          bpm: ums.bpm,
          preferStride2: _barCadence.preferStride2,
        );
        if (stride == 1 || _umsBeatCounter % stride == 0) {
          if (_commitUnifiedSwap(nowMs, a, path: 'ums_bl')) {
            _noteBlSwap(nowMs, 'ums_bl', 'smc');
          }
        }
      }
      return;
    }
    _umsActive = false;
    _umsCalmActive = false;
    if (_density.onFrame(
        nowMs: nowMs.toDouble(), osf: a.raw.nativeOsf ?? a.gatedOsf)) {
      // Telemetry stride slot carries the shadow level: 1 tempo, 2 half,
      // 4 bar, 8 two bars, null before the first full window.
      final l = _density.shadowLevel;
      onDensity?.call(_density.clarity, _density.bestLagMs,
          l == null ? null : const [1, 2, 4, 8][l.index]);
      if (_density.takeChanged() && _density.rateEnabled) {
        onBarEvent?.call('dh_rate', {
          'l': l?.name ?? 'none',
          'on': _density.rateEnabled,
          'c8': double.parse(_density.c8.toStringAsFixed(2)),
        });
      }
    }
    _pulseState.onFrame(nowMs: nowMs.toDouble(), bands: a.raw.bands, bpm: a.bpm);
    final prevCalmEnergy = _isCalmEnergy;
    if (_calmEnergyThresh > 0.0) {
      final lowEnergy = a.energyLevel < _calmEnergyThresh;
      final bassSum = (a.raw.bands.isNotEmpty && a.raw.bands.length >= 2)
          ? (a.raw.bands[0] + a.raw.bands[1])
          : 0.0;
      final lowBass = bassSum < 0.25;
      final lockedStrongBeat = a.beatClockState == BeatConfidence.locked &&
          a.isBeat &&
          bassSum >= 0.22 &&
          a.bpmConfidence >= 0.75;
      final enterFrames = (a.beatClockState == BeatConfidence.locked &&
              a.bpmConfidence >= 0.72)
          ? 45
          : 15;
      final dwellElapsed =
          _calmEnergyEnteredMs < 0 || (nowMs - _calmEnergyEnteredMs) >= 2500;
      if (_shownDrop(a) ||
          a.energyLevel >= _calmEnergyThresh + 0.22 ||
          (dwellElapsed &&
              (a.energyLevel >= _calmEnergyThresh + 0.12 ||
                  bassSum >= 0.45))) {
        _calmEnergyFrames = 0;
        _isCalmEnergy = false;
        _calmEnergyEnteredMs = -1;
      } else if (lockedStrongBeat && !_isCalmEnergy) {
        _calmEnergyFrames = max(0, _calmEnergyFrames - 4);
      } else if (lowEnergy && lowBass && !silentFrame) {
        _calmEnergyFrames++;
        if (!_isCalmEnergy && _calmEnergyFrames >= enterFrames) {
          _isCalmEnergy = true;
          _calmEnergyEnteredMs = nowMs;
        }
      } else if (!silentFrame && !_isCalmEnergy && _calmEnergyFrames > 0) {
        _calmEnergyFrames = max(0, _calmEnergyFrames - 2);
      }
    } else {
      _calmEnergyFrames = 0;
      _isCalmEnergy = false;
      _calmEnergyEnteredMs = -1;
    }
    _barCadence.calm = _calmNow;
    if (_pulseState.takeChanged()) {
      onBarEvent?.call(
        _pulseState.calm ? 'calm_on' : 'calm_off',
        {
          'clar': double.parse(_pulseState.clarity.toStringAsFixed(2)),
          'src': _pulseState.why,
        },
      );
    }
    if (_isCalmEnergy != prevCalmEnergy) {
      onBarEvent?.call(
        _isCalmEnergy ? 'calm_on' : 'calm_off',
        {
          'clar': double.parse(_pulseState.clarity.toStringAsFixed(2)),
          'src': 'energy',
        },
      );
    }
    final dyn = _sectionLevel.dynRate;
    if (dyn != _prevDyn) {
      onBarEvent?.call('dyn', {'r': dyn.name});
      _prevDyn = dyn;
    }
    // Back from calm (either source): take the next observed crossing whole (phaseOnly to keep period integral steady).
    if (_prevCalmNow && !_calmNow) _barCadence.snapNextObservation(phaseOnly: true);
    if (a.isDropEdge) _barCadence.snapNextObservation(phaseOnly: false);
    _prevCalmNow = _calmNow;
    _heardBrt = _heard.brightnessScale(nowMs: nowMs.toDouble(), bpm: a.bpm);
    // A and B behave identically (both "carry on"), so an A<->B flip is not an
    // event worth a row: t4_128_break alone produced 40 of them in 90 s. Only
    // transitions that change what the show DOES are logged; the window shares
    // still count all four states.
    if (_evidenceGate.state != egBefore &&
        !(egBefore.index <= 1 && _evidenceGate.state.index <= 1)) {
      onEgState?.call(egBefore, _evidenceGate.state);
    }
    // Back in A out of C/D: the phase came from a flywheel guess across the
    // hole — take the next observed crossing whole instead of gliding to it.
    if (_evidenceGate.takeSnap()) _barCadence.snapNextObservation();
    // issue-150: the beat is gone — one calm change to the second colour, then
    // wait; the returning first hit lands on the main colour, on the grid or
    // not.
    // Before the silent-frame returns: the gap before a drop can be silent.
    final shared = groupBasicShow == null && !followerMode ? showState : null;
    _clock.slowPace = shared?.slow ?? false;
    if (shared != null) {
      // A hit still without a beat does not start the count again: if it was
      // the music, it may not stand longer than usual.
      if (shared.noForced && !shared.unproven) _beatlessMs = nowMs;
      // NO PULSE (SPEC R1): the brightness carries the show, the rescue below
      // would be a change without a reason. Its count stands meanwhile and goes
      // on after: a beat doubted for a second every few seconds has no breath
      // worth seeing, and must not switch the net off. The torch has no
      // brightness to breathe with, so Flash keeps the net.
      _restsInNoPulse = shared.noPulse && _wdRespectHold && !_clock.forTorch;
      if (_restsInNoPulse) {
        _beatlessMs = max(_lastColorSwapMs, _beatlessMs) +
            (nowMs - _sharedMs).clamp(0, 250);
      }
      _sharedMs = nowMs;
      if (!shared.holds && !shared.over) {
        _restingLow = false;
      } else if (!_restingLow && (!_showingA || shared.locked)) {
        // Without a beat the colour stands as it is.
        _restingLow = true;
      } else if (!_restingLow &&
          _commitUnifiedSwap(nowMs, a, forced: true, path: 'rest')) {
        _restingLow = true;
        return;
      }
      if (shared.hit) {
        _cutMs = 1000;
        if (!_showingA &&
            _commitUnifiedSwap(nowMs, a, forced: true, path: 'hit')) {
          _noteBlSwap(nowMs, 'hit', 'hit');
          _metronome.notePhaseAnchor();
        }
        _barCadence.snapNextObservation(phaseOnly: false);
        _unifiedChain.notePriorFire(nowMs.toDouble());
        _wasSilent = false;
        _texturalNovelty.reset();
        return;
      }
    }

    if (groupBasicShow != null) return;
    if (basicShow.enabled && !followerMode) {
      basicShow.observe(a, SessionClock.nowMs,
          captureAgeMs: (nowMs - a.raw.timestamp).clamp(0, 500));
      return;
    }

    // Follower mode (group client): the colour is driven solely by the host's
    // swap state via applyHostSwap(). Running the local decision gauntlet here
    // would make the client swap on its own timing and desync from the host.
    // Still update AcousticEvidence so eff.isSilent never freezes on the
    // pre-follower state (which would permanently block applyHostSwap).
    if (followerMode) {
      final dtMsFollower = (_lastAudioTimestampMs > 0)
          ? (a.raw.timestamp - _lastAudioTimestampMs).clamp(1, 200).toDouble()
          : 25.0;
      _lastAudioTimestampMs = a.raw.timestamp;
      _evidence.update(a, nowMs, dtMsFollower);
      return;
    }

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
    // No colour change at all before the remote config is in (≈0.7 s after
    // capture starts; 2 s fallback offline): on the defaults the old paths
    // swapped at t = 0 before fast_start / cm_bar_lock could decide.
    if (_firstFrameMs < 0) _firstFrameMs = nowMs;
    if (!_cfgApplied && nowMs - _firstFrameMs < 2000) return;
    final gapOrSilenceHold = _wdGapHold &&
        _lastColorSwapMs > 0 &&
        (nowMs - _lastColorSwapMs < _wdGapMaxHoldMs) &&
        (silentFrame ||
            _evidence.isSilent ||
            a.musicalSection == MusicalSection.breakSection);
    final musicActive = !silentFrame && !_evidence.isSilent;
    final deliberateHold =
        ((_wdRespectHold && _unifiedChain.weakDrought) || gapOrSilenceHold) &&
        (!musicActive || _lastColorSwapMs <= 0 || nowMs - _lastColorSwapMs < _watchdogMaxHoldMs * 2);
    final fsHold = _fsHolding(nowMs);
    // No start-up swap while BarCadence already leads: its first tick is the
    // first colour change (cfbc0eb9, +85: the clock was in scope at 0.65 s
    // and a watchdog swap still came first). Never-freeze stays: once 4.5 s
    // have passed with no swap at all, the watchdog fires as before.
    final startHold = _lastColorSwapMs <= 0 &&
        barCadenceLeads(nowMs) &&
        nowMs - _firstFrameMs < _watchdogMaxHoldMs;
    // Under the master clock the first change after the held start is a beat;
    // the watchdog would fire on the frame the beat is found, beside it.
    if (_clock.masterHolding) _masterHeldMs = nowMs;
    final masterStart = _clock.masterHasBeat &&
        _masterHeldMs >= 0 &&
        nowMs - _masterHeldMs < 3000;
    if (_clock.startStepNow && !followerMode) {
      _commitTexturalSwap(nowMs, a, startStep: true);
      _unifiedChain.notePriorFire(nowMs.toDouble());
      _texturalNovelty.notePriorFire(nowMs.toDouble());
      return;
    }

    if (_watchdogEnabled &&
        !(shared != null && _restsInNoPulse) &&
        !_startHeld &&
        !fsHold &&
        !startHold &&
        !masterStart &&
        // evidence_gate D: a rescue swap in a silent room IS the artefact.
        !_evidenceGate.colourFrozen &&
        // bl_heard: the rescue lands on a heard onset or not at all in silence —
        // music keeps never-freeze.
        !(_heard.enabled && !_heardOnset && (silentFrame || _evidence.isSilent)) &&
        (_lastColorSwapMs <= 0 ||
            (!deliberateHold &&
                nowMs - max(_lastColorSwapMs, _beatlessMs) >=
                    _watchdogMaxHoldMs))) {
      _commitWatchdogSwap(nowMs, a);
      _unifiedChain.notePriorFire(nowMs.toDouble());
      _texturalNovelty.notePriorFire(nowMs.toDouble());
      return;
    }

    // Adaptive silence gate (deploy-polish 2026-07-03): noise-floor-relative
    // instead of the fixed 0.005 so distant/quiet playback (rms 0.003–0.008
    // at ~1m) still animates. Must stay BELOW the watchdog block above
    // (never-freeze invariant). se_rms_gate_enabled=0 → legacy threshold.
    final rmsGateOpen =
        earlyGateOpen ?? _rmsGate.update(a.raw.rms, nowMs.toDouble());
    if (_rmsGateEnabled ? !rmsGateOpen && !a.smcHeard : a.raw.rms < 0.005) {
      if (_barCadence.symmetryGuard) {
        final dtMsSilent = (_lastAudioTimestampMs > 0)
            ? (a.raw.timestamp - _lastAudioTimestampMs).clamp(1, 200).toDouble()
            : 25.0;
        _lastAudioTimestampMs = a.raw.timestamp;
        _evidence.update(a, nowMs, dtMsSilent);
        if (_evidence.isSilent) _wasSilent = true;
      }
      return;
    }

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
      // Phase guard: a parked swap from the lost grid is meaningless now.
      _pgPending = false;
    }
    _prevBeatClockState = a.beatClockState;
    if (_clock.opWarm && a.bpm > 0) _clock.feedTrackers(a, nowMs);
    final bool onsetEdge = a.gatedOnset >= 0.5 && _prevGatedOnset < 0.5;
    _prevGatedOnset = a.gatedOnset;
    final double effDensityBpm = a.bpm > 0 ? a.bpm : a.dartBpm;
    // Note density feeds the colour stride even while BeatClock is searching
    // (guitar/piano/vocal passages with Dart/BEX tempo) and before fast_start
    // returns early.
    if (effDensityBpm > 0) {
      if (onsetEdge) {
        _densityCadence.onOnset();
      }
      _densityCadence.update(
        nowMs: nowMs.toDouble(),
        beatMs: 60000.0 / effDensityBpm,
      );
    } else {
      _densityCadence.reset();
    }
    // The master clock has its own start; the fast start would run on the old
    // trackers' tempo. If the master gives up before it ever had a beat (no
    // model reading), the old trackers take over, fast start included.
    if (_clock.masterLeads) {
      if (_clock.masterHasBeat) {
        _fsParked = false;
      } else if (!_fsHanded) {
        _fsParked = true;
      }
      _fsHanded = true;
    } else if (_fsParked) {
      _fsParked = false;
      _fsHanded = false;
      _fsFirstMs = -1; // the deadline counts from the take-over
    }
    if (_fsActive && _fastStartFrame(a, nowMs)) return;

    // ── Grid-vs-music offset telemetry (anticipation phase 1) ────────────────
    // On each gated-onset rising edge while locked, measure where the REAL
    // musical onset sits relative to the internal grid. Positive = onset before
    // the next grid beat (grid late vs music), negative = onset just after a
    // grid beat (grid early). Aggregated per beat_sample as 'goff' — this is
    // the number that answers "beats feel late" objectively.
    // The same samples also feed the closed-loop lead adapter, so the goff
    // measurement must run even when no telemetry hook is attached.
    final bool gridTrusted =
        a.beatClockState != BeatConfidence.searching && a.bpm > 0;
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
    // Stamp it here, not at the return sites: the legacy path wrote this in
    // three different branches, so an early return silently froze dt and every
    // time-based EMA below it drifted by whatever the fallback happened to be.
    _lastAudioTimestampMs = a.raw.timestamp;

    // Acoustic-evidence update.  Cheap (two exp()s, two multiplies, two adds)
    // and runs once per frame.  After this call, [_evidence.isSilent],
    // [_evidence.isPlaying] and [_evidence.isMasked] are up to date.
    // Presence telemetry is reported by the effect-independent instance in
    // visualizer_screen (v1.2.7 showed presence_avg=0 on non-swap styles
    // because only SwapEffect reported) — do NOT re-add the sample call here
    // or window means get double-counted while SwapEffect is active.
    _evidence.update(a, nowMs, dtMsAudio);

    // bl_heard: an onset after a gap swaps now, in every clock state — a
    // sparse intro may never lock, and while the clock searches the wake and
    // beat-less paths below return before BarCadence (spliced
    // s1_chords_silent: half the chords missed when this sat further down).
    // The grid takes the next crossing whole.
    // bl_dh_rate below the tempo level: a heard hit (a chord, a note after a
    // pause) may still change the colour — "change when something happens" —
    // but not closer than 4 beats to the last change (piano_s1: without the
    // hits the watchdog filled the gaps, 8 forced swaps).
    // While the grid leads at a slower level the hit would be held anyway
    // (_calmBlocks): it must not snap the grid or end the frame either.
    final double minDroughtMs =
        4 * 60000.0 / (a.bpm > 0 ? a.bpm : 120.0);
    final bool hasSwapDrought =
        _lastColorSwapMs <= 0 || nowMs - _lastColorSwapMs >= minDroughtMs;
    final bool isDrumlessBreakHit = _barCadence.symmetryGuard &&
        _lastKickOnsetMs > 0 &&
        kickOnset &&
        kickGapMs >= 1500.0 &&
        _lastColorSwapMs > 0 &&
        hasSwapDrought;
    final bool isBreakPause = _barCadence.symmetryGuard &&
        _lastColorSwapMs > 0 &&
        hasSwapDrought &&
        ((_heardOnset && _heard.gapBeforeMs >= 1000.0) || isDrumlessBreakHit);
    // fe_steady_pace: while the grid leads, a drop brings no extra change in
    // between (the grid is still re-placed by it).
    final bool allowBlh = _clock.steadyPace
        ? !barCadenceLeads(nowMs)
        : !_blhGridLock || !barCadenceLeads(nowMs) || _shownDrop(a);
    if (_clock.steadyPace && _shownDrop(a) && barCadenceLeads(nowMs)) {
      _barCadence.snapNextObservation(phaseOnly: false);
    }
    if (allowBlh &&
        !_startHeld &&
        (!barCadenceLeads(nowMs) || _shownDrop(a) || isDrumlessBreakHit) &&
        (_shownDrop(a) || isBreakPause || hasSwapDrought) &&
        (_shownDrop(a) ||
            isDrumlessBreakHit ||
            _heard.takeHit(
                nowMs: nowMs.toDouble(), onset: _heardOnset, bpm: a.bpm))) {
      _barCadence.snapNextObservation(phaseOnly: false);
      // `blh`: a swap on a heard onset, not on the grid — its own tag, so the
      // calm gate and the telemetry can tell it from a BarCadence edge.
      if (_commitUnifiedSwap(nowMs, a, forced: true, path: 'blh')) {
        _noteBlSwap(nowMs, 'hit', 'hit');
        _unifiedChain.notePriorFire(nowMs.toDouble());
        _metronome.notePhaseAnchor();
      }
      // The same bookkeeping as the wake swap, so it does not fire again
      // on the next frame.
      _wasSilent = false;
      _texturalNovelty.reset();
      return;
    }

    // ── Immediate wake swap (startup / silence-resume) ──────────────────────
    // The instant audio is present after silence — or on the very first frame
    // of a session (no swap yet) — flip once now so the visual reacts without
    // waiting for a tempo lock or the textural min-hold. This ports the legacy
    // silence→music wake swap, which sits after the unified return and so never
    // ran with the chain on; it is what removes the "dead first seconds" at
    // startup. The anti-strobe floor still applies, and we seed the chain's
    // fire clock + reset textural so neither double-fires right after.
    //
    // Path `wk`, not the chain's `uc`: this swap is not a beat decision and it
    // is the one that opens every session, so leaving it under the chain's tag
    // puts a startup artefact inside the cadence count it is measured against.
    if ((_wasSilent || _lastColorSwapMs <= 0) &&
        !_startHeld &&
        !_evidence.isSilent &&
        !_fsActive &&
        !barCadenceLeads(nowMs)) {
      final gapOk = _lastColorSwapMs <= 0 ||
          (nowMs - _lastColorSwapMs) >= _absoluteMinSwapGapMs;
      if (gapOk) {
        _commitUnifiedSwap(nowMs, a, path: 'wk');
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
      // fast_start: the beat-less path stands aside while the start runs.
      final beatless = !chainCanFire &&
          !_evidence.isSilent &&
          !_fsActive &&
          !barCadenceLeads(nowMs);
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
        if (tr.decision == TexturalDecision.fire &&
            _heard.heardRecently(nowMs: nowMs.toDouble(), bpm: a.bpm)) {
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
    // ── Emission ─────────────────────────────────────────────────────────────
    // ONE causal FIRE/COAST/RESET gate owns the swap decision. It consumes the
    // already-trustworthy lock (bpm / msToNextBeat / clarity / gridTrust):
    // FIRE swaps, COAST/RESET hold the current colour ("raje nic kot
    // off-beat"). The 1031-line legacy gauntlet this replaced was removed
    // 2026-09-12 — `se_unified_chain_enabled` had been NULL on every config row
    // since the chain shipped, so the Dart default kept it on and the old path
    // had not executed in production once.
    // Parked phase-guard swap: commit on the first grid edge (or on expiry —
    // never-freeze). Lock loss drops the stale intent: the textural regime
    // owns searching and a parked mid-song colour flip from the old grid
    // would land at a meaningless time.
    // A swap parked by the old path is not a BarCadence tick: drop it while
    // BarCadence leads (owner rule, 2026-09-26).
    if (_pgPending && barCadenceLeads(nowMs)) _pgPending = false;
    if (_pgPending) {
      if (a.beatClockState == BeatConfidence.searching) {
        _pgPending = false;
      } else {
        final beatMs = a.bpm > 0 ? 60000.0 / a.bpm : 500.0;
        final due = phaseGuardCommitDue(
          isBeat: a.isBeat,
          phase: _beatAlignmentPhase(a),
          prox: _effPhaseGuardProx(a),
          nowMs: nowMs.toDouble(),
          pendingSinceMs: _pgPendingSinceMs.toDouble(),
          beatMs: beatMs,
          expiryBeats: _phaseGuardExpiryBeats,
          proxLate: _effPhaseGuardProxLate(a),
        );
        final absOk = nowMs - _lastColorSwapMs >= _absoluteMinSwapGapMs;
        // cm_park_keep_parity: an edge that would put this commit an odd
        // number of beats from the previous one is not a commit point — wait
        // for the next one that is. The next stride tick is one stride away,
        // so the wait is bounded and the watchdog stays the liveness floor.
        final parityOk = parkParityAllows(
          enabled: _parkKeepParity && _pgFromMetronome,
          stride: _pgPendingStride,
          sinceLastSwapMs: (nowMs - _lastColorSwapMs).toDouble(),
          beatMs: beatMs,
        );
        // Once per park, not once per frame: the park is re-evaluated on every
        // audio frame and a per-frame tag would count ~20 per held beat.
        if (due && !parityOk && !_pgParityLogged) {
          _pgParityLogged = true;
          _logBlock('ph');
        }
        if (due && absOk && parityOk) {
          _pgPending = false;
          _commitUnifiedSwap(nowMs, a,
              forced: _pgPendingForced,
              path: _pgPendingGrid
                  ? 'cg'
                  : (_pgFromMetronome ? 'cmp' : null),
              parked: true);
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
      // The guard sees the SHARED term only; this device's own offset is added
      // after it, where nothing can reject it — then the SUM is bounded, the
      // same ceiling the solo path gets. Adding the offset here without
      // [boundedLead] would leave this sibling caller unbounded, which is the
      // original defect one level down.
      fireLeadMs: _appliedFireLeadMs = _sharedLeadEnabled
          ? boundedLead(sharedFireLead(
              localLeadMs: sharedFireLeadMs,
              hostLeadMs: _hostFireLeadMs,
              maxDeviationMs: _sharedLeadMaxDevMs,
            ))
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

    // cm_bar_lock: the grid phase itself says when, BarCadence says which beat.
    // Nothing is parked, so nothing can be released a beat late.
    // The chain itself (phase choice, anti-phase test, coast, searching
    // reset) is [ShowClock.tickBasic]; the colour decisions stay here.
    if (_barLock && _metronome.enabled) {
      final state = a.beatClockState;
      final inScope = state != BeatConfidence.searching &&
          pgGuardScope(state: state, driftingEnabled: _cmDrifting) &&
          a.bpmConfidence >= _metronome.minConf &&
          !_evidence.isSilent;
      // Stride inputs and the tempo check are read only in scope; nothing
      // between here and BarCadence.onFrame touches them.
      final pllOk = inScope && _srcAgree(a, nowMs);
      if (inScope) {
        _barCadence.sectionStride = sectionStrideEnabled;
        _barCadence.overrideCapMs = _density.rateEnabled ? _density.capMs : 0;
        _barCadence.strideOverride = sectionStrideOverride;
      }
      if (_clock.masterLeads && inScope) {
        _appliedFireLeadMs =
            _clock.forTorch ? a.smcTorchLeadMs : a.smcScreenLeadMs;
      }
      final edge = _clock.tickBasic(
        a: a,
        nowMs: nowMs,
        inScope: inScope,
        pllOk: pllOk,
        leadMs: _appliedFireLeadMs,
        calm: _calmNow,
      );
      if (_clock.mode == ShowClockMode.inScope) {
        // fast_start: the grid has the flywheel now. No wait for the chain's
        // beat-less debounce any more — while BarCadence leads, the beat-less
        // path may not swap at all ([barCadenceLeads]). Waiting for it held
        // +82 (db56b7f2) in the fast start for a whole 22-min session, on a
        // Dart IOI tempo 20 % off the published one.
        _fsHanded = true;
        _pgPending = false;
        final live = _clock.live;
        final liveSrc = _clock.liveSrc;
        final onsetSteer = _clock.onsetSteer;
        final pllTrusted = _clock.pllTrusted;
        _noteCadence(_barCadence.stride);
        _barBeatCheck();
        _barTelemetry(nowMs);
        if (edge) {
          _barNoteSwap(nowMs);
          final onsetPhase = _clock.onsetPhase;
          var d = onsetPhase.phase - _beatAlignmentPhase(a);
          d -= d.roundToDouble();
          onOnsetPhase?.call(d, onsetPhase.confidence, onsetSteer);
          onPllPhase?.call(_beatAlignmentPhase(a));
          onOnsetCandidates?.call({
            'b01': onsetPhase.confidence,
            'osf': _clock.opOsf.confidence,
            'nb': _clock.opNatBeat.confidence,
            'bass': _clock.opBass.confidence,
          });
          // forced: skips the pulse refractory — the swap IS the beat, and a
          // chain pulse a few ms earlier must not cancel it. The absolute
          // colour floor still applies.
          // In the calm path the edge is the tempo grid itself; a quiet part
          // has no onsets to hear (sl_dyn QUIET would freeze otherwise).
          final heard = _calmNow ||
              _dhSlow ||
              _heard.allowEdge(nowMs: nowMs.toDouble(), bpm: a.bpm);
          if (!heard) _logBlock('hd');
          if (heard && _commitUnifiedSwap(nowMs, a, forced: true, path: 'bl')) {
            final seen = _barCadence.lastObservedMs;
            final free = !pllTrusted ||
                seen < 0 ||
                a.bpm <= 0 ||
                nowMs - seen > 1.5 * 60000.0 / a.bpm;
            _noteBlSwap(nowMs, free ? 'fw' : 'in',
                live && liveSrc != PhaseSourceSelector.pll
                    ? liveSrc
                    : _phaseSource(a, onsetSteer));
          }
        } else if (r.decision == BeatChainDecision.fire &&
            _holdPulse &&
            _barPulseOk()) {
          _commitUnifiedPulse(nowMs, a);
        }
        return;
      }
      // bl_coast_ms: no grid for a moment (searching, low confidence) — the
      // flywheel keeps the last tempo instead of handing the colour back to
      // the old path. Only after the window runs out does it reset.
      if (_clock.mode == ShowClockMode.coast) {
        _pgPending = false;
        if (_clock.coastStarted) {
          onBarEvent?.call('coast_start', {
            'bpm': double.parse(_barCadence.anchorBpm.toStringAsFixed(1)),
          });
        }
        _barBeatCheck();
        if (edge) {
          // In the calm path the edge is the tempo grid itself; a quiet part
          // has no onsets to hear (sl_dyn QUIET would freeze otherwise).
          // bl_dh_rate keeps bl_heard here: a coasting grid in a room gone
          // silent gets nothing.
          final heard = _calmNow ||
              _heard.allowEdge(nowMs: nowMs.toDouble(), bpm: a.bpm);
          if (!heard) _logBlock('hd');
          if (heard && _commitUnifiedSwap(nowMs, a, forced: true, path: 'bl')) {
            _noteBlSwap(nowMs, 'co', 'fly');
          }
        } else if (r.decision == BeatChainDecision.fire &&
            _holdPulse &&
            _barPulseOk()) {
          _commitUnifiedPulse(nowMs, a);
        }
        return;
      }
      if (_clock.coastExpiredMs >= 0) {
        onBarEvent?.call('coast_end', {
          'ms': _clock.coastExpiredMs,
          'how': 'expired',
        });
      }
    }

    // While the master clock is on, nothing else keeps time: without its beat
    // only the beat-less path above and the watchdog may change the colour.
    if (_clock.masterLeads) return;

    // Metronomic cadence: count the grid tick whether or not the chain shows
    // it, then let the metronome — not the evidence — decide the colour.
    _cmDropPending = _cmDropPending || _shownDrop(a);
    var cmSwap = false;
    if (r.due) {
      cmSwap = _metronome.onTick(
        nowMs: nowMs.toDouble(),
        bpm: a.bpm,
        locked: pgGuardScope(
          state: a.beatClockState,
          driftingEnabled: _cmDrifting,
        ),
        bpmConf: a.bpmConfidence,
        isDownbeat: a.isDownbeat,
        breakdown: a.musicalSection == MusicalSection.breakSection,
        dropEdge: _cmDropPending,
        gainFactor: a.gainFactor,
        accentCycle: a.accentCycle,
        accentPhase: a.accentPhase,
        onsetConfirmed: onsetConfirmedFor(
          gatedOsf: a.gatedOsf,
          gatedOnset: a.gatedOnset,
          threshold: a.onsetThreshold,
          domainFix: _onsetDomainFix,
        ),
      );
      if (_metronome.active) _cmDropPending = false;
    }
    if (_metronome.active) {
      _noteCadence(_metronome.stride);
      if (cmSwap) {
        // The metronome owns the RATE, not the instant: its tick is the
        // chain's lead-shifted `due`, which can land far from the grid edge
        // when the grid re-phases. Sessions 3dfdf2f2 / 7df10429 (1.4.9)
        // committed 97 % of colours on this path and never reached the
        // mid-beat guard below, so blocks.pg was 0 while 27 % of swaps sat
        // in the middle half of the beat and 44 % landed >60 ms late.
        // se_grid_commit: park every locked cm swap for the grid edge, not
        // only the ones the mid-beat guard catches.
        final toGrid =
            _gridCommit && a.beatClockState == BeatConfidence.locked;
        // cm_park_keep_parity: the direct commit is the sibling of the park
        // release below, and guarding only one of them leaves the other free
        // to put the cadence back off the stride grid. Off-parity here means
        // park, not drop — the release site then waits for an edge that is on
        // it, under the same bounded expiry.
        final cmParityOk = parkParityAllows(
          enabled: _parkKeepParity,
          stride: _metronome.stride,
          sinceLastSwapMs: (nowMs - _lastColorSwapMs).toDouble(),
          beatMs: a.bpm > 0 ? 60000.0 / a.bpm : 500.0,
        );
        if (!cmParityOk ||
            toGrid ||
            phaseGuardDefers(
              enabled: _phaseGuardEnabled,
              locked: a.beatClockState == BeatConfidence.locked,
              isBeat: a.isBeat,
              phase: _beatAlignmentPhase(a),
              prox: _effPhaseGuardProx(a),
              proxLate: _effPhaseGuardProxLate(a),
            )) {
          _pgPending = true;
          _pgPendingSinceMs = nowMs;
          _pgPendingForced = r.forced;
          _pgPendingGrid = toGrid;
          _pgFromMetronome = true;
          _pgPendingStride = _metronome.stride;
          _pgParityLogged = false;
          _logBlock(!cmParityOk ? 'pp' : (toGrid ? 'gc' : 'pg'));
          if (_holdPulse) _commitUnifiedPulse(nowMs, a);
        } else {
          _commitUnifiedSwap(nowMs, a, path: 'cm');
        }
      } else if (r.decision == BeatChainDecision.fire) {
        if (_holdPulse) _commitUnifiedPulse(nowMs, a);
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
      // Weak evidence: the metronome's clarity EMA is fed on every due tick,
      // locked or not, so it is valid here even while the metronome itself is
      // inactive — which is exactly the drifting case where nothing else
      // guards this path (session c77053b7: 1.72 swaps/beat while drifting at
      // a 0.25 good ratio). A burst still overrides via the chain's own FIRE.
      if (_weakStrideEnabled && _metronome.weakEvidence && effStride < 2) {
        effStride = 2;
      }
      // Last, so it floors whatever the other rules produced rather than
      // being overwritten by them.
      effStride = startupStrideFloor(
        bpm: a.bpm,
        locked: a.beatClockState == BeatConfidence.locked,
        current: effStride,
      );
      _noteCadence(effStride);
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
      // se_uc_locked_only: the same lock test the metronome already applies,
      // on the colour only. False routes this FIRE into the `else` below —
      // the withheld-colour branch that already exists — so the brightness
      // still pulses on every beat and nothing new is added to the gauntlet.
      if (strideOk &&
          gapOk &&
          ucColourAllowed(a.beatClockState) &&
          (!_heard.enabled ||
              _heard.heardRecently(nowMs: nowMs.toDouble(), bpm: a.bpm))) {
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
          locked: pgGuardScope(
            state: a.beatClockState,
            driftingEnabled: _pgDriftingEnabled,
          ),
          isBeat: a.isBeat,
          phase: _beatAlignmentPhase(a),
          prox: _effPhaseGuardProx(a),
          proxLate: _effPhaseGuardProxLate(a),
        )) {
          // se_pg_drifting: the expiry runs from the FIRST park, not the last.
          // A mid-beat run re-arms this branch on every FIRE, and refreshing
          // the clock each time pushes the never-freeze expiry out for as long
          // as the run lasts. Locked keeps the legacy refresh so the flag
          // cannot move it — and with the flag off this site is unreachable
          // while unlocked, so the two are the same thing there.
          final rearm = _pgPending &&
              a.beatClockState != BeatConfidence.locked;
          _pgPending = true;
          if (!rearm) _pgPendingSinceMs = nowMs;
          _pgPendingForced = r.forced;
          _pgPendingGrid = false;
          _pgFromMetronome = false;
          _logBlock('pg');
          if (_holdPulse) _commitUnifiedPulse(nowMs, a);
        } else {
          _commitUnifiedSwap(nowMs, a, forced: r.forced);
        }
      } else {
        _commitUnifiedPulse(nowMs, a);
      }
    }
  }



  /// The LAST COMMON POINT before pixels (§11.5).
  ///
  /// Every path in [paint] that fills the screen hands its final colour here,
  /// with a tag saying which path it was. The screen wires the photosensitivity
  /// guard and the drawn-event telemetry onto this one seam. Null = draw as-is.
  ///
  /// Why it is here and not in `VisualizerPainter`: the painter only ever saw
  /// the palette PAIR, so it could count a colour swap and was blind to the
  /// whitening pulse and to the group crossfade. A guard that covers one of
  /// several drawing paths is not a guard.
  Color Function(Color colour, String source)? drawGate;

  /// Smooth monotonic crossfade seam for slow/melodic music (`introCalm`/`outro`),
  /// wired to `VisualSafetySeam.admitAmbientWash` so 1.8 s cosine glides pass
  /// with zero false `'fl'` blocks even on saturated-red palettes.
  Color Function(Color colour, String source)? washGate;

  void _fill(Canvas c, Size s, Color colour, String source) {
    _fillPaint.color = drawGate?.call(colour, source) ?? colour;
    c.drawRect(Offset.zero & s, _fillPaint);
  }

  void _fillWash(Canvas c, Size s, Color colour, String source) {
    _fillPaint.color = washGate?.call(colour, source) ?? colour;
    c.drawRect(Offset.zero & s, _fillPaint);
  }

  /// Test seam: the colour that last filled the screen, AFTER [drawGate]. The
  /// canvas cannot be read back, and what the guard actually let through is the
  /// only thing worth asserting on.
  @visibleForTesting
  Color get debugFillColour => _fillPaint.color;

  @visibleForTesting
  void debugForceSwap() => _showingA = !_showingA;

  @visibleForTesting
  void debugCommitPulse(int nowMs, AnalyzedAudio a) => _commitUnifiedPulse(nowMs, a);

  @visibleForTesting
  set debugLastColorSwapMs(int ms) => _lastColorSwapMs = ms;

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    if (basicActive) {
      final frame = activeBasicShow.frame(groupBasicTime?.call() ?? SessionClock.nowMs);
      _showing = frame.mix < 0.5;
      _fill(
          c,
          s,
          // A clean cut at the half-way point, no A→B blend (owner rule).
          ColorSafety.brightenPreservingSaturation(
              frame.mix < 0.5 ? a : b, frame.pulse),
          'grp');
      return;
    }
    // Per-beat brightness pulse: every chain FIRE triggers the VSM; rendering
    // its intensity here is what makes pulse-without-colour-swap visible at
    // all (previously the intensity was advanced but discarded, so brightness
    // pulses did nothing on screen).
    // Before a drop the colour stands still: no brightness pulse on it either.
    final advanced = _vsm.advance(deltaTimeMs);
    final pulse = (showState?.holds ?? false) ? 0.0 : advanced;
    // Smooth 1.8 s cosine crossfade ONLY in slow/beatless music (never during
    // rhythmic cuts, which stay crisp A<->B). When v180 UMS is active, only
    // _umsCalmActive decides slow blend so legacy calm flags never leak in.
    // The first hit after a wait is a clean cut.
    final cut = _cutMs > 0;
    if (cut) _cutMs -= deltaTimeMs;
    // An unsure tempo changes softly.
    final unsure = (showState?.sureness ?? 1) < 0.35;
    final slowBlendMode = !cut &&
        (unsure || (_umsActive
            ? _umsCalmActive
            : (_calmNow ||
                (!_clock.leading && !_fsActive && _texturalNoveltyEnabled))));
    if (slowBlendMode) {
      final targetMix = _showingA ? 0.0 : 1.0;
      final step = (deltaTimeMs / 1800.0).clamp(0.0, 1.0);
      _umsCalmMix += (targetMix - _umsCalmMix).clamp(-step, step);
      final eased = 0.5 - 0.5 * cos(pi * _umsCalmMix.clamp(0.0, 1.0));
      final calmColor = Color.lerp(a, b, eased) ?? (_showingA ? a : b);
      _fillWash(c, s, calmColor, 'calm_wash');
      return;
    }
    _umsCalmMix = _showingA ? 0.0 : 1.0;
    final base = _jumpBase(a, b, deltaTimeMs);
    final gain = pulseGainAt(_bpmConfidence);
    if (pulse > 0.01 && gain > 0) {
      final boost = pulse * gain;
      _fill(
          c,
          s,
          _pulseSaturate
              ? ColorSafety.brightenPreservingSaturation(base, boost)
              : Color.lerp(base, const Color(0xFFFFFFFF), boost)!,
          'pulse');
    } else {
      _fill(c, s, base, 'swap');
    }
  }

  @override
  void reset() {
    gridFlipFloor.reset();
    basicShow.reset(); groupBasicShow = null; groupBasicTime = null;
    _showingA = true;
    _umsActive = false;
    _umsCalmActive = false;
    _umsCalmMix = 0.0;
    _umsLastCalmGlideMs = -10000;
    _restingLow = false;
    _cutMs = 0;
    _umsBeatCounter = 0;
    if (_ownsSectionLevel) _sectionLevel.reset();
    _hostJump = null;
    _lastShadowStride = 0;
    _beatPresence.reset();
    _evidenceGate.reset();
    _hearing.reset();
    _heard.reset();
    _density.reset();
    _pulseState.reset();
    _calmEnergyFrames = 0;
    _isCalmEnergy = false;
    _calmEnergyEnteredMs = -1;
    _prevCalmNow = false;
    _prevDyn = DynRate.normal;
    _fsFirstMs = -1;
    _fsStarted = false;
    _fsHanded = false;
    _fsParked = false;
    _firstFrameMs = -1;
    _masterHeldMs = -1;
    _beatHeld = false;
    _lastColorSwapMs = 0;
    _lastVisualEventMs = 0;
    _beatsSinceColorSwap = 0;
    _prevGatedOnset = 0.0;
    _prevHeardBandE = 0.0;
    _lastKickOnsetMs = -1;
    _densityCadence.reset();
    _peakGoff.reset();
    _adaptiveLead.reset();
    _lastAudioRms = 0.0;
    _hostFireLeadMs = null;
    _lastEnergyPulseMs = 0;
    _prevBeatlessOnset = 0.0;
    _cadenceStride = 0;
    _bpm = 0.0;
    _bpmConfidence = 0.0;
    _pgPending = false;
    _pgPendingSinceMs = 0;
    _pgPendingForced = false;
    _pgPendingGrid = false;
    _pgFromMetronome = false;
    _pgPendingStride = 1;
    _pgParityLogged = false;
    // Seed EMA at a neutral baseline so the relative-spike gate does not fire
    // on every early transient while the 2-second τ EMA settles from zero.
    // At 0.0, osfIsRelativeSpike fires when osf > 0.02 * 1.6 = 0.032 —
    // essentially any sound. At 0.25 it requires osf > 0.40, which matches
    // what the absolute strongOsfThresh (0.78) is designed to guard against.
    _wasSilent = false;
    _silentFrame = false;
    _prevBeatClockState = BeatConfidence.searching;
    _rmsGate.reset();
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
    _recentGaps.clear();
    _prevSwapMsForSpacing = 0;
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
  double ageMs = 0.0;      // accumulated paint dt (audio-clock safe, MS-07)
  _PulseWave(this.startMs, this.intensity, this.lifetimeMs, this.bandScale,
      this.accent, this.strength, this.travelFrac, this.ease);
}

/// One `pe_clean_rings` ring (issue-134): frozen at spawn, constant speed.
class _CleanRing {
  final int lifeMs; // centre to past the corner, constant speed
  final int n; // rings on screen at spawn: width = 0.40 · spacing
  /// Width as a share of the spacing, frozen at spawn (issue-148).
  double widthFrac = 0.40;
  double ageMs = 0.0;
  /// Normalized travel progress [0, 1] used by `pe_cr_smooth` so all active
  /// rings advance at the same shared speed and can never overtake each other.
  double p = 0.0;
  _CleanRing(this.lifeMs, this.n);
}

class PulseEffectV2 extends VisualizerEffect {
  PulseEffectV2({
    VisualSafetySeam? safetySeam,
    this.safetyClockMs,
  }) : safetySeam = safetySeam ?? VisualSafetySeam() {
    _v2.admit = _bookRing;
  }

  final VisualSafetySeam safetySeam;
  int Function()? safetyClockMs;

  /// Time for the flash budget. Audio frames carry the wall clock, painting
  /// uses the session clock; with the master clock (`smc_enabled`) every kind
  /// of flash is booked on the painting clock, or the gap between them would
  /// mean nothing. Without it as before.
  int _seamMs(int nowMs) => safetySeam.limiter.strictGapMs > 0
      ? safetyClockMs?.call() ?? nowMs
      : nowMs;
  int _paintClockMs = 0;
  Color _lastColorA = const Color(0xFF101014);
  Color _lastColorB = const Color(0xFFFFFFFF);
  Color? _lastBloomColor;

  @visibleForTesting
  Color get debugBgColor => _bgPaint.color;

  @visibleForTesting
  double get debugImpactFlash => _impactFlash;

  @visibleForTesting
  Color? get debugLastBloomColor => _lastBloomColor;

  @visibleForTesting
  int get debugWaveCount => _waves.length;

  @visibleForTesting
  int? get debugOldestWaveLifeMs =>
      _waves.isEmpty ? null : _waves.first.lifetimeMs;

  @visibleForTesting
  double? get debugOldestWaveAgeMs =>
      _waves.isEmpty ? null : _waves.first.ageMs;

  final List<_PulseWave> _waves = [];
  int _maxWaves = 3; // dynamic — scales with BPM, kept low so it stays calm
  int _lifetimeMs = 800; // ring travel time in ms (scaled by _speed)
  double _impactFlash = 0.0; // brief center bloom on beat
  double _centroid = 0.5;    // smoothed spectral centroid (bass=thick, treble=thin)
  double _subBass  = 0.0;    // smoothed sub-bass energy — kick weight fattens rings
  int _ambientRingIntervalMs = 4800; // NO PULSE calm ambient breathing cadence
  int _lastAmbientRingMs = -10000;
  final _bgPaint = Paint();
  // Fill, not stroke: the ring is a three-stop radial gradient painted as a
  // disc, and paint() has always overwritten this to fill. The stroke here was
  // left over from an outlined ring and read as if the band were an outline.
  final _ringPaint = Paint()..style = PaintingStyle.fill;
  final _flashPaint = Paint();
  // Reusable lists for radial gradients to eliminate per-frame heap allocations.
  final List<Color> _flashColors = [
    const Color(0x00000000),
    const Color(0x00000000),
  ];
  final List<Color> _ringColors = [
    const Color(0x00000000),
    const Color(0x00000000),
    const Color(0x00000000),
    const Color(0x00000000),
    const Color(0x00000000),
  ];
  final List<double> _ringStops = [0.0, 0.25, 0.5, 0.75, 1.0];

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

  // ── Sharp ring mode (issue-104, dark `pe_sharp`) ──────────────────────
  // Owner 2026-12-11: the soft gradient rings + centre bloom read as blur up
  // close and as nothing from a distance (a phone 5 m away is one pixel, only
  // its whole-screen brightness reads). Sharp mode: one thick, hard-edged
  // ring of colour B per main beat on a plain colour-A background, at most
  // two on screen; the bar's first beat starts as a full disc that floods the
  // screen. Every beat up to 140 BPM, every 2nd above; a drop rings every beat
  // for one bar; no pulse = one slow dim ring every few seconds.
  bool _sharp = false;
  int _sharpBeatInBar = -1;
  int _sharpBeatCount = 0;
  int _sharpDropLeft = 0;
  bool _peStrideBarLock = false;
  int _peStrideHoldMs = 4000;
  int _peActiveStride = 0;
  int _peCandStride = 0;
  int _peCandSinceMs = -1;
  int _lastSharpSpawnMs = -100000;
  double _sharpEnergy = 0.5;

  /// Floor between two sharp rings. A ring is a large-area luminance change,
  /// so it is held well under WCAG 2.3.1's 3 per second (<= 2.5/s).
  static const int sharpMinSpawnGapMs = 400;
  static const int sharpMaxRings = 2;

  @visibleForTesting
  bool get debugSharp => _sharp;

  // ── Clean rings (issue-134, dark `pe_clean_rings`) ────────────────────
  // Field 165: Pulse's shade and brightness wandered — ring opacity followed
  // loudness (0.7–1.0, 0.45 in NO PULSE) so colour B blended into A, brt_env
  // moved the panel 0.65–1.0, thickness followed loudness, the oldest ring
  // was cut mid-screen at the 2-ring cap, and the stride flipped at 140 BPM
  // with no hysteresis. On: one ring per ShowClock beat (every 2nd above
  // 150 BPM, back to every beat under 140), colour B fully opaque over A,
  // constant speed, never cut, nothing from loudness, sections or accents.
  // Tempo sets only time: n rings on screen (2 under 95 BPM, 3 over 105,
  // held in between), life = n · ring interval, width = 0.40 · spacing so
  // a ring is never wider than half the gap to the next (w <= dr / 2).
  // No ring when the clock does not lead or in silence; rings in flight
  // always finish.
  bool _clean = false;
  final List<_CleanRing> _cleanRings = [];
  int _cleanStride = 0; // 0 = not chosen yet
  int _cleanN = 0;
  int _cleanBeatCount = 0;
  bool _masterClock = false; // `smc_enabled`
  int _lastCleanRingMs = -1;
  static const double cleanWidthFrac = 0.40;
  static const int cleanMaxRings = 8; // safety: skip a spawn, never evict

  /// Smallest gap between two rings, share of the way to the corner
  /// (issue-148, shared state on): a ring that would come closer is skipped.
  static const double cleanMinGapFrac = 0.10;

  /// One place in the shared flash budget for a ring born now.
  bool _bookRing(int nowMs) => safetySeam.chargeRing(_seamMs(nowMs));

  /// Adds one ring. With the shared state: width follows the music's power and
  /// the gap to the ring before never drops under [cleanMinGapFrac]; all
  /// rings share one speed (`pe_cr_smooth`), so the gap then stays. False =
  /// skipped.
  bool _addCleanRing(int lifeMs, int n, ShowState? show, int nowMs) {
    final ring = _CleanRing(lifeMs, n);
    if (show != null) {
      if (show.locked) return false;
      // Calm, or the breath before a drop: fewer rings, never none.
      final slowMs = show.calm || show.holds
          ? 4000
          : min(4000, show.barGapMs ~/ 2);
      if (_cleanRings.isNotEmpty && _cleanRings.last.ageMs < slowMs) {
        return false;
      }
      ring.widthFrac = (0.20 + 0.30 * show.level).clamp(0.30, 0.50);
      if (_crSmooth && _cleanRings.isNotEmpty) {
        final last = _cleanRings.last;
        final lastW = last.widthFrac / last.n;
        // Inner edge of the last ring, in shares of the way to the corner.
        final inner = last.p * (1 + lastW / 2) - lastW / 2;
        if (inner < ring.widthFrac / n / 2 + cleanMinGapFrac) return false;
      }
    }
    if (!_bookRing(nowMs)) return false;
    _cleanRings.add(ring);
    return true;
  }

  // `pe_cr_area` (2026-12-18, issue-138, dark, needs pe_clean_rings): rings
  // move at constant speed in SCREEN AREA, not in radius. Audit of 166:
  // with rings at constant radial speed the share of the screen in colour B
  // swings 29 % -> 50 % once per beat at n = 2 (a ring near the centre is a
  // small annulus, one near the edge a large one), which reads from a
  // distance as the whole screen pulsing ("bangs"). On: u = (area of the
  // screen within radius r) / (screen area) runs linearly in time; ring k
  // covers u in [c - h, c + h], h = share / (2n), centres 1/n apart, born at
  // c = -h (the leading edge leaves the centre on the beat) and gone at
  // c = 1 + h (past the corner). A whole number n of rings per screen keeps
  // the B share of the screen at exactly [_crShare] at every instant; the
  // ring looks thick in the middle and thin at the edge. Opacity stays 1.0.
  bool _crArea = false;
  double _crShare = 0.40;
  double get crShare => _crShare;
  bool get crAreaActive => _clean && _crArea;
  // `pe_cr_smooth` (dark, needs pe_clean_rings): clean hollow rings from the
  // center (no solid dot / bubble-pop at r=0) advancing at one shared speed
  // `_cleanCurrentLifeMs` so faster tempo rings can never overtake older rings.
  bool _crSmooth = false;
  bool _crStride2 = false;
  // issue-147 (dark `fe_bc_drop_grid`): a drop adds no ring off the grid; the
  // next grid ring stays on the shared step.
  bool _dropGrid = false;
  double _cleanCurrentLifeMs = 1500.0;
  bool get crSmoothActive => _clean && _crSmooth;
  bool get crStride2Active => _clean && _crStride2;
  @visibleForTesting
  List<double> get debugCleanRingProgress =>
      [for (final r in _cleanRings) r.p];
  Size _crTableSize = Size.zero;
  final List<double> _crTable = []; // r at u = i / (len - 1)
  /// True while `pe_clean_rings` draws the rings (the screen then holds a
  /// fixed panel brightness).
  bool get cleanActive => _clean;
  @visibleForTesting
  int get debugCleanRingCount => _cleanRings.length;

  /// Each ring's (inner edge, outer edge) as shares of the way to the corner
  /// (`pe_cr_smooth`).
  @visibleForTesting
  List<(double, double)> get debugCleanRingEdges => [
        for (final r in _cleanRings)
          (
            r.p * (1 + r.widthFrac / r.n / 2) - r.widthFrac / r.n / 2,
            r.p * (1 + r.widthFrac / r.n / 2) + r.widthFrac / r.n / 2,
          ),
      ];
  @visibleForTesting
  List<int> get debugCleanRingLives =>
      [for (final r in _cleanRings) r.lifeMs];
  @visibleForTesting
  List<int> get debugCleanRingNs => [for (final r in _cleanRings) r.n];
  @visibleForTesting
  int get debugCleanStride => _cleanStride;

  /// Ring width for [n] rings on screen and exit radius [exitR] (pixels).
  /// The ring centre travels 0 … exitR + w/2 in n intervals, so the spacing
  /// is dr = (exitR + w/2) / n and w = 0.40 · dr solves to this.
  static double cleanRingWidth(double exitR, int n) =>
      cleanWidthFrac * exitR / (n - cleanWidthFrac / 2);

  // Music-shaped rings (issue-131, dark `pe_adapt`, sharp only): count,
  // travel time and thickness follow tempo, section and loudness.
  final PulseRingPlanner _plan = PulseRingPlanner();
  bool get adaptActive => _sharp && _plan.enabled;

  // Hybrid core + phase-clocked rings (issue-129, dark `pe_v2`, `pe_v2_bg`).
  final PulseV2Engine _v2 = PulseV2Engine();
  bool get v2Active => _v2.enabled;

  @visibleForTesting
  PulseV2Engine get debugV2Engine => _v2;

  // Palette-change caches for zero-alloc 120 Hz _paintV2().
  int _v2CachedBArgb = -1;
  bool _v2IsSaturatedRedB = false;
  // Render clock for pe_v2 (issue-130): the paint clock plus a slowly slewed
  // offset to the audio frame clock, so ring geometry is a pure function of
  // time and never a sum of per-frame deltas.
  double _v2ClockOffsetMs = 0.0;
  bool _v2ClockSeeded = false;

  /// Max correction of the render-clock offset per audio frame (ms).
  static const double _v2OffsetSlewMs = 2.0;

  /// Snap instead of slewing when the clocks disagree by more than this.
  static const double _v2OffsetSnapMs = 500.0;

  /// Restart the rings when the frame clock steps back by more than this.
  static const double _v2ResetBackMs = 2000.0;

  int _v2WallNowMs() => safetyClockMs?.call() ?? _paintClockMs;

  void _v2NoteFrameClock(int frameMs) {
    final target = frameMs - _v2WallNowMs().toDouble();
    if (!_v2ClockSeeded || (target - _v2ClockOffsetMs).abs() > _v2OffsetSnapMs) {
      // A big backwards jump of the frame clock (audio restart, clock step)
      // would freeze the monotonic ring clock for the jump length: start the
      // rings afresh. Smaller jumps (a processing stall) just snap.
      if (_v2ClockSeeded && target - _v2ClockOffsetMs < -_v2ResetBackMs) {
        _v2.resyncClock();
      }
      _v2ClockOffsetMs = target;
      _v2ClockSeeded = true;
      return;
    }
    _v2ClockOffsetMs +=
        (target - _v2ClockOffsetMs).clamp(-_v2OffsetSlewMs, _v2OffsetSlewMs);
  }
  Color _v2SafeB = const Color(0xFFFFFFFF);

  /// Telemetry (issue-118): the newest ring's lifetime (ms) and strength
  /// (0–1), read by the show log right after a `pu` event. 0 when none.
  int get lastRingLifeMs {
    if (_clean) return _cleanRings.isEmpty ? 0 : _cleanRings.last.lifeMs;
    if (_v2.enabled) {
      return _v2.rings.isEmpty ? 0 : _v2.rings.last.lifeMs.round();
    }
    return _waves.isEmpty ? 0 : _waves.last.lifetimeMs;
  }

  double get lastRingStrength {
    if (_clean) return _cleanRings.isEmpty ? 0 : 1.0;
    if (_v2.enabled) {
      // issue-130: rings are opaque; strength = birth width vs the widest.
      return _v2.rings.isEmpty
          ? 0
          : (_v2.rings.last.w0 / PulseV2Engine.maxWidth).clamp(0.0, 1.0);
    }
    return _waves.isEmpty ? 0 : _waves.last.strength;
  }

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final sharp = (cfg['pe_sharp'] as num?)?.toDouble();
    if (sharp != null) _sharp = sharp >= 0.5;
    final master = cfg['smc_enabled'];
    if (master is num && master.isFinite) _masterClock = master >= 0.5;
    final clean = cfg['pe_clean_rings'];
    if (clean is num && clean.isFinite) {
      final on = clean >= 0.5;
      if (on != _clean) {
        _cleanRings.clear();
        _cleanStride = 0;
        _cleanN = 0;
        _cleanBeatCount = 0;
      }
      _clean = on;
    }
    final crArea = cfg['pe_cr_area'];
    if (crArea is num && crArea.isFinite) {
      final on = crArea >= 0.5;
      if (on != _crArea) _cleanRings.clear();
      _crArea = on;
    }
    final crSmooth = cfg['pe_cr_smooth'];
    if (crSmooth is num && crSmooth.isFinite) {
      final on = crSmooth >= 0.5;
      if (on != _crSmooth) _cleanRings.clear();
      _crSmooth = on;
    }
    final dropGrid = cfg['fe_bc_drop_grid'];
    if (dropGrid is num && dropGrid.isFinite) _dropGrid = dropGrid >= 0.5;
    final crStride2 = cfg['pe_cr_stride_2'];
    if (crStride2 is num && crStride2.isFinite) {
      final on = crStride2 >= 0.5;
      if (on != _crStride2) {
        _cleanRings.clear();
        _cleanStride = 0;
        _cleanN = 0;
      }
      _crStride2 = on;
    }
    final crShare = cfg['pe_cr_b_share'];
    if (crShare is num && crShare.isFinite) {
      _crShare = crShare.toDouble().clamp(0.25, 0.50);
    }
    final peLock = (cfg['pe_stride_bar_lock'] as num?)?.toDouble();
    if (peLock != null && peLock.isFinite) {
      final on = peLock >= 0.5;
      if (on != _peStrideBarLock) {
        _peActiveStride = 0;
        _peCandStride = 0;
        _peCandSinceMs = -1;
      }
      _peStrideBarLock = on;
    }
    final peHold = (cfg['pe_stride_hold_ms'] as num?)?.toDouble();
    if (peHold != null && peHold.isFinite) {
      _peStrideHoldMs = peHold.round().clamp(0, 20000);
    }
    _plan.applyRemoteConfig(cfg);
    _v2.applyRemoteConfig(cfg);
    _centroidLerp = (cfg['pe_centroid_lerp']  as num?)?.toDouble() ?? _centroidLerp;
    _impactDecayK = (cfg['pe_impact_decay_k'] as num?)?.toDouble() ?? _impactDecayK;
    _speed        = (cfg['pe_speed']     as num?)?.toDouble() ?? _speed;
    _thickness    = (cfg['pe_thickness'] as num?)?.toDouble() ?? _thickness;
    final minHold = (cfg['pe_min_hold_ms'] as num?)?.toInt();
    if (minHold != null) _vsm.setMinHoldMs(minHold);
    final ambientMs = (cfg['pe_ambient_ring_ms'] as num?)?.toInt();
    if (ambientMs != null) {
      _ambientRingIntervalMs = ambientMs.clamp(4000, 6000);
    }
    _anticipator.applyRemoteConfig(cfg);
    safetySeam.applyRemoteConfig(cfg);
  }

  // issue-145: UnifiedMusicalState pulse beat counter for >168 BPM half-time.
  int _umsPulseBeatCount = 0;

  /// Consume a unified MS-07 [MusicalFrame]. Obeys adaptive silence and
  /// `NO PULSE` composure (dim ambient breathing ring every 4–6 s, zero
  /// vocal/noise spawns).
  void onMusicalFrame(MusicalFrame frame, VisualizerSettings settings) {
    final ums = frame.unifiedState;
    if (ums != null && !_clean && !_v2.enabled) {
      _centroid += (frame.spectralCentroid - _centroid) * _centroidLerp;
      _subBass += (frame.subBass - _subBass) * 0.10;
      final tBeatMs = (ums.beatPeriodSec * 1000.0).clamp(300.0, 1200.0);
      _lifetimeMs = (tBeatMs * 0.65 * 2.5).round().clamp(360, 2400);
      switch (ums.section) {
        case UnifiedSection.silence:
        case UnifiedSection.outro:
          return;
        case UnifiedSection.introCalm:
          final breathGap = (tBeatMs * 4.0).round().clamp(2500, 5000);
          if (_waves.isEmpty &&
              frame.nowMs - _lastAmbientRingMs >= breathGap &&
              _bookRing(frame.nowMs)) {
            _lastAmbientRingMs = frame.nowMs;
            _waves.add(_PulseWave(
                frame.nowMs, 0.28, 2400, 0.70, false, 0.30, 0.65, 1.8));
          }
          return;
        case UnifiedSection.preDropBreath:
          // Tighten/hold during pre-drop breath (no new expanding beats).
          return;
        case UnifiedSection.drop:
          if (ums.isDropEdge || frame.dropEdge) {
            _umsPulseBeatCount = 0;
            _spawnWave(frame.nowMs, 1.0,
                accent: true, force: true, beatStrength: 1.0, leadMs: frame.leadMs);
            return;
          }
          break;
        case UnifiedSection.buildup:
        case UnifiedSection.groove:
          break;
      }
      if (frame.beatEdge &&
          (ums.isRhythmic || ums.section == UnifiedSection.drop)) {
        _umsPulseBeatCount++;
        final stride = unifiedBeatStride(
          bpm: ums.bpm,
          preferStride2: _crStride2,
        );
        if (stride == 1 || _umsPulseBeatCount % stride == 0) {
          final isBuild = ums.section == UnifiedSection.buildup;
          _spawnWave(
            frame.nowMs,
            (0.45 + 0.55 * ums.energy).clamp(0.3, 1.0),
            accent: frame.downbeatEdge,
            beatStrength: isBuild ? (0.4 + 0.5 * ums.tension) : ums.energy,
            leadMs: frame.leadMs,
          );
        }
      }
      return;
    }
    if (_clean) {
      final before = _cleanRings.length;
      _cleanFrame(frame);
      if (_cleanRings.length > before ||
          _lastCleanRingMs < 0 ||
          frame.startHold ||
          frame.nowMs < _lastCleanRingMs) {
        _lastCleanRingMs = frame.nowMs;
      }
      return;
    }
    _centroid += (frame.spectralCentroid - _centroid) * _centroidLerp;
    _subBass += (frame.subBass - _subBass) * 0.10;

    if (_v2.enabled) {
      final bArgb = (settings.customColor2 ?? _lastColorB).toARGB32();
      if (bArgb != _v2CachedBArgb) {
        _v2IsSaturatedRedB = PulseV2Engine.isSaturatedRed(bArgb);
      }
      _v2NoteFrameClock(frame.nowMs);
      final emitted = _v2.onFrame(
        nowMs: frame.nowMs,
        isSilent: frame.isSilent,
        isConfidentPulse: frame.isConfidentPulse,
        bpmConfidence: frame.bpmConfidence,
        bpm: frame.bpm,
        beatEdge: frame.beatEdge,
        downbeatEdge: frame.downbeatEdge,
        dropEdge: frame.dropEdge,
        isAccentBeat: frame.isAccentBeat,
        isSecondaryAccent: frame.isSecondaryAccent,
        beatIdx: frame.beatIdx,
        beatPhase: frame.beatPhase,
        section: frame.section,
        energy: frame.energy,
        saturatedRedB: _v2IsSaturatedRedB,
        allowBeatIdxStep: frame.isHostBeat,
      );
      if (emitted) {
        BetaTelemetryService.onColorSwap();
        emitVisualEvent('pu', frame.leadMs);
      }
      return;
    }

    if (frame.isSilent) return;

    if (_sharp) {
      _sharpEnergy += (frame.energy - _sharpEnergy) * 0.15;
      _plan.observe(frame.nowMs, frame.energy);
      if (!frame.isConfidentPulse) {
        _sharpAmbient(frame.nowMs);
      } else if (frame.beatEdge || frame.dropEdge) {
        // frame.leadMs: the edge is already that early (ShowClock); the
        // conductor path never runs this effect's own BeatAnticipator.
        _sharpBeat(frame.nowMs,
            bpm: frame.bpm,
            downbeat: frame.downbeatEdge,
            drop: frame.dropEdge,
            section: frame.section,
            leadMs: frame.leadMs);
      }
      return;
    }

    if (!frame.isConfidentPulse) {
      if (frame.nowMs - _lastAmbientRingMs >= _ambientRingIntervalMs &&
          _waves.isEmpty &&
          _bookRing(frame.nowMs)) {
        _lastAmbientRingMs = frame.nowMs;
        _waves.add(
          _PulseWave(frame.nowMs, 0.28, 2400, 1.05, false, 0.25, 0.65, 1.8),
        );
      }
      return;
    }

    _updateWaveSizing(
      bpm: frame.bpm,
      bpmConfidence: 0.85,
      energyLevel: frame.energy,
      qualityLevel: settings.qualityLevel,
      buildup: false,
    );

    if (frame.dropEdge) {
      _spawnWave(frame.nowMs, 1.0,
          accent: true, force: true, boostFlash: false, leadMs: frame.leadMs);
      _triggerImpactFlash(1.0, frame.nowMs);
    }

    _vsm.updateBpmHold(frame.bpm, 0.85);
    final intensity = frame.energy.clamp(0.35, 1.0);
    if (frame.beatEdge && _vsm.trigger(intensity)) {
      _spawnWave(
        frame.nowMs,
        _vsm.intensity,
        accent: frame.downbeatEdge,
        beatStrength: intensity,
        leadMs: frame.leadMs,
      );
    }
  }

  /// `pe_clean_rings` (issue-134): spawn on the shared master beat only.
  void _cleanFrame(MusicalFrame frame) {
    final ums = frame.unifiedState;
    if (ums != null) {
      if (ums.section == UnifiedSection.silence ||
          ums.section == UnifiedSection.outro ||
          ums.section == UnifiedSection.introCalm ||
          ums.section == UnifiedSection.preDropBreath) {
        return;
      }
      final dropHit = ums.isDropEdge || frame.dropEdge;
      final beatHit = frame.beatEdge &&
          (ums.isRhythmic || ums.section == UnifiedSection.drop);
      if (!beatHit && !dropHit) return;
      final bpm = ums.bpm;
      if (!bpm.isFinite || bpm <= 0) return;
      _cleanStride = unifiedBeatStride(bpm: bpm, preferStride2: _crStride2);
      _cleanN = _crStride2 ? 2 : (bpm >= 100 ? 3 : 2);
      if (dropHit) {
        _cleanBeatCount = 0;
      } else {
        _cleanBeatCount++;
        if (_cleanStride == 2 && _cleanBeatCount % 2 != 0) return;
      }
      if (_cleanRings.length >= cleanMaxRings || !_bookRing(frame.nowMs)) {
        return;
      }
      final intervalMs = 60000.0 / bpm * _cleanStride;
      final travel = (_crArea && !_crSmooth) ? 1 + _crShare / _cleanN : 1.0;
      final lifeMs = (intervalMs * _cleanN * travel).round().clamp(600, 6000);
      _cleanCurrentLifeMs = (intervalMs * _cleanN).clamp(600.0, 6000.0);
      _cleanRings.add(_CleanRing(lifeMs, _cleanN));
      BetaTelemetryService.onColorSwap();
      emitVisualEvent('pu', frame.leadMs);
      return;
    }
    // issue-150: a ring starts on the first beat after a quiet part.
    if (frame.show?.hit ?? false) {
      final n = _cleanN == 0 ? 2 : _cleanN;
      final life = _cleanCurrentLifeMs.round();
      if (_cleanRings.length < cleanMaxRings &&
          _addCleanRing(life, n, frame.show, frame.nowMs)) {
        BetaTelemetryService.onColorSwap();
        emitVisualEvent('pu', frame.leadMs);
      }
      return;
    }
    final dropRing = _crStride2 && frame.dropEdge && !_dropGrid;
    // fe_start_calm_s: even rings until the tempo is sure.
    if (frame.startStep) {
      final n = _cleanN == 0 ? 2 : _cleanN;
      final life = 1000.0 * n;
      if (_cleanRings.length < cleanMaxRings &&
          _addCleanRing(life.round(), n, frame.show, frame.nowMs)) {
        _cleanCurrentLifeMs = life;
        BetaTelemetryService.onColorSwap();
        emitVisualEvent('pu', frame.leadMs);
      }
      return;
    }
    if (frame.startHold || frame.isSilent) return;
    if (!frame.clockBeat && !dropRing) {
      _cleanAmbient(frame);
      return;
    }
    final bpm = frame.bpm;
    if (!bpm.isFinite || bpm <= 0) return;
    if (_crStride2) {
      // Minimalist 2-beat cadence (same ~55-65/min feel as Basic/Flash, max 2
      // rings on screen at once) + guaranteed ring spawn on dropEdge.
      _cleanStride = 2;
      _cleanN = 2;
    } else {
      // Stride 1 / 2 around 145 BPM with ±5 hysteresis; n 2 / 3 around 100.
      if (_cleanStride == 0) {
        _cleanStride = bpm > 145 ? 2 : 1;
      } else if (_cleanStride == 1 && bpm > 150) {
        _cleanStride = 2;
      } else if (_cleanStride == 2 && bpm < 140) {
        _cleanStride = 1;
      }
      if (_cleanN == 0) {
        _cleanN = bpm >= 100 ? 3 : 2;
      } else if (_cleanN == 2 && bpm > 105) {
        _cleanN = 3;
      } else if (_cleanN == 3 && bpm < 95) {
        _cleanN = 2;
      }
    }
    final idx = frame.beatIdx >= 0 ? frame.beatIdx : _cleanBeatCount;
    if (frame.clockBeat) _cleanBeatCount++;
    if (frame.fastPace && bpm <= FastPace.maxBpm) _cleanStride = 1;
    // Comfort mode allows 2 a second: an even ring every second beat rather
    // than every third one missing.
    if (safetySeam.carefulMode && bpm > 115) _cleanStride = 2;
    if (_cleanStride == 2 && idx.isOdd && !dropRing) {
      return;
    }
    // Doubtful beat: every fourth, like every other effect.
    if ((frame.show?.slow ?? false) &&
        (idx % 4 != 0 || frame.nowMs - _lastCleanRingMs < frame.show!.slowGapMs)) {
      return;
    }
    if (_cleanRings.length >= cleanMaxRings) return;
    final intervalMs = 60000.0 / bpm * _cleanStride;
    // Area mode travels 1 + 2h in u at 1/n per interval: (1 + 2h) · n.
    final travel = (_crArea && !_crSmooth) ? 1 + _crShare / _cleanN : 1.0;
    final lifeMs = (intervalMs * _cleanN * travel).round().clamp(600, 6000);
    // The speed follows the tempo only when a ring is really added.
    final life = (intervalMs * _cleanN).clamp(600.0, 6000.0);
    if (!_addCleanRing(lifeMs, _cleanN, frame.show, frame.nowMs)) return;
    _cleanCurrentLifeMs = life;
    BetaTelemetryService.onColorSwap();
    emitVisualEvent('pu', frame.leadMs);
  }

  /// Sound but no beat (NO PULSE): one slow ring every
  /// [_ambientRingIntervalMs], as the other ring modes do. Without it Pulse
  /// stood still for 8.2 s while a song faded out (afea40ae, issue-175; dark,
  /// with `smc_enabled`).
  void _cleanAmbient(MusicalFrame frame) {
    if (!_masterClock ||
        (frame.show?.holds ?? false) ||
        (frame.show?.over ?? false) ||
        (frame.show?.locked ?? false) ||
        frame.nowMs - _lastCleanRingMs < _ambientRingIntervalMs ||
        _cleanRings.length >= cleanMaxRings) {
      return;
    }
    final n = _cleanN == 0 ? 2 : _cleanN;
    if (!_addCleanRing(_cleanCurrentLifeMs.round(), n, frame.show, frame.nowMs)) return;
    BetaTelemetryService.onColorSwap();
    emitVisualEvent('pu', frame.leadMs);
  }

  void _paintClean(Canvas c, Size s, Color a, Color b, double deltaTimeMs,
      int seamNowMs) {
    _bgPaint.color = safetySeam.admitScreenColor(a, seamNowMs);
    c.drawRect(Offset.zero & s, _bgPaint);

    // issue-145: WCAG opaque-ring safety check runs at SPAWN time (never every
    // 60 fps paint frame, which would blink out in-flight rings).
    final center = Offset(s.width * 0.5, s.height * 0.5);
    final exitR = sqrt(s.width * s.width + s.height * s.height) / 2.0;
    final stepMs = deltaTimeMs.clamp(0.0, 100.0);
    _ringPaint
      ..shader = null
      ..maskFilter = null
      ..color = b.withValues(alpha: 1.0);
    _cleanRings.removeWhere((ring) {
      ring.ageMs += stepMs;
      if (_crSmooth) {
        // Shared speed across all active rings: mathematically impossible for
        // a newer ring to overtake or overlap an older ring on tempo changes.
        ring.p += stepMs / _cleanCurrentLifeMs;
        if (ring.p >= 1.0) return true;
        final fullW = cleanRingWidth(exitR, ring.n) * ring.widthFrac / cleanWidthFrac;
        final r = ring.p * (exitR + fullW * 0.5);
        // Smooth width ramp from center, clamped <= 1.35 * r so inner radius
        // stays strictly > 0 (clean hollow ring from birth, never a solid dot
        // or popping bubble).
        final ramp = (ring.p / 0.10).clamp(0.0, 1.0);
        final strokeW = min(fullW * ramp, r * 1.35);
        if (r < 1.0 || strokeW < 0.5) return false;
        _ringPaint
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW;
        c.drawCircle(center, r, _ringPaint);
        return false;
      }
      final p = ring.ageMs / ring.lifeMs;
      if (p >= 1.0) return true;
      final (inner, outer) = _cleanRadii(ring, s, exitR);
      if (outer <= 0) return false;
      if (inner <= 0) {
        _ringPaint.style = PaintingStyle.fill;
        c.drawCircle(center, outer, _ringPaint);
      } else {
        _ringPaint
          ..style = PaintingStyle.stroke
          ..strokeWidth = outer - inner;
        c.drawCircle(center, (inner + outer) / 2, _ringPaint);
      }
      return false;
    });
    _ringPaint.style = PaintingStyle.fill;
  }

  /// Inner / outer radius (px) of [ring] now, on a screen of [s].
  (double, double) _cleanRadii(_CleanRing ring, Size s, double exitR) {
    final p = (ring.ageMs / ring.lifeMs).clamp(0.0, 1.0);
    if (!_crArea) {
      final w = cleanRingWidth(exitR, ring.n);
      final r = p * (exitR + w / 2);
      return (r - w / 2, r + w / 2);
    }
    final h = _crShare / (2 * ring.n);
    final c = -h + p * (1 + 2 * h);
    return (_crRadiusAt(s, c - h), _crRadiusAt(s, c + h));
  }

  /// Radius at which the screen area inside the circle is [u] of the
  /// screen (u <= 0 -> 0, u >= 1 -> past the corner). Table per size.
  double _crRadiusAt(Size s, double u) {
    if (u <= 0) return 0;
    final exitR = sqrt(s.width * s.width + s.height * s.height) / 2.0;
    if (u >= 1) return exitR * (1 + (u - 1));
    if (_crTableSize != s || _crTable.isEmpty) {
      _crTableSize = s;
      _crTable
        ..clear()
        ..addAll(_crBuildTable(s.width / 2, s.height / 2, 257));
    }
    final x = u * (_crTable.length - 1);
    final i = x.floor().clamp(0, _crTable.length - 2);
    final f = x - i;
    return _crTable[i] + (_crTable[i + 1] - _crTable[i]) * f;
  }

  static List<double> _crBuildTable(double a, double b, int len) {
    final exitR = sqrt(a * a + b * b);
    final out = <double>[];
    for (var i = 0; i < len; i++) {
      final u = i / (len - 1);
      var lo = 0.0, hi = exitR;
      for (var k = 0; k < 40; k++) {
        final mid = (lo + hi) / 2;
        if (rectDiscShare(a, b, mid) < u) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      out.add((lo + hi) / 2);
    }
    return out;
  }

  /// Share of the centred rectangle with half sides [a] x [b] that lies
  /// within radius [r] of its centre (exact, 0 … 1).
  static double rectDiscShare(double a, double b, double r) {
    if (r <= 0) return 0;
    if (a > b) {
      final t = a;
      a = b;
      b = t;
    }
    double f(double x) {
      final xx = min(x, r);
      return 0.5 * (xx * sqrt(max(0.0, r * r - xx * xx)) +
          r * r * asin((xx / r).clamp(-1.0, 1.0)));
    }

    double q;
    if (r <= b) {
      q = f(min(a, r));
    } else {
      final xb = sqrt(r * r - b * b);
      q = xb >= a ? a * b : b * xb + f(min(a, r)) - f(xb);
    }
    return (q / (a * b)).clamp(0.0, 1.0);
  }

  /// Share of a [s] screen in colour B right now (eval / tests): the rings
  /// never overlap, so it is the sum of their annuli inside the screen.
  double cleanBShare(Size s) {
    final exitR = sqrt(s.width * s.width + s.height * s.height) / 2.0;
    final a = s.width / 2, b = s.height / 2;
    var sum = 0.0;
    for (final ring in _cleanRings) {
      final (inner, outer) = _cleanRadii(ring, s, exitR);
      if (outer <= 0) continue;
      sum += rectDiscShare(a, b, outer) - rectDiscShare(a, b, max(0.0, inner));
    }
    return sum.clamp(0.0, 1.0);
  }

  /// No pulse: one slow, dim ring every [_ambientRingIntervalMs].
  void _sharpAmbient(int nowMs) {
    if (nowMs - _lastAmbientRingMs < _ambientRingIntervalMs ||
        _waves.isNotEmpty ||
        !_bookRing(nowMs)) {
      return;
    }
    _lastAmbientRingMs = nowMs;
    _waves.add(_PulseWave(nowMs, 0.45, 2400, 0.6, false, 0.2, 1.0, 2.0));
  }

  /// One beat (or drop) edge in sharp mode. Spawns a ring on the chosen beats.
  void _sharpBeat(int nowMs,
      {required double bpm,
      required bool downbeat,
      required bool drop,
      DynRate section = DynRate.normal,
      double leadMs = 0}) {
    if (adaptActive) {
      final plan = _plan.onBeat(nowMs,
          bpm: bpm, downbeat: downbeat, drop: drop, section: section);
      if (plan == null) return;
      // At the cap, evict the oldest ring only once it is mostly done — never
      // pop a ring mid-screen.
      if (_waves.length >= PulseRingPlanner.maxRings) {
        final o = _waves.first;
        if (!PulseRingPlanner.mayEvict(o.ageMs, o.lifetimeMs)) return;
      }
      if (!_bookRing(nowMs)) return;
      if (_waves.length >= PulseRingPlanner.maxRings) {
        while (_waves.length >= PulseRingPlanner.maxRings) {
          _waves.removeAt(0);
        }
      }
      _waves.add(_PulseWave(nowMs, plan.intensity, plan.lifeMs,
          plan.bandScale, plan.accent, _plan.energy, 1.0, plan.ease));
      BetaTelemetryService.onColorSwap();
      emitVisualEvent('pu', leadMs);
      return;
    }
    if (drop) _sharpDropLeft = 4;
    if (downbeat) {
      _sharpBeatInBar = 0;
    } else if (_sharpBeatInBar >= 0) {
      _sharpBeatInBar++;
    }
    final pos = _sharpBeatInBar >= 0 ? _sharpBeatInBar : _sharpBeatCount;
    _sharpBeatCount++;
    final inDrop = _sharpDropLeft > 0;
    if (inDrop) _sharpDropLeft--;
    final int stride;
    if (_peStrideBarLock) {
      if (_peActiveStride <= 0) {
        _peActiveStride = bpm > 140 ? 2 : 1;
        _peCandStride = _peActiveStride;
        _peCandSinceMs = nowMs;
      }
      final want = !bpm.isFinite || bpm <= 0
          ? _peActiveStride
          : (_peActiveStride == 1
              ? (bpm > 145.6 ? 2 : 1)
              : (bpm < 134.4 ? 1 : 2));
      if (want != _peCandStride) {
        _peCandStride = want;
        _peCandSinceMs = nowMs;
      }
      final heldEnough = _peCandSinceMs < 0 ||
          nowMs < _peCandSinceMs ||
          (nowMs - _peCandSinceMs >= _peStrideHoldMs);
      if (downbeat && _peCandStride != _peActiveStride && heldEnough) {
        _peActiveStride = _peCandStride;
      }
      stride = inDrop ? 1 : _peActiveStride;
    } else {
      stride = !inDrop && bpm > 140 ? 2 : 1;
    }
    if (pos % stride != 0) return;
    if (nowMs - _lastSharpSpawnMs < sharpMinSpawnGapMs) return;
    if (!_bookRing(nowMs)) return;
    _lastSharpSpawnMs = nowMs;
    final beatMs = bpm > 0 ? 60000 / bpm : 500.0;
    // <= 2 x the spawn floor, so a third ring never has to evict a live one.
    final lifeMs = (beatMs * stride).round().clamp(300, 2 * sharpMinSpawnGapMs);
    final accent = downbeat || inDrop;
    final strength = _sharpEnergy.clamp(0.0, 1.0);
    // Half-thickness in units of 1/8 of the short side: quiet music draws a
    // thinner ring, loud music a full quarter-screen band.
    final bandScale = (0.6 + 0.4 * strength) * (accent ? 1.3 : 1.0);
    while (_waves.length >= sharpMaxRings) {
      _waves.removeAt(0);
    }
    _waves.add(_PulseWave(
        nowMs, 1.0, lifeMs, bandScale, accent, strength, 1.0, 2.0));
    BetaTelemetryService.onColorSwap();
    emitVisualEvent('pu', leadMs);
  }

  void _updateWaveSizing({
    required double bpm,
    required double bpmConfidence,
    required double energyLevel,
    required int qualityLevel,
    required bool buildup,
  }) {
    if (bpm > 0 && bpmConfidence > 0.2) {
      final maxByQuality = qualityLevel == 0
          ? 2
          : qualityLevel == 1
          ? 3
          : 4;
      final energyRings = energyLevel >= 0.72
          ? 3
          : energyLevel >= 0.42
          ? 2
          : 1;
      _maxWaves = energyRings.clamp(1, maxByQuality);
      final beatMs = 60000 / bpm;
      final buildupBoost = buildup ? 1.18 : 1.0;
      final speedFactor = _speed * (0.85 + energyLevel * 0.30) * buildupBoost;
      _lifetimeMs =
          (beatMs * _maxWaves * 0.92 / speedFactor).round().clamp(360, 2400);
    }
  }

  void _triggerImpactFlash(double wantedFlash, int nowMs) {
    final clamped = wantedFlash.clamp(0.0, 1.0);
    final safeB = _lastColorB;
    final bloomPeak = _luminousShade(safeB, (clamped * 0.70).clamp(0.0, 0.90));
    if (safetySeam.admitOverlaySurge(
      baseColor: _lastColorA,
      peakColor: bloomPeak,
      coverageAlpha: (clamped * 0.95).clamp(0.0, 1.0),
      nowMs: _seamMs(nowMs),
    )) {
      _impactFlash = clamped;
    }
  }

  void _spawnWave(int nowMs, double intensity,
      {bool accent = false,
      bool force = false,
      double? beatStrength,
      bool boostFlash = true,
      double leadMs = 0}) {
    // Never cull a ring that is still travelling — that would make it vanish
    // mid-screen and look like a stutter. If we are already at the cap, just
    // skip this beat; the on-screen rings finish their journey naturally.
    // [force] (drop shockwave) may exceed the cap by one — the drop is the
    // musical climax and must never be visually skipped.
    if (!force && _waves.length >= _maxWaves) return;
    if (force && _waves.length > _maxWaves) return;
    if (!_bookRing(nowMs)) return;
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
    emitVisualEvent('pu', leadMs);
    // Center bloom only on strong hits and downbeats — a bloom on every soft
    // ripple doubled the visual events per beat and read as busy. Soft hits
    // get just their small ring; the bloom stays reserved for moments that
    // deserve emphasis.
    if (boostFlash) {
      if (accent) {
        _triggerImpactFlash(intensity * 1.25, nowMs);
      } else if (strength >= 0.55) {
        _triggerImpactFlash(strength, nowMs);
      }
    }
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (_v2.enabled) {
      final bArgb = (settings.customColor2 ?? _lastColorB).toARGB32();
      if (bArgb != _v2CachedBArgb) {
        _v2IsSaturatedRedB = PulseV2Engine.isSaturatedRed(bArgb);
      }
      final silent = a.raw.rms < 0.005;
      final locked = a.beatClockState != BeatConfidence.searching;
      final edge = !silent &&
          _anticipator.step(
            msToNextBeat: a.msToNextBeat,
            nowMs: nowMs.toDouble(),
            locked: locked,
            reactiveEdge: beatTrigger(a),
          );
      final confident = !silent && locked && a.bpmConfidence >= 0.30 && !a.isFallbackPulse;
      final downbeat = edge && a.isDownbeat && a.bpmConfidence >= 0.35;
      final hasAp = a.accentCycle > 0 && a.accentPhase >= 0;
      final isAccent = hasAp ? (edge && a.accentPhase == 0) : downbeat;
      final bpb = a.beatsPerBar > 0 ? a.beatsPerBar : 4;
      final isSecondary = hasAp
          ? (edge && a.accentCycle >= 4 && a.accentCycle.isEven && a.accentPhase == a.accentCycle ~/ 2)
          : (edge && !downbeat && bpb == 4 && a.beatInBar == 2);
      final beatIdx = a.barIndex >= 0 && a.beatInBar >= 0
          ? a.barIndex * bpb + a.beatInBar
          : -1;
      _v2NoteFrameClock(nowMs);
      final emitted = _v2.onFrame(
        nowMs: nowMs,
        isSilent: silent,
        isConfidentPulse: confident,
        bpmConfidence: a.bpmConfidence,
        bpm: a.bpm,
        beatEdge: edge,
        downbeatEdge: downbeat,
        dropEdge: !silent && a.isDropEdge,
        isAccentBeat: isAccent,
        isSecondaryAccent: isSecondary,
        beatIdx: beatIdx,
        beatPhase: a.beatPhase,
        section: DynRate.normal,
        energy: a.energyLevel,
        saturatedRedB: _v2IsSaturatedRedB,
      );
      if (emitted) {
        BetaTelemetryService.onColorSwap();
        emitVisualEvent(
          'pu',
          edge && _anticipator.lastFireAnticipated ? _anticipator.leadMs : 0,
        );
      }
      return;
    }

    if (a.raw.rms < 0.005) return;

    if (_sharp) {
      _sharpEnergy += (a.energyLevel - _sharpEnergy) * 0.15;
      _plan.observe(nowMs, a.energyLevel);
      final locked = a.beatClockState != BeatConfidence.searching;
      final edge = _anticipator.step(
        msToNextBeat: a.msToNextBeat,
        nowMs: nowMs.toDouble(),
        locked: locked,
        reactiveEdge: beatTrigger(a),
      );
      if (!locked || a.bpmConfidence < 0.28 || a.isFallbackPulse) {
        _sharpAmbient(nowMs);
      } else if (edge || a.isDropEdge) {
        _sharpBeat(nowMs,
            bpm: a.bpm,
            downbeat: a.isDownbeat && a.bpmConfidence >= 0.35,
            drop: a.isDropEdge,
            leadMs: edge && _anticipator.lastFireAnticipated
                ? _anticipator.leadMs
                : 0);
      }
      return;
    }

    // Smooth centroid — bass (low) = thick rings, treble (high) = thin rings
    _centroid += (a.spectralCentroid - _centroid) * _centroidLerp;

    // Smooth sub-bass — kick-heavy music fattens the rings further.
    if (a.raw.bands.isNotEmpty) {
      _subBass += (a.raw.bands[0] - _subBass) * 0.10;
    }

    // Ring count: section energy decides density (calm 1 → intense 3),
    // capped by device quality so weak devices never overdraw.
    // qualityLevel: 0=safe(max 2), 1=balanced(max 3), 2=high(max 4)
    _updateWaveSizing(
      bpm: a.bpm,
      bpmConfidence: a.bpmConfidence,
      energyLevel: a.energyLevel,
      qualityLevel: settings.qualityLevel,
      buildup: a.musicalSection == MusicalSection.buildup,
    );

    // Drop shockwave: the transition into a drop is the moment the crowd (and
    // the cameras) react to — fire one oversized, full-intensity accent ring
    // plus a maxed center bloom, bypassing the ring cap so it always shows.
    if (a.isDropEdge) {
      _spawnWave(nowMs, 1.0, accent: true, force: true, boostFlash: false);
      _triggerImpactFlash(1.0, nowMs);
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
          beatStrength: a.beatIntensity > 0 ? a.beatIntensity : null,
          leadMs: _anticipator.lastFireAnticipated ? _anticipator.leadMs : 0);
    }
  }

  /// Luminous shade of [color] for pulse highlights and rings.
  /// Locks hue and boosts value/saturation so highlights stay rich and punchy
  /// in the true palette color rather than washing out into white or pastel.
  static Color _luminousShade(Color color, double factor) {
    final hsv = HSVColor.fromColor(color);
    final clampedFactor = factor.clamp(0.0, 1.0);
    final newV = (hsv.value + (1.0 - hsv.value) * clampedFactor).clamp(0.0, 1.0);
    final newS = (hsv.saturation * (1.0 + clampedFactor * 0.15)).clamp(0.0, 1.0);
    return hsv.withValue(newV).withSaturation(newS).toColor();
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings, double deltaTimeMs) {
    _lastColorA = a;
    _lastColorB = b;
    final seamNowMs =
        safetyClockMs?.call() ?? (_paintClockMs += deltaTimeMs.round());
    if (_clean) {
      _paintClean(c, s, a, b, deltaTimeMs, seamNowMs);
      return;
    }
    if (_v2.enabled) {
      _paintV2(c, s, a, b, seamNowMs);
      return;
    }
    if (_sharp) {
      _paintSharp(c, s, a, b, deltaTimeMs, seamNowMs);
      return;
    }
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
    _vsm.advance(deltaTimeMs);
    _impactFlash *= _expDecay(_impactDecayK, dt);

    // Background — colour A, breathing with the sub-bass. The smoothed bass
    // level lifts the background luminance gently with the groove instead of sitting dead.
    // Lifts the true color without mixing with white so deep hues (e.g. blue) stay rich.
    final breathe = (_subBass * 0.08).clamp(0.0, 0.08);
    final wantedBg = breathe > 0.005 ? _luminousShade(a, breathe * 2.5) : a;
    _bgPaint.color = safetySeam.admitScreenColor(wantedBg, seamNowMs);
    c.drawRect(Offset.zero & s, _bgPaint);

    final center = Offset(s.width * 0.5, s.height * 0.5);

    // Base soft-band size in px; substantially widened so rings have real physical
    // presence and glowing body rather than looking like thin spray dots.
    final bandUnit = s.shortestSide * 0.11 * _thickness;

    final safeB = b;

    // Center bloom on beat — luminous radial glow radiating into the expanding ring.
    // Blooms in a radiant shade of [b] rather than washing out with white.
    if (_impactFlash > 0.01) {
      final fr = s.shortestSide * (0.08 + 0.14 * _impactFlash);
      final flashAlpha = (_impactFlash * 0.95).clamp(0.0, 1.0);
      final flashColor = _luminousShade(
        safeB,
        (_impactFlash * 0.70).clamp(0.0, 0.90),
      );
      _lastBloomColor = flashColor;
      _flashColors[0] = flashColor.withValues(alpha: flashAlpha);
      _flashColors[1] = safeB.withValues(alpha: 0.0);
      _flashPaint.shader = ui.Gradient.radial(center, fr, _flashColors);
      c.drawCircle(center, fr, _flashPaint);
    }

    // Full travel distance: just past the far corner. Each ring reaches its
    // own travelFrac share of this (weak ripple ~55% … strong wavefront 112%).
    final exitR = sqrt(s.width * s.width + s.height * s.height) / 2.0 * 1.12;
    final stepMs = deltaTimeMs.clamp(0.0, 100.0);

    _waves.removeWhere((wave) {
      wave.ageMs += stepMs;
      final ageMs = wave.ageMs;
      final progress = (ageMs / wave.lifetimeMs).clamp(0.0, 1.0);
      if (progress >= 1.0) return true;

      // Per-ring motion: strong hits expand at constant velocity straight past
      // the edge (never stall); weak hits decelerate (ease-out) and stop at
      // their shorter travelFrac — a ripple running out of energy.
      final eased = 1.0 - pow(1.0 - progress, wave.ease).toDouble();
      final r = exitR * (0.06 + eased * (wave.travelFrac - 0.06));

      // Time-based fade-in: full brightness within 60 ms of the beat.
      final fadeIn = (ageMs / 60.0).clamp(0.0, 1.0);
      final fadeW = 0.18 + (1.0 - wave.strength) * 0.22;
      final fadeOut = ((1.0 - progress) / fadeW).clamp(0.0, 1.0);
      // Brightness spans a legible hierarchy: soft ripple ~0.65, hard kick ~0.95, downbeat 1.0.
      final peakA = wave.accent ? 1.0 : (0.65 + wave.strength * 0.35);
      final alpha = (fadeIn * fadeOut * peakA).clamp(0.0, 1.0);
      if (alpha < 0.01) return false;

      // Band width grows as the wave expands.
      final half = (bandUnit * wave.bandScale * (0.85 + progress * 0.50))
          .clamp(bandUnit * 0.5, s.shortestSide * 0.32);
      final coreHalf = half * 0.38;

      // 5-stop luminous ring: feathered outer aura -> solid color shoulder ->
      // radiant highlighted peak core -> solid shoulder -> feathered inner aura.
      // Retains pure palette hue [b] across the entire wave: peak uses a luminous
      // saturated shade rather than white lerp, eliminating pale/washed-out rings.
      final outer = r + half;
      final innerStop = ((r - half) / outer).clamp(0.0, 1.0);
      final coreInnerStop = ((r - coreHalf) / outer).clamp(0.0, 1.0);
      final peakStop = (r / outer).clamp(0.0, 1.0);
      final coreOuterStop = ((r + coreHalf) / outer).clamp(0.0, 1.0);

      final tintFactor = wave.accent ? 0.85 : (0.35 + wave.strength * 0.45);
      final peakColor = _luminousShade(safeB, tintFactor);
      final shoulderAlpha = (alpha * 0.90).clamp(0.0, 1.0);

      _ringColors[0] = safeB.withValues(alpha: 0.0);
      _ringColors[1] = safeB.withValues(alpha: shoulderAlpha);
      _ringColors[2] = peakColor.withValues(alpha: alpha);
      _ringColors[3] = safeB.withValues(alpha: shoulderAlpha);
      _ringColors[4] = safeB.withValues(alpha: 0.0);

      _ringStops[0] = innerStop;
      _ringStops[1] = coreInnerStop;
      _ringStops[2] = peakStop;
      _ringStops[3] = coreOuterStop;
      _ringStops[4] = 1.0;

      _ringPaint
        ..style = PaintingStyle.fill
        ..maskFilter = null
        ..shader = ui.Gradient.radial(
          center,
          outer,
          _ringColors,
          _ringStops,
        );
      c.drawCircle(center, outer, _ringPaint);

      return false;
    });
  }

  /// Sharp mode: plain colour-A background, hard-edged colour-B rings, no
  /// gradients, no bloom. A ring grows from the centre past the screen edge,
  /// fast first and slower at the end (ease-out). While its inner edge is
  /// still at the centre it is drawn as a full disc, which is what floods the
  /// screen on the bar's first beat.
  void _paintSharp(Canvas c, Size s, Color a, Color b, double deltaTimeMs,
      int seamNowMs) {
    _bgPaint.color = safetySeam.admitScreenColor(a, seamNowMs);
    c.drawRect(Offset.zero & s, _bgPaint);

    final center = Offset(s.width * 0.5, s.height * 0.5);
    final exitR = sqrt(s.width * s.width + s.height * s.height) / 2.0;
    final unit = s.shortestSide * 0.125 * _thickness;
    final safeB = b;
    final stepMs = deltaTimeMs.clamp(0.0, 100.0);
    _ringPaint
      ..shader = null
      ..maskFilter = null;
    _waves.removeWhere((wave) {
      wave.ageMs += stepMs;
      final progress = (wave.ageMs / wave.lifetimeMs).clamp(0.0, 1.0);
      if (progress >= 1.0) return true;
      final half = unit * wave.bandScale;
      final eased = 1.0 - pow(1.0 - progress, wave.ease).toDouble();
      final r = eased * (exitR + half);
      _ringPaint.color =
          safeB.withValues(alpha: wave.intensity.clamp(0.0, 1.0));
      if (r - half <= 0) {
        _ringPaint.style = PaintingStyle.fill;
        c.drawCircle(center, r + half, _ringPaint);
      } else {
        _ringPaint
          ..style = PaintingStyle.stroke
          ..strokeWidth = half * 2;
        c.drawCircle(center, r, _ringPaint);
      }
      return false;
    });
    _ringPaint.style = PaintingStyle.fill;
  }

  /// Pulse v2 (issue-129, redesigned in issue-130, dark `pe_v2`): solid colour
  /// A background and opaque colour-B rings born from nothing in the centre,
  /// leaving past the corner. Geometry is read at the render clock (paint
  /// clock + slewed audio offset), so the same instant gives the same picture
  /// at any frame rate. Zero per-frame allocations.
  void _paintV2(
    Canvas c,
    Size s,
    Color a,
    Color b,
    int seamNowMs,
  ) {
    final bArgb = b.toARGB32();
    if (bArgb != _v2CachedBArgb) {
      _v2CachedBArgb = bArgb;
      _v2SafeB = b;
      _v2IsSaturatedRedB = PulseV2Engine.isSaturatedRed(bArgb);
    }

    _v2.setViewport(s.width, s.height);
    _v2.renderAt(seamNowMs + _v2ClockOffsetMs);

    _bgPaint.color = safetySeam.admitScreenColor(a, seamNowMs);
    c.drawRect(Offset.zero & s, _bgPaint);

    final center = Offset(s.width * 0.5, s.height * 0.5);
    final shortSide = s.shortestSide;
    final corner = _v2.cornerNorm;
    final now = _v2.renderNowMs;
    final rings = _v2.rings;
    _ringPaint
      ..shader = null
      ..maskFilter = null
      ..isAntiAlias = true
      ..color = _v2SafeB;
    for (var i = 0; i < rings.length; i++) {
      final ring = rings[i];
      if (!ring.onScreen(now, corner)) continue;
      final ro = ring.outerRadius(now, corner) * shortSide;
      if (ro < 0.5) continue;
      final w = ring.width(now) * shortSide;
      if (ro <= w) {
        // Still a filled disc growing from the centre.
        _ringPaint.style = PaintingStyle.fill;
        c.drawCircle(center, ro, _ringPaint);
      } else {
        _ringPaint
          ..style = PaintingStyle.stroke
          ..strokeWidth = w;
        c.drawCircle(center, ro - w * 0.5, _ringPaint);
      }
    }
    _ringPaint.style = PaintingStyle.fill;
  }

  @override
  void reset() {
    _cleanRings.clear();
    _cleanStride = 0;
    _cleanN = 0;
    _cleanBeatCount = 0;
    _lastCleanRingMs = -1;
    _v2.reset();
    _v2ClockSeeded = false;
    _v2ClockOffsetMs = 0.0;
    _sharpBeatInBar = -1;
    _sharpBeatCount = 0;
    _sharpDropLeft = 0;
    _peActiveStride = 0;
    _peCandStride = 0;
    _peCandSinceMs = -1;
    _lastSharpSpawnMs = -100000;
    _sharpEnergy = 0.5;
    _plan.reset();
    _waves.clear();
    _maxWaves = 3;
    _lifetimeMs = 800;
    _impactFlash = 0.0;
    _centroid = 0.5;
    _subBass = 0.0;
    _lastAmbientRingMs = -10000;
    _paintClockMs = 0;
    _vsm.reset();
    _anticipator.reset();
  }
}

// ──────────────────────────────────────────────────────────────
// FLOW ("tide") — slow colour tide for slow music. The whole screen
//        is ONE solid colour that flows A → B → A over ONE bar,
//        phase-locked to the analyzer's bar grid (beatInBar +
//        beatPhase). `barIndex` is deliberately NOT part of the
//        phase: it counts from the first beat after lock, so it is
//        a different number on every phone and a two-bar cycle
//        built on it put two phones hearing the same music in
//        opposite halves of the tide.
//        How well two phones agree therefore comes down to how well
//        their bar grids agree. `beatInBar` starts arbitrary too —
//        beat 0 is simply the first confirmed beat — and is only
//        relabelled onto the musical downbeat later, when
//        BeatClock's bass-accent anchor finds a stable winner
//        (_maybeAnchorDownbeat). Until both phones anchor, they are
//        within a bar of each other rather than exactly together;
//        one bar is the closest this can get without networking.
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
  double _cycleBeats = 4.0; // one bar, updated from the grid
  /// Previous [_cyclePhase], for the one-visual-event-per-cycle latch below.
  double _prevCyclePhase = 0.0;
  /// True once the phase has fallen back under 0.4, arming the next 0.5
  /// crossing. Hysteresis, so the grid pull nudging the phase back and forth
  /// across 0.5 cannot report the same arrival at colour B several times.
  bool _swapArmed = true;
  // ── Music dynamics ────────────────────────────────────────────
  double _energy = 0.0;      // slow-smoothed music level → base brightness
  double _fastEnergy = 0.0;  // dynamic audio-envelope tracker
  double _bass = 0.0;        // smoothed bass band for wave depth
  double _beatPulse = 0.0;   // transient luminous pop on beat onsets
  double _bpm = 0.0;         // free-run tide rate when grid is available
  double _dropPunch = 0.0;   // drop slam (brightness + white tint)
  // ── Tunable parameters (remote config) ─────────────────────────
  double _speed = 1.0;
  // issue-145: UnifiedMusicalState choreography multiplier & drop direction.
  double _umsSpeedMult = 1.0;
  double _umsFlowDir = 1.0;
  // ── User influence (small, additive) ──────────────────────────
  // Swing: -1 (left) … +1 (right) nudges the colour blend toward A/B.
  double _swing = 0.0;
  double _swingSmooth = 0.0;
  double _vigor = 0.0;       // overall motion vigor → brightness lift
  double _xBaseline = 0.0;   // gravity baselines (slow EMA)
  double _yBaseline = 0.0;

  StreamSubscription<AccelerometerEvent>? _accelSub;

  /// Position in the A→B→A cycle, 0..1 over one bar. Exposed so a test can
  /// compare two instances fed the same music — the crowd-sync claim is a
  /// statement about exactly this number.
  @visibleForTesting
  double get debugCyclePhase => _cyclePhase;

  /// Latest bar-grid target for [debugCyclePhase].
  @visibleForTesting
  double get debugTargetPhase => _targetPhase;

  /// Tempo the tide free-runs at; 0 means "no tempo", the 12 s fallback.
  @visibleForTesting
  double get debugBpm => _bpm;

  final _bgPaint   = Paint()..color = const Color(0xFF0E0D0C);
  final _fillPaint = Paint();
  final _bandPaint = Paint();
  Color _lastDeepBase = const Color(0xFF0E0D0C);

  // Reusable gradient lists to eliminate per-frame allocations.
  final List<Color> _bandColors = [
    const Color(0x00000000),
    const Color(0x00000000),
    const Color(0x00000000),
  ];
  final List<double> _bandStops = [0.0, 0.5, 1.0];

  BarsEffect({
    VisualSafetySeam? safetySeam,
    this.safetyClockMs,
  }) : safetySeam = safetySeam ?? VisualSafetySeam();

  final VisualSafetySeam safetySeam;
  int Function()? safetyClockMs;

  /// Time for the flash budget. Audio frames carry the wall clock, painting
  /// uses the session clock; with the master clock (`smc_enabled`) every kind
  /// of flash is booked on the painting clock, or the gap between them would
  /// mean nothing. Without it as before.
  int _seamMs(int nowMs) => safetySeam.limiter.strictGapMs > 0
      ? safetyClockMs?.call() ?? nowMs
      : nowMs;
  int _lastGlowMs = 0;
  int _paintClockMs = 0;
  Color _lastColorA = const Color(0xFF101014);
  Color? _lastBandHighlight;

  @visibleForTesting
  Color get debugAmbientColor => _fillPaint.color;

  @visibleForTesting
  double get debugDropPunch => _dropPunch;

  @visibleForTesting
  Color? get debugLastBandHighlight => _lastBandHighlight;

  @visibleForTesting
  double get debugSpeed => _speed;

  @visibleForTesting
  int get debugRibbonCount => 4;

  @visibleForTesting
  Color get debugBaseColor => _lastDeepBase;

  /// Palette-preserving luminous glow (zero washed-out white lerp).
  static Color _paletteGlow(Color color, double factor) {
    final hsv = HSVColor.fromColor(color);
    final t = factor.clamp(0.0, 1.0);
    final newV = (hsv.value + (1.0 - hsv.value) * t).clamp(0.0, 1.0);
    final newS = (hsv.saturation * (1.0 + t * 0.12)).clamp(0.0, 1.0);
    return hsv.withValue(newV).withSaturation(newS).toColor();
  }

  /// Consume a unified MS-07 [MusicalFrame] ("Ambient Tide").
  /// In silence or `NO PULSE`, glides softly on a 12 s tide with zero vocal
  /// spikes.
  void onMusicalFrame(MusicalFrame frame, VisualizerSettings settings) {
    final ums = frame.unifiedState;
    if (ums != null) {
      final buildDrive = max(ums.tension, ums.tensionMemory);
      _umsSpeedMult = switch (ums.section) {
        UnifiedSection.silence => 0.12,
        UnifiedSection.introCalm => 0.25,
        UnifiedSection.outro => 0.18,
        UnifiedSection.groove => 1.0,
        UnifiedSection.buildup => 1.0 + 1.15 * buildDrive,
        UnifiedSection.preDropBreath => 0.12,
        UnifiedSection.drop => 1.65,
      };
      if (ums.isDropEdge || frame.dropEdge) {
        _umsFlowDir = -_umsFlowDir;
        final safeBase = _lastColorA;
        if (safetySeam.admitOverlaySurge(
          baseColor: safeBase,
          peakColor: _paletteGlow(safeBase, 0.45),
          coverageAlpha: 0.55,
          nowMs: _seamMs(frame.nowMs),
        )) {
          _dropPunch = 1.0;
        }
      }
      if (ums.section == UnifiedSection.silence ||
          ums.section == UnifiedSection.outro ||
          ums.section == UnifiedSection.preDropBreath) {
        _energy += ((ums.section == UnifiedSection.outro ? ums.energy * 0.5 : 0.0) -
                _energy) *
            0.03;
        _fastEnergy += (0.0 - _fastEnergy) * 0.05;
        _bass += (0.0 - _bass) * 0.05;
        _gridLocked = false;
        _bpm = 0.0;
        return;
      }
      _energy += (ums.energy - _energy) * 0.025;
      _fastEnergy += (ums.energy - _fastEnergy) * 0.12;
      _bass += (ums.subBass - _bass) * 0.12;
      if (ums.section == UnifiedSection.introCalm || !ums.isRhythmic) {
        _gridLocked = false;
        _bpm = 0.0;
        return;
      }
      _bpm = ums.bpm > 0 ? ums.bpm : 0.0;
      if (_bpm > 0) {
        _cycleBeats = 4.0;
        _targetPhase = frame.barPhase;
        _gridLocked = true;
      } else {
        _gridLocked = false;
      }
      if (frame.beatEdge && safetySeam.admitBeatGlow(_seamMs(frame.nowMs))) {
        final intensity = (ums.energy * 0.85).clamp(0.25, 1.0);
        if (intensity > _beatPulse) _beatPulse = intensity;
      }
      return;
    } else {
      _umsSpeedMult = 1.0;
    }
    if (frame.isSilent) {
      _energy += (0.0 - _energy) * 0.02;
      _fastEnergy += (0.0 - _fastEnergy) * 0.04;
      _bass += (0.0 - _bass) * 0.04;
      _gridLocked = false;
      _bpm = 0.0;
      return;
    }

    _energy += (frame.energy - _energy) * 0.02;
    _fastEnergy += (frame.energy - _fastEnergy) * 0.14;
    _bass += (frame.subBass - _bass) * 0.12;

    if (!frame.isConfidentPulse) {
      _gridLocked = false;
      _bpm = 0.0;
      return;
    }

    _bpm = frame.bpm > 0 ? frame.bpm : 0.0;
    if (frame.bpm > 0) {
      _cycleBeats = 4.0;
      _targetPhase = frame.barPhase;
      _gridLocked = true;
    } else {
      _gridLocked = false;
    }

    // Doubtful or no beat: every fourth beat or none, like the other effects.
    final show = frame.show;
    final quietBeat = show != null &&
        show.noForced &&
        (!show.allowsChange(frame.nowMs, _lastGlowMs) ||
            (show.slow && frame.beatIdx % 4 != 0));
    if (frame.beatEdge &&
        !quietBeat &&
        safetySeam.admitBeatGlow(_seamMs(frame.nowMs))) {
      _lastGlowMs = frame.nowMs;
      final intensity = (frame.energy * 0.85).clamp(0.25, 1.0);
      if (intensity > _beatPulse) _beatPulse = intensity;
    }

    if (frame.dropEdge) {
      final safeBase = _lastColorA;
      if (safetySeam.admitOverlaySurge(
        baseColor: safeBase,
        peakColor: _paletteGlow(safeBase, 0.45),
        coverageAlpha: 0.55,
        nowMs: _seamMs(frame.nowMs),
      )) {
        _dropPunch = 1.0;
      }
    }
  }

  /// Apply tuned parameters from remote config.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _speed = (cfg['fe_speed'] as num?)?.toDouble() ?? _speed;
    safetySeam.applyRemoteConfig(cfg);
  }

  @override
  void onActivated() => _initSensor();

  @override
  void onDeactivated() {
    // The stream costs ~15 platform events a second and keeps the accelerometer
    // powered. The constructor used to start it and only dispose() stopped it,
    // so visiting Bars once left it running behind every other effect for the
    // rest of the session. Baselines re-converge in ~3 s on the next
    // activation, exactly as they do on the first one.
    _accelSub?.cancel();
    _accelSub = null;
  }

  void _initSensor() {
    if (_accelSub != null) return;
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
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    if (a.raw.rms < 0.005) {
      _energy += (0.0 - _energy) * 0.02; // fade to dim in silence
      _fastEnergy += (0.0 - _fastEnergy) * 0.04;
      _bass += (0.0 - _bass) * 0.04;
      _gridLocked = false;
      // Drop the tempo too. Keeping it meant the tide went on sweeping at the
      // BPM of whatever stopped playing, for as long as the room stayed quiet
      // — a confident-looking rate with nothing behind it. 0 falls back to the
      // 12 s free-run, which is what "no tempo" should look like.
      _bpm = 0.0;
      return;
    }
    // Base brightness follows the song's loudness arc.
    final level = a.normalizedEnv * 0.6 + a.normalizedRms * 0.4;
    _energy += (level - _energy) * 0.02;
    _fastEnergy += (level - _fastEnergy) * 0.14;

    if (a.raw.bands.isNotEmpty) {
      _bass += (a.raw.bands[0] - _bass) * 0.12;
    }

    if (a.isBeat && safetySeam.admitBeatGlow(_seamMs(nowMs))) {
      final intensity = a.beatIntensity > 0 ? a.beatIntensity : (a.normalizedOnset * 0.85);
      if (intensity > _beatPulse) {
        _beatPulse = intensity.clamp(0.0, 1.0);
      }
    }

    _bpm = a.bpmConfidence > 0.25 ? a.bpm : 0.0;

    // Bar-grid anchor: position inside the current bar.
    if (a.bpmConfidence >= 0.25 &&
        a.beatClockState != BeatConfidence.searching &&
        a.beatsPerBar > 0) {
      // ONE bar. Position inside the bar is the only part of the grid two
      // phones can agree on without networking.
      _cycleBeats = a.beatsPerBar.toDouble();
      _targetPhase = ((a.beatInBar + a.beatPhase) / _cycleBeats) % 1.0;
      _gridLocked = true;
    } else {
      _gridLocked = false;
    }

    if (a.isDropEdge) {
      if (safetySeam.admitOverlaySurge(
        baseColor: _lastColorA,
        peakColor: const Color(0xFFFFFFFF),
        coverageAlpha: 0.55,
        nowMs: _seamMs(nowMs),
      )) {
        _dropPunch = 1.0;
      }
    }
  }

  @override
  void paint(Canvas c, Size s, Color colorA, Color colorB,
      VisualizerSettings settings, double deltaTimeMs) {
    _lastColorA = colorA;
    final seamNowMs =
        safetyClockMs?.call() ?? (_paintClockMs += deltaTimeMs.round());
    final dt = (deltaTimeMs / 1000.0).clamp(0.0, 0.1);
    final safeA = colorA;
    final safeB = colorB;

    // Advance the colour tide. With the bar grid locked the phase free-runs
    // at the detected tempo and is gently pulled onto the shared grid target
    // (τ ≈ 0.3 s, shortest way around the circle) — smooth, never snaps.
    // Without a grid (breakdown / low confidence) it keeps flowing slowly
    // (one full A→B→A every ~12 s) so the screen is never frozen.
    final rate =
        _bpm > 0 ? (_bpm / 60.0) / _cycleBeats : 1.0 / 12.0;
    final effectiveSpeed = _speed * _umsSpeedMult * _umsFlowDir;
    _cyclePhase = (_cyclePhase + dt * rate * effectiveSpeed) % 1.0;
    if (_cyclePhase < 0.0) _cyclePhase += 1.0;
    if (_gridLocked) {
      var diff = _targetPhase - _cyclePhase;
      diff -= diff.roundToDouble(); // wrap to -0.5..0.5
      _cyclePhase = (_cyclePhase + diff * (1.0 - _expDecay(3.0, dt))) % 1.0;
    }

    // Flow's visual-delivery event: the moment the screen arrives at colour B,
    // once per bar.
    if (_swapArmed && _prevCyclePhase < 0.5 && _cyclePhase >= 0.5) {
      _swapArmed = false;
      BetaTelemetryService.onColorSwap();
    } else if (_cyclePhase < 0.4) {
      _swapArmed = true;
    }
    _prevCyclePhase = _cyclePhase;

    // Smoothed envelopes.
    _swingSmooth += (_swing - _swingSmooth) * (1.0 - _expDecay(8.0, dt));
    _dropPunch *= _expDecay(3.0, dt);
    _beatPulse *= _expDecay(6.5, dt);

    // Tinted deep c1/c2 base matching MS-05 previews (avoids pure black OLED void).
    final mid = Color.lerp(safeA, safeB, 0.5)!;
    final deepBase = Color.lerp(const Color(0xFF0E0D0C), mid, 0.28)!;
    _bgPaint.color = deepBase;
    _lastDeepBase = deepBase;

    // Base background tone — cosine blend A→B→A plus accelerometer nudge.
    final t = (0.5 - 0.5 * cos(2.0 * pi * _cyclePhase) +
            _swingSmooth * 0.18)
        .clamp(0.0, 1.0);
    var col = Color.lerp(safeA, safeB, t)!;
    if (_dropPunch > 0.01) {
      col = _paletteGlow(col, _dropPunch * 0.32);
    }

    // Ambient background wash composited against the tinted deep base and gated
    // through VisualSafetySeam so blocked transitions hold the last safe colour
    // instead of flashing to black.
    final ambientAlpha = (0.32 +
            _energy * 0.20 +
            _beatPulse * 0.12 +
            _vigor * 0.06 +
            _dropPunch * 0.22)
        .clamp(0.12, 0.85);
    final effectiveWash = Color.lerp(deepBase, col, ambientAlpha)!;
    _fillPaint.color = safetySeam.admitAmbientWash(effectiveWash, seamNowMs);
    c.drawRect(Offset.zero & s, _fillPaint);

    // Dynamic flowing wave bands: 4 balanced A/B/A/B ribbons glide seamlessly
    // in harmonic sync with the bar grid (1:1 palette fidelity, zero white washout).
    final bandSpan = s.height * (0.40 + _bass * 0.14);
    final totalTravel = s.height + bandSpan;
    final tiltX = _swingSmooth * s.width * 0.35;

    for (var i = 0; i < 4; i++) {
      final bandProgress = (_cyclePhase + i / 4.0) % 1.0;
      final centerY = bandProgress * totalTravel - (bandSpan * 0.5);
      final topY = centerY - bandSpan * 0.5;
      final bottomY = centerY + bandSpan * 0.5;

      // Skip band if completely out of bounds.
      if (bottomY <= 0 || topY >= s.height) continue;

      // 1:1 alternating ribbons (A, B, A, B) with gentle palette-hued swell.
      final isBandB = i.isOdd;
      final bandBaseColor = isBandB ? safeB : safeA;
      final swell = (_dropPunch * 0.65 + _beatPulse * 0.35).clamp(0.0, 1.0);
      final bandHighlight = swell > 0.01
          ? _paletteGlow(bandBaseColor, swell * 0.45)
          : bandBaseColor;
      _lastBandHighlight = bandHighlight;

      final bandAlpha = (0.28 +
              _fastEnergy * 0.28 +
              _beatPulse * 0.24 +
              _dropPunch * 0.35)
          .clamp(0.12, 0.92);

      _bandColors[0] = bandBaseColor.withValues(alpha: 0.0);
      _bandColors[1] = bandHighlight.withValues(alpha: bandAlpha);
      _bandColors[2] = bandBaseColor.withValues(alpha: 0.0);

      _bandPaint.shader = ui.Gradient.linear(
        Offset(s.width * 0.5 - tiltX, topY),
        Offset(s.width * 0.5 + tiltX, bottomY),
        _bandColors,
        _bandStops,
      );

      c.drawRect(
        Rect.fromLTRB(0, max(0.0, topY), s.width, min(s.height, bottomY)),
        _bandPaint,
      );
    }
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
    _cycleBeats  = 4.0;
    _prevCyclePhase = 0.0;
    _swapArmed   = true;
    _energy      = 0.0;
    _fastEnergy  = 0.0;
    _bass        = 0.0;
    _beatPulse   = 0.0;
    _bpm         = 0.0;
    _dropPunch   = 0.0;
    _lastGlowMs = 0;
    _paintClockMs = 0;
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
  FlashEffect(
      {VisualSafetySeam? safetySeam,
      ShowClock? basicClock,
      SectionLevel? basicSectionLevel})
      : safetySeam = safetySeam ?? VisualSafetySeam(),
        basic = SwapEffect(clock: basicClock, sectionLevel: basicSectionLevel);

  final VisualSafetySeam safetySeam;

  bool active = false;    // torch state (on/off) — mirrors _screenOn
  bool _screenOn = false; // screen state: instant attack, short afterglow decay
  // Own instance (see PulseEffectV2): shared timing logic, per-effect state.
  // Flash's trust gate, stride and toggle-gap below are untouched — this only
  // moves WHEN the edge arrives, not which edges Flash chooses to act on.
  final BeatAnticipator _anticipator = BeatAnticipator();
  double _energy = 0.0;   // smoothed section energy — drives flash brightness
  bool _togglePending = false; // stride hit blocked by the gap — fire on next beat
  int _beatCount = 0;
  int _lastToggleMs = 0;
  int _lastFrameMs = 0;
  int _silentMs = 0;

  // The screen is always pure black (owner, 2026-12-22): the torch is the only
  // light, and nothing on the panel may change while the show runs.
  static final _blackPaint = Paint()..color = const Color(0xFF000000);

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
  // beat-less passages (never-freeze).
  //
  // Default ON deliberately (settled 2026-09-21, replacing the original
  // "BEFORE STORE SHIP revert to false" note): a concert light that toggles on
  // room noise is the bug, not the arm, so the gate is the shipped behaviour.
  // fe_trust_gate = 0 restores the legacy stride pumping if it is ever needed.
  bool _trustGateEnabled = true;
  double _trustConfMin = 0.28;
  int _untrustedGapMs = 1500;
  // Dark launch `fe_no_pulse_off`: keep rear torch OFF cleanly on NO PULSE /
  // vocals / speech instead of blind 1500 ms keep-alive blinking.
  bool _noPulseOff = false;

  // Tempo-adaptive hold (issue-104, dark `fe_tempo_stride`): the state on
  // each beat follows the beat position, held 1, 2 or 4 beats by tempo.
  final FlashStride _stride = FlashStride();

  // Basic's cadence (issue-134, dark `fe_basic_cadence`). Field 165 (iPhone,
  // 22 100 Flash toggles): 85 % of gaps were 2 beats, 9.6 % 4, 2.8 % 3 —
  // Basic on the same clock: 96 / 1 / 2 %. Flash took the same ShowClock
  // beat but chose its own stride (1/2/4 at 75/150 BPM, no hysteresis; 53 %
  // of the windows sat within 12 BPM of a threshold), counted bars from a
  // guessed downbeat, and fell back to EffectBeatGrid when the clock let go.
  // On: the torch flips exactly on Basic's colour-swap edge (BarCadence
  // stride edge, ShowClock in scope or coasting) — same source, same stride,
  // pure ON/OFF. While the clock does not lead the state HOLDS (like Basic's
  // colour); only real silence turns it off. Takes precedence over punch,
  // fade, tempo stride and the no-pulse rules.
  bool _basicCadence = false;
  // Floor between two toggles in this mode (`fe_bc_min_gap_ms`, 334–1500):
  // 600 ms lets a 2-beat stride through up to 200 BPM, < 1.7 changes/s.
  int _bcMinGapMs = 600;
  static const int _bcSilenceOffMs = 1500;
  // issue-136 (dark). Field 166: Flash gaps of ONE beat appeared on the
  // sessions with the most tempo jumps (aeef3e58 s1 251/3093, c899492a
  // 200/8002), and an edge the floor or the seam blocks was dropped, which
  // leaves a 4-beat gap and flips ON/OFF against the bar.
  // `fe_bc_min_beats` (0 = off, else 1.0–4.0): the floor is also this many
  // beats at the frame's tempo. `fe_bc_defer` (>= 0.5): a blocked edge is
  // kept and fires on the next clock beat that passes the floor; the next
  // stride edge or silence drops it.
  double _bcMinBeats = 0;
  bool _bcDefer = false;
  bool _bcPending = false;
  // issue-143 (dark `fe_bc_drop_on`): guarantee the torch hits ON on a drop
  // (using the 334 ms WCAG floor instead of the 600 ms groove floor) and dip
  // dark during a pre-drop breath so drops always explode from dark -> ON.
  bool _bcDropOn = false;
  // issue-147 (dark `fe_bc_drop_grid`, with `fe_bc_drop_on`): a drop may only
  // turn the torch ON early; the stride pattern keeps its parity underneath,
  // so the steps after the drop stay on the grid. No pre-drop dip either.
  bool _bcDropGrid = false;
  bool _bcGridOn = false;
  int _bcDropHoldAt = -1;
  bool get basicCadenceDropOn => _bcDropOn;
  // issue-145: unified continuous torch level (0..1).
  double? unifiedTorchLevel;
  int _umsFlashBeatCounter = 0;
  bool _umsAwaitingFirstBeat = true;
  bool _umsPreferStride2 = false;
  // The last toggle was a kept edge fired late. The next stride edge then
  // comes a beat early relative to it; deferring that one too would keep
  // Flash a beat behind Basic for good, so it is dropped and the phase
  // re-locks on the edge after.
  bool _bcLastDeferred = false;
  @visibleForTesting
  bool get basicCadenceActive => _basicCadence;
  @visibleForTesting
  bool get basicCadencePending => _bcPending;

  // Beat flash + slow fade (issue-119, dark `fe_fade`): needs a dimmable
  // torch, which the screen reports through [setTorchDimmable]. Without one
  // the on/off behaviour above stays.
  final FlashFade _fade = FlashFade();
  // Concert blinder / punch envelope with precomputed step schedule
  // (issue-128, dark `fe_punch`): works on both dimmable and ON/OFF torches.
  final FlashPunch _punch = FlashPunch();
  bool _torchDimmable = false;
  int _torchSteps = 1;
  double _fadeLevel = 0;
  double? _pendingTorchLevel;
  bool _extTorchLast = false;

  /// Whole-bar group inversion (issue-128): when [groupHalfSplit] is true in
  /// punch mode, host/non-inverted fire on even bars and [groupHalfInverted]
  /// fires on odd bars so the crowd union never exceeds the single-device rate.
  bool groupHalfSplit = false;
  bool groupHalfInverted = false;
  int _punchBarIndex = 0;
  int _extPunchBeats = 0;
  int _extBeatPos = -1;
  // Peak-hold band accumulators between beat edges so an anticipated beat edge
  // (ShowClock leadMs) still captures the full kick/clap transient that lands
  // ~70 ms after the edge.
  int _pendingBandPos = -1;
  double _pendingLowPeak = 0.0;
  double _pendingHighPeak = 0.0;

  int _lastAttackMs = -1;

  /// 4-bit accent position mask to broadcast in `syncTick` byte 75 (issue-128).
  int get syncAccentMask => punchActive ? _punch.accentMask : 0;

  /// The torch bit a group host sends (issue-119 / issue-128).
  /// Punch mode: true for 340 ms after each attack (> 334 ms legacy safety
  /// floor, < 360 ms punch floor) so both punch and legacy clients see a clean
  /// rising and falling edge.
  bool get syncTorchBit {
    if (punchActive) {
      return _lastAttackMs >= 0 &&
          _lastFrameMs >= _lastAttackMs &&
          _lastFrameMs - _lastAttackMs < 340;
    }
    if (!fadeActive) return active;
    return _screenOn &&
        _lastAttackMs >= 0 &&
        _lastFrameMs >= _lastAttackMs &&
        _lastFrameMs - _lastAttackMs < 350;
  }

  /// True while the issue-128 punch mode drives the torch (dark `fe_punch`).
  bool get punchActive => _punch.enabled && !_basicCadence;

  /// True while the fade mode drives the torch (flag on AND dimmable torch).
  bool get fadeActive =>
      !_basicCadence && !punchActive && _fade.enabled && _torchDimmable;

  /// The screen reports whether the torch can be dimmed (issue-119).
  void setTorchDimmable(bool v) {
    _torchDimmable = v;
    _torchSteps = v ? 8 : 1;
  }

  /// The screen reports the exact hardware torch level steps (issue-128).
  void setTorchLevelSteps(int steps) {
    _torchSteps = steps < 1 ? 1 : steps;
    _torchDimmable = _torchSteps > 1;
  }

  /// Torch level 0–1 for this frame.
  double get torchLevel => punchActive
      ? _punch.currentLevel
      : (fadeActive ? _fadeLevel : (_screenOn ? 1.0 : 0.0));

  /// Take the latest scheduled torch level change (issue-128), or null when no
  /// native torch call is needed. Consumes the pending value.
  double? takePendingTorchLevel() {
    final l = _pendingTorchLevel;
    _pendingTorchLevel = null;
    return l;
  }

  /// Advance the precomputed punch step schedule from the render ticker
  /// (issue-128). Returns the new torch level ONLY when a step boundary was
  /// crossed; null otherwise (zero native calls between steps).
  double? tickPunchSchedule(int nowMs) {
    if (!punchActive) return null;
    final step = _punch.advance(nowMs);
    if (step != null) {
      _screenOn = step > 0;
      active = _screenOn;
      _pendingTorchLevel = step;
    }
    return takePendingTorchLevel();
  }

  void _tickPunch(int nowMs) {
    if (!punchActive) return;
    final step = _punch.advance(nowMs);
    if (step != null) {
      _screenOn = step > 0;
      _pendingTorchLevel = step;
    }
  }

  void _punchBeat(
    int nowMs, {
    required double bpm,
    required bool downbeat,
    required bool drop,
    double lowBand = 0.0,
    double highBand = 0.0,
    bool hasBandData = false,
    FlashSection section = FlashSection.normal,
    double leadMs = 0,
    int? externalAccentMask,
    int? beatIdx,
  }) {
    // When no shared conductor mask is supplied (legacy onAnalyzedAudio path),
    // commit the previous beat's locally accumulated transient peak.
    if (externalAccentMask == null && hasBandData && _pendingBandPos >= 0) {
      _punch.accent.onBeat(
        pos: _pendingBandPos,
        lowEnergy: _pendingLowPeak,
        highEnergy: _pendingHighPeak,
      );
    }

    if (beatIdx != null && beatIdx >= 0) {
      _punchBarIndex = beatIdx ~/ 4;
    } else if (downbeat && _lastAttackMs >= 0) {
      _punchBarIndex++;
    }
    final decision = _punch.evaluateBeat(
      bpm: bpm,
      downbeat: downbeat,
      section: drop ? FlashSection.drop : section,
      externalAccentMask: externalAccentMask,
      beatIdx: beatIdx,
    );

    // Start peak-holding this beat's slot for the coming beat window (legacy).
    if (externalAccentMask == null && hasBandData) {
      _pendingBandPos = downbeat
          ? 0
          : (_pendingBandPos >= 0 ? (_pendingBandPos + 1) % 4 : 0);
      _pendingLowPeak = lowBand;
      _pendingHighPeak = highBand;
    }

    if (!decision.hit && !drop) return;
    if (!_punch.gapOk(nowMs) ||
        !safetySeam.admitTorchToggle(nowMs, minGapMs: _punch.minGapMs)) {
      return;
    }
    _lastAttackMs = nowMs;
    _lastToggleMs = nowMs;
    _togglePending = false;
    final emitLocal = !groupHalfSplit ||
        (groupHalfInverted ? _punchBarIndex.isOdd : _punchBarIndex.isEven);
    if (emitLocal) {
      final lvl = _punch.attack(
        nowMs,
        deviceSteps: _torchSteps,
        bpm: bpm,
        beatsToNext: decision.beatsToNext,
        energy: _energy,
        downbeat: downbeat,
        drop: drop,
        isAccent: decision.isAccent,
      );
      _pendingTorchLevel = lvl;
      _screenOn = true;
    }
    BetaTelemetryService.onColorSwap();
    emitVisualEvent('fx', leadMs);
  }

  /// Fade mode, once per frame: the torch is "on" while the fade is above 0.
  void _tickFade(int nowMs) {
    if (!fadeActive) return;
    _fadeLevel = _fade.level(nowMs);
    _screenOn = _fadeLevel > 0;
  }

  /// Fade mode: a beat edge. Flashes on main beats, gap and seam permitting.
  void _fadeBeat(int nowMs,
      {required double bpm,
      required bool downbeat,
      required bool drop,
      double leadMs = 0}) {
    final main = _fade.isMainBeat(bpm: bpm, downbeat: downbeat);
    if (!main && !drop) return;
    if (!_fade.gapOk(nowMs) ||
        !safetySeam.admitTorchToggle(nowMs, minGapMs: _fade.minGapMs)) {
      return;
    }
    _fade.attack(nowMs,
        bpm: bpm, energy: _energy, downbeat: downbeat, drop: drop);
    _lastAttackMs = nowMs;
    _fadeLevel = _fade.level(nowMs);
    _screenOn = true;
    _lastToggleMs = nowMs;
    _togglePending = false;
    BetaTelemetryService.onColorSwap();
    emitVisualEvent('fx', leadMs);
  }

  bool get noPulseOff => _noPulseOff;

  // Grace for `fe_no_pulse_off` (issue-114, dark `fe_no_pulse_grace_ms`, 0 =
  // off). Field 2026-12-12, Flash session ed76d48e (36 min, loud music): 19
  // stretches of 6-22 s dark or still while the music played — the conductor
  // dropped CONFIDENT PULSE on brief tempo uncertainty and no-pulse-off turned
  // the torch off at once. Within the grace after the last trusted beat the
  // slow keep-alive runs instead; only a no-pulse that outlasts it goes dark.
  // Silence is not affected: it still turns the torch off.
  int _noPulseGraceMs = 0;
  int _lastConfidentMs = -1;

  /// A frame without a trusted pulse (not silence).
  void _onNoPulse(int nowMs) {
    if (punchActive) {
      // issue-128: 1–2 s grace without blind keep-alive toggling, then OFF.
      final inGrace = _punch.noPulseGraceMs > 0 &&
          _lastConfidentMs >= 0 &&
          nowMs >= _lastConfidentMs &&
          nowMs - _lastConfidentMs < _punch.noPulseGraceMs;
      if (!inGrace) {
        _forceOff(nowMs);
      } else {
        _togglePending = false;
        active = _screenOn;
      }
      return;
    }
    final inGrace = _noPulseGraceMs > 0 &&
        _lastConfidentMs >= 0 &&
        nowMs >= _lastConfidentMs &&
        nowMs - _lastConfidentMs < _noPulseGraceMs;
    if (_noPulseOff && !inGrace) {
      _forceOff(nowMs);
    } else {
      if (inGrace) {
        // No drop burst or pending stride hit may outlive the beat it was for.
        _togglePending = false;
      }
      _keepAliveToggle(nowMs);
      active = _screenOn;
    }
  }

  /// The torch state as decided this instant (telemetry, issue-118). Unlike
  /// [active] it is already updated when a visual event is emitted.
  bool get torchOn => _screenOn;

  /// issue-150: with the shared state on, Flash is Basic with a light. This is
  /// that Basic: it decides, and nothing of Flash's own cadence runs.
  final SwapEffect basic;

  // Since when the light is owed a change the torch gap still holds back.
  int _owedSinceMs = -1;

  /// How long the last change waited for the torch gap (show log).
  int lastToggleWaitMs = 0;

  /// A change that waited this long and was then no longer wanted (show log).
  void Function(int waitedMs)? onToggleLost;

  /// Runs Basic on [a] and puts the light on exactly while Basic shows the
  /// first colour. Only the torch safety gap can delay it.
  void followBasic(AnalyzedAudio a, int nowMs, VisualizerSettings settings,
      ShowState show) {
    basic.showState = show;
    basic._clock.forTorch = true;
    basic.onAnalyzedAudio(a, nowMs, settings);
    basic._clock.forTorch = false;
    // Without a beat the light rests off. Basic is not on screen here, so its
    // colour goes along and the next change on a beat is the light coming on.
    if (show.locked && basic._showingA) basic._showing = false;
    // Once the music is over the light ends off, whatever Basic shows.
    final want = basic.isShowingA && !show.over;
    if (_screenOn == want) {
      if (_owedSinceMs >= 0) onToggleLost?.call(nowMs - _owedSinceMs);
      _owedSinceMs = -1;
    } else if (_owedSinceMs < 0) {
      _owedSinceMs = nowMs;
    }
    if (_screenOn != want &&
        safetySeam.admitTorchToggle(nowMs,
            minGapMs: VisualSafetySeam.hardMinTorchGapMs)) {
      lastToggleWaitMs = nowMs - _owedSinceMs;
      _owedSinceMs = -1;
      _screenOn = want;
      _lastToggleMs = nowMs;
      _togglePending = false;
      BetaTelemetryService.onColorSwap();
      // Basic's colour flips `lead` before its beat, so the light does too:
      // the telemetry has to plan the beat the same way (issue-169).
      emitVisualEvent('fx', basic._appliedFireLeadMs);
    }
    active = _screenOn;
  }

  /// True while the tempo-adaptive hold (`fe_tempo_stride`) is on.
  bool get tempoStrideEnabled => _stride.enabled;

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    basic.applyRemoteConfig(cfg);
    final everyN = (cfg['fe_flash_every_n'] as num?)?.toInt();
    if (everyN != null) _toggleEveryNBeats = everyN.clamp(1, 8);
    final gapMs = (cfg['fe_min_toggle_gap_ms'] as num?)?.toInt();
    if (gapMs != null) {
      _minToggleGapMs =
          gapMs.clamp(VisualSafetySeam.hardMinTorchGapMs, 5000);
    }
    // Trusted-beat gate 2026-07-18. Kill: fe_trust_gate=0.0.
    final trustGate = (cfg['fe_trust_gate'] as num?)?.toDouble();
    if (trustGate != null) _trustGateEnabled = trustGate >= 0.5;
    final noPulseOff = (cfg['fe_no_pulse_off'] as num?)?.toDouble();
    if (noPulseOff != null) _noPulseOff = noPulseOff >= 0.5;
    final grace = (cfg['fe_no_pulse_grace_ms'] as num?)?.toDouble();
    if (grace != null && grace.isFinite) {
      _noPulseGraceMs = grace.round().clamp(0, 20000);
    }
    final bc = cfg['fe_basic_cadence'];
    if (bc is num && bc.isFinite) {
      final was = _basicCadence;
      _basicCadence = bc >= 0.5;
      if (was != _basicCadence) {
        _bcPending = false;
        _bcLastDeferred = false;
      }
    }
    final bcGap = cfg['fe_bc_min_gap_ms'];
    if (bcGap is num && bcGap.isFinite) {
      _bcMinGapMs =
          bcGap.round().clamp(VisualSafetySeam.hardMinTorchGapMs, 1500);
    }
    final bcBeats = cfg['fe_bc_min_beats'];
    if (bcBeats is num && bcBeats.isFinite) {
      _bcMinBeats = bcBeats <= 0 ? 0 : bcBeats.toDouble().clamp(1.0, 4.0);
    }
    final bcDefer = cfg['fe_bc_defer'];
    if (bcDefer is num && bcDefer.isFinite) {
      _bcDefer = bcDefer >= 0.5;
      if (!_bcDefer) _bcPending = false;
    }
    final bcDropGrid = cfg['fe_bc_drop_grid'];
    if (bcDropGrid is num && bcDropGrid.isFinite) {
      _bcDropGrid = bcDropGrid >= 0.5;
      _bcDropHoldAt = -1;
    }
    final bcDropOn = cfg['fe_bc_drop_on'];
    if (bcDropOn is num && bcDropOn.isFinite) {
      _bcDropOn = bcDropOn >= 0.5;
    }
    final preferS2 = cfg['bl_prefer_stride_2'];
    if (preferS2 is num && preferS2.isFinite) {
      _umsPreferStride2 = preferS2 >= 0.5;
    }
    _anticipator.applyRemoteConfig(cfg);
    _stride.applyRemoteConfig(cfg);
    _fade.applyRemoteConfig(cfg);
    _punch.applyRemoteConfig(cfg);
    _trustConfMin =
        ((cfg['fe_trust_conf_min'] as num?)?.toDouble() ?? _trustConfMin)
            .clamp(0.0, 0.9);
    final untrustedGap = (cfg['fe_untrusted_gap_ms'] as num?)?.toInt();
    if (untrustedGap != null) _untrustedGapMs = untrustedGap.clamp(700, 10000);
    safetySeam.applyRemoteConfig(cfg);
  }

  void _forceOff(int nowMs) {
    _fade.off();
    _fadeLevel = 0;
    if (_punch.off()) {
      _pendingTorchLevel = 0.0;
    }
    if (_screenOn) {
      _screenOn = false;
      _lastToggleMs = nowMs;
      safetySeam.recordTorchToggle(nowMs);
    }
    _togglePending = false;
    active = false;
  }

  /// Consume a unified MS-07 [MusicalFrame]. When [noPulseOff] (`fe_no_pulse_off`)
  /// is enabled, silence and `NO PULSE` keep the hardware torch cleanly OFF
  /// instead of blind keep-alive strobing.
  void onMusicalFrame(MusicalFrame frame, VisualizerSettings settings) {
    final nowMs = frame.nowMs;
    final dt = _lastFrameMs == 0 ? 0 : (nowMs - _lastFrameMs).clamp(0, 250);
    _lastFrameMs = nowMs;

    // ── issue-145: UnifiedMusicalState + SingleMasterClock torch path ─────
    // Pure main-beat ON/OFF toggle on the exact same rhythmic step as Basic:
    // - Always starts OFF and waits for the first confirmed main beat to turn ON.
    // - Toggles ON -> OFF -> ON on every stride-th main beat (zero mid-beat or
    //   off-beat triggers).
    // - Silence / IntroCalm / Outro / PreDropBreath: cleanly OFF.
    // - Drop: guaranteed ON on the drop hit.
    final ums = frame.unifiedState;
    if (ums != null && !frame.isHostBeat) {
      _silentMs = 0;
      final minGap = VisualSafetySeam.strictOppositeCycleGapMs; // 360 ms (<=2.8 Hz)
      switch (ums.section) {
        case UnifiedSection.silence:
        case UnifiedSection.outro:
        case UnifiedSection.introCalm:
        case UnifiedSection.preDropBreath:
          unifiedTorchLevel = 0.0;
          _screenOn = false;
          _umsFlashBeatCounter = 0;
          _umsAwaitingFirstBeat = true;
          active = false;
          return;
        case UnifiedSection.drop:
          if (ums.isDropEdge || frame.dropEdge) {
            unifiedTorchLevel = 1.0;
            _screenOn = true;
            _lastToggleMs = nowMs;
            _umsFlashBeatCounter = 0;
            _umsAwaitingFirstBeat = false;
            safetySeam.recordTorchToggle(nowMs);
            BetaTelemetryService.onColorSwap();
            emitVisualEvent('fx', frame.leadMs);
            active = true;
            return;
          }
          break;
        case UnifiedSection.groove:
        case UnifiedSection.buildup:
          break;
      }
      // Strict main-beat ON/OFF toggle on the exact same stride as Basic.
      if (frame.torchBeatEdge &&
          (ums.isRhythmic || ums.section == UnifiedSection.drop)) {
        final stride = unifiedBeatStride(
          bpm: ums.bpm,
          preferStride2: _umsPreferStride2,
        );
        final bool shouldToggle;
        if (_umsAwaitingFirstBeat) {
          shouldToggle = true;
        } else {
          _umsFlashBeatCounter++;
          shouldToggle = stride == 1 || _umsFlashBeatCounter % stride == 0;
        }
        if (shouldToggle &&
            (_lastToggleMs == 0 || nowMs - _lastToggleMs >= minGap) &&
            safetySeam.admitTorchToggle(nowMs, minGapMs: minGap)) {
          final nextOn = _umsAwaitingFirstBeat ? true : !_screenOn;
          _umsAwaitingFirstBeat = false;
          _umsFlashBeatCounter = 0;
          _screenOn = nextOn;
          unifiedTorchLevel = nextOn ? 1.0 : 0.0;
          _lastToggleMs = nowMs;
          BetaTelemetryService.onColorSwap();
          emitVisualEvent('fx', frame.leadMs);
        }
      }
      active = _screenOn;
      return;
    }
    unifiedTorchLevel = null;

    // A group client follows the host's torch (applyExternalTorchState); the
    // host-driven frame carries no stride edge, so it keeps the legacy path.
    if (_basicCadence && !frame.isHostBeat) {
      _basicCadenceFrame(frame, dt.toInt());
      return;
    }
    _tickPunch(nowMs);
    _tickFade(nowMs);

    if (frame.isSilent) {
      _energy += (0.0 - _energy) * 0.06;
      _silentMs += dt;
      // A real silence ends the no-pulse grace (issue-116): speech or applause
      // after a short pause must not get the keep-alive meant for a song.
      if (_silentMs > 1500) _lastConfidentMs = -1;
      if (_noPulseOff || (_silentMs > 1500 && _screenOn)) {
        _forceOff(nowMs);
      } else {
        active = _screenOn;
      }
      return;
    }
    _silentMs = 0;
    _energy += (frame.energy - _energy) * 0.15;

    if (!frame.isConfidentPulse) {
      _onNoPulse(nowMs);
      return;
    }
    _lastConfidentMs = nowMs;

    if (punchActive) {
      final hasBands = frame.lowBand > 0.0 || frame.highBand > 0.0;
      if (frame.beatEdge || frame.dropEdge) {
        final flashSection = switch (frame.section) {
          DynRate.quiet => FlashSection.quiet,
          DynRate.normal => FlashSection.normal,
          DynRate.drop => FlashSection.drop,
        };
        _punchBeat(
          nowMs,
          bpm: frame.bpm,
          downbeat: frame.downbeatEdge,
          drop: frame.dropEdge,
          lowBand: frame.lowBand,
          highBand: frame.highBand,
          hasBandData: hasBands,
          section: flashSection,
          leadMs: frame.leadMs,
          externalAccentMask: frame.hasSharedAccent ? frame.accentMask : null,
          beatIdx: frame.beatIdx >= 0 ? frame.beatIdx : null,
        );
      } else if (!frame.hasSharedAccent && hasBands && _pendingBandPos >= 0) {
        if (frame.lowBand > _pendingLowPeak) _pendingLowPeak = frame.lowBand;
        if (frame.highBand > _pendingHighPeak) _pendingHighPeak = frame.highBand;
      }
      active = _screenOn;
      return;
    }
    if (fadeActive) {
      if (frame.beatEdge || frame.dropEdge) {
        _fadeBeat(nowMs,
            bpm: frame.bpm,
            downbeat: frame.downbeatEdge,
            drop: frame.dropEdge,
            leadMs: frame.leadMs);
      }
      active = _screenOn;
      return;
    }
    if (_stride.enabled) {
      if (frame.beatEdge || frame.dropEdge) {
        _strideBeat(nowMs,
            bpm: frame.bpm,
            downbeat: frame.downbeatEdge,
            drop: frame.dropEdge,
            leadMs: frame.leadMs,
            beatIdx: frame.beatIdx,
            kickParity: frame.kickParity,
            kickPos: frame.kickPos);
      }
      active = _screenOn;
      return;
    }

    if (frame.beatEdge || frame.dropEdge) {
      _beatCount++;
      final downbeatAnchor = frame.downbeatEdge && !_screenOn;
      final strideHit = _beatCount % _toggleEveryNBeats == 0 ||
          frame.dropEdge ||
          downbeatAnchor;
      if (strideHit) _togglePending = true;
      if (_togglePending &&
          nowMs - _lastToggleMs >= _minToggleGapMs &&
          safetySeam.admitTorchToggle(nowMs, minGapMs: _minToggleGapMs)) {
        // issue-145 CRITICAL drop polarity fix: NEVER turn torch OFF on a drop!
        _screenOn = frame.dropEdge ? true : !_screenOn;
        _lastToggleMs = nowMs;
        _togglePending = false;
        BetaTelemetryService.onColorSwap();
        emitVisualEvent('fx', frame.leadMs);
      }
    }

    active = _screenOn;
  }

  /// `fe_basic_cadence` (issue-134): one frame of Basic's cadence on the
  /// torch. Toggle on Basic's swap edge; hold through uncertainty; off only
  /// after [_bcSilenceOffMs] of real silence.
  void _basicCadenceFrame(MusicalFrame frame, int dt) {
    final nowMs = frame.nowMs;
    if (frame.isSilent) {
      _silentMs += dt;
      _bcPending = false;
      _bcLastDeferred = false;
      _bcDropHoldAt = -1;
      if (_silentMs > _bcSilenceOffMs && _screenOn) _forceOff(nowMs);
      active = _screenOn;
      return;
    }
    _silentMs = 0;
    _togglePending = false;
    if (_bcDropOn && _bcDropGrid) {
      if (frame.dropEdge && !frame.clockStrideEdge) {
        if (!_screenOn &&
            nowMs - _lastToggleMs >= VisualSafetySeam.hardMinTorchGapMs &&
            safetySeam.admitTorchToggle(
              nowMs,
              minGapMs: VisualSafetySeam.hardMinTorchGapMs,
            )) {
          _screenOn = true;
          _lastToggleMs = nowMs;
          _bcDropHoldAt = nowMs;
          _bcGridOn = false;
          _bcPending = false;
          _bcLastDeferred = false;
          BetaTelemetryService.onColorSwap();
          emitVisualEvent('fx', frame.leadMs);
        }
        active = _screenOn;
        return;
      }
      if (_bcDropHoldAt >= 0 && frame.clockStrideEdge) {
        // The grid moves on underneath the held-ON torch.
        _bcGridOn = !_bcGridOn;
        if (_bcGridOn) {
          _bcDropHoldAt = -1; // pattern and torch agree again
        } else if (nowMs - _bcDropHoldAt >=
                bcFloorMs(_bcMinGapMs, _bcMinBeats, frame.bpm) &&
            safetySeam.admitTorchToggle(
              nowMs,
              minGapMs: bcFloorMs(_bcMinGapMs, _bcMinBeats, frame.bpm),
            )) {
          _screenOn = false;
          _lastToggleMs = nowMs;
          _bcDropHoldAt = -1;
          BetaTelemetryService.onColorSwap();
          emitVisualEvent('fx', frame.leadMs);
        }
        active = _screenOn;
        return;
      }
    } else if (_bcDropOn) {
      // Pre-drop breath: dip dark (respecting WCAG 334 ms floor) and HOLD dark
      // for the entire breath so coasting stride edges cannot flip the torch
      // back ON before the drop explodes from dark -> full torch ON.
      if (frame.isPreDropBreath && !frame.dropEdge) {
        if (_screenOn &&
            nowMs - _lastToggleMs >= VisualSafetySeam.hardMinTorchGapMs &&
            safetySeam.admitTorchToggle(
              nowMs,
              minGapMs: VisualSafetySeam.hardMinTorchGapMs,
            )) {
          _screenOn = false;
          _lastToggleMs = nowMs;
          _bcPending = false;
          _bcLastDeferred = false;
          BetaTelemetryService.onColorSwap();
          emitVisualEvent('fx', frame.leadMs);
        }
        active = _screenOn;
        return;
      }
      // Drop impact: guarantee torch lands ON (never turns OFF on a drop!).
      if (frame.dropEdge) {
        if (!_screenOn &&
            nowMs - _lastToggleMs >= VisualSafetySeam.hardMinTorchGapMs &&
            safetySeam.admitTorchToggle(
              nowMs,
              minGapMs: VisualSafetySeam.hardMinTorchGapMs,
            )) {
          _screenOn = true;
          _lastToggleMs = nowMs;
          _bcPending = false;
          _bcLastDeferred = false;
          BetaTelemetryService.onColorSwap();
          emitVisualEvent('fx', frame.leadMs);
        } else if (_screenOn) {
          // Already ON: hold ON through the drop impact instead of flipping OFF.
          _lastToggleMs = nowMs;
          _bcPending = false;
          _bcLastDeferred = false;
        }
        active = _screenOn;
        return;
      }
    }
    final floorMs = frame.fastPace
        ? VisualSafetySeam.hardMinTorchGapMs
        : bcFloorMs(_bcMinGapMs, _bcMinBeats, frame.bpm);
    if (frame.clockStrideEdge || (_bcPending && frame.clockBeat)) {
      final deferredFire = !frame.clockStrideEdge;
      // A fresh stride edge supersedes a kept one.
      if (frame.clockStrideEdge) _bcPending = false;
      // Time went backwards (clock switch): restart the floor from now.
      if (nowMs < _lastToggleMs) {
        _lastToggleMs = nowMs - floorMs;
        safetySeam.recordTorchToggle(nowMs - floorMs);
      }
      if (nowMs - _lastToggleMs >= floorMs &&
          safetySeam.admitTorchToggle(nowMs, minGapMs: floorMs)) {
        _screenOn = !_screenOn;
        _lastToggleMs = nowMs;
        _bcPending = false;
        _bcLastDeferred = deferredFire;
        BetaTelemetryService.onColorSwap();
        emitVisualEvent('fx', frame.leadMs);
      } else if (frame.clockStrideEdge && _bcDefer && !_bcLastDeferred) {
        _bcPending = true;
      } else if (frame.clockStrideEdge) {
        // Dropped after a late fire: the next edge is back on phase.
        _bcLastDeferred = false;
      }
    }
    active = _screenOn;
  }

  /// Floor between two toggles in basic-cadence mode: [gapMs], and with
  /// [minBeats] > 0 also that many beats at [bpm] (tempo clamped 40–240 so a
  /// bad reading cannot stretch it past 6 s or shrink it below the gap).
  @visibleForTesting
  static int bcFloorMs(int gapMs, double minBeats, double bpm) {
    if (minBeats <= 0 || !bpm.isFinite || bpm <= 0) return gapMs;
    final beatsMs = (minBeats * 60000 / bpm.clamp(40.0, 240.0)).round();
    return beatsMs > gapMs ? beatsMs : gapMs;
  }

  /// Tempo-adaptive hold: move to the state [FlashStride] picks for this
  /// beat. Holds are >= 700 ms by the stride rule; the seam still checks the
  /// configured floor, and a blocked change waits for the next beat.
  void _strideBeat(int nowMs,
      {required double bpm,
      required bool downbeat,
      required bool drop,
      double leadMs = 0,
      int beatIdx = -1,
      int kickParity = -1,
      int kickPos = -1}) {
    final want = _stride.onBeat(
      bpm: bpm,
      downbeat: downbeat,
      drop: drop,
      nowMs: nowMs,
      beatIdx: beatIdx,
      kickParity: kickParity,
      kickPos: kickPos,
    );
    if (want == _screenOn) return;
    // Slack for beat jitter (a hold may land a little under its nominal
    // 800 ms), but never under 700 ms.
    final gap = max(700, _minToggleGapMs - 100);
    // Time went backwards (clock switch): restart the floor from now instead
    // of freezing until time catches up.
    if (nowMs < _lastToggleMs) {
      _lastToggleMs = nowMs - gap;
      safetySeam.recordTorchToggle(nowMs - gap);
    }
    if (nowMs - _lastToggleMs < gap ||
        !safetySeam.admitTorchToggle(nowMs, minGapMs: gap)) {
      return;
    }
    _screenOn = want;
    _lastToggleMs = nowMs;
    _togglePending = false;
    BetaTelemetryService.onColorSwap();
    emitVisualEvent('fx', leadMs);
  }

  /// Apply an external host torch state (e.g. from group `syncTick`) through
  /// the local un-bypassable toggle floor (`>= 334 ms` / `<= 3 Hz`).
  /// Returns true only when the torch state actually changed.
  bool applyExternalTorchState(
    bool wantedOn,
    int nowMs, {
    bool split = false,
    bool inverted = false,
    bool downbeat = false,
    double bpm = 120.0,
    double? energy,
    int accentMask = 0,
    int? hostBeatIdx,
  }) {
    if (punchActive) {
      final rising = wantedOn && !_extTorchLast;
      _extTorchLast = wantedOn;
      _tickPunch(nowMs);
      if (!rising) {
        active = _screenOn;
        return false;
      }
      if (hostBeatIdx != null && hostBeatIdx >= 0) {
        // Align bar index and 4-beat mask slot directly to ShowClock.pos
        // from syncTick [100..102) so dropped UDP packets never desync Flash.
        _punchBarIndex = hostBeatIdx ~/ 4;
        _extBeatPos = hostBeatIdx % 4;
        _extPunchBeats = _extBeatPos + 1;
      } else {
        if ((downbeat && _extPunchBeats > 0) || _extPunchBeats >= 4) {
          _punchBarIndex++;
          _extPunchBeats = 0;
        }
        _extBeatPos =
            downbeat ? 0 : (_extBeatPos >= 0 ? (_extBeatPos + 1) % 4 : 0);
        _extPunchBeats++;
      }
      if (split && (inverted ? _punchBarIndex.isEven : _punchBarIndex.isOdd)) {
        active = _screenOn;
        return false;
      }
      if (!_punch.gapOk(nowMs) ||
          !safetySeam.admitTorchToggle(nowMs, minGapMs: _punch.minGapMs)) {
        active = _screenOn;
        return false;
      }
      final mask = accentMask & 0x0F;
      final beatsNext = mask != 0
          ? (AccentSelector.beatsToNextInMask(_extBeatPos, mask) ?? 2)
          : _punch.fallbackStrideFor(bpm);
      final lvl = _punch.attack(
        nowMs,
        deviceSteps: _torchSteps,
        bpm: bpm,
        beatsToNext: beatsNext,
        energy: energy ?? _energy,
        downbeat: downbeat,
        isAccent: mask != 0,
      );
      _pendingTorchLevel = lvl;
      _screenOn = true;
      _lastToggleMs = nowMs;
      active = true;
      return true;
    }
    if (fadeActive) {
      // Fade mode: the host's rising edge starts a local fade; the falling
      // edge is the host's fade ending and needs nothing.
      final rising = wantedOn && !_extTorchLast;
      _extTorchLast = wantedOn;
      _tickFade(nowMs);
      if (!rising ||
          !_fade.gapOk(nowMs) ||
          !safetySeam.admitTorchToggle(nowMs, minGapMs: _fade.minGapMs)) {
        active = _screenOn;
        return false;
      }
      _fade.attack(nowMs, bpm: 0, energy: _energy);
      _fadeLevel = _fade.level(nowMs);
      _screenOn = true;
      _lastToggleMs = nowMs;
      active = true;
      return true;
    }
    if (wantedOn == _screenOn) return false;
    final minGap =
        wantedOn ? _minToggleGapMs : VisualSafetySeam.hardMinTorchGapMs;
    if (!safetySeam.admitTorchToggle(nowMs, minGapMs: minGap)) {
      return false;
    }
    _screenOn = wantedOn;
    _lastToggleMs = nowMs;
    _togglePending = false;
    active = _screenOn;
    return true;
  }

  /// Slow never-freeze toggle for passages the beat grid cannot be trusted on.
  /// [_untrustedGapMs] apart, independent of any beat edge, so an unclear or
  /// searching passage still breathes instead of holding one state forever.
  void _keepAliveToggle(int nowMs) {
    if (nowMs - _lastToggleMs < _untrustedGapMs) return;
    if (!safetySeam.admitTorchToggle(nowMs, minGapMs: _untrustedGapMs)) return;
    if (fadeActive) {
      // Fade mode: a soft, slow glow instead of a hard toggle.
      _fade.attack(nowMs, bpm: 0, peak: 0.45);
      _lastAttackMs = nowMs;
      _fadeLevel = _fade.level(nowMs);
      _screenOn = true;
      _lastToggleMs = nowMs;
      _togglePending = false;
      BetaTelemetryService.onColorSwap();
      emitVisualEvent('fxk', 0);
      return;
    }
    _screenOn = !_screenOn;
    _lastToggleMs = nowMs;
    _togglePending = false;
    BetaTelemetryService.onColorSwap();
    emitVisualEvent('fxk', 0);
  }

  @override
  void onAnalyzedAudio(AnalyzedAudio a, int nowMs, VisualizerSettings settings) {
    final dt = _lastFrameMs == 0 ? 0 : (nowMs - _lastFrameMs).clamp(0, 250);
    _lastFrameMs = nowMs;
    _tickPunch(nowMs);
    _tickFade(nowMs);

    // Silence watchdog: when the music stops, decay energy and after 1.5 s
    // force the flash OFF — the torch must never stay lit in silence.
    if (a.raw.rms < 0.005) {
      _energy += (0.0 - _energy) * 0.06;
      _silentMs += dt;
      if (_silentMs > 1500) _lastConfidentMs = -1;
      if (_silentMs > 1500 && (_screenOn || _punch.currentLevel > 0)) {
        _forceOff(nowMs);
      }
      active = _screenOn;
      return;
    }
    _silentMs = 0;

    _energy += (a.normalizedEnv * 0.6 + a.normalizedRms * 0.4 - _energy) * 0.15;

    // Trusted-beat gate: only grid-trusted beats drive the concert cadence.
    // Trust is a property of the GRID, so it is judged every frame — not only
    // on frames that produced an edge. That distinction is the whole fix
    // below: the keep-alive used to live inside the anticipator block, so it
    // could only run when `beatTrigger` returned an edge. But `beatTrigger`
    // returns false outright in its low tier (clarity < clar_high_clarity AND
    // gridTrust < clar_grid_trust_min AND bpmConfidence < 0.28) — which is
    // exactly the passage the keep-alive exists for. Flash therefore froze in
    // the one situation it was written to survive. It now runs on its own
    // timer, and only the silence branch above outranks it.
    final gridTrusted = !_trustGateEnabled ||
        (a.beatClockState != BeatConfidence.searching &&
            a.bpmConfidence >= _trustConfMin);
    if (!gridTrusted) {
      _onNoPulse(nowMs);
      return;
    }

    if (_anticipator.step(
      msToNextBeat: a.msToNextBeat,
      nowMs: nowMs.toDouble(),
      locked: a.beatClockState != BeatConfidence.searching,
      reactiveEdge: beatTrigger(a),
    )) {
      // A fallback pulse is synthetic — the analyzer inventing an edge to keep
      // something moving — so it must not pump the stride even when the grid
      // around it is trusted. Same handling as an untrusted grid.
      if (_trustGateEnabled && a.isFallbackPulse) {
        _onNoPulse(nowMs);
        return;
      }
      _lastConfidentMs = nowMs;
      final flashLeadMs =
          _anticipator.lastFireAnticipated ? _anticipator.leadMs : 0.0;
      if (punchActive) {
        final bands = a.raw.bands;
        final lo = bands.length >= 2
            ? ((bands[0] + bands[1]) * 0.5).clamp(0.0, 1.0)
            : (bands.isNotEmpty ? bands[0].clamp(0.0, 1.0) : 0.0);
        final hi = bands.length >= 5
            ? (0.45 * bands[3] + 0.45 * bands[4] + 0.10 * (bands.length >= 6 ? bands[5] : 0.0))
                .clamp(0.0, 1.0)
            : 0.0;
        _punchBeat(
          nowMs,
          bpm: a.bpm,
          downbeat: a.isDownbeat &&
              a.beatClockState != BeatConfidence.searching &&
              a.bpmConfidence >= 0.35,
          drop: a.isDropEdge,
          lowBand: lo,
          highBand: hi,
          hasBandData: bands.length >= 2,
          leadMs: flashLeadMs,
        );
        active = _screenOn;
        return;
      }
      if (fadeActive) {
        _fadeBeat(nowMs,
            bpm: a.bpm,
            downbeat: a.isDownbeat &&
                a.beatClockState != BeatConfidence.searching &&
                a.bpmConfidence >= 0.35,
            drop: a.isDropEdge,
            leadMs: flashLeadMs);
        active = _screenOn;
        return;
      }
      if (_stride.enabled) {
        _strideBeat(nowMs,
            bpm: a.bpm,
            downbeat: a.isDownbeat &&
                a.beatClockState != BeatConfidence.searching &&
                a.bpmConfidence >= 0.35,
            drop: a.isDropEdge,
            leadMs: flashLeadMs);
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
      if (_togglePending &&
          nowMs - _lastToggleMs >= _minToggleGapMs &&
          safetySeam.admitTorchToggle(nowMs, minGapMs: _minToggleGapMs)) {
        // issue-145 CRITICAL drop polarity fix: NEVER turn torch OFF on a drop!
        _screenOn = a.isDropEdge ? true : !_screenOn;
        // A flash that lands on the drop transition gets extra brightness —
        // the biggest musical moment reads as the biggest visual one.
        _lastToggleMs = nowMs;
        _togglePending = false;
        // Flash's visual-delivery event (each on/off state change) — feeds the
        // same swap_count telemetry Basic uses so scoring sees the activity.
        BetaTelemetryService.onColorSwap();
        emitVisualEvent('fx', flashLeadMs);
      }
    }

    active = _screenOn;
  }

  @override
  void paint(Canvas c, Size s, Color a, Color b, VisualizerSettings settings,
      double deltaTimeMs) {
    c.drawRect(Offset.zero & s, _blackPaint);
  }

  @override
  void reset() {
    basic.reset();
    active = false;
    _screenOn = false;
    _anticipator.reset();
    _lastConfidentMs = -1;
    _energy = 0.0;
    _togglePending = false;
    _beatCount = 0;
    _stride.reset();
    _fade.reset();
    _punch.reset();
    _fadeLevel = 0;
    _pendingTorchLevel = null;
    _extTorchLast = false;
    _punchBarIndex = 0;
    _extPunchBeats = 0;
    _extBeatPos = -1;
    _pendingBandPos = -1;
    _pendingLowPeak = 0.0;
    _pendingHighPeak = 0.0;
    _lastAttackMs = -1;
    _lastToggleMs = 0;
    _owedSinceMs = -1;
    lastToggleWaitMs = 0;
    _lastFrameMs = 0;
    _silentMs = 0;
    unifiedTorchLevel = null;
    _umsFlashBeatCounter = 0;
    _umsAwaitingFirstBeat = true;
  }
}

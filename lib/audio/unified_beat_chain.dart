/// Single causal emission decision for the visualizer swap layer.
///
/// Sits *after* the existing tempo lock (BeatClock / native PLL) and decides,
/// per frame, whether to SHOW a beat. Replaces the tangle of overlapping swap
/// paths with one FIRE / COAST / RESET gate. See
/// docs/specs/2026-06-29-unified-beat-chain-spec.md.
///
/// Pure top-level helpers are exposed for unit testing; [UnifiedBeatChain]
/// holds the small amount of per-session state (schedule + last-fire) and
/// delegates every decision to those helpers.
library;

/// BPM-confidence floor below which the chain RESETs (holds the visual with
/// no schedule). Exposed as a shared constant so the caller can route exactly
/// the same low-confidence regime to the textural (beat-less) path instead of
/// leaving it with no swap authority at all.
const double kChainResetBpmConf = 0.15;

/// Liveness floor: while locked, the chain must emit at least one FIRE per
/// this many beat intervals. Guards against schedule run-away — when the
/// authoritative `msToNextBeat` stalls just outside the due window, the
/// per-frame gentle pull keeps the schedule perpetually "almost due" and the
/// chain would otherwise COAST forever (observed on-device: 10 s windows with
/// zero fires while locked at conf 0.85).
const double kChainStaleFireBeats = 1.75;

/// Live-clarity level treated as strong evidence, shared by the FIRE tier and
/// the weak-drought refresh so the two can never disagree about "strong".
const double kChainFireClarity = 0.45;

/// Per-frame emission decision.
enum BeatChainDecision {
  /// A confident main beat is due now — the visual SHOULD swap.
  fire,

  /// Tempo is known and a beat is predicted, but evidence is too weak to show
  /// it — advance the schedule, keep the current visual ("rather nothing than
  /// off-beat").
  coast,

  /// Tempo lost / silence — hold the last visual and clear the schedule.
  reset,
}

/// Outcome of one [UnifiedBeatChain.step].
class BeatChainResult {
  final BeatChainDecision decision;

  /// Wall-clock ms of the next scheduled beat (0 when no schedule, e.g. reset).
  final double nextBeatMs;

  /// The "due" half-window (ms) used this frame — telemetry / debugging.
  final double windowMs;

  /// True when this FIRE landed on a due beat while the grid was locked but the
  /// live evidence tier was only COAST — i.e. an on-grid swap emitted because
  /// the lock is trusted, not because live clarity was strong. Distinguished so
  /// session logs can see how often weak-evidence on-grid firing carries the
  /// visual (tag 'ucm' vs the confident 'uc').
  final bool forced;

  /// True on the first frame of each beat's due window — the lead-shifted grid
  /// tick itself, exactly once per beat, independent of whether the chain
  /// decided to show it. Frames between beats and the reset/silence path are
  /// false. `ColorMetronome` uses this as its clock so a colour cadence keeps
  /// counting beats through an evidence drought.
  final bool due;

  const BeatChainResult(this.decision, this.nextBeatMs, this.windowMs,
      [this.forced = false, this.due = false]);
}

/// Half-width (ms) of the window in which a predicted beat counts as "due".
///
/// Wide while searching or just after a lock (so the grid is caught), then
/// narrows toward [narrowFrac] once the lock has been stable for [settleMs].
/// A narrow steady-state window is what suppresses phase jitter — the cause of
/// the irregular emission (high beat-event CV) seen in telemetry. Pure.
double beatWindowMs({
  required bool locked,
  required double msSinceLock,
  required double beatIntervalMs,
  double wideFrac = 0.18,
  double narrowFrac = 0.06,
  double settleMs = 4000,
}) {
  final wide = beatIntervalMs * wideFrac;
  if (!locked || msSinceLock < 0) return wide;
  final t = settleMs <= 0 ? 1.0 : (msSinceLock / settleMs).clamp(0.0, 1.0);
  final frac = wideFrac + (narrowFrac - wideFrac) * t;
  return beatIntervalMs * frac;
}

/// Map live evidence to a fire/coast/reset confidence tier, independent of
/// timing. [clarity] = loud×tempo-confident EMA, [gridTrust] = trust in the
/// inherited grid, [bpmConf] = tempo estimator confidence. Returns:
///  - [BeatChainDecision.reset] when silent or the tempo is effectively unknown
///  - [BeatChainDecision.fire]  when there is strong live or grid evidence
///  - [BeatChainDecision.coast] otherwise (the "hold when unsure" middle band)
/// Pure.
BeatChainDecision confidenceTier({
  required double clarity,
  required double gridTrust,
  required double bpmConf,
  required bool isSilent,
  double fireClarity = kChainFireClarity,
  double fireGridTrust = 0.50,
  double resetBpmConf = kChainResetBpmConf,
}) {
  if (isSilent || bpmConf < resetBpmConf) return BeatChainDecision.reset;
  if (clarity >= fireClarity || gridTrust >= fireGridTrust) {
    return BeatChainDecision.fire;
  }
  return BeatChainDecision.coast;
}

/// True when the scheduled beat [nextMs] is due as of [nowMs], allowing an emit
/// up to [toleranceMs] early so a low frame rate cannot skip the window. Pure.
bool beatDue({
  required double nowMs,
  required double nextMs,
  required double toleranceMs,
}) =>
    nowMs >= (nextMs - toleranceMs);

/// Advance schedule [nextMs] by whole [stepMs] beats until it is in the future
/// of [nowMs]. If it has fallen more than [maxCoastSteps] behind (e.g. the app
/// was backgrounded) it resyncs to one step ahead instead of looping to catch
/// up. A non-positive [stepMs] yields a 1 ms nudge. Pure.
double advanceSchedule({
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

/// Pure decision for the ucm→pulse demotion (`se_ucm_pulse_only`).
///
/// Motivation (v1.3.0 fleet, 14 sessions / 79 557 beats): only 51.6 % of
/// beats clear all gates (OSF single-gate failure 46.6 %), so in unclear
/// passages a large share of chain FIREs are grid-forced ('ucm') — emitted
/// because gridTrust is still high, not because live evidence confirmed a
/// beat. With colour-per-FIRE those swaps read as random colour churn
/// ("kar menja kar nekaj"). This helper demotes such a weak FIRE to a
/// brightness pulse: the beat is still FELT (EVERY-BEAT mandate — the VSM
/// pulses on every FIRE), but the colour holds until either live evidence
/// returns ([forced] = false) or [maxHoldFires] grid-forced fires have
/// accumulated since the last colour swap — the never-freeze rescue bound,
/// deliberately shorter than the 7 s colour watchdog at all sane tempos.
///
/// Returns true when the FIRE should keep the pulse but WITHHOLD the colour
/// swap. Pure — trivially unit-testable offline.
bool ucmDemotesToPulse({
  required bool enabled,
  required bool forced,
  required int firesSinceColorSwap,
  required int maxHoldFires,
}) {
  if (!enabled || !forced) return false;
  // Guard: a non-positive bound would demote forever (permanent colour
  // freeze). Treat it as "demotion disabled" rather than "hold always".
  if (maxHoldFires <= 0) return false;
  return firesSinceColorSwap < maxHoldFires;
}

/// Stateful coordinator: one [step] per analyzed-audio frame yields one
/// [BeatChainResult]. Holds only the beat schedule, the last-fire timestamp
/// and the lock-start timestamp; all logic is in the pure helpers above.
class UnifiedBeatChain {
  double _nextBeatMs = 0;
  double _lastFireMs = -1;
  double _lockSinceMs = -1;
  bool _wasLocked = false;
  double _prevStepNowMs = -1;
  // Wall-clock ms of the last frame reported as the grid tick. The due test is
  // a WINDOW (it opens one lead + one half-window before the beat and the
  // schedule only advances once the lead itself is consumed), so several
  // consecutive frames satisfy it. Fires are thinned by the anti-strobe gap;
  // `due` is thinned here, to one edge per beat.
  double _lastDueMs = -1;
  // Wall-clock ms of the last frame whose evidence tier was FIRE (strong live
  // clarity or grid trust). Seeded to "now" on lock acquisition so the weak
  // drought below is measured from the lock, not from t=0.
  double _lastStrongMs = -1;
  bool _weakDrought = false;
  /// Wall-clock ms of the last frame that carried any onset at all. Feeds the
  /// held-note guard: loudness may not stand in for a beat once this goes
  /// stale. -1 until the first onset of the session.
  double _lastOnsetMs = -1;

  /// Next scheduled beat (wall-clock ms); 0 when no schedule. Exposed for tests.
  double get nextBeatMs => _nextBeatMs;

  /// Telemetry: true while the sustained-weak suspension is holding the
  /// on-grid forcing paths (beat-less passage detected).
  bool get weakDrought => _weakDrought;

  /// Clear all state — call on lock loss / session reset.
  void reset() {
    _nextBeatMs = 0;
    _lastFireMs = -1;
    _lockSinceMs = -1;
    _wasLocked = false;
    _prevStepNowMs = -1;
    _lastDueMs = -1;
    _lastStrongMs = -1;
    _weakDrought = false;
    _lastOnsetMs = -1;
  }

  /// Seed the anti-strobe clock from a swap emitted outside the chain (e.g. a
  /// startup / silence-wake swap), so the next in-chain fire still honours the
  /// [step] `absoluteMinGapMs` floor instead of double-firing right after it.
  void notePriorFire(double nowMs) => _lastFireMs = nowMs;

  /// Decide whether to show a beat this frame.
  ///
  /// [msToNextBeat] is the authoritative phase from BeatClock (<= 0 means
  /// "now"/unknown). [locked] reflects a confident clock state. [absoluteMinGapMs]
  /// is the hard anti-strobe / double-fire floor (WCAG 2.3.1 max 3 Hz → >= 334 ms;
  /// raised from 250 on 2026-09-13 — a colour swap IS a luminance flash on four
  /// of six shipping palettes, ΔL 0.395–1.000).
  /// [fireLeadMs] shifts the "due" test forward so a FIRE lands that many ms
  /// BEFORE the predicted beat — compensating the render pipeline latency and
  /// biasing toward audio-lead, which human AV-synchrony perception tolerates
  /// far better than vision-lag (window ≈ −50ms..+150ms).
  BeatChainResult step({
    required double nowMs,
    required double bpm,
    required double bpmConf,
    required double msToNextBeat,
    required bool locked,
    required double clarity,
    required double gridTrust,
    required bool isSilent,
    double absoluteMinGapMs = 334,
    double maxCoastBeats = 8,
    bool fireEveryBeatWhenLocked = true,
    double fireLeadMs = 0,
    double weakGraceBeats = 6,
    // Beat intervals of ZERO onset activity after which loudness alone stops
    // counting as live evidence — the held-note guard. 0 = off (legacy).
    double sustainedGraceBeats = 0,
    // Beat-relative tolerance for the "onset landed ON the grid" test that
    // refreshes the drought clock. 0 = legacy: reuse the emission window.
    //
    // The emission window narrows to 0.06·beat once the lock settles, which is
    // right for deciding WHEN to fire but far too tight for deciding whether an
    // onset counts as evidence: measured goff_sd is ~75 ms against a ~400 ms
    // beat (session 233c8e3d), so genuinely on-beat onsets fall outside 0.06
    // (24 ms) most of the time. They then fail to refresh the clock, the
    // drought engages during nothing worse than a loudness dip, and the visual
    // stops for several consecutive beats. Measured in that session: every 10 s
    // window with wkd > 0 ran 0.13–0.64 colour swaps per beat, every window with
    // wkd = 0 ran 0.64–1.01.
    double onsetRefreshFrac = 0,
    // Beat intervals without LIVE evidence after which an on-grid FIRE is
    // tagged [BeatChainResult.forced]. 0 = legacy: tag on `tier != fire`.
    //
    // The legacy test is dead code in practice. [confidenceTier] returns FIRE
    // whenever `gridTrust >= 0.50`, and a locked flywheel holds gridTrust high
    // straight through a passage with no beats in it — the exact defect the
    // drought-refresh redesign above was written to fix, left uncorrected on
    // this path. So `forced` almost never fires, and `se_ucm_pulse_only`, which
    // consumes it, has been enabled fleet-side while doing nothing. Measured in
    // session 6199343d (1.4.7, 132 BPM): the window at t=60 s logged 5 live
    // onsets against 20 colour swaps in 22 beats, and tagged NONE of them
    // forced. That is what "it stops listening and just carries on by itself"
    // looks like.
    //
    // [_lastStrongMs] already carries the correct signal — strong live clarity
    // or an onset on the grid — so the fix is to age against it. Recency, not
    // same-frame: an onset may be detected a frame or two off the fire, and
    // demanding simultaneity would demote nearly everything.
    double forcedGraceBeats = 0,
    bool liveOnset = false,
    bool anchorForcedToGrid = false,
    // Live-clarity level treated as strong evidence. Callers may lower it in
    // degraded acoustics (DegradationIndex relief: kChainFireClarity ·
    // (1 − dgi_fire_relief · index)); the default is bit-exact legacy.
    double fireClarity = kChainFireClarity,
    // Count only onsets landing near the scheduled grid beat as evidence that a
    // beat is happening. Off-grid notes — a piano running sixteenths, a held
    // chord retriggering — say nothing about the beat, yet on the legacy path
    // every one of them refreshes the evidence clock, so the drought never
    // engages and the colour keeps moving through passages that carry no beat.
    bool onGridEvidence = false,
  }) {
    // Track lock dwell so the window can narrow once stable.
    if (locked && !_wasLocked) {
      _lockSinceMs = nowMs;
      _lastStrongMs = nowMs;
    }
    if (!locked) _lockSinceMs = -1;
    _wasLocked = locked;

    // Real time elapsed since the previous step — bounds the forward pull
    // below so the schedule can never outrun the wall clock.
    final frameDtMs = _prevStepNowMs >= 0
        ? (nowMs - _prevStepNowMs).clamp(1.0, 100.0)
        : 25.0;
    _prevStepNowMs = nowMs;

    final tier = confidenceTier(
      clarity: clarity,
      gridTrust: gridTrust,
      bpmConf: bpmConf,
      isSilent: isSilent,
      fireClarity: fireClarity,
    );

    if (tier == BeatChainDecision.reset || bpm <= 0) {
      _nextBeatMs = 0;
      return const BeatChainResult(BeatChainDecision.reset, 0, 0);
    }

    final beatMs = 60000.0 / bpm;

    // Sustained-weak suspension (2026-07-07, "trumpet solo" case): a beat-less
    // instrumental passage keeps the BeatClock flywheel formally locked, so
    // fire-on-grid + the liveness rescue kept strobing through it ("menja kar
    // nekaj, hitro utripa"). If live evidence has been absent for
    // [weakGraceBeats] consecutive beat intervals, both on-grid forcing paths
    // pause and the chain COASTs until strong evidence returns. Real music is
    // untouched: transient dips shorter than the grace still fire every beat
    // (the every-beat mandate), and 0 disables the suspension entirely.
    //
    // Redesign (same day, wkd=0 finding): the original refresh keyed off
    // tier == FIRE, but a locked flywheel keeps gridTrust >= 0.50 which keeps
    // the tier at FIRE — the suspension never engaged (telemetry wkd stayed 0
    // through every trumpet solo). Grid trust is exactly the signal that stays
    // high through a beat-less passage, so it must NOT feed the drought clock.
    // Only LIVE evidence refreshes it now:
    //   • strong live clarity (loud × tempo-confident), or
    //   • a detected onset landing ON the grid (within the beat window of a
    //     scheduled beat) — quiet-but-real beats keep firing (every-beat
    //     mandate) while off-grid solo notes do not.
    // Sustained-tone leak (2026-07-29, "held trumpet note" case). The redesign
    // above removed gridTrust from the drought clock because it stays high
    // through a beat-less passage — but `clarity` has the SAME defect and was
    // left in. Clarity is loudness × tempo-confidence: a long held note is
    // loud, and the flywheel keeps coasting so the tempo stays confident, so
    // clarity stays high, refreshes _lastStrongMs every frame, and the drought
    // never engages. The chain then keeps firing on-grid straight through the
    // held note and the colour changes mid-tone for no musical reason.
    //
    // Loudness is not evidence of a BEAT. Only an onset is. So once no onset
    // at all has been seen for [sustainedGraceBeats] beat intervals, clarity
    // alone may no longer keep the clock alive — a real on-grid onset still
    // can, immediately, via the branch below. 0 disables (bit-exact legacy).
    // Seed on the first step so a passage that opens ON a held note — no
    // onset has EVER been seen — still has a reference to age against.
    // Without the seed _lastOnsetMs stays -1 and the guard never arms.
    final onsetTolMs = onsetRefreshFrac > 0
        ? beatMs * onsetRefreshFrac
        : beatWindowMs(
            locked: locked,
            msSinceLock: locked ? nowMs - _lockSinceMs : -1,
            beatIntervalMs: beatMs,
          );
    // Distance from this frame's onset to the scheduled grid beat. Negative =
    // no onset this frame, or no schedule yet to judge it against.
    var onsetDistMs = -1.0;
    if (liveOnset && _nextBeatMs > 0) {
      final phaseMs = (_nextBeatMs - nowMs) % beatMs;
      onsetDistMs = phaseMs < beatMs - phaseMs ? phaseMs : beatMs - phaseMs;
    }
    final onGridOnset =
        liveOnset && (onsetDistMs < 0 || onsetDistMs <= onsetTolMs);

    if (_lastOnsetMs < 0) _lastOnsetMs = nowMs;
    // Off-grid notes are not evidence of a beat (se_ongrid_evidence). A piano
    // running sixteenths puts an onset in nearly every frame, so ageing against
    // ANY onset keeps the clock alive through passages that carry no beat at
    // all — measured in session fa406dd7 (2026-08-15): 20–25 colour swaps per
    // 10 s window against 5–15 live beats, with `ucm` at 0 the whole session,
    // i.e. not one of those swaps was tagged as unsupported.
    if (onGridEvidence ? onGridOnset : liveOnset) _lastOnsetMs = nowMs;
    final onsetStale = sustainedGraceBeats > 0 &&
        (nowMs - _lastOnsetMs) > beatMs * sustainedGraceBeats;

    bool liveStrong = clarity >= fireClarity && !onsetStale;
    if (!liveStrong && liveOnset) liveStrong = onGridOnset;
    if (liveStrong) _lastStrongMs = nowMs;
    final weakDrought = weakGraceBeats > 0 &&
        _lastStrongMs >= 0 &&
        (nowMs - _lastStrongMs) > beatMs * weakGraceBeats;
    _weakDrought = weakDrought;

    // Seed / gently resync the schedule from the authoritative phase.
    if (msToNextBeat > 0) {
      final predicted = nowMs + msToNextBeat;
      if (_nextBeatMs <= 0) {
        _nextBeatMs = predicted;
      } else if ((predicted - _nextBeatMs).abs() <= beatMs * 0.5) {
        // Gentle pull toward the authoritative phase. The FORWARD component
        // is capped at half the real frame time: when BeatClock's
        // msToNextBeat stalls "just ahead" (observed on-device at max volume
        // — mic limiter kills beat edges and the phase stops advancing), an
        // uncapped pull drags the schedule along with the wall clock and the
        // due test can never pass → zero fires, then off-grid liveness
        // rescues that read as visibly late/random. Capped, the wall clock
        // always catches up within ~2× the nominal wait, so fires stay ON
        // the grid. Backward pulls (schedule too late) stay uncapped — they
        // only make the beat due sooner.
        var pull = (predicted - _nextBeatMs) * 0.25;
        final maxForwardPull = frameDtMs * 0.5;
        if (pull > maxForwardPull) pull = maxForwardPull;
        _nextBeatMs += pull;
      }
    }
    if (_nextBeatMs <= 0) _nextBeatMs = nowMs + beatMs;

    final window = beatWindowMs(
      locked: locked,
      msSinceLock: locked ? nowMs - _lockSinceMs : -1,
      beatIntervalMs: beatMs,
    );

    // Liveness floor: a locked grid must never go visually silent. If no fire
    // has landed for kChainStaleFireBeats beat intervals, force one now and
    // re-anchor the schedule to the wall clock — same never-freeze philosophy
    // as the colour watchdog, at beat granularity. Tagged forced ('ucm') so
    // telemetry can count rescues. Gated on [fireEveryBeatWhenLocked] — a
    // caller that opts back into hold-when-unsure also opts out of forced
    // liveness.
    if (fireEveryBeatWhenLocked &&
        !weakDrought &&
        locked &&
        _lastFireMs >= 0 &&
        (nowMs - _lastFireMs) > beatMs * kChainStaleFireBeats &&
        (nowMs - _lastFireMs) >= absoluteMinGapMs) {
      _lastFireMs = nowMs;
      // Grid re-anchor (2026-07-18): this rescue used to re-anchor the
      // schedule to the wall clock (nowMs + beatMs), planting every following
      // fire at an arbitrary phase — telemetry showed 'ucm' at 20–55 % of
      // session swaps with mid-beat commits. When the caller opts in and
      // BeatClock still has a forward estimate, anchor to the authoritative
      // grid instead so post-rescue fires land back ON the beat.
      _nextBeatMs = (anchorForcedToGrid && msToNextBeat > 0)
          ? nowMs + msToNextBeat
          : nowMs + beatMs;
      // Marked due as well: the rescue consumes a beat, so a beat-counting
      // consumer that skipped it would slip its stride phase permanently.
      _lastDueMs = nowMs;
      return BeatChainResult(
          BeatChainDecision.fire, _nextBeatMs, window, true, true);
    }

    // The lead shifts only the schedule tests (due + advance), NOT the
    // anti-strobe clock below, so the real inter-fire gap stays honest.
    final effNowMs = nowMs + fireLeadMs;

    if (!beatDue(nowMs: effNowMs, nextMs: _nextBeatMs, toleranceMs: window)) {
      return BeatChainResult(BeatChainDecision.coast, _nextBeatMs, window);
    }

    // Beat is due — advance the schedule regardless of whether we show it, so
    // the grid never freezes. Advancing past effNowMs also consumes the beat
    // we just led, preventing a second fire when wall-clock catches up.
    _nextBeatMs = advanceSchedule(
      nowMs: effNowMs,
      nextMs: _nextBeatMs,
      stepMs: beatMs,
      maxCoastSteps: maxCoastBeats,
    );

    final due = _lastDueMs < 0 || (nowMs - _lastDueMs) >= beatMs * 0.5;
    if (due) _lastDueMs = nowMs;

    final gapOk =
        _lastFireMs < 0 || (nowMs - _lastFireMs) >= absoluteMinGapMs;

    // A locked BeatClock grid is authoritative. This chain only reaches here
    // because the lock is trusted — the searching+audio regime is served by the
    // textural path upstream, so within the chain `locked` is effectively always
    // true. Coasting on a transient dip in live clarity therefore just withholds
    // an on-grid swap, which reads as the visual "working great, then stopping
    // mid-song". So while locked we fire on every due beat; the anti-strobe gap
    // still caps the rate, and a fire emitted under a weak tier is tagged for
    // telemetry ('ucm' vs the confident 'uc'). Callers can restore the old
    // hold-when-unsure behaviour with [fireEveryBeatWhenLocked] = false.
    final fireOnGrid = fireEveryBeatWhenLocked && locked && !weakDrought;
    // During a weak drought the FIRE tier itself is usually gridTrust-driven —
    // the very signal that stays high through a beat-less passage — so it must
    // not bypass the suspension. Genuine live recovery clears the drought in
    // the refresh above BEFORE this test, so real music resumes same-frame.
    final wantFire =
        (tier == BeatChainDecision.fire && !weakDrought) || fireOnGrid;

    if (wantFire && gapOk) {
      _lastFireMs = nowMs;
      final weakOnGrid = (forcedGraceBeats > 0 && _lastStrongMs >= 0)
          ? fireOnGrid && (nowMs - _lastStrongMs) > beatMs * forcedGraceBeats
          : fireOnGrid && tier != BeatChainDecision.fire;
      return BeatChainResult(
          BeatChainDecision.fire, _nextBeatMs, window, weakOnGrid, due);
    }
    return BeatChainResult(
        BeatChainDecision.coast, _nextBeatMs, window, false, due);
  }
}

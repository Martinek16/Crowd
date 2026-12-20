import 'device_param_store.dart';
import 'dsp_params.dart';

/// Post-session learner that nudges [DspParams] based on telemetry windows.
///
/// The telemetry service hands us the in-memory 2-second snapshot list at
/// session end. We aggregate it into a handful of session-level ratios
/// (freeze, searching, swap rate, false-pulse rate, refractory ratio) and
/// adjust one or two parameters per session. Small step sizes + bounds in
/// [DspParams] keep the feedback loop stable: a runaway learner can never
/// drive a value outside the hard min/max range.
///
/// Rules are deliberately simple — one statistic maps to one parameter —
/// so behaviour is predictable and explainable in the settings UI diagnostic.
///
/// v1.3.0 guardrails ("adapt the ear, never the brain"):
///  * [class1Keys] allow-list — the learner may only touch perception-side
///    parameters (mic thresholds, latency). Nudging anything else is a hard
///    no-op, not a convention.
///  * Inner band — a learned value may deviate at most ±[innerBandFrac] of
///    the parameter's [min,max] span from its Dart default. This puts a
///    mathematical ceiling on device-to-device divergence, which matters
///    because Crowd's product is many phones behaving identically.
///  * Regret brake — if the session score drops two sessions in a row after
///    a nudge, the nudge is reverted and its rules pause for 3 sessions.
abstract final class DspLearner {
  /// Ignore very short sessions — statistics are too noisy under ~2 minutes.
  static const _minFramesForLearning = 2400; // ≈ 40 s at 60 Hz

  /// Per-session maximum adjustment magnitude (before clamping) for each
  /// parameter. Keeps the learner slow and stable; ~10 sessions to converge
  /// on a venue, which is the right timescale for festival residencies.
  static const _stepOsf = 0.015;
  static const _stepBassVeto = 0.01;
  static const _stepStrongOsf = 0.01;
  static const _stepRefractory = 0.02;

  /// Class-1 (perception / "ear") parameters the learner may adapt.
  /// Everything else — tempo logic, effect cadence, grid behavior — is
  /// class-2 ("brain") and must stay fleet-uniform; see header.
  static const Set<String> class1Keys = {
    'native_osf_beat_thresh',
    'se_strong_osf',
    'se_strong_conf',
    'se_strong_sub_bass',
    'native_bass_veto_min',
    'native_refractory_pct',
    'ps_system_latency_ms',
    'se_fire_lead_ms',
  };

  /// Learned overrides may deviate at most this fraction of the parameter's
  /// hard [min,max] span from the Dart default (tighter than the hard clamp).
  static const double innerBandFrac = 0.20;

  /// Sessions a rule stays paused after the regret brake reverts its nudge.
  static const int regretPauseSessions = 3;

  /// Lower inner-band bound for [p] (never below the hard min).
  static double innerMin(DspParam p) =>
      (p.defaultValue - (p.max - p.min) * innerBandFrac).clamp(p.min, p.max);

  /// Upper inner-band bound for [p] (never above the hard max).
  static double innerMax(DspParam p) =>
      (p.defaultValue + (p.max - p.min) * innerBandFrac).clamp(p.min, p.max);

  /// Guarded nudge: no-op for keys outside [class1Keys]; result clamped to
  /// the inner band. Returns the delta actually applied (0.0 when nothing
  /// changed) so the caller can record it for the regret brake.
  static double nudgeGuarded(DspParam p, double delta) {
    if (!class1Keys.contains(p.key)) return 0.0;
    final lo = innerMin(p);
    final hi = innerMax(p);
    // Never pull a fleet-configured value backwards if it already sits beyond
    // the inner band on the side we are trying to nudge toward.
    if (delta > 0.0 && p.value >= hi) return 0.0;
    if (delta < 0.0 && p.value <= lo) return 0.0;
    final target = (p.value + delta).clamp(lo, hi);
    final applied = target - p.value;
    if (applied == 0.0) return 0.0;
    p.setOverride(target, learned: true);
    return applied;
  }

  /// Session quality proxy for the regret brake (0–100, higher = better).
  /// Uses the two ratios the learner's rules try to improve; deliberately
  /// simple and deterministic so tests can reason about it.
  static double sessionScore({
    required double freezePct,
    required double searchingPct,
  }) =>
      (100.0 * (1.0 - 0.6 * searchingPct - 0.4 * freezePct)).clamp(0.0, 100.0);

  // ── Consistency scoring (learn_score_v2, 2026-07-29) ─────────────────────
  // [sessionScore] above only sees searching and freeze. In the field both sit
  // near zero — searching 0-3 %, freeze ~0 — so it returns 97-100 for EVERY
  // session. A session whose grid sat doubled at 190 BPM the whole time scores
  // the same as one that tracked the music correctly. The regret brake then
  // compares two numbers that never move, so the learner cannot tell whether
  // its own nudge helped or hurt: it is adapting blind.
  //
  // The owner's stated priority is CONSISTENCY — that the visual does not
  // change or start doing something on its own in between. These two extra
  // terms measure exactly that, from data the learner already receives:
  //
  //  * tempo stability — how often the tempo stays put between windows. A
  //    grid that jumps 186 -> 110 -> 186 is the thing that reads as rushing.
  //  * beat yield — beat events per REAL beat. 1.0 = every beat shown once;
  //    below 1 means beats are being missed, above 1 means the grid is
  //    doubled and firing twice per beat. Both directions are penalised,
  //    because both look wrong on screen.

  /// Fraction of consecutive window pairs whose tempo stayed within
  /// [tolFrac] of each other. 1.0 = rock steady, 0.0 = jumping every window.
  /// Windows without a usable tempo are skipped. Pure.
  static double tempoStability(List<Map<String, dynamic>> snapshots,
      {double tolFrac = 0.05}) {
    var pairs = 0;
    var stable = 0;
    double? prev;
    for (final s in snapshots) {
      final bpm = (s['bpm'] as num?)?.toDouble() ?? 0.0;
      if (bpm <= 20) {
        prev = null;
        continue;
      }
      if (prev != null) {
        pairs++;
        if ((bpm - prev).abs() / prev <= tolFrac) stable++;
      }
      prev = bpm;
    }
    return pairs == 0 ? 1.0 : stable / pairs;
  }

  /// Mean beat events per real beat. `is_beat_pct` is a per-FRAME fraction
  /// over a 2 s window; at the 60 Hz feature rate this file already assumes
  /// elsewhere, real beats per window = bpm/30, so yield = pct*3600/bpm.
  /// Pure.
  static double beatYield(List<Map<String, dynamic>> snapshots) {
    var acc = 0.0;
    var n = 0;
    for (final s in snapshots) {
      final bpm = (s['bpm'] as num?)?.toDouble() ?? 0.0;
      final pct = (s['is_beat_pct'] as num?)?.toDouble() ?? 0.0;
      if (bpm <= 20) continue;
      acc += pct * 3600.0 / bpm;
      n++;
    }
    return n == 0 ? 1.0 : acc / n;
  }

  // ── Swap-phase consistency (learn_score_v3, 2026-08-14) ──────────────────
  // v2 asks whether the tempo held and whether one beat event landed per beat.
  // Neither notices WHERE inside the beat the colour actually commits. Field
  // sessions 49316a46 / 653d8e0c: the per-window goff spread was 108-122 ms
  // (peaks 190-210) against a between-window spread of the mean of only
  // 27-32 ms, and the dominant swap-phase bin wandered from before the beat to
  // mid-beat and back within one session. That is the owner's "it hits for a
  // while, then mixes" — and v2 scores it identically to a session that held.
  //
  // The mean goff is deliberately NOT used: it tracks avg_thresh (r = -0.707),
  // so it moves when the detector opens up rather than when the grid moves.
  // The SPREAD has no such artifact. It is normalised to the beat length so a
  // half-tempo grid cannot look better simply by having longer beats.

  /// Sample-weighted mean per-window goff spread as a fraction of the beat.
  /// Null when no window carried enough samples — the caller then drops the
  /// term rather than inventing a value. Pure.
  static double? phaseSpreadFrac(List<Map<String, dynamic>> snapshots) {
    var weighted = 0.0;
    var samples = 0;
    for (final s in snapshots) {
      final sd = (s['goff_sd_ms'] as num?)?.toDouble();
      final n = (s['goff_n'] as num?)?.toInt() ?? 0;
      final bpm = (s['bpm'] as num?)?.toDouble() ?? 0.0;
      if (sd == null || !sd.isFinite || n < 3 || bpm <= 20) continue;
      weighted += (sd / (60000.0 / bpm)) * n;
      samples += n;
    }
    return samples == 0 ? null : weighted / samples;
  }

  /// Spread at or beyond this fraction of a beat scores zero on the phase
  /// term. A quarter beat is the point where a sample is closer to the
  /// mid-point than to the beat, i.e. where the phase stops meaning anything.
  static const double phaseSpreadZeroFrac = 0.25;

  /// Consistency-weighted session score. Keeps the original failure terms —
  /// they are real faults — but gives most of the weight to the signals that
  /// actually discriminate one session from another. [phaseSpreadFrac] adds
  /// the swap-phase term (learn_score_v3); when null the v2 weights apply
  /// unchanged, so the two versions stay bit-comparable. Pure.
  static double consistencyScore({
    required double freezePct,
    required double searchingPct,
    required double tempoStability,
    required double beatYield,
    double? phaseSpreadFrac,
  }) {
    final base = (1.0 - 0.6 * searchingPct - 0.4 * freezePct).clamp(0.0, 1.0);
    final stab = tempoStability.clamp(0.0, 1.0);
    // Penalise both directions away from one beat event per beat.
    final yieldTerm = (1.0 - (beatYield - 1.0).abs()).clamp(0.0, 1.0);
    if (phaseSpreadFrac == null) {
      return (100.0 * (0.40 * base + 0.35 * stab + 0.25 * yieldTerm))
          .clamp(0.0, 100.0);
    }
    final phase =
        (1.0 - phaseSpreadFrac / phaseSpreadZeroFrac).clamp(0.0, 1.0);
    return (100.0 *
            (0.30 * base + 0.28 * stab + 0.20 * yieldTerm + 0.22 * phase))
        .clamp(0.0, 100.0);
  }

  /// Primary entrypoint — hooked into [BetaTelemetryService.onSessionEnd].
  /// [snapshots] is a list of 2-second window maps as produced by the
  /// telemetry service (see [BetaTelemetryService._flushWindow]).
  static Future<void> consume(List<Map<String, dynamic>> snapshots) async {
    if (snapshots.isEmpty) return;

    final stats = _aggregate(snapshots);
    if (stats.totalFrames < _minFramesForLearning) return;

    final useV2 = DspParams.learnScoreV2.value >= 0.5;
    final useV3 = useV2 && DspParams.learnScoreV3.value >= 0.5;
    final spread = useV3 ? phaseSpreadFrac(snapshots) : null;
    final score = useV2
        ? consistencyScore(
            freezePct: stats.freezePct,
            searchingPct: stats.searchingPct,
            tempoStability: tempoStability(snapshots),
            beatYield: beatYield(snapshots),
            phaseSpreadFrac: spread,
          )
        : sessionScore(
            freezePct: stats.freezePct,
            searchingPct: stats.searchingPct,
          );
    // A v3 session with no usable goff windows scores on the v2 scale, so it
    // must be recorded as v2 — otherwise the brake compares two scales.
    final scoreVer = spread != null ? 3 : (useV2 ? 2 : 1);

    // ── Regret brake bookkeeping ────────────────────────────────────────────
    final stored = await DeviceParamStore.loadStats();
    // The two scorers are on different scales, so a stored score from the
    // other one is not comparable — treat it as "no history" for this session
    // rather than letting a scale change look like a regression and revert a
    // perfectly good nudge.
    final storedVer = (stored['learn_score_ver'] as num?)?.toInt() ?? 1;
    final lastScore = storedVer == scoreVer
        ? (stored['learn_score'] as num?)?.toDouble()
        : null;
    var pendingNudge = <String, double>{
      if (stored['last_nudge'] is Map)
        for (final e in (stored['last_nudge'] as Map).entries)
          if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
    };
    var pendingRules = <String>[
      if (stored['last_nudge_rules'] is List)
        ...(stored['last_nudge_rules'] as List).map((e) => e.toString()),
    ];
    var dropsSinceNudge = (stored['drops_since_nudge'] as num?)?.toInt() ?? 0;
    final pauses = <String, int>{
      if (stored['rule_pause'] is Map)
        for (final e in (stored['rule_pause'] as Map).entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
    };

    if (pendingNudge.isNotEmpty && lastScore != null) {
      if (score < lastScore - 1.0) {
        dropsSinceNudge++;
      } else {
        // Score held or improved — the nudge is validated, stop tracking it.
        dropsSinceNudge = 0;
        pendingNudge = {};
        pendingRules = [];
      }
      if (dropsSinceNudge >= 2) {
        // Two consecutive drops after the nudge → revert it and pause the
        // rules that produced it.
        for (final e in pendingNudge.entries) {
          final p = DspParams.byKey(e.key);
          if (p != null) nudgeGuarded(p, -e.value);
        }
        for (final r in pendingRules) {
          pauses[r] = regretPauseSessions;
        }
        pendingNudge = {};
        pendingRules = [];
        dropsSinceNudge = 0;
      }
    }

    // ── Rules (paused rules are skipped) ────────────────────────────────────
    final newNudge = <String, double>{};
    final newRules = <String>{};
    // Cold devices converge in ~3 sessions instead of ~10. `session_count` is
    // already persisted by saveStats below, so no new counter is needed.
    _applyRules(stats, pauses, newNudge, newRules,
        stepScale:
            stepScaleForSessions((stored['session_count'] as num?)?.toInt() ?? 0));

    if (newNudge.isNotEmpty) {
      // Fresh nudges supersede the pending record — the brake now watches
      // the newest change. dropsSinceNudge is deliberately NOT reset here:
      // a rule that fires every session while the score keeps falling must
      // still hit the brake after two drops, otherwise it could nudge
      // downhill forever.
      pendingNudge = newNudge;
      pendingRules = newRules.toList();
    }

    // Tick down rule pauses (after skipping, so pause=3 skips 3 sessions).
    final nextPauses = <String, int>{
      for (final e in pauses.entries)
        if (e.value > 1) e.key: e.value - 1,
    };

    // Persist both the learned overrides and the stats that drove them.
    // Saving stats lets the settings screen explain *why* a tweak happened.
    await DeviceParamStore.save(DspParams.learnedOverrides());
    await DeviceParamStore.saveStats({
      'last_session_at': DateTime.now().toIso8601String(),
      'frames': stats.totalFrames,
      'freeze_pct': stats.freezePct,
      'searching_pct': stats.searchingPct,
      'swap_rate_hz': stats.swapRateHz,
      'force_swap_ratio': stats.forceSwapRatio,
      'kick_refractory_ratio': stats.kickRefractoryRatio,
      'avg_fire_lead_ms': stats.avgFireLeadMs,
      'session_count': (stored['session_count'] as int? ?? 0) + 1,
      // Regret-brake state
      'learn_score': score,
      'learn_score_ver': scoreVer,
      'phase_spread_frac': spread,
      'last_nudge': pendingNudge,
      'last_nudge_rules': pendingRules,
      'drops_since_nudge': dropsSinceNudge,
      'rule_pause': nextPauses,
    });
  }

  /// Walk the snapshot list and compute session-level ratios we care about.
  /// Kept allocation-light: a single pass, a few scalars.
  static _LearnerStats _aggregate(List<Map<String, dynamic>> snapshots) {
    var freezeAcc = 0.0;
    var searchingAcc = 0.0;
    var isBeatAcc = 0.0;
    var totalSwaps = 0;
    var totalForceSwaps = 0;
    var totalKickRefr = 0;
    // Latency accumulator — weighted by sample count to avoid giving a
    // window with only one sample the same weight as a busy window with 30.
    var latWeightedSum = 0.0;
    var latTotalSamples = 0;
    // Converged AdaptiveFireLead accumulator — sample-weighted across windows.
    var fireLeadWeightedSum = 0.0;
    var fireLeadTotalSamples = 0;

    for (final snap in snapshots) {
      freezeAcc += (snap['freeze_pct'] as num?)?.toDouble() ?? 0.0;
      searchingAcc += (snap['searching_pct'] as num?)?.toDouble() ?? 0.0;
      isBeatAcc += (snap['is_beat_pct'] as num?)?.toDouble() ?? 0.0;
      totalSwaps += (snap['swap_count'] as num?)?.toInt() ?? 0;
      totalForceSwaps += (snap['force_swaps'] as num?)?.toInt() ?? 0;
      totalKickRefr += (snap['kick_refractories'] as num?)?.toInt() ?? 0;

      final latAvg = (snap['a2v_lat_avg_ms'] as num?)?.toDouble() ?? 0.0;
      final latN = (snap['a2v_lat_samples'] as num?)?.toInt() ?? 0;
      if (latAvg > 0 && latN > 0) {
        latWeightedSum += latAvg * latN;
        latTotalSamples += latN;
      }

      final leadAvg = (snap['fire_lead_ms'] as num?)?.toDouble() ?? 0.0;
      final leadN = (snap['fire_lead_n'] as num?)?.toInt() ?? 0;
      if (leadAvg.isFinite && leadAvg > 0 && leadN > 0) {
        fireLeadWeightedSum += leadAvg * leadN;
        fireLeadTotalSamples += leadN;
      }
    }

    final n = snapshots.length;
    final approxDurationS = (n * 2).toDouble(); // 2 s per window
    final approxFrames = (approxDurationS * 60).toInt();
    final avgLatencyMs = latTotalSamples > 0
        ? latWeightedSum / latTotalSamples
        : 0.0;
    final avgFireLeadMs = fireLeadTotalSamples > 0
        ? fireLeadWeightedSum / fireLeadTotalSamples
        : 0.0;

    return _LearnerStats(
      totalFrames: approxFrames,
      freezePct: freezeAcc / n,
      searchingPct: searchingAcc / n,
      isBeatPct: isBeatAcc / n,
      swapRateHz: approxDurationS > 0 ? totalSwaps / approxDurationS : 0.0,
      forceSwapRatio:
          totalSwaps > 0 ? totalForceSwaps / totalSwaps : 0.0,
      kickRefractoryRatio:
          totalSwaps > 0 ? totalKickRefr / totalSwaps : 0.0,
      avgLatencyMs: avgLatencyMs,
      latencySamples: latTotalSamples,
      avgFireLeadMs: avgFireLeadMs,
      fireLeadSamples: fireLeadTotalSamples,
    );
  }

  /// Step multiplier as a function of how many sessions this device has already
  /// learned from.
  ///
  /// The `_step*` constants target a ~10-session convergence, which suits a
  /// venue residency and badly fails a device that was just reset: field report
  /// 2026-07-31 was "I reset audio learning and now it works really badly".
  /// Ten sessions of recovery is not acceptable for something the user can do
  /// from a settings screen. Larger early steps reach roughly the right place in
  /// about three sessions, then hand back to the slow, stable régime.
  ///
  /// Capped at 3x. The step-size literature holds that the best fixed step is
  /// the largest one that does not diverge, and here divergence is already
  /// detected — the regret brake reverts a nudge whose session score got worse.
  /// So this is bounded by an existing safeguard rather than by optimism, but an
  /// unbounded multiplier would still be reckless.
  static double stepScaleForSessions(int sessions) {
    if (sessions < 2) return 3.0;
    if (sessions < 4) return 2.0;
    return 1.0;
  }

  /// Rule table — one stat drives one parameter nudge. All nudges go through
  /// [nudgeGuarded] (allow-list + inner band); applied deltas are recorded
  /// into [nudges]/[rules] for the regret brake. Rules present in [pauses]
  /// with a positive count are skipped this session.
  ///
  /// [stepScale] multiplies every delta — see [stepScaleForSessions]. Applied
  /// inside [apply] rather than at each call site so no rule can be forgotten.
  static void _applyRules(
    _LearnerStats s,
    Map<String, int> pauses,
    Map<String, double> nudges,
    Set<String> rules, {
    double stepScale = 1.0,
  }) {
    bool paused(String r) => (pauses[r] ?? 0) > 0;
    void apply(String rule, DspParam p, double delta) {
      final applied = nudgeGuarded(p, delta * stepScale);
      if (applied != 0.0) {
        nudges[p.key] = (nudges[p.key] ?? 0.0) + applied;
        rules.add(rule);
      }
    }

    final legacyOff = DspParams.learnLegacyRulesOff.value >= 0.5;
    if (!legacyOff) {
      // Rule 1 — freeze_pct too high: the screen sat still while music played
      // (isBeat_pct also > 0.05). Most likely the native OSF threshold is too
      // strict for this device/microphone; relax it.
      if (!paused('r1') && s.freezePct > 0.15 && s.isBeatPct > 0.05) {
        apply('r1', DspParams.nativeOsfBeatThresh, -_stepOsf);
        apply('r1', DspParams.seStrongOsf, -_stepStrongOsf);
      }
      // Rule 2 — searching_pct too high: the PLL never locks. Loosen the
      // bass veto so more onsets survive into the beat detector.
      if (!paused('r2') && s.searchingPct > 0.35) {
        apply('r2', DspParams.nativeBassVetoMin, -_stepBassVeto);
      }
      // Rule 3 — swap_rate way too high (flicker risk): tighten the strong-
      // beat threshold so the force-swap path fires less often.
      if (!paused('r3') && s.swapRateHz > 4.5) {
        apply('r3', DspParams.seStrongOsf, _stepStrongOsf);
        apply('r3', DspParams.nativeOsfBeatThresh, _stepOsf);
      }
      // Rule 4 — kick_refractories dominate real swaps (> 0.6): reverb-heavy
      // room, lengthen the shared refractory a bit.
      if (!paused('r4') && s.kickRefractoryRatio > 0.6) {
        apply('r4', DspParams.nativeRefractoryPct, _stepRefractory);
      }
      // Rule 5 — almost zero force-swaps despite strong beats (isBeat_pct
      // reasonable): tighten strong thresholds so we do not under-deliver
      // the "guaranteed visual on strong kick" promise.
      if (!paused('r5') &&
          s.forceSwapRatio < 0.02 &&
          s.isBeatPct > 0.08 &&
          s.swapRateHz < 2.0) {
        apply('r5', DspParams.seStrongConf, -0.02);
        apply('r5', DspParams.seStrongSubBass, -0.02);
      }
    }
    // Rule 6 — converge systemLatencyMs to the measured average.
    // We require at least 60 samples (~ 1 minute of active music) so the
    // estimate is stable before nudging. Use a slow exponential blend
    // (8% per session) so a single outlier session cannot move the value
    // far; over ~5 sessions the learner tracks any real device drift.
    if (!paused('r6') &&
        s.latencySamples >= 60 &&
        s.avgLatencyMs > 1 &&
        s.avgLatencyMs < 200) {
      final current = DspParams.systemLatencyMs.value;
      final target = s.avgLatencyMs;
      final blended = current * 0.92 + target * 0.08;
      // Guarded delta rather than absolute set, so repeated bounds-hits
      // still produce consistent behaviour (inner band caps the excursion).
      apply('r6', DspParams.systemLatencyMs, blended - current);
    }
    // Rule 7 — persist converged AdaptiveFireLead into se_fire_lead_ms so the
    // device warm-starts on the beat on its next session (dark-launched via
    // learn_lead_enabled). Requires >= 60 converged samples and a finite target
    // in [10, 120] ms; blends 20% per session (scaled by stepScale on cold
    // devices, clamped to inner band by nudgeGuarded, guarded by regret brake).
    if (DspParams.learnLeadEnabled.value >= 0.5 &&
        !paused('r7') &&
        s.fireLeadSamples >= 60 &&
        s.avgFireLeadMs.isFinite &&
        s.avgFireLeadMs >= 10.0 &&
        s.avgFireLeadMs <= 120.0) {
      final current = DspParams.seFireLeadMs.value;
      final delta = (s.avgFireLeadMs - current) * 0.20;
      apply('r7', DspParams.seFireLeadMs, delta);
    }
    // Clamp side-effect: force all values through their bounds exactly once
    // here so the persisted map is already sanitised (easier to inspect).
    for (final p in DspParams.registry) {
      // Calling setOverride(value) is a no-op if unchanged but re-clamps
      // the stored override — cheap insurance.
      if (p.value != p.defaultValue) {
        p.setOverride(p.value);
      }
    }
    // Defensive: protect against NaN from any downstream bug.
    for (final p in DspParams.registry) {
      if (p.value.isNaN || !p.value.isFinite) p.resetOverride();
    }
  }
}

class _LearnerStats {
  final int totalFrames;
  final double freezePct;
  final double searchingPct;
  final double isBeatPct;
  final double swapRateHz;
  final double forceSwapRatio;
  final double kickRefractoryRatio;
  final double avgLatencyMs;
  final int latencySamples;
  final double avgFireLeadMs;
  final int fireLeadSamples;

  const _LearnerStats({
    required this.totalFrames,
    required this.freezePct,
    required this.searchingPct,
    required this.isBeatPct,
    required this.swapRateHz,
    required this.forceSwapRatio,
    required this.kickRefractoryRatio,
    required this.avgLatencyMs,
    required this.latencySamples,
    required this.avgFireLeadMs,
    required this.fireLeadSamples,
  });
}

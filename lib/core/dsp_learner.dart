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

  /// Primary entrypoint — hooked into [BetaTelemetryService.onSessionEnd].
  /// [snapshots] is a list of 2-second window maps as produced by the
  /// telemetry service (see [BetaTelemetryService._flushWindow]).
  static Future<void> consume(List<Map<String, dynamic>> snapshots) async {
    if (snapshots.isEmpty) return;

    final stats = _aggregate(snapshots);
    if (stats.totalFrames < _minFramesForLearning) return;

    _applyRules(stats);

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
      'session_count':
          ((await DeviceParamStore.loadStats())['session_count'] as int? ?? 0) + 1,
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
    }

    final n = snapshots.length;
    final approxDurationS = (n * 2).toDouble(); // 2 s per window
    final approxFrames = (approxDurationS * 60).toInt();
    final avgLatencyMs = latTotalSamples > 0
        ? latWeightedSum / latTotalSamples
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
    );
  }

  /// Rule table — one stat drives one parameter nudge. The rules are
  /// intentionally conservative and use [DspParam.nudge] which clamps to
  /// the parameter's hard bounds, so we cannot end up in an unusable state.
  static void _applyRules(_LearnerStats s) {
    // Rule 1 — freeze_pct too high: the screen sat still while music played
    // (isBeat_pct also > 0.05). Most likely the native OSF threshold is too
    // strict for this device/microphone; relax it.
    if (s.freezePct > 0.15 && s.isBeatPct > 0.05) {
      DspParams.nativeOsfBeatThresh.nudge(-_stepOsf);
      DspParams.seStrongOsf.nudge(-_stepStrongOsf);
    }
    // Rule 2 — searching_pct too high: the PLL never locks. Loosen the
    // bass veto so more onsets survive into the beat detector.
    if (s.searchingPct > 0.35) {
      DspParams.nativeBassVetoMin.nudge(-_stepBassVeto);
    }
    // Rule 3 — swap_rate way too high (flicker risk): tighten the strong-
    // beat threshold so the force-swap path fires less often.
    if (s.swapRateHz > 4.5) {
      DspParams.seStrongOsf.nudge(_stepStrongOsf);
      DspParams.nativeOsfBeatThresh.nudge(_stepOsf);
    }
    // Rule 4 — kick_refractories dominate real swaps (> 0.6): reverb-heavy
    // room, lengthen the shared refractory a bit.
    if (s.kickRefractoryRatio > 0.6) {
      DspParams.nativeRefractoryPct.nudge(_stepRefractory);
    }
    // Rule 5 — almost zero force-swaps despite strong beats (isBeat_pct
    // reasonable): tighten strong thresholds so we do not under-deliver
    // the "guaranteed visual on strong kick" promise.
    if (s.forceSwapRatio < 0.02 && s.isBeatPct > 0.08 && s.swapRateHz < 2.0) {
      DspParams.seStrongConf.nudge(-0.02);
      DspParams.seStrongSubBass.nudge(-0.02);
    }
    // Rule 6 — converge systemLatencyMs to the measured average.
    // We require at least 60 samples (~ 1 minute of active music) so the
    // estimate is stable before nudging. Use a slow exponential blend
    // (8% per session) so a single outlier session cannot move the value
    // far; over ~5 sessions the learner tracks any real device drift.
    if (s.latencySamples >= 60 && s.avgLatencyMs > 1 && s.avgLatencyMs < 200) {
      final current = DspParams.systemLatencyMs.value;
      final target = s.avgLatencyMs;
      final blended = current * 0.92 + target * 0.08;
      // nudge() clamps to [min,max]; we compute delta rather than setting
      // absolute so repeated bounds-hits still produce consistent behaviour.
      DspParams.systemLatencyMs.nudge(blended - current);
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
  });
}

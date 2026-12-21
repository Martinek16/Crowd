/// Closed-loop anticipation: adapts the unified chain's fire lead from the
/// measured grid-vs-music offset ('goff') so every session/device converges
/// on the same perceived beat alignment instead of relying on a hand-tuned
/// remote value.
///
/// Sign convention (matches the goff telemetry): a goff sample is POSITIVE
/// when the musical onset arrives BEFORE the next grid beat (grid late vs
/// music) and NEGATIVE when the grid runs early. The chain fires `lead` ms
/// before the grid beat, so the fire lands `lead - goff` ms before the onset.
/// We want that distance to equal [targetTotalEarlyMs] (validated on device
/// 2026-07-03: goff ≈ −44 with lead 40 → total ≈ 84 ms early reads on-beat
/// after the ~70–100 ms mic→pixel pipeline), hence:
///
///   lead = targetTotalEarlyMs + emaGoff, clamped to [minLeadMs, maxLeadMs]
///   (negative lead = fire after the grid beat, for grids that anchor early).
library;

/// Group-mode shared fire lead (gs_shared_lead_enabled, dark-launched
/// 2026-07-27).
///
/// Every phone runs its own AdaptiveFireLead closed loop, so in a group the
/// members converge on *different* leads (−80..+120 ms range observed across
/// devices) and fire at visibly different instants even though SP2 already
/// gives them one shared beat grid. The host's lead is the group's reference:
/// clients adopt it, but only within [maxDeviationMs] of their own measured
/// lead so a device with genuinely different mic→pixel latency is not dragged
/// off its own physical reality.
///
/// Returns [localLeadMs] unchanged when there is no host lead (solo mode, old
/// host build, non-Swap host effect) — that is the bit-exact legacy path.
/// Pure.
double sharedFireLead({
  required double localLeadMs,
  required double? hostLeadMs,
  double maxDeviationMs = 30.0,
}) {
  if (hostLeadMs == null || !hostLeadMs.isFinite) return localLeadMs;
  final lo = localLeadMs - maxDeviationMs;
  final hi = localLeadMs + maxDeviationMs;
  return hostLeadMs.clamp(lo, hi);
}

class AdaptiveFireLead {
  AdaptiveFireLead({
    this.targetTotalEarlyMs = 85.0,
    this.emaAlpha = 0.04,
    this.deadbandMs = 12.0,
    this.maxLeadMs = 120.0,
    this.minLeadMs = -80.0,
    this.minSamples = 8,
  });

  /// Desired fire-before-onset distance (ms). Remote-tunable.
  double targetTotalEarlyMs;

  /// Per-sample EMA smoothing — one sample per gated-onset rising edge while
  /// locked (~one per beat), so 0.04 converges over ~25–50 beats.
  final double emaAlpha;

  /// The emitted lead only moves when the raw target drifts more than this
  /// from the last emitted value — kills frame-to-frame micro-jitter.
  final double deadbandMs;

  /// Hard ceiling, mirrors the se_fire_lead_ms remote clamp.
  final double maxLeadMs;

  /// Hard floor — NEGATIVE lead fires AFTER the grid beat. Needed on slow /
  /// soft-attack music where the grid anchors well before the perceived beat
  /// (session ce25d0f3: goff pinned at −160 ms; a [0..] clamp saturated and
  /// left every fire ~160 ms early no matter what the loop measured).
  ///
  /// **The other end of that trade, measured 2026-09-19.** With no positive
  /// floor the loop may cancel the whole mic-to-photon compensation and keep
  /// going: session b9cb988c ran a lead of 6.3–41.5 ms for its entire length
  /// (mean 38.1, all 18 locked windows under 45 ms) and produced the worst
  /// phase in the dataset — 23.4 % before the beat against 67.7 % after, where
  /// the fleet median is ≈60/25. One session in fifteen, and it is the owner's
  /// complaint in its purest form. `cap_lat` is 19–20 ms and is compensated
  /// nowhere (`se_lat_cal_enabled` = 0), so a floor at ~20 ms is the lowest
  /// defensible value — but it is a genuine trade against ce25d0f3 above, not
  /// a free guard, and the two sessions want opposite signs. Mutable so the
  /// row decides; `afl_min_lead_ms`, default unchanged at −80.
  double minLeadMs;

  /// Until this many samples have arrived the base lead is returned
  /// unchanged (a couple of early outliers must not steer the visual).
  final int minSamples;

  /// Beat-relative acceptance window for goff samples (`afl_window_frac`,
  /// dark launch). 0 = legacy: the only filter is the fixed ±400 ms in
  /// [addSample].
  ///
  /// ±400 ms is wider than half a beat below 75 BPM and wider than a quarter
  /// beat below 150, so at the tempi this material actually runs it accepts
  /// samples that belong to the OFF-beat, not to the beat. When the grid sits
  /// an octave low the onsets then arrive in two humps — one at the grid beat,
  /// one half a beat away — and an EMA of both settles in the VALLEY between
  /// them, i.e. at a lead that is wrong for every onset. Measured in session
  /// 653d8e0c: goff_sd 190-210 ms against a 645 ms beat while the emitted lead
  /// swung 47 -> 120 -> 49 ms within a minute, and the swap-phase histogram
  /// wandered from "before the beat" to mid-beat and back.
  ///
  /// A sample further than a quarter beat from the grid is closer to the
  /// mid-point than to the beat, so it is evidence about a different onset
  /// rather than about alignment. Rejecting it lets the EMA track the dominant
  /// hump instead of averaging across both.
  double sampleWindowFrac = 0.0;

  /// Long-run smoothing once the loop has converged (`afl_slow_alpha`, dark
  /// launch, 0 = off/legacy: [emaAlpha] forever).
  ///
  /// `goff` is sampled at the onset THRESHOLD crossing, so it moves with the
  /// detector's adaptive threshold as well as with the grid. Measured in
  /// session d02e5897 (1.4.7, 587 s): corr(goff, avg_thresh) = −0.630 while
  /// corr(goff, avg_rms) = −0.094, and the threshold itself ranged 0.29–0.55.
  /// At alpha 0.04 (~25 beats) that artefact passes straight through: the
  /// emitted lead swung 11.3–85.1 ms inside the one session, corr(lead,
  /// avg_thresh) = −0.534. A 74 ms swing is what "sometimes early, sometimes
  /// late" looks like on the phone.
  ///
  /// After [_slowAfterSamples] the loop has already found the device's real
  /// alignment, so the only thing left to track is genuine drift, which is far
  /// slower than the threshold's excursions. Averaging over minutes instead of
  /// beats keeps the loop adaptive while the artefact cancels out.
  double slowAlpha = 0.0;

  /// Commit-lag leg (`afl_lag_enabled`, dark launch).
  ///
  /// [addSample] closes the loop on where the GRID sits versus the music, but
  /// it cannot see where the SWAP actually lands: the chain decides one frame
  /// and the colour commits some milliseconds later (frame quantisation plus
  /// the work between decision and commit). Measured on 1.4.4/1.4.5 sessions
  /// c3a1eaf6 and c4475cd5: with goff ≈ −30 ms the loop asks for a ~60 ms lead,
  /// yet swap_quality reports off_mean −32 / −38 ms — about half the lead is
  /// eaten before the commit, so the colour reads behind the beat (ontime only
  /// 2.5–7 %, 26 % of swaps land >30 ms late).
  ///
  /// The lag is invariant to the lead — raising the lead moves the commit
  /// earlier by the same amount — so adding it back is a stable feed-forward
  /// correction, not a second feedback loop that could run away.
  bool lagEnabled = false;

  /// Ceiling on the correction. A lag larger than this is a scheduling
  /// pathology, not pipeline delay, and must not drag the visual forward.
  double maxLagMs = 60.0;

  double? _emaGoff;
  int _sampleCount = 0;
  double? _heldLeadMs;
  double? _emaLagMs;
  int _lagSampleCount = 0;

  /// Current smoothed grid offset (ms), null until the first sample.
  double? get emaGoff => _emaGoff;

  int get sampleCount => _sampleCount;

  /// True once enough goff samples have arrived for the adaptive lead estimate
  /// to replace the static base lead.
  bool get isConverged => _emaGoff != null && _sampleCount >= minSamples;

  /// Ingest one goff sample (ms). Samples beyond ±400 ms are discarded —
  /// at any plausible tempo that is more than half a beat and means an
  /// octave/phase glitch, not a stable alignment signal. When
  /// [sampleWindowFrac] is set and [beatMs] is known, the tighter
  /// beat-relative window applies on top.
  void addSample(double goffMs, {double beatMs = 0}) {
    if (!goffMs.isFinite || goffMs.abs() > 400.0) return;
    if (sampleWindowFrac > 0 &&
        beatMs > 0 &&
        goffMs.abs() > beatMs * sampleWindowFrac) {
      return;
    }
    final ema = _emaGoff;
    final alpha = (slowAlpha > 0 && _sampleCount >= _slowAfterSamples)
        ? slowAlpha
        : emaAlpha;
    _emaGoff = ema == null ? goffMs : ema + (goffMs - ema) * alpha;
    _sampleCount++;
  }

  int get _slowAfterSamples => minSamples * 4;

  /// Current smoothed commit lag (ms), null until the first lag sample.
  double? get emaLagMs => _emaLagMs;

  /// Ingest one commit-lag sample: how much later than scheduled the swap
  /// actually committed (`swapOffsetMs + leadUsedMs`, positive = late).
  /// No-op while [lagEnabled] is false. Samples beyond ±150 ms are a missed
  /// schedule, not pipeline delay, and are discarded.
  void addLagSample(double lagMs) {
    if (!lagEnabled || !lagMs.isFinite || lagMs.abs() > 150.0) return;
    final ema = _emaLagMs;
    _emaLagMs = ema == null ? lagMs : ema + (lagMs - ema) * emaAlpha;
    _lagSampleCount++;
  }

  /// The lead the chain should use right now. Falls back to [baseLeadMs]
  /// until enough samples have arrived.
  double effectiveLead(double baseLeadMs) {
    final ema = _emaGoff;
    if (ema == null || _sampleCount < minSamples) return baseLeadMs;
    // Only ever ADD back eaten lead: a negative lag would mean the commit beat
    // its own schedule, which is not physical and must not shorten the lead.
    final lag = (lagEnabled && _lagSampleCount >= minSamples)
        ? (_emaLagMs ?? 0.0).clamp(0.0, maxLagMs)
        : 0.0;
    final raw = (targetTotalEarlyMs + ema + lag).clamp(minLeadMs, maxLeadMs);
    final held = _heldLeadMs;
    if (held == null || (raw - held).abs() > deadbandMs) {
      _heldLeadMs = raw;
      return raw;
    }
    return held;
  }

  void reset() {
    _emaGoff = null;
    _sampleCount = 0;
    _heldLeadMs = null;
    _emaLagMs = null;
    _lagSampleCount = 0;
  }
}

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
  final double minLeadMs;

  /// Until this many samples have arrived the base lead is returned
  /// unchanged (a couple of early outliers must not steer the visual).
  final int minSamples;

  double? _emaGoff;
  int _sampleCount = 0;
  double? _heldLeadMs;

  /// Current smoothed grid offset (ms), null until the first sample.
  double? get emaGoff => _emaGoff;

  int get sampleCount => _sampleCount;

  /// Ingest one goff sample (ms). Samples beyond ±400 ms are discarded —
  /// at any plausible tempo that is more than half a beat and means an
  /// octave/phase glitch, not a stable alignment signal.
  void addSample(double goffMs) {
    if (!goffMs.isFinite || goffMs.abs() > 400.0) return;
    final ema = _emaGoff;
    _emaGoff = ema == null ? goffMs : ema + (goffMs - ema) * emaAlpha;
    _sampleCount++;
  }

  /// The lead the chain should use right now. Falls back to [baseLeadMs]
  /// until enough samples have arrived.
  double effectiveLead(double baseLeadMs) {
    final ema = _emaGoff;
    if (ema == null || _sampleCount < minSamples) return baseLeadMs;
    final raw = (targetTotalEarlyMs + ema).clamp(minLeadMs, maxLeadMs);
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
  }
}

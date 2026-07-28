/// No-sub-bass mode (nsb_*) — kick evidence reweighting for small speakers.
///
/// Motivation: speakers with no output below ~80–100 Hz leave bands[0]
/// (20–60 Hz) empty. The spectral kick classifier computes
/// bassRatio = (bands[0]+bands[1]) / total, so on such devices the ratio
/// pins low and spectralKickWeight sits at its 0.45 floor for the whole
/// session — the locked-state phase corrector is permanently weakened and
/// goff drifts. The sub-bass ratio EMA compensation existed only in the
/// PulseDetector weights (wSub boost); the BeatClock inputs had none.
///
/// This module blends the kick evidence toward what small speakers actually
/// carry: the 60–250 Hz band (kick fundamental) doubled to stand in for the
/// missing sub-bass, plus a small spectral-flux term (the transient edge).
/// The blend factor k = nsb_blend · deficit is CONTINUOUS in the measured
/// sub-bass deficit — same no-flip philosophy as the existing wSub boost —
/// so a device hovering at the healthy baseline cannot oscillate between
/// two behaviours. k = 0 (healthy device, or flag off) is bit-exact legacy.
///
/// The same k also blends BeatClock's downbeatAccent source from bands[0]
/// toward bands[1], so downbeat anchoring keeps working without sub-bass.
///
/// Dark-launched: AudioAnalyzer computes k only when `nsb_enabled=1`.
/// A/B expectation: goff variance on low sub-bass-ratio devices drops;
/// on-beat % on them rises.
library;

/// Continuous sub-bass deficit 0..1: 0 at/above the healthy baseline,
/// 1 when the device has no sub-bass at all. Pure.
double nsbDeficit({
  required double ratioEma,
  required double healthyBaseline,
}) {
  if (healthyBaseline <= 0) return 0.0;
  return ((healthyBaseline - ratioEma) / healthyBaseline).clamp(0.0, 1.0);
}

/// Effective bass ratio for the spectral kick classifier. [legacyRatio] is
/// (bands[0]+bands[1])/total; the alternative evidence doubles [band1] (kick
/// fundamental standing in for the missing sub-bass) and adds a small
/// spectral-flux term. Blended by [k]; k <= 0 returns [legacyRatio]
/// unchanged (bit-exact legacy). Pure.
double nsbKickBassRatio({
  required double legacyRatio,
  required double band1,
  required double totalE,
  required double flux,
  required double k,
}) {
  if (k <= 0 || totalE <= 0) return legacyRatio;
  final alt = ((band1 * 2.0) / totalE + flux.clamp(0.0, 1.0) * 0.10)
      .clamp(0.0, 1.0);
  return legacyRatio + (alt - legacyRatio) * k.clamp(0.0, 1.0);
}

/// Downbeat-accent source blend: bands[0] at k=0 (legacy), bands[1] at k=1.
/// Pure.
double nsbDownbeatAccent({
  required double band0,
  required double band1,
  required double k,
}) {
  if (k <= 0) return band0;
  return band0 + (band1 - band0) * k.clamp(0.0, 1.0);
}

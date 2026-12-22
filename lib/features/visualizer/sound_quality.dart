/// Coaching tier for the in-session sound-quality icon.
///
/// The icon summarises "how good is the audio the DSP is working with right
/// now" into three states the user can act on: [good] (loud + confident beat),
/// [mid] (usable but marginal), [bad] (too quiet / no beat lock — move closer
/// or turn it up). The tier is a pure function of one normalised 0..1 quality
/// value so it can be unit-tested offline with no device, mic, or Flutter.
enum SoundQualityTier { bad, mid, good }

/// Classify a normalised quality value [q] (0..1) into a [SoundQualityTier].
///
/// [good] is the lower bound of the good tier, [bad] the upper bound of the bad
/// tier; anything in `[bad, good)` is [SoundQualityTier.mid]. Callers must pass
/// `bad < good` (the remote-config path clamps and enforces this); if they are
/// equal or inverted the middle tier collapses and values split at [good].
SoundQualityTier soundQualityTier(
  double q, {
  double good = 0.6,
  double bad = 0.3,
}) {
  if (q >= good) return SoundQualityTier.good;
  if (q < bad) return SoundQualityTier.bad;
  return SoundQualityTier.mid;
}

/// Fold onset loudness [rmsEma] into a base quality [base] (clarity for
/// host/solo, the host's beat confidence for a client).
///
/// Tempo lock — and therefore clarity / bpmConfidence — can stay pinned high
/// while the onset signal is too weak to keep the swap engine firing: the show
/// visually freezes (weakDrought) even though "confidence" still looks great.
/// Field test (session d084ef04, 50 % volume @ 2 m): rms ~0.03–0.07, tempo
/// locked, yet triggers-per-window collapsed and effects stopped moving. A
/// clarity-only icon would wrongly report "good" there. This ramps the verdict
/// down as loudness approaches the level where triggers starve, so the coaching
/// icon reflects liveliness, not just tempo certainty.
///
/// [rmsLow] is where health hits 0 (below it the engine starves); [rmsHigh] is
/// where health saturates to 1. A degenerate range (`rmsHigh <= rmsLow`)
/// disables the loudness fold and returns [base] unchanged.
///
/// Defaults are the measured starvation knee over 54 302 telemetry windows
/// (2026-07-26, `beta_dsp_log`), not the original hand-picked 0.04/0.09 —
/// those pre-dated the silence-gate drop to 0.002 and read "bad" for sessions
/// that were locking at 95 %:
///   rms 0.0057 → 50 % dead windows · 0.0090 → 35 % · 0.0141 → 7 %
///   rms 0.0178 →  4 % dead windows · 0.0283 →  2 % · 0.0563 → 0.7 %
/// Above ~0.018 swap density is flat (2.4 → 3.1 per 2 s), so saturating there
/// rather than at 0.05 stops the icon under-reporting a healthy show.
double soundQuality(
  double base,
  double rmsEma, {
  double rmsLow = 0.009,
  double rmsHigh = 0.018,
}) {
  final b = base.clamp(0.0, 1.0);
  if (rmsHigh <= rmsLow) return b.toDouble();
  final health = ((rmsEma - rmsLow) / (rmsHigh - rmsLow)).clamp(0.0, 1.0);
  return b * health;
}

/// Mic bars (0..3) from the smoothed local-mic RMS, calibrated to the measured
/// point where the swap engine starves (see [soundQuality]): 3 strong,
/// 2 usable, 1 marginal, 0 no usable signal.
int micBars(double rmsEma) {
  if (rmsEma >= 0.018) return 3;
  if (rmsEma >= 0.0127) return 2;
  if (rmsEma >= 0.009) return 1;
  return 0;
}

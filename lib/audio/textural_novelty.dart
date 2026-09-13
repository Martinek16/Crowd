/// Beat-less effect timing via a streaming, causal Foote-style novelty.
///
/// When the tempo path is NOT authoritative (BeatClock searching, but audio
/// present — ambient / drone / slow acoustic), there is no grid to swap on.
/// Today that regime falls to arbitrary freeze-escape timers. This module
/// derives *segment length* from **timbral change** instead: it watches a
/// short ring of feature vectors and emits a boundary when the recent texture
/// diverges from the preceding texture — the live analogue of Foote's
/// self-similarity-matrix novelty (checkerboard kernel reduced to its two
/// diagonal blocks, so it stays O(N) and causal).
///
/// Reliability comes from the *bounds*, not the detector: a min-hold floors
/// the segment length (no strobing on a noisy novelty), a max-hold forces a
/// gentle change so the visual never freezes, and a hard anti-strobe gap caps
/// the rate (WCAG 2.3.1 < 3 Hz).
///
/// Pure top-level helpers are exposed for unit testing; [TexturalNovelty]
/// holds the small per-session state and delegates every decision to them.
///
/// See docs/specs/plans/2026-06-29-textural-novelty-cadence-plan.md.
library;

import 'dart:math' as math;

/// Per-frame decision for the textural (beat-less) swap path.
enum TexturalDecision {
  /// A timbral boundary (or the max-hold) is due → the visual SHOULD swap.
  fire,

  /// Texture is stable / within a hold window → keep the current visual.
  hold,
}

/// Outcome of one [TexturalNovelty.step].
class TexturalResult {
  final TexturalDecision decision;

  /// Smoothed novelty this frame (0 = identical texture, 1 = orthogonal).
  final double novelty;

  /// Adaptive threshold used this frame — telemetry / debugging.
  final double threshold;

  /// True when a [TexturalDecision.fire] was forced by the max-hold ceiling
  /// (a blind anti-freeze timeout) rather than a real timbral boundary. Lets
  /// telemetry separate "textural found a segment edge" (the win) from "nothing
  /// changed, so we swapped anyway" (no better than the old timer). Always
  /// false for a hold.
  final bool maxHoldForced;

  const TexturalResult(
    this.decision,
    this.novelty,
    this.threshold, {
    this.maxHoldForced = false,
  });
}

/// Build the 7-dim timbral feature vector from the analyzer's per-frame
/// fields: the 6 energy bands plus the spectral centroid (brightness). These
/// describe spectral *shape*, which is what changes at a section boundary.
/// Onset-y signals (spectralFlux / nativeOsf) are intentionally excluded —
/// they are noisy and belong to the beat path, not the texture path.
///
/// `null`/NaN centroid → 0.5 (neutral brightness); short/NaN bands → 0.
/// All components are clamped to [0, 1]. Pure.
List<double> texturalFeatureVector(
  List<double> bands,
  double? spectralCentroid,
) {
  final v = List<double>.filled(7, 0.0);
  for (int i = 0; i < 6; i++) {
    final b = i < bands.length ? bands[i] : 0.0;
    v[i] = b.isNaN ? 0.0 : b.clamp(0.0, 1.0).toDouble();
  }
  final c = spectralCentroid;
  v[6] = (c == null || c.isNaN) ? 0.5 : c.clamp(0.0, 1.0).toDouble();
  return v;
}

/// Cosine distance `1 - cos(a, b)` over the overlapping prefix. Both feature
/// vectors are non-negative, so the result lands in [0, 1]. A (near-)zero
/// vector carries no directional information → distance 0 (no novelty). Pure.
double cosineDistance(List<double> a, List<double> b) {
  final n = a.length < b.length ? a.length : b.length;
  double dot = 0.0, na = 0.0, nb = 0.0;
  for (int i = 0; i < n; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na <= 1e-9 || nb <= 1e-9) return 0.0;
  final cos = dot / (math.sqrt(na) * math.sqrt(nb));
  final d = 1.0 - cos;
  return d <= 0.0 ? 0.0 : (d >= 1.0 ? 1.0 : d);
}

/// Per-dimension mean of `ring[start..end)`. Assumes a non-empty range of
/// equal-length vectors. Pure.
List<double> meanVector(List<List<double>> ring, int start, int end) {
  final dim = ring[start].length;
  final acc = List<double>.filled(dim, 0.0);
  for (int r = start; r < end; r++) {
    final v = ring[r];
    for (int i = 0; i < dim && i < v.length; i++) {
      acc[i] += v[i];
    }
  }
  final count = end - start;
  for (int i = 0; i < dim; i++) {
    acc[i] /= count;
  }
  return acc;
}

/// Causal novelty over an ordered ring (oldest→newest): cosine distance
/// between the mean of the older half and the mean of the recent half. This
/// is Foote's checkerboard kernel collapsed to its two diagonal blocks — it
/// peaks when the texture in the recent window differs from the preceding
/// window. Pure.
double halfWindowNovelty(List<List<double>> ring) {
  final n = ring.length;
  if (n < 2) return 0.0;
  final mid = n ~/ 2;
  final older = meanVector(ring, 0, mid);
  final recent = meanVector(ring, mid, n);
  return cosineDistance(older, recent);
}

/// Robust adaptive threshold = median + k·MAD over recent novelty values.
/// Median + MAD (median absolute deviation) ignores the boundary spike
/// itself, so a single peak does not raise its own bar. Returns a large
/// value when there are too few samples to be meaningful. Pure.
double adaptiveThreshold(List<double> values, double k) {
  final n = values.length;
  if (n == 0) return 1.0;
  final med = _median(values);
  final dev = List<double>.generate(n, (i) => (values[i] - med).abs());
  final mad = _median(dev);
  return med + k * mad;
}

double _median(List<double> values) {
  final sorted = List<double>.of(values)..sort();
  final n = sorted.length;
  if (n == 0) return 0.0;
  final mid = n ~/ 2;
  if (n.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2.0;
}

/// Stateful coordinator: one [step] per analyzed-audio frame yields one
/// [TexturalResult]. The caller is responsible for the *regime* gate — only
/// drive this when the beat path is not authoritative (`!locked`). Silence is
/// handled here (state clears, never fires).
class TexturalNovelty {
  /// Number of feature frames kept — this is the segment *time scale*
  /// (larger ring → longer segments). Tunable from remote config later.
  final int ringCapacity;

  /// Frames required before novelty is computed at all (warm-up).
  final int minFramesForNovelty;

  /// EMA smoothing factor for the novelty curve (higher = snappier).
  final double emaAlpha;

  /// Trailing novelty samples kept for the adaptive threshold.
  final int noveltyWindowCapacity;

  /// Threshold samples required before a *boundary* may fire (warm-up).
  final int minNoveltyWindow;

  /// k in `median + k·MAD` — higher = fewer, stronger boundaries.
  final double peakK;

  /// Segment floor: no boundary may swap sooner than this since the last.
  final double minHoldMs;

  /// Shorter floor for the FIRST boundary after regime entry. The full
  /// [minHoldMs] measured from the last beat-path swap would read as a
  /// multi-second freeze right when this path takes over (the beat path swaps
  /// every beat, so "since last swap" is near zero at takeover); a real
  /// timbral boundary may therefore fire sooner — once — before the normal
  /// floor applies again.
  final double takeoverHoldMs;

  /// Segment ceiling: force a gentle change after this long with no boundary
  /// so the visual never freezes.
  final double maxHoldMs;

  /// Hard anti-strobe / double-fire floor (WCAG 2.3.1 < 3 Hz → ≥ 250 ms).
  final double absoluteMinGapMs;

  TexturalNovelty({
    this.ringCapacity = 64,
    this.minFramesForNovelty = 8,
    this.emaAlpha = 0.2,
    this.noveltyWindowCapacity = 128,
    this.minNoveltyWindow = 16,
    this.peakK = 2.0,
    this.minHoldMs = 6000,
    this.takeoverHoldMs = 2000,
    this.maxHoldMs = 24000,
    // 334 ms = 3 Hz (WCAG 2.3.1). Raised from 250 on 2026-09-13; see the ΔL
    // table in visualizer_effects.dart `_absoluteMinSwapGapMs`.
    this.absoluteMinGapMs = 334,
  });

  final List<List<double>> _ring = <List<double>>[];
  final List<double> _noveltyWindow = <double>[];
  double _emaNovelty = 0.0;
  bool _emaInit = false;
  // Rising-edge latch: a boundary fires once when novelty crosses the
  // threshold, then disarms until novelty settles back below it. Without this
  // a single transition (whose novelty stays elevated while the ring flushes)
  // would re-fire every min-hold instead of once.
  bool _armed = true;
  // -1 until the first non-silent frame; then the timestamp from which the
  // min/max-hold windows are measured (re-armed on every fire and on silence).
  double _lastFireMs = -1;
  // False until this path has emitted its own first fire since regime entry —
  // that first fire may use the shorter [takeoverHoldMs] floor.
  bool _firedSinceEntry = false;

  /// Smoothed novelty as of the last frame — telemetry / debug overlay.
  double get novelty => _emaNovelty;

  /// True until the hold clock has been armed (fresh after reset / regime
  /// entry) — lets the caller seed it from the last actual visual swap.
  bool get isFresh => _lastFireMs < 0;

  /// Seed the hold clock from a swap committed OUTSIDE this path (the last
  /// beat-path swap before takeover, or the global watchdog), so the hold
  /// windows measure from the last actual visual change instead of from
  /// regime entry. Also makes regime flapping harmless: re-entry inherits the
  /// real swap clock rather than restarting the hold from zero.
  void notePriorFire(double ms) => _lastFireMs = ms;

  /// Clear all state — call on regime change / session reset.
  void reset() {
    _ring.clear();
    _noveltyWindow.clear();
    _emaNovelty = 0.0;
    _emaInit = false;
    _armed = true;
    _lastFireMs = -1;
    _firedSinceEntry = false;
  }

  /// Decide whether to show a textural boundary this frame.
  ///
  /// [bands] / [spectralCentroid] come straight from `AudioFeatures`.
  /// [isSilent] short-circuits to hold and clears state (no metronoming a
  /// quiet passage; fresh comparison when audio returns).
  TexturalResult step({
    required List<double> bands,
    required double? spectralCentroid,
    required double nowMs,
    required bool isSilent,
  }) {
    if (isSilent) {
      reset();
      return const TexturalResult(TexturalDecision.hold, 0.0, 0.0);
    }

    // Arm the hold windows at regime entry so we do not swap on the very frame
    // we start driving (the current visual was just chosen by the beat path).
    if (_lastFireMs < 0) _lastFireMs = nowMs;

    _ring.add(texturalFeatureVector(bands, spectralCentroid));
    if (_ring.length > ringCapacity) _ring.removeAt(0);

    double threshold = 1.0;
    bool isBoundary = false;
    if (_ring.length >= minFramesForNovelty) {
      final raw = halfWindowNovelty(_ring);
      _emaNovelty =
          _emaInit ? _emaNovelty + emaAlpha * (raw - _emaNovelty) : raw;
      _emaInit = true;
      _noveltyWindow.add(_emaNovelty);
      if (_noveltyWindow.length > noveltyWindowCapacity) {
        _noveltyWindow.removeAt(0);
      }
      if (_noveltyWindow.length >= minNoveltyWindow) {
        threshold = adaptiveThreshold(_noveltyWindow, peakK);
        isBoundary = _emaNovelty > threshold;
        // Re-arm once the texture has settled back below the bar, so the next
        // transition can fire. A latched boundary stays disarmed meanwhile.
        if (!isBoundary) _armed = true;
      }
    }

    final since = nowMs - _lastFireMs;
    // First boundary after regime entry may use the shorter takeover floor
    // (never longer than the normal one); afterwards the full min-hold rules.
    final effMinHold =
        _firedSinceEntry ? minHoldMs : math.min(minHoldMs, takeoverHoldMs);
    final holdOk = since >= effMinHold && since >= absoluteMinGapMs;

    if (isBoundary && _armed && holdOk) {
      _armed = false;
      _lastFireMs = nowMs;
      _firedSinceEntry = true;
      return TexturalResult(TexturalDecision.fire, _emaNovelty, threshold);
    }
    if (since >= maxHoldMs) {
      _lastFireMs = nowMs;
      _firedSinceEntry = true;
      return TexturalResult(
        TexturalDecision.fire,
        _emaNovelty,
        threshold,
        maxHoldForced: true,
      );
    }
    return TexturalResult(TexturalDecision.hold, _emaNovelty, threshold);
  }
}

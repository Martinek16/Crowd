/// Grid-vs-music offset measured at the ONSET PEAK instead of at the detector's
/// threshold crossing (2026-08-15).
///
/// `goff` — the number that drives AdaptiveFireLead and GridPhaseBias — has
/// been sampled on the gated-onset rising edge, i.e. the frame where the onset
/// envelope first crosses 0.5. That crossing is not a property of the music: it
/// moves with the detector threshold and with the AutoGain normalisation, so a
/// louder or sharper passage timestamps the same physical attack earlier and a
/// soft one later. Measured across sessions: corr(goff, avg_thresh) = −0.707
/// (dbe92709) and −0.630 (d02e5897) against corr(goff, avg_rms) ≈ −0.09, with
/// the emitted lead swinging 11–85 ms inside a single session and the
/// per-session mean swap offset landing anywhere between −58.5 and +16.1 ms on
/// the SAME device (1.4.7 swap_quality, 14 sessions). A constant device latency
/// cannot produce that — the measurement itself is the moving part.
///
/// The PEAK of the same envelope is threshold-free: raising the gate moves the
/// crossing but not where the attack tops out. This module watches the envelope
/// through the onset event, finds the local maximum, and reports the grid
/// distance sampled at that frame.
///
/// Frame quantisation would otherwise cap the resolution at one analyser frame
/// (~10–20 ms, and it differs per device), so the vertex of the parabola
/// through the three samples around the maximum gives the sub-frame position —
/// standard peak-picking refinement, three multiplies per onset.
///
/// Sign convention is unchanged: the module returns the corrected time to the
/// NEXT grid beat and the caller folds it into the ±half-beat `goff` exactly as
/// before.
///
/// Dark launch: [enabled] is false, [onFrame] then always returns null and the
/// caller keeps the legacy rising-edge sample.
library;

/// One analyser frame of the onset envelope, kept only long enough to test the
/// middle sample of a three-frame window for a local maximum.
class _Frame {
  const _Frame(this.v, this.toNext, this.t);
  final double v;
  final double toNext;
  final double t;
}

class OnsetPeakGoff {
  /// opg_enabled. While false the module is inert and reports nothing.
  bool enabled = false;

  /// Onset level that opens an event — matches the legacy rising-edge test.
  double edgeLevel = 0.5;

  /// A peak must arrive within this fraction of a beat after the edge. Past it
  /// the strongest frame seen so far is reported uninterpolated instead of
  /// dropping the sample: a plateau must not starve the lead loop.
  double maxLagFrac = 0.15;

  /// Two frames count as the same height inside this band. The onset fed to
  /// this module is clamped to 1.0, and at a loud venue the attack sits on that
  /// ceiling for several frames — see the plateau handling in [onFrame].
  static const double _plateauEps = 0.02;

  _Frame? _prev2;
  _Frame? _prev1;
  double _bestV = 0.0;
  // Grid distance at the first and last frame of the current maximum. They are
  // equal for a clean single-frame peak and straddle the flat top of a clipped
  // one.
  double _plFirstToNext = 0.0;
  double _plLastToNext = 0.0;
  int _plCount = 0;
  double _edgeMs = 0.0;
  bool _inEvent = false;

  /// True while an onset event is open and no peak has been reported yet.
  bool get inEvent => _inEvent;

  void reset() {
    _prev2 = null;
    _prev1 = null;
    _bestV = 0.0;
    _plFirstToNext = 0.0;
    _plLastToNext = 0.0;
    _plCount = 0;
    _edgeMs = 0.0;
    _inEvent = false;
  }

  /// Feed every analyser frame while the grid is trusted. Returns the time to
  /// the next grid beat (ms) sampled at the onset peak — once per onset event —
  /// or null on every other frame.
  double? onFrame({
    required double onset,
    required double msToNextBeat,
    required double nowMs,
    required double beatMs,
  }) {
    if (!enabled) return null;
    if (!onset.isFinite || !msToNextBeat.isFinite || beatMs <= 0) {
      reset();
      return null;
    }

    // Every frame enters the window, including the sub-threshold ones on either
    // side of the event: the attack often tops out one frame before the
    // envelope falls back under the gate, and that frame is the peak. Dropping
    // it would lose the sample the whole module exists to produce.
    final cur = _Frame(onset, msToNextBeat, nowMs);
    final p1 = _prev1;
    final p2 = _prev2;
    _prev2 = p1;
    _prev1 = cur;

    if (onset >= edgeLevel) {
      if (!_inEvent) {
        _inEvent = true;
        _edgeMs = nowMs;
      }
      if (onset > _bestV + _plateauEps) {
        // A clearly higher frame — the previous maximum was a shoulder.
        _bestV = onset;
        _plFirstToNext = msToNextBeat;
        _plLastToNext = msToNextBeat;
        _plCount = 1;
      } else if (onset >= _bestV - _plateauEps) {
        // Same height: the top is flat, so remember how far it extends.
        if (onset > _bestV) _bestV = onset;
        _plLastToNext = msToNextBeat;
        _plCount++;
      }
    }
    if (!_inEvent || _plCount == 0) return null;

    final descending = onset < _bestV - _plateauEps;
    final closed = onset < edgeLevel;
    final expired = nowMs - _edgeMs > beatMs * maxLagFrac;
    if (!descending && !closed && !expired) return null;

    // A single-frame maximum with both neighbours present carries sub-frame
    // information; a flat top does not, and its first frame is worthless — that
    // is where the clamped envelope crossed 1.0, which moves with the gain
    // exactly like the 0.5 crossing this module exists to get away from. The
    // MIDDLE of the flat top does not move, so report that.
    if (_plCount == 1 &&
        p1 != null &&
        p2 != null &&
        p1.v >= _bestV - _plateauEps &&
        p1.v > p2.v &&
        p1.v >= cur.v) {
      return _peakAt(p2, p1, cur, beatMs);
    }
    return _plateauMid(beatMs);
  }

  /// Grid distance at the centre of a flat maximum. The distance shrinks with
  /// time, so a plateau that wrapped past the beat has `last > first`; there is
  /// no meaningful midpoint then and the last frame is reported as-is.
  double _plateauMid(double beatMs) {
    final mid = _plLastToNext <= _plFirstToNext
        ? (_plFirstToNext + _plLastToNext) / 2
        : _plLastToNext;
    final out = mid.clamp(0.0, beatMs);
    reset();
    return out;
  }

  /// Sub-frame vertex of the parabola through the three samples around [mid].
  double _peakAt(_Frame before, _Frame mid, _Frame after, double beatMs) {
    final denom = before.v - 2 * mid.v + after.v;
    final dt = after.t - mid.t;
    var delta = 0.0;
    // A flat or convex triple has no vertex, and an implausible frame spacing
    // (dropped frames, a stalled isolate) would turn the correction into noise.
    if (denom < 0 && dt >= 4 && dt <= 60) {
      final d = 0.5 * (before.v - after.v) / denom;
      if (d.isFinite) delta = d.clamp(-0.5, 0.5);
    }
    // The grid distance shrinks as time advances, so a peak `delta` frames
    // later than the sampled frame sits `delta * dt` ms closer to the beat.
    final corrected = (mid.toNext - delta * dt).clamp(0.0, beatMs);
    reset();
    return corrected;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['opg_enabled'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final lag = (cfg['opg_max_lag_frac'] as num?)?.toDouble();
    if (lag != null) maxLagFrac = lag.clamp(0.02, 0.5);
  }
}

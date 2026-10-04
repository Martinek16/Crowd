import 'dart:math';

/// Beat phase from the onsets themselves, at the arbiter's tempo
/// (`bl_onset_phase`, 2026-09-26). Dark: the owner only feeds it when on.
///
/// WHY. With `aa_unified_clock` = 0 BarCadence follows the native PLL's
/// phase, and the PLL runs at the resonator bank's tempo, not the song's.
/// Field +74…+76: `nbpm`/`avg_bpm` ≈ 1 in only 4–16 % of locked/drifting
/// windows (85 vs 131, 73 vs 143, 83 vs 138). Golden with the bank on 85 while
/// the music is 128 (b1_128_openhat, t1, t2): the PLL wraps at 88–94 BPM with
/// p10/p90 intervals 555/789 ms, and its phase at the TRUE beats has a spread
/// of sd 0.25–0.29 beat — the ±0.3-beat wobble BarCadence was built to damp.
/// Where bank and song agree (c1_140, c2_174, b3_124) the same spread is 0.02.
///
/// HOW. An internal oscillator ψ advances at the arbiter tempo. Every frame
/// the half-wave rise of bands[0]+bands[1] (the anti-phase test's signal) is
/// deposited into 16 bins over ψ, linearly split between the two nearest; the
/// histogram forgets exponentially with a [memBeats]-beat time constant. Its
/// peak, refined by parabolic interpolation, is where the onsets land; the
/// published phase is ψ − peak, so 0 = the onset peak. Confidence = peak /
/// mean bin. A >3 % arbiter tempo change clears the histogram (the old peak is
/// in the old frame).
///
/// CAVEAT, measured before this was written: through the phone mic the probe's
/// thresholded bands-0+1 kick events came out phase-flat on real music
/// (project memo "probe kicks are noise"). The accumulated rise here is a
/// different statistic, but the confidence gate is what keeps it honest —
/// field telemetry (`op_c`) will say whether it ever passes.
class OnsetPhaseTracker {
  static const int bins = 16;

  /// `bl_onset_phase`: the owner feeds BarCadence from this instead of the
  /// native PLL. Off = unused.
  bool enabled = false;

  /// `bl_onset_conf_min`: the onset phase takes over at this peak/mean and
  /// hands back to the PLL below `confMin - 0.5` for 2 beats. 4, not 3: at 3
  /// golden n3_speech crossed it now and then (cadence 1.00 -> 0.98); at 4
  /// and 5 speech stays at 1.00 with identical readapt and on-beat numbers.
  double confMin = 4.0;

  /// True when [confidence] passes [confMin].
  bool get trusted => confidence >= confMin;

  /// Steering state with hysteresis: takes over at [confMin], hands back to
  /// the PLL only after [confidence] has stayed under `confMin - 0.5` for 2
  /// beats, so a short dip does not flap the phase source.
  bool get steering => _steering;
  bool _steering = false;
  double _lowBeats = 0;

  /// `bl_onset_band`: which signal feeds the histogram (house diagnosis,
  /// 2026-09-26). 0 = rise of bands[0]+bands[1]; 1 = bands[0] only;
  /// 2 = rise of b0+b1 normalised by its own ~1-beat mean; 3 = b0 + 0.5*b1.
  int bandMode = 0;
  double _eMean = 0;

  /// False = [onFrame]'s `energy` is already an onset strength or an impulse
  /// (gated OSF, native isBeat) and is deposited as is, not differenced.
  bool useRise = true;

  /// `bl_onset_mem_beats`: histogram memory in beats.
  double memBeats = 10;

  /// Beats of history before [confidence] may be trusted.
  static const double _minBeats = 4;

  final List<double> _h = List<double>.filled(bins, 0);
  double _psi = 0;
  double _refBpm = 0;
  double _prevMs = -1;
  double _prevE = -1;
  double _beatsSeen = 0;
  double _peak = 0;
  double _conf = 0;

  /// Onset-peak position in ψ (0–1).
  double get peak => _peak;

  /// Peak / mean bin, 0 until [_minBeats] of history.
  double get confidence => _beatsSeen >= _minBeats ? _conf : 0;

  /// Phase relative to the onset peak: 0 = on the onsets.
  double get phase {
    var p = (_psi - _peak) % 1.0;
    if (p < 0) p += 1.0;
    return p;
  }

  /// Histogram mass around ψ position [x] (0–1, wraps): linear interpolation
  /// plus the half-weighted neighbours one bin either side (±1/16 beat).
  /// PhaseResolver compares two such masses half a beat apart.
  double massAt(double x) {
    double at(double y) {
      var p = (y % 1.0) * bins;
      if (p < 0) p += bins;
      final i0 = p.floor() % bins;
      final f = p - p.floor();
      return _h[i0] * (1 - f) + _h[(i0 + 1) % bins] * f;
    }

    return at(x) + 0.5 * (at(x - 1 / bins) + at(x + 1 / bins));
  }

  void reset() {
    _h.fillRange(0, bins, 0);
    _psi = 0;
    _refBpm = 0;
    _prevMs = -1;
    _prevE = -1;
    _beatsSeen = 0;
    _peak = 0;
    _conf = 0;
    _steering = false;
    _lowBeats = 0;
    _eMean = 0;
  }

  /// Feed one frame from the raw bands; the signal is chosen by [bandMode].
  double onBands({
    required double nowMs,
    required double bpm,
    required List<double> bands,
  }) {
    final b0 = bands.isNotEmpty ? bands[0] : 0.0;
    final b1 = bands.length >= 2 ? bands[1] : 0.0;
    final e = switch (bandMode) {
      1 => b0,
      3 => b0 + 0.5 * b1,
      _ => b0 + b1,
    };
    return onFrame(nowMs: nowMs, bpm: bpm, energy: e);
  }

  /// Feed one frame. [energy] = bands[0] + bands[1]. Returns [phase].
  double onFrame({
    required double nowMs,
    required double bpm,
    required double energy,
  }) {
    if (!bpm.isFinite || bpm <= 0) return phase;
    if (_refBpm <= 0 || (bpm / _refBpm - 1).abs() > 0.03) {
      _h.fillRange(0, bins, 0);
      _beatsSeen = 0;
      _refBpm = bpm;
    }
    final beatMs = 60000.0 / bpm;
    final dt = _prevMs < 0 ? 0.0 : (nowMs - _prevMs).clamp(0.0, 2000.0);
    _prevMs = nowMs;
    final db = dt / beatMs;
    _psi = (_psi + db) % 1.0;
    _beatsSeen += db;

    final decay = exp(-db / memBeats);
    for (var i = 0; i < bins; i++) {
      _h[i] *= decay;
    }
    var rise = !useRise
        ? (energy.isFinite ? energy.clamp(0.0, double.infinity) : 0.0)
        : _prevE < 0 || !energy.isFinite
            ? 0.0
            : (energy - _prevE).clamp(0.0, double.infinity);
    if (energy.isFinite) {
      _prevE = energy;
      _eMean = _eMean + (1 - exp(-db)) * (energy - _eMean);
    }
    if (bandMode == 2) rise = rise / (_eMean + 1e-3);
    if (rise > 0) {
      final x = _psi * bins;
      final i0 = x.floor() % bins;
      final f = x - x.floor();
      _h[i0] += rise * (1 - f);
      _h[(i0 + 1) % bins] += rise * f;
    }

    var top = 0;
    var sum = 0.0;
    for (var i = 0; i < bins; i++) {
      sum += _h[i];
      if (_h[i] > _h[top]) top = i;
    }
    if (sum <= 1e-9) {
      _conf = 0;
      _updateSteering(db);
      return phase;
    }
    final y0 = _h[(top + bins - 1) % bins];
    final y1 = _h[top];
    final y2 = _h[(top + 1) % bins];
    final den = y0 - 2 * y1 + y2;
    final d = den.abs() > 1e-12 ? (0.5 * (y0 - y2) / den).clamp(-0.5, 0.5) : 0.0;
    var pk = ((top + d) / bins) % 1.0;
    if (pk < 0) pk += 1.0;
    _peak = pk;
    _conf = y1 / (sum / bins);
    _updateSteering(db);
    return phase;
  }

  void _updateSteering(double db) {
    final c = confidence;
    if (c >= confMin) {
      _steering = true;
      _lowBeats = 0;
    } else if (c < confMin - 0.5) {
      _lowBeats += db;
      if (_lowBeats >= 2) _steering = false;
    } else {
      _lowBeats = 0;
    }
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final bm = (cfg['bl_onset_band'] as num?)?.toDouble();
    if (bm != null) bandMode = bm.clamp(0, 3).round();
    final on = (cfg['bl_onset_phase'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final cm = (cfg['bl_onset_conf_min'] as num?)?.toDouble();
    if (cm != null) confMin = cm.clamp(1.2, 10.0);
    final m = (cfg['bl_onset_mem_beats'] as num?)?.toDouble();
    if (m != null) memBeats = m.clamp(4.0, 16.0);
  }
}

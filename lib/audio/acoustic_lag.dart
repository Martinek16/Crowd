/// Acoustic lag of a group guest behind the host (issue-106, dark
/// `alag_enabled`, measurement only — nothing visible changes).
///
/// Motivation: the planned "Prostor" effect (owner, 2026-12-11) sends a light
/// wave from the stage to the back of the crowd, and later delays each
/// guest's light by the time sound needs to reach it (~2.9 ms per metre). Both
/// need one number per guest: how much later this phone hears the beat than
/// the host does. Until 2026-12-11 guests never opened their mic, so the
/// number has never been measured; this module measures it silently so a
/// field test (2 phones at 2 m and 20 m, expected difference ≈ 52 ms) can say
/// whether it is precise enough before any effect is built on it.
///
/// Method (technical-architect review 2026-12-11):
/// - Reference: the host's next beat in HOST time = syncTick `hostTimeMs` +
///   the host's raw `msToNextBeat` (not the grid anchor: with `hgs_enabled`
///   off the anchor drifts from the music by k·Δbeat). Used only while fresh
///   ([maxRefAgeMs]) and while the host grid is not searching (locked or
///   drifting) with bpm confidence >= 0.35.
/// - Range: lags beyond ±[maxAbsBeatFrac] of a beat (≈175 ms at 120 BPM,
///   ~60 m) alias or are dropped; fine for the venues Crowd targets, and the
///   summary's `alag_drop` share rises when it happens.
/// - Sample: every rising edge of this guest's own mic onset (an adaptive
///   threshold over the raw onset strength), mapped into host time with the
///   group clock sync, minus the nearest host beat, wrapped to ±½ beat.
///   Positive = this guest hears the beat LATER than the host.
/// - Edges further than [maxAbsBeatFrac] of a beat from any host beat are
///   off-beat material (hi-hats, vocals) and are dropped; the median over the
///   last [window] samples is the estimate, the IQR its spread.
///
/// Known confounds, NOT corrected here (corrected fleet-side per phone model
/// in the webapp, CLAUDE rule 10): per-device mic input latency (10–40 ms),
/// one-way clock-sync bias (a few ms, smaller with `ts_enabled`), reverberant
/// onset smear far from the speakers. The summary therefore reports raw ms,
/// never metres.
///
/// Pure Dart, injected time, deterministic.
class AcousticLag {
  static const int maxRefAgeMs = 150;
  static const double maxAbsBeatFrac = 0.35;

  bool _enabled = false;
  int _window = 64;
  double _edgeK = 2.5;

  // Host reference.
  double? _refHostMs; // a host beat instant, host clock
  double _refBeatMs = 0;
  int _refLocalRecvMs = 0;
  bool _refLocked = false;

  // Adaptive onset-edge detector on the guest's raw onset strength.
  double _mean = 0;
  double _dev = 0;
  bool _above = false;
  int? _lastEdgeMs;
  int _frames = 0;

  final List<double> _samples = <double>[];
  int _total = 0;
  int _dropped = 0;

  bool get enabled => _enabled;
  int get sampleCount => _samples.length;

  /// Keys: `alag_enabled` (>= 0.5 on), `alag_window` (16–256),
  /// `alag_edge_k` (1.0–6.0, onset threshold in deviations above the mean).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = cfg['alag_enabled'];
    if (en is num) _enabled = en >= 0.5;
    final w = cfg['alag_window'];
    if (w is num && w.isFinite) _window = w.toInt().clamp(16, 256);
    final k = cfg['alag_edge_k'];
    if (k is num && k.isFinite) _edgeK = k.toDouble().clamp(1.0, 6.0);
  }

  /// One syncTick: the host's next beat at [hostNextBeatMs] (host clock),
  /// beat length [beatMs], received at [localRecvMs] (local clock).
  void onHostReference({
    required double hostNextBeatMs,
    required double beatMs,
    required int localRecvMs,
    required bool locked,
  }) {
    if (!_enabled) return;
    if (!(beatMs >= 200 && beatMs <= 2000) || !hostNextBeatMs.isFinite) {
      _refLocked = false;
      return;
    }
    _refHostMs = hostNextBeatMs;
    _refBeatMs = beatMs;
    _refLocalRecvMs = localRecvMs;
    _refLocked = locked;
  }

  /// One mic frame of this guest: raw [onset] strength at [localMs] (local
  /// clock), [hostMs] = the same instant in host time, or null while the
  /// clock sync is not ready. Returns the lag sample when this frame was an
  /// accepted onset edge, else null.
  double? onFrame({
    required int localMs,
    required double? hostMs,
    required double onset,
  }) {
    if (!_enabled || !onset.isFinite) return null;
    // Adaptive threshold: slow EMA of mean and absolute deviation.
    _frames++;
    const a = 0.02;
    _mean += (onset - _mean) * a;
    _dev += ((onset - _mean).abs() - _dev) * a;
    final hi = _mean + _edgeK * _dev;
    final lo = _mean + 0.5 * _edgeK * _dev;
    final rising = !_above && onset > hi && _frames > 50;
    if (_above && onset < lo) _above = false;
    if (!rising) return null;
    _above = true;
    // Refractory: one edge per ~quarter beat at most.
    final refractory = _refBeatMs > 0 ? _refBeatMs * 0.25 : 120;
    final last = _lastEdgeMs;
    if (last != null && (localMs - last).abs() < refractory) return null;
    _lastEdgeMs = localMs;

    final ref = _refHostMs;
    if (hostMs == null ||
        ref == null ||
        !_refLocked ||
        localMs - _refLocalRecvMs > maxRefAgeMs ||
        localMs < _refLocalRecvMs - maxRefAgeMs) {
      return null;
    }
    final beat = _refBeatMs;
    var d = (hostMs - ref) % beat;
    if (d < 0) d += beat;
    if (d > beat / 2) d -= beat;
    _total++;
    if (d.abs() > beat * maxAbsBeatFrac) {
      _dropped++;
      return null;
    }
    _samples.add(d);
    if (_samples.length > _window) _samples.removeAt(0);
    return d;
  }

  /// Median of the window, or null with fewer than 8 samples.
  double? get medianMs => _quantile(0.5);

  /// Interquartile range of the window, or null with fewer than 8 samples.
  double? get iqrMs {
    final q1 = _quantile(0.25);
    final q3 = _quantile(0.75);
    return q1 == null || q3 == null ? null : q3 - q1;
  }

  double? _quantile(double q) {
    if (_samples.length < 8) return null;
    final s = List<double>.of(_samples)..sort();
    final pos = q * (s.length - 1);
    final i = pos.floor();
    final f = pos - i;
    return i + 1 < s.length ? s[i] + (s[i + 1] - s[i]) * f : s[i];
  }

  /// Session summary for telemetry (`alag_*`), empty when never enabled.
  Map<String, Object> summary() {
    if (!_enabled) return const {};
    final med = medianMs;
    final iqr = iqrMs;
    return {
      'alag_n': _samples.length,
      'alag_edges': _total,
      'alag_drop': _dropped,
      if (med != null) 'alag_med_ms': double.parse(med.toStringAsFixed(1)),
      if (iqr != null) 'alag_iqr_ms': double.parse(iqr.toStringAsFixed(1)),
    };
  }

  void reset() {
    _refHostMs = null;
    _refBeatMs = 0;
    _refLocalRecvMs = 0;
    _refLocked = false;
    _mean = 0;
    _dev = 0;
    _above = false;
    _lastEdgeMs = null;
    _frames = 0;
    _samples.clear();
    _total = 0;
    _dropped = 0;
  }
}

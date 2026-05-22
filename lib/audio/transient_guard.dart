/// Confirmation buffer that prevents isolated loud transients (claps,
/// applause) from disturbing an established beat grid.
///
/// ## Problem
///
/// When [BeatClock] is locked, the native PLL occasionally fires
/// `nativeIsBeat = true` on a sudden loud sound (clap, audience burst)
/// even though the flywheel phase is far from a beat boundary. This
/// causes full phase correction toward the transient timing, which over
/// several repetitions pulls the flywheel off the music grid — the user
/// sees colors that no longer sync with the actual beat.
///
/// ## Solution
///
/// Before treating an off-beat native beat as "PLL agrees", require that
/// the transient has occurred [_required] prior times at a similar phase
/// within [_windowMs]. Only on the ([_required] + 1)th occurrence is the
/// event accepted as a real beat and allowed to apply full correction.
///
/// Default: 2 prior → accepted on the 3rd occurrence.
///
/// This maps directly to the user rule:
/// "there must be at least 2, and then on the 3rd it switches."
class TransientGuard {
  /// Prior occurrences needed before an off-beat event is accepted.
  /// Default 2 → first two occurrences are buffered, 3rd is accepted.
  int _required = 2;

  /// Phase tolerance for "same timing": two events within this fraction of a
  /// beat cycle count as matching (default ±12% ≈ ±60 ms at 120 BPM).
  double _phaseTol = 0.12;

  /// Lookback window (ms). Default 8 000 ms ≈ 4 bars at 120 BPM.
  int _windowMs = 8000;

  static const int _kMaxBuffer = 8;

  final _buf = <({int ms, double phase})>[];

  /// Apply tuned parameters from [dsp_version_config]. Null fields keep defaults.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _required = (cfg['tg_required']  as num?)?.toInt()    ?? _required;
    _phaseTol = (cfg['tg_phase_tol'] as num?)?.toDouble() ?? _phaseTol;
    _windowMs = (cfg['tg_window_ms'] as num?)?.toInt()    ?? _windowMs;
  }

  /// Record a suspicious off-beat transient at [phase] (0–1) at [nowMs].
  ///
  /// Returns `true` when this is the ([_required] + 1)th occurrence at a
  /// similar phase within the time window — the caller should allow full
  /// phase correction.
  ///
  /// Returns `false` on the first/second occurrence — the caller should
  /// attenuate the correction (treat as "PLL disagrees").
  bool confirmAndRecord(int nowMs, double phase) {
    _buf.removeWhere((e) => nowMs - e.ms > _windowMs);

    int matches = 0;
    for (final e in _buf) {
      var diff = (e.phase - phase).abs();
      if (diff > 0.5) diff = 1.0 - diff; // wrap-around distance
      if (diff < _phaseTol) matches++;
    }

    _buf.add((ms: nowMs, phase: phase));
    if (_buf.length > _kMaxBuffer) _buf.removeAt(0);

    return matches >= _required;
  }

  /// Number of buffered transients (for diagnostics / telemetry).
  int get bufferSize => _buf.length;

  /// Clear all buffered events — call when BeatClock resets.
  void reset() => _buf.clear();
}

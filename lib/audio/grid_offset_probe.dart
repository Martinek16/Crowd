/// Effect-independent grid-vs-music offset probe (ugoff).
///
/// The basic-effect `goff` telemetry is emitted only by SwapEffect
/// (visualizer_effects.dart): flow/pulse/flash render nothing about beat
/// timing because they never fire a colour swap. But the offset itself — where
/// the real musical onset sits relative to the internal grid — is a pure
/// function of the beat grid vs the gated onset, independent of which effect is
/// on screen. This probe recomputes the EXACT same measurement as SwapEffect on
/// every analyzed frame, so timing quality becomes visible for ALL effects.
///
/// Dark launch: `ugoff_enabled` (Dart default OFF). Purely additive telemetry —
/// it does NOT feed AdaptiveFireLead or GridPhaseBias (bc_bias); those keep
/// their original SwapEffect-sourced samples untouched. On basic sessions ugoff
/// should track goff, which validates the probe before the old path is ever
/// retired.
///
/// Sign convention matches goff: positive = onset before the next grid beat
/// (grid late vs music); negative = grid early.
library;

class GridOffsetProbe {
  bool _enabled = false;
  double _onsetMin = 0.5; // rising-edge level; mirrors SwapEffect's 0.5 gate

  double _prevGatedOnset = 0.0;

  bool get enabled => _enabled;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['ugoff_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    _onsetMin = ((cfg['ugoff_onset_min'] as num?)?.toDouble() ?? _onsetMin)
        .clamp(0.2, 0.8);
  }

  void reset() {
    _prevGatedOnset = 0.0;
  }

  /// One step per analyzed frame. Returns the measured offset (ms) on a
  /// gated-onset rising edge while the clock is not searching; otherwise null.
  /// [notSearching] = beatClockState != searching (locked or drifting), the
  /// same gate SwapEffect uses.
  double? step({
    required double gatedOnset,
    required bool notSearching,
    required double bpm,
    required double msToNextBeat,
  }) {
    if (!_enabled) {
      _prevGatedOnset = gatedOnset;
      return null;
    }
    double? offset;
    if (gatedOnset >= _onsetMin &&
        _prevGatedOnset < _onsetMin &&
        notSearching &&
        bpm > 0 &&
        msToNextBeat > 0) {
      final beatMs = 60000.0 / bpm;
      final toNext = msToNextBeat;
      offset = toNext <= beatMs / 2 ? toNext : -(beatMs - toNext);
    }
    _prevGatedOnset = gatedOnset;
    return offset;
  }
}

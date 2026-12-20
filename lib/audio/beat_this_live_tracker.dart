/// Pure-Dart consumer for on-device Beat This! Live (INT8 ONNX) estimates.
///
/// Motivation (issue-140): offline eval on all 13 real corpus tracks showed
/// Beat This! Live (MIT, ISMIR 2026) lifts Beat F-measure from 0.43 -> 0.94,
/// cuts lock latency from 5-23 s -> 0.1-1.3 s, eliminates octave flips, and
/// achieves 87 % downbeat accuracy. Dynamic INT8 quantization keeps the model
/// at 3.32 MB with zero accuracy loss in 5 s sliding-window mode (240 ms step).
///
/// Native Kotlin/Swift engines run the ONNX model on a background thread ONLY
/// when `native_btl_enabled >= 0.5`, and attach 5 lightweight numbers to the
/// existing 21 ms feature stream (`btlBpm`, `btlConf`, `btlBeatAgeMs`,
/// `btlDownAgeMs`, `btlRunMs`). This module validates, smooths, extrapolates
/// continuous phase `[0, 1)`, and gates live override behind `btl_tempo_src`.
///
/// Dark launch: `_tempoSrc = false` by default. When off, [active] is always
/// false and [AudioAnalyzer] stays byte-identical to the legacy pipeline.
/// Even when on, Crowd's existing `PulseState` (`NO PULSE`) remains the gate
/// for calm/non-percussive passages, because Beat This! Live tracks musical
/// pulse even on solo piano or fingerpicked guitar.
class BeatThisLiveTracker {
  bool _tempoSrc = false;

  // Config (btl_*), clamped in [applyRemoteConfig].
  double _minConf = 0.35;
  double _staleMs = 3000.0;
  double _phaseLeadMs = 15.0; // compensates measured +13..20 ms SCLM lag

  bool _hasValid = false;
  double _lastValidMs = 0.0;
  double _lastFrameMs = 0.0;
  double _bpm = 0.0;
  double _conf = 0.0;
  double _phase = 0.0;
  int _beatInBar = 0;
  double _lastRunMs = 0.0;
  bool _active = false;

  /// True when `btl_tempo_src >= 0.5`.
  bool get tempoSrc => _tempoSrc;

  /// True when BTL has a fresh, confident estimate AND `btl_tempo_src` is ON.
  bool get active => _active;

  /// True when BTL has a fresh, confident estimate (even in shadow mode).
  bool get hasFreshData => _hasValid;

  double get bpm => _bpm;
  double get conf => _conf;
  double get phase => _phase;
  int get beatInBar => _beatInBar;
  double get lastRunMs => _lastRunMs;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? d(String key) {
      final v = cfg[key];
      if (v is! num) return null;
      final x = v.toDouble();
      return x.isFinite ? x : null;
    }

    final src = d('btl_tempo_src');
    if (src != null) {
      _tempoSrc = src >= 0.5;
      if (!_tempoSrc) _active = false;
    }
    final mc = d('btl_min_conf');
    if (mc != null) _minConf = mc.clamp(0.10, 0.95);
    final st = d('btl_stale_ms');
    if (st != null) _staleMs = st.clamp(500.0, 10000.0);
    final pl = d('btl_phase_lead_ms');
    if (pl != null) _phaseLeadMs = pl.clamp(-80.0, 80.0);
  }

  /// Feed one audio frame's native BTL fields. Pure & deterministic.
  void onFrame({
    required double nowMs,
    double? btlBpm,
    double? btlConf,
    double? btlBeatAgeMs,
    double? btlDownAgeMs,
    double? btlRunMs,
  }) {
    if (!nowMs.isFinite) return;

    if (btlRunMs != null && btlRunMs.isFinite && btlRunMs >= 0.0) {
      _lastRunMs = btlRunMs;
    }

    final validBpm =
        btlBpm != null && btlBpm.isFinite && btlBpm >= 45.0 && btlBpm <= 220.0;
    final validConf = btlConf != null &&
        btlConf.isFinite &&
        btlConf >= _minConf &&
        btlConf <= 1.0;
    final validAge = btlBeatAgeMs != null &&
        btlBeatAgeMs.isFinite &&
        btlBeatAgeMs >= 0.0 &&
        btlBeatAgeMs <= _staleMs;

    if (validBpm && validConf && validAge) {
      _bpm = btlBpm;
      _conf = btlConf;
      _lastValidMs = nowMs;
      _lastFrameMs = nowMs;
      _hasValid = true;

      final periodMs = 60000.0 / _bpm;
      final rawPhase = (btlBeatAgeMs + _phaseLeadMs) / periodMs;
      _phase = ((rawPhase % 1.0) + 1.0) % 1.0;

      if (btlDownAgeMs != null &&
          btlDownAgeMs.isFinite &&
          btlDownAgeMs >= 0.0 &&
          btlDownAgeMs <= periodMs * 8.0) {
        final beatsSinceDown =
            ((btlDownAgeMs + _phaseLeadMs) / periodMs).floor();
        _beatInBar = ((beatsSinceDown % 4) + 4) % 4;
      }
      _active = _tempoSrc;
    } else {
      // Expire stale estimate if native stopped delivering fresh beats.
      if (!_hasValid || (nowMs - _lastValidMs) > _staleMs || nowMs < _lastValidMs) {
        _hasValid = false;
        _active = false;
      } else {
        // Coast phase smoothly across brief dropouts so effectivePhase never
        // freezes (never-freeze mandate).
        final dtMs = (nowMs - _lastFrameMs).clamp(0.0, 200.0);
        _lastFrameMs = nowMs;
        if (_bpm > 0.0 && dtMs > 0.0) {
          final periodMs = 60000.0 / _bpm;
          _phase = ((_phase + dtMs / periodMs) % 1.0 + 1.0) % 1.0;
        }
        _active = _tempoSrc;
      }
    }
  }

  void reset() {
    _hasValid = false;
    _lastValidMs = 0.0;
    _lastFrameMs = 0.0;
    _bpm = 0.0;
    _conf = 0.0;
    _phase = 0.0;
    _beatInBar = 0;
    _lastRunMs = 0.0;
    _active = false;
  }
}

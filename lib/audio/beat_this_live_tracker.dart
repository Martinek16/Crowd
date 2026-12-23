import 'dart:math' as math;

/// Pure-Dart consumer for on-device Beat This! Live (INT8 ONNX / iOS CoreML)
/// estimates (issue-140).
///
/// Motivation: offline eval on 13 real corpus tracks + 60 min of live iPhone 12
/// CoreML sessions (`223b4fda`, `a13c789f`, `24c1398f`) proved Beat This! Live
/// cuts `|goff|` from 28 ms -> 11 ms and lifts On-the-beat from 67% -> 89%.
/// Those same 60 min also showed why raw per-window median IBI is not enough:
/// missed beats in loud/reverberant rooms produced single-window 136 -> 68 BPM
/// halves and ±20 ms frame-quantization wobble.
///
/// This module therefore:
/// 1. Folds raw BTL BPM by octaves into `[minBpm, maxBpm]` (`bpm_range_min..max`,
///    default `80..192`), preventing `< 80 BPM` half-tempo drops.
/// 2. Smooths minor (±6%) frame-quantization wobble with time-based EMA.
/// 3. Requires sustained agreement (`btl_jump_dwell_ms`, default 700 ms ≈ 3
///    consecutive 240 ms windows) before committing a >6% tempo jump, rejecting
///    single-window glitches while still locking song changes in <1 s.
/// 4. Extrapolates continuous phase `[0, 1)` smoothly across brief dropouts so
///    `effectivePhase` never freezes.
///
/// Dark launch: `_tempoSrc = false` by default. When off, [active] is always
/// false and [AudioAnalyzer] stays byte-identical to the legacy pipeline.
class BeatThisLiveTracker {
  bool _tempoSrc = false;

  // Config (btl_* + bpm_range_*), clamped in [applyRemoteConfig].
  double _minConf = 0.35;
  double _staleMs = 3000.0;
  double _phaseLeadMs = 15.0; // compensates measured +13..20 ms SCLM lag
  double _minBpm = 80.0;
  double _maxBpm = 192.0;
  double _jumpDwellMs = 700.0; // ~3 consecutive 240 ms windows
  double _smoothTauMs = 600.0; // time-based EMA for <=6% quantization wobble
  bool _octaveStick = true; // hold locked octave when 2x/0.5x both fit in range

  bool _hasValid = false;
  double _lastValidMs = 0.0;
  double _lastFrameMs = 0.0;
  double _bpm = 0.0;
  double _rawBpm = 0.0;
  double _conf = 0.0;
  double _phase = 0.0;
  int _beatInBar = 0;
  double _lastRunMs = 0.0;
  bool _active = false;

  // `btl_half_fix` (issue-147, dark): when the model reports a beat every half
  // beat (eighths, typically right after a gap), readings above 220 BPM were
  // thrown away, so it was deaf for seconds, and its last beat is an on-beat or
  // an off-beat by chance. With the flag the reading is used, but only the position within the half beat is taken from the
  // model; which half is the beat is decided by where the bass attacks are.
  /// Readings above this were thrown away before, and are eighths.
  static const double _eighthsBpm = 220.0;
  static const double _doubleHoldMs = 4000.0;
  static const double _bassTauMs = 1500.0;
  static const double _bassMin = 0.15;
  bool _halfFix = false;
  double _doubleUntilMs = 0.0;
  double _steadyBpm = 0.0; // last tempo read plainly, with confidence
  double _lastBass = 0.0;
  double _bassRe = 0.0, _bassIm = 0.0;

  // `btl_hold_dwell_ms` (issue-173, dark): the model's 4:3 and similar
  // misreadings come with high confidence and last a few seconds. Leaving a
  // tempo held for [_steadyMs] by more than [_farRatio] takes this long, not
  // [_jumpDwellMs]. 0 = off.
  double _holdDwellMs = 0.0;
  static const double _steadyMs = 30000.0;
  static const double _farRatio = 0.12;
  double _anchorBpm = 0.0, _anchorSinceMs = 0.0, _pendingSeenMs = 0.0;

  /// The master clock follows this tracker (issue-175, `smc_enabled`). Then the
  /// long wait is always on ([_masterDwellMs] unless `btl_hold_dwell_ms` says
  /// more), a tempo counts as held after [_masterSteadyMs], and a tempo is kept
  /// over a gap in the readings: without that, the first single reading after
  /// [_staleMs] of doubt named the tempo with no wait at all, which is where
  /// the phone's 105/143, 115/158 and 96/188 flaps came from.
  bool masterLeads = false;
  static const double _masterDwellMs = 4000.0;
  static const double _masterSteadyMs = 8000.0;
  static const double _masterKeepMs = 20000.0;
  double _pendingHeardMs = 0.0; // ... and the tempo waited for
  double _heardMs = 0.0; // how long readings have named the held tempo
  // The tempo before this one: coming back to it, its time counts on, so that
  // a song flapping every few seconds still settles on the longer one.
  double _homeBpm = 0.0, _homeHeardMs = 0.0, _homeLeftMs = 0.0;
  static const double _homeKeepMs = 60000.0;

  void _moveAnchor(double nowMs) {
    final back = _homeBpm > 0.0 &&
        nowMs - _homeLeftMs <= _homeKeepMs &&
        (_bpm / _homeBpm - 1).abs() <= 0.06;
    if (back || _heardMs >= _homeHeardMs || nowMs - _homeLeftMs > _homeKeepMs) {
      final heard = back ? _homeHeardMs : 0.0;
      _homeBpm = _anchorBpm;
      _homeHeardMs = _heardMs;
      _homeLeftMs = nowMs;
      _heardMs = heard;
    } else {
      _heardMs = 0.0;
    }
  }


  // Jump-dwell state for >6% tempo changes.
  double _pendingBpm = 0.0;
  double _pendingSinceMs = 0.0;

  /// True when `btl_tempo_src >= 0.5`.
  bool get tempoSrc => _tempoSrc;

  /// True when BTL has a fresh, confident estimate AND `btl_tempo_src` is ON.
  bool get active => _active;

  /// True when BTL has a fresh, confident estimate (even in shadow mode).
  bool get hasFreshData => _hasValid;

  double get bpm => _bpm;
  double get rawBpm => _rawBpm;
  double get conf => _conf;
  double get minConf => _minConf;
  double get phase => _phase;
  int get beatInBar => _beatInBar;

  /// The model lately named every half beat; which half is the beat is then
  /// this tracker's call, so its [phase] is to be used, not the model's.
  bool halfBeats(double nowMs) => _halfFix && nowMs < _doubleUntilMs;

  /// A raw reading put in the allowed tempo range.
  double foldToRange(double bpm) => _foldToRange(bpm);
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
    final rMin = d('bpm_range_min');
    if (rMin != null) _minBpm = rMin.clamp(50.0, 120.0);
    final rMax = d('bpm_range_max');
    if (rMax != null) _maxBpm = rMax.clamp(140.0, 220.0);
    if (_maxBpm < _minBpm * 1.5) _maxBpm = _minBpm * 2.0;
    final jd = d('btl_jump_dwell_ms');
    if (jd != null) _jumpDwellMs = jd.clamp(0.0, 5000.0);
    final rd = d('btl_hold_dwell_ms');
    if (rd != null) _holdDwellMs = rd.clamp(0.0, 30000.0);
    final tau = d('btl_smooth_tau_ms');
    if (tau != null) _smoothTauMs = tau.clamp(0.0, 5000.0);
    final hf = d('btl_half_fix');
    if (hf != null) _halfFix = hf >= 0.5;
    final os = d('btl_octave_stick');
    if (os != null) _octaveStick = os >= 0.5;
  }

  double _foldToRange(double b) {
    var v = b;
    while (v < _minBpm && v * 2.0 <= _maxBpm) {
      v *= 2.0;
    }
    while (v > _maxBpm && v * 0.5 >= _minBpm) {
      v *= 0.5;
    }
    return v;
  }

  /// Keep an incoming reading on [locked]'s octave when it is a clean 2x or
  /// 0.5x harmonic (within +-12%) and the folded value stays inside
  /// `[_minBpm, _maxBpm]`. Prevents mid-song 86<->172 and 90<->180 flapping
  /// (session 4a6acf12: 145/158 bpm_jump events = 91.8% were pure 2x/0.5x).
  double _stickToOctave(double folded, double locked) {
    if (!_octaveStick || locked <= 0.0) return folded;
    final ratio = folded / locked;
    if (ratio >= 0.44 && ratio <= 0.56) {
      final doubled = folded * 2.0;
      if (doubled >= _minBpm && doubled <= _maxBpm) return doubled;
    } else if (ratio >= 1.76 && ratio <= 2.24) {
      final halved = folded * 0.5;
      if (halved >= _minBpm && halved <= _maxBpm) return halved;
    }
    return folded;
  }

  double get _longDwellMs =>
      masterLeads ? math.max(_holdDwellMs, _masterDwellMs) : _holdDwellMs;

  bool _guarded(double candidate, double nowMs) =>
      _longDwellMs > 0.0 &&
      (masterLeads
          ? _heardMs >= _masterSteadyMs
          : nowMs - _anchorSinceMs >= _steadyMs) &&
      (candidate / _bpm - 1).abs() > _farRatio;

  /// Feed one audio frame's native BTL fields. Pure & deterministic.
  void onFrame({
    required double nowMs,
    double? btlBpm,
    double? btlConf,
    double? btlBeatAgeMs,
    double? btlDownAgeMs,
    double? btlRunMs,
    double bass = 0.0,
  }) {
    if (!nowMs.isFinite) return;
    final level = bass.isFinite ? bass : 0.0;
    final attack = math.max(0.0, level - _lastBass);
    _lastBass = level;

    if (btlRunMs != null && btlRunMs.isFinite && btlRunMs >= 0.0) {
      _lastRunMs = btlRunMs;
    }

    final validBpm =
        btlBpm != null &&
        btlBpm.isFinite &&
        btlBpm >= 45.0 &&
        // The model's shortest beat gap is 250 ms: eighths read up to 240.
        btlBpm <= (_halfFix ? 250.0 : _eighthsBpm);
    final validConf = btlConf != null &&
        btlConf.isFinite &&
        btlConf >= _minConf &&
        btlConf <= 1.0;
    final validAge = btlBeatAgeMs != null &&
        btlBeatAgeMs.isFinite &&
        btlBeatAgeMs >= 0.0 &&
        btlBeatAgeMs <= _staleMs;

    if (validBpm && validConf && validAge) {
      _rawBpm = btlBpm;
      final folded = _foldToRange(btlBpm);
      final dtMs = _hasValid ? (nowMs - _lastFrameMs).clamp(0.0, 200.0) : 0.0;
      final hadPhase = _hasValid && _bpm > 0.0;

      final kept = masterLeads &&
          _bpm > 0.0 &&
          nowMs >= _lastValidMs &&
          nowMs - _lastValidMs <= _masterKeepMs;
      if ((!_hasValid && !kept) || _bpm <= 0.0) {
        _bpm = folded;
        _pendingBpm = 0.0;
      } else {
        var candidate = _stickToOctave(folded, _bpm);
        // An eighth is measured in coarse 20 ms steps (231 or 240 for 120):
        // the tempo read plainly before is the better number.
        if (_halfFix &&
            nowMs < _doubleUntilMs &&
            _steadyBpm > 0.0 &&
            (candidate - _steadyBpm).abs() <= 0.06 * _steadyBpm) {
          candidate = _steadyBpm;
        }
        // Waiting for another tempo, the model may name it and its double in
        // turn (94, 188, 94): that is one tempo, not two that break the run.
        if (masterLeads && (candidate / _bpm - 1).abs() > 0.06) {
          candidate = _stickToOctave(candidate, _pendingBpm);
        }
        final relDiff = (candidate - _bpm).abs() / _bpm;
        if (relDiff <= 0.06) {
          _heardMs += dtMs;
          _pendingBpm = 0.0;
          if (_smoothTauMs > 0.0 && dtMs > 0.0) {
            final alpha = 1.0 - math.exp(-dtMs / _smoothTauMs);
            _bpm += alpha * (candidate - _bpm);
          } else {
            _bpm = candidate;
          }
        } else if (_jumpDwellMs <= 0.0) {
          _bpm = candidate;
          _pendingBpm = 0.0;
        } else {
          // Larger jump (>6%): require sustained agreement for _jumpDwellMs.
          final guarded = _guarded(candidate, nowMs);
          // The long wait must be one run of readings, not two lone ones.
          // With the master clock only the time it is heard counts, so moments
          // of doubt between the readings lengthen the wait but never restart it.
          final broken = guarded &&
              nowMs - _pendingSeenMs > (masterLeads ? 10000.0 : 1000.0);
          _pendingSeenMs = nowMs;
          if (!broken &&
              _pendingBpm > 0.0 &&
              (candidate - _pendingBpm).abs() / _pendingBpm <=
                  (masterLeads ? 0.10 : 0.06)) {
            final dwell = guarded
                ? math.max(_jumpDwellMs, _longDwellMs)
                : _jumpDwellMs;
            _pendingHeardMs += dtMs;
            final waited = guarded && masterLeads
                ? _pendingHeardMs
                : nowMs - _pendingSinceMs;
            if (nowMs >= _pendingSinceMs && waited >= dwell) {
              _bpm = candidate;
              _pendingBpm = 0.0;
            }
          } else {
            _pendingBpm = candidate;
            _pendingSinceMs = nowMs;
            _pendingHeardMs = 0.0;
          }
        }
      }

      if (_anchorBpm <= 0.0 ||
          (_bpm - _anchorBpm).abs() > 0.06 * _anchorBpm) {
        _moveAnchor(nowMs);
        _anchorBpm = _bpm;
        _anchorSinceMs = nowMs;
      }
      _conf = btlConf;
      _lastValidMs = nowMs;
      _lastFrameMs = nowMs;
      _hasValid = true;

      final periodMs = 60000.0 / _bpm;
      final rawPhase = (btlBeatAgeMs + _phaseLeadMs) / periodMs;
      if (_halfFix && btlBpm > _eighthsBpm) {
        _doubleUntilMs = nowMs + _doubleHoldMs;
      } else if (btlConf >= 0.7 && (folded - _bpm).abs() <= 0.06 * _bpm) {
        _steadyBpm = folded;
      }
      if (_halfFix && hadPhase && nowMs < _doubleUntilMs) {
        final predicted = _phase + dtMs / periodMs;
        var error = (rawPhase - predicted) % 0.5;
        if (error > 0.25) error -= 0.5;
        // An old last beat carries the tempo's error many times over.
        if (btlBeatAgeMs > periodMs) error = 0.0;
        _phase = (predicted + error) % 1.0;
      } else {
        _phase = ((rawPhase % 1.0) + 1.0) % 1.0;
      }
      if (_halfFix) _weighBass(attack, dtMs);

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
        if (!masterLeads) _pendingBpm = 0.0;
      } else {
        // Coast phase smoothly across brief dropouts so effectivePhase never
        // freezes (never-freeze mandate).
        final dtMs = (nowMs - _lastFrameMs).clamp(0.0, 200.0);
        _lastFrameMs = nowMs;
        if (_bpm > 0.0 && dtMs > 0.0) {
          final periodMs = 60000.0 / _bpm;
          _phase = ((_phase + dtMs / periodMs) % 1.0 + 1.0) % 1.0;
          if (_halfFix) _weighBass(attack, dtMs);
        }
        _active = _tempoSrc;
      }
    }
  }

  /// Where in the beat the bass attacks sit. While the reading is a double,
  /// attacks clearly on the far half move the beat there.
  void _weighBass(double attack, double dtMs) {
    final keep = math.exp(-dtMs / _bassTauMs);
    final angle = 2 * math.pi * _phase;
    _bassRe = _bassRe * keep + attack * math.cos(angle);
    _bassIm = _bassIm * keep + attack * math.sin(angle);
    final size = math.sqrt(_bassRe * _bassRe + _bassIm * _bassIm);
    if (_lastFrameMs >= _doubleUntilMs) return;
    if (size < _bassMin || _bassRe > -0.5 * size) return;
    _phase = (_phase + 0.5) % 1.0;
    _bassRe = -_bassRe;
    _bassIm = -_bassIm;
  }

  void reset() {
    _doubleUntilMs = 0.0;
    _steadyBpm = 0.0;
    _lastBass = 0.0;
    _bassRe = 0.0;
    _bassIm = 0.0;
    _hasValid = false;
    _lastValidMs = 0.0;
    _lastFrameMs = 0.0;
    _bpm = 0.0;
    _rawBpm = 0.0;
    _anchorBpm = 0.0;
    _anchorSinceMs = 0.0;
    _heardMs = 0.0;
    _pendingHeardMs = 0.0;
    _homeBpm = 0.0;
    _homeHeardMs = 0.0;
    _homeLeftMs = 0.0;
    _pendingSeenMs = 0.0;
    _conf = 0.0;
    _phase = 0.0;
    _beatInBar = 0;
    _lastRunMs = 0.0;
    _active = false;
    _pendingBpm = 0.0;
    _pendingSinceMs = 0.0;
  }
}

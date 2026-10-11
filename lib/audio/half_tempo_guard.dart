/// Half-tempo guard — folds a doubled beat grid back to the true tempo using
/// on-grid onset support parity.
///
/// Motivation (session 99711a24, 2026-07-14, S20 FE): the native resonant
/// filter bank locked 191 BPM for the entire 62 s session (src_nat = 1.0,
/// locked ≈ 100 %), while only 76 real beats were detected in 62 s (≈ 74 BPM
/// of actual onset support) — the classic 8th-note double-octave commit. The
/// existing octave defences cannot repair this case:
///  * TempoOctaveArbiter (toa_*) folds *challenger* candidates onto the
///    committed tempo, so it defends the wrong 191 lock;
///  * the high-band IOI fold (hb_fold_*) lives in BeatDetector's histogram
///    path and never sees the native source that won the session;
///  * the tempo dwell guard blocks jumps but has no opinion about which
///    octave is right.
///
/// This module watches the one signal that separates a doubled grid from
/// genuinely fast music: **on-grid onset support parity**. At a true 190 BPM
/// (D&B) the music produces onsets on every grid beat. On a doubled grid
/// (~95 real), gated onsets land on every SECOND grid beat with a stable
/// parity, and the off-parity beats stay silent. When the asymmetry persists,
/// the guard recommends foldFactor = 0.5; AudioAnalyzer applies it to the
/// fused BPM and to BeatClock's native/IOI tempo hints (and suppresses the
/// native phase hint, which would otherwise steer at 2×).
///
/// Guards over cleverness:
///  * only judges a LOCKED clock with BPM >= [_minBpm] that has stayed within
///    ±5 % for the whole evidence window;
///  * needs [_windowBeats] judged beats with strong-parity support >=
///    [_strongFrac], weak-parity <= [_weakFrac], sustained [_holdMs];
///  * while folded, releases immediately when the RAW source tempo leaves the
///    2× band (genuine tempo change) or the clock unlocks;
///  * if the folded grid itself loses onset support (< 40 %), the fold was
///    wrong → release + [_refractoryMs] before re-arming;
///  * beat support is judged 0.3 beat AFTER the crossing so late onsets count.
///
/// Dark-launch: `htg_enabled` remote key; deterministic, injectable time.
library;

class HalfTempoGuard {
  // Dark-launched OFF. The 07-18 A/B left this true and it shipped that way:
  // at moderate/low SNR the weak off-beat onsets drop below [_onsetMin], the
  // parity looks asymmetric, and the guard folds a correct grid to half tempo.
  // Session 88adf487 sat 74 % of 561 windows at 77–91 BPM with locked 0.80–1.00
  // — a folded 154–182 — and the half-rate effect cadence reads as "static".
  bool _enabled = false;
  bool _allowDrifting = false;

  double _minBpm = 160.0; // htg_min_bpm — only high-band grids are suspects
  double _strongFrac = 0.65; // htg_strong — supported parity floor
  double _weakFrac = 0.35; // htg_weak — unsupported parity ceiling
  double _holdMs = 4000.0; // htg_hold_ms — asymmetry must persist this long
  int _windowBeats = 16; // htg_window_beats — judged-beat ring size
  double _refractoryMs = 30000.0; // htg_refractory_ms — after a failed fold
  // Support window: an onset within ±winFrac × beatMs of a crossing counts as
  // supporting that beat. Field tuning 2026-07-18 (session 3a18bfd3): a 7-min
  // doubled 189 lock was NOT folded at 0.30 because the measured grid-early
  // bias (goff ≈ −90 ms ≈ 0.28 beat at 189) pushed true-beat onsets onto the
  // window edge — half of them fell out and the asymmetry never cleared the
  // trigger bar. 0.40 covers the bias with margin while a phantom mid-beat
  // crossing stays ≥ 0.72 beat from its nearest onset (still clearly out).
  double _winFrac = 0.40; // htg_win_frac
  // Gated-onset rising-edge level that counts as a real onset.
  double _onsetMin = 0.5; // htg_onset_min

  // ── Evidence state ────────────────────────────────────────────────────────
  final List<bool> _support = <bool>[]; // ring of judged beats (parity = index)
  int _beatIndex = 0;
  double _prevPhase = 0.0;
  double _lastOnsetMs = -1.0e12;
  double _prevGatedOnset = 0.0;
  // Beats awaiting judgment: crossing time (judged at crossing + 0.3 beat).
  final List<double> _pendingCrossMs = <double>[];
  double _asymSinceMs = -1.0; // continuous-asymmetry clock
  double _bpmBandLo = 0.0, _bpmBandHi = 0.0; // ±5 % stability band
  double _refractoryUntilMs = -1.0e12;

  // ── Output state ──────────────────────────────────────────────────────────
  bool _active = false;
  double _foldedBpm = 0.0; // fused bpm we folded TO (raw/2) at activation

  bool get active => _active;

  /// Multiplier the analyzer applies to tempo sources. 0.5 while folded.
  double get foldFactor => _active ? 0.5 : 1.0;

  /// Diagnostic: total activations this session.
  int activations = 0;

  // Last evaluated parity rates, exported so telemetry can answer "why did the
  // guard not fold?" — the field cannot distinguish "no evidence collected"
  // from "evidence collected but below the trigger bar" without them.
  double _parityHi = 0.0;
  double _parityLo = 0.0;
  bool _hasParity = false;

  /// Supported fraction of the stronger parity at the last evaluation.
  double get parityHi => _parityHi;

  /// Supported fraction of the weaker parity at the last evaluation.
  double get parityLo => _parityLo;

  /// True once a full evidence ring has been judged at least once since the
  /// last clear — [parityHi] / [parityLo] are meaningless before that.
  bool get hasParity => _hasParity;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['htg_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    final ad = (cfg['htg_allow_drifting'] as num?)?.toDouble();
    if (ad != null) _allowDrifting = ad >= 0.5;
    _minBpm =
        ((cfg['htg_min_bpm'] as num?)?.toDouble() ?? _minBpm).clamp(120.0, 220.0);
    _strongFrac =
        ((cfg['htg_strong'] as num?)?.toDouble() ?? _strongFrac).clamp(0.5, 0.95);
    _weakFrac =
        ((cfg['htg_weak'] as num?)?.toDouble() ?? _weakFrac).clamp(0.05, 0.5);
    _holdMs =
        ((cfg['htg_hold_ms'] as num?)?.toDouble() ?? _holdMs).clamp(1000.0, 20000.0);
    final win = (cfg['htg_window_beats'] as num?)?.toInt();
    if (win != null) _windowBeats = win.clamp(8, 32);
    _refractoryMs = ((cfg['htg_refractory_ms'] as num?)?.toDouble() ?? _refractoryMs)
        .clamp(5000.0, 120000.0);
    _winFrac =
        ((cfg['htg_win_frac'] as num?)?.toDouble() ?? _winFrac).clamp(0.2, 0.45);
    _onsetMin =
        ((cfg['htg_onset_min'] as num?)?.toDouble() ?? _onsetMin).clamp(0.2, 0.8);
  }

  void reset() {
    _clearEvidence();
    _active = false;
    _foldedBpm = 0.0;
    _refractoryUntilMs = -1.0e12;
  }

  void _clearEvidence() {
    _support.clear();
    _beatIndex = 0;
    _pendingCrossMs.clear();
    _asymSinceMs = -1.0;
    _bpmBandLo = 0.0;
    _bpmBandHi = 0.0;
    _parityHi = 0.0;
    _parityLo = 0.0;
    _hasParity = false;
  }

  /// One step per analyzed frame. [bpm] is the fused output tempo the effects
  /// see (already folded while active); [rawSourceBpm] is the UNfolded tempo
  /// of the winning source (native or IOI) used for the release band;
  /// [phase] is the BeatClock flywheel phase (0–1); [gatedOnset] the
  /// noise-gated onset strength.
  void step({
    required double nowMs,
    required double bpm,
    required double rawSourceBpm,
    required bool locked,
    bool drifting = false,
    required double phase,
    required double gatedOnset,
  }) {
    if (!_enabled) {
      if (_active) _release();
      return;
    }

    // Onset rising edge → remember its time.
    if (gatedOnset >= _onsetMin && _prevGatedOnset < _onsetMin) {
      _lastOnsetMs = nowMs;
    }
    _prevGatedOnset = gatedOnset;

    final canJudge = locked || (_allowDrifting && drifting);
    if (!canJudge || bpm <= 0) {
      // No trustworthy grid to judge — drop evidence; release any fold (the
      // relock will re-evaluate from scratch).
      if (_active) _release();
      _clearEvidence();
      _prevPhase = phase;
      return;
    }

    final beatMs = 60000.0 / bpm;

    // ── While folded: health + release checks ────────────────────────────────
    if (_active) {
      // Genuine tempo change at the source → the 2× hypothesis is stale.
      if (_foldedBpm > 0 &&
          (rawSourceBpm < _foldedBpm * 2 * 0.85 ||
              rawSourceBpm > _foldedBpm * 2 * 1.15)) {
        _release();
        _clearEvidence();
        _prevPhase = phase;
        return;
      }
    } else {
      // BPM stability band for evidence collection: a wandering tempo must
      // not accumulate parity evidence (crossings under different grids are
      // not comparable).
      if (_bpmBandLo == 0.0 || bpm < _bpmBandLo || bpm > _bpmBandHi) {
        _clearEvidence();
        _bpmBandLo = bpm * 0.95;
        _bpmBandHi = bpm * 1.05;
      }
    }

    // ── Beat-crossing detection (phase wrap) ─────────────────────────────────
    final crossed = phase < _prevPhase - 0.5;
    _prevPhase = phase;
    if (crossed) _pendingCrossMs.add(nowMs);

    // ── Judge pending crossings winFrac + 0.05 beat late (late onsets count) ─
    while (_pendingCrossMs.isNotEmpty &&
        nowMs - _pendingCrossMs.first >= beatMs * (_winFrac + 0.05)) {
      final crossMs = _pendingCrossMs.removeAt(0);
      final supported = (crossMs - _lastOnsetMs).abs() <= beatMs * _winFrac;
      _support.add(supported);
      _beatIndex++;
      if (_support.length > _windowBeats) _support.removeAt(0);
    }

    if (_support.length < _windowBeats) {
      _asymSinceMs = -1.0;
      return;
    }

    // Parity split over the ring. Ring index parity is stable because the
    // ring only ever advances one judged beat at a time.
    var evenN = 0, evenHit = 0, oddN = 0, oddHit = 0;
    for (var i = 0; i < _support.length; i++) {
      final parityEven = ((_beatIndex - _support.length + i) & 1) == 0;
      if (parityEven) {
        evenN++;
        if (_support[i]) evenHit++;
      } else {
        oddN++;
        if (_support[i]) oddHit++;
      }
    }
    final evenRate = evenN > 0 ? evenHit / evenN : 0.0;
    final oddRate = oddN > 0 ? oddHit / oddN : 0.0;
    final hi = evenRate > oddRate ? evenRate : oddRate;
    final lo = evenRate < oddRate ? evenRate : oddRate;
    final overall = (evenHit + oddHit) / _support.length;
    _parityHi = hi;
    _parityLo = lo;
    _hasParity = true;

    if (_active) {
      // Folded-grid health: the folded grid should now be supported on most
      // beats. If overall support collapses, the fold hypothesis was wrong.
      if (overall < 0.40) {
        _release();
        _refractoryUntilMs = nowMs + _refractoryMs;
        _clearEvidence();
      }
      return;
    }

    // ── Trigger evaluation (not active) ─────────────────────────────────────
    final suspect = bpm >= _minBpm &&
        nowMs >= _refractoryUntilMs &&
        hi >= _strongFrac &&
        lo <= _weakFrac;
    if (!suspect) {
      _asymSinceMs = -1.0;
      return;
    }
    _asymSinceMs = _asymSinceMs < 0 ? nowMs : _asymSinceMs;
    if (nowMs - _asymSinceMs >= _holdMs) {
      _active = true;
      _foldedBpm = bpm / 2.0;
      activations++;
      // Evidence ring restarts under the new (halved) grid.
      _clearEvidence();
    }
  }

  void _release() {
    _active = false;
    _foldedBpm = 0.0;
    _asymSinceMs = -1.0;
  }
}

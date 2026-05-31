/// Lightweight in-memory event logger for any visualizer session.
///
/// Records a timestamped timeline of everything that happens during a session:
/// effect changes, palette changes, silence events, periodic beat samples,
/// errors, and lifecycle markers.
///
/// At session end, [finish] returns a flat JSON-serialisable list of events
/// that can be stored as a JSONB column in Supabase — **no compression, fully
/// queryable** from SQL for graph rendering and post-event analysis.
///
/// Usage:
///   final log = SessionEventLogger();
///   log.start(effect: 'pulse', palette: 'neon', role: 'solo');
///   log.logEffectChange(from: 'pulse', to: 'flow');
///   log.logPaletteChange(from: 'neon', to: 'ocean');
///   log.sampleBeat(bpm: 128.0, isBeat: true, bpmConf: 0.71, clockState: 'locked', rms: 0.42);
///   final events = log.finish();   // List<Map> ready for Supabase
class SessionEventLogger {
  int? _startMs;

  /// Session start timestamp (ms since epoch). Null if not started.
  int? get startMs => _startMs;

  /// Ordered event list — never grows beyond [_maxEvents].
  final List<Map<String, dynamic>> _events = [];

  static const int _maxEvents = 5000;

  // ── Running beat stats (sampled at ~20 Hz, flushed every 10 s) ────────────
  double _bpmSum    = 0;
  int    _bpmCount  = 0;
  int    _beatCount = 0;
  double _confSum   = 0;
  int    _confCount = 0;
  double _minConf   = 1.0; // lowest confidence seen in the current window
  int    _goodBeats = 0;   // beats where OSF ≥ 0.79
  int    _badBeats  = 0;   // beats where OSF < 0.79
  double _rmsSum    = 0;
  int    _rmsCount  = 0;
  double _prevAvgRms = 0.0; // last window's avg_rms — persists across flushes for delta
  double _gainSum   = 0;
  int    _gainCount = 0;
  double _threshSum = 0;
  int    _threshCount = 0;
  int    _lockedN   = 0;   // frames where BeatClock was locked
  int    _driftingN = 0;   // frames where BeatClock was drifting
  int    _searchingN = 0;  // frames where BeatClock was searching
  int    _clusters  = 0;   // times 3+ beats occurred within a 2-second window
  int    _cwStart   = 0;   // cluster window start (ms since epoch)
  int    _cwBeats   = 0;   // beats counted in current cluster window
  int    _lastBeatSampleMs = 0;

  // ── Swap diagnostics (aggregated per beat_sample window) ────────────────
  // Tracks WHY swaps fire and what BLOCKS them. Counters reset every flush
  // so we never grow the event log. Path keys: P0/P1/P2/fw/pl/fe; block
  // keys: gap/vsm/cad/mbg/twn/phs/nrl/off (off = off-beat discipline reject).
  final Map<String, int> _swapPaths  = <String, int>{};
  final Map<String, int> _swapBlocks = <String, int>{};

  // ── Swap-phase consistency histogram (verification for downbeat anchoring) ──
  // Buckets the beat-grid phase at which each swap fired into 8 bins over one
  // beat period (0=on-beat … 4≈off-beat … 7≈just-before-beat). A *unimodal*
  // distribution concentrated in bins 0/7 means swaps are consistent (always
  // on the beat). A *bimodal* shape with a second peak around bin 4 means the
  // off-beat is being swapped on too — exactly the "swaps on the wrong beat"
  // failure. `_swapOnDownbeat` vs `_swapOffDownbeat` separately tracks whether
  // the swap landed on the musical downbeat (bar beat 0) the anchoring picked.
  final List<int> _swapPhaseBuckets = List<int>.filled(8, 0);
  int _swapOnDownbeat  = 0;
  int _swapOffDownbeat = 0;

  // ── Per-swap anomaly tracking (v1.1.1) ──────────────────────────────────
  // Aggregated counters give per-10s totals but hide *when* within the window
  // problems happened. These per-incident events capture exactly the two
  // user-reported failure modes:
  //   • swap_burst   — ≥5 swaps in <1s (over-fire during transitions)
  //   • swap_drought — ≥8s gap (missed swap candidate)
  // Both are rate-limited so cardinality stays low (~10-50 events per session).
  int _lastSwapMs           = 0;
  int _burstWindowStartMs   = 0;
  int _burstCountInWindow   = 0;
  int _lastBurstEmitMs      = 0;
  static const int _burstThreshold     = 3;     // ≥3 swaps in window (lowered 5→3, observed 0 bursts at 5)
  static const int _burstWindowMs      = 1000;  // 1-second sliding window
  static const int _burstSuppressMs    = 2000;  // don't re-emit for 2s
  static const int _droughtThresholdMs = 8000;  // ≥8s gap counts as drought

  /// Flush a beat_sample event every 10 s — 3× finer than the previous 30 s,
  /// so short breakdowns and confidence drops become visible in the timeline.
  static const int _beatSampleIntervalMs = 10000;

  // ── Silence tracking ──────────────────────────────────────────────────────
  bool _inSilence = false;

  // RMS-based mid-session silence (independent of startup overlay)
  bool _rmsInSilence = false;
  int _rmsSilenceStartMs = 0;
  static const double _rmsSilenceThresh = 0.015;
  static const int _rmsSilenceMinMs = 3000;

  bool get isStarted => _startMs != null;

  /// Snapshot of events accumulated so far (for periodic mid-session flushes).
  /// Does not finalize the session — call [finish] for that.
  List<Map<String, dynamic>> get currentEvents => List.unmodifiable(_events);

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Begin a session.  Call once when the visualizer opens.
  void start({
    required String effect,
    required String palette,
    required String role,
  }) {
    _startMs         = DateTime.now().millisecondsSinceEpoch;
    _lastBeatSampleMs = _startMs!;
    _events.clear();
    _resetAccumulators();
    _resetSwapAnomalyState();
    _inSilence = false;
    _rmsInSilence = false;
    _rmsSilenceStartMs = 0;
    _log({'e': 'session_start', 'effect': effect, 'palette': palette, 'role': role});
  }

  // ── Event log helpers ─────────────────────────────────────────────────────

  /// Log an effect style change.
  void logEffectChange({required String from, required String to}) {
    if (from == to) return;
    _log({'e': 'effect_change', 'from': from, 'to': to});
  }

  /// Log a colour palette change.
  void logPaletteChange({required String from, required String to}) {
    if (from == to) return;
    _log({'e': 'palette_change', 'from': from, 'to': to});
  }

  /// Log silence start.
  void logSilenceStart() {
    if (_inSilence) return;
    _inSilence = true;
    _log({'e': 'silence_start'});
  }

  /// Log silence end.
  void logSilenceEnd() {
    if (!_inSilence) return;
    _inSilence = false;
    _log({'e': 'silence_end'});
  }

  /// Log auto-close triggered by sustained silence (≥60 s).
  void logSilenceAutoClose() {
    _log({'e': 'silence_auto_close'});
  }

  /// Log an error (e.g. mic permission denied, audio watchdog timeout).
  void logError(String tag, String message) {
    _log({'e': 'error', 'tag': tag, 'msg': message});
  }

  /// Log a connection event (group mode): 'connected' | 'disconnected' | 'host_gone'.
  void logConnectionEvent(String event, {String? detail}) {
    _log({'e': 'connection', 'v': event, 'd': ?detail});
  }

  /// Log a BeatClock confidence state transition.
  ///
  /// Call when the [BeatConfidence] state changes: locked ↔ drifting ↔ searching.
  /// These transitions pinpoint exactly when tempo lock is acquired or lost,
  /// which is otherwise invisible in periodic beat_sample windows.
  void logBeatClockTransition({
    required String from,
    required String to,
    required double bpm,
    required double conf,
  }) {
    _log({
      'e': 'bpm_state_change',
      'from': from,
      'to': to,
      'bpm': double.parse(bpm.toStringAsFixed(1)),
      'conf': double.parse(conf.toStringAsFixed(3)),
    });
  }

  /// Log completion of venue calibration (~5 s after session start).
  ///
  /// Records the detected venue loudness profile and noise floor — both are
  /// critical for diagnosing false beat detections in loud environments.
  void logVenueCalibration({
    required String profile,
    required double noiseFloor,
    required double sensitivity,
    bool reliable = true,
  }) {
    _log({
      'e': 'venue_cal',
      'profile': profile,
      'noise': double.parse(noiseFloor.toStringAsFixed(4)),
      'sens': double.parse(sensitivity.toStringAsFixed(2)),
      if (!reliable) 'unreliable': true,
    });
  }

  /// Log a significant BPM jump (>15% change in a single frame).
  ///
  /// Distinguishes gradual BPM drift (expected) from sudden tempo snaps
  /// (often caused by BPM doubling / halving in the IOI histogram peak).
  void logBpmJump({
    required double from,
    required double to,
    required double conf,
  }) {
    _log({
      'e': 'bpm_jump',
      'from': double.parse(from.toStringAsFixed(1)),
      'to': double.parse(to.toStringAsFixed(1)),
      'conf': double.parse(conf.toStringAsFixed(3)),
    });
  }

  // ── Periodic beat sampling ────────────────────────────────────────────────

  /// Call at ~20–30 Hz from audio frames.  Flushes a [beat_sample] event every
  /// 10 s so graphs can show BPM, confidence, and beat quality over time.
  ///
  /// Parameters:
  ///   [bpm]        — current BPM (0 = not yet detected).
  ///   [isBeat]     — true when a beat fired this frame.
  ///   [bpmConf]    — BPM confidence 0–1 (avg logged per window).
  ///   [isGoodBeat] — true when the beat was corroborated by OSF ≥ 0.79.
  ///   [clockState] — BeatClock confidence state: 'locked' | 'drifting' | 'searching'.
  ///   [rms]        — normalised RMS 0–1 (loudness; avg logged per window).
  ///   [gainMult]   — AutoGain multiplier (avg logged). <1 = compressed, >1 = boosted.
  ///   [onsetThresh]— Adaptive onset threshold (avg logged). High = fewer beats detected.
  void sampleBeat({
    required double bpm,
    required bool isBeat,
    double bpmConf     = 0.0,
    bool   isGoodBeat  = false,
    String clockState  = 'searching',
    double rms         = 0.0,
    double gainMult    = 0.0,
    double onsetThresh = 0.0,
  }) {
    if (!isStarted) return;
    if (bpm > 0)    { _bpmSum  += bpm;    _bpmCount++;  }
    if (bpmConf > 0){
      _confSum += bpmConf;
      _confCount++;
      if (bpmConf < _minConf) _minConf = bpmConf;
    }
    if (rms > 0)        { _rmsSum   += rms;        _rmsCount++;   }
    if (gainMult > 0)   { _gainSum  += gainMult;   _gainCount++;  }
    if (onsetThresh > 0){ _threshSum += onsetThresh; _threshCount++; }

    final nowMs = DateTime.now().millisecondsSinceEpoch;

    if (isBeat) {
      _beatCount++;
      if (isGoodBeat) { _goodBeats++; } else { _badBeats++; }

      // Cluster detection: window scales with BPM so high-tempo music (160 BPM)
      // doesn't generate false cluster warnings. At 160 BPM, 3 beats in 2s is
      // expected every 2 seconds — use 750ms window instead.
      final beatIntervalMs = bpm > 0 ? (60000.0 / bpm).clamp(300.0, 750.0) : 750.0;
      final clusterWindowMs = (beatIntervalMs * 2).round();
      if (nowMs - _cwStart > clusterWindowMs) {
        _cwStart = nowMs;
        _cwBeats = 1;
      } else {
        _cwBeats++;
        if (_cwBeats == 3) _clusters++;
      }
    }

    switch (clockState) {
      case 'locked':   _lockedN++;   break;
      case 'drifting': _driftingN++; break;
      default:         _searchingN++;
    }

    if (nowMs - _lastBeatSampleMs >= _beatSampleIntervalMs) {
      _flushBeatSample(nowMs);
    }

    // RMS-based mid-session silence (separate from startup overlay)
    if (rms > 0) {
      if (rms < _rmsSilenceThresh) {
        if (_rmsSilenceStartMs == 0) _rmsSilenceStartMs = nowMs;
        if (!_rmsInSilence && (nowMs - _rmsSilenceStartMs) >= _rmsSilenceMinMs) {
          _rmsInSilence = true;
          _log({'e': 'silence_start', 'src': 'rms'}, nowMs: nowMs);
        }
      } else {
        if (_rmsInSilence) {
          _rmsInSilence = false;
          _log({'e': 'silence_end', 'src': 'rms'}, nowMs: nowMs);
        }
        _rmsSilenceStartMs = 0;
      }
    }
  }

  void _flushBeatSample(int nowMs) {
    final avgBpm  = _bpmCount  > 0
        ? double.parse((_bpmSum  / _bpmCount ).toStringAsFixed(1))
        : 0.0;
    final avgConf = _confCount > 0
        ? double.parse((_confSum / _confCount).toStringAsFixed(3))
        : 0.0;
    final minConf = _confCount > 0
        ? double.parse(_minConf.toStringAsFixed(3))
        : 0.0;
    final avgRms  = _rmsCount  > 0
        ? double.parse((_rmsSum  / _rmsCount ).toStringAsFixed(3))
        : 0.0;
    final rmsDelta = double.parse((avgRms - _prevAvgRms).toStringAsFixed(3));
    final avgGain  = _gainCount  > 0
        ? double.parse((_gainSum  / _gainCount ).toStringAsFixed(2))
        : 0.0;
    final avgThresh = _threshCount > 0
        ? double.parse((_threshSum / _threshCount).toStringAsFixed(3))
        : 0.0;

    // Dominant clock state over the window (highest frame count wins).
    final String domClock;
    if (_lockedN >= _driftingN && _lockedN >= _searchingN) {
      domClock = 'locked';
    } else if (_driftingN >= _searchingN) {
      domClock = 'drifting';
    } else {
      domClock = 'searching';
    }

    _log({
      'e':         'beat_sample',
      'avg_bpm':   avgBpm,
      'beats':     _beatCount,
      'good':      _goodBeats,
      'bad':       _badBeats,
      'avg_conf':  avgConf,
      'min_conf':  minConf,
      'avg_rms':   avgRms,
      'rms_delta': rmsDelta,
      'clock':     domClock,
      'clusters':  _clusters,
      if (avgGain > 0)   'avg_gain':  avgGain,
      if (avgThresh > 0) 'avg_thresh': avgThresh,
      // Inline swap diagnostics — only when non-empty to keep JSON small.
      if (_swapPaths.isNotEmpty)  'swaps':  Map<String, int>.from(_swapPaths),
      if (_swapBlocks.isNotEmpty) 'blocks': Map<String, int>.from(_swapBlocks),
      // Swap-phase consistency: histogram + downbeat hit/miss for verification.
      if (_swapOnDownbeat + _swapOffDownbeat > 0)
        'sphase': List<int>.from(_swapPhaseBuckets),
      if (_swapOnDownbeat > 0)  'sdb': _swapOnDownbeat,
      if (_swapOffDownbeat > 0) 'sob': _swapOffDownbeat,
    }, nowMs: nowMs);

    _prevAvgRms = avgRms;
    _resetAccumulators();
    _lastBeatSampleMs = nowMs;
  }

  // ── Finish ────────────────────────────────────────────────────────────────

  /// Returns the complete event list ready to be stored as `events jsonb` in
  /// Supabase.  The list is flat and human-readable — no compression.
  ///
  /// Each event has at minimum:
  ///   `t`  — ms since session start
  ///   `e`  — event type string
  List<Map<String, dynamic>> finish({int? peakBpmOverride}) {
    if (!isStarted) return [];
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Flush any remaining beat data accumulated since last periodic flush.
    if (_bpmCount > 0 || _beatCount > 0 || _confCount > 0) {
      _flushBeatSample(nowMs);
    }

    final durationS = ((nowMs - _startMs!) / 1000).round();
    // Write session_end directly, bypassing the event cap — SQL queries rely on
    // this marker to detect complete sessions and measure total duration.
    if (_events.isEmpty || _events.last['e'] != 'session_end') {
      _events.add({'t': nowMs - _startMs!, 'e': 'session_end', 'duration_s': durationS});
    }

    return List.unmodifiable(_events);
  }

  /// Count one successful swap by trigger path.
  ///
  /// Aggregated and flushed inside [beat_sample] every 10 s — no per-swap
  /// event spam. Path keys are intentionally 2-char to stay cheap:
  ///   P0 (force), P1 (pre-schedule), P2 (PLL beat edge),
  ///   fw (flywheel fallback), pl (heuristic pulse), fe (freeze escape),
  ///   sw (silence-wake), gr (groove fallback).
  void logSwap(String path) {
    if (!isStarted) return;
    _swapPaths[path] = (_swapPaths[path] ?? 0) + 1;

    // ── Anomaly detection (per-swap, rate-limited) ──────────────────────────
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Drought: if previous swap was >8s ago, emit a swap_drought with the gap.
    // First swap of session is excluded (_lastSwapMs == 0). Drought captures
    // "missed swap" candidates where the algorithm went quiet on stable music.
    if (_lastSwapMs > 0) {
      final gapMs = nowMs - _lastSwapMs;
      if (gapMs >= _droughtThresholdMs) {
        _log({
          'e': 'swap_drought',
          'gap_ms': gapMs,
          'p': path,   // path that broke the drought
        });
      }
    }

    // Burst: ≥5 swaps in a sliding 1-second window. Suppressed for 2s after
    // emit so transitions don't spam the log. Captures over-fire during gladke
    // tranzicije (smooth song transitions) where the detector keeps swapping.
    if (nowMs - _burstWindowStartMs > _burstWindowMs) {
      _burstWindowStartMs = nowMs;
      _burstCountInWindow = 1;
    } else {
      _burstCountInWindow++;
      if (_burstCountInWindow >= _burstThreshold &&
          nowMs - _lastBurstEmitMs > _burstSuppressMs) {
        _log({
          'e': 'swap_burst',
          'n': _burstCountInWindow,
          'win_ms': nowMs - _burstWindowStartMs,
          'p': path,
        });
        _lastBurstEmitMs = nowMs;
      }
    }

    _lastSwapMs = nowMs;
  }

  /// Count one blocked swap candidate by block reason. See class header for
  /// reason keys. Aggregated like [logSwap] — no per-event log entry.
  void logSwapBlocked(String reason) {
    if (!isStarted) return;
    _swapBlocks[reason] = (_swapBlocks[reason] ?? 0) + 1;
  }

  /// Record the beat-grid phase (0–1) at which a swap fired, for the
  /// swap-phase consistency histogram. [isDownbeat] is the bar-counter's view
  /// of whether this beat is the (anchored) musical downbeat. Aggregated into
  /// [beat_sample]; see [_swapPhaseBuckets] for interpretation.
  void logSwapPhase(double phase, {bool isDownbeat = false}) {
    if (!isStarted) return;
    var p = phase % 1.0;
    if (p < 0) p += 1.0;
    var bucket = (p * 8).floor();
    if (bucket < 0) bucket = 0;
    if (bucket > 7) bucket = 7;
    _swapPhaseBuckets[bucket]++;
    if (isDownbeat) {
      _swapOnDownbeat++;
    } else {
      _swapOffDownbeat++;
    }
  }

  /// Log an adaptive threshold change (from AdaptiveBeatThreshold).
  void logThresholdAdaptation({
    required double newThreshold,
    required String direction,
    required int totalBeats,
  }) {
    _log({
      'e': 'thresh_adapt',
      'thresh': double.parse(newThreshold.toStringAsFixed(3)),
      'dir': direction,
      'beats': totalBeats,
    });
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  /// Log microphone saturation start (gain pinned at floor ≥3s).
  void logSaturationStart() => _log({'e': 'saturation_start'});

  /// Log microphone saturation end (gain recovered above floor).
  void logSaturationEnd() => _log({'e': 'saturation_end'});

  void _resetAccumulators() {
    _bpmSum    = 0; _bpmCount  = 0; _beatCount = 0;
    _confSum   = 0; _confCount = 0; _minConf   = 1.0;
    _goodBeats = 0; _badBeats  = 0;
    _rmsSum    = 0; _rmsCount  = 0;
    _gainSum   = 0; _gainCount = 0;
    _threshSum = 0; _threshCount = 0;
    _lockedN   = 0; _driftingN = 0; _searchingN = 0;
    _clusters  = 0; _cwStart   = 0; _cwBeats    = 0;
    _swapPaths.clear(); _swapBlocks.clear();
    for (var i = 0; i < _swapPhaseBuckets.length; i++) {
      _swapPhaseBuckets[i] = 0;
    }
    _swapOnDownbeat = 0; _swapOffDownbeat = 0;
  }

  void _resetSwapAnomalyState() {
    _lastSwapMs = 0;
    _burstWindowStartMs = 0;
    _burstCountInWindow = 0;
    _lastBurstEmitMs = 0;
  }

  void _log(Map<String, dynamic> entry, {int? nowMs}) {
    if (_startMs == null) return;
    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (_events.length >= _maxEvents) {
      if (_events.last['e'] != 'cap_reached') {
        _events.add({'t': ts - _startMs!, 'e': 'cap_reached', 'n': _maxEvents});
      }
      return;
    }
    entry['t'] = ts - _startMs!;
    _events.add(entry);
  }
}

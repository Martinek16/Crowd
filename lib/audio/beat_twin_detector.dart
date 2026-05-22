// Side-beat similarity gate.
//
// Some songs have a strong main beat plus a "twin" instrument hitting between
// the main beats — a snare on 2/4 in rock, a clap on the off-beat in house.
// When that twin is roughly equal in loudness and spacing to the main hit,
// listeners feel both as the rhythm and the visual should swap on both.
// When the twin is markedly softer (a typical hi-hat or ghost snare), it is
// just texture and the visual should hold.
//
// This detector watches the last few beat events, sorts them into the
// downbeat ("main") profile and the off-downbeat ("side") profile, and
// answers a single question: **is the side strong enough to deserve a swap?**
//
// Cost is O(1) per beat update and O(1) per query. There is no per-frame
// work — the SwapEffect only consults this when a real beat candidate is
// already on the table, so the data flow stays minimal.
library;

class BeatTwinDetector {
  static const int _ringSize = 8;

  // Parallel ring buffers — index `_head % _ringSize` is the next slot to
  // overwrite. We keep flat arrays rather than a List<class> to avoid GC
  // pressure on the hot beat path.
  final List<double> _osf = List<double>.filled(_ringSize, 0.0);
  final List<double> _ioi = List<double>.filled(_ringSize, 0.0);
  final List<bool>   _isMain = List<bool>.filled(_ringSize, false);
  int _count = 0;
  int _head = 0;
  int _lastBeatMs = 0;

  // Tunables — relaxed by default. The detector is *opinionated against*
  // false-positive twins (we'd rather skip a side than mistime a swap), but
  // it should not be so strict that genuine 2-and-4 backbeats are blocked.
  double _loudnessTolerance = 0.30; // side OSF must be within ±30 % of main
  double _ioiTolerance      = 0.20; // side IOI must be within ±20 % of main
  // Minimum samples in each bucket before we trust the comparison. Two of
  // each is enough to avoid a single rogue hit poisoning the average.
  int _minMain = 2;
  int _minSide = 2;
  // When we have no main samples yet (warmup / locked but downbeat not
  // observed), default to allowing side-beats so the visual does not freeze
  // for the first bar. Flips to `deny` once we have main data.
  bool _allowDuringWarmup = true;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _loudnessTolerance = (cfg['btd_loud_tol'] as num?)?.toDouble() ?? _loudnessTolerance;
    _ioiTolerance      = (cfg['btd_ioi_tol']  as num?)?.toDouble() ?? _ioiTolerance;
    _minMain           = (cfg['btd_min_main']  as num?)?.toInt()    ?? _minMain;
    _minSide           = (cfg['btd_min_side']  as num?)?.toInt()    ?? _minSide;
    final warmup = (cfg['btd_warmup_allow'] as num?)?.toDouble();
    if (warmup != null) _allowDuringWarmup = warmup >= 0.5;
  }

  /// Record a confirmed beat. Call once per BeatClock beat fire.
  ///
  /// [osfPeak]   — onset-strength peak that confirmed this beat (0..1).
  /// [nowMs]     — current timestamp.
  /// [isDownbeat] — true on bar position 0 (the "main" pulse).
  void recordBeat({
    required double osfPeak,
    required int nowMs,
    required bool isDownbeat,
  }) {
    final ioi = _lastBeatMs > 0 ? (nowMs - _lastBeatMs).toDouble() : 0.0;
    _lastBeatMs = nowMs;
    final i = _head % _ringSize;
    _osf[i]    = osfPeak;
    _ioi[i]    = ioi;
    _isMain[i] = isDownbeat;
    _head++;
    if (_count < _ringSize) _count++;
  }

  /// True when the recent side-beats are similar enough to the main beats
  /// that a side-beat swap would feel musical. False when sides are
  /// noticeably softer / shorter / longer than mains.
  ///
  /// Returns the warmup default while we have insufficient data so the
  /// visual is not silenced during the first bar of a new song.
  bool get sideAllowed {
    if (_count < (_minMain + _minSide)) return _allowDuringWarmup;

    double mainOsfSum = 0, mainIoiSum = 0;
    int mainN = 0;
    double sideOsfSum = 0, sideIoiSum = 0;
    int sideN = 0;

    final n = _count < _ringSize ? _count : _ringSize;
    for (var k = 0; k < n; k++) {
      // Skip the very first sample whose ioi is 0 (no previous beat).
      if (_ioi[k] <= 0) continue;
      if (_isMain[k]) {
        mainOsfSum += _osf[k];
        mainIoiSum += _ioi[k];
        mainN++;
      } else {
        sideOsfSum += _osf[k];
        sideIoiSum += _ioi[k];
        sideN++;
      }
    }
    if (mainN < _minMain || sideN < _minSide) return _allowDuringWarmup;

    final mainOsf = mainOsfSum / mainN;
    final mainIoi = mainIoiSum / mainN;
    final sideOsf = sideOsfSum / sideN;
    final sideIoi = sideIoiSum / sideN;
    if (mainOsf <= 0 || mainIoi <= 0) return _allowDuringWarmup;

    final loudRatio = (sideOsf - mainOsf).abs() / mainOsf;
    final ioiRatio  = (sideIoi - mainIoi).abs() / mainIoi;
    return loudRatio <= _loudnessTolerance && ioiRatio <= _ioiTolerance;
  }

  void reset() {
    _count = 0;
    _head = 0;
    _lastBeatMs = 0;
    for (var i = 0; i < _ringSize; i++) {
      _osf[i] = 0;
      _ioi[i] = 0;
      _isMain[i] = false;
    }
  }
}

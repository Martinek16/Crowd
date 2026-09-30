import 'dart:math';
import 'dart:typed_data';

import 'tempo_octave_arbiter.dart';

/// Detects musical tempo (BPM) and beat phase from audio onset/envelope data.
///
/// Uses Inter-Onset Interval (IOI) histogram for BPM detection, which is
/// 3-5x more stable than autocorrelation for TV speaker acoustic environments.
/// Tracks beat phase with prediction and self-correction.
///
/// Hot-path allocations eliminated:
///   - _onsetTimestamps: was `List<int>` + removeAt(0) → Int64List ring buffer
///   - _recentOnsets: was `List<double>` + removeAt(0) → Float64List ring buffer
class BeatDetector {
  // --- IOI Histogram BPM detection ---
  // O(1) ring buffer of recent onset timestamps (was List<int> + removeAt(0))
  static const int _maxOnsets = 24;
  final Int64List _onsetRing = Int64List(_maxOnsets);
  int _onsetRingHead = 0; // next write position
  int _onsetRingCount = 0;

  // IOI histogram: 5ms bins, range 250-2000ms (30-240 BPM)
  static const int _histMinMs = 250;
  static const int _histMaxMs = 2000;
  static const int _histBinMs = 5;
  static const int _histBins = (_histMaxMs - _histMinMs) ~/ _histBinMs;

  // Precomputed dance-music prior mask (90–145 BPM = 414–667ms).
  // Avoids recomputing 350 interval/BPM divisions on every IOI detection call.
  static final List<bool> _dancePrior = List.generate(_histBins, (i) {
    final intervalMs = _histMinMs + i * _histBinMs + _histBinMs / 2;
    final bpm = 60000.0 / intervalMs;
    return bpm >= 90.0 && bpm <= 145.0;
  });

  /// Octave-family fold + time hysteresis (dark-launched, toa_enabled=1).
  /// Public so AudioAnalyzer.applyRemoteConfig can fan config out to it.
  final TempoOctaveArbiter tempoOctaveArbiter = TempoOctaveArbiter();

  // ── High-band octave fold (hb_fold_*) — dark-launched, default OFF ────────
  // Motivation (v1.2.7 telemetry, sessions 8afe1241 + 3cc07561): BPM pinned
  // flat at 185/192 (= _maxBpm) for 7–22 min with p25=p50=p75 identical, while
  // comparable basic-style sessions breathed 75–115 BPM. Hypothesis: 8th-note
  // onsets dominate the IOI histogram at bootstrap, the detector commits the
  // 2× octave (~192 of true ~96), and octave stickiness then defends the wrong
  // lock. TempoOctaveArbiter cannot repair this — it folds challengers onto
  // the *current* tempo, so it would reinforce 192 against true-96 candidates.
  //
  // Mechanism: after histogram peak resolution, if the candidate BPM sits in
  // the high band (>= _hbFoldMinBpm) AND its half tempo lands in the dance
  // band [_hbFoldHalfMin, _hbFoldHalfMax] AND *consecutive* inter-onset
  // intervals at the half period carry meaningful support (count >= 2 and
  // >= _hbFoldMinFrac × the count at the candidate period), prefer the half
  // tempo.
  //
  // Why consecutive IOIs and not the histogram bin score: the histogram votes
  // with ALL onset pairs, so the 2×-period bin of any clean fast click is
  // automatically strong (second-order pairs) — a bin-score gate cannot
  // separate doubling from genuinely fast music (unit test caught exactly
  // this: a clean 180 click folded to 90). Consecutive IOIs can: a clean
  // 174 D&B click has essentially zero direct ~690 ms consecutive intervals,
  // while doubled material (hi-hat 8ths over a ~96 kick) keeps producing raw
  // quarter-note consecutive intervals whenever the 8th onset is missed.
  // The EVERY-BEAT mandate is therefore preserved for true fast tempos.
  bool _hbFoldEnabled = false;
  double _hbFoldMinBpm = 165.0;
  double _hbFoldMinFrac = 0.35;
  double _hbFoldHalfMin = 75.0;
  double _hbFoldHalfMax = 130.0;
  int _hbFoldCount = 0;

  /// Diagnostic: how many histogram windows folded high-band → half tempo.
  int get highBandFoldCount => _hbFoldCount;

  // BPM detection
  double _bpm = 0.0;
  double _bpmConfidence = 0.0;
  double _beatPhase = 0.0;
  bool _isBeat = false;

  // Beat tracking state
  double _lastBeatTime = 0.0; // ms
  double _beatInterval = 0.0; // ms between beats at current BPM
  double _adaptiveOnsetThreshold = 0.3;

  // Degradation relief (dgi_onset_relief · DegradationIndex, set per frame by
  // AudioAnalyzer). Applied at the onset COMPARE only — the stored adaptive
  // threshold and its median loop stay untouched, so telemetry and the
  // adaptation dynamics are identical. 1.0 = legacy behaviour.
  double _degradationThreshMult = 1.0;
  set degradationThreshMult(double v) =>
      _degradationThreshMult = v.clamp(0.5, 1.0);

  // Beat prediction & self-correction
  int _predictedBeatsWithoutOnset = 0;
  double _lastOnsetTime = 0.0;
  double _phaseError = 0.0;
  // After a BPM snap (tempo change), suppress the next predicted beat so
  // the phase grid can re-lock to an onset before firing again.
  bool _suppressNextBeat = false;

  // Debounced tempo-snap. A big tempo change (ratio outside the smooth
  // ±25% band — i.e. an octave error or a true section change) must be
  // confirmed across several consecutive windows before it overwrites the
  // locked BPM. A single noisy histogram frame (octave double/half, a
  // transient) must NOT reset the whole beat grid: that grid shift is what
  // drives the swap-burst storm. Genuine tempo changes sustain and still
  // snap within [_snapConfirmWindows] windows; lone outliers are dropped.
  double _pendingSnapBpm = 0.0;
  int _pendingSnapCount = 0;
  // Remote-configurable (bd_* keys, see applyRemoteConfig). Defaults are the
  // long-standing tuned values; nothing changes without a config push.
  double _snapConfFloor = 0.62;
  int _snapConfirmWindows = 3;

  // Beat-emission hysteresis: armed when confidence rises above 0.42,
  // disarmed only when it falls below 0.25. Wild-venue telemetry shows
  // confidence averages ~0.31 and oscillates around any single gate value —
  // a hard >0.42 check made predicted beats flicker on/off on steady music
  // (the intermittent missed-beat symptom). The missed-beat halving in
  // _updateBeatPhase still collapses confidence quickly when onsets truly
  // vanish, so an armed grid cannot run away from the music.
  bool _beatEmissionArmed = false;
  double _emitArmConf = 0.42;
  double _emitDisarmConf = 0.25;

  // Remote-configurable onset gating (bd_* keys):
  // env gate (onset must exceed env × gate), adaptive-threshold ceiling,
  // dynamic onset-gap fraction of beat interval, BPM-memory match tolerance.
  double _envGate = 0.30;
  double _adaptiveCeiling = 0.55;
  double _onsetGapFrac = 0.45;
  double _memMatchTol = 0.12;

  // Configuration
  // Range widened 60→40 to track slow ballads/ambient (≈45–55 BPM).
  //
  // NOT const since 2026-07-30: the `bpm_range_min` / `bpm_range_max` columns
  // have existed in dsp_version_config since the beginning but were never wired
  // to anything, so the ceiling was effectively hard-coded. That mattered:
  // field session 880ea8ab ran on ~190 BPM material, which sits one BPM under
  // this 192 ceiling, so the IOI histogram was permanently at its clamp,
  // [isRailed] read true, and `aa_railed_ioi_guard` handed the grid to the
  // native estimator — which was stuck at 70 BPM for 65 % of the session while
  // Dart correctly reported 190 in 100 % of windows. A ceiling that the real
  // material reaches is not a safety rail, it is a bug generator.
  //
  // Static because a raised ceiling is a fleet-wide decision, not per-instance,
  // and [kMaxBpm] is read statically by AudioAnalyzer. Defaults unchanged, so
  // an absent column is bit-exact with before.
  static const double _defaultMinBpm = 40.0;
  static const double _defaultMaxBpm = 192.0;
  static double _minBpm = _defaultMinBpm;
  static double _maxBpm = _defaultMaxBpm;

  /// Back to the compiled range. Because the range is static it outlives every
  /// detector: a second show in the same process starts on the previous row's
  /// `bpm_range_*` until its own row arrives. The eval calls this before every
  /// run so two runs of the same audio start from the same state (SPEC R7).
  static void resetBpmRange() {
    _minBpm = _defaultMinBpm;
    _maxBpm = _defaultMaxBpm;
  }
  static const double _bpmSmoothing = 0.80;
  static const double _thresholdSmoothing = 0.90;
  static const int _maxMissedBeats = 6;
  static const double _phaseSnapWindow = 0.15;
  static const double _phaseCorrectionStrength = 0.5;

  // Onset median tracking — O(1) ring (was List<double> + removeAt(0))
  static const int _medianWindowSize = 40;
  final Float64List _recentOnsetRing = Float64List(_medianWindowSize);
  int _recentOnsetHead = 0;
  int _recentOnsetCount = 0;
  // Scratch buffer reused for sorting (avoids allocation on every median computation)
  final Float64List _sortScratch = Float64List(_medianWindowSize);

  // Scratch buffers for IOI histogram — pre-allocated to avoid hot-path heap
  // allocation at ~40 Hz.  Both are fully overwritten before each use.
  final Float64List _histogram = Float64List(_histBins);
  final Float64List _smoothed = Float64List(_histBins);

  // Scratch buffers for _resolveHistogramPeak — replaces Set<int> heap allocation
  // per onset event. _candidatesSeen provides O(1) dedup; _candidatesScratch is
  // the ordered list iterated during candidate scoring.
  final List<int> _candidatesScratch = List.filled(_histBins, 0, growable: false);
  final List<bool> _candidatesSeen = List.filled(_histBins, false, growable: false);
  int _candidatesCount = 0;

  // Dynamic onset gap: base 40ms, adapts to beat interval
  double _minOnsetGapMs = 40.0;

  // ── Venue calibration inputs ──────────────────────────────────────────────
  // Set by AudioAnalyzer once VenueCalibrator finishes. Kept at safe defaults
  // until then so the detector works correctly before calibration completes.

  /// Multiplier on the adaptive onset threshold.
  /// Loud venues get > 1.0 (harder to trigger) to suppress crowd noise.
  /// Quiet venues get < 1.0 (easier to trigger) to catch soft transients.
  double _sensitivityMultiplier = 1.0;

  /// Exponential decay base for BPM confidence when beats are missed.
  /// Range 0.75–0.97. Lower = confidence falls faster.
  /// Raised 0.88→0.92→0.94: telemetry (1.0.6) shows bpm_conf trending down.
  /// At conf=0.35 after 5 missed beats:
  ///   0.92: 0.35 × 0.92^5 = 0.253   0.94: 0.35 × 0.94^5 = 0.274
  /// The extra headroom keeps the beat grid alive through short breakdowns.
  double _bpmDecayBase = 0.94;

  // BPM memory: holds last confident tempo for fast re-lock after breakdown.
  // When confidence is lost and new onsets appear, checked for period match.
  double _memorizedBpm = 0.0;
  int _memorizedOnsetCount = 0;

  // Adaptive phase snap window.
  // Normally 0.15 (15% of beat). Widened to 0.30 after a BPM snap so the
  // phase grid re-locks faster when the new tempo starts playing.
  double _currentSnapWindow = _phaseSnapWindow;

  // Remote config overrides (null = use static const defaults).
  double? _phaseCorrectionOverride;
  int?    _maxMissedBeatsOverride;

  // Set by [process] each frame; used by [_updateBeatPhase] to skip the
  // missed-beat counter during silence so BPM confidence doesn't decay during
  // breakdowns (the 35-second freeze in TC53E session lost all confidence).
  bool _lastFrameSilent = false;

  // Soft-passage context (falling volume / break section, music still present).
  // Missed predicted beats accumulate at half rate while true — quiet sections
  // legitimately have sparse onsets, and the tempo almost always resumes
  // unchanged when the section ends.
  bool _lastFrameSoft = false;
  bool _softMissToggle = false;

  /// Native tempo hints for the current frame (set in [process], cleared at end).
  double? _ioiNativeBpm;
  double? _ioiNativeConf;

  double get bpm => _bpm;
  double get bpmConfidence => _bpmConfidence;
  /// Current adaptive onset detection threshold (0–1).
  /// Rises in noisy/loud venues, falls in quiet ones.
  /// Logged in beat_sample events to diagnose missed-beat episodes.
  double get adaptiveOnsetThreshold => _adaptiveOnsetThreshold;
  double get beatPhase => _beatPhase;
  bool get isBeat => _isBeat;

  /// Number of onset timestamps currently in the IOI buffer (max 24).
  int get onsetBufferCount => _onsetRingCount;

  // ── Config constants exposed for telemetry ────────────────────────────────
  // These let SupabaseService record the exact parameter values that were
  // active when a session ran, enabling A/B comparison across app versions.
  static double get kMinBpm             => _minBpm;
  static double get kMaxBpm             => _maxBpm;

  /// True while the IOI histogram is pinned at its own upper clamp.
  ///
  /// A railed histogram is NOT a tempo estimate — it is the estimator running
  /// out of range. Every interval faster than the clamp collapses onto the
  /// same value, so the intervals "agree" with each other and the confidence
  /// it reports is an artifact of the clamp rather than evidence. Field
  /// session 07-29 09:51 sat at dart_bpm 192.0 (the exact `bpm_range_max`)
  /// for the whole session while the native source correctly tracked 110.
  bool get isRailed => _bpm >= _maxBpm - 1.0;
  static double get kBpmSmoothing       => _bpmSmoothing;
  static double get kBpmDecayBase       => 0.94; // raised 0.88→0.92→0.94
  static int    get kMaxMissedBeats     => _maxMissedBeats;
  static double get kPhaseSnapWindow    => _phaseSnapWindow;
  static double get kPhaseCorrection    => _phaseCorrectionStrength;

  /// Apply venue calibration: onset sensitivity multiplier (VenueCalibrator output).
  void setSensitivity(double multiplier) {
    _sensitivityMultiplier = multiplier.clamp(0.5, 2.0);
  }

  /// Apply venue calibration: BPM confidence decay base (VenueCalibrator output).
  void setBpmDecayBase(double base) {
    _bpmDecayBase = base.clamp(0.75, 0.97);
  }

  /// Override base onset threshold (remote config from dsp_version_config).
  void setBaseThreshold(double base) {
    _adaptiveOnsetThreshold = base.clamp(0.20, 0.80);
  }

  /// Override phase snap window (remote config).
  void setPhaseSnapWindow(double win) {
    _currentSnapWindow = win.clamp(0.05, 0.40);
  }

  /// Override phase correction strength (remote config).
  void setPhaseCorrection(double strength) {
    // _phaseCorrectionStrength is a static const — apply via instance field
    _phaseCorrectionOverride = strength.clamp(0.1, 1.0);
  }

  /// Override max missed beats before confidence drops to zero (remote config).
  void setMaxMissedBeats(int n) {
    _maxMissedBeatsOverride = n.clamp(2, 20);
  }

  /// IOI confidence acceptance floor: histogram BPM updates below this
  /// confidence are rejected. Tunable via remote config (`conf_accept`).
  double _confAcceptFloor = 0.4;

  /// Override IOI confidence acceptance floor (remote config).
  void setConfAcceptFloor(double floor) {
    _confAcceptFloor = floor.clamp(0.25, 0.60);
  }

  /// Process a new audio frame. Call at feature rate (30-60Hz).
  ///
  /// [nativeBpmHint] / [nativeConfHint] — resonant filter bank tempo when
  /// available; used to resolve IOI octave ambiguity (half/double BPM).
  /// [isSilent] — true when the audio gating mask is below 0.15 (music absent).
  /// When silent the missed-beat counter is held at zero so confidence does not
  /// decay during breakdowns and the clock re-locks faster when music returns.
  /// [isSoftPassage] — true when the volume is falling or a break section is
  /// active (music quiet but NOT absent). Missed beats accumulate at half rate
  /// so a fade-out cannot halve confidence as fast as a genuine tempo loss.
  void process(
    double onset,
    double env,
    int timestampMs, {
    double? nativeBpmHint,
    double? nativeConfHint,
    bool isSilent = false,
    bool isSoftPassage = false,
  }) {
    _lastFrameSilent = isSilent;
    _lastFrameSoft = isSoftPassage;
    _ioiNativeBpm = nativeBpmHint;
    _ioiNativeConf = nativeConfHint;
    _updateAdaptiveThreshold(onset);

    // Dynamic onset gap: max(50ms, 0.45 × beat interval)
    // Wider window suppresses double-kick false onsets (e.g. kick+snare 60ms apart).
    // 45% was deliberately loosened from 50% to catch soft kick drums in loud mixes —
    // snare intervals at 130+ BPM (≈231ms) fall below histMinMs=250ms so they do not
    // enter the IOI histogram regardless of gap setting.
    _minOnsetGapMs = _beatInterval > 0
        ? max(50.0, _beatInterval * _onsetGapFrac)
        : 50.0;

    // Detect onset event with dynamic reverb suppression
    final timeSinceLastOnset = timestampMs - _lastOnsetTime;
    // Loosen env gate: kick drums in a loud sustained mix can have
    // onset < 50% of envelope — dropping to 30% catches them.
    final isOnset = onset >= _adaptiveOnsetThreshold * _degradationThreshMult &&
        onset > env * _envGate &&
        timeSinceLastOnset >= _minOnsetGapMs;

    if (isOnset) {
      // BPM memory re-lock: before updating _lastOnsetTime, check if this
      // onset matches the memorized BPM (fast re-lock after breakdown).
      if (_bpmConfidence < 0.25 && _memorizedBpm > 0.0 && _lastOnsetTime > 0) {
        final interval = timestampMs - _lastOnsetTime;
        final expected = 60000.0 / _memorizedBpm;
        final ratio = interval / expected;
        // Match 1×, 2×, or ½× beat interval (handles syncopation/half-time)
        // Half-time tolerance scales with the base tolerance (⅔ ratio keeps
        // the historical 0.12 → 0.08 relationship under remote tuning).
        final matches = (ratio - 1.0).abs() < _memMatchTol ||
            (ratio - 2.0).abs() < _memMatchTol ||
            (ratio - 0.5).abs() < _memMatchTol * (2.0 / 3.0);
        if (matches) {
          _memorizedOnsetCount++;
          if (_memorizedOnsetCount >= 2) {
            // 2 matching onsets → restore from memory
            _bpm = _memorizedBpm;
            _beatInterval = expected;
            _bpmConfidence = 0.58;
            _memorizedOnsetCount = 0;
            _lastBeatTime = timestampMs.toDouble();
            _beatPhase = 0.0;
          }
        } else {
          _memorizedOnsetCount = 0;
        }
      }

      _lastOnsetTime = timestampMs.toDouble();

      // Record onset timestamp into O(1) ring buffer
      _onsetRing[_onsetRingHead] = timestampMs;
      _onsetRingHead = (_onsetRingHead + 1) % _maxOnsets;
      if (_onsetRingCount < _maxOnsets) _onsetRingCount++;

      // Run BPM detection when we have enough onsets
      if (_onsetRingCount >= 4) {
        _detectBpmFromIOI(timestampMs);
      }
    }

    // Track beat phase with prediction
    _updateBeatPhase(timestampMs, isOnset);
    _ioiNativeBpm = null;
    _ioiNativeConf = null;
  }

  /// Update adaptive onset threshold using running median.
  /// Uses O(1) ring buffer; scratch array reused for sort (no heap allocation).
  void _updateAdaptiveThreshold(double onset) {
    _recentOnsetRing[_recentOnsetHead] = onset;
    _recentOnsetHead = (_recentOnsetHead + 1) % _medianWindowSize;
    if (_recentOnsetCount < _medianWindowSize) _recentOnsetCount++;

    if (_recentOnsetCount >= 10) {
      // Copy ring contents into scratch buffer in chronological order for sort
      final oldest = (_recentOnsetHead - _recentOnsetCount + _medianWindowSize * 2) % _medianWindowSize;
      for (int k = 0; k < _recentOnsetCount; k++) {
        _sortScratch[k] = _recentOnsetRing[(oldest + k) % _medianWindowSize];
      }
      // Inline insertion sort — zero allocation, identical result to .sort().
      // Float64List.view(...).sort() creates a new Dart object on the heap every
      // frame even though the buffer is shared; this avoids that GC pressure.
      for (int i = 1; i < _recentOnsetCount; i++) {
        final key = _sortScratch[i];
        int j = i - 1;
        while (j >= 0 && _sortScratch[j] > key) {
          _sortScratch[j + 1] = _sortScratch[j];
          j--;
        }
        _sortScratch[j + 1] = key;
      }
      final median = _sortScratch[_recentOnsetCount ~/ 2];
      // Scale by venue calibration: loud venues raise the bar to suppress noise.
      final rawThreshold = (median * 1.5 + 0.05).clamp(0.04, 0.6);
      // Ceiling lowered 0.75 → 0.55 after TC53E telemetry showed runaway
      // climb to 0.75 caused real beats to be missed in last 6 min of a 12 min
      // session. 0.55 still suppresses crowd noise but leaves headroom for
      // genuine kicks (typical kick OSF in mixed music ≈0.45–0.65).
      var newThreshold =
          (rawThreshold * _sensitivityMultiplier).clamp(0.04, _adaptiveCeiling);
      // Anti-runaway: when BPM confidence has collapsed, raising the threshold
      // further only deepens the failure — beats are already not confirming.
      // Freeze growth (allow only decay) until confidence recovers.
      if (_bpmConfidence < 0.30 && newThreshold > _adaptiveOnsetThreshold) {
        newThreshold = _adaptiveOnsetThreshold;
      }
      _adaptiveOnsetThreshold = _adaptiveOnsetThreshold * _thresholdSmoothing +
          newThreshold * (1 - _thresholdSmoothing);
    }
  }

  /// IOI Histogram BPM detection.
  /// Much more stable than autocorrelation for TV speaker environments.
  void _detectBpmFromIOI(int timestampMs) {
    if (_onsetRingCount < 4) return;

    // Build histogram of all inter-onset intervals (reuse pre-allocated buffer)
    _histogram.fillRange(0, _histBins, 0.0);
    final histogram = _histogram;

    // Iterate ring in chronological order (oldest → newest)
    final oldest = (_onsetRingHead - _onsetRingCount + _maxOnsets * 2) % _maxOnsets;
    for (int i = 0; i < _onsetRingCount; i++) {
      final ti = _onsetRing[(oldest + i) % _maxOnsets];
      for (int j = i + 1; j < _onsetRingCount; j++) {
        final interval = _onsetRing[(oldest + j) % _maxOnsets] - ti;
        if (interval < _histMinMs || interval > _histMaxMs) continue;

        final bin = (interval - _histMinMs) ~/ _histBinMs;
        if (bin >= 0 && bin < _histBins) {
          // Weight by recency: recent intervals count more
          final recencyWeight = (j + i) / (2.0 * _onsetRingCount);
          histogram[bin] += 0.5 + recencyWeight * 0.5;

          // Also vote for integer multiples/divisors (harmonic support)
          // Half interval (double BPM)
          final halfInterval = interval ~/ 2;
          if (halfInterval >= _histMinMs && halfInterval <= _histMaxMs) {
            final halfBin = (halfInterval - _histMinMs) ~/ _histBinMs;
            if (halfBin >= 0 && halfBin < _histBins) {
              histogram[halfBin] += 0.3 * (0.5 + recencyWeight * 0.5);
            }
          }

          // Double interval (half BPM)
          // Weight halved from 0.3→0.15: the half-BPM harmonic was accumulating
          // enough votes to beat the dance prior on halftime material (TC53E session:
          // 55.8 BPM wins despite music at ~112 BPM). Keep the vote so the histogram
          // still has harmonic awareness but not enough to override the primary peak.
          final doubleInterval = interval * 2;
          if (doubleInterval >= _histMinMs && doubleInterval <= _histMaxMs) {
            final doubleBin = (doubleInterval - _histMinMs) ~/ _histBinMs;
            if (doubleBin >= 0 && doubleBin < _histBins) {
              histogram[doubleBin] += 0.15 * (0.5 + recencyWeight * 0.5);
            }
          }
        }
      }
    }

    // Smooth histogram (3-bin moving average for bin noise; reuse pre-allocated buffer)
    _smoothed.fillRange(0, _histBins, 0.0);
    final smoothed = _smoothed;
    for (int i = 1; i < _histBins - 1; i++) {
      smoothed[i] = (histogram[i - 1] + histogram[i] * 2 + histogram[i + 1]) / 4.0;
    }
    smoothed[0] = histogram[0];
    smoothed[_histBins - 1] = histogram[_histBins - 1];

    // Apply a gentle prior for dance music BPM range (90–145 BPM = 414–667 ms).
    // Bins in this range get a 20% boost so ambiguous histograms prefer the
    // groove zone over harmonics at 60 BPM or 180 BPM.
    // Uses precomputed _dancePrior to avoid 350 float divisions per call.
    for (int i = 0; i < _histBins; i++) {
      if (_dancePrior[i]) smoothed[i] *= 1.20;
    }

    // Out-of-band exclusion (2026-08-13) + sub-tempo penalty, one pass.
    //
    // The histogram spans 30–240 BPM but the detector's output is clamped to
    // [_minBpm, _maxBpm]. A bin outside the rails could therefore win the peak
    // search and then be clamped, which reports the RAIL as if it were a
    // measurement: session 8f6edc9b read dbpm exactly 192.0 (= bpm_range_max)
    // in 84 of 84 windows, 13.9 min, at dconf 0.31–0.39. Worse, the clamped
    // value is what _applyHighBandFold below derives its candidate period
    // from, so the octave-repair path was measuring inter-onset support at a
    // period the music never had — the ceiling disabled its own escape hatch.
    // Zeroing also drops those bins from _resolveHistogramPeak's candidate
    // scan, which is score-based.
    //
    // Sub-tempo penalty: suppress bins below 70 BPM (half-time of 140 BPM).
    // Even with the halved harmonic weight above, deep-sub bins can still
    // accumulate enough votes on halftime material to beat the dance prior.
    // A ×0.55 discount pushes the half-time trap below the in-range peak.
    for (int i = 0; i < _histBins; i++) {
      final bpm = 60000.0 / (_histMinMs + i * _histBinMs + _histBinMs / 2);
      if (bpm < _minBpm || bpm > _maxBpm) {
        smoothed[i] = 0.0;
      } else if (bpm < 70.0) {
        smoothed[i] *= 0.55;
      }
    }

    // Find peak bin
    double bestScore = 0;
    int bestBin = 0;
    double totalScore = 0;
    for (int i = 0; i < _histBins; i++) {
      totalScore += smoothed[i];
      if (smoothed[i] > bestScore) {
        bestScore = smoothed[i];
        bestBin = i;
      }
    }

    if (bestScore <= 0) return;

    final resolvedBin =
        _resolveHistogramPeak(smoothed, bestBin, bestScore, _ioiNativeBpm, _ioiNativeConf);

    // Convert bin to BPM
    final intervalMs = _histMinMs + resolvedBin * _histBinMs + _histBinMs / 2;
    // High-band octave fold (dark-launched): prefer the half tempo when
    // consecutive IOIs prove direct support at the half period. Runs before
    // the arbiter so a fresh bootstrap commits the folded tempo directly, and
    // BEFORE the rail clamp so its candidate period is the one the histogram
    // actually found — a clamped input made it search for support at a period
    // the music never had (see the band-exclusion note above).
    var rawDetectedBpm =
        _applyHighBandFold(60000.0 / intervalMs).clamp(_minBpm, _maxBpm);

    // Confidence: peak strength relative to total histogram energy
    final confidence = totalScore > 0
        ? (bestScore / (totalScore * 0.1 + bestScore * 0.5)).clamp(0.0, 1.0)
        : 0.0;

    // Octave arbiter: fold 2x/1.5x/3x family candidates back onto the current
    // tempo unless the challenger octave has dominated long enough (time
    // hysteresis). No-op while disabled or during bootstrap (_bpm == 0).
    final detectedBpm = tempoOctaveArbiter
        .process(rawDetectedBpm, confidence, timestampMs, _bpm)
        .clamp(_minBpm, _maxBpm);

    // Only update BPM when confidence is reasonable. During bootstrap
    // (_bpm == 0) the floor is relaxed by 15% (0.40 → 0.34 at default) so
    // weak venues — telemetry shows avg conf ~0.31 in the wild — can achieve
    // an initial lock; once a tempo exists the full floor guards against
    // octave/noise takeover.
    final acceptFloor = _bpm == 0 ? _confAcceptFloor * 0.85 : _confAcceptFloor;
    if (confidence < acceptFloor) {
      // Low confidence — decay existing confidence
      _bpmConfidence *= 0.95;
      return;
    }

    // Smooth BPM update — adaptive: fast convergence when uncertain, stable when locked
    if (_bpm == 0) {
      _bpm = detectedBpm;
    } else {
      final ratio = detectedBpm / _bpm;
      if (ratio > 0.75 && ratio < 1.25) {
        // Adaptive smoothing: low confidence → learn fast; high confidence → hold steady
        final smooth = _bpmConfidence > 0.65 ? _bpmSmoothing : 0.45;
        _bpm = _bpm * smooth + detectedBpm * (1 - smooth);
        // A frame inside the smooth band invalidates any pending big-jump
        // candidate — the tempo is clearly still near the current lock.
        _pendingSnapCount = 0;
        _pendingSnapBpm = 0.0;
      } else if (confidence > _snapConfFloor) {
        // Big tempo change — debounce it. Only commit when the new tempo
        // repeats across consecutive windows; a lone high-conf outlier
        // (octave error, transient) must not reset the grid.
        final agrees = _pendingSnapBpm > 0 &&
            (detectedBpm / _pendingSnapBpm) > 0.92 &&
            (detectedBpm / _pendingSnapBpm) < 1.08;
        if (agrees) {
          _pendingSnapCount++;
        } else {
          _pendingSnapBpm = detectedBpm;
          _pendingSnapCount = 1;
        }
        if (_pendingSnapCount >= _snapConfirmWindows) {
          // Confirmed tempo change — snap.
          _bpm = detectedBpm;
          _predictedBeatsWithoutOnset = 0;
          // Phase grid is now wrong — suppress next predicted beat until an
          // onset re-locks the phase, preventing a spurious color swap.
          _suppressNextBeat = true;
          // Widen snap window so the first onset at the new tempo re-locks fast.
          _currentSnapWindow = 0.30;
          _pendingSnapCount = 0;
          _pendingSnapBpm = 0.0;
        }
      }
    }

    _beatInterval = 60000.0 / _bpm;

    // Persist tempo to memory when confidence is reliable.
    // Used to fast re-lock after a breakdown section.
    if (_bpmConfidence > 0.65) {
      _memorizedBpm = _bpm;
    }

    // Confidence with decay for unconfirmed predictions.
    // _bpmDecayBase is venue-calibrated: quiet venues decay slower (0.92),
    // loud venues decay faster (0.83) to flush bad locks quickly.
    final decayFactor = _predictedBeatsWithoutOnset > 2
        ? pow(_bpmDecayBase, _predictedBeatsWithoutOnset - 2).toDouble()
        : 1.0;
    _bpmConfidence = (confidence * decayFactor).clamp(0.0, 1.0);
  }

  /// High-band → half-tempo fold. Returns [bpm] unchanged unless enabled and
  /// all evidence gates pass (see field-block doc-comment for the rationale).
  ///
  /// Evidence source is *consecutive* inter-onset intervals from the onset
  /// ring, NOT histogram bins — the histogram's 2×-period bin is always strong
  /// on fast material (second-order pairs), so only direct adjacent intervals
  /// at the half period can distinguish doubling from genuinely fast music.
  double _applyHighBandFold(double bpm) {
    if (!_hbFoldEnabled) return bpm;
    if (bpm < _hbFoldMinBpm) return bpm;
    final halfBpm = bpm / 2.0;
    if (halfBpm < _hbFoldHalfMin || halfBpm > _hbFoldHalfMax) return bpm;
    if (halfBpm < _minBpm) return bpm;
    final candMs = 60000.0 / bpm;
    final halfMs = candMs * 2.0;
    int candCount = 0;
    int halfCount = 0;
    final oldest =
        (_onsetRingHead - _onsetRingCount + _maxOnsets * 2) % _maxOnsets;
    for (int i = 1; i < _onsetRingCount; i++) {
      final prev = _onsetRing[(oldest + i - 1) % _maxOnsets];
      final cur = _onsetRing[(oldest + i) % _maxOnsets];
      final ioi = (cur - prev).toDouble();
      if ((ioi - candMs).abs() <= candMs * 0.10) {
        candCount++;
      } else if ((ioi - halfMs).abs() <= halfMs * 0.10) {
        halfCount++;
      }
    }
    // Require at least two direct half-period intervals (one could be a
    // single dropped onset) and a meaningful share vs the fast-grid count.
    if (halfCount < 2) return bpm;
    if (halfCount < candCount * _hbFoldMinFrac) return bpm;
    _hbFoldCount++;
    return halfBpm;
  }

  /// Remote-config entry point for detector-owned keys (hb_fold_*, bd_*).
  /// Every key is clamped; the enable flag is numeric (>= 0.5 ⇒ on).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    // NaN/Infinity guard: clamp() propagates NaN, which would silently kill
    // onset gating for the whole session — skip non-finite (and non-numeric,
    // e.g. a stray string in the JSONB row) values instead.
    double? fin(String key) {
      final raw = cfg[key];
      if (raw is! num) return null;
      final v = raw.toDouble();
      return v.isFinite ? v : null;
    }

    // Tempo rails (2026-07-30). Clamped so a bad remote value can neither
    // invert the range nor open it so wide that octave errors become free:
    // min 30–100, max 150–260, and max is additionally forced above min.
    final rMin = fin('bpm_range_min');
    if (rMin != null) _minBpm = rMin.clamp(30.0, 100.0);
    final rMax = fin('bpm_range_max');
    if (rMax != null) {
      _maxBpm = rMax.clamp(150.0, 260.0);
      if (_maxBpm <= _minBpm + 20.0) _maxBpm = _minBpm + 20.0;
    }

    final snapFloor = fin('bd_snap_conf_floor');
    if (snapFloor != null) _snapConfFloor = snapFloor.clamp(0.50, 0.80);
    final snapWin = fin('bd_snap_confirm_windows');
    if (snapWin != null) _snapConfirmWindows = snapWin.round().clamp(2, 6);
    final armConf = fin('bd_emit_arm_conf');
    if (armConf != null) _emitArmConf = armConf.clamp(0.30, 0.60);
    final disarmConf = fin('bd_emit_disarm_conf');
    if (disarmConf != null) _emitDisarmConf = disarmConf.clamp(0.10, 0.40);
    if (_emitDisarmConf >= _emitArmConf) {
      _emitDisarmConf = _emitArmConf - 0.05;
    }
    final envGate = fin('bd_env_gate');
    if (envGate != null) _envGate = envGate.clamp(0.15, 0.60);
    final ceiling = fin('bd_adaptive_ceiling');
    if (ceiling != null) _adaptiveCeiling = ceiling.clamp(0.40, 0.80);
    final gapFrac = fin('bd_onset_gap_frac');
    if (gapFrac != null) _onsetGapFrac = gapFrac.clamp(0.30, 0.60);
    final memTol = fin('bd_mem_match_tol');
    if (memTol != null) _memMatchTol = memTol.clamp(0.06, 0.20);
    final en = (cfg['hb_fold_enabled'] as num?)?.toDouble();
    if (en != null) _hbFoldEnabled = en >= 0.5;
    final minBpm = (cfg['hb_fold_min_bpm'] as num?)?.toDouble();
    if (minBpm != null) _hbFoldMinBpm = minBpm.clamp(140.0, 200.0);
    final frac = (cfg['hb_fold_min_frac'] as num?)?.toDouble();
    if (frac != null) _hbFoldMinFrac = frac.clamp(0.15, 0.90);
    final halfMin = (cfg['hb_fold_half_min'] as num?)?.toDouble();
    if (halfMin != null) _hbFoldHalfMin = halfMin.clamp(60.0, 100.0);
    final halfMax = (cfg['hb_fold_half_max'] as num?)?.toDouble();
    if (halfMax != null) _hbFoldHalfMax = halfMax.clamp(100.0, 160.0);
    if (_hbFoldHalfMin >= _hbFoldHalfMax) {
      _hbFoldHalfMax = _hbFoldHalfMin + 10.0;
    }
  }

  /// When the IOI histogram is ambiguous (octave / hi-hat doubling), pick the
  /// bin closest to native tempo or prior [_bpm] instead of the raw peak.
  int _resolveHistogramPeak(
    Float64List smoothed,
    int bestBin,
    double bestScore,
    double? nativeBpm,
    double? nativeConf,
  ) {
    final centerMs = _histMinMs + bestBin * _histBinMs + _histBinMs / 2;

    // Reset scratch set (clear only positions we used last call via _candidatesSeen)
    for (int ci = 0; ci < _candidatesCount; ci++) {
      _candidatesSeen[_candidatesScratch[ci]] = false;
    }
    _candidatesCount = 0;
    _candidatesSeen[bestBin] = true;
    _candidatesScratch[_candidatesCount++] = bestBin;

    for (final mult in const [0.5, 2.0]) {
      final otherMs = centerMs * mult;
      if (otherMs < _histMinMs || otherMs > _histMaxMs) continue;
      final ob = ((otherMs - _histMinMs) / _histBinMs).round().clamp(0, _histBins - 1);
      if (smoothed[ob] > bestScore * 0.48 && !_candidatesSeen[ob]) {
        _candidatesSeen[ob] = true;
        _candidatesScratch[_candidatesCount++] = ob;
      }
    }

    for (int i = 0; i < _histBins; i++) {
      if ((i - bestBin).abs() <= 3) continue;
      if (smoothed[i] > bestScore * 0.42 && !_candidatesSeen[i]) {
        _candidatesSeen[i] = true;
        _candidatesScratch[_candidatesCount++] = i;
      }
    }

    if (_candidatesCount == 1) return bestBin;

    final hasNative = nativeBpm != null &&
        nativeBpm > 0 &&
        nativeConf != null &&
        nativeConf > 0.12;

    var best = bestBin;
    var bestDist = double.infinity;
    var bestPeak = smoothed[bestBin];
    for (int ci = 0; ci < _candidatesCount; ci++) {
      final bin = _candidatesScratch[ci];
      final ms = _histMinMs + bin * _histBinMs + _histBinMs / 2;
      final bpm = (60000.0 / ms).clamp(_minBpm, _maxBpm);
      final dist = hasNative
          ? (bpm - nativeBpm).abs()
          : _bpm > 0
              ? (bpm - _bpm).abs()
              : -smoothed[bin];
      final s = smoothed[bin];
      if (dist < bestDist - 1e-6) {
        best = bin;
        bestDist = dist;
        bestPeak = s;
      } else if ((dist - bestDist).abs() < 1e-6 && s > bestPeak) {
        best = bin;
        bestPeak = s;
      }
    }

    // Octave stickiness: once we have any established BPM, refuse to jump to
    // the half/double octave unless the new bin's score *dominates* the current
    // octave's bin by ≥2.5×. Prevents the BPM ping-pong (55↔112, 79↔168…)
    // v1.1.1 fix: gate lowered 0.15 → 0.05. Session d2f7e182 showed 411
    // bpm_jumps (median conf 0.23, 257 with conf<0.42) — most octave flapping
    // happened in the low-conf regime where the old 0.15 gate disabled
    // stickiness exactly when we needed it most. The 2.5× dominance check is
    // unchanged, so genuine tempo doubles/halves can still pass on strong
    // evidence.
    if (_bpm > 0 && _bpmConfidence > 0.05 && best != bestBin) {
      final bestMs = _histMinMs + best * _histBinMs + _histBinMs / 2;
      final bestBpmCandidate = 60000.0 / bestMs;
      final ratio = bestBpmCandidate / _bpm;
      final isOctaveJump = (ratio > 1.7 && ratio < 2.3) ||
                            (ratio > 0.43 && ratio < 0.58);
      if (isOctaveJump) {
        // Find bin closest to current _bpm (the "stay" option).
        final currentMs = 60000.0 / _bpm;
        final stayBin = ((currentMs - _histMinMs) / _histBinMs)
            .round()
            .clamp(0, _histBins - 1);
        final stayScore = smoothed[stayBin];
        final jumpScore = smoothed[best];
        // Require strong dominance to switch octave; otherwise stay.
        // v1.1.1 follow-up: adaptive dominance gate. In low-confidence regime
        // (<0.3) the histogram is noisy and 2.5× dominance is easy to satisfy
        // spuriously — observed sessions showed up to 42 octave-jumps/min.
        // Raise the bar to 3.5× when confidence is low, keep 2.5× when high.
        final dominanceGate = _bpmConfidence < 0.3 ? 3.5 : 2.5;
        if (jumpScore < stayScore * dominanceGate) {
          return stayBin;
        }
      }
    }

    return best;
  }

  /// Update beat phase tracking with prediction and self-correction.
  void _updateBeatPhase(int timestampMs, bool isOnset) {
    _isBeat = false;

    if (_beatInterval <= 0) {
      if (isOnset) {
        _isBeat = true;
        _beatPhase = 0.0;
        _lastBeatTime = timestampMs.toDouble();
      }
      return;
    }

    final elapsed = timestampMs - _lastBeatTime;
    _beatPhase = (elapsed / _beatInterval) % 1.0;

    // Hysteresis update (every frame, not just on beat fire, so a confidence
    // recovery between beats re-arms emission before the next wrap).
    if (_bpmConfidence > _emitArmConf) {
      _beatEmissionArmed = true;
    } else if (_bpmConfidence < _emitDisarmConf) {
      _beatEmissionArmed = false;
    }

    // Beat prediction: fire beat when phase wraps around.
    // Gate on confidence — at loud events, low-confidence BPM should not
    // trigger beat flashes since the grid is likely drifted off the music.
    if (elapsed >= _beatInterval * 0.85 && _beatPhase < 0.15) {
      // Hysteresis-armed gate (arm >0.42, disarm <0.25); skip if phase grid just snapped
      _isBeat = _beatEmissionArmed && !_suppressNextBeat;
      _suppressNextBeat = false; // consumed — re-enable after this beat
      _lastBeatTime += _beatInterval;
      final drift = timestampMs - _lastBeatTime;
      if (drift.abs() > _beatInterval * 0.3) {
        _lastBeatTime = timestampMs.toDouble();
      }
      _beatPhase = 0.0;

      // During silence (music absent) keep the missed-beat counter at zero so
      // BPM confidence is preserved through breakdowns and the clock re-locks
      // fast when the drop arrives. Without this, a 35-second breakdown at
      // 115 BPM (≈66 beats) triggers 8+ halving rounds → confidence → 0.
      if (_lastFrameSilent) {
        _predictedBeatsWithoutOnset = 0;
      } else {
        // Soft passage (fade-out / break): count every other miss so quiet
        // sections decay confidence at half speed; full silence above already
        // freezes the counter entirely.
        if (_lastFrameSoft) {
          _softMissToggle = !_softMissToggle;
          if (_softMissToggle) _predictedBeatsWithoutOnset++;
        } else {
          _predictedBeatsWithoutOnset++;
        }
        if (_predictedBeatsWithoutOnset >= (_maxMissedBeatsOverride ?? _maxMissedBeats)) {
          _bpmConfidence *= 0.5;
        }
      }
    }

    // Phase correction from onset events.
    // Onsets only adjust the phase grid — they do NOT emit beat events.
    // Beat events come exclusively from the time-based prediction block above
    // so that noisy transients in loud venues cannot trigger false flashes.
    if (isOnset) {
      final phaseToNext = 1.0 - _beatPhase;
      final phaseToPrev = _beatPhase;

      if (phaseToNext < _currentSnapWindow) {
        _lastBeatTime = timestampMs.toDouble();
        _beatPhase = 0.0;
        // _isBeat intentionally NOT set — phase is corrected but no beat event fired.
        _predictedBeatsWithoutOnset = 0;
        _phaseError = 0.0;
        _suppressNextBeat = false; // onset confirmed phase — re-enable prediction
        _currentSnapWindow = _phaseSnapWindow; // reset to normal after re-lock
      } else if (phaseToPrev < _currentSnapWindow) {
        // _isBeat intentionally NOT set — phase correction only.
        _predictedBeatsWithoutOnset = 0;
        final correction =
            phaseToPrev * _beatInterval * (_phaseCorrectionOverride ?? _phaseCorrectionStrength);
        _lastBeatTime += correction;
        _phaseError *= 0.5;
      } else {
        _phaseError += (phaseToPrev < 0.5 ? phaseToPrev : -phaseToNext) *
            (_phaseCorrectionOverride ?? _phaseCorrectionStrength) *
            0.3;
        _phaseError = _phaseError.clamp(-0.15, 0.15);
      }
    }

    // Gentle drift correction
    if (_phaseError.abs() > 0.01) {
      _lastBeatTime += _phaseError * _beatInterval * 0.05;
      _phaseError *= 0.95;
    }
  }

  /// Reset all state.
  void reset() {
    tempoOctaveArbiter.reset();
    _hbFoldCount = 0; // config values persist — config is not evidence
    _onsetRing.fillRange(0, _maxOnsets, 0);
    _onsetRingHead = 0;
    _onsetRingCount = 0;
    _recentOnsetRing.fillRange(0, _medianWindowSize, 0.0);
    _recentOnsetHead = 0;
    _recentOnsetCount = 0;
    _bpm = 0.0;
    _bpmConfidence = 0.0;
    _beatPhase = 0.0;
    _isBeat = false;
    _lastBeatTime = 0.0;
    _beatInterval = 0.0;
    _adaptiveOnsetThreshold = 0.3;
    _degradationThreshMult = 1.0;
    _predictedBeatsWithoutOnset = 0;
    _lastOnsetTime = 0.0;
    _phaseError = 0.0;
    _suppressNextBeat = false;
    _pendingSnapBpm = 0.0;
    _pendingSnapCount = 0;
    _beatEmissionArmed = false;
    _minOnsetGapMs = 50.0;
    _sensitivityMultiplier = 1.0;
    _bpmDecayBase = 0.94;
    _memorizedBpm = 0.0;
    _memorizedOnsetCount = 0;
    _currentSnapWindow = _phaseSnapWindow;
    _lastFrameSilent = false;
    _lastFrameSoft = false;
    _softMissToggle = false;
    // Remote config overrides are intentionally NOT reset here —
    // they are applied once per session before the first frame and
    // should persist across audio restarts within the same session.
  }
}

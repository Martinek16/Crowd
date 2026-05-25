/// Computes a structured quality report from a completed session's telemetry.
///
/// Called at session end before [BetaTelemetryService.stopSession] clears
/// the snapshot/beat-event buffers. The report is stored as a JSONB column
/// in `app_sessions.report` for post-session analysis and client-facing PDFs.
///
/// The report is always computed, but individual sections may be empty dicts
/// when opt-in telemetry was disabled (no snapshots/beat events available).
library;

class SessionReport {
  final Map<String, dynamic> data;

  SessionReport._(this.data);

  /// Build a report from raw snapshot + beat-event buffers.
  ///
  /// [snapshots]   — BetaTelemetryService.snapshotCopy() (2-s window averages)
  /// [beatEvents]  — BetaTelemetryService.beatEventsCopy() (per-beat DSP values)
  /// [durationS]   — session wall-clock length in seconds
  /// [appVersion]  — e.g. '1.0.7'
  /// [role]        — 'solo' | 'host' | 'client'
  /// [venueProfile]— 'quiet' | 'moderate' | 'loud' | null
  static SessionReport compute({
    required List<Map<String, dynamic>> snapshots,
    required List<Map<String, dynamic>> beatEvents,
    required int durationS,
    required String appVersion,
    required String role,
    String? venueProfile,
  }) {
    final audioInput  = _computeAudioInput(snapshots, beatEvents);
    final beatQuality = _computeBeatQuality(snapshots, beatEvents);
    final lockQuality = _computeLockQuality(snapshots);
    final score       = _qualityScore(beatQuality, lockQuality);

    return SessionReport._({
      'v':           2,
      'app_version': appVersion,
      'duration_s':  durationS,
      'role':        role,
      'venue': ?venueProfile,
      'score':       score,
      'audio_input': audioInput,
      'beat':        beatQuality,
      'lock':        lockQuality,
      'meta': {
        'snapshot_n':   snapshots.length,
        'beat_event_n': beatEvents.length,
      },
    });
  }

  // ── Audio input quality ────────────────────────────────────────────────────

  static Map<String, dynamic> _computeAudioInput(
    List<Map<String, dynamic>> snapshots,
    List<Map<String, dynamic>> beatEvents,
  ) {
    if (snapshots.isEmpty) return {};

    final avgRms     = _avg(snapshots, 'rms');
    final silencePct = _avg(snapshots, 'silent_pct');
    final avgRmsDb   = _avg(snapshots, 'rms_db');

    // clarity_score: fraction of beat events where OSF > 0.60 (audibly clear)
    final clarityScore = beatEvents.isEmpty ? 0.0
        : beatEvents.where((e) => (_d(e, 'osf')) > 0.60).length / beatEvents.length;

    // bass_ratio: fraction of signal energy in low bands (0+1 vs total)
    final bassRatio = _avg(snapshots, 'bass_ratio_avg');

    // SNR estimate: ratio of avg_rms to a ~silence floor (0.006)
    final snrEst = avgRms > 0.001 ? (avgRms / 0.006).clamp(0.0, 20.0) : 0.0;

    final level = avgRms < 0.02 ? 'QUIET'
        : avgRms < 0.12 ? 'MODERATE'
        : 'LOUD';

    return {
      'avg_rms':       _r3(avgRms),
      'avg_rms_db':    _r1(avgRmsDb),
      'silence_pct':   _r3(silencePct),
      'clarity_score': _r3(clarityScore),
      'bass_ratio':    _r3(bassRatio),
      'snr_est':       _r2(snrEst),
      'level':         level,
    };
  }

  // ── Beat detection quality ─────────────────────────────────────────────────

  static Map<String, dynamic> _computeBeatQuality(
    List<Map<String, dynamic>> snapshots,
    List<Map<String, dynamic>> beatEvents,
  ) {
    final avgConf  = _avg(snapshots, 'bpm_conf');
    final avgBpm   = _avg(snapshots, 'bpm', skipZero: true);
    final freezePct = _avg(snapshots, 'freeze_pct');
    final osfAvg   = _avg(snapshots, 'osf_avg');
    final osfMax   = _avgMax(snapshots, 'osf_max');

    // good_ratio from beat events — adaptive OSF gate based on bass content.
    // A fixed 0.79 gate is calibrated for club kicks; halftime/DnB/acoustic
    // material (bass_ratio < 0.35) has structurally lower OSF values and would
    // always score poorly regardless of clock quality.
    final bassRatioAvg = _avg(snapshots, 'bass_ratio_avg');
    final osfGate = bassRatioAvg < 0.35 ? 0.62
        : bassRatioAvg < 0.50 ? 0.72
        : 0.79;
    final totalBeats = beatEvents.length;
    final goodBeats  = totalBeats == 0 ? 0
        : beatEvents.where((e) => (_d(e, 'osf')) >= osfGate).length;
    final goodRatio  = totalBeats == 0 ? 0.0 : goodBeats / totalBeats;

    // bpm_conf distribution
    final highConf  = snapshots.isEmpty ? 0.0
        : snapshots.where((s) => (_d(s, 'bpm_conf')) >= 0.60).length / snapshots.length;
    final lowConf   = snapshots.isEmpty ? 0.0
        : snapshots.where((s) => (_d(s, 'bpm_conf')) < 0.30).length / snapshots.length;

    return {
      'good_ratio':    _r3(goodRatio),
      'good_beats':    goodBeats,
      'total_beats':   totalBeats,
      'avg_bpm_conf':  _r3(avgConf),
      'high_conf_pct': _r3(highConf),
      'low_conf_pct':  _r3(lowConf),
      'avg_bpm':       _r1(avgBpm),
      'freeze_pct':    _r3(freezePct),
      'osf_avg':       _r3(osfAvg),
      'osf_max_avg':   _r3(osfMax),
    };
  }

  // ── Clock lock quality ─────────────────────────────────────────────────────

  static Map<String, dynamic> _computeLockQuality(
    List<Map<String, dynamic>> snapshots,
  ) {
    if (snapshots.isEmpty) return {};

    final lockedPct    = _avg(snapshots, 'locked_pct');
    final driftingPct  = _avg(snapshots, 'drifting_pct');
    final searchingPct = _avg(snapshots, 'searching_pct');
    final swapsTotal   = snapshots.fold<int>(0, (s, e) => s + (e['swap_count'] as int? ?? 0));
    final v2WouldSwap  = snapshots.fold<int>(0, (s, e) => s + (e['v2_would_swap'] as int? ?? 0));
    final freezeEscapes = snapshots.fold<int>(0, (s, e) => s + (e['freeze_escapes'] as int? ?? 0));

    final quality = lockedPct >= 0.80 ? 'EXCELLENT'
        : lockedPct >= 0.55 ? 'GOOD'
        : lockedPct >= 0.30 ? 'FAIR'
        : 'POOR';

    return {
      'locked_pct':    _r3(lockedPct),
      'drifting_pct':  _r3(driftingPct),
      'searching_pct': _r3(searchingPct),
      'swaps_total':   swapsTotal,
      // v1.1.0 Phase 2 shadow telemetry: ticks the new BeatScheduler-based
      // gate would emit if it were driving the visual.  Ratio v2_would_swap /
      // swaps_total < 1 means the gate is calmer than the current pipeline
      // (target during octave-error sessions) — see CLAUDE notes.
      'v2_would_swap': v2WouldSwap,
      'freeze_escapes': freezeEscapes,
      'quality':       quality,
    };
  }

  // ── Composite score (0–100) ────────────────────────────────────────────────

  static int _qualityScore(
    Map<String, dynamic> beat,
    Map<String, dynamic> lock,
  ) {
    if (beat.isEmpty && lock.isEmpty) return 0;
    final goodRatio  = _d(beat, 'good_ratio');
    final avgConf    = _d(beat, 'avg_bpm_conf');
    final lockedPct  = _d(lock, 'locked_pct');
    final freezePct  = _d(beat, 'freeze_pct');

    final s = goodRatio  * 35.0
            + avgConf    * 30.0
            + lockedPct  * 25.0
            + (1.0 - freezePct) * 10.0;

    return (s * 100).clamp(0, 100).round();
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  static double _avg(
    List<Map<String, dynamic>> rows,
    String key, {
    bool skipZero = false,
  }) {
    if (rows.isEmpty) return 0.0;
    final vals = rows
        .map((r) => _d(r, key))
        .where((v) => !skipZero || v > 0)
        .toList();
    if (vals.isEmpty) return 0.0;
    return vals.fold(0.0, (a, b) => a + b) / vals.length;
  }

  static double _avgMax(List<Map<String, dynamic>> rows, String key) {
    if (rows.isEmpty) return 0.0;
    return rows.map((r) => _d(r, key)).fold(0.0, (a, b) => a > b ? a : b);
  }

  static double _d(Map<String, dynamic> m, String k) =>
      (m[k] as num?)?.toDouble() ?? 0.0;

  static double _r1(double v) => (v * 10).roundToDouble() / 10;
  static double _r2(double v) => (v * 100).roundToDouble() / 100;
  static double _r3(double v) => (v * 1000).roundToDouble() / 1000;
}

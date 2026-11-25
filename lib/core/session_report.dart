/// Computes a structured quality report from a completed session's telemetry.
///
/// Called at session end before [BetaTelemetryService.stopSession] clears
/// the snapshot/beat-event buffers. The report is stored as a JSONB column
/// in `app_sessions.report` for post-session analysis in the internal webapp.
///
/// v3 (2026-07): device + power + perf + findings + tier context so every
/// session in the fleet can be reconstructed on the Report tab without
/// requiring the heavy `beta_dsp_log` rows (tier 0 sessions still get a
/// meaningful timeline from findings + session events).
library;

import 'dart:math';

import 'dsp_params.dart';

class SessionReport {
  final Map<String, dynamic> data;

  SessionReport._(this.data);

  /// Build a report from raw snapshot + beat-event buffers plus session
  /// context supplied by the visualizer.
  ///
  /// [snapshots]        BetaTelemetryService.snapshotCopy() (2-s windows)
  /// [beatEvents]       BetaTelemetryService.beatEventsCopy() (per beat)
  /// [sessionEvents]    finished SessionEventLogger timeline (may be null)
  /// [durationS]        session wall-clock length in seconds
  /// [deviceIdentity]   {model, manufacturer, os_version, api_level}
  /// [deviceGrade]      'high' | 'mid' | 'low' | null
  /// [audio…]           audio config observed after start (all optional)
  /// [batteryStart/End] 0..1 fractional level; -1 = not sampled
  /// [tierDecision]     `{tier, reasons}` from BetaTelemetryService.decideTier
  /// [samplePct]        remote_config sample percentage that produced tier
  static SessionReport compute({
    required List<Map<String, dynamic>> snapshots,
    required List<Map<String, dynamic>> beatEvents,
    required int durationS,
    required String appVersion,
    required String role,
    String? venueProfile,
    List<Map<String, dynamic>>? sessionEvents,
    Map<String, String>? deviceIdentity,
    String? deviceGrade,
    int? audioSampleRate,
    int? audioBufferSize,
    String? audioSource,
    String? audioFormat,
    double batteryStart = -1,
    double batteryEnd = -1,
    int thermalPeak = 0,
    bool lowPowerSeen = false,
    bool isChargingSeen = false,
    String pluggedType = 'none',
    double? batteryCurrentAvgMa,
    double? batteryTempStartC,
    double? batteryTempPeakC,
    int? batteryVoltageMv,
    double? batteryChargeStartMah,
    double? batteryChargeEndMah,
    double? batteryCapacityMah,
    double? frameP95Ms,
    double? frameDropPct,
    ({int tier, List<String> reasons})? tierDecision,
    int samplePct = 100,
    Map<String, dynamic>? remoteConfig,
    Map<String, dynamic>? appHealth,
  }) {
    final audioInput  = _computeAudioInput(snapshots, beatEvents);
    final beatQuality = _computeBeatQuality(snapshots, beatEvents);
    final lockQuality = _computeLockQuality(snapshots);
    final visual      = _computeVisual(sessionEvents);
    final findings = _scanFindings(
      snapshots: snapshots,
      beatEvents: beatEvents,
      sessionEvents: sessionEvents,
    );
    final score       = _qualityScore(beatQuality, lockQuality, visual, findings);

    final device = _computeDevice(
      identity: deviceIdentity,
      grade: deviceGrade,
      sampleRate: audioSampleRate,
      bufferSize: audioBufferSize,
      source: audioSource,
      format: audioFormat,
    );
    final power = _computePower(
      batteryStart: batteryStart,
      batteryEnd: batteryEnd,
      durationS: durationS,
      thermalPeak: thermalPeak,
      lowPowerSeen: lowPowerSeen,
      isChargingSeen: isChargingSeen,
      pluggedType: pluggedType,
      batteryCurrentAvgMa: batteryCurrentAvgMa,
      batteryTempStartC: batteryTempStartC,
      batteryTempPeakC: batteryTempPeakC,
      batteryVoltageMv: batteryVoltageMv,
      batteryChargeStartMah: batteryChargeStartMah,
      batteryChargeEndMah: batteryChargeEndMah,
      batteryCapacityMah: batteryCapacityMah,
      sessionEvents: sessionEvents,
    );
    final perf = _computePerf(
      snapshots: snapshots,
      frameP95Ms: frameP95Ms,
      frameDropPct: frameDropPct,
    );
    final tier = _computeTier(tierDecision, samplePct);
    final checks = _computeChecks(
      beat: beatQuality,
      lock: lockQuality,
      visual: visual,
      perf: perf,
      power: power,
      findings: findings,
      snapshots: snapshots,
      role: role,
      appHealth: appHealth,
    );
    final configWarnings = remoteConfig != null
        ? detectConfigConflicts(remoteConfig)
        : const <Map<String, String>>[];

    return SessionReport._({
      'v':           3,
      'app_version': appVersion,
      'duration_s':  durationS,
      'role':        role,
      'venue': ?venueProfile,
      'score':       score,
      'audio_input': audioInput,
      'beat':        beatQuality,
      'lock':        lockQuality,
      'visual':      visual,
      'device':      device,
      'power':       power,
      'perf':        perf,
      'findings':    findings,
      'checks':      checks,
      if (appHealth != null && appHealth.isNotEmpty) 'app_health': appHealth,
      if (configWarnings.isNotEmpty) 'config_warnings': configWarnings,
      'tier':        tier,
      'meta': {
        'snapshot_n':      snapshots.length,
        'beat_event_n':    beatEvents.length,
        'session_event_n': sessionEvents?.length ?? 0,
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

    // good_ratio from beat events — share of beats whose OSF cleared the gate.
    //
    // The absolute gates below (0.62/0.72/0.79 by bass content) assume a fixed
    // OSF scale. The native OSF has no fixed scale: it is divided by a running
    // max (AudioReactivePlugin.computeMelWeightedOsf), so it measures CONTRAST,
    // and anything that changes the onset function rescales it wholesale.
    // `native_superflux_enabled=1` arriving on 2026-09-12 did exactly that —
    // the max-filtered reference kills the energy between onsets, so over the
    // same 20-session window osf_avg halved (0.31–0.39 → 0.10–0.20) and
    // beat-OSF p50 fell 0.59 → 0.41 while p90 stayed ≈ 0.99. The detector got
    // BETTER (onset contrast p90/p50 rose 1.53 → 2.43) and good_ratio recorded
    // 0.40 → 0.25, i.e. the metric reported the improvement as a regression.
    //
    // `sr_osf_gate_rel_k` > 0 switches the gate to k × the session's own median
    // adaptive threshold (osf_gate_eff_p50), which rides the same rescaling.
    // Measured over 2026-09-06…09-12, k = 1.0 reads 0.594 / 0.598 / 0.573 /
    // 0.607 per day — flat across the SuperFlux step that moved the absolute
    // metric by 38 %. 0 = off (absolute gates, pre-2026-09-13 behaviour); the
    // fallback also applies when the build reports no adaptive threshold (iOS).
    final bassRatioAvg = _avg(snapshots, 'bass_ratio_avg');
    final osfGateEffP50 = _p50(snapshots, 'osf_gate_eff');
    final relK = DspParams.srOsfGateRelK.value;
    final osfGate = (relK > 0 && osfGateEffP50 > 0)
        ? relK * osfGateEffP50
        : bassRatioAvg < 0.35 ? DspParams.srOsfGateLo.value
        : bassRatioAvg < 0.50 ? DspParams.srOsfGateMid.value
        : DspParams.srOsfGateHi.value;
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
      // Which gate produced good_ratio this session — without it a fleet
      // comparison silently mixes the absolute and relative definitions.
      'good_gate':     _r3(osfGate),
      'good_beats':    goodBeats,
      'total_beats':   totalBeats,
      'avg_bpm_conf':  _r3(avgConf),
      'high_conf_pct': _r3(highConf),
      'low_conf_pct':  _r3(lowConf),
      'avg_bpm':       _r1(avgBpm),
      'freeze_pct':    _r3(freezePct),
      'osf_avg':       _r3(osfAvg),
      'osf_max_avg':   _r3(osfMax),
      // Median effective native beat gate over the session (2026-07-12).
      // On Android with the adaptive path this can sit below 0.70 — values
      // near 0.35–0.50 in "inaccurate" sessions confirm the ghost-beat
      // hypothesis and justify raising native_adaptive_osf_k remotely.
      // 0.0 = native build doesn't report dspAdaptiveOsfThresh yet.
      'osf_gate_eff_p50': _r3(osfGateEffP50),
    };
  }

  // ── Clock lock quality ─────────────────────────────────────────────────────

  static Map<String, dynamic> _computeLockQuality(
    List<Map<String, dynamic>> snapshots,
  ) {
    if (snapshots.isEmpty) return {};

    // Exclude silent windows (silent_pct > 0.50 or rms_db < -35 dBFS) from
    // lock-stability percentages so a phone sitting in silence does not look
    // like a BeatClock failure (matches the webapp's activeAvg filter).
    final active = snapshots
        .where((s) =>
            _d(s, 'silent_pct') <= 0.50 &&
            (!s.containsKey('rms_db') || _d(s, 'rms_db') >= -35.0))
        .toList();
    final lockRows = active.isNotEmpty ? active : snapshots;

    final lockedPct    = _avg(lockRows, 'locked_pct');
    final driftingPct  = _avg(lockRows, 'drifting_pct');
    final searchingPct = _avg(lockRows, 'searching_pct');
    final swapsTotal   = snapshots.fold<int>(0, (s, e) => s + (e['swap_count'] as int? ?? 0));
    final v2WouldSwap  = snapshots.fold<int>(0, (s, e) => s + (e['v2_would_swap'] as int? ?? 0));
    final freezeEscapes = snapshots.fold<int>(0, (s, e) => s + (e['freeze_escapes'] as int? ?? 0));

    // Effective lock accounts for active flywheel tracking during drifting state:
    // With cm_drifting enabled, the app maintains full grid lock and cadence
    // during drifting state (95% visual accuracy in field testing).
    final effectiveLock = (lockedPct + 0.5 * driftingPct).clamp(0.0, 1.0);

    final quality = effectiveLock >= 0.80 ? 'EXCELLENT'
        : effectiveLock >= 0.55 ? 'GOOD'
        : effectiveLock >= 0.30 ? 'FAIR'
        : 'POOR';

    return {
      'locked_pct':    _r3(lockedPct),
      'drifting_pct':  _r3(driftingPct),
      'searching_pct': _r3(searchingPct),
      'effective_lock_pct': _r3(effectiveLock),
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

  // ── Device section (v3) ────────────────────────────────────────────────────

  static Map<String, dynamic> _computeDevice({
    Map<String, String>? identity,
    String? grade,
    int? sampleRate,
    int? bufferSize,
    String? source,
    String? format,
  }) {
    final audio = <String, dynamic>{
      'sr':     ?sampleRate,
      'buf':    ?bufferSize,
      'source': ?source,
      'fmt':    ?format,
    };
    return {
      'model':        identity?['model'] ?? '',
      'manufacturer': identity?['manufacturer'] ?? '',
      'os_version':   identity?['os_version'] ?? '',
      'api_level':    int.tryParse(identity?['api_level'] ?? '') ?? 0,
      'grade': ?grade,
      if (audio.isNotEmpty) 'audio': audio,
    };
  }

  // ── Power section (v3) ─────────────────────────────────────────────────────

  static Map<String, dynamic> _computePower({
    required double batteryStart,
    required double batteryEnd,
    required int durationS,
    required int thermalPeak,
    required bool lowPowerSeen,
    bool isChargingSeen = false,
    String pluggedType = 'none',
    double? batteryCurrentAvgMa,
    double? batteryTempStartC,
    double? batteryTempPeakC,
    int? batteryVoltageMv,
    double? batteryChargeStartMah,
    double? batteryChargeEndMah,
    double? batteryCapacityMah,
    List<Map<String, dynamic>>? sessionEvents,
  }) {
    // Thermal transitions from event log for precise timeline reconstruction.
    // Each entry: { t_s, level } where level = 'to' side of the transition.
    final thermalEvents = <Map<String, dynamic>>[];
    if (sessionEvents != null) {
      for (final ev in sessionEvents) {
        if (ev['e'] == 'thermal_transition') {
          final tMs = (ev['t'] as num?)?.toInt() ?? 0;
          thermalEvents.add({
            't_s':   _r1(tMs / 1000.0),
            'level': (ev['to'] as num?)?.toInt() ?? 0,
          });
        }
      }
    }

    double? drainPctHr;
    if (!isChargingSeen && batteryStart >= 0 && batteryEnd >= 0 && durationS >= 60) {
      final hours = durationS / 3600.0;
      drainPctHr = ((batteryStart - batteryEnd) * 100.0) / hours;
    }

    return {
      'battery_start': batteryStart >= 0 ? _r3(batteryStart) : null,
      'battery_end':   batteryEnd   >= 0 ? _r3(batteryEnd)   : null,
      'drain_pct_hr':  drainPctHr != null ? _r1(drainPctHr) : null,
      'thermal_peak':  thermalPeak,
      'low_power':     lowPowerSeen,
      'thermal_events': thermalEvents,
      'is_charging':   isChargingSeen,
      'plugged_type':  pluggedType,
      'current_avg_ma': batteryCurrentAvgMa != null ? _r1(batteryCurrentAvgMa) : null,
      'temp_start_c':  batteryTempStartC != null ? _r1(batteryTempStartC) : null,
      'temp_peak_c':   batteryTempPeakC != null ? _r1(batteryTempPeakC) : null,
      'voltage_mv':    batteryVoltageMv,
      'charge_start_mah': batteryChargeStartMah != null ? _r1(batteryChargeStartMah) : null,
      'charge_end_mah':   batteryChargeEndMah != null ? _r1(batteryChargeEndMah) : null,
      'capacity_mah':     batteryCapacityMah != null ? _r1(batteryCapacityMah) : null,
    };
  }

  // ── Perf section (v3) ──────────────────────────────────────────────────────

  static Map<String, dynamic> _computePerf({
    required List<Map<String, dynamic>> snapshots,
    double? frameP95Ms,
    double? frameDropPct,
  }) {
    // A "jank window" = a 2-s snapshot where frame_drop_pct > 10% — signals
    // the user actually saw stutter, not just an isolated slow frame.
    var jankWindows = 0;
    for (final s in snapshots) {
      if ((_d(s, 'frame_drop_pct')) > 0.10) jankWindows++;
    }
    return {
      'frame_p95_ms':   frameP95Ms,
      'frame_drop_pct': frameDropPct,
      'jank_windows':   jankWindows,
    };
  }

  // ── Findings scanner (v3) ──────────────────────────────────────────────────

  /// Bootstrap grace: first 10 s (5 × 2-s snapshots) are excluded from
  /// lock_lost/freeze scanning. Telemetry (2026-07) shows lock_lost fires
  /// almost exclusively at t=0–8 s while the detector warms up — expected
  /// behavior, not an anomaly. A problem that persists past 10 s still
  /// produces a finding (run scan simply starts at snapshot 5).
  static const int _bootstrapGraceSnapshots = 5;

  // Emit one finding per contiguous run of bad snapshots so the timeline
  // shows a single band, not a marker per 2-s window. All findings share:
  //   { t_s, dur_s, type, sev, cause, data? }
  // t_s is seconds since session start (snapshot_i * 2), dur_s is length
  // of the contiguous run in seconds (min 2).
  static List<Map<String, dynamic>> _scanFindings({
    required List<Map<String, dynamic>> snapshots,
    required List<Map<String, dynamic>> beatEvents,
    List<Map<String, dynamic>>? sessionEvents,
  }) {
    final out = <Map<String, dynamic>>[];

    // Bootstrap grace anchors to the first snapshot where music is actually
    // playing (silent_pct < 0.40, matching the webapp "active window" gate),
    // not to session start. A silent lead-in before the track begins must not
    // consume the warmup grace — otherwise a late music start pushes detector
    // warmup past a session-start grace and fires a false lock_lost/freeze.
    final firstActiveIdx =
        snapshots.indexWhere((s) => _d(s, 'silent_pct') < 0.40);
    final graceStart =
        (firstActiveIdx < 0 ? 0 : firstActiveIdx) + _bootstrapGraceSnapshots;

    // -------- Snapshot-derived findings (contiguous run coalescing) -------
    // No `freeze` finding: freeze_pct is `bpm_conf < 0.28 && energy > 0.25 &&
    // clock != locked` (BetaTelemetryService.onAudioFrame) — the same state as
    // lock_lost below, sliced differently, and it says nothing about the screen.
    // Over 2026-09-06…09-12 it produced 33 findings in 10 sessions against a
    // render pipeline that was clean throughout (frame p95 16.7 ms, jank 0).
    // Real visual stalls are swap_drought's job, and that one now sees group
    // and follower sessions too (SwapEffect._showing). The field stays in the
    // report for plotting; only the finding is gone.
    _scanCustomRun(snapshots, out,
        type: 'lock_lost',
        cause: 'BeatClock searching ≥60% of window',
        minRun: 1,
        predicate: (s) =>
            _d(s, 'searching_pct') > 0.60 &&
            _d(s, 'silent_pct') <= 0.50 &&
            _d(s, 'rms_db') >= -35.0,
        sev: (runLen) => runLen >= 6 ? 'high' : (runLen >= 3 ? 'mid' : 'low'),
        data: null,
        startIndex: graceStart);

    _scanRun(snapshots, out,
        type: 'soft_reset',
        cause: 'native DSP soft-reset triggered',
        predicate: (s) => (s['soft_resets'] as num?)?.toInt() != null &&
            (s['soft_resets'] as num).toInt() > 0,
        sev: (_) => 'high',
        data: null);

    _scanRun(snapshots, out,
        type: 'silence',
        cause: 'input silent ≥80% of window',
        predicate: (s) => _d(s, 'silent_pct') > 0.80,
        sev: (_) => 'low',
        data: null);

    _scanRun(snapshots, out,
        type: 'saturation',
        cause: 'input clipping (rms_db > -3 dBFS)',
        predicate: (s) => _d(s, 'rms_db') > -3.0,
        sev: (_) => 'mid',
        data: null);

    // Swap drought: ≥3 consecutive windows with 0 swaps while energy > 0.25.
    _scanCustomRun(snapshots, out,
        type: 'swap_drought',
        cause: 'no visual swap for ≥6 s while music playing',
        minRun: 3,
        predicate: (s) => (s['swap_count'] as int? ?? 0) == 0 &&
            _d(s, 'energy') > 0.25,
        sev: (runLen) => runLen >= 6 ? 'high' : 'mid',
        data: (runLen) => {'windows': runLen});

    // Thermal escalation: whenever thermal rises to ≥2 (moderate+) in the
    // snapshot stream. Coalesce contiguous ≥2 blocks so we get one finding
    // per "device got hot" episode.
    _scanCustomRun(snapshots, out,
        type: 'thermal_up',
        cause: 'device thermal ≥ moderate',
        minRun: 1,
        predicate: (s) => ((s['thermal'] as num?)?.toInt() ?? 0) >= 2,
        sev: (_) => 'mid',
        data: null);

    // BPM jump: ≥25% change between consecutive snapshots' bpm.
    for (var i = 1; i < snapshots.length; i++) {
      if (!_isValidBpmJumpEdge(snapshots, i - 1, i)) continue;
      final prev = _d(snapshots[i - 1], 'bpm');
      final curr = _d(snapshots[i], 'bpm');
      final rel = (curr - prev).abs() / prev;
      if (rel < 0.25) continue;

      final ratio = curr / prev;
      final isOctave = (ratio - 2.0).abs() < 0.10 || (ratio - 0.5).abs() < 0.05;

      // Coalesce a single 1x <-> 2x octave transition split across a 2-s window
      // (producing an intermediate midpoint like 90 -> 135 -> 180) into one
      // low-severity octave finding rather than two mid/high non-octave jumps.
      if (!isOctave &&
          i + 1 < snapshots.length &&
          _isValidBpmJumpEdge(snapshots, i, i + 1)) {
        final next = _d(snapshots[i + 1], 'bpm');
        final ratio2 = next / prev;
        final isSplitOctave = (curr - prev) * (next - curr) > 0 &&
            ((ratio2 - 2.0).abs() < 0.10 || (ratio2 - 0.5).abs() < 0.05);
        if (isSplitOctave) {
          out.add({
            't_s':   (i * 2).toDouble(),
            'dur_s': 4.0,
            'type':  'bpm_jump',
            'sev':   'low',
            'cause': 'BPM octave transition (1x ↔ 2x)',
            'data':  {'from': _r1(prev), 'to': _r1(next)},
          });
          i++;
          continue;
        }
      }

      out.add({
        't_s':   (i * 2).toDouble(),
        'dur_s': 2.0,
        'type':  'bpm_jump',
        'sev':   isOctave ? 'low' : (rel > 0.5 ? 'high' : 'mid'),
        'cause': isOctave
            ? 'BPM octave transition (1x ↔ 2x)'
            : 'BPM changed ≥25% between consecutive windows',
        'data':  {'from': _r1(prev), 'to': _r1(curr)},
      });
    }

    // -------- Event-log-derived findings (single points) -------------------
    if (sessionEvents != null) {
      for (final ev in sessionEvents) {
        final tSec = _r1(((ev['t'] as num?)?.toInt() ?? 0) / 1000.0);
        switch (ev['e'] as String?) {
          case 'low_power_change':
            if (ev['on'] == true) {
              out.add({
                't_s':   tSec,
                'dur_s': 0.0,
                'type':  'low_power_on',
                'sev':   'mid',
                'cause': 'battery-saver enabled mid-session',
              });
            }
            break;
          case 'beat_sample':
            final sgap = ev['sgap'];
            if (sgap is List && sgap.length >= 6) {
              final dropped = ((sgap[3] as num?)?.toInt() ?? 0) +
                  ((sgap[4] as num?)?.toInt() ?? 0) +
                  ((sgap[5] as num?)?.toInt() ?? 0);
              final total = sgap.fold<int>(
                0,
                (a, b) => a + ((b as num?)?.toInt() ?? 0),
              );
              if (dropped >= 2 && total > 0 && (dropped / total) >= 0.25) {
                final blocks = ev['blocks'] as Map<dynamic, dynamic>?;
                out.add({
                  't_s':   tSec,
                  'dur_s': 10.0,
                  'type':  'cadence_drop',
                  'sev':   (dropped / total) >= 0.50 ? 'high' : 'mid',
                  'cause': 'missed $dropped swaps (cadence gap ≥3 beats)',
                  'data':  {
                    'dropped': dropped,
                    'total': total,
                    if (blocks != null)
                      'blocks': Map<String, dynamic>.from(blocks),
                  },
                });
              }
            }
            break;
        }
      }
    }

    // Sort by timeline position for stable webapp rendering.
    out.sort((a, b) => (a['t_s'] as num).compareTo(b['t_s'] as num));
    return out;
  }

  static bool _isValidBpmJumpEdge(
    List<Map<String, dynamic>> snapshots,
    int prevIdx,
    int currIdx,
  ) {
    if (_d(snapshots[prevIdx], 'silent_pct') > 0.50 ||
        _d(snapshots[currIdx], 'silent_pct') > 0.50) {
      return false;
    }
    if (_d(snapshots[prevIdx], 'rms_db') < -35.0 ||
        _d(snapshots[currIdx], 'rms_db') < -35.0) {
      return false;
    }
    // Post-silence track acquisition grace: if snapshot prevIdx-1 was silent,
    // snapshot prevIdx was the first 2-s window after silence (still holding the
    // previous track's tempo while BEX/BeatDetector warm up on the new track).
    if (prevIdx >= 1 &&
        (_d(snapshots[prevIdx - 1], 'silent_pct') > 0.50 ||
            (snapshots[prevIdx - 1].containsKey('rms_db') &&
                _d(snapshots[prevIdx - 1], 'rms_db') < -35.0))) {
      return false;
    }
    if ((snapshots[prevIdx].containsKey('bpm_conf') &&
            _d(snapshots[prevIdx], 'bpm_conf') < 0.40) ||
        (snapshots[currIdx].containsKey('bpm_conf') &&
            _d(snapshots[currIdx], 'bpm_conf') < 0.40)) {
      return false;
    }
    final prev = _d(snapshots[prevIdx], 'bpm');
    final curr = _d(snapshots[currIdx], 'bpm');
    return prev >= 40 && curr >= 40;
  }

  // Coalesces contiguous snapshots that satisfy [predicate] into one finding.
  static void _scanRun(
    List<Map<String, dynamic>> snapshots,
    List<Map<String, dynamic>> out, {
    required String type,
    required String cause,
    required bool Function(Map<String, dynamic>) predicate,
    required String Function(double avgSignal) sev,
    Map<String, dynamic>? Function(double avgSignal)? data,
    int startIndex = 0,
  }) {
    var runStart = -1;
    var runSum = 0.0;
    void flush(int endIdx) {
      if (runStart < 0) return;
      final avg = runSum / (endIdx - runStart);
      final f = <String, dynamic>{
        't_s':   (runStart * 2).toDouble(),
        'dur_s': ((endIdx - runStart) * 2).toDouble(),
        'type':  type,
        'sev':   sev(avg),
        'cause': cause,
      };
      final d = data?.call(avg);
      if (d != null && d.isNotEmpty) f['data'] = d;
      out.add(f);
      runStart = -1;
      runSum = 0.0;
    }
    for (var i = startIndex; i < snapshots.length; i++) {
      if (predicate(snapshots[i])) {
        if (runStart < 0) runStart = i;
        // Track a representative signal for severity (freeze_pct as the
        // main proxy; harmless for other predicates that ignore it).
        runSum += _d(snapshots[i], 'freeze_pct');
      } else {
        flush(i);
      }
    }
    flush(snapshots.length);
  }

  // Same as _scanRun but exposes the run length to severity/data (for
  // swap_drought / thermal duration).
  static void _scanCustomRun(
    List<Map<String, dynamic>> snapshots,
    List<Map<String, dynamic>> out, {
    required String type,
    required String cause,
    required int minRun,
    required bool Function(Map<String, dynamic>) predicate,
    required String Function(int runLen) sev,
    Map<String, dynamic>? Function(int runLen)? data,
    int startIndex = 0,
  }) {
    var runStart = -1;
    void flush(int endIdx) {
      if (runStart < 0) return;
      final len = endIdx - runStart;
      if (len >= minRun) {
        final f = <String, dynamic>{
          't_s':   (runStart * 2).toDouble(),
          'dur_s': (len * 2).toDouble(),
          'type':  type,
          'sev':   sev(len),
          'cause': cause,
        };
        final d = data?.call(len);
        if (d != null && d.isNotEmpty) f['data'] = d;
        out.add(f);
      }
      runStart = -1;
    }
    for (var i = startIndex; i < snapshots.length; i++) {
      if (predicate(snapshots[i])) {
        if (runStart < 0) runStart = i;
      } else {
        flush(i);
      }
    }
    flush(snapshots.length);
  }

  // ── Tier section (v3) ──────────────────────────────────────────────────────

  static Map<String, dynamic> _computeTier(
    ({int tier, List<String> reasons})? decision,
    int samplePct,
  ) {
    if (decision == null) {
      return {'heavy_uploaded': false, 'reasons': const <String>[], 'sample_pct': samplePct};
    }
    return {
      'heavy_uploaded': decision.tier == 1,
      'reasons':        decision.reasons,
      'sample_pct':     samplePct,
    };
  }

  // ── Visual cadence section (2026-09-08) ────────────────────────────────────

  /// What the eye actually saw, aggregated from the `beat_sample` windows: a
  /// colour swap and a full-amplitude brightness pulse count as one kind of
  /// event, because that is how they read on screen. The webapp reads these
  /// fields instead of re-deriving them, so the two instruments cannot drift
  /// apart again.
  static Map<String, dynamic> _computeVisual(
    List<Map<String, dynamic>>? sessionEvents,
  ) {
    final allEvents = sessionEvents ?? const <Map<String, dynamic>>[];
    final rows = allEvents
        .where((e) => e['e'] == 'beat_sample' && e['ev_s'] != null)
        .toList();
    if (rows.isEmpty) return {};
    var pulses = 0;
    final sgapAgg = List<int>.filled(6, 0);
    final blocksAgg = <String, int>{};
    var strideChanges = 0;
    var calmToggles = 0;

    for (final ev in allEvents) {
      final kind = ev['e'] as String?;
      if (kind == 'sl_stride_chg') {
        strideChanges++;
      } else if (kind == 'calm_on' || kind == 'calm_off') {
        calmToggles++;
      }
    }

    for (final r in rows) {
      pulses += (r['pulses'] as num?)?.toInt() ?? 0;
      final sgap = r['sgap'];
      if (sgap is List) {
        for (var i = 0; i < min(sgap.length, 6); i++) {
          final count = (sgap[i] as num?)?.toInt() ?? 0;
          sgapAgg[i] += count;
        }
      }
      final blocks = r['blocks'];
      if (blocks is Map) {
        for (final entry in blocks.entries) {
          final k = entry.key.toString();
          final v = (entry.value as num?)?.toInt() ?? 0;
          blocksAgg[k] = (blocksAgg[k] ?? 0) + v;
        }
      }
    }

    final totalGaps = sgapAgg.fold<int>(0, (a, b) => a + b);
    final droppedBeats = sgapAgg[3] + sgapAgg[4] + sgapAgg[5];
    final droppedPct = totalGaps > 0 ? droppedBeats / totalGaps : 0.0;
    final stride2Pct = totalGaps > 0 ? sgapAgg[2] / totalGaps : 0.0;
    final stride1Pct = totalGaps > 0 ? sgapAgg[1] / totalGaps : 0.0;
    final maxMainStrideCount = max(sgapAgg[1], max(sgapAgg[2], sgapAgg[4]));
    final dominantStride = maxMainStrideCount == 0
        ? 2
        : (sgapAgg[2] >= sgapAgg[1] && sgapAgg[2] >= sgapAgg[4]
            ? 2
            : (sgapAgg[1] >= sgapAgg[4] ? 1 : 4));
    final dominantStridePct =
        totalGaps > 0 ? maxMainStrideCount / totalGaps : 0.0;

    const pulseOnlyBlocks = {'swp_rf', 'rfp'};
    String? topBlockReason;
    var maxBlockCount = 0;
    for (final entry in blocksAgg.entries) {
      if (pulseOnlyBlocks.contains(entry.key)) continue;
      if (entry.value > maxBlockCount) {
        maxBlockCount = entry.value;
        topBlockReason = entry.key;
      }
    }

    return {
      'ev_s':      _r2(_avgOf(rows, 'ev_s')),
      'ev_beat':   _r2(_avgOf(rows, 'ev_beat')),
      'gap_p50':   _p50(rows, 'gap_p50').round(),
      'gap_p05':   _p50(rows, 'gap_p05').round(),
      'off_p50':   _r1(_p50(rows, 'off_p50')),
      // Renamed from `grid_frac` on 2026-09-14 — see session_event_logger.
      // Reads the new key only: the rows this averages were produced by the
      // same build, in this same session. Sessions already in the database keep
      // their old key and are not rewritten.
      'cad_frac':  _r2(_avgOf(rows, 'cad_frac')),
      'pulses':    pulses,
      'windows':   rows.length,
      'stride_changes': strideChanges,
      'calm_toggles': calmToggles,
      if (totalGaps > 0) ...{
        'sgap': sgapAgg,
        'sgap_total': totalGaps,
        'stride2_pct': _r3(stride2Pct),
        'stride1_pct': _r3(stride1Pct),
        'dominant_stride': dominantStride,
        'dominant_stride_pct': _r3(dominantStridePct),
        'dropped_beats': droppedBeats,
        'dropped_beats_pct': _r3(droppedPct),
      },
      if (blocksAgg.isNotEmpty) ...{
        'blocks': blocksAgg,
        'top_block_reason': ?topBlockReason,
      },
    };
  }

  // ── Composite score (0–100) ────────────────────────────────────────────────

  /// Perceived-rate target in visual events per second. One change per second
  /// is the cadence the basic effect aims at; 2.37/s was measured on 1.4.9 and
  /// is the rate the owner reports as "utripa prehitro".
  static const double kTargetEventsPerS = 1.0;

  static int _qualityScore(
    Map<String, dynamic> beat,
    Map<String, dynamic> lock,
    Map<String, dynamic> visual,
    List<Map<String, dynamic>> findings,
  ) {
    if (beat.isEmpty && lock.isEmpty) return 0;
    final goodRatio  = _d(beat, 'good_ratio');
    final avgConf    = _d(beat, 'avg_bpm_conf');
    final lockedPct  = _d(lock, 'locked_pct');
    final driftingPct = _d(lock, 'drifting_pct');
    final effectiveLock = (lockedPct + 0.5 * driftingPct).clamp(0.0, 1.0);
    final freezePct  = _d(beat, 'freeze_pct');
    final evS        = _d(visual, 'ev_s');

    // Weighted sum of 0..1 sub-scores → already in 0..100 range.
    // (Historical bug: multiplied by *100 again, clamping every session to 100.)
    // The last 10 points used to be freeze alone, which is why a strobing
    // session could still read EXCELLENT. Half of them now go to the cadence.
    // Sessions with no cadence data keep the old all-freeze split.
    final tail = evS > 0
        ? (1.0 - freezePct) * 5.0 +
            (1.0 - (evS - kTargetEventsPerS).abs().clamp(0.0, 1.0)) * 5.0
        : (1.0 - freezePct) * 10.0;

    // Commercial-grade penalties: dropped visual swaps and non-octave tempo
    // jumps directly degrade user-perceived show quality.
    final sgapTotal = (visual['sgap_total'] as num?)?.toInt() ?? 0;
    final droppedPct = _d(visual, 'dropped_beats_pct');
    final dropPenalty = (sgapTotal >= 5 && droppedPct > 0.05)
        ? ((droppedPct - 0.05) * 40.0).clamp(0.0, 15.0)
        : 0.0;

    var nonOctaveJumps = 0;
    for (final f in findings) {
      if (f['type'] == 'bpm_jump' && f['sev'] != 'low') {
        nonOctaveJumps++;
      }
    }
    final jumpPenalty = nonOctaveJumps >= 3
        ? ((nonOctaveJumps - 2) * 2.0).clamp(0.0, 10.0)
        : 0.0;

    final s = goodRatio  * 35.0
            + avgConf    * 30.0
            + effectiveLock * 25.0
            + tail
            - dropPenalty
            - jumpPenalty;

    return s.clamp(0.0, 100.0).round();
  }

  // ── Human-readable diagnostic checks & config conflict detector (Issue 65) ─

  static String _blockReasonLabel(String? code) => switch (code) {
        'b_gap'  => 'beat refractory gap (b_gap)',
        'hd'     => 'heard-onset gate (hd)',
        'sil'    => 'silence gate (sil)',
        'calm'   => 'calm / no-pulse hold (calm)',
        'abs'    => 'minimum time gap (abs)',
        'eg'     => 'evidence gate (eg)',
        'swp_rf' => 'pulse refractory (swp_rf)',
        'rfp'    => 'visual pulse refractory (rfp)',
        _        => code ?? 'internal gate',
      };

  static List<Map<String, dynamic>> _computeChecks({
    required Map<String, dynamic> beat,
    required Map<String, dynamic> lock,
    required Map<String, dynamic> visual,
    required Map<String, dynamic> perf,
    required Map<String, dynamic> power,
    required List<Map<String, dynamic>> findings,
    required List<Map<String, dynamic>> snapshots,
    required String role,
    Map<String, dynamic>? appHealth,
  }) {
    final checks = <Map<String, dynamic>>[];
    final activeSnaps =
        snapshots.where((s) => _d(s, 'silent_pct') <= 0.50).length;
    final activeMin =
        max(1.0, (activeSnaps > 0 ? activeSnaps : snapshots.length) * 2.0 / 60.0);

    // 1. Rhythm & Cadence check
    final droppedPct = _d(visual, 'dropped_beats_pct');
    final cadFrac = _d(visual, 'cad_frac');
    final rawTopBlock = visual['top_block_reason'] as String?;
    final topBlock =
        (rawTopBlock == 'swp_rf' || rawTopBlock == 'rfp') ? null : rawTopBlock;
    final rhythmStatus = droppedPct >= 0.25
        ? 'fail'
        : (droppedPct >= 0.10 || (cadFrac > 0 && cadFrac < 0.70) ? 'warn' : 'ok');
    checks.add({
      'id': 'rhythm',
      'status': rhythmStatus,
      'title': 'Ritem in enakomernost menjav',
      'summary': rhythmStatus == 'ok'
          ? 'Barve se menjajo enakomerno po ritmu (izpuščenih ${(droppedPct * 100).round()} % udarcev).'
          : 'Izpuščenih ${(droppedPct * 100).round()} % pričakovanih menjav barve — glavni razlog blokade: ${_blockReasonLabel(topBlock)}.',
      'top_blocker': ?topBlock,
    });

    // 1b. Stride Consistency check (Konsistentnost načina menjave znotraj pesmi)
    final sgapTotal = (visual['sgap_total'] as num?)?.toInt() ?? 0;
    final domStride = (visual['dominant_stride'] as num?)?.toInt() ?? 2;
    final domShare = _d(visual, 'dominant_stride_pct');
    final strideChg = (visual['stride_changes'] as num?)?.toInt() ?? 0;
    final calmTog = (visual['calm_toggles'] as num?)?.toInt() ?? 0;
    final chgPerMin = strideChg / activeMin;
    final calmPerMin = calmTog / activeMin;
    final consistencyStatus = ((sgapTotal >= 10 && domShare < 0.55) ||
            (sgapTotal >= 10 &&
                domShare < 0.80 &&
                (chgPerMin >= 2.5 || calmPerMin >= 3.0)) ||
            chgPerMin >= 4.0 ||
            calmPerMin >= 4.0)
        ? 'fail'
        : ((sgapTotal >= 10 && domShare < 0.72) ||
                chgPerMin >= 1.8 ||
                calmPerMin >= 2.0)
            ? 'warn'
            : 'ok';
    final domPct = (domShare * 100).round();
    final consistencySummary = consistencyStatus == 'ok'
        ? 'Enoten način menjave znotraj glasbe (prevladujoči korak $domStride: $domPct % menjav, $strideChg preklopov koraka).'
        : (sgapTotal >= 10 && domShare >= 0.80
            ? 'Prevladujoči korak $domStride ($domPct % menjav), vendar pogosti kratki preklopi ($strideChg× korak, $calmTog× mirni način).'
            : 'Nekonsistenten korak menjave ($strideChg preklopov koraka, $calmTog vklopov/izklopov mirnega načina${sgapTotal >= 10 ? '; prevladujoči korak $domStride le $domPct %' : ''}).');
    checks.add({
      'id': 'consistency',
      'status': consistencyStatus,
      'title': 'Konsistentnost načina menjave (korak 1 / 2 / 4)',
      'summary': consistencySummary,
    });

    // 2. Tempo stability check
    final nonOctJumps = findings
        .where((f) => f['type'] == 'bpm_jump' && f['sev'] != 'low')
        .length;
    final warnJumps = max(3, (activeMin * 0.5).round());
    final failJumps = max(5, (activeMin * 1.0).round());
    final effLock = _d(lock, 'effective_lock_pct');
    final tempoStatus = (nonOctJumps >= failJumps || (snapshots.isNotEmpty && effLock < 0.40))
        ? 'fail'
        : (nonOctJumps >= warnJumps || (snapshots.isNotEmpty && effLock < 0.65)
            ? 'warn'
            : 'ok');
    checks.add({
      'id': 'tempo',
      'status': tempoStatus,
      'title': 'Stabilnost tempa',
      'summary': tempoStatus == 'ok'
          ? 'Tempo je stabilen (${(effLock * 100).round()} % časa zaklenjen, $nonOctJumps večjih skokov).'
          : 'Zaznanih $nonOctJumps skokov tempa (zaklep ritma ${(effLock * 100).round()} %).',
    });

    // 3. Calm / Never-freeze check
    final droughts = findings.where((f) => f['type'] == 'swap_drought').length;
    final calmStatus = droughts >= 2 ? 'fail' : (droughts == 1 ? 'warn' : 'ok');
    checks.add({
      'id': 'calm',
      'status': calmStatus,
      'title': 'Mirni deli in odzivnost brez zamrznitve',
      'summary': calmStatus == 'ok'
          ? 'Brez nezaželenih zamrznitev med predvajanjem glasbe.'
          : 'Zaznanih $droughts premorov menjav barve (≥6 s) med aktivno glasbo.',
    });

    // 4. Brightness & System/Sync check
    final dropPct = _d(perf, 'frame_drop_pct');
    final thermal = (power['thermal_peak'] as num?)?.toInt() ?? 0;
    final staleWindows = snapshots
        .where((s) => _d(s, 'sync_stale_pct') >= 0.5)
        .length;
    final radioDegraded = appHealth?['radio_degraded'] == true;
    final uiDegraded = appHealth?['ui_degraded'] == true;
    final uiJankPct = (appHealth?['ui_jank_pct'] as num?)?.toDouble() ?? 0.0;
    final coldStartMs = (appHealth?['cold_start_ms'] as num?)?.toInt() ?? 0;
    final sysFail =
        (role == 'client' && staleWindows >= 2) ||
        dropPct > 25.0 ||
        thermal >= 3 ||
        uiJankPct >= 30.0;
    final sysWarn =
        (role == 'client' && staleWindows == 1) ||
        dropPct > 10.0 ||
        thermal == 2 ||
        radioDegraded ||
        uiDegraded ||
        uiJankPct >= 15.0 ||
        coldStartMs >= 4000;
    final sysStatus = sysFail ? 'fail' : (sysWarn ? 'warn' : 'ok');

    String sysSummary;
    if (sysStatus == 'ok') {
      sysSummary = 'Zaslon in sistem delujeta gladko brez pregrevanja ali zatikanja.';
    } else {
      final issues = <String>[];
      if (role == 'client' && staleWindows > 0) {
        issues.add('izpad skupinskih paketov v $staleWindows oknih (sync_stale)');
      }
      if (dropPct > 10.0 || thermal >= 2) {
        issues.add(
          'zatikanje sličic (${dropPct.toStringAsFixed(1)} %) ali segrevanje naprave (stopnja $thermal)',
        );
      }
      if (radioDegraded) {
        issues.add('začasni zastoji Wi-Fi/BLE radia (circuit breaker aktiven)');
      }
      if (uiDegraded || uiJankPct >= 15.0) {
        issues.add('zatikanje domačega UI (${uiJankPct.toStringAsFixed(1)} % sličic > 20 ms)');
      }
      if (coldStartMs >= 4000) {
        issues.add('počasen zagon aplikacije ($coldStartMs ms)');
      }
      final joined = issues.join('; ');
      sysSummary = issues.isEmpty
          ? 'Zaslon in sistem delujeta gladko brez pregrevanja ali zatikanja.'
          : 'Zaznano: $joined.';
    }
    checks.add({
      'id': 'system',
      'status': sysStatus,
      'title': role == 'client' ? 'Skupinska sinhronizacija in naprava' : 'Delovanje naprave in zaslona',
      'summary': sysSummary,
    });

    return checks;
  }

  /// Validates a remote DSP configuration map and returns plain-language
  /// warnings for any conflicting or SPEC-violating parameter combinations.
  static List<Map<String, String>> detectConfigConflicts(
    Map<String, dynamic> cfg,
  ) {
    double numOf(String k, [double def = 0.0]) =>
        (cfg[k] as num?)?.toDouble() ?? def;
    final warnings = <Map<String, String>>[];

    if (numOf('bl_prefer_stride_2') >= 0.5 &&
        numOf('se_density_cadence') >= 0.5) {
      warnings.add({
        'code': 'stride_conflict',
        'severity': 'high',
        'keys': 'bl_prefer_stride_2, se_density_cadence',
        'message':
            'bl_prefer_stride_2=1 preglasi se_density_cadence=1 in onemogoči menjavo na vsako dobo (stride 1) nad 75 BPM.',
      });
    }
    if (numOf('calm_enabled', 0.0) < 0.5 && numOf('calm_energy_thresh') >= 0.30) {
      warnings.add({
        'code': 'calm_without_pulse_state',
        'severity': 'high',
        'keys': 'calm_enabled, calm_energy_thresh',
        'message':
            'calm_enabled=0 ob vklopljenem calm_energy_thresh ne zazna NO PULSE v srednje glasnih delih brez bobnov.',
      });
    }
    if (numOf('brt_decay_enabled') >= 0.5 && numOf('brt_env') >= 0.5) {
      warnings.add({
        'code': 'brightness_override',
        'severity': 'high',
        'keys': 'brt_decay_enabled, brt_env',
        'message':
            'brt_decay_enabled=1 povozi gladek nadzor svetlosti brt_env=1 in povzroča sunkovite skoke svetlosti ob menjavi barve.',
      });
    }
    if (numOf('bl_accent_cadence') >= 0.5) {
      warnings.add({
        'code': 'accent_cadence_active',
        'severity': 'mid',
        'keys': 'bl_accent_cadence',
        'message':
            'bl_accent_cadence=1 preglasi standardno gostoto udarcev (SPEC R1).',
      });
    }
    if (numOf('vsg_enabled') >= 0.5 && numOf('vocal_filter_enabled') >= 0.5) {
      warnings.add({
        'code': 'double_vocal_suppression',
        'severity': 'high',
        'keys': 'vsg_enabled, vocal_filter_enabled',
        'message':
            'Sočasen vklop vsg_enabled=1 in vocal_filter_enabled=1 duši zaznavo udarcev do 98,5 % na posnetkih s šibkim sub-basom.',
      });
    }
    if (numOf('bex_hold_max_ms', 4000.0) > 8000.0) {
      warnings.add({
        'code': 'bex_hold_too_long',
        'severity': 'mid',
        'keys': 'bex_hold_max_ms',
        'message':
            'bex_hold_max_ms=${numOf('bex_hold_max_ms').round()} ms zadržuje stari tempo ob menjavi komada predolgo (SPEC R5 zahteva <= 5000 ms).',
      });
    }
    if (numOf('aa_tempo_dwell_enabled') >= 0.5 &&
        numOf('aa_dwell_bypass_conf', 0.78) > 0.90) {
      warnings.add({
        'code': 'unreachable_dwell_bypass',
        'severity': 'mid',
        'keys': 'aa_dwell_bypass_conf',
        'message':
            'aa_dwell_bypass_conf=${numOf('aa_dwell_bypass_conf')} je nedosegljiv (>0.90) in upočasni vse prehode med skladbami.',
      });
    }
    if (cfg.containsKey('se_rms_gate_enabled') &&
        numOf('se_rms_gate_enabled', 1.0) < 0.5) {
      warnings.add({
        'code': 'rms_gate_disabled',
        'severity': 'mid',
        'keys': 'se_rms_gate_enabled',
        'message':
            'se_rms_gate_enabled=0 izklopi prilagodljivi prag tišine in upočasni odziv v tišjih uvodih ter premorih.',
      });
    }
    return warnings;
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

  /// Mean over rows that actually carry [key] — a window that never emitted it
  /// must not be read as a zero.
  static double _avgOf(List<Map<String, dynamic>> rows, String key) {
    final vals =
        rows.where((r) => r[key] != null).map((r) => _d(r, key)).toList();
    if (vals.isEmpty) return 0.0;
    return vals.fold(0.0, (a, b) => a + b) / vals.length;
  }

  static double _avgMax(List<Map<String, dynamic>> rows, String key) {
    if (rows.isEmpty) return 0.0;
    return rows.map((r) => _d(r, key)).fold(0.0, (a, b) => a > b ? a : b);
  }

  /// Median over rows where [key] is present and > 0. 0.0 = no data.
  static double _p50(List<Map<String, dynamic>> rows, String key) {
    final vals = rows.map((r) => _d(r, key)).where((v) => v > 0).toList()..sort();
    if (vals.isEmpty) return 0.0;
    return vals[vals.length ~/ 2];
  }

  static double _d(Map<String, dynamic> m, String k) =>
      (m[k] as num?)?.toDouble() ?? 0.0;

  static double _r1(double v) => (v * 10).roundToDouble() / 10;
  static double _r2(double v) => (v * 100).roundToDouble() / 100;
  static double _r3(double v) => (v * 1000).roundToDouble() / 1000;
}

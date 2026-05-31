import 'dart:math';
import 'dart:typed_data';
import '../audio/audio_analyzer.dart';
import 'supabase_service.dart';

/// Collects DSP telemetry during a session for opted-in beta testers.
///
/// Works for both host (local microphone) and client (received sync data) —
/// [onAudioFrame] is called from the same [_onAnalyzedData] handler in both
/// roles, so network-quality metrics (packet loss) are captured automatically.
///
/// Sampling strategy:
///   • Every audio frame → accumulate into 2-second window averages
///   • Every 2 s → flush window to a snapshot row (max 900 = 30 min)
///   • On session end → send aggregate + full snapshot batch to Supabase
///
/// All methods are no-ops when the user has not opted in.
abstract final class BetaTelemetryService {
  // ── State ──────────────────────────────────────────────────────────────────
  static bool _optIn = false;
  static String _sessionId = '';
  static String _role = 'solo';
  static DateTime? _sessionStart;

  // Session-level frame counter (used by shouldShowRating)
  static int _frameCount = 0;

  // 2-second rolling window
  static int _winFrames = 0;
  static int _winBpmFrames = 0;
  static double _winBpmSum = 0;
  static double _winConfSum = 0;
  static double _winEnergySum = 0;
  static double _winRmsSum = 0;
  static final Float64List _winBands = Float64List(6); // pre-alloc, zeroed per window
  static double _winCentroidSum = 0;
  static double _winAgcSum = 0;
  static int _winBeatCount = 0;
  static int _lastSnapshotMs = 0;

  // OSF diagnostic accumulators (per 2-second window)
  static double _winOsfSum = 0;
  static double _winOsfMax = 0;    // peak OSF value in this window
  static int _winSilentFrames = 0; // frames where rms < 0.006 (silence gate)

  // BPM velocity accumulator (for detecting gradual tempo drift in DJ sets)
  static double _winBpmVelSum = 0;
  static double _winBpmVelAbsMax = 0; // largest absolute velocity in window

  // Freeze counter: frames where bpmConfidence < 0.28 AND energy > 0.25
  // (screen is frozen but music is playing — key diagnostic for Bug 1).
  // Threshold raised 0.12→0.25 to match _freezeEscapeEnergyThresh in SwapEffect.
  static int _winFreezeFrames = 0;

  // Pulse confidence accumulator (for diagnosing false-positive triggers)
  static double _winPulseConfSum = 0;
  static int _winPulseFrames = 0;

  // BeatClock confidence state frame counters (per 2-second window)
  // Enables per-venue quality scoring: high searching_pct = problematic room.
  static int _winLockedFrames = 0;
  static int _winDriftingFrames = 0;
  static int _winSearchingFrames = 0;

  // MusicalSection frame counters (per 2-second window) — correlate freeze/searching with breaks/vocals.
  static int _winSectionSteady = 0;
  static int _winSectionBuildup = 0;
  static int _winSectionDrop = 0;
  static int _winSectionBreak = 0;

  // Visual event counters (per 2-second window)
  // swap_count: actual color changes — low = frozen screen, high = flickering
  // freeze_escapes: Bug 1 fix triggers — high = venue with BPM dropout issues
  // kick_refractories: Bug 2 fix triggers — high = reverb-heavy room
  static int _winSwapCount = 0;
  static int _winFreezeEscapes = 0;
  static int _winKickRefractories = 0;

  // v1.1.0 Phase 2 shadow telemetry: counts how many ticks the new
  // BeatScheduler-based gate would emit per window if it were driving the
  // visual.  We do NOT act on it yet — pure observation, so we can compare
  // gate cadence vs. the live SwapEffect's `swap_count` in real sessions.
  // Healthy outcome (post-integration target): v2_would_swap ≈ beat_count
  // and ≪ swap_count when the current pipeline is over-firing.
  static int _winV2WouldSwap = 0;
  static int _winForceSwaps = 0;
  static int _winPreSchedules = 0;

  // TransientGuard rejections: off-beat native PLL beats rejected by the
  // confirmation buffer.  High count = room with frequent claps/applause;
  // also confirms the guard is active and protecting the beat grid.
  static int _winTransientGuardRejects = 0;

  // Acoustic presence accumulator (0–1 EMA from AcousticEvidence).
  // Lets the webapp plot when presence damping was active (presence < 0.60).
  static double _winPresenceSum = 0;
  static int _winPresenceFrames = 0;

  // Acoustic-evidence gate counters.
  //   evidence_silent_skips: predictive swaps refused because the mic reports
  //     silence — high in a session usually means the song ended mid-set or
  //     the user paused playback.  Low is expected.
  //   masked_rescues: pre-schedule fired while beat was masked (audio present
  //     but PLL not detecting a beat).  High = song has lots of breakdowns /
  //     vocal passages; confirms the rescue path is carrying weight.
  static int _winEvidenceSilentSkips = 0;
  static int _winMaskedRescues = 0;

  // Main-beat gate: counts of side-beat swaps that were rejected because
  // not enough time had passed since the last swap.  Useful to compare
  // against swap_count — a healthy session shows side_rejects ≈ swap_count
  // (roughly one rejection per accepted side swap).  Very high = gate may
  // be too strict; very low = either music is sparse or gate is too lax.
  static int _winMainBeatSideRejects = 0;

  // Audio-to-visual latency accumulator (ms). Captured on every confirmed
  // swap from `BetaTelemetryService.onLatencySample`. Used by [DspLearner]
  // to converge [DspParams.systemLatencyMs] per-device.
  static double _winLatSampleSum = 0;
  static int _winLatSampleCount = 0;
  static double _winLatSampleMax = 0;

  // Network latency accumulator (client role only — 0 for solo/host)
  // Tracks average RTT per 2-second window; 0 = not a client or no data yet.
  static double _winLatencySum = 0;
  static int _winLatencyFrames = 0;

  // Phase 6: pipeline-watchdog telemetry (per 2-s window).
  //   pipeline_susp_pct  — % frames where state != ok (covers suspicious +
  //                        recoveringSoftReset). High = unstable native pipeline.
  //   soft_resets        — frame count where state == recoveringSoftReset
  //                        (the watchdog set this only on the trigger frame).
  //   plugin_frozen_pct  — % frames where pluginFrozen == true.
  static int _winPipelineSuspFrames = 0;
  static int _winSoftResetCount = 0;
  static int _winPluginFrozenFrames = 0;

  // Phase 7: visual-boredom rotation hints (per 2-s window).
  // Force is sticky (the detector keeps returning force every tick until the
  // consumer rotates), so we count rising edges rather than frames.
  static int _winBoredomForceEvents = 0;
  static int _winBoredomSoftEvents = 0;
  // Cross-window edge state — NOT cleared by _resetWindow().
  static RotateUrgency _lastBoredomUrgency = RotateUrgency.none;

  // Snapshot buffer — flushed to Supabase at session end
  static final List<Map<String, dynamic>> _snapshots = [];

  // Per-beat event buffer — max 7200 events in RAM (~2 h at 60 BPM, ~56 min at 128 BPM).
  // NOT trimmed after mid-session flushes: sendBeatEvents does an UPSERT that
  // replaces the entire row, so trimming would cause later flushes to overwrite
  // earlier beats and lose the session history (same bug as the snapshot trim).
  // The 7200-entry cap already bounds memory (~1.4 MB); no additional trim needed.
  static final List<Map<String, dynamic>> _beatEvents = [];
  static const _maxBeatEvents = 7200;  // write gate (~2 h at 60 BPM, ~56 min at 128 BPM)

  // Track last-flushed buffer sizes. If neither buffer has grown since the
  // previous successful mid-session flush we skip the upload entirely — this
  // avoids re-serialising and re-uploading the same ~MB-sized payload during
  // silence/breaks, which was blocking the main isolate (JSON build runs sync)
  // and starving the audio analysis path — symptom: visuals stop swapping
  // and translations/beats are missed deeper into long sessions.
  static int _lastFlushedSnapshotCount = 0;
  static int _lastFlushedBeatCount = 0;

  // ── Control ────────────────────────────────────────────────────────────────

  /// Called when user toggles the beta improvement switch mid-session.
  static void setOptIn(bool v) => _optIn = v;

  // ── Visual event hooks (called from SwapEffect, zero-alloc) ───────────────

  /// Call every time the visualizer performs an actual color swap.
  static void onColorSwap() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winSwapCount++;
  }

  /// v1.1.0 Phase 2 shadow telemetry.  Called every time the new
  /// [BeatSchedulerGate] would emit a tick if it were driving the visual.
  /// Pure observation — does not cause a swap.  See [_winV2WouldSwap].
  static void onV2WouldSwap() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winV2WouldSwap++;
  }

  /// Call when the freeze-escape mechanism (Bug 1 fix) overrides the warmup
  /// block and allows a swap after [_freezeEscapeMs] of frozen screen.
  static void onFreezeEscape() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winFreezeEscapes++;
  }

  /// Call when the kick refractory (Bug 2 fix) blocks a detected kick because
  /// it arrived within [_kickRefractoryMs] of the previous kick.
  static void onKickRefractory() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winKickRefractories++;
  }

  /// Call when the P0 force-swap bypass fires — records how often the
  /// "guaranteed on strong beat" path is taken (useful for learner tuning:
  /// too many = thresholds too loose; too few = thresholds too tight).
  static void onForceSwap() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winForceSwaps++;
  }

  /// Call when the P1 pre-schedule path fires a swap ahead of the beat.
  static void onPreSchedule() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winPreSchedules++;
  }

  /// Call when a predictive swap path refused to fire because the
  /// acoustic-evidence gate reports silence.  Counts phantom swaps avoided.
  static void onEvidenceSilentSkip() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winEvidenceSilentSkips++;
  }

  /// Call when the pre-schedule path fired inside a masked state — audio is
  /// present but the PLL has not produced a beat for > 1.5 beat periods.
  /// This is the "flywheel rescue" that keeps the visual alive during vocal
  /// sections and breakdowns.
  static void onMaskedRescue() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winMaskedRescues++;
  }

  /// Call when TransientGuard rejected an off-beat native PLL event.
  /// Records how often the guard is protecting the locked beat grid from
  /// claps, applause, and other sudden loud transients.
  static void onTransientGuardReject() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winTransientGuardRejects++;
  }

  /// Call once per audio frame with the current acoustic presence (0–1).
  /// Used to verify presence-damping is active when music fades.
  static void onPresenceSample(double presence) {
    if (!_optIn || _sessionId.isEmpty) return;
    _winPresenceSum += presence;
    _winPresenceFrames++;
  }

  /// Call when the MainBeatGate rejected a side-beat swap because not
  /// enough time had elapsed since the previous swap.  This is the
  /// primary "I prevented a flicker" signal for the whole system.
  static void onMainBeatSideReject() {
    if (!_optIn || _sessionId.isEmpty) return;
    _winMainBeatSideRejects++;
  }

  /// Record one audio-to-visual latency sample in milliseconds. Typically
  /// `paintNowMs - audioFrameTimestampMs` measured inside SwapEffect. The
  /// learner uses the session average to update [DspParams.systemLatencyMs].
  static void onLatencySample(double ms) {
    if (!_optIn || _sessionId.isEmpty) return;
    if (ms <= 0 || ms > 500) return; // obvious outliers
    _winLatSampleSum += ms;
    _winLatSampleCount++;
    if (ms > _winLatSampleMax) _winLatSampleMax = ms;
  }

  /// Call once per audio frame with the current network latency for client
  /// devices. Pass 0 or skip for solo/host. Accumulated into a per-window
  /// average that is stored in the [latency_ms] column of beta_dsp_log.
  static void onNetworkLatency(double latencyMs) {
    if (!_optIn || _sessionId.isEmpty || latencyMs <= 0) return;
    _winLatencySum += latencyMs;
    _winLatencyFrames++;
  }

  /// Call at the start of every visualizer session.
  /// [optIn] is read once here; use [setOptIn] if the user toggles mid-session.
  /// [role]: 'solo' | 'host' | 'client'
  static void startSession(String sessionId, {required bool optIn, required String role}) {
    _optIn = optIn;
    _sessionId = sessionId;
    _role = role;
    _sessionStart = DateTime.now();
    _frameCount = 0;
    _snapshots.clear();
    _beatEvents.clear();
    _lastFlushedSnapshotCount = 0;
    _lastFlushedBeatCount = 0;
    _lastSnapshotMs = DateTime.now().millisecondsSinceEpoch;
    _lastBoredomUrgency = RotateUrgency.none;
    _resetWindow();
  }

  static void _resetWindow() {
    _winFrames = 0; _winBpmFrames = 0; _winBpmSum = 0;
    _winConfSum = 0; _winEnergySum = 0; _winRmsSum = 0;
    _winBands.fillRange(0, 6, 0.0);
    _winCentroidSum = 0; _winAgcSum = 0; _winBeatCount = 0;
    _winOsfSum = 0; _winOsfMax = 0; _winSilentFrames = 0;
    _winBpmVelSum = 0; _winBpmVelAbsMax = 0;
    _winFreezeFrames = 0;
    _winPulseConfSum = 0; _winPulseFrames = 0;
    _winLockedFrames = 0; _winDriftingFrames = 0; _winSearchingFrames = 0;
    _winSectionSteady = 0; _winSectionBuildup = 0; _winSectionDrop = 0; _winSectionBreak = 0;
    _winSwapCount = 0; _winV2WouldSwap = 0; _winFreezeEscapes = 0; _winKickRefractories = 0;
    _winForceSwaps = 0; _winPreSchedules = 0;
    _winEvidenceSilentSkips = 0; _winMaskedRescues = 0;
    _winTransientGuardRejects = 0;
    _winPresenceSum = 0; _winPresenceFrames = 0;
    _winMainBeatSideRejects = 0;
    _winLatSampleSum = 0; _winLatSampleCount = 0; _winLatSampleMax = 0;
    _winLatencySum = 0; _winLatencyFrames = 0;
    // Phase 6/7: pipeline + boredom counters. _lastBoredomUrgency is
    // intentionally preserved across windows so a force that started in the
    // previous window is not re-counted here.
    _winPipelineSuspFrames = 0;
    _winSoftResetCount = 0;
    _winPluginFrozenFrames = 0;
    _winBoredomForceEvents = 0;
    _winBoredomSoftEvents = 0;
  }

  // ── Frame accumulation (~40 Hz, zero-alloc hot path) ──────────────────────

  /// Call on every [AnalyzedAudio] frame — works for both host and client roles.
  static void onAudioFrame(AnalyzedAudio audio) {
    if (!_optIn || _sessionId.isEmpty) return;
    _frameCount++;

    // Window accumulators (no allocations)
    _winFrames++;
    if (audio.bpm > 0) { _winBpmSum += audio.bpm; _winBpmFrames++; }
    _winConfSum += audio.bpmConfidence;
    _winEnergySum += audio.energyLevel;
    _winRmsSum += audio.raw.rms;
    final b = audio.raw.bands;
    for (int i = 0; i < 6 && i < b.length; i++) { _winBands[i] += b[i]; }
    _winCentroidSum += audio.spectralCentroid;
    _winAgcSum += audio.gainFactor;
    if (audio.isBeat) _winBeatCount++;

    // OSF accumulators
    final osf = audio.raw.nativeOsf ?? 0.0;
    _winOsfSum += osf;
    if (osf > _winOsfMax) _winOsfMax = osf;
    if (audio.raw.rms < 0.006) _winSilentFrames++;

    // BPM velocity — tracks tempo drift for post-session DJ analysis
    final bpmVel = audio.bpmVelocity;
    _winBpmVelSum += bpmVel;
    final absVel = bpmVel.abs();
    if (absVel > _winBpmVelAbsMax) _winBpmVelAbsMax = absVel;

    // Freeze frame: music is audible, BPM confidence is low, AND BeatClock is not
    // locked. When locked, the flywheel fires swaps regardless of bpm_conf so the
    // screen is NOT actually frozen — counting those frames inflated freeze_pct to
    // 50%+ in perfectly working sessions. Only count when clock is drifting/searching
    // because then swaps genuinely depend on bpm_conf and can stall.
    if (audio.bpmConfidence < 0.28 &&
        audio.energyLevel > 0.25 &&
        audio.beatClockState != BeatConfidence.locked) {
      _winFreezeFrames++;
    }

    // Pulse confidence accumulation — high avg with low beat rate = false positives
    if (audio.pulseConfidence > 0) {
      _winPulseConfSum += audio.pulseConfidence;
      _winPulseFrames++;
    }

    // BeatClock confidence state counters — diagnose per-venue BPM lock quality
    switch (audio.beatClockState) {
      case BeatConfidence.locked:    _winLockedFrames++;    break;
      case BeatConfidence.drifting:  _winDriftingFrames++;  break;
      case BeatConfidence.searching: _winSearchingFrames++; break;
    }

    switch (audio.musicalSection) {
      case MusicalSection.steady:       _winSectionSteady++;   break;
      case MusicalSection.buildup:      _winSectionBuildup++;  break;
      case MusicalSection.drop:         _winSectionDrop++;     break;
      case MusicalSection.breakSection: _winSectionBreak++;    break;
    }

    // Phase 6: pipeline-watchdog state. recoveringSoftReset fires only on
    // the soft-reset frame, so frame-counting it doubles as an event count.
    switch (audio.pipelineState) {
      case WatchdogState.ok:
        break;
      case WatchdogState.suspicious:
        _winPipelineSuspFrames++;
        break;
      case WatchdogState.recoveringSoftReset:
        _winPipelineSuspFrames++;
        _winSoftResetCount++;
        break;
    }
    if (audio.pluginFrozen) _winPluginFrozenFrames++;

    // Phase 7: rising-edge of visual-rotate hints. Force is sticky until the
    // consumer rotates, so without edge detection we'd count it every frame.
    final urg = audio.visualRotateHint;
    if (urg != _lastBoredomUrgency) {
      if (urg == RotateUrgency.force) _winBoredomForceEvents++;
      if (urg == RotateUrgency.soft)  _winBoredomSoftEvents++;
      _lastBoredomUrgency = urg;
    }

    // Single DateTime.now() call per frame — reused for both beat events and flush check.
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Per-beat event: capture exact DSP values at each beat trigger
    if (audio.isBeat && _beatEvents.length < _maxBeatEvents) {
      final tS = _sessionStart != null
          ? (nowMs - _sessionStart!.millisecondsSinceEpoch) ~/ 1000
          : 0;
      _beatEvents.add({
        't_s':      tS,
        'osf':      _r3(osf),
        'bpm_conf': _r3(audio.bpmConfidence),
        'bpm':      _r1(audio.bpm),
        'bass':     b.length > 1 ? _r3(b[1]) : 0.0,
        'treble':   b.length > 5 ? _r3(b[5]) : 0.0,
        'bands':    [for (int i = 0; i < 6 && i < b.length; i++) _r3(b[i])],
        'section':  audio.musicalSection.name,
        'clk':      switch (audio.beatClockState) {
          BeatConfidence.locked    => 'L',
          BeatConfidence.drifting  => 'D',
          BeatConfidence.searching => 'S',
        },
      });
    }

    // Flush snapshot every 2 s, hard cap at 5400 rows (3 h of data).
    if (nowMs - _lastSnapshotMs >= 2000 && _snapshots.length < 5400) {
      _flushWindow(nowMs);
    }
  }

  static void _flushWindow(int nowMs) {
    if (_winFrames == 0) return;
    final n = _winFrames.toDouble();
    final tS = _sessionStart != null
        ? (nowMs - _sessionStart!.millisecondsSinceEpoch) ~/ 1000
        : 0;
    final avgRms = _winRmsSum / n;
    // dBFS: logarithmic loudness scale. 0 dBFS = full scale, −60 dBFS = near-silence.
    // Clamp to −60 dB floor to avoid −inf from pure silence windows.
    final rmsDb = avgRms > 1e-6
        ? (20.0 * _log10(avgRms)).clamp(-60.0, 0.0)
        : -60.0;

    _snapshots.add({
      't_s':          tS,
      'bpm':          _r1(_winBpmFrames > 0 ? _winBpmSum / _winBpmFrames : 0.0),
      'bpm_conf':     _r3(_winConfSum / n),
      'bpm_vel_avg':  _r3(_winBpmVelSum / n),        // avg BPM/s drift (signed)
      'bpm_vel_max':  _r3(_winBpmVelAbsMax),          // peak absolute drift
      'is_beat_pct':  _r3(_winBeatCount / n),
      'energy':       _r3(_winEnergySum / n),
      'rms':          _r3(avgRms),
      'rms_db':       _r1(rmsDb),                     // dBFS — more intuitive in webapp
      'bands':        [for (int i = 0; i < 6; i++) _r3(_winBands[i] / n)],
      'centroid':     _r3(_winCentroidSum / n),
      'agc_gain':     _r3(_winAgcSum / n),
      'osf_avg':      _r3(_winOsfSum / n),
      'osf_max':      _r3(_winOsfMax),
      'silent_pct':   _r3(_winSilentFrames / n),
      'freeze_pct':   _r3(_winFreezeFrames / n),      // % frames where screen is frozen
      'pulse_conf_avg': _r3(_winPulseFrames > 0 ? _winPulseConfSum / _winPulseFrames : 0.0),
      // BeatClock confidence state split — venue quality fingerprint
      'locked_pct':   _r3(_winLockedFrames / n),
      'drifting_pct': _r3(_winDriftingFrames / n),
      'searching_pct':_r3(_winSearchingFrames / n),
      // Coarse song section — % of window in each classifier state
      'steady_pct':   _r3(_winSectionSteady / n),
      'buildup_pct':  _r3(_winSectionBuildup / n),
      'drop_pct':     _r3(_winSectionDrop / n),
      'break_pct':    _r3(_winSectionBreak / n),
      // Visual event counters — direct UX quality metrics
      'swap_count':        _winSwapCount,
      'v2_would_swap':     _winV2WouldSwap,
      'freeze_escapes':    _winFreezeEscapes,
      'kick_refractories': _winKickRefractories,
      'force_swaps':       _winForceSwaps,
      'pre_schedules':     _winPreSchedules,
      'ev_silent_skips':   _winEvidenceSilentSkips,
      'masked_rescues':    _winMaskedRescues,
      'mbg_side_rejects':  _winMainBeatSideRejects,
      // Audio-to-visual latency (ms): avg, peak, sample count per window.
      'a2v_lat_avg_ms':    _r1(_winLatSampleCount > 0
          ? _winLatSampleSum / _winLatSampleCount : 0.0),
      'a2v_lat_max_ms':    _r1(_winLatSampleMax),
      'a2v_lat_samples':   _winLatSampleCount,
      // Network latency (client role only; 0 for solo/host)
      'latency_ms': _r1(_winLatencyFrames > 0 ? _winLatencySum / _winLatencyFrames : 0.0),
      // Phase 6/7: pipeline watchdog + visual-boredom telemetry.
      'pipeline_susp_pct':    _r3(_winPipelineSuspFrames / n),
      'soft_resets':          _winSoftResetCount,
      'plugin_frozen_pct':    _r3(_winPluginFrozenFrames / n),
      'boredom_force_events': _winBoredomForceEvents,
      'boredom_soft_events':  _winBoredomSoftEvents,
      // v1.0.2: transient guard + acoustic presence
      'tg_rejects':     _winTransientGuardRejects,
      'presence_avg':   _r3(_winPresenceFrames > 0 ? _winPresenceSum / _winPresenceFrames : 0.0),
      // Spectral kick classifier: avg bass ratio for the window (0–1).
      // > 0.30 = kick-dominated; < 0.18 = clap/broadband-dominated.
      'bass_ratio_avg': () {
        final bassE = _winBands[0] + _winBands[1];
        final totalE = bassE + _winBands[2] + _winBands[3] + _winBands[4] + _winBands[5];
        return _r3(totalE > 0 ? bassE / totalE : 0.0);
      }(),
    });
    _lastSnapshotMs = nowMs;
    _resetWindow();
  }

  // ── Mid-session flush (crash protection) ──────────────────────────────────

  /// Sends all accumulated telemetry to Supabase as a crash-safety checkpoint.
  ///
  /// Call periodically (e.g. every 5 min) from the visualizer so data survives
  /// app crashes or force-kills during long sessions. The UPSERT overwrites the
  /// existing session row, so the DB always holds the latest snapshot batch.
  ///
  /// Snapshots and beat events are NOT trimmed after a flush — both use UPSERT
  /// which replaces the entire row, so trimming would discard early session data.
  /// Memory is bounded by the _maxBeatEvents (3600) and 900-snapshot caps.
  /// If Supabase is unreachable the full buffer is retained until the next flush.
  static Future<void> flushMidSession(String sessionId) async {
    if (!_optIn || sessionId.isEmpty) return;
    // Flush any partial window so the latest frames are included.
    if (_winFrames > 0) _flushWindow(DateTime.now().millisecondsSinceEpoch);

    final snapCount = _snapshots.length;
    final beatCount = _beatEvents.length;
    final snapsChanged = snapCount != _lastFlushedSnapshotCount;
    final beatsChanged = beatCount != _lastFlushedBeatCount;

    // Skip the entire upload when nothing has been appended since the last
    // successful flush. The UPSERT would otherwise re-send the full (and
    // ever-growing) payload, blocking the main isolate on JSON serialisation
    // — that is the dominant cause of late-session jank.
    if (!snapsChanged && !beatsChanged) return;

    if (snapsChanged && _snapshots.isNotEmpty) {
      try {
        await SupabaseService.sendBetaDspBatch(
          sessionId: sessionId,
          role: _role,
          snapshots: List.from(_snapshots),
        );
        _lastFlushedSnapshotCount = snapCount;
      } catch (_) {
        // Network error — keep full buffer so nothing is lost on retry.
      }
    }

    if (beatsChanged && _beatEvents.isNotEmpty) {
      try {
        await SupabaseService.sendBeatEvents(
          sessionId: sessionId,
          events: List.from(_beatEvents),
        );
        _lastFlushedBeatCount = beatCount;
      } catch (_) {
        // Network error — keep full buffer.
      }
    }
    // Snapshots / beat events intentionally NOT trimmed — UPSERT replaces the
    // whole row, so trimming would discard early-session history.
  }

  // ── Session end ────────────────────────────────────────────────────────────

  /// Fire-and-forget at the end of a session (safe to call from dispose).
  ///
  /// [packetLossCount] / [totalPackets]: client-side UDP sequence gap tracking.
  /// Pass 0/0 for solo and host sessions (no packet loss concept on sender side).
  /// Optional post-session hook — invoked with the snapshots list before it
  /// is cleared. [DspLearner] registers here to nudge per-device overrides.
  /// Kept as a static callback so the telemetry service does not depend on
  /// the learner directly (keeps dependency graph simple for tests).
  static Future<void> Function(List<Map<String, dynamic>> snapshots)?
      onSessionEnd;

  static Future<void> stopSession({
    int packetLossCount = 0,
    int totalPackets = 0,
  }) async {
    if (!_optIn || _sessionId.isEmpty) return;
    final sid = _sessionId;

    // Flush remaining window data
    if (_winFrames > 0) _flushWindow(DateTime.now().millisecondsSinceEpoch);

    // Give the learner a chance to read snapshots before we clear them.
    // Failures in the hook must not block the Supabase flush.
    if (onSessionEnd != null && _snapshots.isNotEmpty) {
      try {
        await onSessionEnd!(List.from(_snapshots));
      } catch (_) {/* never break telemetry on learner error */}
    }

    // Send DSP time series in a single batch insert
    if (_snapshots.isNotEmpty) {
      await SupabaseService.sendBetaDspBatch(
        sessionId: sid,
        role: _role,
        snapshots: List.from(_snapshots),
        packetLossCount: packetLossCount,
        totalPackets: totalPackets,
      );
      _snapshots.clear();
    }

    // Send per-beat diagnostic events (threshold calibration data)
    if (_beatEvents.isNotEmpty) {
      await SupabaseService.sendBeatEvents(
        sessionId: sid,
        events: List.from(_beatEvents),
      );
      _beatEvents.clear();
    }
  }

  // ── Rating ─────────────────────────────────────────────────────────────────

  /// Returns true if a post-session rating prompt should be shown.
  /// Requires opt-in, an active session ID, and at least 10 frames of data
  /// (prevents showing the prompt for accidental/very short sessions).
  static bool get shouldShowRating =>
      _optIn && _sessionId.isNotEmpty && _frameCount > 300;

  /// Read-only view of the in-memory snapshots, for the post-session learner.
  /// Returned list is a defensive copy — mutations do not affect telemetry.
  /// Empty after [stopSession] has flushed the batch to Supabase.
  static List<Map<String, dynamic>> snapshotCopy() => List.from(_snapshots);

  /// Read-only view of the per-beat event buffer, for [SessionReport].
  /// Must be called BEFORE [stopSession] (which clears the buffer).
  static List<Map<String, dynamic>> beatEventsCopy() => List.from(_beatEvents);

  /// Total frames accumulated in the current session (never reset until
  /// [startSession] is called again).
  static int get sessionFrameCount => _frameCount;

  /// Send a star rating (1–5) with optional free-text comment.
  static Future<void> sendRating(int rating, {String? comment}) async {
    if (_sessionId.isEmpty) return;
    await SupabaseService.sendSessionRating(
      sessionId: _sessionId,
      rating: rating,
      comment: comment,
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  static double _r1(double v) => (v * 10).roundToDouble() / 10;
  static double _r3(double v) => (v * 1000).roundToDouble() / 1000;

  /// log₁₀ via natural log identity: log10(x) = ln(x) / ln(10).
  static double _log10(double x) => log(x) / ln10;
}

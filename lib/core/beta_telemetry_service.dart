import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show FrameTiming;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../audio/audio_analyzer.dart';
import 'device/device_checker.dart';
import 'supabase_service.dart';

/// Collects DSP telemetry during every session (capture is always on).
///
/// Works for both host (local microphone) and client (received sync data) —
/// [onAudioFrame] is called from the same [_onAnalyzedData] handler in both
/// roles, so network-quality metrics (packet loss) are captured automatically.
///
/// Sampling strategy:
///   • Every audio frame → accumulate into 2-second window averages
///   • Every 2 s → flush window to a snapshot row (max 5400 = 3 h)
///   • On session end → decide the upload tier, then send the batch
///
/// Upload tiering (public launch): capture runs for everyone, but the heavy
/// streams (beta_dsp_log + beta_beat_events) are only UPLOADED when
/// `heavyEnabled && (anomaly || sampled || betaOptIn)` — see [decideTier].
/// All knobs live in remote_config (telemetry_heavy_enabled,
/// telemetry_sample_pct) so tiering is switchable without an app release.
abstract final class BetaTelemetryService {
  // ── State ──────────────────────────────────────────────────────────────────
  static bool _optIn = false;

  // ── Upload tiering (public-launch telemetry) ───────────────────────────────
  // Capture is always on; these decide whether the heavy streams are uploaded.
  //   _heavyEnabled / _samplePct: remote_config kill-switch + deterministic
  //     device-day sampling (stable per device per calendar day).
  //   _heavyUpload: null until decideTier() runs; sendRating can flip a
  //     withheld session to heavy when the user rates ≤ 2.
  static bool _heavyEnabled = true;
  static int _samplePct = 100;
  static bool _sampled = true;
  static bool _crashedInSession = false;
  static bool? _heavyUpload;
  static List<String> _heavyReasons = const [];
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
  // Clarity gates the native PLL beat gate (aa_native_gate_clarity, floor 0.45).
  // Without it in the log we cannot tell a genuinely beat-less passage from the
  // gate holding swaps on quiet-but-musical input.
  static double _winClaritySum = 0;
  static final Float64List _winBands = Float64List(6); // pre-alloc, zeroed per window
  static double _winCentroidSum = 0;
  static double _winAgcSum = 0;
  static int _winBeatCount = 0;
  static int _winSrcNativeN = 0;
  static double _winDartBpmSum = 0;
  static int _winDartBpmN = 0;
  static int _lastSnapshotMs = 0;

  // OSF diagnostic accumulators (per 2-second window)
  static double _winOsfSum = 0;
  static double _winOsfMax = 0;    // peak OSF value in this window
  static int _winSilentFrames = 0; // frames where rms < 0.006 (silence gate)

  // Tempo-bank salience (nativeSalience, builds >= 1.6.4; absent before).
  // Logged as a distribution rather than a mean because the mean is dragged by
  // the peaks — offline the same signal reads 1.1 on pink noise and 10–21 on a
  // plain kick — while any gate placed on it lives on the low end. p10 is the
  // number that decides whether a threshold would have held.
  static double _winSalSum = 0;
  static final Float64List _winSal = Float64List(256);
  static int _winSalN = 0;

  // Swap-gap histogram, bins 1/2/3/4/5+ beats. The gap a listener actually
  // perceives is musical, not wall-clock, so it is measured against the grid
  // that was live at the swap. swap_count alone cannot show this: an average of
  // 2 beats is equally consistent with every gap being 2 and with alternating
  // 1 and 3, and only the second is the cadence the owner rejects.
  static final Int32List _winGapHist = Int32List(5);

  /// Withheld-swap counts per window, keyed by the `_logBlock` tag. A map
  /// rather than a fixed list so a new tag needs no schema thought; it is
  /// serialised to one short `tag:n;tag:n` string per window.
  static final Map<String, int> _winBlocks = <String, int>{};

  // NativeOctaveGuard observability (1.6.6, logging only). Session bdc246db
  // held the highest native confidence of the evening (conf_raw 0.249) and the
  // lowest native usage (src_nat 0.025). The guard's latch is the one arbiter
  // exit that ignores confidence, so it is the only candidate — and it was not
  // logged at all. Three things are needed to settle it: how much of the
  // session the latch was held, what latched it, and whether it is implicated
  // in the Dart tempo jumps.
  static int _winNoctSusN = 0;
  static final List<String> _winNoctEv = <String>[];
  static final List<String> _winJumpEv = <String>[];

  // Effective native direct-onset gate (2026-07-12). Set by the visualizer
  // from AudioReactiveController.lastAdaptiveOsfThresh (~1 Hz native
  // telemetry). 0.0 = not yet reported (old native build / simulated audio).
  static double osfGateEff = 0.0;
  static double _winOsfGateSum = 0;
  static int _winOsfGateN = 0;

  // Native processFrame cost (ms/buffer), WITHOUT the blocking capture read.
  // Set by the visualizer from AudioReactiveController.lastDspOnlyMs (~1 Hz
  // native telemetry). 0.0 = not reported (iOS / simulated / older build).
  // The hop is 10.667 ms at 48 kHz / 512, so this window average is the audio
  // thread's headroom stated as a number — avg_dsp_ms never was.
  static double dspOnlyMs = 0.0;
  static double _winDspOnlySum = 0;
  static int _winDspOnlyN = 0;

  // ── SNR-gate observability (Phase 0 instrumentation) ──────────────────────
  // Per-window sums of the gate internals so the webapp can plot gate health
  // against loudness (rms_db already emitted). WHY: quiet-music "doesn't move"
  // is an SNR-discrimination problem; we need field data on snr/mask/noiseFloor
  // vs. dB before touching the gate. _winGatePassFrames counts frames where the
  // mask was open enough to pass onset (mask >= 0.15, the silent-enter knee).
  static double _winGateSnrSum = 0;
  static double _winGateMaskSum = 0;
  static double _winGateNfSum = 0;
  static double _winGateKneeMarginSum = 0;
  static int _winGatePassFrames = 0;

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

  // Grid-vs-music offset (goff, ms) accumulators. The MEAN is a known
  // threshold artifact (it tracks avg_thresh), so only the per-window SPREAD
  // is exported: that is how far the swap phase wanders inside one window,
  // which is what the learner scores.
  static double _winGoffSum = 0;
  static double _winGoffSqSum = 0;
  static int _winGoffN = 0;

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

  // Converged AdaptiveFireLead accumulator (ms). Fed when local AdaptiveFireLead
  // has converged; consumed by [DspLearner] r7 (dark-launched via learn_lead_enabled)
  // to warm-start `se_fire_lead_ms` on the next session.
  static double _winFireLeadSum = 0;
  static int _winFireLeadN = 0;

  // Network latency accumulator (client role only — 0 for solo/host)
  // Tracks average RTT per 2-second window; 0 = not a client or no data yet.
  static double _winLatencySum = 0;
  static int _winLatencyFrames = 0;

  // Frame render times for the current 2-s window (ms), fed by the visualizer
  // ticker via [onFrameTime]. Capped at 512 samples (2 s at 120 Hz = 240, so
  // the cap only guards against pathological tickers). p95 + drop rate are
  // computed at window flush → frame_p95_ms[] / frame_drop_pct[] columns.
  static final List<double> _winFrameTimes = [];

  // Visual drawn luminance (0..1) per 2-s window, fed via [onVisualBrightness].
  // Distinguishes NO PULSE breathing from an actual visual freeze in the webapp.
  static double _winBrtSum = 0;
  static double _winBrtMin = 1.0;
  static double _winBrtMax = 0.0;
  static int _winBrtN = 0;

  // Group sync offset & staleness per 2-s window (client role), fed via [onSyncSample].
  static double _winSyncOffSum = 0;
  static int _winSyncOffN = 0;
  static int _winSyncStaleN = 0;
  static int _winSyncTotalN = 0;

  // ── Battery / power telemetry ──────────────────────────────────────────────
  // Sampled on a ~15 s timer (battery level changes slowly; polling the native
  // channel every audio frame would be wasteful). The latest sample is stamped
  // into each 2-s snapshot so the webapp can plot drain over the session.
  //   _curBattery: latest level 0..1, or -1 before the first sample.
  //   _curThermal: latest thermal index (0=nominal 1=fair 2=serious 3=critical).
  //   _batteryStart/_batteryEnd: first/last sampled level for drain %/hr.
  //   _thermalPeak: highest thermal index seen this session.
  //   _lowPowerSeen: true if low-power mode was active at any sample.
  static Timer? _batteryTimer;
  static double _curBattery = -1;
  static int _curThermal = 0;
  static double _batteryStart = -1;
  static double _batteryEnd = -1;
  static int _thermalPeak = 0;
  static bool _lowPowerSeen = false;
  // Last observed low-power state — used to detect edges between samples so
  // the SessionEventLogger receives a single `low_power_change` event when the
  // user toggles battery saver mid-session (not on every 15 s sample).
  static bool? _lastLowPower;
  static bool _isChargingSeen = false;
  static bool _curIsCharging = false;
  static bool? _lastCharging;
  static String _pluggedType = 'none';
  static double? _curBatteryCurrentMa;
  static double _batteryCurrentSum = 0;
  static int _batteryCurrentN = 0;
  static double? _curBatteryTempC;
  static double? _batteryTempStart;
  static double? _batteryTempPeak;
  static int? _curBatteryVoltageMv;
  static double? _batteryChargeStartMah;
  static double? _batteryChargeEndMah;
  static double? _batteryCapacityMah;

  /// Fired when the battery-saver / low-power mode flips between samples.
  /// Wire-up point for [SessionEventLogger.logLowPowerChange].
  static void Function(bool on)? onLowPowerChange;

  /// Fired when the device charging state flips between samples (plugged/unplugged).
  /// Wire-up point for [SessionEventLogger.logChargingChange].
  static void Function(bool charging, String plugged)? onChargingChange;

  /// Fired when the thermal state changes between samples. Both edges are
  /// reported so the timeline shows exactly when the device heated up and
  /// when it cooled down.
  static void Function(int from, int to)? onThermalTransition;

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
  // A swap gap straddles flushes, so its two endpoints must survive one.
  static int _lastSwapMs = 0;
  static double _gapBpm = 0;
  // Rising edges of the guard latch and of the Dart tempo, same reasoning.
  static bool _lastNoctSuspect = false;
  static double _lastJumpBpm = 0;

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
  // issue-135: windows / beats the server CONFIRMED holding (delta mode only).
  static int _dspDeltaSent = 0;
  static int _beatDeltaSent = 0;

  // ── Control ────────────────────────────────────────────────────────────────

  /// Called when user toggles the beta improvement switch mid-session.
  static void setOptIn(bool v) => _optIn = v;

  // ── Visual event hooks (called from SwapEffect, zero-alloc) ───────────────

  /// Call every time the visualizer performs an actual color swap.
  static void onColorSwap() {
    if (_sessionId.isEmpty) return;
    _winSwapCount++;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_lastSwapMs > 0 && _gapBpm > 0) {
      _winGapHist[swapGapBin(now - _lastSwapMs, _gapBpm)]++;
    }
    _lastSwapMs = now;
  }

  /// Call every time a colour swap was withheld, with the `_logBlock` tag
  /// (`pg`, `gc`, `up`, `rf`, `abs`, `rfp`, `pp`, `ph`). The gap histogram shows the
  /// hole; only this shows which gate dug it — and the same counts inside
  /// `SessionEventLogger` never leave the device (they live in the local-only
  /// `beat_sample` timeline event), so a field session cannot be attributed
  /// without them here.
  static void onSwapBlocked(String reason) {
    if (_sessionId.isEmpty) return;
    _winBlocks[reason] = (_winBlocks[reason] ?? 0) + 1;
  }

  /// Swaps counted in the window that has not been flushed yet.
  @visibleForTesting
  static int get winSwapCount => _winSwapCount;

  /// Arms the visual-event counters without [startSession]'s battery timers and
  /// platform channels. Tests only.
  @visibleForTesting
  static void debugArmCounters(String sessionId) {
    _sessionId = sessionId;
    _winSwapCount = 0;
  }

  /// v1.1.0 Phase 2 shadow telemetry.  Called every time the new
  /// [BeatSchedulerGate] would emit a tick if it were driving the visual.
  /// Pure observation — does not cause a swap.  See [_winV2WouldSwap].
  static void onV2WouldSwap() {
    if (_sessionId.isEmpty) return;
    _winV2WouldSwap++;
  }

  /// Call when the freeze-escape mechanism (Bug 1 fix) overrides the warmup
  /// block and allows a swap after [_freezeEscapeMs] of frozen screen.
  static void onFreezeEscape() {
    if (_sessionId.isEmpty) return;
    _winFreezeEscapes++;
  }

  /// Call when the kick refractory (Bug 2 fix) blocks a detected kick because
  /// it arrived within [_kickRefractoryMs] of the previous kick.
  static void onKickRefractory() {
    if (_sessionId.isEmpty) return;
    _winKickRefractories++;
  }

  /// Call when the P0 force-swap bypass fires — records how often the
  /// "guaranteed on strong beat" path is taken (useful for learner tuning:
  /// too many = thresholds too loose; too few = thresholds too tight).
  static void onForceSwap() {
    if (_sessionId.isEmpty) return;
    _winForceSwaps++;
  }

  /// Call when the P1 pre-schedule path fires a swap ahead of the beat.
  static void onPreSchedule() {
    if (_sessionId.isEmpty) return;
    _winPreSchedules++;
  }

  /// Call when a predictive swap path refused to fire because the
  /// acoustic-evidence gate reports silence.  Counts phantom swaps avoided.
  static void onEvidenceSilentSkip() {
    if (_sessionId.isEmpty) return;
    _winEvidenceSilentSkips++;
  }

  /// Call when the pre-schedule path fired inside a masked state — audio is
  /// present but the PLL has not produced a beat for > 1.5 beat periods.
  /// This is the "flywheel rescue" that keeps the visual alive during vocal
  /// sections and breakdowns.
  static void onMaskedRescue() {
    if (_sessionId.isEmpty) return;
    _winMaskedRescues++;
  }

  /// Call when TransientGuard rejected an off-beat native PLL event.
  /// Records how often the guard is protecting the locked beat grid from
  /// claps, applause, and other sudden loud transients.
  static void onTransientGuardReject() {
    if (_sessionId.isEmpty) return;
    _winTransientGuardRejects++;
  }

  /// Records one grid-vs-music offset sample (ms, positive = grid late).
  /// Fed from the same gated-onset rising edge that drives GridPhaseBias.
  static void recordGridOffset(double offsetMs) {
    if (_sessionId.isEmpty || !offsetMs.isFinite) return;
    _winGoffSum += offsetMs;
    _winGoffSqSum += offsetMs * offsetMs;
    _winGoffN++;
  }

  /// Call once per audio frame with the current acoustic presence (0–1).
  /// Used to verify presence-damping is active when music fades.
  static void onPresenceSample(double presence) {
    if (_sessionId.isEmpty) return;
    _winPresenceSum += presence;
    _winPresenceFrames++;
  }

  /// Call when the MainBeatGate rejected a side-beat swap because not
  /// enough time had elapsed since the previous swap.  This is the
  /// primary "I prevented a flicker" signal for the whole system.
  static void onMainBeatSideReject() {
    if (_sessionId.isEmpty) return;
    _winMainBeatSideRejects++;
  }

  /// Record one audio-to-visual latency sample in milliseconds. Typically
  /// `paintNowMs - audioFrameTimestampMs` measured inside SwapEffect. The
  /// learner uses the session average to update [DspParams.systemLatencyMs].
  static void onLatencySample(double ms) {
    if (_sessionId.isEmpty) return;
    if (ms <= 0 || ms > 500) return; // obvious outliers
    _winLatSampleSum += ms;
    _winLatSampleCount++;
    if (ms > _winLatSampleMax) _winLatSampleMax = ms;
  }

  /// Call once per rendered ticker frame with the frame time in milliseconds.
  /// Feeds the per-window frame_p95_ms / frame_drop_pct arrays so jank can be
  /// correlated with thermal/battery/DSP state on the session timeline.
  static void onFrameTime(double ms) {
    if (_sessionId.isEmpty || ms <= 0) return;
    if (_winFrameTimes.length < 512) _winFrameTimes.add(ms);
  }

  /// What one rendered frame cost: vsync start to raster finish (build +
  /// raster + the wait between them), from the engine's own [FrameTiming].
  ///
  /// Not the ticker interval: that is the vsync cadence, so on iOS
  /// `frame_p95_ms` read 16.7 in every window of 1.0.0+151 while the same
  /// sessions had 89 ms frames (work/issue-95.md).
  static double frameSpanMs(FrameTiming t) => t.totalSpan.inMicroseconds / 1000.0;

  /// Feed a batch from `SchedulerBinding.addTimingsCallback`.
  static void onFrameTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      onFrameTime(frameSpanMs(t));
    }
  }

  /// Frame times in the window that has not been flushed yet.
  @visibleForTesting
  static List<double> get winFrameTimes => List.unmodifiable(_winFrameTimes);

  /// Record a converged local AdaptiveFireLead sample (ms) for [DspLearner] r7.
  static void onFireLeadSample(double leadMs) {
    if (_sessionId.isEmpty || !leadMs.isFinite || leadMs < 0.0 || leadMs > 120.0) {
      return;
    }
    _winFireLeadSum += leadMs;
    _winFireLeadN++;
  }

  /// Call once per audio frame with the current network latency for client
  /// devices. Pass 0 or skip for solo/host. Accumulated into a per-window
  /// average that is stored in the [latency_ms] column of beta_dsp_log.
  static void onNetworkLatency(double latencyMs) {
    if (_sessionId.isEmpty || latencyMs <= 0) return;
    _winLatencySum += latencyMs;
    _winLatencyFrames++;
  }

  /// Record drawn relative luminance (0..1) from the painter/drawGate seam.
  static void onVisualBrightness(double luminance) {
    if (_sessionId.isEmpty || !luminance.isFinite) return;
    final l = luminance.clamp(0.0, 1.0);
    _winBrtSum += l;
    if (_winBrtN == 0 || l < _winBrtMin) _winBrtMin = l;
    if (_winBrtN == 0 || l > _winBrtMax) _winBrtMax = l;
    _winBrtN++;
  }

  /// Record group sync offset (ms) and packet staleness (client role).
  static void onSyncSample({required double offsetMs, required bool stale}) {
    if (_sessionId.isEmpty || !offsetMs.isFinite) return;
    _winSyncTotalN++;
    if (stale) _winSyncStaleN++;
    if (offsetMs != 0.0) {
      _winSyncOffSum += offsetMs.abs();
      _winSyncOffN++;
    }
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
    _dspDeltaSent = 0;
    _beatDeltaSent = 0;
    _lastSnapshotMs = DateTime.now().millisecondsSinceEpoch;
    _lastBoredomUrgency = RotateUrgency.none;
    osfGateEff = 0.0;
    dspOnlyMs = 0.0;
    _resetWindow();

    // Reset the per-session tier decision and load remote_config knobs.
    _crashedInSession = false;
    _heavyUpload = null;
    _heavyReasons = const [];
    _initTierConfig(); // fire-and-forget; defaults fail open (full upload)

    // Reset + start battery sampling (every session — the power context feeds
    // report v3 for all users, not just beta testers).
    _batteryTimer?.cancel();
    _batteryTimer = null;
    _curBattery = -1;
    _curThermal = 0;
    _batteryStart = -1;
    _batteryEnd = -1;
    _thermalPeak = 0;
    _lowPowerSeen = false;
    _lastLowPower = null;
    _isChargingSeen = false;
    _curIsCharging = false;
    _lastCharging = null;
    _pluggedType = 'none';
    _curBatteryCurrentMa = null;
    _batteryCurrentSum = 0;
    _batteryCurrentN = 0;
    _curBatteryTempC = null;
    _batteryTempStart = null;
    _batteryTempPeak = null;
    _curBatteryVoltageMv = null;
    _batteryChargeStartMah = null;
    _batteryChargeEndMah = null;
    _batteryCapacityMah = null;
    _sampleBattery(); // immediate first sample so battery_start is populated
    _batteryTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _sampleBattery(),
    );
  }

  /// Loads tiering knobs from the cached remote_config (written by the startup
  /// screen) and draws the deterministic device-day sample. Fail-open: any
  /// error keeps the defaults (heavy enabled, 100 % sampled = full upload).
  static Future<void> _initTierConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('remote_config_cache') ?? '';
      if (raw.isNotEmpty) {
        final cfg = json.decode(raw) as Map<String, dynamic>;
        _heavyEnabled = cfg['telemetry_heavy_enabled']?.toString() != 'false';
        _samplePct =
            int.tryParse(cfg['telemetry_sample_pct']?.toString() ?? '') ?? 100;
      }
      // Deterministic sampling: stable per device per calendar day, so a
      // device is either in or out for the whole day (no per-session jitter).
      final deviceId = await SupabaseService.getDeviceId();
      final now = DateTime.now();
      final day = '${now.year}'
          '${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}';
      _sampled = _fnv1a('$deviceId$day') % 100 < _samplePct.clamp(0, 100);
    } catch (_) {
      // Fail open — keep defaults.
    }
  }

  /// FNV-1a 32-bit hash — cheap, stable across platforms.
  static int _fnv1a(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  /// Called from the global crash handlers in main.dart. A crash during an
  /// active session forces the heavy tier so the session is reconstructable.
  static void markCrash() {
    if (_sessionId.isNotEmpty) _crashedInSession = true;
  }

  /// Polls native runtime state and stamps the latest battery/thermal values.
  /// Fire-and-forget; failures fall back to the last known sample.
  static Future<void> _sampleBattery() async {
    if (_sessionId.isEmpty) return;
    try {
      final rt = await DeviceChecker.quickCheck();
      final level = rt.batteryLevel;
      final thermal = rt.thermalState.index; // nominal=0..critical=3
      final prevThermal = _curThermal;
      _curBattery = level;
      _curThermal = thermal;
      if (_batteryStart < 0) _batteryStart = level;
      _batteryEnd = level;
      if (thermal > _thermalPeak) _thermalPeak = thermal;
      if (rt.isLowPowerMode) _lowPowerSeen = true;

      final charging = rt.isCharging;
      _curIsCharging = charging;
      if (charging) _isChargingSeen = true;
      _pluggedType = rt.pluggedType;

      if (rt.batteryCurrentMa != null) {
        _curBatteryCurrentMa = rt.batteryCurrentMa;
        _batteryCurrentSum += rt.batteryCurrentMa!;
        _batteryCurrentN++;
      }

      if (rt.batteryTempC != null) {
        final temp = rt.batteryTempC!;
        _curBatteryTempC = temp;
        _batteryTempStart ??= temp;
        if (_batteryTempPeak == null || temp > _batteryTempPeak!) {
          _batteryTempPeak = temp;
        }
      }

      if (rt.batteryVoltageMv != null) {
        _curBatteryVoltageMv = rt.batteryVoltageMv;
      }

      if (rt.batteryChargeMah != null) {
        _batteryChargeStartMah ??= rt.batteryChargeMah;
        _batteryChargeEndMah = rt.batteryChargeMah;
      }

      if (rt.batteryCapacityMah != null) {
        _batteryCapacityMah = rt.batteryCapacityMah;
      }

      // Edge detection → session-event logger (no-op unless a hook is wired).
      if (thermal != prevThermal) {
        onThermalTransition?.call(prevThermal, thermal);
      }
      final low = rt.isLowPowerMode;
      if (_lastLowPower == null || _lastLowPower != low) {
        if (_lastLowPower != null) onLowPowerChange?.call(low);
        _lastLowPower = low;
      }
      if (_lastCharging == null || _lastCharging != charging) {
        if (_lastCharging != null) onChargingChange?.call(charging, rt.pluggedType);
        _lastCharging = charging;
      }
    } catch (_) {
      // Keep last known values on native channel failure.
    }
  }

  static void _resetWindow() {
    _winFrames = 0; _winBpmFrames = 0; _winBpmSum = 0;
    _winConfSum = 0; _winEnergySum = 0; _winRmsSum = 0; _winClaritySum = 0;
    _winBands.fillRange(0, 6, 0.0);
    _winCentroidSum = 0; _winAgcSum = 0; _winBeatCount = 0;
    _winSrcNativeN = 0; _winDartBpmSum = 0; _winDartBpmN = 0;
    _winOsfSum = 0; _winOsfMax = 0; _winSilentFrames = 0;
    _winSalSum = 0; _winSalN = 0;
    _winGapHist.fillRange(0, 5, 0);
    _winBlocks.clear();
    _winNoctSusN = 0; _winNoctEv.clear(); _winJumpEv.clear();
    _winOsfGateSum = 0; _winOsfGateN = 0;
    _winDspOnlySum = 0; _winDspOnlyN = 0;
    _winGateSnrSum = 0; _winGateMaskSum = 0; _winGateNfSum = 0;
    _winGateKneeMarginSum = 0; _winGatePassFrames = 0;
    _winBpmVelSum = 0; _winBpmVelAbsMax = 0;
    _winFreezeFrames = 0;
    _winPulseConfSum = 0; _winPulseFrames = 0;
    _winLockedFrames = 0; _winDriftingFrames = 0; _winSearchingFrames = 0;
    _winSectionSteady = 0; _winSectionBuildup = 0; _winSectionDrop = 0; _winSectionBreak = 0;
    _winSwapCount = 0; _winV2WouldSwap = 0; _winFreezeEscapes = 0; _winKickRefractories = 0;
    _winForceSwaps = 0; _winPreSchedules = 0;
    _winEvidenceSilentSkips = 0; _winMaskedRescues = 0;
    _winTransientGuardRejects = 0;
    _winGoffSum = 0; _winGoffSqSum = 0; _winGoffN = 0;
    _winPresenceSum = 0; _winPresenceFrames = 0;
    _winMainBeatSideRejects = 0;
    _winLatSampleSum = 0; _winLatSampleCount = 0; _winLatSampleMax = 0;
    _winFireLeadSum = 0; _winFireLeadN = 0;
    _winLatencySum = 0; _winLatencyFrames = 0;
    _winFrameTimes.clear();
    _winBrtSum = 0; _winBrtMin = 1.0; _winBrtMax = 0.0; _winBrtN = 0;
    _winSyncOffSum = 0; _winSyncOffN = 0; _winSyncStaleN = 0; _winSyncTotalN = 0;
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
    if (_sessionId.isEmpty) return;
    _frameCount++;

    // Window accumulators (no allocations)
    _winFrames++;
    if (audio.bpm > 0) { _winBpmSum += audio.bpm; _winBpmFrames++; _gapBpm = audio.bpm; }
    _winConfSum += audio.bpmConfidence;
    _winEnergySum += audio.energyLevel;
    _winRmsSum += audio.raw.rms;
    _winClaritySum += audio.clarity;
    final b = audio.raw.bands;
    for (int i = 0; i < 6 && i < b.length; i++) { _winBands[i] += b[i]; }
    _winCentroidSum += audio.spectralCentroid;
    _winAgcSum += audio.gainFactor;
    if (audio.isBeat) _winBeatCount++;
    // Tempo-source observability (2026-07-29): which estimator the arbiter is
    // on, and what the Dart histogram thought regardless. Lets a timeline
    // query attribute an octave error to native vs Dart. Observational only.
    if (audio.bpmSourceIsNative) _winSrcNativeN++;
    if (audio.dartBpm > 0) { _winDartBpmSum += audio.dartBpm; _winDartBpmN++; }

    // NativeOctaveGuard, logging only — see the accumulators. Both event lists
    // are capped: a window that produces more than a handful of edges is a
    // pathology the count alone already tells us about.
    final sus = audio.nativeOctaveSuspect;
    if (sus) _winNoctSusN++;
    if (sus && !_lastNoctSuspect && _winNoctEv.length < 8) {
      _winNoctEv.add('${audio.nativeOctaveReason}:'
          '${_r1(audio.nativeBpmRaw)}:${_r1(audio.dartBpm)}');
    }
    _lastNoctSuspect = sus;
    if (audio.dartBpm > 0) {
      if (_lastJumpBpm > 0 &&
          (audio.dartBpm - _lastJumpBpm).abs() / _lastJumpBpm > 0.15 &&
          _winJumpEv.length < 8) {
        _winJumpEv.add('${_r1(_lastJumpBpm)}>${_r1(audio.dartBpm)}:'
            '${sus ? 1 : 0}:${_r1(audio.nativeBpmRaw)}');
      }
      _lastJumpBpm = audio.dartBpm;
    }

    // OSF accumulators
    final osf = audio.raw.nativeOsf ?? 0.0;
    _winOsfSum += osf;
    if (osf > _winOsfMax) _winOsfMax = osf;
    final sal = audio.raw.nativeSalience;
    if (sal != null && _winSalN < _winSal.length) {
      _winSalSum += sal;
      _winSal[_winSalN++] = sal;
    }
    if (audio.raw.rms < 0.006) _winSilentFrames++;
    if (osfGateEff > 0) { _winOsfGateSum += osfGateEff; _winOsfGateN++; }
    if (dspOnlyMs > 0) { _winDspOnlySum += dspOnlyMs; _winDspOnlyN++; }

    // Phase 0: SNR-gate observability. Pure accumulation of the gate internals
    // snapshotted on AnalyzedAudio; no effect on DSP.
    _winGateSnrSum += audio.gateSnr;
    _winGateMaskSum += audio.gatingMask;
    _winGateNfSum += audio.gateNoiseFloor;
    _winGateKneeMarginSum += audio.gateKneeMargin;
    if (audio.gatingMask >= 0.15) _winGatePassFrames++;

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
      // Millisecond resolution: at 128 BPM beats are ~469 ms apart, so whole-second
      // truncation collapsed 2–3 beats onto one x-value and made inter-beat spacing
      // unreadable in the dashboard. Column is double precision[] already.
      final tS = _sessionStart != null
          ? _r3((nowMs - _sessionStart!.millisecondsSinceEpoch) / 1000.0)
          : 0.0;
      _beatEvents.add({
        't_s':      tS,
        'osf':      _r3(osf),
        'bpm_conf': _r3(audio.bpmConfidence),
        // Raw native PLL confidence — bpm_conf is fused with BeatClock state
        // (0.85 floor when locked), so it degenerates to a constant. This is
        // the honest tempo-certainty measurement.
        'conf_raw': _r3(audio.raw.nativeTempoConf ?? 0.0),
        'bpm':      _r1(audio.bpm),
        'bass':     b.length > 1 ? _r3(b[1]) : 0.0,
        // Unclamped bass — bands[1] saturates at 1.0 at loud venues.
        'bass_raw': _r3(audio.raw.nativeBassRaw ?? (b.length > 1 ? b[1] : 0.0)),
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

    final salSorted = _winSal.sublist(0, _winSalN)..sort();

    _snapshots.add({
      't_s':          tS,
      'bpm':          _r1(_winBpmFrames > 0 ? _winBpmSum / _winBpmFrames : 0.0),
      'bpm_conf':     _r3(_winConfSum / n),
      'bpm_vel_avg':  _r3(_winBpmVelSum / n),        // avg BPM/s drift (signed)
      'bpm_vel_max':  _r3(_winBpmVelAbsMax),          // peak absolute drift
      'is_beat_pct':  _r3(_winBeatCount / n),
      // Fraction of the window the arbiter spent on the native tempo source,
      // and the Dart histogram's own BPM — see the accumulators above.
      'src_nat':      _r3(_winSrcNativeN / n),
      'dart_bpm':     _r1(_winDartBpmN > 0 ? _winDartBpmSum / _winDartBpmN : 0.0),
      'energy':       _r3(_winEnergySum / n),
      'rms':          _r3(avgRms),
      'rms_db':       _r1(rmsDb),                     // dBFS — more intuitive in webapp
      'clarity':      _r3(_winClaritySum / n),
      'bands':        [for (int i = 0; i < 6; i++) _r3(_winBands[i] / n)],
      'centroid':     _r3(_winCentroidSum / n),
      'agc_gain':     _r3(_winAgcSum / n),
      'osf_avg':      _r3(_winOsfSum / n),
      'osf_max':      _r3(_winOsfMax),
      // Zero on any build whose native side does not publish salience.
      'sal_avg':      _r3(_winSalN > 0 ? _winSalSum / _winSalN : 0.0),
      'sal_p10':      _r3(quantile(salSorted, 0.10)),
      'sal_p50':      _r3(quantile(salSorted, 0.50)),
      'gap1':         _winGapHist[0],
      'gap2':         _winGapHist[1],
      'gap3':         _winGapHist[2],
      'gap4':         _winGapHist[3],
      'gap5p':        _winGapHist[4],
      'blk':          formatBlockCounts(_winBlocks),
      'noct_sus':     _r3(_winNoctSusN / n),
      'noct_ev':      _winNoctEv.join(';'),
      'jump_ev':      _winJumpEv.join(';'),
      // Effective native beat gate (adaptive on Android; fixed 0.70 elsewhere).
      // null until the first native telemetry event reports it.
      'osf_gate_eff': _winOsfGateN > 0 ? _r3(_winOsfGateSum / _winOsfGateN) : null,
      // Native processFrame ms/buffer against a 10.667 ms hop.
      // null until the first native telemetry event reports it.
      'dsp_only_ms': _winDspOnlyN > 0 ? _r3(_winDspOnlySum / _winDspOnlyN) : null,
      'silent_pct':   _r3(_winSilentFrames / n),
      // Phase 0: SNR-gate observability (bucket against rms_db in the webapp).
      'gate_snr_avg':          _r3(_winGateSnrSum / n),
      'gate_mask_avg':         _r3(_winGateMaskSum / n),
      'gate_nf_avg':           _r3(_winGateNfSum / n),
      'gate_knee_margin_avg':  _r3(_winGateKneeMarginSum / n),
      'gate_pass_pct':         _r3(_winGatePassFrames / n),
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
      // Converged local fire lead (ms) for DspLearner r7 (in-memory snapshot).
      'fire_lead_ms': _winFireLeadN > 0
          ? _r1(_winFireLeadSum / _winFireLeadN) : 0.0,
      'fire_lead_n': _winFireLeadN,
      // Network latency (client role only; 0 for solo/host)
      'latency_ms': _r1(_winLatencyFrames > 0 ? _winLatencySum / _winLatencyFrames : 0.0),
      // Battery / thermal — latest sampled values (null before first sample).
      'battery_pct': _curBattery >= 0 ? _r3(_curBattery) : null,
      'thermal': _curThermal,
      'is_charging': _curIsCharging ? 1 : 0,
      'battery_current_ma': _curBatteryCurrentMa != null ? _r1(_curBatteryCurrentMa!) : null,
      'battery_temp_c': _curBatteryTempC != null ? _r1(_curBatteryTempC!) : null,
      // Phase 6/7: pipeline watchdog + visual-boredom telemetry.
      'pipeline_susp_pct':    _r3(_winPipelineSuspFrames / n),
      'soft_resets':          _winSoftResetCount,
      'plugin_frozen_pct':    _r3(_winPluginFrozenFrames / n),
      'boredom_force_events': _winBoredomForceEvents,
      'boredom_soft_events':  _winBoredomSoftEvents,
      // v1.0.2: transient guard + acoustic presence
      'tg_rejects':     _winTransientGuardRejects,
      // Swap-phase wander inside this window (ms). Needs >= 3 samples for the
      // sd to mean anything; 0 samples reports null so the learner can skip.
      'goff_sd_ms': _winGoffN >= 3
          ? _r1(() {
              final mean = _winGoffSum / _winGoffN;
              final varr = (_winGoffSqSum / _winGoffN) - mean * mean;
              return varr > 0 ? sqrt(varr) : 0.0;
            }())
          : null,
      'goff_n': _winGoffN,
      'presence_avg':   _r3(_winPresenceFrames > 0 ? _winPresenceSum / _winPresenceFrames : 0.0),
      // Frame render performance for this window. p95 in ms; drop rate is a
      // 0–1 fraction of frames over 33.3 ms (30 fps budget), matching the
      // other *_pct columns in beta_dsp_log. 0.0 when too few samples.
      'frame_p95_ms': () {
        if (_winFrameTimes.length < 10) return 0.0;
        final sorted = List.of(_winFrameTimes)..sort();
        final idx = (sorted.length * 0.95).floor().clamp(0, sorted.length - 1);
        return _r1(sorted[idx]);
      }(),
      'frame_drop_pct': _winFrameTimes.length < 10
          ? 0.0
          : _r3(_winFrameTimes.where((t) => t > 33.3).length /
              _winFrameTimes.length),
      // Spectral kick classifier: avg bass ratio for the window (0–1).
      // > 0.30 = kick-dominated; < 0.18 = clap/broadband-dominated.
      'bass_ratio_avg': () {
        final bassE = _winBands[0] + _winBands[1];
        final totalE = bassE + _winBands[2] + _winBands[3] + _winBands[4] + _winBands[5];
        return _r3(totalE > 0 ? bassE / totalE : 0.0);
      }(),
      'brt_min': _winBrtN > 0 ? _r3(_winBrtMin) : 0.0,
      'brt_avg': _winBrtN > 0 ? _r3(_winBrtSum / _winBrtN) : 0.0,
      'brt_max': _winBrtN > 0 ? _r3(_winBrtMax) : 0.0,
      'sync_off_ms': _winSyncOffN > 0 ? _r1(_winSyncOffSum / _winSyncOffN) : 0.0,
      'sync_stale_pct': _winSyncTotalN > 0 ? _r3(_winSyncStaleN / _winSyncTotalN) : 0.0,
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
  /// Memory is bounded by the _maxBeatEvents (7200) and 5400-snapshot caps.
  /// If Supabase is unreachable the full buffer is retained until the next flush.
  ///
  /// Checkpoints respect the upload tier: only sessions that are plausibly
  /// heavy (beta opt-in, sampled in, or already anomalous) upload here, so
  /// Tier-0 sessions never pay the upload cost mid-session.
  static Future<void> flushMidSession(String sessionId) async {
    if (sessionId.isEmpty || !_heavyEnabled) return;
    if (!_optIn && !_sampled && _anomalyReasons(null).isEmpty) return;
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

    if (SupabaseService.telDelta) {
      await _flushDelta(sessionId, snapCount, beatCount);
      return;
    }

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
        // Only record the flush when the row actually landed. A rejected upsert
        // used to advance the counter anyway, so once the buffer hit
        // _maxBeatEvents and stopped growing, beatsChanged went false and the
        // row was never retried — leaving whichever earlier, shorter payload
        // last succeeded (session 66ebfcf9: one searching-state sample).
        if (await SupabaseService.sendBeatEvents(
          sessionId: sessionId,
          events: List.from(_beatEvents),
        )) {
          _lastFlushedBeatCount = beatCount;
        }
      } catch (_) {
        // Network error — keep full buffer.
      }
    }
    // Snapshots / beat events intentionally NOT trimmed — UPSERT replaces the
    // whole row, so trimming would discard early-session history.
  }

  /// issue-135 delta checkpoint: only the windows / beats the server does not
  /// hold yet. Offsets advance only on a confirmed write, so a failed
  /// checkpoint is re-sent whole by the next one.
  static Future<void> _flushDelta(
    String sessionId,
    int snapCount,
    int beatCount,
  ) async {
    // Single flight: two overlapping checkpoints on a slow network would both
    // send from the same offset, and out-of-order answers could leave the
    // offset above what is stored.
    if (_deltaInFlight) return;
    _deltaInFlight = true;
    try {
      // Both slices before any await — the buffers may be cleared meanwhile.
      final snaps = _snapshots.sublist(0, snapCount);
      final beats = _beatEvents.sublist(0, beatCount);
      await _flushDeltaSlices(sessionId, snaps, beats);
    } finally {
      _deltaInFlight = false;
    }
  }

  static bool _deltaInFlight = false;

  /// The row writer behind [_flushDelta]; a test swaps it for a fake.
  @visibleForTesting
  static Future<bool> Function({
    required String table,
    required String sessionId,
    required Map<String, dynamic> payload,
    required int offset,
  }) rowDeltaSender = SupabaseService.sendRowDelta;

  @visibleForTesting
  static int get dspDeltaSent => _dspDeltaSent;
  @visibleForTesting
  static int get beatDeltaSent => _beatDeltaSent;

  /// Test entry: one delta checkpoint over the given buffers.
  @visibleForTesting
  static Future<void> flushDeltaForTest(
    String sessionId,
    List<Map<String, dynamic>> snaps,
    List<Map<String, dynamic>> beats,
  ) => _flushDeltaSlices(sessionId, snaps, beats);

  @visibleForTesting
  static void resetDeltaForTest() {
    _dspDeltaSent = 0;
    _beatDeltaSent = 0;
    _deltaInFlight = false;
  }

  static Future<void> _flushDeltaSlices(
    String sessionId,
    List<Map<String, dynamic>> snaps,
    List<Map<String, dynamic>> beats,
  ) async {
    final snapCount = snaps.length;
    final beatCount = beats.length;
    if (snapCount > _dspDeltaSent) {
      if (await rowDeltaSender(
        table: 'beta_dsp_log',
        sessionId: sessionId,
        offset: _dspDeltaSent,
        payload: SupabaseService.betaDspPayload(
          sessionId: sessionId,
          snapshots: snaps,
          role: _role,
          offset: _dspDeltaSent,
        ),
      )) {
        _dspDeltaSent = snapCount;
        _lastFlushedSnapshotCount = snapCount;
      }
    }
    if (beatCount > _beatDeltaSent) {
      if (await rowDeltaSender(
        table: 'beta_beat_events',
        sessionId: sessionId,
        offset: _beatDeltaSent,
        payload: SupabaseService.beatEventsDeltaPayload(
          sessionId: sessionId,
          events: beats,
          offset: _beatDeltaSent,
        ),
      )) {
        _beatDeltaSent = beatCount;
        _lastFlushedBeatCount = beatCount;
      }
    }
  }

  // ── Upload tier decision ───────────────────────────────────────────────────

  /// Scans the RAM buffers for anomalies that justify a heavy upload even for
  /// sessions that were not sampled in. Cheap (≤5400 rows, no allocation in
  /// the loop). [reportScore] is the on-device session report score (0–100).
  static List<String> _anomalyReasons(
    int? reportScore, {
    double? droppedBeatsPct,
    int? bpmJumpCount,
    bool syncDegraded = false,
  }) {
    final reasons = <String>[];
    if (_crashedInSession) reasons.add('crash');
    var freeze = false, pluginFrozen = false;
    var softResets = 0;
    var searchingSum = 0.0;
    var droughts = 0, droughtRun = 0;
    var bpmJumps = 0;
    var staleSyncWindows = 0;
    double prevBpm = 0.0;
    for (final s in _snapshots) {
      if (((s['freeze_pct'] as num?)?.toDouble() ?? 0) > 0.3) freeze = true;
      if (((s['plugin_frozen_pct'] as num?)?.toDouble() ?? 0) > 0) {
        pluginFrozen = true;
      }
      if (((s['sync_stale_pct'] as num?)?.toDouble() ?? 0) >= 0.5) {
        staleSyncWindows++;
      }
      softResets += (s['soft_resets'] as num?)?.toInt() ?? 0;
      searchingSum += (s['searching_pct'] as num?)?.toDouble() ?? 0;
      // Non-silent BPM jumps >= 25% between consecutive 2-s windows.
      final bpm = (s['bpm'] as num?)?.toDouble() ?? 0.0;
      final silent = (s['silent_pct'] as num?)?.toDouble() ?? 0.0;
      final conf = (s['bpm_conf'] as num?)?.toDouble() ?? 0.0;
      if (bpm > 0 && silent < 0.5 && conf > 0.3) {
        if (prevBpm > 0 && (bpm - prevBpm).abs() / prevBpm >= 0.25) {
          bpmJumps++;
        }
        prevBpm = bpm;
      } else if (silent >= 0.5) {
        prevBpm = 0.0;
      }
      // Swap drought: ≥3 consecutive windows (6 s) with zero swaps while
      // music is clearly playing — the "frozen screen" the user actually sees.
      final energy = (s['energy'] as num?)?.toDouble() ?? 0;
      final swaps = (s['swap_count'] as num?)?.toInt() ?? 0;
      if (swaps == 0 && energy > 0.25) {
        droughtRun++;
        if (droughtRun == 3) droughts++;
      } else {
        droughtRun = 0;
      }
    }
    if (freeze) reasons.add('freeze');
    if (pluginFrozen) reasons.add('plugin_frozen');
    if (softResets > 0) reasons.add('soft_reset');
    if (_snapshots.isNotEmpty && searchingSum / _snapshots.length > 0.5) {
      reasons.add('searching');
    }
    if (droughts >= 2) reasons.add('droughts');
    if (bpmJumps >= 3 || (bpmJumpCount ?? 0) >= 5) reasons.add('bpm_jumps');
    final unflushedStale =
        _winSyncTotalN >= 4 && (_winSyncStaleN / _winSyncTotalN) >= 0.5;
    if ((droppedBeatsPct ?? 0) >= 0.25) reasons.add('cadence_drop');
    if (syncDegraded || staleSyncWindows >= 2 || unflushedStale) {
      reasons.add('sync_degraded');
    }
    if (_thermalPeak >= 2) reasons.add('thermal');
    if (reportScore != null && reportScore < 50) reasons.add('low_score');
    return reasons;
  }

  /// Decides whether this session uploads the heavy streams. Idempotent —
  /// the first call wins, so the visualizer can call it before
  /// updateAppSession (to stamp telemetry_tier / heavy_reasons on the session
  /// row) and [stopSession] reuses the same decision.
  ///
  /// Returns tier 1 (heavy uploaded) or 0 (light only) plus the reasons.
  static ({int tier, List<String> reasons}) decideTier({
    int? reportScore,
    double? droppedBeatsPct,
    int? bpmJumpCount,
    bool syncDegraded = false,
  }) {
    if (_heavyUpload != null) {
      return (tier: _heavyUpload! ? 1 : 0, reasons: _heavyReasons);
    }
    final anomalies = _anomalyReasons(
      reportScore,
      droppedBeatsPct: droppedBeatsPct,
      bpmJumpCount: bpmJumpCount,
      syncDegraded: syncDegraded,
    );
    final heavy = _heavyEnabled && (anomalies.isNotEmpty || _sampled || _optIn);
    _heavyUpload = heavy;
    _heavyReasons = heavy
        ? [
            ...anomalies,
            if (_sampled) 'sampled',
            if (_optIn) 'beta',
          ]
        : const [];
    return (tier: heavy ? 1 : 0, reasons: _heavyReasons);
  }

  /// Uploads the heavy streams (DSP batch + beat events) and clears the
  /// buffers on success-or-attempt. Shared by [stopSession] and the
  /// rating-triggered rescue in [sendRating].
  static Future<void> _uploadHeavy(
    String sid, {
    int packetLossCount = 0,
    int totalPackets = 0,
  }) async {
    // Each stream is caught independently: a DSP-batch failure must not
    // prevent the beat-event upload (and vice versa), and a throw here would
    // otherwise propagate out of the session-close Future.wait.
    if (_snapshots.isNotEmpty) {
      try {
        await SupabaseService.sendBetaDspBatch(
          sessionId: sid,
          role: _role,
          snapshots: List.from(_snapshots),
          packetLossCount: packetLossCount,
          totalPackets: totalPackets,
        );
        _snapshots.clear();
      } catch (_) {/* keep buffer — outbox/next flush retries */}
    }
    if (_beatEvents.isNotEmpty) {
      try {
        await SupabaseService.sendBeatEvents(
          sessionId: sid,
          events: List.from(_beatEvents),
        );
        _beatEvents.clear();
      } catch (_) {/* keep buffer */}
    }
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
    int? reportScore,
  }) async {
    if (_sessionId.isEmpty) return;
    final sid = _sessionId;

    // Stop battery polling and take one final reading for the end value.
    _batteryTimer?.cancel();
    _batteryTimer = null;
    await _sampleBattery();

    // Flush remaining window data
    if (_winFrames > 0) _flushWindow(DateTime.now().millisecondsSinceEpoch);

    // Give the learner a chance to read snapshots before we clear them.
    // Failures in the hook must not block the Supabase flush.
    if (onSessionEnd != null && _snapshots.isNotEmpty) {
      try {
        await onSessionEnd!(List.from(_snapshots));
      } catch (_) {/* never break telemetry on learner error */}
    }

    // Tier gate: upload the heavy streams only for sampled / anomalous /
    // beta-opt-in sessions (reuses an earlier decideTier() call if the
    // visualizer already made the decision for the session-row payload).
    // Tier-0 buffers are intentionally KEPT so a subsequent rating ≤ 2 can
    // still rescue them — startSession clears everything anyway.
    final decision = decideTier(reportScore: reportScore);
    if (decision.tier == 1) {
      await _uploadHeavy(
        sid,
        packetLossCount: packetLossCount,
        totalPackets: totalPackets,
      );
    }

    // Patch the session row with battery summary. drain %/hr is normalised over
    // the elapsed session time so short and long sessions are comparable.
    if (_batteryStart >= 0 && _batteryEnd >= 0) {
      final elapsedH = _sessionStart != null
          ? DateTime.now().difference(_sessionStart!).inSeconds / 3600.0
          : 0.0;
      final drainPctHr = elapsedH > 0.0167 && !_isChargingSeen // ≥1 min of discharging data
          ? ((_batteryStart - _batteryEnd) * 100.0) / elapsedH
          : null;
      const thermalNames = ['nominal', 'fair', 'serious', 'critical'];
      await SupabaseService.patchSessionBattery(
        sessionId: sid,
        batteryEnd: _batteryEnd,
        drainPctHr: drainPctHr,
        thermalPeak: thermalNames[_thermalPeak.clamp(0, 3)],
        lowPowerMode: _lowPowerSeen,
      );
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

  /// Power/thermal state for [SessionReport] v3. -1 when no sample was taken.
  static double get batteryStart => _batteryStart;
  static double get batteryEnd   => _batteryEnd;
  static int    get thermalPeak  => _thermalPeak;
  static bool   get lowPowerSeen => _lowPowerSeen;
  static bool   get isChargingSeen => _isChargingSeen;
  static String get pluggedType    => _pluggedType;
  static double? get batteryCurrentAvgMa =>
      _batteryCurrentN > 0 ? _batteryCurrentSum / _batteryCurrentN : null;
  static double? get batteryTempStartC => _batteryTempStart;
  static double? get batteryTempPeakC  => _batteryTempPeak;
  static int?    get batteryVoltageMv  => _curBatteryVoltageMv;
  static double? get batteryChargeStartMah => _batteryChargeStartMah;
  static double? get batteryChargeEndMah   => _batteryChargeEndMah;
  static double? get batteryCapacityMah    => _batteryCapacityMah;

  /// Deterministic sample percentage (0–100) for this device-day.
  /// Reported alongside the tier decision so the webapp can distinguish
  /// "not sampled" from "no telemetry".
  static int get samplePct => _samplePct;

  /// Total frames accumulated in the current session (never reset until
  /// [startSession] is called again).
  static int get sessionFrameCount => _frameCount;

  /// Send a star rating (1–5) with optional free-text comment.
  ///
  /// Rating ≤ 2 is an anomaly trigger that arrives AFTER the tier decision:
  /// if the heavy streams were withheld at stopSession, upload them now
  /// (buffers are kept for exactly this case and cleared at next startSession).
  static Future<void> sendRating(int rating, {String? comment}) async {
    if (_sessionId.isEmpty) return;
    await SupabaseService.sendSessionRating(
      sessionId: _sessionId,
      rating: rating,
      comment: comment,
    );
    if (rating <= 2 &&
        _heavyUpload == false &&
        _heavyEnabled &&
        (_snapshots.isNotEmpty || _beatEvents.isNotEmpty)) {
      _heavyUpload = true;
      _heavyReasons = ['rating'];
      await _uploadHeavy(_sessionId);
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  // Non-finite guard: a single NaN/Infinity (e.g. from a DSP soft-reset frame)
  // stored in a snapshot makes jsonEncode throw on EVERY subsequent upload —
  // the poisoned buffer then silently kills all heavy telemetry for the rest
  // of the session (observed: session 01831a63 stalls at 39/63.7 min).
  static double _r1(double v) => v.isFinite ? (v * 10).roundToDouble() / 10 : 0.0;
  static double _r3(double v) => v.isFinite ? (v * 1000).roundToDouble() / 1000 : 0.0;

  /// log₁₀ via natural log identity: log10(x) = ln(x) / ln(10).
  static double _log10(double x) => log(x) / ln10;
}

/// Nearest-rank quantile over an already-sorted list. Empty ⇒ 0.0.
double quantile(List<double> sorted, double q) => sorted.isEmpty
    ? 0.0
    : sorted[((sorted.length - 1) * q).round()];

/// One window's withheld-swap counts as `tag:n;tag:n`, tags sorted so two
/// windows with the same content produce the same string. Empty map ⇒ ''.
String formatBlockCounts(Map<String, int> counts) {
  if (counts.isEmpty) return '';
  final keys = counts.keys.toList()..sort();
  return [for (final k in keys) '$k:${counts[k]}'].join(';');
}

/// Histogram bin for one swap gap: index 0..4 for 1/2/3/4/5+ beats. A gap
/// shorter than a beat folds into bin 1 — the ear hears it as "immediately
/// again", not as its own category.
int swapGapBin(int gapMs, double bpm) =>
    (gapMs * bpm / 60000.0).round().clamp(1, 5) - 1;

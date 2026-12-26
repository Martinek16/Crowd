import '../../audio/session_clock.dart';
import '../../audio/effect_event_probe.dart';
import '../../audio/analyzed_noise_gate.dart';
import 'dart:async';
import 'dart:convert' as dart_convert;
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:ui' show FramePhase;
import 'dart:typed_data';
import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, TargetPlatform, mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../../app/di.dart';
import '../../common/custom_palette_guardrails.dart';
import '../../common/crowd_tokens.dart';
import '../../common/platform_system_ui.dart';
import '../../common/crowd_color_math.dart';
import '../../common/models.dart';
import '../../audio/audio_features.dart';
import '../../audio/audio_reactive_bridge.dart';
import '../../audio/audio_analyzer.dart';
import '../../core/beat_probe.dart';
import '../../audio/beat_explanation.dart';
import '../../audio/evidence_gate.dart';
import '../../audio/bp_tempo_hold.dart' show bpHoldAlias;
import '../../audio/grid_shadow.dart';
import '../../audio/silence_detector.dart';
import '../../audio/audio_reactive_controller.dart';
import '../../audio/clock_sync.dart';
import '../../audio/acoustic_lag.dart';
import '../../core/permissions_service.dart';
import '../../audio/grid_offset_probe.dart';
import '../../audio/time_sync.dart';
import '../../audio/swap_quality_monitor.dart';
import '../../audio/latency_calibration.dart';
import '../../audio/swap_scheduler.dart';
import '../../audio/host_grid_steer.dart';
import '../../audio/grid_descriptor.dart';
import '../../audio/tempo_sureness.dart';
import '../../audio/musical_conductor.dart';
import '../../audio/show_state.dart';
import '../../audio/speech_calm_gate.dart';
import '../../audio/section_level.dart';
import '../../audio/show_clock.dart';
import '../../core/binary_protocol.dart';
import '../../core/crash_reporter.dart';
import '../../core/local_notifications_service.dart';
import '../../core/stage_shortcuts.dart';
import '../../core/supabase_outbox.dart';
import '../../core/udp_transport.dart';
import '../../core/device/device_checker.dart';
import '../../common/app_state.dart' show AppStateData;
import '../../platform/torch_service.dart';
import '../../platform/network_lock_service.dart';
import '../../platform/beat_click_service.dart';
import '../../platform/channels/device_state_channel.dart';
import 'acoustic_evidence.dart';
import 'sound_quality.dart';
import 'start_breath.dart';
import 'content_dim.dart';
import 'call_watch.dart';
import 'visualizer_effects.dart';
import 'calm_torch.dart';
import 'flash_fade.dart';
import 'brightness_env.dart';
import 'brightness_breathing.dart';
import 'torch_follow.dart';
import 'unified_brightness_envelope.dart';
import '../../core/logger.dart';
import 'brightness_steps.dart';
import 'flash_limiter.dart';
import 'quiet_auto_close.dart';
import 'visual_safety_seam.dart';
import 'visualizer_painter.dart';
import 'microphone_permission_view.dart';
import 'audio_status_banner.dart';
import 'visualizer_intro_overlay.dart';
import 'debug_overlay.dart';
import 'hold_to_exit_indicator.dart';
import 'show_status_overlay.dart';
import '../group_mode/connection_plan.dart';
import 'stage_gesture_controller.dart';
import '../group_mode/connection_probe.dart';
import 'visualizer_overlay_theme.dart';
import '../group_mode/group_repository.dart';
import '../group_mode/group_session.dart';
import '../../l10n/app_localizations.dart';
import '../group_mode/group_state.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'camera_visible_brand_painter.dart';
import 'camera_brand_gate.dart';
import '../../core/analytics.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/app_info.dart';
import '../../core/ab_split.dart';
import '../../core/alt_split.dart';
import '../../core/adaptive_beat_threshold.dart';
import '../../core/beta_telemetry_service.dart';
import '../../core/device_param_store.dart';
import '../../core/dsp_config_v2.dart';
import '../../core/dsp_params.dart';
import '../../core/session_event_logger.dart';
import '../../core/sync_telemetry.dart';
import '../../core/device/device_avatar.dart';
import '../../core/session_report.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/display_latency.dart';
import '../../core/show_log.dart';
import '../../core/show_log_recorder.dart';
import '../../core/supabase_service.dart';

Route<void>? _lastShow;

/// Pushes a show. Ignored while the last one is still closing: its dispose runs
/// only after the exit transition and would switch the keep-awake, brightness
/// and mic off under the new show (issue-179).
void pushShow(NavigatorState navigator, Route<void> route) {
  final last = _lastShow;
  if (last != null && !last.isActive && last.navigator != null) return;
  _lastShow = route;
  unawaited(navigator.push(route));
}

class VisualizerScreen extends ConsumerStatefulWidget {
  final VisualizerRole role;
  final GroupSession? session;

  const VisualizerScreen({
    super.key,
    this.role = VisualizerRole.solo,
    this.session,
  });

  @override
  ConsumerState<VisualizerScreen> createState() => _VisualizerScreenState();
}

class _VisualizerScreenState extends ConsumerState<VisualizerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  StreamSubscription<AnalyzedAudio>? _analyzedSubscription;
  StreamSubscription<VisualizerSettings>? _settingsSubscription;
  StreamSubscription<BinaryPacket>? _udpSubscription;
  StreamSubscription<bool>? _silenceSubscription;

  // Ticker-driven repaint for smooth 60fps rendering
  AudioFeatures? _lastFeatures;
  late final Ticker _renderTicker;
  final ValueNotifier<bool> _repaintNotifier = ValueNotifier(false);
  // Low-rate (~4 Hz) tick for UI chrome that doesn't need 60 fps:
  // connection signal badge, freshness indicators, anything that only changes
  // on the order of hundreds of ms. Saves dozens of unnecessary rebuilds/s.
  final ValueNotifier<int> _slowTicker = ValueNotifier(0);
  Timer? _slowTickerTimer;
  // Auto-close after sustained silence (battery + clean session end).
  // Raised to 120 s (Issue 52) so quiet acoustic/piano passages don't prematurely terminate.
  Timer? _silenceAutoCloseTimer;
  static const Duration _silenceAutoCloseAfter = Duration(seconds: 120);

  // Mid-session auto-close. SilenceDetector stops reporting once it has heard
  // audio even once, by design — it drives the startup overlay, which must not
  // reappear during a quiet passage. So the timer above can only ever arm
  // before the first note, and a session whose music is switched off runs on
  // until the phone is picked up. This watches the analyzer's own hysteretic
  // silence state instead, and needs no timer: the audio callback is the clock.
  final QuietAutoClose _quietAutoClose = QuietAutoClose();

  // Watchdog: restart audio if no features arrive for too long
  Timer? _audioWatchdog;
  // Demo frames keep the watchdog fed, so the real mic needs its own retry.
  Timer? _fallbackRetry;
  static const _watchdogTimeout = Duration(seconds: 4);
  int _watchdogRestartCount = 0;
  static const _watchdogMaxRestarts = 3;
  // After the fast restart budget is spent, keep probing on this slower cadence
  // instead of giving up forever — a transient native stall (mic briefly held
  // by a call/other app, driver hiccup) then still self-heals once it clears.
  static const _audioSlowRetry = Duration(seconds: 15);
  int _stableAudioFrames = 0; // consecutive frames since last watchdog timeout
  // Watchdog state tracker so we only log transitions (healthy → restarting →
  // failing → healthy) into the event timeline instead of every timeout tick.
  String _watchdogLastState = 'healthy';
  // Log audio_config once per session (first successful _startAudio only).
  bool _audioConfigLogged = false;

  // Silence detection
  final SilenceDetector _silenceDetector = SilenceDetector();
  bool _isSilent = false;

  // Saturation detection — tracked per-frame, logged on state change
  bool _isSaturating = false;
  bool _silenceDismissedForSession = false;

  // Effects State — cached to avoid re-allocation
  final Map<EffectStyle, VisualizerEffect> _effectCache = {};

  /// Persisted loopback-calibration lead (ms); 0 = never calibrated.
  double _latCalLeadMs = 0;
  VisualizerEffect? _currentEffect;
  EffectStyle? _currentStyle;
  Map<String, dynamic>? _remoteConfig;

  // ── Camera-visible hidden brand (chroma flicker-fusion) ───────────────────
  // Renders an eye-invisible "CROWD" overlay that cameras capture on photo/video.
  // See camera_visible_brand_painter.dart + camera_brand_gate.dart. Silently
  // absent (no overlay, no full-rate forcing) whenever _brandActive is false.
  // Set true ONLY for on-device placement/size testing — never ship enabled.
  static const bool _brandDebug = false;
  // Parity bit alternated on every rendered frame; drives the complementary
  // +A/+B chroma pair. Flipped at the repaint-notifier flip so it stays in
  // perfect lockstep with the actual painted frame (a desync = visible flash).
  bool _brandParity = false;
  // Gating result, recomputed on the 4 Hz slow tick. When true the idle gate is
  // forced full-rate (complementary frames need every vsync).
  bool _brandActive = false;
  // Chroma delta 0.03–0.10; remote-tunable (Task: settingsSync byte 15).
  double _brandAmplitude = 0.06;
  // Remote kill-switch (default ON); cleared by remote config / host sync.
  bool _brandEnabledRemote = true;
  // Remote burst-mode toggle (default OFF); when true, brand renders in short bursts on drops.
  bool _brandBurstEnabledRemote = false;
  double _brandBurstRemainingMs = 0.0;
  // Panel capability (Hz) from the cached DeviceProfile; 0 until loaded.
  double _brandPanelHz = 0.0;
  // devicePixelRatio, read in build() (MediaQuery); 0 until first build.
  double _devicePixelRatio = 0.0;
  // Latest battery/thermal snapshot, refreshed by _recomputeBrightnessCap.
  RuntimeState? _brandRuntime;

  /// Recreate cached effects when their implementation changes (hot restart
  /// is ideal; this invalidates stale instances after hot reload / schema bump).
  static const int _kEffectCacheSchemaVersion = 4;
  int _effectCacheSchemaApplied = 0;

  // Permission error state
  bool _hasPermissionError = false;
  // True if the most recent native audio start failed for a non-permission
  // reason (e.g. mic occupied by a call/other app) and we fell back to
  // simulated audio. Differentiates the "no sound" banner from "mic busy".
  bool _audioBackendFailed = false;
  // User-dismissed the backend-failed banner this session — don't re-show
  // until they manually retry. Prevents the banner from re-appearing on
  // every silence transition.
  bool _backendBannerDismissedForSession = false;
  // Last audio status logged to telemetry — used to fire one analytics
  // event per *transition* instead of per rebuild (the diagnose helper
  // runs every frame, but we only care about state changes).
  AudioStatusKind _lastReportedAudioStatus = AudioStatusKind.ok;

  // Gesture hint pill — shown once, persisted via SharedPreferences
  bool _showHint = false;
  static bool _hintEverDismissed = false;
  Timer? _hintDismissTimer;

  // First-run intro overlay — a full-screen onboarding panel shown once per
  // role (host/solo vs joining guest), persisted via SharedPreferences. The
  // host/solo variant explains changing effects + exiting; the guest variant
  // only explains exiting, since guests don't control the effects.
  bool _showIntro = false;
  // Host/solo only: the show (audio capture + LIVE announce) is held until the
  // user confirms the intro. A joining guest never gates — they start at once.
  bool _sessionStartHeldForIntro = false;

  // Stage Mode tap gesture hierarchy (1x: none, 2x: status only, 3x: controls)
  late final StageGestureController _stageGestureController;
  bool _statusVisible = false;
  LinkTier _hostLink = LinkTier.checking;

  // ── Concert Guard (Edge Palm Rejection) & Hold-to-Exit ─────────────────────
  bool _edgeGuardEnabled = true;
  double _edgeGuardWidth = 24.0;
  bool _holdToExitEnabled = false;
  final Set<int> _ignoredPointerIds = <int>{};
  int? _activeHoldPointerId;
  int _pointerDownMs = 0;
  Offset _pointerDownPos = Offset.zero;
  bool _holdActive = false;
  double _holdProgress = 0.0;
  Timer? _holdStartTimer;
  Timer? _holdProgressTimer;


  // ── Sound-quality verdict for the status overlay (dark, clar_icon_*) ───────
  // [_qLive] is the latest normalised quality: the local mic clarity for
  // host/solo, the host's received beat confidence for a client. With the flag
  // off the overlay's mic bars come from the raw RMS (`micBars`).
  bool _qIconEnabled = false;
  double _qIconGood = 0.6;
  double _qIconBad = 0.3;
  double _qLive = 0.0;

  // Noise gate: raw RMS threshold below which effects are suppressed
  // (`ng_floor_rms`, see analyzed_noise_gate.dart).
  double _noiseFloorRms = kScreenNoiseFloorRms;

  // Active display colors — updated on every audio frame; read by the painter.
  // Initialized at declaration so dispose() is always safe.
  final ValueNotifier<List<Color>> _activeColorsNotifier = ValueNotifier(const [
    Color(0xFFFF00C0),
    Color(0xFFFFD000),
  ]); // Glam default

  // Gamut-softened copy of [_activeColorsNotifier] handed to the painter/effects
  // (see ColorSafety). Kept separate so brightness and palette-change detection
  // keep operating on the TRUE colors. Recomputed only when the palette changes,
  // not per frame. Cache key avoids re-running the clamp on every audio frame.
  List<Color> _effectColors = const [
    Color(0xFFF5641E),
    Color(0xFFFFECC4),
  ];
  List<Color> _effectColorsSource = const [
    Color(0xFFF5641E),
    Color(0xFFFFECC4),
  ];

  // Brightness
  double _maxBrightness =
      1.0; // capped by battery level (eased, see target below)
  // Battery-tier changes move this target; _maxBrightness eases toward it
  // (τ≈2 s) so crossing a tier mid-session is a fade, not a visible step.
  double _maxBrightnessTarget = 1.0;
  bool _maxBrightnessSeeded = false;
  double _smoothBrightness = 0.3; // smoothed audio-driven brightness
  // brt_env (2026-09-27, dark): brightness from the section intensity and the
  // beat presence instead of the post-AutoGain energyLevel (flat all
  // session), 0.65–1.0 of the ceiling, up fast (τ 0.4 s) down slow (τ 4 s),
  // no beat modulation at all.
  bool _brtEnv = false;
  int _brtEnvLastMs = 0;
  // se_audio_clock (2026-09-30, dark): SwapEffect decides on the audio frame's
  // own timestamp instead of DateTime.now() at delivery, so the same audio
  // gives the same swaps whatever the platform-channel jitter (SPEC R7, G10).
  // Both are epoch ms, so nothing the effect compares against changes scale.
  bool _audioClock = false;
  // Show log (2026-09-30, dark `showlog_enabled`): every visual event of the
  // session, lossless, in the eval's schema (lib/core/show_log.dart). Rows
  // collect from the first frame; parts are kept and uploaded only while the
  // flag is on.
  bool _showLogEnabled = false;
  // issue-135 (dark): partial report off the UI isolate, and the 2-min
  // checkpoint jobs spread over two frames 30 s apart instead of one.
  bool _telOffload = false;
  // device-test only (probe marker): keep parts in the external files dir after
  // upload, so adb can pull them from a release build (no run-as, no key).
  bool _showLogKeepLocal = false;
  ShowLog? _showLog;
  ShowLogRecorder? _showRec;
  int _showLogNextTickMs = 0;
  double _lastWrittenBrightness = double.nan;
  // Last hardware panel brightness written to OS (issue-142); used to skip
  // redundant OS brightness IPC when brt_os_floor >= 0.85 locks the panel.
  double _lastWrittenPanel = double.nan;

  /// Torch driver levels (issue-119); 1 until the platform answers.
  int _torchLevelSteps = 1;
  /// `fe_torch_follow` (off): in Flash the torch is as strong as Basic's screen
  /// would be bright, taken when it turns on. Not on an on/off torch.
  bool _torchFollow = false;
  final TorchFollow _follow = TorchFollow();
  String? _showLogModel;
  // Colour decision → rendered frame (FrameTiming), for the show log / eval.
  DisplayLatencyMeter? _dispMeter;
  int _lastFrameTsMs = 0;
  bool _timingsHooked = false;
  double _brightnessEnergyAvg =
      0.5; // low-pass filtered energy (~4 s time constant)
  int _lastBrightnessUpdateMs = 0; // throttle screen brightness calls
  // Drop headroom: a short (+12 % cap, 4 s linear fade) ceiling boost armed on
  // the drop edge. Perceived impact comes from CONTRAST against the moderate
  // average level, and the 4 s energy LPF is too slow to light the drop itself.
  int _dropBoostStartMs = 0;
  double _deviceBrightnessFactor = 1.0; // extra cap for older/low-grade devices
  bool _deviceBrightnessFactorLoaded = false;
  Timer?
  _brightnessRecheckTimer; // periodic battery re-check during long sessions

  // Runtime quality multiplier for SwapEffect gap floors. Computed from
  // RuntimeState (battery + thermal) at brightness setup; re-applied to any
  // SwapEffect created later in the session. 1.0 = normal, 1.5 = stressed,

  // Heartbeat state (group mode)
  Timer? _heartbeatSendTimer;

  // Careful mode (epilepsy switch): this phone's own switch only. Only ever
  // calmer, never looser. Not passed on to other phones in the show.
  bool _careful = false;
  final CalmTorch _calmTorch = CalmTorch();
  Timer? _heartbeatTimeoutTimer;

  // Clock sync (group client): estimates this device's offset to the host clock
  // ONE-WAY from the syncTick stream (each tick carries the host send time), so
  // no ping/pong traffic is needed. Drives scheduled, jitter-free swaps.
  final ClockSync _clockSync = ClockSync();

  // ts2 (dark-launch): two-way NTP-style clock sync. When enabled via remote
  // config AND at least one ping/pong round trip completed, it replaces the
  // one-way estimate — removing each device's own min network delay from its
  // offset (the 5–15 ms cross-device bias between NAN and broadcast clients).
  // Falls back to ClockSync automatically (old host never answers pings).
  final TimeSync _timeSync = TimeSync();
  Timer? _timeSyncPingTimer;
  int _timeSyncPingsSent = 0;

  // Swap-timing / beat-coverage quality monitor (dark launch `swq_enabled`).
  // Fed at each SwapEffect commit; its aggregate blob is emitted at session end.
  final SwapQualityMonitor _swapQuality = SwapQualityMonitor();

  /// Locally un-bypassable WCAG photosensitivity & saturated-red safety seam
  /// (MS-08), shared across Basic, Pulse, Flow and Flash. Owned here rather
  /// than by the painter because the painter is rebuilt every frame and the
  /// sliding 1 s window has to survive that. Rejections land in
  /// `beat_sample.blocks.fl` — the `fl_blocked` metric.
  final VisualSafetySeam _safetySeam = VisualSafetySeam();

  /// §18.1-a. Off by default, so the continuous path below stays live;
  /// its write gate runs in BOTH modes so `brt_writes_min` has an A arm.
  final BrightnessSteps _brightnessSteps = BrightnessSteps();

  /// Issue 59: Dynamic breathing hold-dimming & swap-lift brightness.
  final BrightnessBreathing _brightnessBreathing = BrightnessBreathing();
  bool _wideLed = false;

  /// Host with no guest when the show opened: it keeps the painted brightness
  /// to the end, so the panel is never handed back in the middle of a show.
  bool _startedAlone = false;
  late final UnifiedBrightnessEnvelope _unifiedBrightness =
      UnifiedBrightnessEnvelope()
        // Only with the master clock: without it the overlays count on another
        // clock, and the budget could not see the rise.
        ..admitPunch = () =>
            _safetySeam.limiter.strictGapMs > 0 &&
            _safetySeam.chargeGlide(SessionClock.nowMs);
  double _lastUnifiedOsCap = -1.0;
  int _lastBreathingSwapMs = -1;

  // Effect-independent grid-offset probe (dark launch `ugoff_enabled`). Emits
  // the same offset measurement as SwapEffect's goff but for ALL effects, so
  // timing quality is visible for flow/pulse/flash too. Purely additive.
  final GridOffsetProbe _gridOffsetProbe = GridOffsetProbe();

  // issue-112 (dark `efx_tel_enabled`): Pulse rings and Flash changes reported
  // through the same swap telemetry Basic uses (sgap, swap_interval_cv,
  // sphase, swq) plus their own heard-onset probe (hoffr), so the webapp's
  // On the beat / Even rhythm / Right speed checks measure them too. The
  // frame an effect is fed with is kept for the event callback, which runs
  // synchronously inside that same dispatch.
  final EffectEventProbe _efxProbe = EffectEventProbe();
  AnalyzedAudio? _efxAudio;
  int _efxNowMs = 0;

  // Group sync quality, spec M0 (issue-23): per-beat host times, unsynced
  // time by reason, channel counts, join-to-sync, and the debug beat click.
  // Dark: `sync_tel_enabled`, `sync_click_enabled`.
  final SyncTelemetry _syncTel = SyncTelemetry();
  final BeatClickService _beatClick = BeatClickService();
  int? _clickToneHz;
  bool? _wifiAwareSupported;
  String? _deviceId;
  String? _lastSyncCtx;

  // issue-106 (dark `alag_enabled`): a guest listens with its own mic only to
  // measure how much later it hears the beat than the host. Nothing visible.
  final AcousticLag _acousticLag = AcousticLag();
  StreamSubscription<AudioFeatures>? _lagSub;
  bool _lagStarting = false;
  // Ask for the mic once per show: a refusal is final for this show (no
  // repeated prompts or settings snackbars on every config apply / resume).
  bool _lagPermAsked = false;
  // This screen switched the process-wide controller to featuresOnly, so only
  // it may switch it back.
  bool _lagOwnsFeaturesOnly = false;
  double _lagCapLatMs = 0;

  /// Effective host-clock source: two-way when ready, one-way otherwise.
  bool get _hostClockReady => _timeSync.ready || _clockSync.ready;
  double _hostClockTime(num localMs) => _timeSync.ready
      ? _timeSync.hostTime(localMs)
      : _clockSync.hostTime(localMs);

  // SP2 diagnostic: periodic client grid-pipeline snapshot (dark-launch). Lets
  // us see which gate blocks grid_swap when no crossings are logged. Counts
  // syncTicks received so we can tell "client never gets ticks" from "ticks
  // arrive but clock/scheduler/seed never ready".
  Timer? _gridDiagTimer;
  int _syncTickCount = 0;

  // Host-side shared-grid steerer. The grid's bpm/stride/anchor come from the
  // analyzed beat stream (detection) — NOT from observing the host's own
  // SwapEffect flips. That decoupling is what lets the host DRIVE its display
  // from the grid (host-follows-grid) without the circular dependency of
  // measuring the very flips it is trying to schedule. bpm + musical stride
  // track the music; the anchor fixes the shared timeline every device extends.
  // Anchor / stride / epoch are owned by HostGridSteer (hgs_*; flag off =
  // the legacy steering, bit-for-bit).
  final HostGridSteer _hostGridSteer = HostGridSteer();
  // Host's own Layer-3 schedule, steered from detection. When grid-follow is on
  // the host flips its SwapEffect off THIS schedule (same math clients run on
  // the received descriptor), so host and clients share one timeline.
  final SwapScheduler _hostSwapScheduler = SwapScheduler();
  // Host swap-index/parity tracker. Re-seeded on each epoch (re-anchor); the
  // render ticker advances parity per boundary crossed (mirror of the client).
  int _hostGridSeedIndex = -1;
  bool _hostGridSeedShowingA = true;

  // Client-side schedule built from the host's grid descriptor. Populated as
  // soon as grid packets arrive; the render path switches over to acting on it
  // when grid-follow is enabled (reactive-stack gating).
  final SwapScheduler _clientSwapScheduler = SwapScheduler();

  // SP2 kill switch (remote-config `grid_sync_enabled`). Defaults OFF so
  // host/solo sessions run the BarCadence engine offline and during startup
  // before remote config arrives; remote config can enable shared-grid
  // steering by publishing grid_sync_enabled >= 0.5.
  bool _gridSyncEnabled = false;
  // Host clock of the most recent grid update parsed from a syncTick. Used to
  // detect a stale grid (host stopped sending) and fall back to the reactive
  // mirror so a frozen schedule never strands the client on one effect.
  int _lastGridUpdateMs = 0;
  // Last swap index the client acted on, so the scheduled flip toggles exactly
  // once per grid boundary instead of every frame.
  int _gridSeedIndex = -1;
  // Absolute A/B phase bit: the colour shown during EVEN-index swap intervals.
  // Colour for any index k is `_gridAnchorShowingA ^ (k.isOdd)` — a pure
  // function of the swap index, so host and every client compute the identical
  // colour for the identical interval (no relative seed that can drift out of
  // phase / invert). Recovered each packet from the host's byte-75 colour and
  // the host's OWN send index (both in host time, so network delay can't shift
  // the parity by a boundary the way a receive-time seed could).
  bool _gridAnchorShowingA = true;
  // Epoch the parity seed was captured at. Re-seeding only on an epoch change
  // (host re-anchored stride/anchor) keeps the ticker free to advance parity
  // between epochs while resyncing colour phase to the host on a re-lock.
  int _gridSeedEpoch = -1;
  static const int _gridStaleMs = 4000;
  // Coast window: when the host feed dies mid-show (WiFi blip, host app pause,
  // crash) the scheduler keeps extrapolating the LAST grid for this long, so
  // every client keeps flipping in lockstep instead of the whole group
  // freezing on one colour. The anchor is absolute and clock drift over 30 s
  // is negligible vs a swap interval, so coasting devices stay synced with
  // EACH OTHER; on host recovery an epoch bump re-seeds cleanly. Telemetry is
  // still gated to the fresh window (_gridStaleMs) so coasting samples don't
  // pollute the cross-device spread baseline.
  static const int _gridCoastMs = 30000;
  Timer? _connectionLostTimer;
  bool _isConnectionLost = false;
  bool _isHostGone = false;
  // Automatic reconnect: while "connection lost" is showing, the client
  // silently retries the join handshake with exponential backoff (2s → 30s).
  // Any packet from the host cancels it; the manual Reconnect button remains
  // as an immediate override. Without this, a transient host drop stranded
  // every guest on the overlay until they each tapped Reconnect by hand.
  Timer? _autoRejoinTimer;
  int _autoRejoinDelayMs = _autoRejoinBaseDelayMs;
  static const int _autoRejoinBaseDelayMs = 2000;
  static const int _autoRejoinMaxDelayMs = 30000;
  int _lastPacketReceivedMs =
      0; // tracks last host packet for accurate resume detection

  // Security: source-allowlisting for group client mode.
  // Set from session.hostAddress (joinAck source); only packets from this
  // address (or from an unknown source when no address is available) are
  // processed as syncTick / settingsSync / showPhase.
  String? _allowedHostAddress;

  // Total packet silence before we consider the host lost. During a live show
  // syncTicks flow continuously and heartbeats arrive every 3s, so 5s of
  // complete silence reliably means the host crashed / left Wi-Fi range —
  // short enough that the client stops showing frozen "live" visuals quickly.
  static const _heartbeatTimeout = Duration(seconds: 5);
  static const _hostGoneTimeout = Duration(minutes: 2);

  // Cached provider references (safe to use in dispose/callbacks)
  late final AudioReactiveController _audioController;
  late final UdpTransport _udpTransport;
  late final GroupRepository _groupRepo;

  /// This show started on a new AudioAnalyzer (`show_fresh_analyzer`, issue-3).
  /// Logged as `sfa`; the row's own value (`sfa_cfg`) acts on the NEXT show.
  bool _freshAnalyzerThisShow = false;
  late final DeviceStateChannel _deviceStateChannel;

  /// An accepted call ends the show (issue-160).
  late final CallWatch _callWatch = CallWatch(
    isInCall: () => _deviceStateChannel.isInCall(),
    onCall: () => unawaited(_exitVisualizer()),
  );

  // Disposed flag — set at the very start of dispose() so that any
  // pending async callbacks (stream events delivered after cancel())
  // can check this and skip setState / markNeedsBuild.
  bool _isDisposed = false;
  // Guards _exitVisualizer() against re-entrancy. It is reachable from several
  // paths (back button, silence auto-close, connection-loss "Leave") and is
  // async — without this a second trigger could double-pop the navigator while
  // the first exit is mid-flight.
  bool _exiting = false;
  // Guards _closeSession() so it runs at most once per screen instance.
  // _exitVisualizer() calls it fire-and-forget; dispose() calls it as a
  // fallback for app-kill / force-close scenarios.
  bool _sessionClosed = false;

  // Sync sequence counter (for packet loss detection in group mode)
  int _syncSequence = 0;
  int _lastReceivedSequence = 0;
  // Backward sequence steps up to this many packets are reordered duplicates
  // (dropped); larger ones are a host restart (accepted, timeline reset).
  static const int _seqReorderWindow = 64;
  int _packetLossCount = 0;

  // True once we receive a frame with native DSP fields (nativeOsf != null).
  // Written on first qualifying audio frame; read at session close.
  bool _hasNativeDsp = false;

  // Adaptive sync tick rate:
  //   Beat / high onset  → 33 ms  (30 Hz) — maximum precision on rhythmic peaks
  //   Normal signal      → 50 ms  (20 Hz) — baseline, ~0.6 KB/s per client
  //   Silence / low RMS  → 125 ms  (8 Hz) — saves ~60% bandwidth during quiet passages
  static const _syncTickIntervalBeatMs = 33; // 30 Hz
  static const _syncTickIntervalNormalMs = 50; // 20 Hz
  static const _syncTickIntervalSilentMs = 125; //  8 Hz
  static const _syncSilenceEnergyThresh = 0.08; // below this = silence
  // Estimated one-way host→client network latency. The client advances the
  // host's beat phase by this much so its motion lines up with the host in
  // real time instead of trailing by the time-of-flight. Conservative fixed
  // value; per-link measurement (ping/echo) is the planned follow-up step.
  static const double _syncNetworkLeadMs = 60.0;
  int _lastSyncTickMs = 0;
  // Set true (host) the instant the SwapEffect flips colour, so the send block
  // dispatches a packet THIS frame instead of waiting for the next periodic
  // tick — removes up to one sync-interval of swap lag for the colour change.
  bool _swapPendingSend = false;

  // Wall-clock time of the last real audio frame. The normal sync broadcast is
  // frame-driven (in _onAnalyzedData), so if the native plugin stops delivering
  // frames the host stops broadcasting and every client's shared grid goes
  // stale within _gridStaleMs (4s) — the whole group freezes on one colour.
  // The render ticker keeps running on vsync regardless of audio, so it re-emits
  // the grid sync from there while audio is stalled (host grid-follow mode only,
  // where the colour is driven by the shared clock and stays in lockstep).
  int _lastAudioFrameWallMs = 0;
  static const int _audioStallMs = 1500; // no frame this long ⇒ stalled
  static const int _stallHeartbeatMs = 500; // re-emit cadence while stalled

  // Settings resync — force-send every 5 s so late joiners always get correct
  // palette/style even if they missed the change-triggered send.
  static const _settingsResyncIntervalMs = 5000;
  int _lastSettingsSyncMs = 0;

  // Pre-allocated sync payload buffer — reused every frame (zero-alloc hot path).
  //
  // Layout (v2, 75 bytes; first 61 bytes are bitwise-identical to v1 so old
  // clients keep working — they read 61 and ignore the tail):
  //   [0..44)  AudioFeatures (44 bytes)
  //   [44..48) bpm (f32 LE)
  //   [48..52) beatPhase (f32 LE)
  //   [52..56) bpmConfidence (f32 LE)
  //   [56..60) energyLevel (f32 LE)
  //   [60]     isBeat (u8)
  //   [61]     syncVersion (u8) — 0x03
  //   [62..66) msToNextBeat (f32 LE)
  //   [66..70) flywheelPhase (f32 LE)
  //   [70..72) barIndex (u16 LE, wraps at 65 535)
  //   [72]     beatInBar (u8, 0..beatsPerBar-1)
  //   [73]     musicalSection (u8 — MusicalSection.index)
  //   [74]     flags (u8 — bit0 isDownbeat, bit1 isDropEdge, bits 2..3 beat-clock
  //            state, bit4 kShowClockBeatFlag: beat fields from the ShowClock,
  //            bit5 _kShowClockAccentFlag, bit6 kShowHoldFlag: host ShowState hold)
  //   [75]     swapState (u8 — bit0 host SwapEffect.isShowingA) — v0x03+
  //   [76]     brightness (u8 — host _smoothBrightness × 255) — v0x04+
  //   [77..99) grid descriptor + fire lead (see below)
  //   [99]     colour jump (u8 — SectionLevel.toWire, sl_jump; 0 = none)
  static const _syncVersion = 0x04;

  /// Carry `beatClockState` in the flags byte (`gs_state_sync`). Default ON:
  /// shipping it OFF would keep the bug it fixes. Setting the column to 0
  /// makes the host write wire 0, which every client decodes as `searching` —
  /// the exact pre-2026-09-21 behaviour, with no APK needed.
  bool _gsStateSync = true;
  // 77 bytes through v0x04 + 20-byte grid descriptor tail (v0x05). The version
  // byte stays 0x04: the grid is a length-guarded tail, so pre-grid clients
  // read 77 and ignore it (same compatibility trick as v0x03/v0x04).
  // v0x06 (2026-07-27) extends the grid tail by 2 bytes with the host's
  // effective fire lead (gs_shared_lead). Same length-guarded trick again:
  // pre-v0x06 clients read the 20-byte descriptor and ignore the extra pair.
  // [99] (2026-09-26): SectionLevel jump byte (bits 0..3) + rawDynRate (bits 4..5, issue-129).
  // [100..102) (issue-129): u16 LE ShowClock.pos (0xFFFF = unavailable), length-guarded tail.
  static const _syncPayloadSize = 102;
  static const int _kShowClockAccentFlag = 0x20;
  final _syncPayloadBuf = Uint8List(_syncPayloadSize);
  final _syncPayloadFloat = Float32List(4); // [BPM, BeatPhase, Conf, Energy]
  final _syncPayloadExtFloat = Float32List(2); // [msToNextBeat, flywheelPhase]

  // Beat phase interpolation for client mode — smooths phase between sync ticks.
  // The v2 extension fields (msToNextBeat, barIndex, musicalSection, …) are not
  // stored separately here; they flow back out through the AnalyzedAudio
  // returned by [_parseSyncPayload] so the visualizer effect pipeline on the
  // client behaves identically to the host.
  double _syncBeatPhase = 0.0;
  double _syncBeatIntervalMs = 0.0; // ms per beat at received BPM
  int _syncBeatPhaseReceivedAtMs = 0;

  // Host's authoritative SwapEffect colour (A/B) and Flash torch state from
  // the latest v0x03+ sync tick (MS-07 extends byte 75 bits 1..2 backward-compatibly).
  bool? _syncHostShowingA;
  bool _syncHostTorchOn = false;
  // Wall time the host torch bit last changed. The inverted Flash half only
  // shows the opposite state while the host is cycling; a host bit that
  // stands still (silence: OFF) must not leave the other half lit.
  int _syncHostTorchChangedMs = 0;
  static const int _invertHoldStaleMs = 2500;
  bool _syncHostTorchValid = false;
  int _syncHostAccentMask = 0;

  // issue-123 step 4 (shc_enabled): the last syncTick's beat came from the
  // host's ShowClock (flags bit kShowClockBeatFlag). Client only.
  bool _syncHostShcBeat = false;
  // issue-177: host ShowState hold bit (flags bit 6, kShowHoldFlag).
  bool _syncHostHold = false;
  bool _lastHostHold = false;
  // issue-129: host's ShowClock beat index, AccentProfile beat flag, and
  // SectionLevel rawDynRate decoded from syncTick (client only).
  int? _syncHostBeatIdx;
  bool? _syncHostAccent;
  DynRate? _syncHostSection;
  // Host: the frame the conductor last ran, in the clock's time base (audio
  // or wall) and in wall time, so the payload can say where the ShowClock's
  // next beat is at its own send instant.
  int _shcTickAudioMs = -1;
  int _shcTickWallMs = -1;
  bool _feTorchSync = false;
  bool _lastHostFlashActive = false;

  // ── "Half opposite" (issue-104, dark `grp_invert_enabled`) ─────────────
  // The host's choice: host from its session, guests from settingsSync byte
  // 16. Each guest falls in one half at random for the whole show; the host
  // is always in the plain half, so its torch and colour stay the reference.
  bool _invertHalfOn = false;
  late final bool _inInvertedHalf =
      widget.role == VisualizerRole.client && Random().nextBool();
  bool _grpInvertEnabled = false;

  /// Native bar hiding on Android 16 (issue-105). Default ON: it restores the
  /// full-screen show the code already asks for; `ui_native_bars=0` kills it.
  bool _nativeBarsHide = true;

  /// Panel-brightness floor (issue-105, dark `brt_os_floor`, 0 = off) as a
  /// fraction of the cap; below it the dim goes into the colours
  /// ([_contentGain]) so cameras do not catch PWM bands.
  double _brtOsFloor = 0.0;
  double _contentGain = 1.0;

  /// The held start colour breathes until the first beat (issue-175).
  final StartBreath _startBreath = StartBreath();
  List<Color>? _swapSource;
  List<Color> _swapped = const [];

  /// The colours handed to the painter: swapped for the "Half opposite" half,
  /// cached on the source list so a steady show allocates nothing per frame.
  List<Color> get _paintColors {
    final src = _safeEffectColors;
    if (!_showInverted) return src;
    if (!identical(_swapSource, src)) {
      _swapSource = src;
      _swapped = swapFirstTwoColors(src);
    }
    return _swapped;
  }

  /// True when this phone shows the other colour (and blinks between the
  /// host's blinks in Flash).
  bool get _showInverted =>
      _grpInvertEnabled && _invertHalfOn && _inInvertedHalf;

  /// Shared pure-Dart musical conductor for `Pulse`, `Flow`, and `Flash` (MS-07,
  /// dark-launched under `mc_enabled`).
  /// The one shared decision for all effects (issue-148, `sst_enabled`).
  late final ShowStateEngine _showEngine = ShowStateEngine()
    ..chargeFast = ((_) =>
        _safetySeam.chargeBrightnessStep(SessionClock.nowMs));
  ShowState? _show;
  bool _punchLogged = false;

  /// Is a steady tempo playing (`tempo_sure_enabled`); feeds [_showEngine].
  final TempoSureness _tempoSureness = TempoSureness();

  late final MusicalConductor _conductor = MusicalConductor()
    ..showClock = _showClock
    ..sectionLevel = _sectionLevel;

  /// The show's one beat (issue-123): Basic drives it, Pulse and Flash read it
  /// under `shc_enabled`. Survives effect switches and cache evictions; reset
  /// only with the session.
  final ShowClock _showClock = ShowClock();

  /// Single shared [SectionLevel] (issue-129): Basic drives it when active,
  /// [MusicalConductor] drives it on non-Basic effects so Basic <-> Pulse
  /// switches keep one continuous 30 s EMA baseline.
  final SectionLevel _sectionLevel = SectionLevel();

  // Host's screen brightness (0..1 of OS brightness) from the latest v0x04+
  // sync tick. Group clients drive their screen to this exact level so the
  // whole group shows the same colour at the same brightness (a fullscreen
  // colour at a different brightness reads as a different shade). null = not
  // received yet → client falls back to its own auto-brightness.
  double? _syncHostBrightness;

  // Slow EMA of local-mic RMS (~0.8 s time constant at 45 Hz). Drives the
  // signal icon shown on double-tap status reveal so it doesn't flicker
  // between beats. Only meaningful for solo/host (a device actually listening).
  double _signalRmsEma = 0.0;

  // Effect-independent presence telemetry. v1.2.7 telemetry showed
  // presence_avg = 0 on flow/pulse/bars/flash sessions because the only
  // BetaTelemetryService.onPresenceSample call lived inside SwapEffect.
  // This instance sees the same gated frames as the active effect, so the
  // presence channel is populated identically for every effect style.
  // Telemetry-only: it drives no visual behavior.
  final AcousticEvidence _telemetryEvidence = AcousticEvidence();
  int _lastTelemetryAudioTs = 0;

  // Debug overlay state (toggle via long press)
  bool _debugOverlayVisible = false;

  /// What [AbSplit.resolve] did to this session. Telemetry (`abx`).
  int _abSplitState = AbSplit.stateOff;
  bool _modelLoadLogged = false;

  /// `se_phase_guard_enabled` as the SERVER sent it, captured before the split
  /// may overwrite it. Telemetry (`pg`), against the effective value (`arm`).
  double? _pgFromServer;

  /// What the debug overlay prints for the A/B block, read before each block.
  ///
  /// Index and arm letter together, for THIS session only. Showing the next
  /// block's arm would invite starting a block to get a particular one.
  String get _abBlockLabel => _abSplitState == AbSplit.stateActive
      ? 'AB block n=${AbSplit.n} ${AbSplit.letterFor(AbSplit.n)}'
      : 'AB block n=${AbSplit.n}';

  AnalyzedAudio? _lastAnalyzed;
  int _lastTickerTimestampUs = 0;
  double _frameTimeMs = 0.0;
  // Last microsecond timestamp we actually flipped the repaint notifier.
  // Used to drop to a low idle repaint rate (~4fps) when nothing on screen is
  // animating, saving battery without any visible change.
  int _lastRepaintUs = 0;
  // Idle repaint floor: even when idle we still flip the notifier this often so
  // chrome/freshness stays responsive and any missed wake is bounded.
  static const int _idleRepaintIntervalUs = 250000; // ~4fps
  // Wall time between the last two PAINTED frames — what every effect's
  // `paint(..., deltaTimeMs)` must advance its animation state by.
  //
  // Until 2026-09-13 the painter was handed `_frameTimeMs`, which is the TICKER
  // delta (~16.67 ms) and is stamped above the idle-throttle `return`, so it is
  // ~16.67 whether a frame was painted or skipped. Animation state therefore
  // advanced 16.67 ms per PAINT, not per vsync: at the basic-style 4 fps idle
  // floor every `paint`-driven animation ran ~15x slow. Measured on SwapEffect's
  // VSM: an 866 ms pulse took 10.6 s of wall clock at the field paint rate
  // (test/features/visualizer/idle_repaint_throttle_diagnostic_test.dart).
  // Nothing was visible in the field because `se_pulse_gain = 0` on every
  // shipped version — this is a correctness fix, not a visual change.
  //
  // Clamped: the idle floor's real 250 ms must pass through untouched, but an
  // app-backgrounded stall must not teleport an animation.
  static const double _maxPaintDeltaMs = 1000.0;
  double _paintDeltaMs = 16.67;
  // Last SwapEffect colour state we painted — lets the idle path detect a swap
  // (basic mode is a constant fill between swaps) and repaint immediately.
  bool _lastPaintedShowingA = true;

  /// GridEngine running beside the live path, drawing nothing (§13 shadow).
  ///
  /// Android only, decided here once and not at every call site: iOS cannot
  /// supply what the grid needs (§15.26, §17.7) and its shadow numbers would
  /// read as the grid failing rather than as the platform missing.
  final GridShadowRunner _gridShadow = GridShadowRunner(
    isAndroid: defaultTargetPlatform == TargetPlatform.android,
  );

  // Frame performance tracking — sampled each ticker tick, reported at session end.
  // Capped at 3600 samples (~60s at 60fps) to bound memory; p95 is accurate above ~200 samples.
  final List<double> _frameTimesMs = [];
  static const int _maxFrameSamples = 3600;

  // What each rendered frame COST (FrameTiming vsync start -> raster finish),
  // for frame_p95_ms / frame_drop_pct. The ticker interval above is the vsync
  // cadence and read 16.7 on iOS while 89 ms frames happened (issue-95). A
  // ring of the latest [_maxFrameSamples], so the session number covers the
  // end of the show and not only its first minute.
  final List<double> _frameSpansMs = [];
  int _frameSpanNext = 0;

  void _onFramePerfTimings(List<FrameTiming> timings) {
    BetaTelemetryService.onFrameTimings(timings);
    for (final t in timings) {
      final ms = BetaTelemetryService.frameSpanMs(t);
      if (_frameSpansMs.length < _maxFrameSamples) {
        _frameSpansMs.add(ms);
      } else {
        _frameSpansMs[_frameSpanNext] = ms;
        _frameSpanNext = (_frameSpanNext + 1) % _maxFrameSamples;
      }
    }
  }

  // ── Session event logger (timeline for graphs / replay) ──────────────────
  final SessionEventLogger _sessionEventLogger = SessionEventLogger();
  int _lastEventFlushMs = 0;
  static const int _eventFlushIntervalMs = 120000; // 2 minutes
  static const int _telStaggerMs = 30000; // issue-135: beta flush 30 s after

  // ── Beta telemetry mid-session flush (crash protection) ───────────────────
  int _lastBetaFlushMs = 0;
  static const int _betaFlushIntervalMs =
      120000; // 2 minutes (subsequent flushes)
  static const int _betaFirstFlushIntervalMs =
      60000; // 1 minute (first flush only)
  bool _betaFirstFlushDone = false;
  // Cached group latency for client telemetry — updated via provider listener.
  double _lastGroupLatencyMs = 0.0;
  ProviderSubscription<GroupState>? _groupStateSubscription;

  // ── Session max duration (4 h hard limit) ─────────────────────────────────
  static const Duration _sessionMaxDuration = Duration(hours: 4);
  static const Duration _sessionWarnBefore = Duration(minutes: 5);
  Timer? _sessionMaxTimer;
  Timer? _sessionWarnTimer;
  // ── Adaptive beat threshold (session-scoped self-correction) ──────────────
  final AdaptiveBeatThreshold _adaptiveThresh = AdaptiveBeatThreshold(
    baseThreshold: 0.45,
  );

  /// Last-known palette name — used to detect palette changes for the log.
  String _lastLoggedPalette = '';

  /// Previous BeatClock state — used to detect transitions for event logging.
  BeatConfidence? _lastBeatClockState;
  // BeatClock same-tempo-prior locks seen so far (-1 = not yet read).
  int _lastPriorLocks = -1;
  int _lastTjhSuppressed = 0;
  // issue-111 trf telemetry: -1 = not polled yet.
  int _lastTrfFolds = -1;
  int _lastTrfLogMs = -1000000;
  int _lastTjhAdopted = 0;
  // issue-115 tsg telemetry.
  int _lastTsgSuppressed = 0;
  int _lastTsgAdopted = 0;
  int _lastTsgLogMs = -1000000;
  int _lastOctReleases = -1;
  int _lastBankVetoes = -1;
  int _lastBankVetoLogMs = 0;
  int _lastBpHolds = -1;
  int _lastBphReleases = -1;
  double _lastPushedBpm = 1;
  int _lastPushedBpmMs = 0;

  /// Previous BPM — used to detect significant jumps (>15%) for event logging.
  double _lastLoggedBpm = 0;
  int _lastBpmJumpLogMs = 0;

  /// True once we've logged the initial venue calibration event.
  bool _venueCalibrationLogged = false;

  /// Venue profile captured when calibration completes ('quiet'|'moderate'|'loud').
  /// Set before stop() resets the analyzer so _closeSession() always has it.
  String? _capturedVenueProfile;

  // ── Analytics session tracking ────────────────────────────────────────────
  final DateTime _analyticsSessionStart = DateTime.now();
  DateTime _analyticsVizStart = DateTime.now();
  EffectStyle? _analyticsLastStyle;
  final Set<String> _analyticsStylesUsed = {};
  int _analyticsPeakDeviceCount = 1;
  // Supabase session ID (same UUID as PostHog session for cross-tool correlation)
  String _supabaseSessionId = '';
  int _analyticsLastDeviceCount = 1;
  DateTime? _analyticsGroupSyncStart;
  int _analyticsPeakGroupDeviceCount = 1;
  int _analyticsLastBeatEventMs = 0;
  static const int _analyticsBeatThrottleMs = 30000; // 30 s

  // ── Settings sync (host → clients) ────────────────────────────────────────
  /// Last settings snapshot sent to clients. Used to detect changes and avoid
  /// sending a settingsSync packet on every audio frame.
  VisualizerSettings? _lastSentSettings;

  /// Live override for allowGuestEffects received via settingsSync byte 14.
  /// Starts as the session value; updated live when host changes it mid-event.
  late bool _guestEffectsAllowed;

  // ── Guest phase (client only) ──────────────────────────────────────────────
  /// Show phase received from host: 0=waiting, 1=live, 2=ended, 3=paused.
  /// Initialized from session.initialGuestPhase; updated via showPhase packets.
  int _guestPhase = 0;

  /// Holding effect override from a live showPhase packet (null = use session value).
  int? _liveHoldingEffect;

  // ── Audience interaction overlay ──────────────────────────────────────────

  /// Poll: option index → vote count (for live result display)

  /// Whether the guest has already voted in the current poll

  // ── Group status (host: connected count; client: signal quality) ──────────
  /// Host: cached connected client count (polls every 2 s).
  int _connectedCount = 0;
  Timer? _clientCountTimer;

  /// `cfg_refresh_min` re-fetch timer (one-shot, rescheduled after each apply).
  Timer? _cfgRefreshTimer;

  /// `alt_*` in-session A/B: arm of the current block, state, ms to the next.
  int _altArm = 0;
  int _altState = AltSplit.stateOff;
  int? _altNextMs;

  /// Returns beat phase interpolated forward from the last received sync tick.
  /// Only meaningful in client mode when a BPM has been detected.
  double get _interpolatedBeatPhase {
    if (_syncBeatIntervalMs <= 0 || widget.role != VisualizerRole.client) {
      return _lastAnalyzed?.beatPhase ?? 0.0;
    }
    final elapsed =
        DateTime.now().millisecondsSinceEpoch - _syncBeatPhaseReceivedAtMs;
    return (_syncBeatPhase + elapsed / _syncBeatIntervalMs) % 1.0;
  }

  /// Cached app state — initialised in initState(), kept current via ref.listenManual.
  /// Safe to read in dispose() and async callbacks without touching ref.
  late AppStateData _appState;

  ProviderSubscription<AppStateData>? _appStateSubscription;

  @override
  void initState() {
    super.initState();
    CrashReporter.setRole(widget.role.name);
    _guestEffectsAllowed = widget.session?.allowGuestEffects ?? false;
    _guestPhase = widget.session?.initialGuestPhase ?? 0;
    _invertHalfOn = widget.session?.invertHalf ?? false;
    _allowedHostAddress = widget.session?.hostAddress;
    // Cache provider references before any async work
    _audioController = ref.read(audioControllerProvider);
    // A new show (issue-3): before anything touches the analyzer — the audio
    // start below and the transient-guard callback further down. Resume and the
    // audio watchdog restart capture inside this show and must not call it.
    _freshAnalyzerThisShow = _audioController.beginShow();
    _udpTransport = ref.read(udpTransportProvider);
    _groupRepo = ref.read(groupRepositoryProvider);
    _startedAlone =
        widget.role == VisualizerRole.host && _groupRepo.memberCount <= 1;
    _deviceStateChannel = ref.read(deviceStateChannelProvider);
    _callWatch.startIfForced();
    if (widget.role == VisualizerRole.client && widget.session != null) {
      _groupRepo.startBasicClient(widget.session!);
    }
    // Cache app state as a plain field so dispose() and async callbacks
    // can read it without going through ref (which may already be disposed).
    _appState = ref.read(appStateProvider);
    _appStateSubscription = ref.listenManual<AppStateData>(appStateProvider, (
      _,
      next,
    ) {
      _appState = next;
    });

    _activeColorsNotifier.value = resolveColors(_appState.settings);

    WidgetsBinding.instance.addObserver(this);
    _enterFullscreen();
    AppHealthDiagnostics.instance.inVisualizer = true;
    WakelockPlus.enable();
    _setupBrightness();
    _setupHighRefreshAndBrand();

    // Careful mode first: the very first effect must already respect it.
    _careful = ref.read(carefulModeProvider);
    _safetySeam.carefulMode = _careful;

    // Initialize the active effect immediately so first paint isn't blank
    _updateActiveEffect(_appState.settings.style);

    // Loopback self-calibration offset (unreported input latency, ms) — 0
    // until the user has run the calibration from settings. Applied to any
    // already-created SwapEffect and to future ones via _latCalLeadMs.
    unawaited(
      LatencyCalibrationStore.loadOffsetMs().then((v) {
        if (!mounted) return;
        _latCalLeadMs = v;
        _showClock.calibrationLatencyLeadMs = v;
        for (final effect in _effectCache.values) {
          if (effect is SwapEffect) effect.calibrationLatencyLeadMs = v;
          if (effect is FlashEffect) effect.basic.calibrationLatencyLeadMs = v;
        }
        // The shadow grid gets the SAME lead the live path applies. Nothing else
        // in this build supplies a capture latency, so without this line the
        // shadow would schedule its ticks with leadUs = 0 while the live path
        // fires `v` ms earlier — and `shadow_bar` and `shadow_pg` would then be
        // comparing two differently phased grids. Same rule as the denominator
        // of `shadow_sgap` (§13-e): a comparison needs one lead, not two.
        _gridShadow.captureLatencyUs = (v * 1000).round();
      }),
    );

    // Photosensitivity rejections go into the same per-10s `blocks` map as the
    // other swap-block reasons, so `fl_blocked` needs no new telemetry column.
    _safetySeam.onBlocked = () {
      // Not counted while careful: the count would show the setting.
      if (!_careful) {
        _sessionEventLogger.logSwapBlocked('fl');
        _showLog?.held('fl');
      }
    };
    _safetySeam.onSafetyNotice = (msg) => AppLogger.w('VisualSafety', msg);
    // §18.1-a: the logger pulls the panel-write counters on its own window
    // boundary, so they reset with every other window metric.
    _sessionEventLogger.brightnessDrain = _brightnessSteps.drain;
    _sessionEventLogger.brightnessLimitDrain = _brightnessSteps.drainLimited;
    _sessionEventLogger.leadClampDrain = GridDescriptor.drainLeadClamps;

    SchedulerBinding.instance.addTimingsCallback(_onFramePerfTimings);

    // Ticker drives rendering at screen refresh rate (60fps+).
    // Audio data updates effect state; ticker ensures smooth animation.
    _renderTicker = createTicker((elapsed) {
      if (!mounted) return;
      final nowUs = elapsed.inMicroseconds;
      if (_lastTickerTimestampUs > 0) {
        _frameTimeMs = (nowUs - _lastTickerTimestampUs) / 1000.0;
        if (_frameTimesMs.length < _maxFrameSamples) {
          _frameTimesMs.add(_frameTimeMs);
        }
      }
      _lastTickerTimestampUs = nowUs;

      // Per-effect idle throttling. The ticker callback keeps running (frame
      // stats stay accurate); we only skip the costly CustomPainter repaint
      // when nothing on screen is changing. A swap or pulse animation
      // forces a full-rate frame; otherwise we idle at ~4fps when the
      // audio is silent or the basic (Swap) effect is showing its constant
      // fill between beats. Pulse/flow animate continuously, and flash drives
      // torch timing in paint(), so those always repaint at full rate.
      // (Throttling can only ever delay a frame, never speed up flashing, so
      // it cannot affect photosensitivity-safe flash timing.)
      final eff = _currentEffect;
      if (eff is SwapEffect) {
        final link = _groupRepo.basicLink;
        final group = widget.role != VisualizerRole.solo && link.active;
        eff.groupBasicShow = group ? link.show : null;
        eff.groupBasicTime = group
            ? () => link.hostTime(SessionClock.nowMs)
            : null;
      }

      // Host follows its OWN grid when grid-follow is on: suppress the reactive
      // gauntlet (followerMode) so the only thing flipping the colour is the
      // host grid tick on the shared host-clock boundary — same path clients
      // run. Off (dark launch) the host stays fully reactive; the grid is still
      // steered + measured below, just not displayed from.
      if (widget.role == VisualizerRole.host && eff is SwapEffect) {
        eff.followerMode = _gridActiveHost;
      }
      // Host: track its own grid every frame it is ready. Always logs the
      // swap-boundary crossing for the cross-device spread metric; only drives
      // the actual flip when the kill switch is on.
      if (widget.role == VisualizerRole.host &&
          _hostGridReady &&
          eff is SwapEffect) {
        _handleHostGridTick(eff);
      }
      if (_syncTel.active && widget.role != VisualizerRole.solo) {
        _syncBeatTick();
      }
      // Host stall heartbeat: the normal sync broadcast lives in the frame-driven
      // _onAnalyzedData, so if the native audio plugin stops delivering frames
      // the host stops broadcasting and every client's grid goes stale within
      // _gridStaleMs (4s) → the group freezes on one colour. This ticker runs on
      // vsync regardless of audio, so re-emit the grid sync while audio is
      // stalled. Gated to host grid-follow mode (_gridActiveHost): there both the
      // host display (above) and every client flip off the SAME shared clock, so
      // the re-emitted packet keeps the whole group moving in lockstep with no
      // desync. Tight stall gate (silent frames still arrive, so this never fires
      // during legitimate silence) + 2 Hz throttle ⇒ zero double-sends in normal
      // operation.
      if (widget.role == VisualizerRole.host &&
          _gridActiveHost &&
          _lastAnalyzed != null &&
          _lastAudioFrameWallMs > 0) {
        final wallMs = DateTime.now().millisecondsSinceEpoch;
        if (wallMs - _lastAudioFrameWallMs > _audioStallMs &&
            wallMs - _lastSyncTickMs >= _stallHeartbeatMs) {
          _lastSyncTickMs = wallMs;
          _syncSequence++;
          _groupRepo.sendSyncPacket(
            BinaryPacket(
              type: PacketType.syncTick,
              sequence: _syncSequence,
              payload: _buildSyncPayload(_lastAnalyzed!),
            ),
          );
        }
      }
      // Client: track the shared grid every frame it is measurable. Always logs
      // the swap-boundary crossing for the cross-device spread metric; only
      // drives the actual flip when the kill switch is on (otherwise the
      // reactive mirror below still owns the screen — dark launch).
      if (widget.role == VisualizerRole.client &&
          _gridMeasurable &&
          eff is SwapEffect) {
        _handleClientGridTick(eff);
      }
      if (eff is SwapEffect) {
        eff.tickHostSwap(DateTime.now().millisecondsSinceEpoch);
      }
      // issue-128: advance precomputed FlashPunch step schedule on the render
      // ticker and invoke TorchService ONLY when crossing into a new step.
      // Clamp to 2000 ms (covers max 180+900 ms fade) so the terminal 0.0 OFF
      // step always executes even if UDP packets or audio stall mid-punch.
      if (eff is FlashEffect && eff.punchActive && _shcTickWallMs > 0) {
        final wallNow = DateTime.now().millisecondsSinceEpoch;
        final extAudioMs =
            _shcTickAudioMs + (wallNow - _shcTickWallMs).clamp(0, 2000);
        final stepLevel = eff.tickPunchSchedule(extAudioMs);
        if (stepLevel != null) {
          _applyPunchTorchLevel(stepLevel);
        }
      }
      // Read AFTER the grid ticks above: a grid flip applied on this vsync must
      // count as a change, or the idle throttle (basic style / silence) holds
      // it back up to _idleRepaintIntervalUs and the phone paints late.
      final swapChanged =
          eff is SwapEffect && eff.isShowingA != _lastPaintedShowingA;
      final pulseAnimating = eff is SwapEffect && eff.isPulseAnimating;
      bool idle;
      if (swapChanged || pulseAnimating) {
        idle = false;
      } else if (_isSilent || _currentStyle == EffectStyle.basic) {
        idle = true;
      } else {
        idle = false;
      }
      // The hidden-brand overlay needs every vsync: its complementary +A/+B
      // chroma pair only averages to neutral if both phases render at full rate.
      // A throttled (idle) frame would paint +A twice and flash visibly.
      // Also keep full render rate while UnifiedBrightnessEnvelope is still
      // gliding down into silence so fade-outs never step at 4 FPS.
      final umsForIdle = _lastAnalyzed?.unifiedState;
      final wide = _wideLightShow;
      // A guest joined: what they show, also sent on to them.
      final groupPanel =
          wide != null && _hasGuests ? _showPanelBrightness(wide) : null;
      final groupLight = groupPanel == null
          ? null
          : groupPanel / max(_maxBrightness, 0.15);
      final ubeAnimating = wide != null
          ? _unifiedBrightness.isMovingFor(wide, light: groupLight)
          : _unifiedBrightness.enabled &&
              (!_isSilent ||
                  (umsForIdle != null &&
                      _unifiedBrightness.isSettlingFor(umsForIdle)));
      final breathing = _showClock.masterHolding && !_isSilent;
      if (_brandActive || ubeAnimating || breathing || _startBreath.active) {
        idle = false;
      }
      if (idle && nowUs - _lastRepaintUs < _idleRepaintIntervalUs) return;
      if (eff is SwapEffect) _lastPaintedShowingA = eff.isShowingA;
      _paintDeltaMs = _lastRepaintUs > 0
          ? ((nowUs - _lastRepaintUs) / 1000.0).clamp(0.0, _maxPaintDeltaMs)
          : _frameTimeMs;
      _lastRepaintUs = nowUs;
      _startBreath.step(holding: breathing, dtMs: _paintDeltaMs);

      // issue-145: 60/120 FPS OLED PWM-safe Stevens brightness modulation.
      // Completely bypasses legacy MusicalConductor.brightnessEnv & 4000 ms
      // decay; respects ThermalGuard L0-L3.
      final ums = _lastAnalyzed?.unifiedState;
      if (wide == null && _wideLed) {
        // Leaving wide painted brightness: restore neutral paint gain and clear
        // panel-write caches so the next OS brightness write is never dropped
        // and the screen is never stranded at 1.0 or dimmed.
        _contentGain = 1.0;
        _lastUnifiedOsCap = -1.0;
        _lastWrittenPanel = double.nan;
        _brightnessSteps.reset();
      }
      if (wide != null && !_wideLed) {
        // Takes over with the light the panel gave until now; the panel goes
        // up only after this frame (_updateAutoBrightness).
        _unifiedBrightness.reset(
            initialBrightness: UnifiedBrightnessEnvelope.forLight(
                _smoothBrightness / max(_maxBrightness, 0.15)));
      }
      _wideLed = wide != null;
      if (wide != null || (_unifiedBrightness.enabled && ums != null)) {
        final thermal = ThermalGuardLevel.fromThermalState(
          _brandRuntime?.thermalState ?? ThermalState.nominal,
        );
        final painted = wide != null
            ? _unifiedBrightness.stepShow(
                show: wide,
                dtSec: _paintDeltaMs / 1000.0,
                thermal: thermal,
                light: groupLight,
                punches: !_careful,
              )
            : _unifiedBrightness.step(
                state: ums!,
                dtSec: _paintDeltaMs / 1000.0,
                thermal: thermal,
              );
        // The envelope answers in screen values; the painter wants light and
        // encodes it itself. Handed on as it was, half as bright looked 80 %.
        _contentGain = CrowdColorMath.srgbToLinear(painted);
        // One scale for the logs and the next hand-over: the light given, as a
        // panel number. A painted value alone is not comparable with one.
        _smoothBrightness = wide != null
            ? groupPanel ?? _contentGain * max(_maxBrightness, 0.15)
            : _unifiedBrightness.brightness;
      }
      if (_brandBurstRemainingMs > 0) {
        _brandBurstRemainingMs =
            (_brandBurstRemainingMs - _paintDeltaMs).clamp(0.0, 1000.0);
      }
      if (swapChanged && _brandBurstEnabledRemote) {
        _brandBurstRemainingMs = 250.0;
        _recomputeBrandActive();
      }
      // Flip parity in lockstep with the repaint so the brand overlay alternates
      // exactly once per painted frame (parity desync = visible flicker).
      if (_brandActive) _brandParity = !_brandParity;
      _repaintNotifier.value = !_repaintNotifier.value;
    });
    _renderTicker.start();

    // 4 Hz tick for chrome that doesn't need per-frame updates (signal badge,
    // freshness indicators). Independent of the render ticker so it survives
    // ticker muting and runs even when no audio is flowing.
    _slowTickerTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && !_isDisposed) {
        _recomputeBrandActive();
        _slowTicker.value++;
        // Q-4 measurement, no behaviour change: how long a client has been in
        // follower mode with no fresh host packet. 4 Hz is ample against a
        // 30 s threshold.
        if (widget.role == VisualizerRole.client && _lastPacketReceivedMs > 0) {
          final staleS =
              (DateTime.now().millisecondsSinceEpoch - _lastPacketReceivedMs) /
                  1000.0;
          _sessionEventLogger.logFollowerStale(staleS);
          BetaTelemetryService.onSyncSample(
            offsetMs: _timeSync.ready ? _timeSync.offsetMs : _clockSync.offsetMs,
            stale: staleS >= 2.0,
          );
        }
      }
    });

    // Setup silence detection
    _silenceSubscription = _silenceDetector.silenceStream.listen((isSilent) {
      if (mounted && !_isDisposed) {
        setState(() => _isSilent = isSilent);
        if (isSilent) {
          _sessionEventLogger.logSilenceStart();
          // Arm auto-close: if silence persists for >30 s, close the session.
          // Solo and host: group client sessions are tied to the host and should
          // not self-terminate just because the local mic went quiet.
          if (widget.role != VisualizerRole.client) {
            _silenceAutoCloseTimer?.cancel();
            _silenceAutoCloseTimer = Timer(_silenceAutoCloseAfter, () {
              if (!mounted || _isDisposed) return;
              _sessionEventLogger.logSilenceAutoClose();
              _exitVisualizer();
            });
          }
        } else {
          _sessionEventLogger.logSilenceEnd();
          _silenceAutoCloseTimer?.cancel();
          _silenceAutoCloseTimer = null;
        }
      }
    });

    // First-run intro overlay — computed BEFORE starting audio / announcing
    // LIVE so a first-time host/solo show does not double-start before the user
    // confirms the overlay.
    final prefs = ref.read(sharedPreferencesProvider);
    final introKey = widget.role == VisualizerRole.client
        ? 'visualizer_intro_guest_shown'
        : 'visualizer_intro_host_shown';
    _showIntro = !(prefs.getBool(introKey) ?? false);
    _sessionStartHeldForIntro =
        _showIntro && widget.role != VisualizerRole.client;

    _stageGestureController = StageGestureController(
      onOpenStatus: _openStatus,
    );
    unawaited(LocalNotificationsService.instance.enterStageMode());
    unawaited(_deviceStateChannel.setStageModeActive(true));
    if (Platform.isIOS && ref.read(iosStageSilenceProvider)) {
      unawaited(StageShortcuts.launch(enter: true));
    }
    // Held until the intro is confirmed for host/solo (see _dismissIntro).
    if (!_sessionStartHeldForIntro) _startAudio();
    _startHeartbeat();
    _deviceStateChannel.muteForVisualizer(
      enableDnd: ref.read(androidHideNotificationsProvider),
    );

    // Host: poll connected count every 2 s and rebuild badge when it changes.
    // When count increases (new client joined), invalidate _lastSentSettings so
    // the next audio frame immediately sends a settings sync — the newly joined
    // client otherwise has to wait for a settings change to see the correct palette.
    if (widget.role == VisualizerRole.host) {
      _clientCountTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final n = _groupRepo.memberCount - 1; // exclude host itself
        if (n != _connectedCount && mounted && !_isDisposed) {
          if (n > _connectedCount) {
            _lastSentSettings = null; // force immediate resync
          }
          setState(() => _connectedCount = n);
        }
      });
      // Announce LIVE on entry. On first launch this is idempotent (joinAck
      // already reports phase 1); on re-entry after a setup pause it pulls any
      // still-connected guests back out of the "Paused" overlay into live.
      // Held until the intro is confirmed (see _dismissIntro).
      if (!_sessionStartHeldForIntro) _announceLiveOnEntry();
    }
    // Fetch remote DSP config override (non-blocking — app continues with defaults
    // immediately; override applied before first audio frame if fetch returns fast).
    // Two sources, merged: legacy per-version columns (dsp_version_config) and
    // v2 JSONB overrides (dsp_config — no migration per key, LKG-cached,
    // staged rollout). v2 wins on key conflicts.
    // A/B block counter. Advances once per visualizer ENTRY — which is this
    // method, and is also where the config above is fetched — so a block that
    // the owner starts by re-entering without restarting the app still gets its
    // own index. Unconditional: never gated on how the session ends.
    unawaited(AbSplit.beginSession());
    unawaited(_fetchAndApplyRemoteConfig(savedFirst: true));

    // Analytics + Supabase session init
    _supabaseSessionId = Analytics.startSession();
    BetaTelemetryService.startSession(
      _supabaseSessionId,
      optIn: ref.read(analyticsOptInProvider),
      role: widget.role.name,
    );
    _audioController.analyzer.setTransientGuardRejectCallback(
      BetaTelemetryService.onTransientGuardReject,
    );
    Analytics.sessionStarted();
    _analyticsLastStyle = _appState.settings.style;
    _analyticsStylesUsed.add(_analyticsLastStyle!.name);
    final sessionColors = resolveColors(_appState.settings);
    _lastLoggedPalette = _appState.settings.palette.telemetryId;
    _gridOffsetProbe.reset();
    _efxProbe.reset();
    _efxAudio = null;
    unawaited(_startShowLog());
    unawaited(TorchService.resetTelemetry());
    _sessionEventLogger.start(
      effect: _appState.settings.style.name,
      palette: _lastLoggedPalette,
      role: widget.role.name,
    );
    _syncTel.reset();
    _groupRepo.resetTxTicks();
    // sync_ctx comes from _applySyncFlags, after the show's lock answer.
    _lastSyncCtx = null;
    // Route beta-telemetry edge detections (thermal, low-power) into the
    // event timeline so every session records exact transition timestamps —
    // agregat thermal_peak alone can't tell when the throttle actually kicked in.
    BetaTelemetryService.onThermalTransition = (from, to) {
      if (_sessionEventLogger.isStarted) {
        _sessionEventLogger.logThermalTransition(from: from, to: to);
      }
    };
    BetaTelemetryService.onLowPowerChange = (on) {
      if (_sessionEventLogger.isStarted) {
        _sessionEventLogger.logLowPowerChange(on: on);
      }
    };
    BetaTelemetryService.onChargingChange = (charging, plugged) {
      if (_sessionEventLogger.isStarted) {
        _sessionEventLogger.logChargingChange(charging: charging, plugged: plugged);
      }
    };
    _watchdogLastState = 'healthy';
    _audioConfigLogged = false;
    _lastEventFlushMs = DateTime.now().millisecondsSinceEpoch;
    _lastBetaFlushMs = _lastEventFlushMs;
    _betaFirstFlushDone = false;
    // Client role: cache group latency so it's available on the hot-path
    // without reading the provider on every audio frame (40 Hz).
    if (widget.role == VisualizerRole.client) {
      _lastGroupLatencyMs = ref.read(groupControllerProvider).latencyMs;
      _groupStateSubscription = ref.listenManual<GroupState>(
        groupControllerProvider,
        (_, next) {
          _lastGroupLatencyMs = next.latencyMs;
        },
      );
    }

    // 4-hour hard limit: warn user 5 min before, then auto-close.
    _sessionWarnTimer = Timer(_sessionMaxDuration - _sessionWarnBefore, () {
      if (mounted && !_isDisposed && _currentStyle != EffectStyle.flash) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).visSessionAutoClose),
            duration: const Duration(seconds: 10),
          ),
        );
      }
    });
    _sessionMaxTimer = Timer(_sessionMaxDuration, () {
      if (mounted && !_isDisposed && !_sessionClosed) {
        _exitVisualizer();
      }
    });

    _adaptiveThresh.reset();
    _conductor.reset();
    _showEngine.reset();
    _tempoSureness.reset();
    _showClock.reset();
    _showClock.adaptiveLead.reset();
    _sectionLevel.reset();
    _adaptiveThresh.onThresholdChanged = (thresh, dir) {
      if (_sessionEventLogger.isStarted) {
        _sessionEventLogger.logThresholdAdaptation(
          newThreshold: thresh,
          direction: dir,
          totalBeats: _adaptiveThresh.totalBeats,
        );
      }
    };
    final deviceGrade = prefs.getString('device_grade');
    SupabaseService.insertAppSession(
      sessionId: _supabaseSessionId,
      role: widget.role.name,
      effect: _appState.settings.style.name,
      paletteColors: sessionColors.map(colorToHex).join(','),
      appVersion: AppInfo.version,
      eventCode: widget.session?.eventCode,
      deviceGrade: deviceGrade,
      groupSessionId: widget.session?.groupSessionId,
    );
    // The app does NOT write its config row any more (2026-09-28). The anon
    // key ships inside every APK, so a write path here is a write path for
    // anyone who decompiles one; `supabase/20260928_anon_dsp_version_config_readonly.sql`
    // takes the privilege away. The row for a new version is created at
    // release time with the service-role key — `tools/cfg_write.sh release`.
    if (widget.role != VisualizerRole.solo) {
      _analyticsGroupSyncStart = DateTime.now();
      // Keep Wi-Fi awake + receiving broadcast so group sync ticks arrive
      // promptly. Without the low-latency lock, power-save buffers broadcast
      // frames until the DTIM beacon, lagging colour changes by up to ~0.5 s.
      NetworkLockService.acquire(show: true);
    }
    if (widget.role == VisualizerRole.host) {
      Analytics.groupSyncStarted();
    }

    // Load hint dismissed state — persisted across app restarts. When the
    // intro overlay is showing it already covers these gestures, so suppress
    // the pill (and retire it) to avoid stacking two onboarding cues.
    _hintEverDismissed = prefs.getBool('visualizer_hint_shown') ?? false;
    _showHint = !_hintEverDismissed && !_showIntro;
    if (_showHint) {
      _hintDismissTimer = Timer(const Duration(seconds: 5), _dismissHint);
    }
  }

  /// Start heartbeat for group mode (client monitors + replies).
  ///
  /// The host→guest heartbeat is owned by GroupRepository (it runs for the whole
  /// hosting lifetime, including the setup/lobby screen between shows), so the
  /// host role has nothing to do here.
  void _startHeartbeat() {
    if (widget.role == VisualizerRole.solo) return;

    if (widget.role == VisualizerRole.client) {
      // Client → host: send heartbeat every 20 s so the host can detect
      // silent disconnects (WiFi drop, battery saver, app killed).
      // Uses _groupRepo.sendSyncPacket so all transport paths (NAN, unicast,
      // broadcast) are tried automatically.
      _heartbeatSendTimer?.cancel();
      _heartbeatSendTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (_allowedHostAddress == null) return; // not connected yet
        _groupRepo.sendSyncPacket(
          BinaryPacket(type: PacketType.heartbeat, payload: Uint8List(0)),
        );
      });
      // Client: also monitor for host heartbeat timeout.
      _resetHeartbeatTimeout();
      // Client: clock offset is derived passively from the syncTick stream
      // (see ClockSync.addOneWaySample in _parseSyncPayload) — no ping traffic.
      // When ts2 is enabled, _startTimeSyncPings (kicked off by the remote
      // config fetch) upgrades this to a two-way estimate.
      // Client: periodic grid-pipeline diagnostic (dark-launch). Reveals which
      // gate blocks grid_swap telemetry when no boundary crossings are logged.
      _startGridDiag();
    }
  }

  /// issue-112: one visible Pulse ring / Flash change, reported like a Basic
  /// swap so the same per-window checks can judge it. Keep-alive toggles
  /// (`fxk`) are counted only, never timed. Off (`efx_tel_enabled`
  /// 0) or outside a fed frame ⇒ nothing. Group clients following the host's
  /// torch bit do not come through here (that path never runs the effect's
  /// beat logic), so only phones that decide their own events are measured.
  void _onEffectVisualEvent(String path, double leadMs) {
    if (!_efxProbe.enabled) return;
    final a = _efxAudio;
    final cur = _currentEffect;
    if (a == null || (cur is! PulseEffectV2 && cur is! FlashEffect)) return;
    // A keep-alive toggle (Flash `fxk`) fires only on an untrusted grid, at an
    // arbitrary phase — counted as a change (the webapp calls it forced) but
    // never timed against the beat, and kept out of the swap gaps (issue-116).
    _sessionEventLogger.logSwap(path, timed: path != 'fxk');
    // issue-118: the same event in the show log, so the webapp's "what the
    // screen did" list is filled for Pulse / Flash as it is for Basic.
    if (cur is FlashEffect) {
      _showLog?.effectEvent(path, c: cur.torchOn ? 1 : 0, extra: {
        // How long the change was held back by the flash limit.
        // Not while careful: its longer gap would show the setting.
        if (!_careful && cur.lastToggleWaitMs > 0) 'dl': cur.lastToggleWaitMs,
      });
    } else if (cur is PulseEffectV2) {
      _showLog?.effectEvent(path, extra: {
        'life': cur.lastRingLifeMs,
        's': (cur.lastRingStrength * 100).round() / 100,
      });
    }
    if (path == 'fxk') return;
    _sessionEventLogger.logSwapPhase(
      a.beatPhase,
      isDownbeat: swapOnDownbeat(
        phase: a.beatPhase,
        beatInBar: a.beatInBar,
        beatsPerBar: a.beatsPerBar,
      ),
      snrBucket:
          a.clarity >= 0.65 ? 'loud' : (a.clarity <= 0.35 ? 'quiet' : 'mid'),
    );
    _swapQuality.recordSwap(
      phase: a.beatPhase,
      bpm: a.bpm,
      conf: a.bpmConfidence,
      locked: a.beatClockState == BeatConfidence.locked,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    _efxProbe.noteEvent(
        nowMs: _efxNowMs.toDouble(), leadMs: leadMs, path: path);
  }

  /// Fetches the merged remote DSP config and fans it out to every module that
  /// reads one. Safe to call again mid-session: every applyRemoteConfig is a
  /// plain assignment of clamped values, and the ts2 ping timer documents its
  /// own restart as safe.
  ///
  /// `cfg_refresh_min` (0 = off, else 1–60 minutes) re-runs this on a timer, so
  /// a lever can be moved while the music plays instead of costing an APK and
  /// an evening. The interval comes from the config itself, so the refresh can
  /// also be switched off remotely.
  /// The owner's letter for an [EgState] — `eg_state` reads A/B/C/D, not the
  /// Dart enum names.
  static String _egLetter(EgState s) => const ['A', 'B', 'C', 'D'][s.index];

  Future<void> _fetchAndApplyRemoteConfig({bool savedFirst = false}) async {
    final asked = Future.wait([
      SupabaseService.fetchDspVersionConfig(AppInfo.version),
      SupabaseService.fetchDspConfigV2(AppInfo.version),
    ]);
    // issue-175 (only with `smc_enabled`): the show starts on the settings the
    // phone already has. The answer took 0.2-0.9 s, up to 3 s on a bad line,
    // and until then the start ran on the old clock. The same settings are not
    // applied twice.
    Map<String, dynamic>? saved;
    if (savedFirst) {
      // Whichever is there first: an answer never waits for the saved copy.
      saved = await Future.any<Map<String, dynamic>?>([
        SupabaseService.savedDspConfig(),
        asked.then((_) => null),
      ]);
      if (saved != null &&
          (cfgBool(saved, 'smc_enabled') ?? false) &&
          (cfgBool(saved, 'cfg_source_v2_only') ?? false)) {
        await _applyRemoteConfig([null, saved]);
      } else {
        saved = null;
      }
    }
    final results = await asked;
    if (saved != null) {
      if (mapEquals(saved, results[1])) return;
      // No answer (not the same as "nothing applies"): the saved ones stay.
      if (results[1] == null &&
          await SupabaseService.savedDspConfig() != null) {
        return;
      }
      // Every row was taken back on the server: the clock goes off now, not
      // only at the next show.
      results[1] ??= {...saved, 'smc_enabled': 0};
    }
    await _applyRemoteConfig(results);
  }

  Future<void> _applyRemoteConfig(List<Map<String, dynamic>?> results) async {
    // One config table (2026-09-30): the v2 row carries the COMPLETE config and
    // `cfg_source_v2_only` says so — then dsp_version_config is not read at all,
    // so a stray edit there can no longer change what runs. Builds without this
    // line merge the row under the v2 params, which yields the same map as long
    // as the v2 row is complete (tools/eval/pull_config.py checks that).
    final v2 = results[1];
    final v2Only = v2 != null && (cfgBool(v2, 'cfg_source_v2_only') ?? false);
    var cfg = <String, dynamic>{if (!v2Only) ...?results[0], ...?v2};
    // Debug-only, adb-only: the beat probe's marker file may carry `k=v` lines
    // that win over the row, so a probe sweep can move one flag across arms
    // without touching live config. No marker on a user device ⇒ no keys.
    cfg.addAll(await BeatProbe.readOverrides());
    // The legacy row and probe overrides did not pass through selectParams.
    cfg = DspConfigV2.canonicalKeys(DspConfigV2.sanitizeParams(cfg));
    if (cfg.isEmpty || !mounted || _isDisposed) return;

    // ── A/B split ───────────────────────────────────────────────────────────
    // The arm is chosen HERE, before anything reads `cfg`, so every consumer
    // below sees one value and the session cannot run half an arm. The counter
    // this entry started has to have landed first.
    //
    // This is also the point where the row stops being the truth about what
    // ran, which is why `arm` and `abx` are logged further down: with the split
    // active, `pg` says what the server sent and `arm` says what happened.
    await AbSplit.ready;
    // Captured BEFORE the override, because `pg` must keep meaning "what the
    // server sent". Reading it out of `cfg` after the split has written to the
    // same key would make `pg` and `arm` the same number by construction, and
    // the pair exists precisely so a divergence is visible.
    _pgFromServer = (cfg['se_phase_guard_enabled'] as num?)?.toDouble();
    final split = AbSplit.resolve(
      splitFlag: (cfg['ab_split'] as num?)?.toDouble(),
      rowValue: _pgFromServer,
      index: AbSplit.n,
    );
    _abSplitState = split.$2;
    if (split.$2 == AbSplit.stateActive) {
      cfg['se_phase_guard_enabled'] = split.$1;
    } else if (split.$2 == AbSplit.stateRefusedRowMoved) {
      AppLogger.w(
        'Visualizer',
        'ab_split refused: se_phase_guard_enabled is '
            '${cfg['se_phase_guard_enabled']}, not the A value — running the '
            'row, not the pattern',
      );
    }
    // In-session or per-session A/B (issue-92 / issue-133, dark).
    final alt = AltSplit.apply(
      cfg,
      _sessionEventLogger.elapsedMs,
      // A guest stays on A, so a tune test never splits one group's lights.
      sessionN: widget.role == VisualizerRole.client ? 0 : AbSplit.n,
    );
    _altArm = alt.$1;
    _altState = alt.$2;
    _altNextMs = alt.$3;
    if (_altState == AltSplit.stateRefused) {
      AppLogger.w('Visualizer',
          'alt_b refused: every alt_b key must be a number the row also carries');
    }
    // Warm-start se_fire_lead_ms from device-learned value when learn_lead_enabled
    // is active (dark-launched). Applied before _remoteConfig / _showClock /
    // SwapEffect read cfg['se_fire_lead_ms'] and before DspParams.applyMap(cfg)
    // overwrites the learned override.
    final learnedFireLead =
        DspParams.seFireLeadMs.isLearned ? DspParams.seFireLeadMs.value : null;
    final applyLearnedLead =
        (cfgBool(cfg, 'learn_lead_enabled') ?? false) && learnedFireLead != null;
    if (applyLearnedLead) {
      cfg['se_fire_lead_ms'] = learnedFireLead;
    }
    _remoteConfig = cfg;
    // SP2 — group shared-grid kill switch. Default ON in Dart; field config
    // ships 0.0 (dark launch) so the grid stays measured-only until cross-
    // device spread is verified. Absent column ⇒ keep the Dart default.
    final gridFlag = cfg['grid_sync_enabled'];
    if (gridFlag is num) _gridSyncEnabled = gridFlag >= 0.5;
    _gridShadow.applyRemoteConfig(cfg);
    // Host grid steer (dark launch `hgs_enabled`). Parses its own `hgs_*`
    // prefix, so DspParams' key count never moves for it — log it explicitly.
    _hostGridSteer.applyRemoteConfig(cfg);
    AppLogger.i(
      'Visualizer',
      'host_grid_steer enabled=${_hostGridSteer.enabled} '
          'max_step_ms=${_hostGridSteer.maxStepMs}',
    );
    // ts2 — two-way clock sync (dark launch, default OFF in Dart). One flag
    // gates both sides: the host answers pings, the client sends them.
    _timeSync.applyRemoteConfig(cfg);
    _groupRepo.timeSyncPongEnabled = _timeSync.enabled;
    _acousticLag.applyRemoteConfig(cfg);
    if (widget.role == VisualizerRole.client && _acousticLag.enabled) {
      unawaited(_startLagCapture());
    }
    if (widget.role == VisualizerRole.client && _timeSync.enabled) {
      _startTimeSyncPings();
    }
    // Shared beatTrigger floors (clar_*) + their degradation relief
    // (clar_dgi_relief). Style-independent on purpose: the effect built
    // below gets its own applyRemoteConfig, but these are module-level
    // globals every effect reads, so Pulse/Flash-only sessions used to run
    // them on Dart defaults.
    applyBeatTriggerRemoteConfig(cfg);
    // Group clock-state propagation kill switch. Host-side only — the client
    // decoder is unconditional because wire 0 already means "not carried".
    final stateSync = (cfg['gs_state_sync'] as num?)?.toDouble();
    if (stateSync != null) _gsStateSync = stateSync >= 0.5;
    // Swap-timing / coverage quality monitor (dark launch `swq_enabled`).
    _swapQuality.applyRemoteConfig(cfg);
    // Locally un-bypassable photosensitivity seam (MS-08). Parses its own
    // `fl_*` and `fe_min_toggle_gap_ms` keys so DspParams' count never moves;
    // log explicitly.
    _safetySeam.applyRemoteConfig(cfg);
    _brightnessSteps.applyRemoteConfig(cfg);
    _brightnessBreathing.applyRemoteConfig(cfg);
    _unifiedBrightness.applyRemoteConfig(cfg);
    final brtEnv = (cfg['brt_env'] as num?)?.toDouble();
    if (brtEnv != null) _brtEnv = brtEnv >= 0.5;
    _audioClock = cfgBool(cfg, 'se_audio_clock') ?? _audioClock;
    _feTorchSync = cfgBool(cfg, 'fe_torch_sync') ?? _feTorchSync;
    final osFloor = (cfg['brt_os_floor'] as num?)?.toDouble();
    if (osFloor != null) {
      final f = osFloor.clamp(0.0, 1.0);
      // A changed floor resets the painted gain and forces a fresh OS panel
      // write on the next admitted step.
      if (f != _brtOsFloor) {
        _contentGain = 1.0;
        _lastWrittenPanel = double.nan;
      }
      _brtOsFloor = f;
    }
    final nativeBars = cfgBool(cfg, 'ui_native_bars');
    if (nativeBars != null && nativeBars != _nativeBarsHide) {
      _nativeBarsHide = nativeBars;
      unawaited(_deviceStateChannel.setShowBarsHidden(nativeBars));
    }
    _grpInvertEnabled = cfgBool(cfg, 'grp_invert_enabled') ?? _grpInvertEnabled;
    _conductor.applyRemoteConfig(cfg);
    _showEngine.applyRemoteConfig(cfg);
    _tempoSureness.applyRemoteConfig(cfg);
    _callWatch.applyRemoteConfig(cfg);
    _showClock.applyRemoteConfig(cfg);
    // The torch's own switch-on time, only asked for when the clock uses it.
    TorchService.onHalLatencyMeasured = (cfgBool(cfg, 'smc_enabled') ?? false)
        ? (ms) => _audioController.analyzer.masterClock.updateTorchLatency(ms)
        : null;
    _sectionLevel.applyRemoteConfig(cfg);
    _showLogEnabled = cfgBool(cfg, 'showlog_enabled') ?? _showLogEnabled;
    _torchFollow = cfgBool(cfg, 'fe_torch_follow') ?? _torchFollow;
    // issue-135: delta telemetry checkpoints + off-frame checkpoint work.
    SupabaseService.applyTelemetryConfig(cfg);
    _telOffload = cfgBool(cfg, 'tel_offload_enabled') ?? _telOffload;
    _edgeGuardEnabled = cfgBool(cfg, 'ui_edge_guard') ?? _edgeGuardEnabled;
    _holdToExitEnabled = cfgBool(cfg, 'ui_hold_exit') ?? _holdToExitEnabled;
    final egw = cfgDouble(cfg, 'ui_edge_guard_width');
    if (egw != null) _edgeGuardWidth = egw.clamp(8.0, 48.0);
    // issue-23 (spec M0). Both parse their own keys — DspParams' count never
    // shows them, so log them.
    final locksApplied = NetworkLockService.applyRemoteConfig(cfg);
    AppHealthDiagnostics.instance.applyRemoteConfig(cfg);
    _syncTel.applyRemoteConfig(cfg);
    AppLogger.i(
      'Visualizer',
      'sync_tel_enabled=${_syncTel.telemetryEnabled} '
          'sync_click_enabled=${_syncTel.clickEnabled}',
    );
    // After the native lock answer, so sync_ctx reports the locks held.
    unawaited(locksApplied.then((_) => _applySyncFlags()));
    _showLogKeepLocal = cfgBool(cfg, 'showlog_keep_local') ?? _showLogKeepLocal;
    SupabaseOutbox.applyConfig(cfg);
    _noiseFloorRms = noiseFloorFromConfig(cfg, _noiseFloorRms);
    _showLog?.marker('cfg', {'h': SessionEventLogger.configFingerprint(cfg)});
    // Keep the telemetry's idea of "this is a flash" identical to the guard's,
    // so `dl_flash` and `fl_delta_l` can never drift apart (§17.8).
    // The configured threshold, not the effective one: careful mode is a
    // health-adjacent setting and telemetry must not reveal it.
    _sessionEventLogger.drawFlashThreshold =
        _safetySeam.limiter.configuredDeltaL;
    AppLogger.i(
      'Visualizer',
      'flash_limiter enabled=${_safetySeam.enabled} '
          'max/s=${_safetySeam.maxFlashesPerSecond} '
          'dL=${_safetySeam.deltaLThreshold} '
          'torch_gap_ms=${_safetySeam.minTorchGapMs}',
    );
    // Effect-independent grid-offset probe (dark launch `ugoff_enabled`).
    _gridOffsetProbe.applyRemoteConfig(cfg);
    _efxProbe.applyRemoteConfig(cfg);
    // Camera-visible hidden brand — remote kill-switch (default ON) + chroma
    // amplitude (0.03–0.10). Absent columns keep the Dart defaults so the
    // feature can be disabled or tuned fleet-wide without an app release.
    final brandFlag = cfg['brand_enabled'];
    if (brandFlag is num) _brandEnabledRemote = brandFlag >= 0.5;
    final brandBurstFlag = cfg['brand_burst_enabled'];
    if (brandBurstFlag is num) _brandBurstEnabledRemote = brandBurstFlag >= 0.5;
    final brandAmp = cfg['brand_amplitude'];
    if (brandAmp is num) {
      _brandAmplitude = brandAmp.toDouble().clamp(0.03, 0.10);
    }
    // Register values in the central DspParams registry so learners /
    // diagnostics can see the current fleet default.
    final applied = DspParams.applyMap(cfg);
    if (applyLearnedLead) {
      DspParams.seFireLeadMs.setOverride(learnedFireLead, learned: true);
    }
    // Keys a module parses under its own prefix, so `applied` never counts
    // them. Add every new module's `configKeys` here — a column that was never
    // created is exactly how BasicShow stayed off for months with nothing in
    // the telemetry to say so (v3 §12.2).
    final missing = missingConfigKeys(cfg, <String>[
      ...FlashLimiter.configKeys,
      ...GridShadowRunner.configKeys,
      ...BrightnessSteps.configKeys,
      // §6.5 — the measure's own keys, plus the switch the analyser reads.
      ...BeatExplanation.configKeys,
      'bex_tempo_src',
      // Parsed above, under its own key, so it never moves `applied`. A column
      // that was never created is exactly how a flag sits inert for months with
      // nothing in the telemetry to say so.
      'ab_split',
    ]);
    if (missing.isNotEmpty) {
      AppLogger.w(
        'Visualizer',
        'remote config missing keys: ${missing.join(', ')}',
      );
    }
    // Wire name -> config key. Convenience only: the raw `cfg` passed below
    // carries the key count and fingerprint, so a flag missing from this list
    // no longer makes its delivery unprovable.
    double? cfgNum(String key) => cfgDouble(cfg, key);
    // `n` must never be written one session behind, so wait for the counter
    // this entry started. It is a prefs read that has already had the whole
    // network fetch above to finish in.
    await AbSplit.ready;
    _sessionEventLogger.logRemoteConfig(
      applied: applied,
      cfg: cfg,
      missing: missing,
      flags: {
        'band_norm': cfgNum('native_band_norm_enabled'),
        'dwell': cfgNum('aa_tempo_dwell_enabled'),
        'opg': cfgNum('opg_enabled'),
        'smc': cfgNum('smc_enabled'),
        'sfa': _freshAnalyzerThisShow ? 1.0 : 0.0,
        'sfa_cfg': cfgNum('show_fresh_analyzer'),
        // What the SERVER sent, captured before the split could overwrite it.
        // Reading it out of `cfg` here would make `pg` and `arm` the same
        // number by construction, and the pair exists so a divergence shows.
        'pg': _pgFromServer,
        // What this session ACTUALLY ran. Reads `cfg` AFTER the split, so on a
        // B block with `ab_split` active this is 0 while `pg` is 1. With the
        // split off the two agree, except where the row carries no value at
        // all — then `pg` is absent and `arm` reports the Dart default.
        'arm':
            cfgNum('se_phase_guard_enabled') ??
            SwapEffect.kPhaseGuardDefaultFlag,
        // Pattern index of this block, from AbSplit. Advances once per
        // visualizer entry, unconditionally, so a discarded block leaves a
        // VISIBLE hole in the sequence instead of a silent rebalance.
        //
        // `abn`, NOT `n`: the flags map is merged into the event map on top of
        // the fields [logRemoteConfig] already set, and `n` there is the count
        // of keys `DspParams.applyMap` accepted. Shipped as `n`, this silently
        // destroyed that count — 1.6.2 logged `n: 22` (keys applied), 1.6.3
        // logged `n: 1` (block index), and nothing said the meaning had
        // changed. A flag name that collides with a field name is a rename of
        // that field, not an addition.
        'abn': AbSplit.n.toDouble(),
        // What the split did: 0 off, 1 active (arm from the pattern), 2 refused
        // because the row's guard value is no longer the A value. Refusal is
        // logged rather than inferred from `arm == pg`, which cannot tell a
        // refusal from an A block.
        'abx': _abSplitState.toDouble(),
        // issue-92: in-session A/B — arm of this block and the split's state
        // (0 off, 1 active, 2 refused), plus the two new dark levers.
        'alt': _altArm.toDouble(),
        'alts': _altState.toDouble(),
        'tjh': cfgNum('tjh_enabled'),
        // issue-102: octave hold (0 = inherits tjh_hold_ms).
        'tjho': cfgNum('tjh_oct_hold_ms'),
        'tjhs': cfgNum('tjh_oct_stable_ms'),
        // issue-111: published tempo folded back inside the rails.
        'trf': cfgNum('trf_enabled'),
        // issue-115: lone-detector tempo jumps held back.
        'tsg': cfgNum('tsg_enabled'),
        // issue-142: panel-brightness floor for PWM-free camera capture.
        'bof': cfgNum('brt_os_floor'),
        'bms': cfgNum('brt_max_step'),
        // Named in the 1.6.3 verification (V5) and not otherwise loggable:
        // neither is in this map, so a claim about either had to come from the
        // row rather than from what the app received.
        'cme': cfgNum('cm_enabled'),
        'mgp': cfgNum('se_min_gap_ms'),
        'pgl': cfgNum('se_phase_guard_prox_late'),
        // se_audio_clock: self-parsed by the screen, invisible to `n`.
        'aclk': cfgNum('se_audio_clock'),
        'mc': cfgNum('mc_enabled'),
        // issue-117 / issue-123: parsed inside MusicalConductor / ShowClock,
        // so `n` cannot show they arrived.
        'egb': cfgNum('egb_enabled'),
        'shc': cfgNum('shc_enabled'),
        'shcl': cfgNum('shc_lead_auto'),
        // The fire lead the show starts from, and whether this phone's learned
        // value replaced the row's (issue-169).
        'sfl': cfgNum('se_fire_lead_ms'),
        'sfll': applyLearnedLead ? 1.0 : 0.0,
        'pev2': cfgNum('pe_v2'),
        'pev2bg': cfgNum('pe_v2_bg'),
        'fep': cfgNum('fe_punch'),
        'feka': cfgNum('fe_kick_anchor'),
        // issue-134: parsed inside FlashEffect / PulseEffectV2.
        'febc': cfgNum('fe_basic_cadence'),
        // issue-135: telemetry delta / off-frame checkpoint work.
        'teld': cfgNum('tel_delta_enabled'),
        'telo': cfgNum('tel_offload_enabled'),
        // issue-136: Flash basic-cadence guards.
        'febcb': cfgNum('fe_bc_min_beats'),
        'febcd': cfgNum('fe_bc_defer'),
        'pecr': cfgNum('pe_clean_rings'),
        // issue-138: area-even rings (parsed inside PulseEffectV2).
        'pecra': cfgNum('pe_cr_area'),
        'pecrs': cfgNum('pe_cr_b_share'),
        'fenp': cfgNum('fe_no_pulse_off'),
        'fets': cfgNum('fe_torch_sync'),
        'slog': cfgNum('showlog_enabled'),
        'slkl': cfgNum('showlog_keep_local'),
        // 2026-09-30/10-01, all dark and self-parsed (invisible to `n`): calm,
        // the startup trackers, the confirm window and the noise-gate floor.
        'calm': cfgNum('calm_enabled'),
        'cfm': cfgNum('calm_fast_min_ms'),
        'blow': cfgNum('bl_op_warm'),
        'bccw': cfgNum('bc_confirm_window_frac'),
        'ngf': cfgNum('ng_floor_rms'),
        'ssa': cfgNum('se_silent_adaptive'),
        'sld': cfgNum('sl_dyn'),
        // 2026-09-12 levers — the three that changed the live cadence.
        'sfx': cfgNum('native_superflux_enabled'),
        'cmt': cfgNum('cm_target_ms'),
        'gc': cfgNum('se_grid_commit'),
        'odf': cfgNum('se_onset_domain_fix'),
        // AccentProfile: 'ap' starts the measurement, 'cma' hands it the rate.
        'ap': cfgNum('ap_enabled'),
        'cma': cfgNum('cm_accent'),
        // Phase 4. 'gsh' is the shadow run, 'atk' the attack detector that
        // feeds it. Both parse their own prefix, so neither moves `applied`.
        'gsh': cfgNum('grid_shadow'),
        'atk': cfgNum('atk_enabled'),
        // se_* parses its own prefix, so `applied` cannot show whether this
        // arrived. Without the tag, "the flag was on" would be a claim about
        // the row rather than about what the app received.
        'ucl': cfgNum('se_uc_locked_only'),
        'pgd': cfgNum('se_pg_drifting'),
        'cmd': cfgNum('cm_drifting'),
        'bll': cfgNum('cm_bar_lock'),
        'blkg': cfgNum('bl_kick_gain'),
        'blc': cfgNum('bl_coast_ms'),
        'bla': cfgNum('bl_acq_beats'),
        'blj': cfgNum('bl_jump_pct'),
        'blsp': cfgNum('bl_stride_per_song'),
        'bcap': cfgNum('bc_antiphase'),
        'bcsp': cfgNum('bc_same_tempo_prior'),
        'blsc': cfgNum('bl_src_consistency'),
        'blop': cfgNum('bl_onset_phase'),
        'bxor': cfgNum('bex_oct_release'),
        'plc': cfgNum('pulse_cap'),
        'pti': cfgNum('pll_tempo_inject'),
        'slj': cfgNum('sl_jump'),
        'sls': cfgNum('sl_stride'),
        'eg': cfgNum('evidence_gate'),
        'ssl': cfgNum('sl_stride_l'),
        'bsg': cfgNum('bl_steady_gain'),
        // Parsed inside BarCadence, so `n` cannot show it arrived.
        'bshf': cfgNum('bl_snap_hold_freq'),
        // issue-137: octave flip keeps the visual period (BarCadence).
        'boct': cfgNum('bl_octave_stride'),
        'bre': cfgNum('brt_env'),
        'bkv': cfgNum('bank_veto'),
        // Parsed inside BankVeto, so `n` cannot show it arrived.
        'bkvo': cfgNum('bank_veto_oct'),
        'bkvd': cfgNum('bank_veto_down'),
        'bkvcd': cfgNum('bank_veto_cooldown_ms'),
        'bkvow': cfgNum('bank_veto_override_ms'),
        'bph': cfgNum('bp_tempo_hold'),
        // bph_v2 is parsed inside BpTempoHold, so `n` cannot show it arrived.
        'bph2': cfgNum('bph_v2'),
        // Phase 2 step 1 (2026-09-28): all three parse their own keys.
        'bpl': cfgNum('bl_phase_live'),
        'bpha': cfgNum('bph_alias_release'),
        'bphnsj': cfgNum('bph_no_stale_jump'),
        'bscap': cfgNum('bl_stride_cap'),
        'bhd': cfgNum('bl_heard'),
        // Parsed inside PhaseResolver, so `n` cannot show it arrived.
        'bpr': cfgNum('bl_pr'),
        // Parsed inside DensityHeard, so `n` cannot show it arrived.
        'bdhr': cfgNum('bl_dh_rate'),
        // Parsed inside TempoConsensus, so `n` cannot show it arrived.
        'tcc': cfgNum('tc_consensus'),
        'tcp': cfgNum('tc_period'),
        'fst': cfgNum('fast_start'),
        'nb2': cfgNum('nb_v2'),
        'nbk': cfgNum('nb_v2_kick_mix'),
        'pkp': cfgNum('pll_kick_phase'),
        // G1 and the two parts that must ship with it. se_* / afl_* both parse
        // their own prefix, so `n` cannot show any of them arrived.
        'pgw': cfgNum('se_pg_window_lead'),
        'pgm': cfgNum('se_pg_window_margin_ms'),
        'pgl2': cfgNum('se_pg_lag_skip_parked'),
        'aml': cfgNum('afl_min_lead_ms'),
        // Option E. cm_* parses its own prefix too.
        'cs2': cfgNum('cm_stride_two'),
        'cms': cfgNum('cm_slow_ms'),
        // P2 — the BeatClock confirmation window. bc_* is parsed inside
        // BeatClock, so `n` cannot show it arrived.
        'cwf': cfgNum('bc_confirm_window_frac'),
        'nll': cfgNum('net_low_latency_enabled'),
        'nfd': cfgNum('net_fast_discovery_enabled'),
        'fesl': cfgNum('fe_stride_bar_lock'),
        'pesl': cfgNum('pe_stride_bar_lock'),
        'bprp': cfgNum('bl_pr_pll'),
        'shnp': cfgNum('shc_nat_phase_bias_ms'),
        'aps': cfgNum('alt_per_session'),
      },
    );
    _sessionEventLogger.logLearnedState(DeviceParamStore.lastLoadedCount);
    _audioController.analyzer.applyRemoteConfig(cfg);
    _groupRepo.configureBasic(cfg);
    AppLogger.i(
      'Visualizer',
      'net_low_latency_enabled=${_groupRepo.netLowLatency}',
    );
    _applyQualityIconConfig(cfg);
    // Same ae_* thresholds as SwapEffect's gate instance, so the reported
    // presence matches what the swap gate would have reported.
    _telemetryEvidence.applyRemoteConfig(cfg);
    // Push the native subset to the plugin mid-session so updated
    // thresholds (bass veto, OSF, silence) take effect without restart.
    unawaited(_audioController.pushNativeConfig(DspParams.nativeConfigMap()));
    // Apply to any effects that are already created.
    for (final effect in _effectCache.values) {
      if (effect is SwapEffect) effect.applyRemoteConfig(cfg);
      if (effect is PulseEffectV2) effect.applyRemoteConfig(cfg);
      if (effect is BarsEffect) effect.applyRemoteConfig(cfg);
      if (effect is FlashEffect) effect.applyRemoteConfig(cfg);
    }
    _scheduleConfigRefresh(cfg);
    debugPrint('[Visualizer] Remote DSP config applied: $cfg');
  }

  void _scheduleConfigRefresh(Map<String, dynamic> cfg) {
    final raw = (cfg['cfg_refresh_min'] as num?)?.toDouble() ?? 0.0;
    _cfgRefreshTimer?.cancel();
    final refreshMs =
        raw < 1.0 ? null : raw.clamp(1.0, 60.0).round() * 60000;
    // The next alt_* block boundary re-fetches too (+0.5 s, so the new block
    // has begun when the arm is computed).
    final altMs = _altNextMs == null ? null : _altNextMs! + 500;
    final dueMs = [refreshMs, altMs].whereType<int>().fold<int?>(
        null, (a, b) => a == null || b < a ? b : a);
    if (dueMs == null) return;
    _cfgRefreshTimer = Timer(Duration(milliseconds: dueMs), () {
      if (!mounted || _isDisposed) return;
      unawaited(_fetchAndApplyRemoteConfig());
    });
  }

  /// ts2 client probing: an initial BURST (default 8 pings / 60 ms apart) so a
  /// freshly-joined device converges in <1 s — the one-way estimator needs its
  /// 4 s window to fill — then a slow keep-alive cadence (default 1 Hz) to
  /// track clock drift and network changes. Each tick re-checks the connection
  /// so pings never fire before the joinAck. Timer restarts are safe: the
  /// burst counter is per-session, not per-call.
  void _startTimeSyncPings() {
    if (!_timeSync.enabled || widget.role != VisualizerRole.client) return;
    _timeSyncPingTimer?.cancel();
    void scheduleNext() {
      final inBurst = _timeSyncPingsSent < _timeSync.burstCount;
      final delayMs = inBurst ? _timeSync.burstSpacingMs : _timeSync.intervalMs;
      _timeSyncPingTimer = Timer(Duration(milliseconds: delayMs), () {
        if (!mounted || _isDisposed) return;
        if (_allowedHostAddress != null) {
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          _groupRepo.sendSyncPacket(
            BinaryPacket(
              type: PacketType.timeSyncPing,
              payload: TimeSync.buildPing(nowMs),
            ),
          );
          _timeSyncPingsSent++;
        }
        scheduleNext();
      });
    }

    scheduleNext();
  }

  /// Client-only: emit a [grid_diag] snapshot every 3 s so a dark-launch build
  /// surfaces exactly where the grid pipeline stalls (clock not ready / no
  /// syncTicks / scheduler not ready / seed unset / stale grid).
  void _startGridDiag() {
    _gridDiagTimer?.cancel();
    _gridDiagTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_allowedHostAddress == null) return; // not connected yet
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final gridAgeMs = _lastGridUpdateMs == 0 ? -1 : nowMs - _lastGridUpdateMs;
      // Log the EFFECTIVE clock source (ts2 two-way when ready, else one-way)
      // so the A/B telemetry reflects the offset actually driving the grid.
      _sessionEventLogger.logGridDiag(
        clockReady: _hostClockReady,
        offsetMs: _timeSync.ready ? _timeSync.offsetMs : _clockSync.offsetMs,
        rttMs: _timeSync.ready ? _timeSync.rttMs : _clockSync.rttMs,
        schedReady: _clientSwapScheduler.ready,
        seedIndex: _gridSeedIndex,
        gridAgeMs: gridAgeMs,
        syncTicks: _syncTickCount,
        effSwap: _currentEffect is SwapEffect,
        clockSource: _syncTel.telemetryEnabled
            ? (_timeSync.ready ? 'ts2' : 'ow')
            : null,
        clockErrMs: _syncTel.telemetryEnabled
            ? (_timeSync.ready ? (_timeSync.rttMs / 2).round() : -1)
            : null,
        beatConf: _syncTel.telemetryEnabled
            ? _lastAnalyzed?.bpmConfidence
            : null,
      );
    });
  }

  /// Save original brightness and compute battery-based cap.
  /// Skips if Flash mode is active (screen stays dark).
  Future<void> _setupBrightness() async {
    try {
      // Force fresh OS write on entry/resume/exit-from-flash (issue-142).
      _lastWrittenPanel = double.nan;
      _lastUnifiedOsCap = -1.0;
      // Flash keeps the panel at minimum. Written again here because the OS
      // may drop the override while the app is away. The battery / thermal
      // reading still runs: it decides whether the rear torch may light.
      if (_currentStyle == EffectStyle.flash) {
        await ScreenBrightness.instance.setApplicationScreenBrightness(0.0);
      }
      await _loadDeviceBrightnessFactor();
      // Compute battery/thermal cap and SwapEffect quality multiplier.
      await _recomputeBrightnessCap();
      if (!mounted || _isDisposed) return;
      if (_currentStyle == EffectStyle.flash) {
        _startBrightnessRecheck();
        return;
      }
      // Seed both the energy average and smoothBrightness to the midpoint of
      // the palette-aware range so the first frame isn't jarring.
      final (seedFloor, seedCeiling) = _brightnessRange();
      _brightnessEnergyAvg = 0.5;
      _brightnessBreathing.reset();
      _lastBreathingSwapMs = -1;
      _smoothBrightness = (seedFloor + seedCeiling) / 2.0;
      // Apply immediately — don't wait for first audio frame, UNLESS wide
      // painted brightness already took over while awaiting the cap (otherwise
      // this async write would drop OS brightness behind _lastUnifiedOsCap's
      // back and double-dim the screen).
      if (!_wideLed) _writeBrightness(_smoothBrightness);
      _startBrightnessRecheck();
    } catch (_) {
      // Non-critical — brightness control not available on all devices
    }
  }

  /// Loads the device grade once and derives an extra brightness cap for
  /// older/weaker hardware (older devices have smaller, more worn batteries and
  /// drain faster, so we trim the ceiling to extend session battery life).
  Future<void> _loadDeviceBrightnessFactor() async {
    if (_deviceBrightnessFactorLoaded) return;
    try {
      final profile = await DeviceChecker.loadCachedProfile();
      _deviceBrightnessFactor = switch (profile.grade) {
        DeviceGrade.low => 0.85,
        DeviceGrade.mid => 0.95,
        DeviceGrade.high => 1.0,
      };
    } catch (_) {
      _deviceBrightnessFactor = 1.0;
    }
    _deviceBrightnessFactorLoaded = true;
  }

  /// Re-reads battery/thermal state and updates the brightness cap plus the
  /// SwapEffect quality multiplier. Shared by setup, resume, and the periodic
  /// recheck so a draining battery or a low-power-mode toggle takes effect
  /// mid-session. shouldForceMinimal takes precedence over shouldReduceQuality.
  Future<void> _recomputeBrightnessCap() async {
    final runtime = await DeviceChecker.quickCheck();
    if (_isDisposed) return;
    _brandRuntime =
        runtime; // feed the hidden-brand gate (battery/thermal/power)
    _maxBrightnessTarget = runtime.targetBrightness * _deviceBrightnessFactor;
    if (!_maxBrightnessSeeded) {
      // First read of the session: apply immediately (no fade-in from 1.0).
      _maxBrightness = _maxBrightnessTarget;
      _maxBrightnessSeeded = true;
    }
    _recomputeBrandActive(); // runtime just changed — re-gate the hidden brand
  }

  /// Request the highest available display mode for this screen (restored to the
  /// default on dispose) and load the panel's refresh capability for the brand
  /// gate. High-refresh is scoped here only — menus stay at the default rate.
  Future<void> _setupHighRefreshAndBrand() async {
    try {
      await FlutterDisplayMode.setHighRefreshRate();
    } catch (_) {
      // Unsupported (e.g. iOS / 60 Hz panel) — gate falls back to measured FPS.
    }
    try {
      final profile = await DeviceChecker.loadCachedProfile();
      if (!_isDisposed) {
        _brandPanelHz = profile.maxRefreshRate;
        _recomputeBrandActive();
      }
    } catch (_) {
      // No cached profile yet — _brandPanelHz stays 0 ⇒ gate returns false.
    }
  }

  /// Decide whether the camera-visible hidden brand may render this moment.
  /// Cheap + synchronous (called on the 4 Hz slow tick): reads the cached
  /// battery/thermal snapshot, the achieved p95 FPS, dpr, and the remote
  /// kill-switch. Debug mode forces it on for on-device placement testing.
  void _recomputeBrandActive() {
    if (_brandDebug) {
      _brandActive = true;
      return;
    }
    final runtime = _brandRuntime;
    final burstOk = !_brandBurstEnabledRemote || _brandBurstRemainingMs > 0;
    _brandActive =
        _brandEnabledRemote &&
        burstOk &&
        !_isSilent &&
        _devicePixelRatio > 0 &&
        runtime != null &&
        canRunHiddenBrand(
          panelHz: _brandPanelHz,
          measuredHz: measuredFpsFromFrameTimes(_frameTimesMs),
          dpr: _devicePixelRatio,
          runtime: runtime,
          lastFrameMs: _paintDeltaMs,
        );
  }

  /// Periodically re-checks battery during a session so the brightness cap
  /// tracks a draining battery (the cap is otherwise frozen until resume).
  void _startBrightnessRecheck() {
    _brightnessRecheckTimer?.cancel();
    _brightnessRecheckTimer = Timer.periodic(const Duration(seconds: 90), (
      _,
    ) async {
      if (_isDisposed || !mounted) return;
      try {
        // _updateAutoBrightness takes the new cap on the next frame.
        await _recomputeBrightnessCap();
      } catch (_) {}
    });
  }

  /// Floor and ceiling for auto-brightness, derived from the palette's average
  /// perceptual luminance (WCAG sRGB formula, no gamma correction).
  ///
  /// Design goals:
  ///   • Floor 15–22% — always bright enough to see the colors clearly.
  ///   • Ceiling 40–75% hard cap — never blinding in a dark venue.
  ///   • Average luminance (not max) — a mixed bright+dark palette stays balanced
  ///     instead of driving the ceiling up based on the brighter color alone.
  ///
  /// Returned values are already multiplied by [_maxBrightness].
  (double floor, double ceiling) _brightnessRange() {
    final colors = _activeColorsNotifier.value;
    double sumLum = 0.0;
    for (final c in colors) {
      sumLum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
    }
    final avgLum = (sumLum / colors.length).clamp(0.0, 1.0);

    // Floor 15–22%: always above perceptual threshold so the screen is
    // never distractingly dark during quiet passages.
    final floor = (0.15 + avgLum * 0.07).clamp(0.15, 0.22) * _maxBrightness;

    // Ceiling 40–75%: scales with average palette brightness.
    //   avgLum=0.0 (all-black palette) → 40%
    //   avgLum=0.32 (Opulence blue+red) → ~51%
    //   avgLum=0.50 (Mono white+black) → ~58%
    //   avgLum=0.70 (bright mixed)     → ~65%
    //   avgLum=1.0  (all-white)        → 75%  ← hard cap, never higher
    final ceiling = (0.40 + avgLum * 0.35).clamp(0.40, 0.75) * _maxBrightness;

    return (floor, ceiling);
  }

  /// Adjusts screen brightness to reflect the overall energy level of the
  /// current musical section — NOT individual beats.
  ///
  /// Input energy is passed through a strong low-pass filter (~4 s time
  /// constant at 10 Hz) before being used, so the screen brightens and dims
  /// over several seconds rather than pulsing with every drum hit.
  /// Group client: drive screen brightness from the host's synced level so the
  /// group renders the same colour at the same brightness (same shade). Clamped
  /// to this device's own cap so a low battery / weaker panel still trims the
  /// ceiling. Light smoothing avoids steppy jumps between sync packets.
  void _applyHostBrightness(double hostFraction) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastBrightnessUpdateMs < 100) return; // throttle to 10 Hz
    _lastBrightnessUpdateMs = nowMs;
    _easeMaxBrightnessCap();
    final target = hostFraction.clamp(0.0, _maxBrightness);
    _smoothBrightness += (target - _smoothBrightness) * 0.20;
    _writeBrightness(_smoothBrightness);
  }

  /// Opens the session's show log. Rows start collecting at once; whether
  /// they are kept is decided per flush by `showlog_enabled`. Parts left over
  /// from earlier sessions (offline, killed app) are sent now.
  Future<void> _startShowLog() async {
    final root = Directory(
      '${(await getApplicationSupportDirectory()).path}/show_logs',
    );
    // The folder (= Storage prefix) starts with the UTC start time: the sweep
    // sends the oldest session first, and a UUID alone does not sort by time.
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(RegExp(r'[-:]'), '')
        .substring(0, 15);
    // device-test keeps its parts where adb can read them (Android only).
    final ext = Platform.isAndroid ? await getExternalStorageDirectory() : null;
    final rec = ShowLogRecorder(
      root: root,
      sessionId: '${stamp}_$_supabaseSessionId',
      upload: SupabaseService.uploadShowLogPart,
      keptRoot: ext == null ? null : Directory('${ext.path}/show_logs'),
    );
    _showRec = rec;
    _showLog = ShowLog(rec.add);
    TorchService.onSent = (level) => _showLog?.torchSent(level);
    TorchService.onAnswered = (ms, ok) => _showLog?.torchAnswered(ms, ok);
    _dispMeter = DisplayLatencyMeter();
    if (!_timingsHooked) {
      SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
      _timingsHooked = true;
    }
    _showLogNextTickMs = 0;
    try {
      _showLogModel = (await DeviceChecker.loadDeviceIdentity())['model']
          ?.toString();
    } catch (_) {}
    unawaited(
      ShowLogRecorder.uploadPending(root, SupabaseService.uploadShowLogPart),
    );
  }

  /// Flutter reports rendered frames in batches. Build start is on the engine
  /// clock; the raster finish also comes in wall time, which gives the offset.
  void _onFrameTimings(List<FrameTiming> timings) {
    final m = _dispMeter;
    if (m == null) return;
    for (final f in timings) {
      final rasterWall = f.timestampInMicroseconds(
        FramePhase.rasterFinishWallTime,
      );
      final offset =
          rasterWall - f.timestampInMicroseconds(FramePhase.rasterFinish);
      m.frame(
        buildStartWallUs:
            f.timestampInMicroseconds(FramePhase.buildStart) + offset,
        rasterFinishWallUs: rasterWall,
      );
    }
  }

  /// Display-latency fields for the `end` row and the index.
  Map<String, Object?> _displayStats() {
    final s = _dispMeter?.stats();
    final age = _dispMeter?.ageStats();
    final displays = WidgetsBinding.instance.platformDispatcher.displays;
    return {
      'disp_raster_p50_ms': s?.p50,
      'disp_raster_p95_ms': s?.p95,
      'disp_samples': _dispMeter?.samples ?? 0,
      'frame_age_p50_ms': age?.p50,
      'frame_age_p95_ms': age?.p95,
      'refresh_hz': displays.isEmpty ? null : displays.first.refreshRate,
    };
  }

  Future<void> _flushShowLog({bool ended = false}) async {
    final rec = _showRec;
    if (rec == null) return;
    if (ended) _showRec = null;
    final keep = _showLogEnabled && SupabaseService.telemetryOptIn;
    await rec.flush(keep: keep, keepLocal: _showLogKeepLocal);
    if (!keep || rec.parts == 0) return;
    await SupabaseService.upsertShowLog({
      'session_id': _supabaseSessionId,
      'storage_prefix': rec.sessionId,
      'app_version': AppInfo.version,
      'app_build': AppInfo.buildNumber,
      'git_sha': AppInfo.gitSha,
      'platform': Platform.isAndroid ? 'android' : 'ios',
      'device_model': _showLogModel,
      'latcal_ms': _latCalLeadMs,
      'parts': rec.parts,
      'rows': rec.rowsTotal,
      ..._displayStats(),
      'ended': ended,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// The ONLY place this screen writes the panel (§18.1-a).
  ///
  /// Every call is offered to [BrightnessSteps.admit], which drops it when the
  /// value has not moved more than `brt_write_eps` since the last write. That
  /// gate runs in the continuous mode too, on purpose: `brt_writes_min` needs
  /// an A arm, and the continuous path is it.
  void _writeBrightness(double value, {bool fast = false}) {
    // brt_max_step (issue-92, dark): auto brightness moves at most that much per
    // write; the smoothing state follows the panel so the rise continues from
    // what is shown.
    if (!fast) {
      final limited = _brightnessSteps.limit(value);
      if (limited != value) {
        value = limited;
        _smoothBrightness = limited;
      }
    }
    BetaTelemetryService.onVisualBrightness(value);
    if (!_brightnessSteps.admit(value)) return;
    _lastWrittenBrightness = value;
    // brt_os_floor (issue-105): the panel stays at or above the floor and the
    // rest of the dim is painted. Telemetry above keeps the effective value.
    final (panel, gain) = _currentStyle == EffectStyle.flash
        ? (value, 1.0)
        : ContentDim.split(value, _brtOsFloor * _maxBrightness);
    _contentGain = gain;
    // issue-142: when brt_os_floor >= 0.85 locks hardware brightness high,
    // skip redundant OS IPC writes if panel brightness did not move (all
    // dynamic dimming runs in ContentDim). Keeps brt_os_floor=0 bit-identical.
    if (_brtOsFloor >= 0.85 &&
        !_lastWrittenPanel.isNaN &&
        (panel - _lastWrittenPanel).abs() <= 0.002) {
      return;
    }
    _lastWrittenPanel = panel;
    _lastUnifiedOsCap = -1.0;
    try {
      ScreenBrightness.instance.setApplicationScreenBrightness(panel);
    } catch (_) {
      // Brightness control is not available on every device — non-critical.
    }
  }

  /// Battery-tier changes ease the cap toward its new target (τ ≈ 2 s at
  /// 10 Hz) so a mid-session tier crossing is a gentle fade, not a step.
  void _easeMaxBrightnessCap() {
    _maxBrightness += (_maxBrightnessTarget - _maxBrightness) * 0.05;
  }

  /// The shared state when it leads the wide painted brightness
  /// (`ube_enabled`, issue-177): alone, which for the app means a host without
  /// guests. A show that starts with guests keeps one number for every panel.
  ShowState? get _wideLightShow =>
      _unifiedBrightness.enabled &&
          _currentStyle != EffectStyle.flash &&
          (widget.role == VisualizerRole.solo || _startedAlone)
      ? _show
      : null;

  bool get _hasGuests =>
      widget.role == VisualizerRole.host && _groupRepo.memberCount > 1;

  /// The panel brightness the shared state asks for: what a group shows.
  double _showPanelBrightness(ShowState show) {
    final (floor, ceiling) = _brightnessRange();
    // Room above the usual ceiling that only a sure drop reaches.
    final top = min(ceiling + 0.12 * _maxBrightness, 0.9 * _maxBrightness);
    // The level is a share of the show's maximum: usual music is 70 %.
    return max(floor, show.level * top);
  }

  void _updateAutoBrightness(
    AnalyzedAudio audio, {
    double? conductorBrightnessEnv,
  }) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // issue-145: When UnifiedBrightnessEnvelope is active, completely bypass
    // legacy MusicalConductor.brightnessEnv and legacy 4000 ms decay. Keep OS
    // panel brightness locked high (subject only to ThermalGuard L0-L3).
    final wide = _wideLightShow;
    if (wide != null ||
        (_unifiedBrightness.enabled && audio.unifiedState != null)) {
      final thermal = ThermalGuardLevel.fromThermalState(
        _brandRuntime?.thermalState ?? ThermalState.nominal,
      );
      var osTarget = thermal.osBrightnessCap * _deviceBrightnessFactor;
      if (wide != null) {
        // The paint dims first; the other way round is a flash.
        if (!_wideLed) return;
        // A low battery still dims the panel; the show log gets what is seen.
        if (nowMs - _lastBrightnessUpdateMs >= 100) {
          _lastBrightnessUpdateMs = nowMs;
          _easeMaxBrightnessCap();
        }
        osTarget = min(osTarget, _maxBrightness);
        _lastWrittenBrightness = _smoothBrightness;
        BetaTelemetryService.onVisualBrightness(_smoothBrightness);
      }
      osTarget = osTarget.clamp(0.15, 1.0);
      if ((osTarget - _lastUnifiedOsCap).abs() > 0.01) {
        _lastUnifiedOsCap = osTarget;
        try {
          ScreenBrightness().setApplicationScreenBrightness(osTarget);
        } catch (_) {}
      }
      return;
    }
    // issue-148: one brightness for every screen effect, from the shared
    // state. The level is already smooth and charged to the flash budget, so
    // `brt_max_step` does not apply on top.
    final show = _show;
    if (show != null) {
      if (nowMs - _lastBrightnessUpdateMs < 100) return;
      _lastBrightnessUpdateMs = nowMs;
      _easeMaxBrightnessCap();
      _smoothBrightness = _showPanelBrightness(show);
      _writeBrightness(_smoothBrightness, fast: true);
      return;
    }
    // Arm the drop boost BEFORE the throttle — the edge is a single frame and
    // must not be swallowed by the 10 Hz gate.
    if (audio.isDropEdge) _dropBoostStartMs = nowMs;
    // Throttle to every ~100 ms (10 Hz)
    if (nowMs - _lastBrightnessUpdateMs < 100) return;
    _lastBrightnessUpdateMs = nowMs;
    _easeMaxBrightnessCap();

    // Low-pass on energy: α=0.025 at 10 Hz → τ ≈ 4 seconds.
    // Brightness now tracks "is this a quiet part or a loud part?"
    // rather than pulsing on every beat.
    _brightnessEnergyAvg += (audio.energyLevel - _brightnessEnergyAvg) * 0.025;

    final (floor, ceiling) = _brightnessRange();

    if (_isSilent) {
      // True silence: dim below the normal floor, but never below the absolute
      // panel visibility floor (0.16 of cap, min 0.12) to avoid OLED display
      // appearing completely powered off in dark/monochrome palettes (Issue 47).
      final silentTarget = max(0.16 * _maxBrightness, 0.12);
      _smoothBrightness += (silentTarget - _smoothBrightness) * 0.05;
      _writeBrightness(_smoothBrightness);
      return;
    }

    final eff = _currentEffect;
    if (_brightnessBreathing.enabled && eff is SwapEffect) {
      final sinceDrop = nowMs - _dropBoostStartMs;
      final boosting = _dropBoostStartMs > 0 && sinceDrop < 3500;
      var effCeiling = ceiling;
      if (boosting) {
        final boost = 0.18 * (1.0 - sinceDrop / 3500.0) * _maxBrightness;
        effCeiling = min(ceiling + boost, 0.95 * _maxBrightness);
      }

      final lastSwapMs = eff.lastColorSwapMs;
      if (lastSwapMs > 0 && lastSwapMs != _lastBreathingSwapMs) {
        _lastBreathingSwapMs = lastSwapMs;
        _brightnessBreathing.onColorSwap(
          nowMs: lastSwapMs.toDouble(),
          bpm: audio.bpm,
          energy: _brightnessEnergyAvg,
          floor: floor,
          ceiling: effCeiling,
          isBoosting: boosting,
        );
      }
      final target = _brightnessBreathing.targetBrightness(
        nowMs: nowMs.toDouble(),
        floor: floor,
        ceiling: effCeiling,
      );
      _smoothBrightness = max(floor, target * eff.calmBrightnessScale)
          .clamp(floor, effCeiling);
      _writeBrightness(_smoothBrightness);
      return;
    }

    if (_brtEnv && eff is SwapEffect) {
      final dt = _brtEnvLastMs > 0
          ? (nowMs - _brtEnvLastMs).clamp(10, 1000).toDouble()
          : 100.0;
      _brtEnvLastMs = nowMs;

      // Drop headroom: lift the ceiling during drop burst (+18% of cap, 3.5s fade).
      final sinceDrop = nowMs - _dropBoostStartMs;
      final boosting = _dropBoostStartMs > 0 && sinceDrop < 3500;
      var effCeiling = ceiling;
      if (boosting) {
        final boost = 0.18 * (1.0 - sinceDrop / 3500.0) * _maxBrightness;
        effCeiling = min(ceiling + boost, 0.95 * _maxBrightness);
      }

      final baseTarget = brtEnvTarget(
        intensity: eff.sectionLevel.intensity,
        presence: eff.beatPresence,
        floor: floor,
        ceiling: effCeiling,
      );

      // Dynamic loudness/tempo envelope:
      // Allow quiet breakdowns/pre-drop builds to dip darker toward floor (contrast).
      final i = ((eff.sectionLevel.intensity - 0.2) / 0.6).clamp(0.0, 1.0);
      final envFactor =
          (0.6 * i + 0.4 * eff.beatPresence.clamp(0.0, 1.0)).clamp(0.0, 1.0);
      final dynamicTarget =
          floor + (baseTarget - floor) * (0.35 + 0.65 * envFactor);

      // On drop hit (boosting): punch up toward boosted ceiling
      final target = boosting
          ? max(
              dynamicTarget,
              effCeiling * (0.85 + 0.15 * (1.0 - sinceDrop / 3500.0)),
            )
          : dynamicTarget;

      // evidence_gate C/D: no beat heard ⇒ a dimmer target, never under the
      // floor. In D this is the ONLY thing still moving.
      final calmed = max(floor, target * eff.calmBrightnessScale);
      final effectiveDt =
          (boosting && target > _smoothBrightness) ? dt * 3.0 : dt;
      _smoothBrightness = brtEnvStep(
        _smoothBrightness,
        calmed,
        effectiveDt,
      ).clamp(floor, effCeiling);
      _writeBrightness(_smoothBrightness);
      return;
    }

    // issue-134 `pe_clean_rings`: one fixed panel level while music plays —
    // the rings' colour must not drift with loudness (silence still dims,
    // above).
    if (eff is PulseEffectV2 && eff.cleanActive) {
      final dt = _brtEnvLastMs > 0
          ? (nowMs - _brtEnvLastMs).clamp(10, 1000).toDouble()
          : 100.0;
      _brtEnvLastMs = nowMs;
      _smoothBrightness = brtEnvStep(_smoothBrightness, ceiling, dt)
          .clamp(floor, ceiling);
      _writeBrightness(_smoothBrightness);
      return;
    }
    if (_brtEnv && eff is! SwapEffect && conductorBrightnessEnv != null) {
      final dt = _brtEnvLastMs > 0
          ? (nowMs - _brtEnvLastMs).clamp(10, 1000).toDouble()
          : 100.0;
      _brtEnvLastMs = nowMs;
      final target = (floor + conductorBrightnessEnv * (ceiling - floor))
          .clamp(floor, ceiling);
      _smoothBrightness = brtEnvStep(_smoothBrightness, target, dt)
          .clamp(floor, ceiling);
      _writeBrightness(_smoothBrightness);
      return;
    }

    // Drop headroom: a short ceiling boost (+12 % of cap, 4 s linear fade)
    // armed on the drop edge. The 4 s energy LPF is too slow to light the
    // drop itself; perceived impact comes from CONTRAST against the average
    // level, so we lift the ceiling briefly and attack toward it faster.
    final sinceDrop = nowMs - _dropBoostStartMs;
    final boosting = _dropBoostStartMs > 0 && sinceDrop < 4000;
    var effCeiling = ceiling;
    if (boosting) {
      final boost = 0.12 * (1 - sinceDrop / 4000.0) * _maxBrightness;
      effCeiling = min(ceiling + boost, 0.9 * _maxBrightness);
    }

    final target = (floor + _brightnessEnergyAvg * (effCeiling - floor)).clamp(
      floor,
      effCeiling,
    );

    // Slow uniform smoothing (τ ≈ 2 s) normally; faster attack while the
    // drop boost is live so the lift lands within the boost window.
    // §18.1-a: in stepped mode the level decides, and between levels NOTHING
    // happens. The continuous smoothing below is the A arm and stays exactly as
    // it was — `brt_stepped` chooses which of the two produces the value.
    final stepTarget = _brightnessSteps.target(
      nowMs: nowMs,
      level01: _brightnessEnergyAvg,
      floor: floor,
      ceiling: effCeiling,
    );
    if (stepTarget != null) {
      _smoothBrightness = stepTarget.clamp(floor, effCeiling);
      _writeBrightness(_smoothBrightness);
      return;
    }

    final alpha = boosting && target > _smoothBrightness ? 0.25 : 0.05;
    _smoothBrightness += (target - _smoothBrightness) * alpha;
    _smoothBrightness = _smoothBrightness.clamp(floor, effCeiling);
    _writeBrightness(_smoothBrightness);
  }

  /// Release the app-level brightness override when leaving the visualizer.
  ///
  /// Must always RESET (not re-set the captured value): on Samsung, holding any
  /// application brightness override keeps the system brightness slider locked
  /// ("controlled by app") even after the show ends. Resetting returns full
  /// control to the OS / the user's own brightness setting.
  Future<void> _restoreBrightness() async {
    try {
      await ScreenBrightness.instance.resetApplicationScreenBrightness();
    } catch (_) {
      // Best-effort restore
    }
  }

  /// Client: forget everything measured against the previous host timeline —
  /// clock offset (both estimators), the installed grid, the swap-index seed
  /// and the sequence high-water mark. Called on host change (joinAck from a
  /// new source), host restart (sequence reset) and reconnect after a
  /// heartbeat timeout. Without it a new host's grid is read through the old
  /// host's clock offset for up to the 4 s ClockSync window and its swap
  /// indices are held behind the old host's high-water index. The next
  /// syncTick re-installs everything on the same packet (one-way sample +
  /// grid + seed), so the cost is at most one packet of reactive fallback.
  void _resetHostTimeline() {
    _timeSync.reset();
    _timeSyncPingsSent = 0; // re-arm the join burst for the new timeline
    _clockSync.reset();
    _clientSwapScheduler.reset();
    _gridSeedIndex = -1;
    _gridSeedEpoch = -1;
    _lastGridUpdateMs = 0;
    _lastReceivedSequence = 0;
    _syncHostShcBeat = false;
    _syncHostHold = false;
    _syncHostBeatIdx = null;
    _syncHostAccent = null;
    _syncHostSection = null;
    _syncHostAccentMask = 0;
    _syncHostTorchOn = false;
    _syncHostTorchValid = false;
  }

  /// Reset the heartbeat timeout timer (called when any packet from host is received).
  void _resetHeartbeatTimeout() {
    _lastPacketReceivedMs = DateTime.now().millisecondsSinceEpoch;
    _heartbeatTimeoutTimer?.cancel();
    _connectionLostTimer?.cancel();
    if (_isConnectionLost && mounted && !_isDisposed) {
      // Reconnected after >= _heartbeatTimeout of silence: the host may have
      // restarted or been replaced meanwhile — start its timeline fresh.
      _resetHostTimeline();
      _packetLossCount = 0;
      _autoRejoinTimer?.cancel();
      _autoRejoinDelayMs = _autoRejoinBaseDelayMs;
      setState(() {
        _isConnectionLost = false;
        _isHostGone = false;
      });
      _sessionEventLogger.logConnectionEvent('connected', detail: 'reconnect');
    }
    _heartbeatTimeoutTimer = Timer(_heartbeatTimeout, () {
      if (mounted && !_isDisposed) {
        setState(() => _isConnectionLost = true);
        _guestLightOff();
        _sessionEventLogger.logConnectionEvent(
          'disconnected',
          detail: 'heartbeat_timeout',
        );
        _scheduleAutoRejoin();
        _connectionLostTimer = Timer(_hostGoneTimeout, () {
          if (mounted && !_isDisposed) {
            setState(() => _isHostGone = true);
            _sessionEventLogger.logConnectionEvent('host_gone');
          }
        });
      }
    });
  }

  /// A Flash guest's light changes only on the host's packets, so a host that
  /// vanished, or left the show, while it was on would leave it on.
  void _guestLightOff() {
    final effect = _currentEffect;
    if (effect is! FlashEffect) return;
    // Through the effect too, on the clock its host state runs on: the light
    // that comes back with the host then keeps the gap to this change.
    if (_feTorchSync && _syncHostTorchValid && !effect.punchActive) {
      effect.applyExternalTorchState(
        false,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    _syncHostTorchOn = false;
    _calmTorch.forceOff(SessionClock.nowMs);
    TorchService.off();
  }

  bool get _mayRejoin =>
      mounted &&
      !_isDisposed &&
      !_exiting &&
      !_isBackgrounded &&
      _isConnectionLost &&
      !(_isHostGone && _guestPhase == 2);

  /// Silent reconnect loop for clients. Retries the join handshake with
  /// exponential backoff while the connection-lost overlay is up. Stops as
  /// soon as any host packet arrives (_resetHeartbeatTimeout cancels the
  /// timer), when a host that ended its show is gone, or on the way out.
  void _scheduleAutoRejoin() {
    if (widget.role != VisualizerRole.client) return;
    _autoRejoinTimer?.cancel();
    _autoRejoinTimer = Timer(
      Duration(milliseconds: _autoRejoinDelayMs),
      () async {
        // Also once the host counts as gone: that page offers only Exit, and a
        // host back after a phone call would never see this guest again.
        if (!_mayRejoin) return;
        _autoRejoinDelayMs = (_autoRejoinDelayMs * 2).clamp(
          _autoRejoinBaseDelayMs,
          _autoRejoinMaxDelayMs,
        );
        try {
          await _rejoinGroup();
        } catch (e) {
          _sessionEventLogger.logError('udp_rejoin', e.toString());
        }
        if (_mayRejoin) _scheduleAutoRejoin();
      },
    );
  }

  /// Actively rejoin the host's group (called from the Reconnect button).
  /// Restarts the UDP transport, then sends a JOIN_REQUEST so the host
  /// responds with JOIN_ACK — which in turn calls _resetHeartbeatTimeout()
  /// and clears the "Host disconnected" overlay automatically.
  Future<void> _rejoinGroup() async {
    final session = widget.session;
    if (session == null) return;
    await _startAudio(); // Restarts UDP transport (Fix 1 ensures client transport is re-wired)
    // Left meanwhile: a request now would put a guest who is gone back in.
    if (_isDisposed || _exiting || _isBackgrounded) return;
    _groupRepo.sendRejoinRequest(session.eventCode, pin: session.lockPin);
    // JOIN_ACK arrives in _onUdpPacket → _resetHeartbeatTimeout() → clears overlay
  }

  /// Determine why the visualizer is not reacting to sound (if at all).
  /// Synchronous so it can be called from build(). Permission state is
  /// inferred from [_hasPermissionError] (set by the async check in
  /// [_startAudio]); other states fall back to backend / silence flags.
  ///
  /// Group clients receive audio over UDP from the host, so silence on the
  /// client is irrelevant — only the host's mic state matters there.
  AudioStatusKind _diagnoseAudioStatus(bool isUsingFallback) {
    final AudioStatusKind result;
    if (widget.role == VisualizerRole.client) {
      result = AudioStatusKind.ok;
    } else if (_hasPermissionError) {
      result = AudioStatusKind.permissionDenied;
    } else if (_audioBackendFailed && !_backendBannerDismissedForSession) {
      result = AudioStatusKind.backendFailed;
    } else if (_isSilent &&
        !_isConnectionLost &&
        !isUsingFallback &&
        !_silenceDismissedForSession) {
      result = AudioStatusKind.silent;
    } else {
      result = AudioStatusKind.ok;
    }

    // Log transitions only (build() runs every frame; firing per-frame would
    // spam telemetry and drag perf). Skip 'ok' to keep volume sensible — we
    // only care about *problem* surfaces in field data.
    if (result != _lastReportedAudioStatus) {
      _lastReportedAudioStatus = result;
      if (result != AudioStatusKind.ok) {
        Analytics.audioStatusShown(_audioStatusName(result));
      }
    }
    return result;
  }

  static String _audioStatusName(AudioStatusKind k) {
    switch (k) {
      case AudioStatusKind.ok:
        return 'ok';
      case AudioStatusKind.silent:
        return 'silent';
      case AudioStatusKind.backendFailed:
        return 'backend_failed';
      case AudioStatusKind.permissionDenied:
        return 'permission_denied';
      case AudioStatusKind.permissionPermanentlyDenied:
        return 'permission_permanently_denied';
    }
  }

  /// issue-106: start the guest's own mic for the acoustic-lag measurement.
  /// Asks for the mic only here (guests join without it). The analyzer is not
  /// fed ([AudioReactiveController.featuresOnly]); simulated fallback audio is
  /// never measured.
  Future<void> _startLagCapture() async {
    if (_lagSub != null || _lagStarting || _isDisposed || _isBackgrounded) {
      return;
    }
    _lagStarting = true;
    try {
      final bool ok;
      if (_lagPermAsked) {
        ok = (await PermissionsService.micStatus()).isGranted;
      } else {
        _lagPermAsked = true;
        ok = await PermissionsService.ensureMic(
          context: mounted ? context : null,
        );
      }
      if (!ok || _isDisposed || _isBackgrounded) return;
      _audioController.featuresOnly = true;
      _lagOwnsFeaturesOnly = true;
      await _audioController.start();
      // Left or backgrounded while capture was coming up: the dispose/pause
      // stop() ran before start() finished, so release the mic here.
      if (_isDisposed || _isBackgrounded || _audioController.isUsingFallback) {
        await _audioController.stop();
        if (_isDisposed) _releaseFeaturesOnly();
        return;
      }
      _lagSub = _audioController.featuresStream.listen((f) {
        // Simulated fallback audio (native failure mid-show) is never measured.
        if (_audioController.isUsingFallback) return;
        final cap = _audioController.lastCaptureLatencyMs;
        if (cap > 0) _lagCapLatMs = cap;
        final t = f.timestamp;
        _acousticLag.onFrame(
          localMs: t,
          hostMs: _hostClockReady ? _hostClockTime(t) : null,
          onset: f.onset,
        );
      });
    } catch (e) {
      AppLogger.w('Visualizer', 'alag mic start failed: $e');
    } finally {
      _lagStarting = false;
    }
  }

  void _releaseFeaturesOnly() {
    if (_lagOwnsFeaturesOnly) {
      _audioController.featuresOnly = false;
      _lagOwnsFeaturesOnly = false;
    }
  }

  /// Start audio capture.
  /// Permission is expected to be granted before navigating here.
  Future<void> _startAudio() async {
    // Nothing may open the mic while the app is in the background; resume does.
    if (_isBackgrounded || _isDisposed) return;
    _fallbackRetry?.cancel();
    if (widget.role != VisualizerRole.client) {
      _audioController.featuresOnly = false;
      // Double-check permission (edge case: revoked while app was backgrounded)
      final status = await Permission.microphone.status;
      if (!status.isGranted) {
        if (mounted && !_isDisposed) setState(() => _hasPermissionError = true);
        return;
      }

      try {
        // Cancel any stale subscription before (re)starting — prevents duplicates on resume.
        await _analyzedSubscription?.cancel();
        _analyzedSubscription = null;
        await _audioController.start();
        // The app or the show was left while the mic was still starting.
        if (_isBackgrounded || _isDisposed) {
          await _audioController.stop();
          return;
        }
        // start() succeeded — but the controller might still have fallen back
        // to simulated audio internally (non-permission native error). Surface
        // that so the diagnostic banner can show "mic unavailable".
        if (mounted && !_isDisposed) {
          setState(
            () => _audioBackendFailed = _audioController.isUsingFallback,
          );
        }
        // One-shot audio_config event so the report/timeline knows exactly what
        // capture pipeline was in effect for this session (fallback vs native,
        // requested buffer, etc.). Fired once per session, not per resume.
        if (!_audioConfigLogged && _sessionEventLogger.isStarted) {
          _audioConfigLogged = true;
          // Concrete capture source (far-field A/B 2026-08-05): "unprocessed"
          // vs "voice_recognition" etc. — without it the native_mic_src arms
          // are indistinguishable in telemetry. Falls back to 'native'.
          final micSrc = _audioController.isUsingFallback
              ? 'fallback'
              : (await _audioController.micSourceLabel() ?? 'native');
          _sessionEventLogger.logAudioConfig(
            sampleRate: 48000,
            bufferSize: _audioController.currentProfile.preferredBufferSize,
            format: 'pcm16',
            source: micSrc,
          );
        }
        // Two overlapping starts (pause and resume mid-start) end up here
        // together: never leave a second listener behind.
        _analyzedSubscription?.cancel().ignore();
        _analyzedSubscription = _audioController.analyzedStream.listen(
          _onAnalyzedData,
          onError: (_) {},
          cancelOnError: false,
        );
        _resetWatchdog();
      } catch (e) {
        if (_isDisposed) return;
        final errorMsg = e.toString().toLowerCase();
        if (errorMsg.contains('permission') || errorMsg.contains('denied')) {
          if (mounted && !_isDisposed) {
            setState(() => _hasPermissionError = true);
          }
        } else {
          // Non-permission errors: controller already fell back to demo mode.
          // Flag so the banner can explain the situation to the user.
          if (mounted && !_isDisposed) {
            setState(() => _audioBackendFailed = true);
          }
        }
        _analyzedSubscription ??= _audioController.analyzedStream.listen(
          _onAnalyzedData,
          onError: (_) {},
          cancelOnError: false,
        );
        _resetWatchdog();
      }
    } else {
      // Client mode: restart UDP transport + re-feed the merged stream.
      // The UDP isolate is killed on app pause; startClient() reopens the socket,
      // but GroupRepository's internal _udpMergeSubscription also needs re-wiring
      // so new packets actually flow into _groupRepo.packets (the merged stream).
      // Without restartClientTransport(), sync ticks never arrive after resume.
      await _groupRepo.restartClientTransport();
      // Cancel stale subscription first, then re-subscribe to the now-live stream.
      await _udpSubscription?.cancel();
      _udpSubscription = _groupRepo.packets.listen(_onUdpPacket);
      if (_acousticLag.enabled) unawaited(_startLagCapture());
    }

    // Host mode: restart UDP transport if it was stopped (e.g. app backgrounded).
    // NAN transport lives in native layer and survives background, but the Dart
    // UDP isolate is killed on pause — restart it so heartbeats and UDP sync resume.
    if (widget.role == VisualizerRole.host && !_udpTransport.isRunning) {
      try {
        await _groupRepo.restartHostTransport();
      } catch (e) {
        _sessionEventLogger.logError('udp_host_restart', e.toString());
      }
    }
  }

  /// Fire-and-forget mid-session flush triggered by app pause / background.
  /// Guarded by `telemetry_pause_flush` remote_config flag (default true).
  /// Any error is swallowed — the OS may kill us before the RPC completes and
  /// we must not throw out of a lifecycle callback.
  void _flushOnPause() {
    if (!_sessionEventLogger.isStarted || _supabaseSessionId.isEmpty) return;
    // Read the cached flag synchronously; SharedPreferences is already
    // initialized by the time the visualizer is on-screen.
    bool enabled = true;
    try {
      final raw =
          ref
              .read(sharedPreferencesProvider)
              .getString('remote_config_cache') ??
          '';
      if (raw.isNotEmpty) {
        final cfg = dart_convert.jsonDecode(raw) as Map<String, dynamic>;
        enabled = cfg['telemetry_pause_flush']?.toString() != 'false';
      }
    } catch (_) {
      /* fail open */
    }
    if (!enabled) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // The logger's clock, not the wall clock: startMs is on SessionClock (issue-94).
    final durationS = (_sessionEventLogger.elapsedMs / 1000).round();
    // Event log + members/venue snapshot (does not set ended_at → dashboard
    // still shows the session as LIVE until finish/exit).
    unawaited(() async {
      try {
        await SupabaseService.patchAppSessionProgress(
          sessionId: _supabaseSessionId,
          durationS: durationS,
          peakMembers: _analyticsPeakDeviceCount,
          venueProfile: _capturedVenueProfile,
          hasNativeDsp: _hasNativeDsp,
          events: _sessionEventLogger.currentEvents,
        );
      } catch (_) {
        /* outbox will retry on next launch */
      }
    }());
    // DSP window snapshots + beat events — separate call so a slow one doesn't
    // block the other. Heavy-tier gate lives inside flushMidSession.
    unawaited(() async {
      try {
        await BetaTelemetryService.flushMidSession(_supabaseSessionId);
      } catch (_) {
        /* outbox will retry */
      }
    }());
    _lastEventFlushMs = nowMs;
    _lastBetaFlushMs = nowMs;
  }

  /// Checkpoint a partial session report to app_sessions.report on the 5-min
  /// beta-flush cadence. Long sessions that never reach a clean exit (app
  /// killed, battery died — e.g. 64 min and 160 min sessions with report=null
  /// in 2026-07 telemetry) keep an analyzable report this way. Marked
  /// `"partial": true`; the final report on clean exit overwrites it.
  void _uploadPartialReport() {
    if (!_sessionEventLogger.isStarted || _supabaseSessionId.isEmpty) return;
    try {
      // The logger's clock, not the wall clock: startMs is on SessionClock (issue-94).
      final durationS = (_sessionEventLogger.elapsedMs / 1000).round();
      final snapshotsV = BetaTelemetryService.snapshotCopy();
      final beatEventsV = BetaTelemetryService.beatEventsCopy();
      final sessionEventsV = _sessionEventLogger.currentEvents;
      final durationSV = durationS;
      final appVersionV = AppInfo.version;
      final roleV = widget.role.name;
      final venueProfileV = _capturedVenueProfile;
      final batteryStartV = BetaTelemetryService.batteryStart;
      final batteryEndV = BetaTelemetryService.batteryEnd;
      final thermalPeakV = BetaTelemetryService.thermalPeak;
      final lowPowerSeenV = BetaTelemetryService.lowPowerSeen;
      final isChargingSeenV = BetaTelemetryService.isChargingSeen;
      final pluggedTypeV = BetaTelemetryService.pluggedType;
      final batteryCurrentAvgMaV = BetaTelemetryService.batteryCurrentAvgMa;
      final batteryTempStartCV = BetaTelemetryService.batteryTempStartC;
      final batteryTempPeakCV = BetaTelemetryService.batteryTempPeakC;
      final batteryVoltageMvV = BetaTelemetryService.batteryVoltageMv;
      final batteryChargeStartMahV = BetaTelemetryService.batteryChargeStartMah;
      final batteryChargeEndMahV = BetaTelemetryService.batteryChargeEndMah;
      final batteryCapacityMahV = BetaTelemetryService.batteryCapacityMah;
      final remoteConfigV = _remoteConfig;
      final appHealthV = AppHealthDiagnostics.instance.toJson();
      // issue-135 `tel_offload_enabled`: the report walks every snapshot and
      // beat of the session; off the UI isolate it cannot drop frames. The
      // inputs are copies, so the isolate sees a frozen view. SessionReport
      // reads four DspParams (the OSF gate), which a fresh isolate holds at
      // their defaults — they are carried over explicitly.
      final relK = DspParams.srOsfGateRelK.value;
      final gLo = DspParams.srOsfGateLo.value;
      final gMid = DspParams.srOsfGateMid.value;
      final gHi = DspParams.srOsfGateHi.value;
      Map<String, dynamic> build() => SessionReport.compute(
          snapshots: snapshotsV,
          beatEvents: beatEventsV,
          sessionEvents: sessionEventsV,
          durationS: durationSV,
          appVersion: appVersionV,
          role: roleV,
          venueProfile: venueProfileV,
          batteryStart: batteryStartV,
          batteryEnd: batteryEndV,
          thermalPeak: thermalPeakV,
          lowPowerSeen: lowPowerSeenV,
          isChargingSeen: isChargingSeenV,
          pluggedType: pluggedTypeV,
          batteryCurrentAvgMa: batteryCurrentAvgMaV,
          batteryTempStartC: batteryTempStartCV,
          batteryTempPeakC: batteryTempPeakCV,
          batteryVoltageMv: batteryVoltageMvV,
          batteryChargeStartMah: batteryChargeStartMahV,
          batteryChargeEndMah: batteryChargeEndMahV,
          batteryCapacityMah: batteryCapacityMahV,
          remoteConfig: remoteConfigV,
          appHealth: appHealthV,
        ).data;
      final offload = _telOffload;
      final sessionId = _supabaseSessionId;
      final peak = _analyticsPeakDeviceCount;
      final venue = _capturedVenueProfile;
      final nativeDsp = _hasNativeDsp;
      unawaited(() async {
        try {
          Map<String, dynamic>? reportData;
          if (offload) {
            try {
              reportData = await Isolate.run(() {
                DspParams.srOsfGateRelK.setOverride(relK);
                DspParams.srOsfGateLo.setOverride(gLo);
                DspParams.srOsfGateMid.setOverride(gMid);
                DspParams.srOsfGateHi.setOverride(gHi);
                return build();
              });
            } catch (e) {
              // Unsendable input or no isolate: the old, on-thread path.
              AppLogger.w('Telemetry', 'partial report off-isolate failed: $e');
            }
          }
          reportData ??= build();
          final data = Map<String, dynamic>.from(reportData)..['partial'] = true;
          await SupabaseService.patchAppSessionProgress(
            sessionId: sessionId,
            durationS: durationSV,
            peakMembers: peak,
            venueProfile: venue,
            hasNativeDsp: nativeDsp,
            report: data,
          );
        } catch (_) {
          /* checkpoint must never break the audio path */
        }
      }());
    } catch (_) {
      /* checkpoint must never break the audio path */
    }
  }

  /// Release cached (non-active) effect instances when the OS signals memory pressure.
  /// Each effect holds pre-allocated signal/FFT buffers; releasing idle ones
  /// frees 10–50 MB depending on which styles were visited during the session.
  /// The currently rendering effect is left intact to avoid visual interruption.
  @override
  void didHaveMemoryPressure() {
    _effectCache.removeWhere((style, effect) {
      if (style == _currentStyle) return false; // keep active effect
      effect.reset();
      effect.dispose();
      return true;
    });
    // Force schema recheck so the next cache miss recreates cleanly
    _effectCacheSchemaApplied = 0;
  }

  bool _isBackgrounded = false;
  int? _lastFrameMs;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      // Transient system overlays (notification shade, permission sheet, Face ID,
      // incoming call banner) fire inactive without backgrounding — keep rendering
      // and connection alive, cancel holds, and write a fast session checkpoint.
      _cancelHold();
      _flushOnPause();
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_isBackgrounded) return;
      _isBackgrounded = true;
      _lastFrameMs = null;
      _cancelHold();
      Analytics.appBackgrounded(wasInGroup: widget.role != VisualizerRole.solo);
      _calmTorch.forceOff(SessionClock.nowMs);
      TorchService.off();
      // Fire-and-forget checkpoint before the OS potentially kills us: swipe-away
      // from the recents tray triggers paused with no further callbacks. Without
      // this, everything since the last mid-session flush (up to ~2 min of events
      // + up to 5 min of dsp windows) is lost. Guarded by remote_config so we can
      // switch it off from the fleet if it turns out to be too chatty.
      _flushOnPause();
      // issue-23: no click (and no idle audio track) while backgrounded.
      unawaited(_stopBeatClick());
      // Freeze the render ticker while backgrounded — no point driving the
      // CustomPainter when the surface is not visible. Restarted on resume.
      if (_renderTicker.isActive) _renderTicker.stop();
      _analyzedSubscription?.cancel();
      _analyzedSubscription = null;
      _lagSub?.cancel();
      _lagSub = null;
      _audioWatchdog?.cancel();
      _fallbackRetry?.cancel();
      _audioController.stop();
      _brightnessRecheckTimer?.cancel();
      // Cancel heartbeat timeout — backgrounding is not a connection failure
      _heartbeatTimeoutTimer?.cancel();
      _autoRejoinTimer?.cancel();
      if (widget.role == VisualizerRole.host ||
          widget.role == VisualizerRole.client) {
        _udpTransport.stop();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_nativeBarsHide) {
        unawaited(_deviceStateChannel.setShowBarsHidden(true));
      }
      if (!_isBackgrounded) {
        // A call can take the mic without the app ever being backgrounded.
        if (widget.role != VisualizerRole.client &&
            _audioController.isUsingFallback) {
          _startAudio();
        }
        return;
      }
      _isBackgrounded = false;
      _hasPermissionError = false;
      _audioBackendFailed = false;
      _backendBannerDismissedForSession = false;
      _silenceDetector.reset();
      _silenceDismissedForSession = false;
      // Audio was intentionally stopped on background — give the foreground
      // session a fresh watchdog restart budget instead of carrying over
      // counts that could otherwise trip the "giving up" banner immediately.
      _watchdogRestartCount = 0;
      _stableAudioFrames = 0;
      // Resume rendering — reset frame timing so the first frame after resume
      // doesn't report a multi-second gap.
      if (!_isDisposed && !_renderTicker.isActive) {
        _lastTickerTimestampUs = 0;
        _lastRepaintUs = 0;
        _renderTicker.start();
      }
      _setupBrightness();
      unawaited(_applySyncFlags());
      // Android may reset the display mode when the surface is recreated on
      // resume — re-request high-refresh so the brand's complementary pair keeps
      // rendering at full rate.
      _setupHighRefreshAndBrand();
      if (!_sessionStartHeldForIntro) _startAudio();
      // Restore heartbeat state accurately based on time since last packet.
      // If the host went away while we were backgrounded, show disconnected.
      // If we were only backgrounded briefly, restore normal sync state.
      if (widget.role == VisualizerRole.client) {
        final elapsed =
            DateTime.now().millisecondsSinceEpoch - _lastPacketReceivedMs;
        if (_lastPacketReceivedMs > 0 &&
            elapsed > _heartbeatTimeout.inMilliseconds &&
            mounted &&
            !_isDisposed) {
          // However long this phone slept says nothing about the host: look for
          // it for the full time before calling it gone.
          setState(() {
            _isConnectionLost = true;
            _isHostGone = false;
          });
          _connectionLostTimer?.cancel();
          _connectionLostTimer = Timer(_hostGoneTimeout, () {
            if (mounted && !_isDisposed) setState(() => _isHostGone = true);
          });
          _autoRejoinDelayMs = _autoRejoinBaseDelayMs;
          _scheduleAutoRejoin();
        } else {
          if (_isConnectionLost && mounted && !_isDisposed) {
            setState(() {
              _isConnectionLost = false;
              _isHostGone = false;
            });
          }
          _resetHeartbeatTimeout();
        }
      }
    }
  }

  void _enterFullscreen() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // Android 16 ignores immersiveSticky for apps targeting API 36: hide the
    // bars natively too (issue-105). No-op elsewhere. Kill: ui_native_bars=0.
    if (_nativeBarsHide) unawaited(_deviceStateChannel.setShowBarsHidden(true));
    // Keep portrait only — orientation is locked app-wide
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  /// Closes the session: fires PostHog events, writes ended_at + DSP batch
  /// to Supabase. Idempotent (guarded by [_sessionClosed], set before the first
  /// await) — safe to call fire-and-forget from both _exitVisualizer() (so the
  /// pop is never blocked on the upload) and dispose() (fallback when the user
  /// kills the app without the normal exit flow).
  Future<void> _closeSession() async {
    if (_sessionClosed) return;
    _sessionClosed = true;
    _sessionMaxTimer?.cancel();
    _sessionWarnTimer?.cancel();

    final durationS = DateTime.now()
        .difference(_analyticsSessionStart)
        .inSeconds;

    if (widget.role != VisualizerRole.solo &&
        _analyticsGroupSyncStart != null) {
      Analytics.groupSyncEnded(peakDeviceCount: _analyticsPeakGroupDeviceCount);
    }
    final endColors = resolveColors(_appState.settings);
    Analytics.sessionEnded(
      durationMinutes: durationS / 60.0,
      peakDeviceCount: _analyticsPeakDeviceCount,
      effect: _analyticsLastStyle?.name ?? 'unknown',
      paletteColors: endColors.map(colorToHex).join(','),
      stylesUsed: _analyticsStylesUsed.toList(),
      role: widget.role.name,
    );
    Analytics.endSession();

    // Use the profile captured at calibration time — by this point stop() has
    // already reset the analyzer so isCalibrated is always false here.
    final venueProfile = _capturedVenueProfile;

    // Collect session event timeline. Emit the swap-quality blob first so it is
    // captured inside finish()'s snapshot (no-op unless swq_enabled).
    if (_sessionEventLogger.isStarted) {
      _sessionEventLogger.logSwapQuality(_swapQuality.toTelemetry());
      // The quality profile is a confounder for every cadence metric in this
      // session: a downgrade changes featureHz and the buffer size, so the same
      // phone in two profiles is two pipelines. Recorded, not acted on.
      _sessionEventLogger.logQualityProfile(
        profile: _audioController.currentProfile.name,
        downgrades: _audioController.profileDowngrades,
      );
    }
    _showLog?.marker('end', _displayStats());
    unawaited(_flushShowLog(ended: true));
    _showLog = null;
    String? deviceGrade;
    try {
      deviceGrade = ref
          .read(sharedPreferencesProvider)
          .getString('device_grade');
    } catch (_) {
      deviceGrade = null;
    }
    // Only when it runs: an await here would move finish() out of this
    // method's synchronous head (dispose() relies on that, see below).
    if (_beatClick.running) await _stopBeatClick();
    if (_syncTel.active &&
        widget.role != VisualizerRole.solo &&
        _sessionEventLogger.isStarted) {
      _sessionEventLogger.logSyncSummary({
        ..._syncTel.summary(
          toneHz: _clickToneHz,
          txTicks: widget.role == VisualizerRole.host
              ? _groupRepo.txTicks
              : null,
        ),
        // issue-100: final room state — hosting finishes unawaited and BLE /
        // NAN can come up after the first sync_ctx was written.
        'room': _groupRepo.roomStatus.toMap(
          host: widget.role == VisualizerRole.host,
        ),
      });
    }
    if (widget.role == VisualizerRole.client &&
        _acousticLag.enabled &&
        _sessionEventLogger.isStarted) {
      _sessionEventLogger.logAcousticLag({
        ..._acousticLag.summary(),
        'alag_clk': _timeSync.ready ? 'ts2' : 'oneway',
        'alag_rtt': double.parse(
          (_timeSync.ready ? _timeSync.rttMs : _clockSync.rttMs)
              .toStringAsFixed(1),
        ),
        'cap_lat': double.parse(_lagCapLatMs.toStringAsFixed(1)),
      });
    }
    if (TorchService.hasSessionActivity && _sessionEventLogger.isStarted) {
      final torchSum = await TorchService.collectSessionSummary(
        sessionDurationMs: durationS * 1000,
        levelSteps: _torchLevelSteps,
      );
      _sessionEventLogger.logTorchSummary(torchSum);
    }
    final sessionEvents = _sessionEventLogger.isStarted
        ? _sessionEventLogger.finish()
        : null;

    // Compute frame rendering performance (p95 frame time and drop rate at 30fps).
    double? frameP95Ms;
    double? frameDropPct;
    if (_frameSpansMs.length > 30) {
      final sorted = List.of(_frameSpansMs)..sort();
      final idx = (sorted.length * 0.95).floor().clamp(0, sorted.length - 1);
      frameP95Ms = double.parse(sorted[idx].toStringAsFixed(1));
      final drops = sorted.where((t) => t > 33.3).length;
      frameDropPct = double.parse(
        ((drops / sorted.length) * 100).toStringAsFixed(1),
      );
    }

    // Device identity for the v3 report (model / manufacturer / os / api).
    // Cached in SharedPreferences by DeviceChecker — swallow errors so a
    // corrupted prefs entry can never block session close.
    Map<String, String>? deviceIdentity;
    try {
      deviceIdentity = await DeviceChecker.loadDeviceIdentity();
    } catch (_) {
      deviceIdentity = null;
    }

    final snapshots = BetaTelemetryService.snapshotCopy();
    final beatEvents = BetaTelemetryService.beatEventsCopy();

    // Two-phase build: compute() derives `score` from beat+lock quality; the
    // tier decision needs that score; the tier decision is then embedded back
    // into report.tier. decideTier is idempotent so stopSession reuses it.
    final reportPre = SessionReport.compute(
      snapshots: snapshots,
      beatEvents: beatEvents,
      sessionEvents: sessionEvents,
      durationS: durationS,
      appVersion: AppInfo.version,
      role: widget.role.name,
      venueProfile: venueProfile,
    );
    final reportScore = (reportPre.data['score'] as num?)?.toInt();
    final visualPre = reportPre.data['visual'] as Map<String, dynamic>?;
    final droppedBeatsPct = (visualPre?['dropped_beats_pct'] as num?)?.toDouble();
    final findingsPre = reportPre.data['findings'] as List<dynamic>? ?? const [];
    final bpmJumpCount = findingsPre
        .whereType<Map<String, dynamic>>()
        .where((f) => f['type'] == 'bpm_jump' && f['sev'] != 'low')
        .length;
    final tierDecision = BetaTelemetryService.decideTier(
      reportScore: reportScore,
      droppedBeatsPct: droppedBeatsPct,
      bpmJumpCount: bpmJumpCount,
    );

    // Final report with all v3 context (device / power / perf / findings / tier).
    final report = SessionReport.compute(
      snapshots: snapshots,
      beatEvents: beatEvents,
      durationS: durationS,
      appVersion: AppInfo.version,
      role: widget.role.name,
      venueProfile: venueProfile,
      sessionEvents: sessionEvents,
      deviceIdentity: deviceIdentity,
      deviceGrade: deviceGrade,
      audioSampleRate: _audioConfigLogged ? 48000 : null,
      audioBufferSize: _audioConfigLogged
          ? _audioController.currentProfile.preferredBufferSize
          : null,
      audioSource: _audioConfigLogged
          ? (_audioController.isUsingFallback ? 'fallback' : 'native')
          : null,
      audioFormat: _audioConfigLogged ? 'pcm16' : null,
      batteryStart: BetaTelemetryService.batteryStart,
      batteryEnd: BetaTelemetryService.batteryEnd,
      thermalPeak: BetaTelemetryService.thermalPeak,
      lowPowerSeen: BetaTelemetryService.lowPowerSeen,
      isChargingSeen: BetaTelemetryService.isChargingSeen,
      pluggedType: BetaTelemetryService.pluggedType,
      batteryCurrentAvgMa: BetaTelemetryService.batteryCurrentAvgMa,
      batteryTempStartC: BetaTelemetryService.batteryTempStartC,
      batteryTempPeakC: BetaTelemetryService.batteryTempPeakC,
      batteryVoltageMv: BetaTelemetryService.batteryVoltageMv,
      batteryChargeStartMah: BetaTelemetryService.batteryChargeStartMah,
      batteryChargeEndMah: BetaTelemetryService.batteryChargeEndMah,
      batteryCapacityMah: BetaTelemetryService.batteryCapacityMah,
      frameP95Ms: frameP95Ms,
      frameDropPct: frameDropPct,
      tierDecision: tierDecision,
      samplePct: BetaTelemetryService.samplePct,
      remoteConfig: _remoteConfig,
      appHealth: AppHealthDiagnostics.instance.toJson(),
    );

    // Write session close + DSP batch to Supabase concurrently.
    await Future.wait([
      SupabaseService.updateAppSession(
        sessionId: _supabaseSessionId,
        durationS: durationS,
        peakMembers: _analyticsPeakDeviceCount,
        venueProfile: venueProfile,
        hasNativeDsp: _hasNativeDsp,
        events: sessionEvents,
        frameP95Ms: frameP95Ms,
        frameDropPct: frameDropPct,
        report: report.data,
        audioSampleRate: _audioConfigLogged ? 48000 : null,
        audioBufferSize: _audioConfigLogged
            ? _audioController.currentProfile.preferredBufferSize
            : null,
        audioSource: _audioConfigLogged
            ? (_audioController.isUsingFallback ? 'fallback' : 'native')
            : null,
        telemetryTier: tierDecision.tier,
        heavyReasons: tierDecision.reasons,
      ),
      BetaTelemetryService.stopSession(
        // Packet loss is only meaningful for clients receiving syncTick packets.
        // _lastReceivedSequence approximates total packets host sent to this client.
        packetLossCount: widget.role == VisualizerRole.client
            ? _packetLossCount
            : 0,
        totalPackets: widget.role == VisualizerRole.client
            ? _lastReceivedSequence
            : 0,
        reportScore: reportScore,
      ),
    ]);
  }

  @override
  void dispose() {
    _isDisposed = true; // guard all pending async callbacks immediately
    _callWatch.stop();
    CrashReporter.setRole('solo');
    // Fallback: close the session if _exitVisualizer() was never called
    // (e.g. OS killed the app). Fire-and-forget — dispose() is synchronous.
    _closeSession();
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    unawaited(_deviceStateChannel.setShowBarsHidden(false));
    WakelockPlus.disable();
    _appStateSubscription?.close();
    _groupStateSubscription?.close();
    _analyzedSubscription?.cancel();
    _lagSub?.cancel();
    _lagSub = null;
    _releaseFeaturesOnly();
    _settingsSubscription?.cancel();
    _udpSubscription?.cancel();
    _silenceSubscription?.cancel();
    _silenceAutoCloseTimer?.cancel();
    _silenceDetector.dispose();
    // Restore the adaptive system display mode (never lock the app to low Hz).
    if (Platform.isAndroid) {
      FlutterDisplayMode.setPreferredMode(DisplayMode.auto).catchError((_) {});
    }
    if (_timingsHooked) {
      SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
      _timingsHooked = false;
    }
    SchedulerBinding.instance.removeTimingsCallback(_onFramePerfTimings);
    _renderTicker.dispose();
    _heartbeatSendTimer?.cancel();
    _heartbeatTimeoutTimer?.cancel();
    _timeSyncPingTimer?.cancel();
    _gridDiagTimer?.cancel();
    _brightnessRecheckTimer?.cancel();
    _connectionLostTimer?.cancel();
    _autoRejoinTimer?.cancel();
    _fallbackRetry?.cancel();
    _audioWatchdog?.cancel();
    _stageGestureController.dispose();
    _holdStartTimer?.cancel();
    _holdProgressTimer?.cancel();
    _hintDismissTimer?.cancel();
    _clientCountTimer?.cancel();
    _cfgRefreshTimer?.cancel();
    _sessionMaxTimer?.cancel();
    _sessionWarnTimer?.cancel();
    _repaintNotifier.dispose();
    _slowTickerTimer?.cancel();
    _slowTicker.dispose();
    _activeColorsNotifier.dispose();
    // Ensure torch is off when leaving
    TorchService.off();
    // Release the group Wi-Fi locks — only what initState took: a solo
    // release would drop the reference the Home discovery screen holds.
    if (widget.role != VisualizerRole.solo) {
      NetworkLockService.release(show: true);
    }
    // Restore notification/ring volumes & native Stage Mode guards (safety net)
    _deviceStateChannel.unmuteForVisualizer();
    unawaited(_deviceStateChannel.setStageModeActive(false));
    unawaited(LocalNotificationsService.instance.exitStageMode());
    // Restore brightness (safety net — _exitVisualizer should handle this)
    _restoreBrightness();
    // Stop audio capture to release microphone
    TorchService.onHalLatencyMeasured = null;
    TorchService.onSent = null;
    TorchService.onAnswered = null;
    _audioController.stop();
    // Release effect cache (dispose releases sensor subscriptions etc.)
    for (final effect in _effectCache.values) {
      effect.reset();
      effect.dispose();
    }
    _effectCache.clear();
    AppHealthDiagnostics.instance.inVisualizer = false;
    super.dispose();
  }

  /// Reset the watchdog timer — called on every audio frame.
  void _resetWatchdog() {
    if (_isBackgrounded) return;
    // Only reset the restart counter after 60 consecutive stable frames (~2s).
    // Resetting on every frame would allow a single transient frame after a
    // watchdog restart to clear the counter, causing infinite restart loops
    // on intermittently failing microphones.
    _stableAudioFrames++;
    if (_stableAudioFrames >= 60) {
      _watchdogRestartCount = 0;
      _stableAudioFrames = 60; // cap to prevent overflow
      // Audio genuinely recovered (60 real frames ≈ 2s) — dismiss the
      // backend-failed banner the slow-retry path raised. Guarded on
      // !isUsingFallback so demo/fallback audio (which also produces frames)
      // keeps the banner up, since the real mic is still unavailable there.
      if (_audioBackendFailed &&
          !_audioController.isUsingFallback &&
          mounted &&
          !_isDisposed) {
        setState(() => _audioBackendFailed = false);
      }
      if (_watchdogLastState != 'healthy' && _sessionEventLogger.isStarted) {
        _sessionEventLogger.logWatchdog(state: 'healthy', reason: 'recovered');
        _watchdogLastState = 'healthy';
      }
    }
    _audioWatchdog?.cancel();
    _audioWatchdog = Timer(_watchdogTimeout, _onWatchdogTimeout);
  }

  void _onWatchdogTimeout() {
    if (!mounted || _isBackgrounded) return;
    _stableAudioFrames = 0; // reset stable-audio counter on timeout
    _watchdogRestartCount++;
    final exhausted = _watchdogRestartCount > _watchdogMaxRestarts;
    if (exhausted) {
      // Fast restarts didn't recover audio. Cap the counter so it can't
      // overflow during a long outage, surface the diagnostic banner, and keep
      // probing on a SLOW cadence instead of giving up forever — so a transient
      // native stall (mic occupied, driver hiccup) still self-heals rather than
      // leaving the whole light show frozen on one colour permanently.
      _watchdogRestartCount = _watchdogMaxRestarts + 1;
      _sessionEventLogger.logError(
        'audio_watchdog',
        'No audio frames for ${_watchdogTimeout.inSeconds}s — slow-retry every ${_audioSlowRetry.inSeconds}s after $_watchdogMaxRestarts fast restarts',
      );
      if (_watchdogLastState != 'failing') {
        _sessionEventLogger.logWatchdog(
          state: 'failing',
          reason: 'no_frames_${_watchdogTimeout.inSeconds}s_exhausted',
        );
        _watchdogLastState = 'failing';
      }
      // Backend failure (mic occupied, native crash, etc.) — NOT a permission
      // problem. Show the diagnostic banner so the user can retry without
      // being told to "Allow microphone" they already granted.
      if (mounted && !_isDisposed) {
        setState(() => _audioBackendFailed = true);
      }
    } else {
      _sessionEventLogger.logError(
        'audio_watchdog',
        'No audio frames for ${_watchdogTimeout.inSeconds}s — restarting ($_watchdogRestartCount/$_watchdogMaxRestarts)',
      );
      if (_watchdogLastState != 'restarting') {
        _sessionEventLogger.logWatchdog(
          state: 'restarting',
          reason: 'no_frames_${_watchdogTimeout.inSeconds}s',
        );
        _watchdogLastState = 'restarting';
      }
    }
    // issue-172: why the frames stopped, read before the restart wipes it.
    _logAudioDiag();
    _analyzedSubscription?.cancel();
    _analyzedSubscription = null;
    _audioWatchdog?.cancel();
    // Fast budget: restart immediately. Exhausted: wait the slow interval first
    // so we don't hammer the native layer every 4s through a long outage.
    _audioWatchdog = Timer(exhausted ? _audioSlowRetry : Duration.zero, () {
      if (!mounted || _isDisposed) return;
      _audioController
          .stop()
          .then((_) {
            if (mounted && !_isDisposed) _startAudio();
          })
          .catchError((_) {
            // Stop can fail if the native recorder is already torn down — re-arm a
            // slow probe so the retry loop survives instead of stalling here.
            if (mounted && !_isDisposed) {
              _audioWatchdog?.cancel();
              _audioWatchdog = Timer(_audioSlowRetry, _onWatchdogTimeout);
            }
          });
    });
  }

  void _logAudioDiag() {
    AudioReactiveBridge().getAudioDiag().then((d) {
      if (d != null && mounted && !_isDisposed) {
        _sessionEventLogger.logError('audio_diag', d);
      }
    });
  }

  void _onAnalyzedData(AnalyzedAudio analyzed) {
    if (widget.role == VisualizerRole.host) _groupRepo.observeBasic(analyzed);

    if (!mounted || _isDisposed) return;
    _resetWatchdog();
    // issue-176: a fast restart ends before the watchdog would log anything.
    if (DspParams.nativeAudioFastRestart.value >= 0.5) {
      final now = SessionClock.nowMs;
      final gap = now - (_lastFrameMs ?? now);
      _lastFrameMs = now;
      if (gap > 500 && gap < 30000) _logAudioDiag();
    }
    // Covers every road onto demo frames, a mid-show stream error included.
    // A guest's frames come from the host: its own mic is not the show.
    if (widget.role != VisualizerRole.client &&
        _audioController.isUsingFallback &&
        !_isBackgrounded &&
        !(_fallbackRetry?.isActive ?? false)) {
      _fallbackRetry = Timer(_audioSlowRetry, _startAudio);
    }

    _lastFeatures = analyzed.raw;
    _lastAnalyzed = analyzed;

    // Shadow grid: compute and record, never draw. No-op unless grid_shadow is
    // on AND the platform is Android — both, decided in the runner.
    final shadow = _gridShadow.onAnalyzed(analyzed);
    if (shadow != null && _sessionEventLogger.isStarted) {
      _sessionEventLogger.logShadowMints(
        _gridShadow.engine.mints,
        _gridShadow.engine.phaseMints,
      );
      _sessionEventLogger.logShadowFrame(
        mode: shadow.mode.name,
        epochId: shadow.epochId,
        lockAfterS: shadow.lockAfterS,
      );
      if (shadow.swapped) {
        _sessionEventLogger.logShadowSwap(
          shadow.swapGapMs,
          beatInBar: shadow.beatInBar,
          beatPhase: shadow.beatPhase,
        );
      }
    }
    _signalRmsEma += (analyzed.raw.rms - _signalRmsEma) * 0.03;
    // Latest normalised sound quality for the coaching icon. Host/solo listen
    // locally → clarity (SNR × tempo confidence). A client has no mic; its
    // AnalyzedAudio is rebuilt from the host packet, so the meaningful signal
    // is the host's beat confidence carried in bpmConfidence.
    _qLive = widget.role == VisualizerRole.client
        ? analyzed.bpmConfidence
        : soundQuality(analyzed.clarity, _signalRmsEma);
    if (!_hasNativeDsp && analyzed.raw.nativeOsf != null) _hasNativeDsp = true;
    BetaTelemetryService.osfGateEff = _audioController.lastAdaptiveOsfThresh;
    BetaTelemetryService.dspOnlyMs = _audioController.lastDspOnlyMs;
    BetaTelemetryService.onAudioFrame(analyzed);
    final curEff = _currentEffect;
    if (widget.role != VisualizerRole.client &&
        curEff is SwapEffect &&
        curEff.isFireLeadConverged) {
      BetaTelemetryService.onFireLeadSample(curEff.sharedFireLeadMs);
    }
    if (widget.role == VisualizerRole.client && _lastGroupLatencyMs > 0) {
      BetaTelemetryService.onNetworkLatency(_lastGroupLatencyMs);
    }

    // ── Session event logging ──────────────────────────────────────────────
    // Beat sample: enriched with confidence, quality, clock state, and loudness
    // so post-session analysis can diagnose bad-beat sessions like the beta case
    // where 97% of beats were below the OSF threshold with confidence ≈ 0.21.
    // isGoodBeat uses the same adaptive threshold as the visual OSF gate so
    // statistics reflect what the user actually sees on screen.
    final osf = analyzed.raw.nativeOsf ?? analyzed.normalizedOnset;
    final isGoodBeat = analyzed.isBeat && osf >= _adaptiveThresh.current;
    // Arbiter/source visibility (2026-07-07): avg_conf pins at 0.85 while
    // locked and hid two rounds of source-flap analysis — log the raw inputs.
    final analyzer = _audioController.analyzer;
    final effect = _currentEffect;
    BeatProbe.instance.noteClock(
      analyzer.clockConfirmsNative,
      analyzer.clockConfirmsOnset,
      analyzer.clockConfirms,
      analyzer.clockMisses,
    );
    _sessionEventLogger.sampleBeat(
      bpm: analyzed.bpm,
      isBeat: analyzed.isBeat,
      bpmConf: analyzed.bpmConfidence,
      isGoodBeat: isGoodBeat,
      clockState: analyzed.beatClockState.name,
      rms: analyzed.normalizedRms,
      gainMult: analyzed.gainFactor,
      onsetThresh: analyzed.onsetThreshold,
      bpmSrcNative: analyzer.bpmSourceIsNative,
      // §6.5: what the measure said, and whether it was the source.
      bexBpm: analyzer.bexBpm,
      bexScore: analyzer.bexScore,
      bexPrec: analyzer.bexPrecision,
      bexStable: analyzer.bexStable,
      bexIsSource: analyzer.bexIsTempoSource,
      bmlBpm: analyzer.bmlTracker.hasFreshData ? analyzer.bmlTracker.bpm : 0.0,
      bmlRunMs: analyzer.bmlTracker.lastRunMs,
      bexIsHeld: analyzer.bexIsHeld,
      nativeConfEma: analyzer.nativeConfEma,
      clockConfirms: analyzer.clockConfirms,
      clockMisses: analyzer.clockMisses,
      clockConfirmsNative: analyzer.clockConfirmsNative,
      clockConfirmsOnset: analyzer.clockConfirmsOnset,
      dartConf: analyzer.dartBpmConfidence,
      dartBpm: analyzer.dartBpm,
      nativeBpm: analyzer.nativeBpmRaw,
      pllBpm: analyzed.raw.nativePllBpm ?? 0.0,
      nativeTempoConf: analyzed.raw.nativeTempoConf ?? -1,
      bankBpm: analyzed.raw.nativeBankBpm ?? 0.0,
      bankConf: analyzed.raw.nativeBankConf ?? 0.0,
      weakDrought: effect is SwapEffect && effect.weakDrought,
      brightness: _smoothBrightness,
      dwellHoldFrames: analyzer.tempoDwellHoldFrames,
      dwellCommits: analyzer.tempoDwellCommits,
      dwellBypasses: analyzer.tempoDwellBypasses,
      dwellReleases: analyzer.tempoDwellReleases,
      captureLatencyMs: _audioController.lastCaptureLatencyMs,
      osfGateEff: _audioController.lastAdaptiveOsfThresh,
      octaveHalves: _audioController.lastOctaveHalves,
      htgActive: analyzer.halfTempoGuard.active,
      htgActivations: analyzer.halfTempoGuard.activations,
      htgHasParity: analyzer.halfTempoGuard.hasParity,
      htgHi: analyzer.halfTempoGuard.parityHi,
      htgLo: analyzer.halfTempoGuard.parityLo,
      fireLeadMs: switch (effect) {
        SwapEffect e => e.effectiveFireLeadMs,
        FlashEffect e => e.basic.effectiveFireLeadMs,
        PulseEffectV2 _ => _showClock.standaloneLeadMs,
        _ => 0.0,
      },
      commitLagMs: effect is SwapEffect ? effect.commitLagMs : 0.0,
      section: analyzed.musicalSection.name,
      dropEdge: analyzed.isDropEdge,
      rawRms: analyzed.raw.rms,
      accentCycle: analyzed.accentCycle,
      accentContrast: analyzed.accentContrast,
    );

    // Universal grid-offset (all effects). Same measurement as SwapEffect's
    // goff, sampled here so flow/pulse/flash also report timing. Dark-launched
    // (ugoff_enabled) — returns null when off. Does not touch bc_bias.
    final ugoff = _gridOffsetProbe.step(
      gatedOnset: analyzed.gatedOnset,
      notSearching: analyzed.beatClockState != BeatConfidence.searching,
      bpm: analyzed.bpm,
      msToNextBeat: analyzed.msToNextBeat,
    );
    if (ugoff != null) _sessionEventLogger.logUniversalGridOffset(ugoff);

    // Saturation detection — log when mic gain is pinned at floor for ≥3s.
    final nowSaturating = _audioController.analyzer.isSaturating;
    if (nowSaturating != _isSaturating) {
      _isSaturating = nowSaturating;
      if (_isSaturating) {
        _sessionEventLogger.logSaturationStart();
      } else {
        _sessionEventLogger.logSaturationEnd();
      }
    }

    // BeatClock state transitions — pinpoint when tempo lock is acquired/lost.
    final currentClockState = analyzed.beatClockState;
    if (_lastBeatClockState != null &&
        _lastBeatClockState != currentClockState) {
      _sessionEventLogger.logBeatClockTransition(
        from: _lastBeatClockState!.name,
        to: currentClockState.name,
        bpm: analyzed.bpm,
        conf: analyzed.bpmConfidence,
      );
    }
    _lastBeatClockState = currentClockState;
    // pll_tempo_inject: the published tempo to the native PLL — on a >0.5 %
    // change, and at least every second so the native 3 s freshness holds.
    if (DspParams.pllTempoInject.value >= 0.5 && analyzed.bpm > 0) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if ((analyzed.bpm / _lastPushedBpm - 1).abs() > 0.005 ||
          now - _lastPushedBpmMs > 1000) {
        _lastPushedBpm = analyzed.bpm;
        _lastPushedBpmMs = now;
        unawaited(_audioController.pushPublishedTempo(analyzed.bpm));
      }
    }
    final octRel = _audioController.analyzer.octReleases;
    if (octRel != _lastOctReleases) {
      if (_lastOctReleases >= 0) {
        _sessionEventLogger.logBarEvent('bex_oct_release', {
          'bpm': double.parse(analyzed.bpm.toStringAsFixed(1)),
        });
      }
      _lastOctReleases = octRel;
    }
    final bpHolds = _audioController.analyzer.bpHolds;
    if (bpHolds != _lastBpHolds) {
      if (_lastBpHolds >= 0) {
        // What the hold froze against what the detectors hear right now:
        // `alias` = held / their mean when that is 2, ½, 3/2 or 2/3 and they
        // agree with each other; `oct` = the 2 / ½ case (kept for history).
        final held = analyzed.bpm;
        final bank = analyzed.raw.nativeBankBpm ?? 0.0;
        final ioi = _audioController.analyzer.dartBpm;
        final alias = bpHoldAlias(held: held, bank: bank, ioi: ioi);
        _sessionEventLogger.logBarEvent('bp_hold', {
          'bpm': double.parse(held.toStringAsFixed(1)),
          if (bank > 0) 'bank': double.parse(bank.toStringAsFixed(1)),
          if (ioi > 0) 'ioi': double.parse(ioi.toStringAsFixed(1)),
          if (alias != null) 'alias': double.parse(alias.toStringAsFixed(3)),
          if (alias == 2.0 || alias == 0.5) 'oct': 1,
        });
      }
      _lastBpHolds = bpHolds;
    }
    // bph_v2: one event per forced release, tagged with why. `cap` means the
    // hold ran its 32 bars, `miss` means the measured period disagreed — the
    // second is the one that says the hold was on a wrong tempo.
    final bphRel =
        _audioController.analyzer.bpCapReleases +
        _audioController.analyzer.bpMissReleases +
        _audioController.analyzer.bpAliasReleases;
    if (bphRel != _lastBphReleases) {
      if (_lastBphReleases >= 0) {
        _sessionEventLogger.logBarEvent('bph_release', {
          'bpm': double.parse(analyzed.bpm.toStringAsFixed(1)),
          'cap': _audioController.analyzer.bpCapReleases,
          'miss': _audioController.analyzer.bpMissReleases,
          'ali': _audioController.analyzer.bpAliasReleases,
        });
      }
      _lastBphReleases = bphRel;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final vetoes = _audioController.analyzer.bankVetoes;
    if (vetoes != _lastBankVetoes) {
      if (_lastBankVetoes >= 0 && nowMs - _lastBankVetoLogMs >= 2000) {
        _lastBankVetoLogMs = nowMs;
        _sessionEventLogger.logBarEvent('bank_veto', {
          'bpm': double.parse(analyzed.bpm.toStringAsFixed(1)),
        });
      }
      _lastBankVetoes = vetoes;
    }
    final priorLocks = _audioController.analyzer.priorLocks;
    if (priorLocks != _lastPriorLocks) {
      if (_lastPriorLocks >= 0) {
        _sessionEventLogger.logBarEvent('prior_lock', {
          'bpm': double.parse(analyzed.bpm.toStringAsFixed(1)),
        });
      }
      _lastPriorLocks = priorLocks;
    }

    // BPM jump detection — log when BPM changes >15% during active audio with confident tempo.
    // Throttled to at most once per 2s to prevent rapid octave oscillation spamming the event log.
    if (_lastLoggedBpm > 0 &&
        analyzed.bpm > 0 &&
        !_isSilent &&
        analyzed.bpmConfidence >= 0.60) {
      final ratio = (analyzed.bpm - _lastLoggedBpm).abs() / _lastLoggedBpm;
      if (ratio > 0.15 && nowMs - _lastBpmJumpLogMs >= 2000) {
        _lastBpmJumpLogMs = nowMs;
        _sessionEventLogger.logBpmJump(
          from: _lastLoggedBpm,
          to: analyzed.bpm,
          conf: analyzed.bpmConfidence,
          voters: _audioController.analyzer.lastTempoVoters,
          tc: _audioController.analyzer.lastConsensusAgreed,
        );
      }
    }
    // issue-111: a published tempo folded back inside the rails. Logged on the
    // first fold of an episode, then at most every 10 s while it keeps folding.
    final trfFolds = _audioController.analyzer.rangeFold.folds;
    if (trfFolds != _lastTrfFolds) {
      if (_lastTrfFolds >= 0 && nowMs - _lastTrfLogMs >= 10000) {
        _lastTrfLogMs = nowMs;
        _sessionEventLogger.logBarEvent('trf', {
          'n': trfFolds,
          'bpm': double.parse(analyzed.bpm.toStringAsFixed(1)),
        });
      }
      _lastTrfFolds = trfFolds;
    }
    final tjh = _audioController.analyzer.jumpHold;
    if (tjh.suppressed != _lastTjhSuppressed || tjh.adopted != _lastTjhAdopted) {
      _sessionEventLogger.logTempoJumpHold(
        kind: tjh.suppressed != _lastTjhSuppressed ? 's' : 'a',
        from: tjh.lastFrom,
        to: tjh.lastTo,
        heldMs: tjh.lastHeldMs,
      );
      _lastTjhSuppressed = tjh.suppressed;
      _lastTjhAdopted = tjh.adopted;
    }
    // issue-115: at most one `tsg` row per 2 s; it carries the totals, and an
    // adoption (the rarer, visible outcome) wins the kind when both moved.
    final tsg = _audioController.analyzer.supportGate;
    if ((tsg.suppressed != _lastTsgSuppressed || tsg.adopted != _lastTsgAdopted) &&
        nowMs - _lastTsgLogMs >= 2000) {
      _lastTsgLogMs = nowMs;
      _sessionEventLogger.logTempoSupportGate(
        kind: tsg.adopted != _lastTsgAdopted ? 'a' : 's',
        from: tsg.lastFrom,
        to: tsg.lastTo,
        heldMs: tsg.lastHeldMs,
        suppressedTotal: tsg.suppressed,
        adoptedTotal: tsg.adopted,
      );
      _lastTsgSuppressed = tsg.suppressed;
      _lastTsgAdopted = tsg.adopted;
    }
    if (analyzed.bpm > 0 && !_isSilent) _lastLoggedBpm = analyzed.bpm;

    // Venue calibration — log once when the 5-second ambient scan completes.
    if (!_venueCalibrationLogged) {
      final analyzer = _audioController.analyzer;
      if (analyzer.isCalibrated) {
        _venueCalibrationLogged = true;
        _capturedVenueProfile = analyzer.venueProfile.name;
        final cal = analyzer.calibrationSettings;
        _sessionEventLogger.logVenueCalibration(
          profile: analyzer.venueProfile.name,
          noiseFloor: cal.noiseFloor,
          sensitivity: cal.onsetSensitivityMultiplier,
          reliable: analyzer.isCalibrationReliable,
        );
      }
    }

    _lastAudioFrameWallMs = nowMs; // mark audio alive for the stall heartbeat

    // Periodic event flush: write accumulated events to Supabase every 2 min
    // so data survives crashes and the final update isn't the single point of failure.
    // Uses patchAppSessionProgress — does not set ended_at (dashboard LIVE badge).
    if (_sessionEventLogger.isStarted &&
        nowMs - _lastEventFlushMs >= _eventFlushIntervalMs) {
      _lastEventFlushMs = nowMs;
      // The logger's clock, not the wall clock: startMs is on SessionClock (issue-94).
      final durationS = (_sessionEventLogger.elapsedMs / 1000).round();
      SupabaseService.patchAppSessionProgress(
        sessionId: _supabaseSessionId,
        durationS: durationS,
        peakMembers: _analyticsPeakDeviceCount,
        venueProfile: _capturedVenueProfile,
        hasNativeDsp: _hasNativeDsp,
        events: _sessionEventLogger.currentEvents,
      );
      unawaited(_flushShowLog());
    }

    // Beta telemetry mid-session flush: UPSERT snapshots + beat events.
    // First flush after 60 s (reduces crash data-loss window from 5 min to 1 min).
    // Subsequent flushes every 5 min to keep DB load low during long sessions.
    final betaFlushInterval = _betaFirstFlushDone
        ? _betaFlushIntervalMs
        : _betaFirstFlushIntervalMs;
    if (nowMs - _lastBetaFlushMs >= betaFlushInterval &&
        (!_telOffload || nowMs - _lastEventFlushMs >= _telStaggerMs)) {
      _betaFirstFlushDone = true;
      _lastBetaFlushMs = nowMs;
      BetaTelemetryService.flushMidSession(_supabaseSessionId);
      _uploadPartialReport();
    }

    // Process silence detection
    _silenceDetector.process(analyzed.raw);

    // Solo and host: a group client's audio is the host's business, not the local
    // mic's, so client must never self-terminate on local quiet. Host and solo
    // rely on their mic and should terminate once the show/music ends.
    if (widget.role != VisualizerRole.client) {
      // The SNR gate alone is not enough to end a session on: it has been seen
      // pinned shut at ~1 m in a quiet venue while music was playing (see the
      // noise-floor bound in audio_analyzer.dart). Locked or drifting grid acts
      // as the veto so quiet acoustic/piano passages do not terminate early (Issue 52).
      // 120 seconds of quiet after music stops triggers auto-exit; a short
      // noise in between does not start them again.
      final isQuiet = (analyzer.isSilent || analyzed.raw.rms < 0.003) &&
          analyzed.beatClockState == BeatConfidence.searching;
      if (_quietAutoClose.update(nowMs, quiet: isQuiet) && !_exiting) {
        _sessionEventLogger.logSilenceAutoClose();
        _exitVisualizer();
        return;
      }
    }

    final settings = _appState.settings;
    if (_currentStyle != settings.style) {
      _updateActiveEffect(settings.style);
    }

    // Host: propagate settings to clients when palette/style changes, or as a
    // periodic resync every 5 s so late-joining clients converge without needing
    // a separate handshake.
    if (widget.role == VisualizerRole.host &&
        (settings != _lastSentSettings ||
            nowMs - _lastSettingsSyncMs >= _settingsResyncIntervalMs)) {
      _lastSentSettings = settings;
      _lastSettingsSyncMs = nowMs;
      _sendSettingsSync(settings);
    }

    // Apply noise gate — suppresses reactions to ambient noise below threshold.
    // Silence detector and debug display always use the original signal.
    final gated = _applyNoiseGate(analyzed);
    final showLog = _showLog;
    if (showLog != null) {
      if (!showLog.started) {
        showLog.header(analyzed.raw.timestamp, {
          'source': 'device',
          'session_id': _supabaseSessionId,
          'app_version': AppInfo.version,
          'build': AppInfo.buildNumber,
          'sha': AppInfo.gitSha,
          'platform': Platform.isAndroid ? 'android' : 'ios',
          'model': ?_showLogModel,
          'role': widget.role.name,
          'effect': ?_currentStyle?.name,
          'audio_clock': _audioClock,
          'latcal_ms': _latCalLeadMs,
          // Colour 0 / 1 as drawn (A / B), so the replay page shows real colours.
          'palette': resolveColors(
            _appState.settings,
          ).take(2).map(colorToHex).toList(),
        });
      }
      // Un-gated frame: rms is what the microphone heard.
      showLog.frame(analyzed.raw.timestamp, analyzed);
      _lastFrameTsMs = analyzed.raw.timestamp;
    }

    // Presence telemetry — effect-independent, same gated frame the effect
    // receives. dt mirrors SwapEffect's audio-timestamp delta so the EMA time
    // constants match what the swap gate historically reported.
    final dtTelemetryMs = (_lastTelemetryAudioTs > 0)
        ? (gated.raw.timestamp - _lastTelemetryAudioTs).clamp(1, 200).toDouble()
        : 25.0;
    _lastTelemetryAudioTs = gated.raw.timestamp;
    _telemetryEvidence.update(gated, nowMs, dtTelemetryMs);
    BetaTelemetryService.onPresenceSample(_telemetryEvidence.presence);

    // Update active display colors (rainbow cycles on beat; others sync with settings)
    _updateActiveColors(settings, gated, nowMs);

    // Shared MS-07 MusicalConductor snapshot (null while mc_enabled = 0).
    final audioNowMs = _audioClock ? gated.raw.timestamp : nowMs;
    // Basic drives the ShowClock itself (SwapEffect.onAnalyzedAudio below);
    // any other effect on screen lets the conductor tick it.
    // A group client whose host sends the ShowClock's beat fires on it
    // instead of running a clock of its own on the host's packets.
    final hostBeats =
        widget.role == VisualizerRole.client &&
        _syncHostShcBeat &&
        _showClock.enabled;
    final sureness = _tempoSureness.onFrame(
      nowMs: audioNowMs.toDouble(),
      bands: analyzed.raw.bands,
      nativeOsf: analyzed.raw.nativeOsf ?? analyzed.gatedOsf,
    );
    _audioController.analyzer.heardSureness = sureness;
    // Raw bass; the normalised bands where a platform sends none.
    final showLow =
        analyzed.raw.nativeBassRaw ??
        (analyzed.raw.bands.length > 1
            ? analyzed.raw.bands[0] + analyzed.raw.bands[1]
            : 0.0);
    showLog?.engineInput(showLow, sureness);
    showLog?.modelInput(analyzed.raw.bmlBpm, analyzed.raw.bmlConf);
    // The first inference means the model is loaded.
    if (!_modelLoadLogged && analyzed.raw.bmlRunMs != null) {
      _modelLoadLogged = true;
      unawaited(
        _audioController.modelLoad().then((load) {
          if (mounted && load != null) {
            _sessionEventLogger.logModelLoad(load);
          }
        }),
      );
    }
    // A group client keeps following its host; it decides nothing itself.
    _show = _showEngine.enabled && widget.role != VisualizerRole.client
        ? _showEngine.update(
            nowMs: audioNowMs.toDouble(),
            rms: analyzed.raw.rms,
            silent: _isSilent || analyzed.raw.rms < 0.004,
            low: showLow,
            breath: analyzed.isPreDropBreath,
            bpm: analyzed.bpm,
            sureness: sureness,
            beatConf: (analyzed.raw.bmlBpm ?? 0) > 0
                ? analyzed.raw.bmlConf
                : null,
            // With a brightness a hot phone caps, only the colours can show
            // life.
            modelConf:
                _brandRuntime?.thermalState != ThermalState.critical
                ? analyzed.raw.bmlConf
                : null,
            chromaEntropy: analyzed.raw.chromaEntropy,
          )
        : null;
    // When a hit was heard, so a late jump of the light can be measured.
    final punch = _show?.punch ?? false;
    if (punch && !_punchLogged) _showLog?.marker('punch');
    _punchLogged = punch;
    // A group client whose host signalled hold receives a synthetic held
    // ShowState so Pulse/Flow suppress both beat-driven and ambient rings.
    final clientHostHold = widget.role == VisualizerRole.client && _syncHostHold;
    _conductor.showState = clientHostHold
        ? const ShowState(
            mode: ShowMode.calm,
            sure: 1,
            level: 0.5,
            sinceMs: 0,
            pace: CalmStep.hold,
            guarded: true,
          )
        : _show;
    final flashAsBasic = _show != null && _currentEffect is FlashEffect;
    final swapEffect = _currentEffect;
    if (swapEffect is SwapEffect) swapEffect.showState = _show;
    final musicalFrame = _conductor.update(
      gated,
      audioNowMs,
      // issue-150: with the shared state, Flash runs Basic, which ticks it.
      tickClock: _currentEffect is! SwapEffect && !flashAsBasic,
      hostBeats: hostBeats,
      hostHold: clientHostHold,
      hostSection: _syncHostSection,
      hostBeatIdx: _syncHostBeatIdx,
      hostAccent: _syncHostAccent,
    );
    _shcTickAudioMs = audioNowMs;
    _shcTickWallMs = nowMs;
    final hostHold =
        _show != null && (_show!.locked || _show!.holds || _show!.over);
    if (widget.role == VisualizerRole.host && hostHold != _lastHostHold) {
      _lastHostHold = hostHold;
      _swapPendingSend = true;
    }
    // Host: a ShowClock beat goes out on the frame it happens (one extra
    // packet per beat at most), not at the next 33-50 ms send slot. Suppressed
    // while holding so Pulse/Flow guests do not receive beats during calm.
    if (widget.role == VisualizerRole.host &&
        !hostHold &&
        _showClock.enabled &&
        _currentEffect is! SwapEffect &&
        _showClock.lastTickMs == audioNowMs &&
        _showClock.beatThisFrame) {
      _swapPendingSend = true;
    }

    // Brightness. Group clients follow the host's synced level so the whole
    // group shows the same colour at the same brightness (same shade); everyone
    // else runs local audio-driven auto-brightness. Flash drives its own.
    if (widget.role == VisualizerRole.client &&
        _syncHostBrightness != null &&
        _currentStyle != EffectStyle.flash) {
      _applyHostBrightness(_syncHostBrightness!);
    } else if (_currentStyle != EffectStyle.flash) {
      _updateAutoBrightness(
        gated,
        conductorBrightnessEnv: musicalFrame?.brightnessEnv,
      );
    }
    if (showLog != null && gated.raw.timestamp >= _showLogNextTickMs) {
      _showLogNextTickMs = gated.raw.timestamp + 100;
      // SPEC R1 as the effect that is showing decides it: Basic by its own
      // calm state, the others by the conductor (null while mc_enabled = 0).
      final effLog = _currentEffect;
      showLog.noPulse = effLog is SwapEffect
          ? effLog.isCalmNow
          : (musicalFrame == null ? null : !musicalFrame.isConfidentPulse);
      showLog.showState = _show;
      showLog.phaseSource = effLog is SwapEffect
          ? effLog.lastPhaseSource
          : effLog is FlashEffect
              ? effLog.basic.lastPhaseSource
              : '';
      showLog.tick(_lastWrittenBrightness);
    }
    // Drive visual effects with gated audio (Basic keeps its R4 SwapEffect
    // core untouched; Pulse/Flow/Flash consume MusicalFrame when enabled;
    // group clients with fe_torch_sync follow host syncTick bit 1).
    final effNow = _currentEffect;
    if (_efxProbe.enabled &&
        (effNow is PulseEffectV2 || effNow is FlashEffect)) {
      _efxAudio = gated;
      _efxNowMs = audioNowMs;
      for (final h in _efxProbe.onFrame(
        nowMs: audioNowMs.toDouble(),
        osf: gated.raw.nativeOsf ?? gated.gatedOsf,
        silent: gated.raw.rms < 0.004,
      )) {
        _sessionEventLogger.logSwapHearing(
            h.path, h.onset, h.regular, h.offsetMs, h.regularOffsetMs);
      }
    }
    if (effNow is FlashEffect) {
      effNow.groupHalfSplit =
          widget.role != VisualizerRole.solo && _grpInvertEnabled && _invertHalfOn;
      effNow.groupHalfInverted = _showInverted;
    }
    if (widget.role == VisualizerRole.client &&
        _feTorchSync &&
        _syncHostTorchValid &&
        effNow is FlashEffect) {
      if (effNow.punchActive) {
        // issue-128: host sends one unified hit bit; whole-bar inversion
        // happens inside FlashEffect so the crowd union never doubles rate.
        effNow.applyExternalTorchState(
          _syncHostTorchOn,
          audioNowMs,
          split: _grpInvertEnabled && _invertHalfOn,
          inverted: _showInverted,
          downbeat: analyzed.isDownbeat,
          bpm: analyzed.bpm,
          energy: analyzed.energyLevel,
          accentMask: _syncHostAccentMask,
          hostBeatIdx: _syncHostBeatIdx,
        );
      } else {
        // Half opposite: the other half holds the opposite state, so half the
        // crowd is lit while the other half is dark — but only while the host
        // is cycling and not holding (issue-177: kShowHoldFlag turns the
        // inverted half OFF immediately instead of waiting 2.5 s).
        final wallNowMs = DateTime.now().millisecondsSinceEpoch;
        effNow.applyExternalTorchState(
          _showInverted
              ? shouldInvertedGuestTorchRun(
                  hostTorchOn: _syncHostTorchOn,
                  hostHold: _syncHostHold,
                  nowMs: wallNowMs,
                  lastHostTorchChangedMs: _syncHostTorchChangedMs,
                  staleMs: _invertHoldStaleMs,
                )
              : _syncHostTorchOn,
          nowMs,
        );
      }
    } else if (musicalFrame != null && effNow is PulseEffectV2) {
      effNow.onMusicalFrame(musicalFrame, settings);
    } else if (musicalFrame != null && effNow is BarsEffect) {
      effNow.onMusicalFrame(musicalFrame, settings);
    } else if (effNow is FlashEffect && _show != null) {
      effNow.followBasic(gated, audioNowMs, settings, _show!);
    } else if (musicalFrame != null && effNow is FlashEffect) {
      effNow.onMusicalFrame(musicalFrame, settings);
    } else {
      effNow?.onAnalyzedAudio(gated, audioNowMs, settings);
    }
    // issue-118: torch changes that are not beat events (silence /
    // no-pulse off, group follower) — the show log follows the real torch.
    if (_efxProbe.enabled && effNow is FlashEffect) {
      _showLog?.colourIs(effNow.torchOn ? 1 : 0, 'torch');
    }
    if (widget.role == VisualizerRole.host && effNow is FlashEffect) {
      if (effNow.syncTorchBit != _lastHostFlashActive) {
        _lastHostFlashActive = effNow.syncTorchBit;
        _swapPendingSend = true;
      }
    }

    // Client follower: mirror the host's authoritative swap colour. The local
    // SwapEffect early-returns from onAnalyzedAudio in follower mode, so this is
    // the only thing that flips its colour — keeping the group in lockstep.
    // Skipped while the shared grid is active: there the render ticker flips on
    // the host-clock boundary (_applyClientGridFlip), and mirroring here too
    // would yank the colour back on every packet, defeating the scheduled swap.
    if (widget.role == VisualizerRole.client &&
        _syncHostShowingA != null &&
        !_gridActive) {
      final eff = _currentEffect;
      if (eff is SwapEffect) {
        eff.applyHostSwap(_syncHostShowingA!, nowMs: nowMs);
        _showLog?.colourIs(eff.isShowingA ? 0 : 1, 'swap:host');
      }
    }

    // Host mode: send sync data to clients at adaptive rate:
    //   30 Hz on beat / strong onset — tight visual sync when it matters most
    //   20 Hz normal — balanced throughput during active audio
    //    8 Hz silence — minimal traffic when nothing is happening
    // Sent AFTER the effect updates above so the swap byte carries THIS frame's
    // colour (host swaps on the beat) instead of lagging a tick behind.
    // Not while leaving: "paused" has to be the last word a guest's light hears.
    if (widget.role == VisualizerRole.host && !_exiting) {
      // Steer the shared grid from detection every frame (decoupled from the
      // throttled send below) so bpm/stride/anchor stay fresh on the host clock.
      _steerHostGrid(analyzed, nowMs);
      final syncInterval = (analyzed.isBeat || analyzed.raw.onset > 0.5)
          ? _syncTickIntervalBeatMs
          : analyzed.energyLevel < _syncSilenceEnergyThresh
          ? _syncTickIntervalSilentMs
          : _syncTickIntervalNormalMs;
      if (_swapPendingSend || (nowMs - _lastSyncTickMs) >= syncInterval) {
        _swapPendingSend = false;
        _lastSyncTickMs = nowMs;
        _syncSequence++;
        final payload = _buildSyncPayload(analyzed);
        final syncPacket = BinaryPacket(
          type: PacketType.syncTick,
          sequence: _syncSequence,
          payload: payload,
        );
        // Route via NAN (no router) or UDP — GroupRepository picks the best path
        _groupRepo.sendSyncPacket(syncPacket);
      }
    }

    // Adaptive OSF threshold tracking for non-Flash modes (used by BeatProbe).
    if (gated.isBeat &&
        _currentStyle != EffectStyle.flash &&
        widget.role != VisualizerRole.client) {
      final osf = analyzed.raw.nativeOsf ?? analyzed.normalizedOnset;
      _adaptiveThresh.recordBeat(
        osf: osf,
        freezeUpward: gated.beatClockState == BeatConfidence.searching,
      );
    }

    // Analytics: beat_detected — throttled to once per 30 s
    if (gated.isBeat &&
        nowMs - _analyticsLastBeatEventMs >= _analyticsBeatThrottleMs) {
      _analyticsLastBeatEventMs = nowMs;
      final intensity = gated.energyLevel < 0.4
          ? 'low'
          : gated.energyLevel < 0.7
          ? 'medium'
          : 'high';
      Analytics.beatDetected(bpmEstimate: gated.bpm, intensity: intensity);
    }

    // Analytics: device join/leave detection (host only)
    if (widget.role == VisualizerRole.host) {
      final count = _groupRepo.memberCount;
      if (count != _analyticsLastDeviceCount) {
        if (count > _analyticsLastDeviceCount) {
          _analyticsPeakDeviceCount = max(_analyticsPeakDeviceCount, count);
          _analyticsPeakGroupDeviceCount = max(
            _analyticsPeakGroupDeviceCount,
            count,
          );
          // Timeline: record each client join with the new member count so the
          // webapp can reconstruct group attendance over the session.
          _sessionEventLogger.logConnectionEvent(
            'member_join',
            detail: 'members=$count',
          );
        } else {
          Analytics.deviceLeftGroup(reason: 'disconnect');
          _sessionEventLogger.logConnectionEvent(
            'member_leave',
            detail: 'members=$count',
          );
        }
        _analyticsLastDeviceCount = count;
      }
    }

    // Toggle physical torch when in Flash mode — unless the phone is critically hot.
    // Not while leaving: audio frames still arrive for a moment, and would
    // relight the torch just switched off.
    if (_currentEffect is FlashEffect && !_exiting) {
      final flash = _currentEffect as FlashEffect;
      final thermal = ThermalGuardLevel.fromThermalState(
        _brandRuntime?.thermalState ?? ThermalState.nominal,
      );
      if (!thermal.allowRearTorch) {
        _calmTorch.forceOff(SessionClock.nowMs);
        TorchService.setTorch(false);
      } else if (_careful) {
        // Comfort mode: plain on/off, slowed. No fades or punch levels.
        TorchService.setTorch(
          _calmTorch.step(flash.torchOn, SessionClock.nowMs),
        );
      } else if (flash.unifiedTorchLevel != null) {
        final lvl = flash.unifiedTorchLevel!;
        if (lvl <= 0.0) {
          TorchService.setTorch(false);
        } else if (_torchLevelSteps > 1) {
          TorchService.setLevel(lvl);
        } else {
          TorchService.setTorch(true);
        }
      } else if (flash.punchActive) {
        // issue-128: precomputed step schedule — call platform torch ONLY on
        // step changes (attack, scheduled decay step, or force-off).
        final pending = flash.takePendingTorchLevel();
        if (pending != null) {
          _applyPunchTorchLevel(pending);
        }
      } else if (flash.fadeActive) {
        // issue-119: beat flash + slow fade on a dimmable torch.
        TorchService.setLevel(
          quantiseTorchLevel(flash.torchLevel, _torchLevelSteps),
        );
      } else if (_torchFollow && _torchLevelSteps > 1 && _show != null) {
        final level = _follow.step(
          on: flash.active,
          light: _show!.light,
          punch: _show!.litPunch,
          steps: _torchLevelSteps,
          heatOk: thermal.allowRearTorch, // the first branch cuts too
        );
        TorchService.setLevel(level); // 0 = off
      } else {
        TorchService.setTorch(flash.active);
      }
    }
  }

  void _applyPunchTorchLevel(double level) {
    // Comfort mode's torch is driven only by the slowed on/off above.
    if (_careful) return;
    if (level <= 0.0) {
      TorchService.setTorch(false);
      return;
    }
    if (_torchLevelSteps > 1) {
      TorchService.setLevel(level);
    } else {
      TorchService.setTorch(true);
    }
  }

  void _onUdpPacket(BinaryPacket packet) {
    if (!mounted) return;

    // Security: source allowlisting for client mode.
    // Once we have an allowed host address, reject any syncTick/settingsSync/
    // showPhase/audienceCmd that arrives from a different source to prevent
    // injection attacks from other devices on the same network.
    if (widget.role == VisualizerRole.client) {
      final src = packet.sourceAddress ?? packet.nanPeerId;
      // The host is also reachable via its NAN data-path IPv6, which differs
      // from the joinAck source (NAN peer ID). Without this, every sync tick
      // arriving over the NAN data path would be dropped by the allowlist.
      final hostNanIpv6 = _groupRepo.hostNanIpv6;
      if (_allowedHostAddress != null &&
          src != null &&
          src != _allowedHostAddress &&
          (hostNanIpv6 == null || src != hostNanIpv6)) {
        // Allow joinAck/joinReject through regardless — needed for rejoin flow.
        if (packet.type != PacketType.joinAck &&
            packet.type != PacketType.joinReject) {
          return;
        }
      }
      // Opportunistically learn the host address from the first syncTick if not
      // already set (covers NAN data path where no IP was in the joinAck).
      if (_allowedHostAddress == null &&
          src != null &&
          packet.type == PacketType.syncTick) {
        _allowedHostAddress = src;
        _groupRepo.updateHostAddress(src);
      }
    }

    if (packet.type == PacketType.syncTick) {
      _resetHeartbeatTimeout();
      _syncTickCount++; // diagnostic: proves the client is receiving the grid feed
      if (_syncTel.telemetryEnabled && widget.role == VisualizerRole.client) {
        _noteSyncRx(packet);
      }

      // Multi-channel dedupe + stale-drop. The host delivers every tick over
      // up to three channels at once (NAN UDP + unicast + broadcast fallback),
      // so the same sequence arrives 2–3×. Re-processing a duplicate wastes
      // the whole parse + effect pipeline per copy, and an out-of-order tick
      // (older seq arriving after a newer one via a slower channel) would
      // rewind beat phase / grid state for a frame. First copy wins — it came
      // over the fastest channel, which is also the best clock-sync sample.
      // A backward jump beyond _seqReorderWindow means the host restarted
      // (sequence reset) — accept it and restart its timeline. The window used
      // to be 1000 packets, which dropped a restarted host's ticks for ~40 s
      // whenever the old host had sent fewer than ~1000 + its new count; a
      // straggler more than 64 packets (~2.5 s) late is useless anyway.
      final seq = packet.sequence;
      if (_lastReceivedSequence > 0) {
        if (seq == _lastReceivedSequence) return; // duplicate channel copy
        if (seq < _lastReceivedSequence) {
          if (_lastReceivedSequence - seq <= _seqReorderWindow) {
            return; // stale out-of-order copy from a slower channel
          }
          _packetLossCount = 0; // host restart — reset gap tracking
          _resetHostTimeline();
        } else if (seq > _lastReceivedSequence + 1) {
          _packetLossCount += seq - _lastReceivedSequence - 1;
        }
      }
      _lastReceivedSequence = seq;
      if (_syncTel.telemetryEnabled) {
        _syncTel.noteTick(
          SyncTelemetry.channelOf(
            sourceAddress: packet.sourceAddress,
            nanPeerId: packet.nanPeerId,
          ),
        );
      }

      // Parse sync payload: audio features + host beat data
      final analyzed = _parseSyncPayload(
        packet.payload,
        receivedAtMs: packet.receivedAtMs,
      );
      if (analyzed != null) {
        _onAnalyzedData(analyzed);
      }
    } else if (packet.type == PacketType.heartbeat) {
      _resetHeartbeatTimeout();
    } else if (packet.type == PacketType.timeSyncPong &&
        widget.role == VisualizerRole.client) {
      // ts2: stamp t3 immediately — every ms of handler delay would inflate
      // the measured rtt and skew the offset. Source already allowlisted above.
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final localRecvMs =
          (_groupRepo.netLowLatency ? packet.receivedAtMs : null) ?? nowMs;
      final pong = TimeSync.parsePong(packet.payload);
      if (pong != null) {
        _timeSync.addPongSample(
          clientTxMs: pong.clientTxMs,
          hostRxMs: pong.hostRxMs,
          hostTxMs: pong.hostTxMs,
          localRecvMs: localRecvMs,
        );
      }
    } else if (packet.type == PacketType.settingsSync &&
        widget.role == VisualizerRole.client) {
      _resetHeartbeatTimeout();
      _applyHostSettings(packet.payload);
    } else if (packet.type == PacketType.joinAck &&
        widget.role == VisualizerRole.client) {
      // Host accepted our rejoin request — clear the disconnected overlay.
      // Refresh allowed host address in case the host's IP changed (e.g. restart).
      // Hosts broadcast every ACK, so with two rooms on one LAN this branch
      // also sees the other room's ACKs. Only our room's ACK may re-pin the
      // host — otherwise every join in room B moved room A's guests onto B.
      if (!_ackIsForOurRoom(packet.payload)) return;
      final rejoinSrc = packet.sourceAddress ?? packet.nanPeerId;
      if (rejoinSrc != null && rejoinSrc != _allowedHostAddress) {
        // Host identity changed (restart / new IP) — two-way samples measured
        // against the old host would poison the min-RTT window. Re-arm the join
        // burst so the new host is re-converged in <1 s, not at the slow 1/s
        // drift interval (the ping timer keeps running; only the counter gates
        // burst vs interval spacing). The one-way offset, grid, swap-index
        // seed and sequence tracking belong to the old host too.
        _resetHostTimeline();
        _allowedHostAddress = rejoinSrc;
        _groupRepo.updateHostAddress(rejoinSrc);
      }
      _resetHeartbeatTimeout();
    } else if (packet.type == PacketType.showPhase &&
        widget.role == VisualizerRole.client) {
      _resetHeartbeatTimeout();
      if (packet.payload.length >= 2) {
        final newPhase = packet.payload[0].clamp(0, 3);
        final newHolding = packet.payload[1].clamp(0, 1);
        if (newPhase != 1) _guestLightOff();
        setState(() {
          _guestPhase = newPhase;
          // Update holdingEffect live so branding/dark choice is always current
          if (widget.session != null) {
            // We can't mutate session; store locally in the screen state
            _liveHoldingEffect = newHolding;
          }
        });
      }
    }
  }

  /// True when a joinAck payload names this guest's room. Compared on the
  /// event code (the `room_` prefix stripped, case-insensitive) — the form the
  /// join screen uses.
  bool _ackIsForOurRoom(Uint8List payload) {
    final session = widget.session;
    if (session == null) return false;
    try {
      final map =
          dart_convert.jsonDecode(dart_convert.utf8.decode(payload))
              as Map<String, dynamic>;
      final ackRoomId = map['roomId'];
      if (ackRoomId is! String) return false;
      String code(String id) =>
          (id.startsWith('room_') ? id.substring(5) : id).toUpperCase();
      return code(ackRoomId) == code(session.roomId) ||
          code(ackRoomId) == session.eventCode.toUpperCase();
    } catch (_) {
      return false;
    }
  }


  /// Every field [_AudienceOverlay] reads has the type it casts to.


  /// Smooth incoming sync features to reduce network jitter.
  /// Onset and peak are kept sharp (transients), while envelope,
  /// bands, and RMS are interpolated for visual smoothness.
  AudioFeatures _smoothSyncFeatures(AudioFeatures current) {
    final prev = _lastFeatures;
    if (prev == null) return current;

    // 70% new data, 30% previous — interpolate smoothly to hide sync jitter
    const alpha = 0.7;
    const inv = 1.0 - alpha;
    final prevBands = prev.bands;
    final curBands = current.bands;
    final blen = curBands.length;
    // Reuse band allocation only when lengths match (avoids List.generate)
    final smoothedBands = (prevBands.length == blen)
        ? List<double>.generate(
            blen,
            (i) => prevBands[i] * inv + curBands[i] * alpha,
            growable: false,
          )
        : curBands;

    return AudioFeatures(
      env: prev.env * inv + current.env * alpha,
      onset: current.onset, // Keep transients sharp
      bands: smoothedBands,
      rms: prev.rms * inv + current.rms * alpha,
      peak: current.peak, // Keep peaks sharp
      timestamp: current.timestamp,
      spectralCentroid: current.spectralCentroid,
      spectralFlux: current.spectralFlux,
    );
  }

  /// Serialize current settings and broadcast to all clients (host only).
  /// Wire format: [Palette:U8][Style:U8][C1:U32LE][C2:U32LE][C3:U32LE][AllowGuestEffects:U8][BrandAmp:U8][InvertHalf:U8] = 17 bytes.
  /// Byte 16 = 1 when the host chose "Half opposite" (issue-104); older
  /// clients read at most 16 bytes and ignore it.
  /// Byte 15 = round(brandAmplitude*100) clamped 3..10 (chroma delta 0.03–0.10);
  /// older clients ignore it (they read only the first 15 bytes).
  void _sendSettingsSync(VisualizerSettings s) {
    // Byte 16 only when "Half opposite" is on: flags-off packets stay 16 bytes.
    final buf = Uint8List(_invertHalfOn ? 17 : 16);
    final view = ByteData.view(buf.buffer);
    buf[0] = s.palette.index;
    buf[1] = s.style.index;
    view.setUint32(2, s.customColor1?.toARGB32() ?? 0, Endian.little);
    view.setUint32(6, s.customColor2?.toARGB32() ?? 0, Endian.little);
    view.setUint32(10, s.customColor3?.toARGB32() ?? 0, Endian.little);
    buf[14] = _guestEffectsAllowed ? 1 : 0;
    buf[15] = (_brandAmplitude * 100).round().clamp(3, 10);
    if (_invertHalfOn) buf[16] = 1;
    _groupRepo.sendSyncPacket(
      BinaryPacket(type: PacketType.settingsSync, payload: buf),
    );
  }

  /// Apply settings received from host (client only).
  /// Palette always follows host. Style follows host only when guest effects are OFF.
  void _applyHostSettings(Uint8List payload) {
    if (payload.length < 14) return;
    final view = ByteData.sublistView(payload);
    final paletteIdx = payload[0].clamp(0, ColorPalette.values.length - 1);
    final styleIdx = payload[1].clamp(0, EffectStyle.values.length - 1);
    final palette = ColorPalette.values[paletteIdx];
    final style = EffectStyle.values[styleIdx];
    final c1 = view.getUint32(2, Endian.little);
    final c2 = view.getUint32(6, Endian.little);
    final c3 = view.getUint32(10, Endian.little);

    // Byte 14: live allowGuestEffects override (present in protocol v2 packets)
    if (payload.length >= 15) {
      setState(() => _guestEffectsAllowed = payload[14] != 0);
    }
    // Byte 15: host-tuned hidden-brand chroma amplitude (protocol v3+). Encoded
    // as round(amplitude*100), valid 3..10 ⇒ 0.03–0.10. Lets the host dial in
    // the camera-capture vs eye-invisibility tradeoff for the whole group.
    if (payload.length >= 16) {
      final amp = payload[15];
      if (amp >= 3 && amp <= 10) _brandAmplitude = amp / 100.0;
    }
    // Byte 16: host's "Half opposite" choice (issue-104).
    _invertHalfOn = payload.length >= 17 && payload[16] == 1;

    // The host's picks drive this show but are not the guest's own: nothing
    // here is stored (issue-26).
    final notifier = ref.read(appStateProvider.notifier);
    if (palette == ColorPalette.custom) {
      notifier.setCustomColors(
        Color(c1 != 0 ? c1 : 0xFFFFFFFF),
        Color(c2 != 0 ? c2 : 0xFFFFFFFF),
        color3: (c3 != 0 && c3 != 0xFFFFFFFF) ? Color(c3) : null,
        persist: false,
      );
    } else {
      notifier.setPalette(palette, persist: false);
    }
    // Follow host's style only if guest effects are locked (not allowed)
    if (!_guestEffectsAllowed) {
      notifier.setStyle(style, persist: false);
    }
  }

  /// Record a host SwapEffect flip and re-derive the broadcast grid.
  ///
  /// The host's swap cadence is adaptive (full / half-time / bar-only), so the
  /// spacing between flips is ~N beats. We snap that spacing to a whole-beat
  /// stride and bump the grid epoch whenever it changes, which tells clients
  /// to re-anchor their schedule rather than interpolate across the change.
  /// True when the client has a usable shared grid to measure against: a clock
  /// offset, a ready schedule, a parity seed, and a recent grid update. A stale
  /// grid (host stopped broadcasting) drops out so we neither measure nor act on
  /// a frozen schedule. Independent of the kill switch — telemetry is captured
  /// even on a dark-launch build.
  bool get _gridMeasurable {
    if (!_hostClockReady || !_clientSwapScheduler.ready) return false;
    if (_gridSeedIndex < 0 || _lastGridUpdateMs == 0) return false;
    final ageMs = DateTime.now().millisecondsSinceEpoch - _lastGridUpdateMs;
    // Coast on a dead host feed (see _gridCoastMs): keep extrapolating the
    // last grid so the group keeps flipping together instead of freezing.
    return ageMs <= _gridCoastMs;
  }

  /// Grid received within the normal freshness window. Gates the spread
  /// telemetry: while coasting (fresh window exceeded but ≤ _gridCoastMs) the
  /// client still flips on the extrapolated grid, but its samples are
  /// by-construction divergent from a host that may have re-anchored during
  /// the outage — logging them would pollute the cross-device baseline.
  bool get _gridFresh {
    if (_lastGridUpdateMs == 0) return false;
    return DateTime.now().millisecondsSinceEpoch - _lastGridUpdateMs <=
        _gridStaleMs;
  }

  /// True when the client should actually drive swaps off the shared grid
  /// instead of the reactive packet-arrival mirror. The kill switch gates only
  /// the *action*; measurement always runs while [_gridMeasurable].
  bool get _gridActive =>
      !_groupRepo.basicLink.active && _gridSyncEnabled && _gridMeasurable;

  /// Never-freeze (CLAUDE.md rule 7): after the heartbeat timeout the client
  /// keeps flipping on the extrapolated grid until the coast ends
  /// (_gridCoastMs). In that window the 85 % black overlay would hide a show
  /// that is still running, so only the signal badge reports the lost link.
  /// Time-dependent (grid age) — read it from a _slowTicker builder.
  bool get _coastingThroughLoss {
    if (!_isConnectionLost || !_gridActive) return false;
    final eff = _currentEffect;
    return eff is SwapEffect && !eff.basicActive;
  }

  /// The connection-lost overlay: lost and nothing left to coast on.
  bool get _showLossOverlay => _isConnectionLost && !_coastingThroughLoss;

  /// issue-23: start/stop the debug click to match `sync_click_enabled`, then
  /// log the sync context. Group roles only.
  Future<void> _applySyncFlags() async {
    if (widget.role == VisualizerRole.solo || _isDisposed) return;
    _wifiAwareSupported ??=
        (await DeviceChecker.loadCachedProfile()).wifiAwareSupported;
    if (_deviceId == null) {
      _deviceId = await SupabaseService.getDeviceId();
      _syncTel.deviceId = _deviceId;
    }
    if (_isDisposed) return;
    if (_syncTel.clickFlagButUnlisted) {
      // The id to put into sync_click_devices for this phone.
      // Warning level: the field runbook (issue-24) reads these two lines
      // from logcat on release builds.
      AppLogger.w('Visualizer', 'sync click: device $_deviceId not listed');
    }
    if (_syncTel.clickEnabled && !_beatClick.running) {
      final hz = SyncTelemetry.toneHzFor(await DeviceAvatar.seed());
      if (_isDisposed) return;
      final started = await _beatClick.start(hz);
      // The session may have closed while the player was starting; its
      // stop() then saw nothing running.
      if (_isDisposed || _sessionClosed) {
        await _stopBeatClick();
        return;
      }
      if (started) {
        _clickToneHz = hz;
        AppLogger.w('Visualizer', 'sync click ON, tone $hz Hz, device $_deviceId');
      }
    } else if (!_syncTel.clickEnabled && _beatClick.running) {
      await _stopBeatClick();
    }
    _logSyncContext();
  }

  Future<void> _stopBeatClick() async {
    final clicks = await _beatClick.stop();
    if (clicks != null) {
      _syncTel.clicksPlayed(
        played: clicks.played,
        late: clicks.late,
        dead: clicks.dead,
      );
    }
  }

  void _logSyncContext() {
    if (!_syncTel.telemetryEnabled || widget.role == VisualizerRole.solo) {
      return;
    }
    final ctx = <String, Object?>{
      'role': widget.role.name,
      if (_wifiAwareSupported != null) 'nan': _wifiAwareSupported! ? 1 : 0,
      'locks': NetworkLockService.heldLocks,
      'tone': ?_clickToneHz,
      // issue-100: which channels the room / discovery actually brought up.
      'room': _groupRepo.roomStatus.toMap(
        host: widget.role == VisualizerRole.host,
      ),
    };
    // Config refreshes call this again: log only what changed.
    final key = ctx.toString();
    if (key == _lastSyncCtx || !_sessionEventLogger.isStarted) return;
    _lastSyncCtx = key;
    _sessionEventLogger.logSyncContext(ctx);
  }

  /// issue-24: one host sync tick arrived (any copy, any channel).
  void _noteSyncRx(BinaryPacket packet) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final recvMs =
        (_groupRepo.netLowLatency ? packet.receivedAtMs : null) ?? nowMs;
    _syncTel.noteSyncTick(
      packet,
      recvMs: recvMs,
      hostClock: _hostClockReady ? _hostClockTime : null,
      ageClock: _timeSync.ready ? 'ts2' : 'ow',
    );
  }

  /// Why the display is not following a fresh shared grid this frame, or null
  /// when it is. The unsynced-time telemetry of issue-23.
  String? _syncUnsyncReason() {
    final eff = _currentEffect;
    if (widget.role == VisualizerRole.host) {
      if (!_gridSyncEnabled) return 'off';
      if (eff is! SwapEffect) return 'eff';
      if (_groupRepo.basicLink.active || eff.basicActive) return 'basic';
      if (!_hostGridReady) return 'no_grid';
      return null;
    }
    if (_showLossOverlay) return 'lost';
    if (!_gridSyncEnabled) return 'off';
    if (eff is! SwapEffect) return 'eff';
    if (_groupRepo.basicLink.active || eff.basicActive) return 'basic';
    if (!_gridMeasurable) return 'no_grid';
    if (!_gridFresh) return 'coast';
    return null;
  }

  /// Per frame (group roles, issue-23 flags on): count unsynced time, detect
  /// a beat boundary of the shared grid, and on it record the beat's host
  /// time and queue the click [SyncTelemetry.clickDelayMs] later.
  void _syncBeatTick() {
    final localMs = DateTime.now().millisecondsSinceEpoch;
    _syncTel.frame(localMs, _syncUnsyncReason());
    final isHost = widget.role == VisualizerRole.host;
    final scheduler = isHost ? _hostSwapScheduler : _clientSwapScheduler;
    if (!(isHost ? _hostGridReady : _gridMeasurable) || !scheduler.ready) {
      return;
    }
    final hostMs = isHost ? localMs : _hostClockTime(localMs).round();
    final crossed = _syncTel.beatAt(
      hostMs: hostMs,
      beatIndex: scheduler.currentBeatIndex(hostMs),
      epoch: scheduler.epoch,
    );
    if (!crossed) return;
    if (!isHost && _gridActive && _gridFresh) {
      _syncTel.firstSynced(localMs, _groupRepo.consumeJoinRequestedAtMs());
    }
    if (_syncTel.clickEnabled) {
      _beatClick.clickAt(localMs + SyncTelemetry.clickDelayMs);
    }
  }

  /// Per-frame client grid handler. Detects shared swap-boundary crossings on
  /// the host clock, advances the A/B colour parity, logs the crossing for the
  /// cross-device spread metric (always), and — only when the kill switch is on
  /// — flips the SwapEffect so the group swaps together. Seeded from the host's
  /// byte-75 state at grid install so the client stays in the host's A/B phase.
  void _handleClientGridTick(SwapEffect eff) {
    final localMs = DateTime.now().millisecondsSinceEpoch;
    final hostNow = _hostClockTime(localMs).round();
    final idx = _clientSwapScheduler.currentSwapIndex(hostNow);
    // A one-step drop is one-way-clock jitter at a boundary (the offset floor
    // snaps down a few ms) — acting on it would toggle A/B back and forth, the
    // "device changes / skips on its own" artifact, so hold. A drop of two or
    // more is a new timeline (host restart / host change / re-anchor the epoch
    // check missed) — adopt it instead of freezing until the old high-water
    // index comes round again. See SwapScheduler.shouldAct.
    if (!SwapScheduler.shouldAct(idx, _gridSeedIndex)) return;
    // Absolute parity: colour is a pure function of the swap index, so it is
    // immune to a missed boundary or an index skip — both host and client land
    // on the SAME colour for the SAME interval. (Relative stepping could invert
    // permanently if the seed was captured off-by-one across the host→client
    // flight.) _gridSeedIndex is the last index acted on, for the jitter
    // guard + once-per-boundary flip.
    final showingA = _gridAnchorShowingA ^ idx.isOdd;
    _gridSeedIndex = idx;
    // Telemetry first (dark-launch baseline), then the gated action. Skipped
    // while coasting on a stale grid — see _gridFresh.
    if (_gridFresh) {
      _sessionEventLogger.logGridSwap(
        localMs: localMs,
        hostMs: hostNow,
        epoch: _gridSeedEpoch,
        swapIndex: idx,
      );
    }
    if (_gridSyncEnabled && !eff.basicActive) {
      eff.applyHostSwap(showingA, nowMs: localMs);
    }
  }

  /// True once the host has a usable grid (bpm locked + anchored). Mirrors the
  /// client's [_gridMeasurable]; gates both the boundary telemetry and the
  /// gated display flip.
  bool get _hostGridReady =>
      _hostSwapScheduler.ready && _hostGridSteer.anchorMs != 0;

  /// True when the host should drive its OWN display off the shared grid instead
  /// of the reactive gauntlet. The kill switch gates the action; the grid is
  /// always steered + measured while [_hostGridReady].
  bool get _gridActiveHost =>
      !_groupRepo.basicLink.active && _gridSyncEnabled && _hostGridReady;

  /// Detection-steered host grid. bpm + musical stride come from the analyzed
  /// beat stream (so cadence still tracks the music exactly as the reactive
  /// path would); the anchor fixes the shared timeline. A stride change bumps
  /// the epoch and re-anchors so every follower's swap index resets together.
  void _steerHostGrid(AnalyzedAudio analyzed, int nowMs) {
    final bpm = analyzed.bpm;
    final isSearching = analyzed.beatClockState == BeatConfidence.searching;
    final isSilent = _isSilent || analyzed.raw.rms < 0.005;

    // Reset host grid when clock has no lock or audio is silent.
    // Prevents running an open-loop flywheel in silence.
    if (isSearching || isSilent || !(bpm > 0) || !bpm.isFinite) {
      if (_hostGridReady) {
        _hostSwapScheduler.reset();
        _hostGridSteer.reset();
        _hostGridSeedIndex = 0;
      }
      return;
    }
    final eff = _currentEffect;
    // sl_stride: the section level's stride (1/2/4) overrides the tempo band.
    final slStride = eff is SwapEffect ? eff.sectionStrideOverride : null;
    final stride =
        slStride ??
        (eff is SwapEffect
            ? eff.gridStride(bpm, _hostGridSteer.stride)
            : _hostGridSteer.stride);
    // Anchors land on the next PREDICTED beat (msToNextBeat), which also hands
    // every follower ~one beat of scheduling lead ≫ network latency.
    final reseed = _hostGridSteer.update(
      nowMs: nowMs,
      bpm: bpm,
      msToNextBeat: analyzed.msToNextBeat,
      stride: stride,
      locked: analyzed.beatClockState == BeatConfidence.locked,
      beatInBar: analyzed.beatInBar,
      beatsPerBar: analyzed.beatsPerBar,
      sectionStride: eff is SwapEffect && eff.sectionStrideEnabled,
    );
    // Same int anchor + the same bpm byte 44 carries, so the host flips off
    // exactly the grid its followers reconstruct.
    _hostSwapScheduler.updateGrid(
      bpm: bpm,
      anchorHostMs: _hostGridSteer.anchorMs,
      swapStride: _hostGridSteer.stride,
      epoch: _hostGridSteer.epoch,
      paletteSeed: 0,
    );
    if (reseed) {
      _hostGridSeedIndex = _hostSwapScheduler.currentSwapIndex(nowMs);
    }
  }

  /// Per-frame host grid handler (mirror of [_handleClientGridTick]). The host
  /// IS the clock reference (offset 0 → hostMs == nowMs), so it reads its own
  /// scheduler at wall-clock time, advances A/B parity per boundary crossed,
  /// logs the crossing for the cross-device spread metric (always), and — only
  /// when the kill switch is on — flips the SwapEffect so the host shows the
  /// same colour at the same host-clock instant as every client.
  void _handleHostGridTick(SwapEffect eff) {
    if (_isSilent || eff.isSilent || !_hostGridReady || !_gridActiveHost) {
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final idx = _hostSwapScheduler.currentSwapIndex(nowMs);
    // Same rule as the client: hold on a one-step drop (anchor rounding at a
    // boundary), adopt a drop of two or more (wall-clock step back, or a
    // legacy bpm change that moved the index without an epoch bump).
    if (!SwapScheduler.shouldAct(idx, _hostGridSeedIndex)) return;
    final steps = idx - _hostGridSeedIndex;
    final showingA = (steps & 1) == 0
        ? _hostGridSeedShowingA
        : !_hostGridSeedShowingA;
    _hostGridSeedIndex = idx;
    _hostGridSeedShowingA = showingA;
    _sessionEventLogger.logGridSwap(
      localMs: nowMs,
      hostMs: nowMs,
      epoch: _hostGridSteer.epoch,
      swapIndex: idx,
    );
    if (_gridSyncEnabled && !eff.basicActive) {
      eff.applyHostSwap(showingA, nowMs: nowMs);
    }
  }

  /// Build sync payload into the pre-allocated 61-byte buffer.
  /// Format: [AudioFeatures:44][BPM:F32][BeatPhase:F32][BPMConfidence:F32][EnergyLevel:F32][IsBeat:U8]
  /// Zero allocations in the hot path.
  Uint8List _buildSyncPayload(AnalyzedAudio analyzed) {
    // v1 core (bytes 0..61) — unchanged layout so pre-v2 clients still parse.
    analyzed.raw.toRawBytesInto(_syncPayloadBuf);
    _syncPayloadFloat[0] = analyzed.bpm;
    _syncPayloadFloat[1] = analyzed.beatPhase;
    _syncPayloadFloat[2] = analyzed.bpmConfidence;
    _syncPayloadFloat[3] = analyzed.energyLevel;
    _syncPayloadBuf.setRange(44, 60, _syncPayloadFloat.buffer.asUint8List());
    _syncPayloadBuf[60] = analyzed.isBeat ? 1 : 0;

    // v2 extension (bytes 61..75). A legacy v1 client stops reading at 61.
    _syncPayloadBuf[61] = _syncVersion;
    _syncPayloadExtFloat[0] = analyzed.msToNextBeat.clamp(0.0, 5000.0);
    _syncPayloadExtFloat[1] = analyzed.flywheelPhase.clamp(0.0, 1.0);
    _syncPayloadBuf.setRange(62, 70, _syncPayloadExtFloat.buffer.asUint8List());
    // barIndex is monotonic and never reset during a session, so wrap at u16.
    final barIdx = analyzed.barIndex & 0xFFFF;
    _syncPayloadBuf[70] = barIdx & 0xFF;
    _syncPayloadBuf[71] = (barIdx >> 8) & 0xFF;
    _syncPayloadBuf[72] = analyzed.beatInBar & 0xFF;
    _syncPayloadBuf[73] = analyzed.musicalSection.index & 0xFF;
    var flags = 0;
    if (analyzed.isDownbeat) flags |= 0x01;
    if (analyzed.isDropEdge) flags |= 0x02;
    // Bits 2..3: beat-clock state. Without it a client's AnalyzedAudio fell
    // back to `searching` and every non-Basic effect ran its untrusted path
    // while the host ran the trusted one. Kill switch writes wire 0, which
    // decodes to `searching` — bit-exact with every build before this one.
    if (_gsStateSync) flags |= encodeClockStateBits(analyzed.beatClockState);

    // One host-time sample for BOTH the swap byte and the grid descriptor so
    // they can never land in different swap intervals (see byte-75 note below).
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // issue-123 step 4 (shc_enabled, Pulse / Flash on screen): the beat
    // fields come from the ShowClock, the beat this phone shows. bpm (byte
    // 44) stays the analyzer's: it steers the shared swap grid with the
    // host's anchor. Basic keeps today's payload byte for byte.
    final shcFields =
        _showClock.enabled &&
            _conductor.enabled &&
            _currentEffect is! SwapEffect
        ? _showClock.syncFields(
            tickAudioMs: _shcTickAudioMs,
            tickWallMs: _shcTickWallMs,
            wallNowMs: nowMs,
          )
        : null;
    final hostHold =
        _show != null && (_show!.locked || _show!.holds || _show!.over);
    if (hostHold) {
      flags &= ~0x02; // suppress drop edge while host holds
    }
    if (shcFields != null) {
      flags = writeShowClockBeat(
        _syncPayloadBuf,
        phase: shcFields.phase,
        msToNext: shcFields.msToNext,
        isBeat: _showClock.beatThisFrame,
        downbeat: _showClock.onDownbeat,
        flags: flags,
        hold: hostHold,
      );
      if (!hostHold && _conductor.lastFrame?.isAccentBeat == true) {
        flags |= _kShowClockAccentFlag;
      }
    } else if (hostHold) {
      // Suppress raw beats while holding (e.g. Flash or non-shc host) and
      // advertise the hold bit so inverted guests turn OFF immediately.
      _syncPayloadBuf[60] = 0;
      flags = (flags & ~0x01) | kShowHoldFlag;
    }
    _syncPayloadBuf[74] = flags;

    // v0x03: host's authoritative SwapEffect colour. Clients mirror this so the
    // whole group flips colour together; only SwapEffect (basic) uses it.
    //
    // In grid-follow mode derive the bit from the host scheduler at nowMs — the
    // SAME instant the grid descriptor below is stamped with — instead of from
    // eff.isShowingA. eff is flipped by the render ticker at the PREVIOUS vsync,
    // so eff and the descriptor's hostTimeMs can fall in different swap
    // intervals. The client recovers the absolute A/B parity as
    // byte75 ^ currentSwapIndex(hostTimeMs); a straddle there inverts one phone
    // for a single interval — the brief "phones disagree then re-sync" artifact.
    // Sampling both off nowMs makes them coherent by construction.
    final eff = _currentEffect;
    final bool showingA;
    if (_gridActiveHost) {
      final idx = _hostSwapScheduler.currentSwapIndex(nowMs);
      showingA = _hostGridSeedShowingA ^ (idx - _hostGridSeedIndex).isOdd;
    } else {
      showingA = eff is SwapEffect ? eff.isShowingA : true;
    }
    _syncPayloadBuf[75] = encodeSyncTickByte75(
      showingA: showingA,
      torchOn: eff is FlashEffect && eff.syncTorchBit,
      torchStateValid: eff is FlashEffect,
      flashAccentMask: eff is FlashEffect ? eff.syncAccentMask : 0,
    );

    // v0x04: host's absolute screen brightness. Clients follow this so the same
    // colour renders at the same brightness across the group → same shade.
    // Painted alone, the host still sends the number a panel would get: a
    // guest that just joined, or one dropped from the roster, keeps its level.
    final wide = _wideLightShow;
    final shared = wide != null ? _showPanelBrightness(wide) : _smoothBrightness;
    _syncPayloadBuf[76] = (shared.clamp(0.0, 1.0) * 255).round();

    // v0x05: shared swap-grid descriptor (bytes 77..97). Length-guarded tail.
    // bpm/stride/anchor are steered every frame in _steerHostGrid; here we just
    // serialise the current descriptor. Boundary telemetry is logged from
    // _handleHostGridTick (the same scheduler the host display flips off).
    // v0x06 tail: the host's own effective fire lead, so the group fires on
    // one anticipation instead of each phone's independently-converged loop.
    // Only a SwapEffect host has a lead to share; anything else publishes the
    // sentinel and clients keep adapting locally.
    GridDescriptor(
      hostTimeMs: nowMs,
      anchorHostMs: _hostGridSteer.anchorMs != 0
          ? _hostGridSteer.anchorMs
          : nowMs,
      swapStride: _hostGridSteer.stride,
      paletteSeed: 0,
      epoch: _hostGridSteer.epoch,
      // The SHARED half only. The other half is this host's own device offset,
      // which is not a property of the group and must never be published as if
      // it were — a client comparing its own offset against the host's would
      // reject a perfectly good lead (or accept a bad one) for a reason that
      // has nothing to do with the music.
      hostLeadMs: eff is SwapEffect
          ? eff.sharedFireLeadMs.round()
          : GridDescriptor.kLeadUnavailable,
    ).writeInto(_syncPayloadBuf, GridDescriptor.syncTickOffset);
    final secIdx = GridDescriptor.syncTickOffset + GridDescriptor.byteLengthV2;
    final swapWire = eff is SwapEffect ? eff.sectionLevelWire : 0;
    _syncPayloadBuf[secIdx] =
        (swapWire & 0x0F) | SectionLevel.encodeDynRateBits(_sectionLevel.rawDynRate);
    // [100..102) (issue-129): u16 LE ShowClock.pos (0xFFFF = unavailable).
    // Write unavailable while host holds so PulseV2Engine never spawns rings
    // from an advancing beatIdx when isBeat is suppressed.
    final shcPos = (!hostHold && shcFields != null && _showClock.pos >= 0)
        ? (_showClock.pos & 0xFFFF)
        : 0xFFFF;
    _syncPayloadBuf[secIdx + 1] = shcPos & 0xFF;
    _syncPayloadBuf[secIdx + 2] = (shcPos >> 8) & 0xFF;

    return _syncPayloadBuf;
  }

  /// Parse sync payload from host. Returns AnalyzedAudio with host's beat data.
  /// Falls back to local analysis if payload is old format (no beat data).
  AnalyzedAudio? _parseSyncPayload(Uint8List payload, {int? receivedAtMs}) {
    _syncHostShcBeat = false;
    _syncHostHold = false;
    _syncHostBeatIdx = null;
    _syncHostAccent = null;
    _syncHostSection = null;
    if (payload.length < 44) return null;

    final features = AudioFeatures.fromRawBytes(payload);
    final smoothed = _smoothSyncFeatures(features);

    // Check if payload includes beat data (44 + 17 = 61 bytes for new format)
    final audioSize = payload.length >= 61 ? 44 : payload.length;

    if (payload.length >= audioSize + 17) {
      // v1 beat block: use host's beat data directly.
      final beatView = ByteData.sublistView(payload, audioSize, audioSize + 17);
      // Sanitize every host-supplied float: a malformed packet carrying NaN/Inf
      // would otherwise propagate into beat-interval math and the render loop.
      double sf(int offset, double lo, double hi) {
        final v = beatView.getFloat32(offset, Endian.little);
        if (v.isNaN || v.isInfinite) return lo;
        return v.clamp(lo, hi);
      }

      final bpm = sf(0, 0.0, 300.0);
      final beatPhase = sf(4, 0.0, 1.0);
      final bpmConfidence = sf(8, 0.0, 1.0);
      final energyLevel = sf(12, 0.0, 1.0);
      final isBeat = beatView.getUint8(16) == 1;

      // v2 extension block: musical structure + flywheel hints.
      // Version byte at [61]; older hosts will omit it entirely.
      var msToNextBeat = 0.0;
      var flywheelPhase = beatPhase.toDouble();
      var barIndex = 0;
      var beatInBar = 0;
      var musicalSection = 0;
      var isDownbeat = false;
      var isDropEdge = false;
      var beatClockState = BeatConfidence.searching;
      var shcBeat = false;
      if (payload.length >= audioSize + 17 + 14 &&
          payload[audioSize + 17] >= 2 &&
          payload[audioSize + 17] <= 4) {
        final extBase = audioSize + 17 + 1;
        final extView = ByteData.sublistView(payload, extBase, extBase + 13);
        final rawMsToNext = extView.getFloat32(0, Endian.little);
        final rawFlywheel = extView.getFloat32(4, Endian.little);
        msToNextBeat = (rawMsToNext.isNaN || rawMsToNext.isInfinite)
            ? 0.0
            : rawMsToNext.clamp(0.0, 10000.0);
        flywheelPhase = (rawFlywheel.isNaN || rawFlywheel.isInfinite)
            ? beatPhase.toDouble()
            : rawFlywheel.clamp(0.0, 1.0);
        barIndex = extView.getUint16(8, Endian.little);
        beatInBar = extView.getUint8(10);
        musicalSection = extView.getUint8(11);
        final flags = extView.getUint8(12);
        isDownbeat = (flags & 0x01) != 0;
        isDropEdge = (flags & 0x02) != 0;
        beatClockState = decodeClockStateBits(flags);
        shcBeat = (flags & kShowClockBeatFlag) != 0;
        _syncHostHold = decodeShowHoldFlag(flags);
        const secIdx = GridDescriptor.syncTickOffset + GridDescriptor.byteLengthV2;
        _syncHostAccent = (shcBeat && !_syncHostHold && payload.length >= secIdx + 3)
            ? ((flags & _kShowClockAccentFlag) != 0)
            : null;
        if (payload.length > secIdx) {
          _syncHostSection = SectionLevel.decodeDynRateBits(payload[secIdx]);
        }
        if (shcBeat && !_syncHostHold && payload.length >= secIdx + 3) {
          final rawPos = payload[secIdx + 1] | (payload[secIdx + 2] << 8);
          _syncHostBeatIdx = rawPos != 0xFFFF ? rawPos : null;
        }

        // v0x03: host's authoritative SwapEffect colour + Flash torch bits.
        final swapIdx = extBase + 13;
        if (payload.length > swapIdx) {
          final b75 = decodeSyncTickByte75(payload[swapIdx]);
          _syncHostShowingA = b75.showingA;
          if (b75.torchOn != _syncHostTorchOn) {
            _syncHostTorchChangedMs = DateTime.now().millisecondsSinceEpoch;
          }
          _syncHostTorchOn = b75.torchOn;
          _syncHostTorchValid = b75.torchStateValid;
          _syncHostAccentMask = b75.flashAccentMask;
        }
        // v0x04: host's screen brightness (0..1 of OS brightness).
        final brightnessIdx = extBase + 14;
        if (payload.length > brightnessIdx) {
          _syncHostBrightness = payload[brightnessIdx] / 255.0;
        }
        // v0x05: shared swap-grid descriptor (length-guarded tail). Feed it
        // into the client scheduler so a future render switch can flip on the
        // shared host clock instead of on packet arrival.
        // Same offset the builder writes at (brightnessIdx + 1 = 77 for
        // every payload long enough to carry a descriptor).
        const gridIdx = GridDescriptor.syncTickOffset;
        if (bpm > 0 && payload.length >= gridIdx + GridDescriptor.byteLength) {
          // Take the v0x06 lead tail when the host sent it; a pre-v0x06 host
          // simply yields a 20-byte view and hostLeadMs == null.
          final gridEnd =
              payload.length >= gridIdx + GridDescriptor.byteLengthV2
              ? gridIdx + GridDescriptor.byteLengthV2
              : gridIdx + GridDescriptor.byteLength;
          final grid = GridDescriptor.fromBytes(
            Uint8List.sublistView(payload, gridIdx, gridEnd),
          );
          if (grid != null) {
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            final localRecvMs =
                (_groupRepo.netLowLatency ? receivedAtMs : null) ?? nowMs;
            // One-way clock sync: every syncTick already carries the host's send
            // time, so derive the offset from the stream we already receive
            // reliably — no fragile ping/pong round-trip, no extra traffic.
            _clockSync.addOneWaySample(grid.hostTimeMs, localRecvMs);
            // issue-106: the host's next beat in host time, from its raw
            // msToNextBeat (not the anchor, which drifts with hgs off).
            if (_acousticLag.enabled && msToNextBeat > 0) {
              _acousticLag.onHostReference(
                hostNextBeatMs: grid.hostTimeMs + msToNextBeat,
                beatMs: 60000 / bpm,
                localRecvMs: localRecvMs,
                locked: beatClockState != BeatConfidence.searching &&
                    bpmConfidence >= 0.35,
              );
            }
            _clientSwapScheduler.updateGrid(
              bpm: bpm.toDouble(),
              anchorHostMs: grid.anchorHostMs,
              swapStride: grid.swapStride,
              epoch: grid.epoch,
              paletteSeed: grid.paletteSeed,
            );
            _lastGridUpdateMs = nowMs;
            // Group fire-lead coherence (gs_shared_lead_enabled): hand the
            // host's lead to our SwapEffect, which adopts it within ±maxDev of
            // its own and freezes its local loop. Null (old host / non-Swap
            // host effect) restores fully local adaptation.
            final eff = _currentEffect;
            if (eff is SwapEffect) {
              eff.hostFireLeadMs = grid.hostLeadMs?.toDouble();
              // [99] host colour jump; a shorter (older) host payload ⇒ 0 ⇒
              // the client decides locally.
              final jumpIdx = gridIdx + GridDescriptor.byteLengthV2;
              eff.applyHostJump(
                payload.length > jumpIdx ? payload[jumpIdx] : 0,
              );
            }
            // Recover the ABSOLUTE A/B phase bit every packet. byte-75 is the
            // host's colour at its SEND instant (grid.hostTimeMs, host time), so
            // index it by the host's OWN send index — both in host time, so the
            // network flight can't shift the parity by a boundary (the bug that
            // left a client stranded on the inverse colour). anchorBit is then
            // colour-at-even-index = byte75 ^ (sendIdx.isOdd); the render tick
            // derives every interval's colour from it purely on the swap index.
            final sendIdx = _clientSwapScheduler.currentSwapIndex(
              grid.hostTimeMs,
            );
            _gridAnchorShowingA = (_syncHostShowingA ?? true) ^ sendIdx.isOdd;
            // Reset the forward-only high-water index only on first install /
            // re-anchor — between epochs the render ticker advances it itself.
            if ((grid.epoch != _gridSeedEpoch || _gridSeedIndex < 0) &&
                _hostClockReady) {
              final hostNow = _hostClockTime(_lastGridUpdateMs).round();
              _gridSeedIndex = _clientSwapScheduler.currentSwapIndex(hostNow);
              _gridSeedEpoch = grid.epoch;
            }
          }
        }
      }

      // Latency compensation: the host's phase describes where the show was
      // when the packet left. By the time the client renders it, the host has
      // already moved on by ~one-way network latency, so we advance the phase
      // by _syncNetworkLeadMs. This lines up continuous beat-driven motion with
      // the host in real time. (Discrete isBeat flashes remain time-of-flight
      // bound — they can only fire when their packet arrives.)
      final beatIntervalMs = bpm > 0 ? 60000.0 / bpm : 0.0;
      final leadPhase = beatIntervalMs > 0
          ? _syncNetworkLeadMs / beatIntervalMs
          : 0.0;
      final compBeatPhase = beatIntervalMs > 0
          ? (beatPhase + leadPhase) % 1.0
          : beatPhase.toDouble();
      final compFlywheel = beatIntervalMs > 0
          ? (flywheelPhase + leadPhase) % 1.0
          : flywheelPhase;
      final compMsToNext = (msToNextBeat - _syncNetworkLeadMs).clamp(
        0.0,
        10000.0,
      );

      // Store beat phase metadata for render-tick interpolation. The v2
      // flywheelPhase equals beatPhase for current hosts, but we keep the
      // separate variable so a future host can send a smoother flywheel
      // without breaking the client-side extrapolator here.
      _syncBeatPhase = compFlywheel;
      _syncBeatIntervalMs = beatIntervalMs;
      _syncBeatPhaseReceivedAtMs = DateTime.now().millisecondsSinceEpoch;

      // Still run auto-gain locally for display normalization.
      final localAnalyzed = _audioController.analyzer.analyze(smoothed);

      // Clamp the section index defensively in case a future host adds
      // values we do not know about — unknown → steady.
      final safeSection =
          musicalSection >= 0 && musicalSection < MusicalSection.values.length
          ? MusicalSection.values[musicalSection]
          : MusicalSection.steady;

      _syncHostShcBeat = shcBeat;
      final effectiveIsBeat = isBeat && !_syncHostHold;
      return AnalyzedAudio(
        raw: smoothed,
        normalizedEnv: localAnalyzed.normalizedEnv,
        normalizedOnset: localAnalyzed.normalizedOnset,
        normalizedRms: localAnalyzed.normalizedRms,
        bpm: bpm.toDouble(),
        bpmConfidence: bpmConfidence.toDouble(),
        beatPhase: compBeatPhase,
        isBeat: effectiveIsBeat,
        spectralCentroid: localAnalyzed.spectralCentroid,
        energyLevel: energyLevel.toDouble(),
        energyProfile: localAnalyzed.energyProfile,
        gainFactor: localAnalyzed.gainFactor,
        onsetBufferCount: localAnalyzed.onsetBufferCount,
        msToNextBeat: compMsToNext,
        flywheelPhase: compFlywheel,
        barIndex: barIndex,
        beatInBar: beatInBar,
        isDownbeat: isDownbeat && !_syncHostHold,
        musicalSection: safeSection,
        isDropEdge: isDropEdge && !_syncHostHold,
        beatClockState: beatClockState,
      );
    } else {
      // Legacy format: run full local analysis (backward compat)
      return _audioController.analyzer.analyze(smoothed);
    }
  }

  /// Gamut-softened palette handed to the painter/effects. Pure primaries stretch
  /// the most across devices (see ColorSafety), so they are nudged off the gamut
  /// edges right before rendering — never at palette storage, so the UI still
  /// shows the user's true colors. Cached on the source list to skip the clamp on
  /// every frame; recomputed only when the active palette changes.
  List<Color> get _safeEffectColors {
    final source = _activeColorsNotifier.value;
    if (!identical(source, _effectColorsSource)) {
      _effectColorsSource = source;
      _effectColors = [
        for (final c in source) CustomPaletteGuardrails.offPrimaryCalibrate(c),
      ];
    }
    return _effectColors;
  }

  /// Update [_activeColorsNotifier] when palette or custom colors change.
  void _updateActiveColors(
    VisualizerSettings settings,
    AnalyzedAudio gated,
    int nowMs,
  ) {
    final newColors = resolveColors(settings);
    final cur = _activeColorsNotifier.value;
    // Compare element values, not list identity — avoids spurious repaints
    bool changed = cur.length != newColors.length;
    if (!changed) {
      for (int i = 0; i < newColors.length; i++) {
        if (cur[i] != newColors[i]) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return;
    _activeColorsNotifier.value = newColors;
    // Session event log: record palette change with timestamp
    final newPalette = settings.palette.telemetryId;
    if (newPalette != _lastLoggedPalette) {
      _sessionEventLogger.logPaletteChange(
        from: _lastLoggedPalette,
        to: newPalette,
      );
      _lastLoggedPalette = newPalette;
    }
    // Reset brightness energy average and smooth seed on palette change so the
    // screen adapts to the new palette's range immediately, not over 4 seconds.
    if (_currentStyle != EffectStyle.flash) {
      _brightnessEnergyAvg = 0.5;
      _brightnessBreathing.reset();
      _lastBreathingSwapMs = -1;
      final (f, c) = _brightnessRange();
      _smoothBrightness = ((f + c) / 2.0).clamp(f, c);
    }
  }

  /// Noise gate: when raw RMS is below [_noiseFloorRms], proportionally
  /// suppress all audio-reactive features to prevent ambient noise from
  /// triggering colour changes. Silence detector and debug overlay are
  /// unaffected and always receive the original signal.
  AnalyzedAudio _applyNoiseGate(AnalyzedAudio a) =>
      applyAnalyzedNoiseGate(a, _noiseFloorRms);

  void _invalidateStaleEffectCacheIfNeeded() {
    if (_effectCacheSchemaApplied >= _kEffectCacheSchemaVersion) return;
    for (final e in _effectCache.values) {
      e.dispose();
    }
    _effectCache.clear();
    _currentEffect = null;
    _effectCacheSchemaApplied = _kEffectCacheSchemaVersion;
  }

  void _updateActiveEffect(EffectStyle style) {
    _invalidateStaleEffectCacheIfNeeded();
    // Analytics: fire visualization_duration + effect_changed for the outgoing style
    if (_analyticsLastStyle != null && _analyticsLastStyle != style) {
      final secs = DateTime.now().difference(_analyticsVizStart).inSeconds;
      if (secs > 0) {
        Analytics.visualizationDuration(
          style: _analyticsLastStyle!.name,
          durationSeconds: secs,
        );
      }
      Analytics.effectChanged(from: _analyticsLastStyle!.name, to: style.name);
      _analyticsVizStart = DateTime.now();
      // Session event log: record effect change with timestamp
      _sessionEventLogger.logEffectChange(
        from: _analyticsLastStyle!.name,
        to: style.name,
      );
    }
    _analyticsLastStyle = style;
    _analyticsStylesUsed.add(style.name);

    // Turn off torch and restore brightness when switching away from Flash mode
    if (_currentStyle == EffectStyle.flash && style != EffectStyle.flash) {
      _calmTorch.forceOff(SessionClock.nowMs);
      TorchService.off();
      _setupBrightness(); // Restore normal brightness
    }
    // Dim screen to minimum when entering Flash mode (screen looks off)
    if (style == EffectStyle.flash && _currentStyle != EffectStyle.flash) {
      _lastWrittenPanel = double.nan;
      try {
        ScreenBrightness.instance.setApplicationScreenBrightness(0.0);
      } catch (_) {}
    }
    // What is drawn over the show depends on whether it is Flash, and on a
    // guest the style changes outside a rebuild.
    if ((_currentStyle == EffectStyle.flash) != (style == EffectStyle.flash)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isDisposed) setState(() {});
      });
    }
    // An effect switch IS visual variety — reset the boredom timer so a
    // pending force hint doesn't immediately fire a swap in the new effect.
    if (_currentStyle != style) {
      _audioController.analyzer.notifyVisualRotation(
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    _currentStyle = style;
    // Force the next ticker frame to repaint immediately — don't let the idle
    // throttle delay showing a freshly selected effect by up to 250ms.
    _lastRepaintUs = 0;
    final outgoing = _currentEffect;
    _currentEffect = _effectCache.putIfAbsent(style, () {
      switch (style) {
        case EffectStyle.basic:
          final swap = SwapEffect(
            clock: _showClock,
            sectionLevel: _sectionLevel,
          );
          // Group clients follow the host's authoritative swap state instead of
          // running their own local swap gauntlet — keeps the whole group on
          // the same colour at the same time.
          swap.followerMode = widget.role == VisualizerRole.client;
          swap.onRotation = (nowMs) {
            _audioController.analyzer.notifyVisualRotation(nowMs);
            // Host: a colour flip is the highest-value sync event — flag it so
            // the send block dispatches immediately this frame. Harmless on
            // clients (followerMode short-circuits before any local flip).
            _swapPendingSend = true;
          };
          // §11.5 + §13.4 — the last common point before pixels. Every fill
          // in SwapEffect.paint goes through here, whatever produced it:
          //   * the guard sees the ACTUAL drawn value, so it measures the real
          //     luminance step instead of the palette pair's;
          //   * every drawn frame records its own size and source, so a count
          //     of events can be compared against a WCAG threshold at all.
          // The per-path floors inside SwapEffect stay, as an optimisation —
          // they are no longer the guarantee.
          swap.drawGate = (colour, source) {
            final out = _safetySeam.admitScreenColor(colour, SessionClock.nowMs);
            final lum = FlashLimiter.relativeLuminance(out);
            _sessionEventLogger.logDrawn(lum, source);
            return out;
          };
          swap.washGate = (colour, source) {
            final out = _safetySeam.admitAmbientWash(colour, SessionClock.nowMs);
            final lum = FlashLimiter.relativeLuminance(out);
            _sessionEventLogger.logDrawn(lum, source);
            return out;
          };
          // Item A: diagnostic logging for swap trigger paths and block reasons.
          // SessionEventLogger aggregates these per 10s window inside beat_sample,
          // so this stays cheap even at >1 swap/sec.
          swap.onSwapPath = (path) {
            _sessionEventLogger.logSwap(path);
            _showLog?.swap(path);
            final nowUs = DateTime.now().microsecondsSinceEpoch;
            _dispMeter
              ?..decision(nowUs)
              ..frameAge(nowUs ~/ 1000 - _lastFrameTsMs);
          };
          swap.onSwapBar = (beatInBar, parked) =>
              _sessionEventLogger.logSwapBar(beatInBar, parked: parked);
          // A blocked swap, and — for the phase guard only — what the shadow
          // grid would have done at the same instant. `pg` parks 40 % of the
          // live path's decisions, so this is the one comparison that says
          // whether the grid ticks there or does something else entirely.
          // The phase relation between the two paths, taken at the COMMIT and
          // on the audio clock — not in the paint loop against whatever frame
          // had arrived by then. The old site could only ever produce a
          // distance whose median is a quarter of the shadow interval by
          // geometry (§14.-1a).
          swap.onSwapAudioInstant = (audioTsMs, appliedLeadMs) {
            if (!_sessionEventLogger.isStarted) return;
            final d = _gridShadow.onActualSwap(
              swapAtUs: audioTsMs * 1000,
              appliedLeadMs: appliedLeadMs,
            );
            if (d != null) _sessionEventLogger.logShadowPhase(d);
          };
          swap.onSwapBlocked = (reason) {
            _sessionEventLogger.logSwapBlocked(reason);
            _showLog?.held(reason);
            if (reason != 'pg') return;
            final v = _gridShadow.blockVerdict();
            if (v != null) {
              _sessionEventLogger.logShadowBlock(v.$1.name, v.$2);
            }
          };
          swap.onSwapPhase = (phase, isDownbeat, snrBucket) =>
              _sessionEventLogger.logSwapPhase(
                phase,
                isDownbeat: isDownbeat,
                snrBucket: snrBucket,
              );
          swap.onSwapHold = (snrBucket) =>
              _sessionEventLogger.logSwapHold(snrBucket: snrBucket);
          // Swap-timing / beat-coverage quality (dark launch `swq_enabled`).
          // No-op inside the monitor until enabled; nowMs stamped at the edge to
          // keep the monitor pure.
          swap.onSwapQuality = (phase, bpm, conf, locked) =>
              _swapQuality.recordSwap(
                phase: phase,
                bpm: bpm,
                conf: conf,
                locked: locked,
                nowMs: DateTime.now().millisecondsSinceEpoch,
              );
          // Pulse/colour hierarchy + grid-offset diagnostics (2026-07-02):
          // brightness-only pulses and grid-vs-music offset samples, both
          // aggregated per beat_sample window ('pulses' / 'goff').
          swap.onBeatPulse = () {
            _sessionEventLogger.logBeatPulse();
            _showLog?.pulse();
          };
          // Marks the telemetry window when the colour stride changes, so
          // swap_interval_cv can be read without mistaking a deliberate
          // cadence change for jitter.
          swap.onCadenceChange = _sessionEventLogger.logCadenceChange;
          swap.onBarEvent = (e, f) {
            _sessionEventLogger.logBarEvent(e, f);
            // The show log carries the calm state so the calm gate can be
            // read off a device run (same rows as tools/eval/run_eval.dart).
            if (e.startsWith('calm') || e == 'dyn') _showLog?.marker(e, f);
          };
          // BarCadence's flywheel beats: the grid the colour follows, which
          // the calm gate measures swaps against (`gbeat` rows).
          swap.onBarBeat = (_) => _showLog?.gridBeat();
          swap.onHeardOnset = (_, _, regular, _) {
            if (regular) _showLog?.onset();
          };
          swap.onOnsetPhase = _sessionEventLogger.logOnsetPhase;
          swap.onOnsetCandidates = _sessionEventLogger.logOnsetCandidates;
          swap.onPllPhase = _sessionEventLogger.logPllPhase;
          swap.onSectionBar = (i, _, size) =>
              _sessionEventLogger.logSectionBar(i, size.index);
          swap.onJumpSwap = (_, hard) => _sessionEventLogger.logJumpSwap(hard);
          swap.onStrideBar = (st, _) => _sessionEventLogger.logStrideBar(st);
          swap.onBeatPresence = _sessionEventLogger.logBeatPresence;
          swap.onDensity = (c, _, st) => _sessionEventLogger.logDensity(c, st);
          swap.onStrideChange = (from, to, lvl) => _sessionEventLogger
              .logStrideChange(from, to, lvl.name.substring(0, 1));
          swap.onEgBeat = (st, confirmed, missOff, reason) =>
              _sessionEventLogger.logEgBeat(
                st.index,
                confirmed,
                missOffsetMs: missOff,
                reason: reason,
              );
          swap.onSwapHeard = (h) => _sessionEventLogger.logSwapHearing(
            h.path,
            h.onset,
            h.regular,
            h.offsetMs,
            h.regularOffsetMs,
          );
          swap.onBlSwap = (ps, why, _) =>
              _sessionEventLogger.logBlSwap(ps, why);
          swap.onEgState = (from, to) =>
              _sessionEventLogger.logEgState(_egLetter(from), _egLetter(to));
          swap.onGridOffset = (offsetMs) {
            _sessionEventLogger.logGridOffset(offsetMs);
            // Same samples close the grid-phase loop (bc_bias_enabled) and
            // feed the learner's swap-phase consistency term.
            _audioController.analyzer.addGridOffsetSample(offsetMs);
            BetaTelemetryService.recordGridOffset(offsetMs);
          };
          swap.calibrationLatencyLeadMs = _latCalLeadMs;
          if (_remoteConfig != null) swap.applyRemoteConfig(_remoteConfig!);
          return swap;
        case EffectStyle.pulse:
          final pulse = PulseEffectV2(
            safetySeam: _safetySeam,
            safetyClockMs: () => SessionClock.nowMs,
          );
          if (_remoteConfig != null) pulse.applyRemoteConfig(_remoteConfig!);
          pulse.onVisualEvent = _onEffectVisualEvent;
          return pulse;
        case EffectStyle.flow:
          final flow = BarsEffect(
            safetySeam: _safetySeam,
            safetyClockMs: () => SessionClock.nowMs,
          );
          if (_remoteConfig != null) flow.applyRemoteConfig(_remoteConfig!);
          return flow;
        case EffectStyle.flash:
          final flash = FlashEffect(
            safetySeam: _safetySeam,
            basicClock: _showClock,
            basicSectionLevel: _sectionLevel,
          );
          // issue-150: the Basic inside Flash closes the same loops as Basic.
          // Why a change was held, as for Basic (issue-164): without it a
          // Flash show cannot say why the light stood still.
          flash.basic.onSwapBlocked = (reason) {
            _sessionEventLogger.logSwapBlocked(reason);
            _showLog?.held(reason);
          };
          flash.basic.onRotation =
              (nowMs) => _audioController.analyzer.notifyVisualRotation(nowMs);
          flash.basic.onGridOffset = (offsetMs) =>
              _audioController.analyzer.addGridOffsetSample(offsetMs);
          flash.basic.calibrationLatencyLeadMs = _latCalLeadMs;
          if (_remoteConfig != null) flash.applyRemoteConfig(_remoteConfig!);
          // issue-119 / issue-128: report exact torch level steps (1 = on/off, >1 = dimmable).
          TorchService.levelSteps().then((steps) {
            _torchLevelSteps = steps;
            flash.setTorchLevelSteps(steps);
          });
          flash.onVisualEvent = _onEffectVisualEvent;
          flash.onToggleLost = (ms) {
            if (!_careful) _showLog?.torchLost(ms);
          };
          return flash;
      }
    });
    // Effects are cached for the session, so anything an effect holds while
    // off screen (BarsEffect's accelerometer stream) keeps costing. Order
    // matters only in that the outgoing one is released before the incoming
    // one takes over; when they are the same object neither call runs.
    if (!identical(outgoing, _currentEffect)) {
      // issue-112: events still pending from the previous effect would resolve
      // against a stale onset history; start the heard-onset probe clean.
      _efxProbe.reset();
      outgoing?.onDeactivated();
      _currentEffect?.onActivated();
    }
  }

  /// Dismiss gesture hint and persist so it never shows again.
  void _dismissHint() {
    _hintEverDismissed = true;
    _hintDismissTimer?.cancel();
    ref.read(sharedPreferencesProvider).setBool('visualizer_hint_shown', true);
    if (mounted && !_isDisposed) setState(() => _showHint = false);
  }

  /// Dismiss the first-run intro overlay and persist per-role so it does not
  /// show again. Also retires the small gesture pill (the intro already
  /// covered the same gestures).
  void _dismissIntro() {
    final prefs = ref.read(sharedPreferencesProvider);
    final introKey = widget.role == VisualizerRole.client
        ? 'visualizer_intro_guest_shown'
        : 'visualizer_intro_host_shown';
    prefs.setBool(introKey, true);
    prefs.setBool('visualizer_hint_shown', true);
    _hintEverDismissed = true;
    if (mounted && !_isDisposed) {
      setState(() {
        _showIntro = false;
        _showHint = false;
      });
    }
    // Start the show now that the host/solo user has confirmed. Guests never
    // reach this branch gated (their session already started on entry).
    if (_sessionStartHeldForIntro) {
      _sessionStartHeldForIntro = false;
      _startAudio();
      if (widget.role == VisualizerRole.host) _announceLiveOnEntry();
    }
  }

  /// Dark-launch config for the sound-quality coaching icon. Default OFF; the
  /// fleet flips `clar_icon_enabled` to 1 to reveal it. Thresholds are clamped
  /// to 0..1 and kept ordered (bad < good) so the middle tier can never invert.
  void _applyQualityIconConfig(Map<String, dynamic> cfg) {
    final enabled = (cfg['clar_icon_enabled'] as num?)?.toDouble();
    if (enabled != null) _qIconEnabled = enabled >= 0.5;
    final good = (cfg['clar_icon_good'] as num?)?.toDouble();
    if (good != null) _qIconGood = good.clamp(0.0, 1.0);
    final bad = (cfg['clar_icon_bad'] as num?)?.toDouble();
    if (bad != null) _qIconBad = bad.clamp(0.0, 1.0);
    if (_qIconBad >= _qIconGood) {
      _qIconBad = (_qIconGood - 0.05).clamp(0.0, 1.0);
    }
  }

  void _onPointerDown(PointerDownEvent e) {
    final pos = e.position;
    final size = MediaQuery.sizeOf(context);
    final isEdge = pos.dx < _edgeGuardWidth ||
        pos.dx > size.width - _edgeGuardWidth ||
        pos.dy < _edgeGuardWidth ||
        pos.dy > size.height - _edgeGuardWidth;

    if (_edgeGuardEnabled && isEdge) {
      _ignoredPointerIds.add(e.pointer);
      return;
    }

    // Only allow one primary pointer to drive hold-to-exit at a time.
    if (_activeHoldPointerId != null) return;

    _activeHoldPointerId = e.pointer;
    _pointerDownMs = DateTime.now().millisecondsSinceEpoch;
    _pointerDownPos = pos;

    if (!_holdToExitEnabled) return;

    _holdStartTimer = Timer(const Duration(milliseconds: 200), () {
      if (!mounted || _isDisposed || _activeHoldPointerId != e.pointer) return;
      setState(() {
        _holdActive = true;
        _holdProgress = 0.0;
      });
      final startMs = DateTime.now().millisecondsSinceEpoch;
      const totalMs = 1000.0;
      _holdProgressTimer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
        if (!mounted || _isDisposed || _activeHoldPointerId != e.pointer) {
          timer.cancel();
          return;
        }
        final elapsed = DateTime.now().millisecondsSinceEpoch - startMs;
        final p = (elapsed / totalMs).clamp(0.0, 1.0);
        setState(() {
          _holdProgress = p;
        });
        if (p >= 1.0) {
          timer.cancel();
          _exitVisualizer();
        }
      });
    });
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (_ignoredPointerIds.contains(e.pointer)) return;
    if (_activeHoldPointerId == e.pointer) {
      if ((e.position - _pointerDownPos).distance > 22.0) {
        _cancelHold();
      }
    }
  }

  void _onPointerUp(PointerUpEvent e) {
    if (_ignoredPointerIds.remove(e.pointer)) {
      return;
    }
    if (_activeHoldPointerId != e.pointer) return;

    final wasHolding = _holdActive;
    _cancelHold();

    // Short tap without movement -> process tap (triple tap / sound quality / badge)
    if (!wasHolding && (e.position - _pointerDownPos).distance < 22.0) {
      final elapsed = DateTime.now().millisecondsSinceEpoch - _pointerDownMs;
      if (elapsed < 350) {
        _handleTap();
      }
    }
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _ignoredPointerIds.remove(e.pointer);
    if (_activeHoldPointerId == e.pointer) {
      _cancelHold();
    }
  }

  void _cancelHold() {
    _activeHoldPointerId = null;
    _holdStartTimer?.cancel();
    _holdStartTimer = null;
    _holdProgressTimer?.cancel();
    _holdProgressTimer = null;
    if (_holdActive) {
      if (mounted && !_isDisposed) {
        setState(() {
          _holdActive = false;
          _holdProgress = 0.0;
        });
      } else {
        _holdActive = false;
        _holdProgress = 0.0;
      }
    }
  }

  /// Stage Mode taps: 1× nothing, 2× opens the status overlay, which explains
  /// how to leave (one more tap).
  void _handleTap() {
    if (_statusVisible) return;
    _stageGestureController.recordTap();
  }

  void _openStatus() {
    if (!mounted || _isDisposed || _statusVisible) return;
    _stageGestureController.reset();
    _hintEverDismissed = true;
    HapticFeedback.mediumImpact();
    // Flash keeps the panel at minimum; lift it so the status can be read.
    if (_currentStyle == EffectStyle.flash) _setPanelForStatus(0.5);
    // Read the host's link once per opening, never while the show just runs.
    _hostLink = LinkTier.checking;
    if (widget.role == VisualizerRole.host) unawaited(_probeHostLink());
    setState(() {
      _showHint = false;
      _statusVisible = true;
    });
  }

  Future<void> _probeHostLink() async {
    try {
      final plan = await probeConnectionPlan(
        nanAvailable: () => ref.read(wifiAwareChannelProvider).isAvailable(),
        nanDataPath: _groupRepo.nanDataPathEnabled,
        lanDirect: AppHealthDiagnostics.instance.lanDirectEnabled,
      );
      _hostLink = plan.tier;
    } catch (_) {
      // Unknown stays "checking"; the overlay never blocks on it.
    }
  }

  /// What the status overlay shows; called only while it is open.
  ShowStatus _readShowStatus() {
    final guest = widget.role == VisualizerRole.client;
    final ageMs =
        DateTime.now().millisecondsSinceEpoch - _lastPacketReceivedMs;
    final flash = _currentStyle == EffectStyle.flash;
    final hosting =
        widget.role == VisualizerRole.host && _connectedCount > 0;
    final hasTorch = !flash || (ref.read(hasTorchProvider).valueOrNull ?? true);
    final rearTorchAllowed = ThermalGuardLevel.fromThermalState(
      _brandRuntime?.thermalState ?? ThermalState.nominal,
    ).allowRearTorch;
    return ShowStatus(
      noLight: !hasTorch
          ? NoLight.noFlashlight
          : flash && (!rearTorchAllowed || TorchService.refusedByPhone)
          ? NoLight.tooWarm
          : null,
      mic: guest
          ? null
          : _audioController.isUsingFallback
          ? 0
          : _qIconEnabled
          ? soundQualityTier(_qLive, good: _qIconGood, bad: _qIconBad).index + 1
          : micBars(_signalRmsEma),
      // Alone there is no group: neither a count nor a connection.
      guests: hosting ? _connectedCount : null,
      link: guest
          ? (_isConnectionLost
                ? LinkTier.offline
                : _lastPacketReceivedMs == 0
                ? LinkTier.checking
                : ageMs < 2000
                ? LinkTier.excellent
                : ageMs < 5000
                ? LinkTier.good
                : LinkTier.poor)
          : hosting
          ? _hostLink
          : null,
    );
  }

  void _closeStatus() {
    if (!mounted || _isDisposed || !_statusVisible) return;
    if (_currentStyle == EffectStyle.flash) _setPanelForStatus(0.0);
    setState(() => _statusVisible = false);
  }

  void _setPanelForStatus(double value) {
    _lastWrittenPanel = double.nan;
    try {
      ScreenBrightness.instance.setApplicationScreenBrightness(value);
    } catch (_) {}
  }

  /// Back gesture / button: the first one asks, the second one leaves, so an
  /// edge swipe in a pocket cannot end the show on its own.
  Future<void> _onShowBack() async {
    if (_statusVisible || _showIntro) {
      await _exitVisualizer();
    } else {
      _openStatus();
    }
  }

  /// Long press → toggle debug overlay, and stamp a `mark` event so a verbal
  /// report ("it drifted after a while") can be aligned with the 10 s windows.
  /// In a store build ([kDebugOverlayAllowed] false) only the mark is logged,
  /// silently: an accidental long press must not change what the user sees.
  void _handleLongPress() {
    _sessionEventLogger.logMark();
    if (!kDebugOverlayAllowed) return;
    setState(() => _debugOverlayVisible = !_debugOverlayVisible);
    HapticFeedback.heavyImpact();
  }

  /// Host: announce the show is LIVE when entering the visualizer. Mirrors the
  /// paused burst in [_exitVisualizer] — UDP is lossy so send a short burst.
  /// On first launch the guests already learn phase 1 from their joinAck, so
  /// this is idempotent; its real job is to bring guests who are sitting on the
  /// "Paused" overlay (host went to setup, then came back) back into live.
  Future<void> _announceLiveOnEntry() async {
    final holding = widget.session?.holdingEffect ?? 1;
    for (var i = 0; i < 3; i++) {
      if (!mounted || _isDisposed) return;
      _groupRepo.sendShowPhase(1, holding);
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  /// Restore system UI before popping to prevent visual "jump"
  /// Exit the visualizer. Reachable from the back button, triple-tap, menu
  /// "Exit", silence auto-close and connection-loss "Leave"; [_exiting] guards
  /// re-entrancy. The session close runs fire-and-forget so the pop is never
  /// blocked on a Supabase upload.
  Future<void> _exitVisualizer() async {
    _cancelHold();
    if (_exiting) return;
    _exiting = true;
    if (widget.role == VisualizerRole.client) _groupRepo.cancelRejoin();
    _callWatch.stop();
    // The host leaving the visualizer returns to the group setup screen — the
    // session STAYS ALIVE (GroupRepository keeps hosting and its heartbeat keeps
    // guests connected). Tell guests they are PAUSED (phase 3 = "host is
    // adjusting settings"), NOT "Show ended" and NOT a disconnect. Without this
    // they keep rendering the last (now-frozen) sync frame as "live". The
    // authoritative "Show ended" signal is sent once, by GroupRepository.stop(),
    // when hosting actually ends. UDP is lossy so send a short burst.
    if (widget.role == VisualizerRole.host) {
      final holding = widget.session?.holdingEffect ?? 1;
      for (var i = 0; i < 3; i++) {
        _groupRepo.sendShowPhase(3, holding);
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
    // Freeze the visualizer immediately. Without this, the render ticker keeps
    // firing while the beta rating sheet is open and the effect animates in
    // the background (deltaTimeMs-driven), which is distracting. Stopping the
    // ticker leaves the last painted frame on screen until we pop.
    if (_renderTicker.isActive) _renderTicker.stop();
    _slowTickerTimer?.cancel();
    _slowTickerTimer = null;
    try {
      // Ensure torch is off before leaving
      _calmTorch.forceOff(SessionClock.nowMs);
      TorchService.off();
      // Restore notification/ring volumes & native Stage Mode guards
      await _deviceStateChannel.unmuteForVisualizer();
      await _deviceStateChannel.setStageModeActive(false);
      unawaited(LocalNotificationsService.instance.exitStageMode());
      if (Platform.isIOS && ref.read(iosStageSilenceProvider)) {
        unawaited(StageShortcuts.launch(enter: false));
      }
      // Stop audio capture before leaving
      await _audioController.stop();
      // Release any process-bound offline hotspot before session telemetry/exit
      if (widget.role == VisualizerRole.client) {
        await _groupRepo.leaveHotspotNetwork();
      }
      // Restore original brightness
      await _restoreBrightness();
      // Restore system UI BEFORE popping
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await _deviceStateChannel.setShowBarsHidden(false);
      // Wait one frame for UI to stabilize
      await Future.delayed(const Duration(milliseconds: 50));
    } catch (_) {
      // Best-effort cleanup — always navigate back
    }
    // Close the session (PostHog + Supabase ended_at + DSP batch) FIRE-AND-
    // FORGET. Its synchronous head computes the report and snapshots and sets
    // _sessionClosed before the first await, so popping now cannot lose data or
    // double-write (dispose() early-returns). Not awaiting keeps the Supabase
    // network write off the visible exit path → smooth exit, no end-of-session
    // freeze while a slow upload completes.
    unawaited(_closeSession());

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Scope the rebuild to settings only — appStateProvider also exposes
    // groupEnabled/groupRole which change independently and should not force
    // this 2900-line tree to rebuild. `.select` re-runs only when `settings`
    // changes by identity (settings is replaced via copyWith on every edit).
    final settings = ref.watch(appStateProvider.select((s) => s.settings));
    // audioControllerProvider is a static Provider<T> — its value never changes,
    // so ref.read() is equivalent but avoids a superfluous Riverpod listener
    // that can fire markNeedsBuild() on a defunct element during teardown.
    final audioController = ref.read(audioControllerProvider);

    // Safe-area insets — respect Dynamic Island / notch (iOS) and
    // punch-hole cameras on Android. In immersiveSticky mode the status bar
    // is hidden so padding.top is 0 on Android, while viewPadding.top retains
    // the hardware cutout height on both Android punch-holes and iOS.
    final edgePad = MediaQuery.paddingOf(context);
    final viewPad = MediaQuery.viewPaddingOf(context);
    final topInset = max(edgePad.top, viewPad.top);
    final bottomInset = max(edgePad.bottom, viewPad.bottom);
    final leftInset = max(edgePad.left, viewPad.left);
    final rightInset = max(edgePad.right, viewPad.right);
    // Cache dpr for the hidden-brand gate (denser displays capture the chroma
    // delta more reliably). Read here where MediaQuery is already resolved.
    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context);

    // Also in Flash, where no banner is drawn: it reports the problem once.
    final audioStatus = _diagnoseAudioStatus(audioController.isUsingFallback);

    // Show permission error view if needed
    if (_hasPermissionError) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          await _exitVisualizer();
        },
        child: MicrophonePermissionView(
          onRetry: () {
            setState(() => _hasPermissionError = false);
            _startAudio();
          },
          onExit: _exitVisualizer,
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _onShowBack();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: platformOverlayStyle(iconBrightness: Brightness.light),
        child: Scaffold(
          primary: false,
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              RepaintBoundary(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _onPointerDown,
                  onPointerMove: _onPointerMove,
                  onPointerUp: _onPointerUp,
                  onPointerCancel: _onPointerCancel,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onLongPress: _handleLongPress,
                    child: ValueListenableBuilder<bool>(
                    valueListenable: _repaintNotifier,
                    builder: (context, _, child) {
                      return CustomPaint(
                        size: Size.infinite,
                        painter: VisualizerPainter(
                          settings: settings,
                          colors: _paintColors,
                          dimGain: _currentEffect is FlashEffect
                              ? 1.0
                              : _contentGain * _startBreath.gain,
                          lastFeatures: _lastFeatures,
                          currentEffect: _currentEffect,
                          deltaTimeMs: _paintDeltaMs > 0
                              ? _paintDeltaMs
                              : 16.67,
                        ),
                      );
                    },
                  ),
                ),
                ),
              ),
              // Camera-visible hidden brand (chroma flicker-fusion). Eye-invisible
              // "CROWD" that cameras can capture on photo/video. In its own
              // RepaintBoundary so it never invalidates the main visualizer layer;
              // silently absent on incapable devices (_brandActive == false).
              RepaintBoundary(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _repaintNotifier,
                  builder: (context, _, child) {
                    if (!_brandActive || _currentStyle == EffectStyle.flash) {
                      return const SizedBox.shrink();
                    }
                    return IgnorePointer(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: BrandPainter(
                          parity: _brandParity,
                          amplitude: _brandAmplitude,
                          debugVisible: _brandDebug,
                        ),
                      ),
                    );
                  },
                ),
              ),
              // Concert Edge Guard: absorbs palm-resting touches on left and right edges
              if (_edgeGuardEnabled) ...[
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: _edgeGuardWidth,
                  child: const AbsorbPointer(),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: _edgeGuardWidth,
                  child: const AbsorbPointer(),
                ),
              ],
              if (_holdToExitEnabled)
                HoldToExitIndicator(
                  progress: _holdProgress,
                  visible: _holdActive,
                  label: AppLocalizations.of(context).visHoldToExit,
                ),
              // Client: signal badge — top-left, only while the grid coasts
              // through a lost link (_coastingThroughLoss): the only sign the
              // link is down then.
              if (widget.role == VisualizerRole.client)
                Positioned(
                  top: topInset + 8,
                  left: leftInset + 16,
                  child: ValueListenableBuilder<int>(
                    valueListenable: _slowTicker,
                    builder: (context, value, child) =>
                        _coastingThroughLoss &&
                            _currentStyle != EffectStyle.flash
                        ? _ClientSignalBadge(
                            lastPacketMs: _lastPacketReceivedMs,
                            isNan: _groupRepo.isNanReady,
                          )
                        : const SizedBox.shrink(),
                  ),
                ),

              // Guest phase overlay: waiting (0) or ended (2).
              // Suppressed while the connection-lost overlay is showing so the
              // guest only ever sees one message at a time (never "Show ended"
              // behind "Host disconnected"). Kept while the grid coasts, so a
              // host leaving after "Show ended" never lights the phones again.
              if (widget.role == VisualizerRole.client)
                Positioned.fill(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _slowTicker,
                    builder: (context, value, child) =>
                        _showLossOverlay ||
                            (_currentStyle == EffectStyle.flash &&
                                _guestPhase == 3)
                        ? const SizedBox.shrink()
                        : child!,
                    child: AnimatedOpacity(
                      opacity: _guestPhase == 1 ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 700),
                      child: IgnorePointer(
                        ignoring: _guestPhase == 1,
                        child: _GuestPhaseOverlay(
                          // Flash keeps the screen black (owner), also while
                          // a guest waits and after the show has ended.
                          ground: _currentStyle == EffectStyle.flash
                              ? Colors.black
                              : VisualizerOverlayTheme.canvas,
                          phase: _guestPhase,
                          eventName: widget.session?.eventName ?? '',
                          holdingEffect:
                              _liveHoldingEffect ??
                              (widget.session?.holdingEffect ?? 1),
                          scheduledStartMs: widget.session?.scheduledStartMs,
                          onExit: _exitVisualizer,
                        ),
                      ),
                    ),
                  ),
                ),

              // Connection lost overlay (group mode) — animated fade. Held
              // back while the grid still coasts (see _coastingThroughLoss);
              // the 4 Hz builder raises it once the coast runs out. In Flash the
              // words come up slowly on the same black (owner, 2026-12-25).
              Positioned.fill(
                child: ValueListenableBuilder<int>(
                  valueListenable: _slowTicker,
                  builder: (context, value, child) {
                    final show =
                        widget.role == VisualizerRole.client &&
                        _showLossOverlay;
                    return AnimatedOpacity(
                      opacity: show ? 1.0 : 0.0,
                      duration: Duration(
                        milliseconds: _currentStyle == EffectStyle.flash
                            ? 1000
                            : 350,
                      ),
                      child: IgnorePointer(ignoring: !show, child: child),
                    );
                  },
                  child: GestureDetector(
                    onTap: () {},
                    child: Container(
                      color: _currentStyle == EffectStyle.flash
                          ? Colors.black
                          : VisualizerOverlayTheme.backdrop,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          leftInset,
                          topInset,
                          rightInset,
                          bottomInset,
                        ),
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: CrowdTokens.s24,
                              vertical: CrowdTokens.s16,
                            ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: CrowdTokens.maxPageWidth,
                              ),
                              // On the dimmed show, no card around it.
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.wifi_off_rounded,
                                      size: 32,
                                      color: _isHostGone
                                          ? VisualizerOverlayTheme.statusError
                                          : VisualizerOverlayTheme.statusWarn,
                                    ),
                                    const SizedBox(height: CrowdTokens.s16),
                                    Text(
                                      _isHostGone
                                          ? AppLocalizations.of(
                                              context,
                                            ).visHostNotFound
                                          : AppLocalizations.of(
                                              context,
                                            ).visHostDisconnected,
                                      textAlign: TextAlign.center,
                                      style: CrowdTokens.pageTitle.copyWith(
                                        color: VisualizerOverlayTheme.text,
                                      ),
                                    ),
                                    const SizedBox(height: CrowdTokens.s8),
                                    Text(
                                      _isHostGone
                                          ? AppLocalizations.of(
                                              context,
                                            ).visHostMayHaveLeft
                                          : AppLocalizations.of(
                                              context,
                                            ).visHostOffline,
                                      textAlign: TextAlign.center,
                                      style: CrowdTokens.intro.copyWith(
                                        color:
                                            VisualizerOverlayTheme.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: CrowdTokens.s24),
                                    if (!_isHostGone) ...[
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          TextButton(
                                            onPressed: _rejoinGroup,
                                            child: Text(
                                              AppLocalizations.of(
                                                context,
                                              ).actionReconnect,
                                              style: CrowdTokens.body.copyWith(
                                                color: VisualizerOverlayTheme
                                                    .brandTeal,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(
                                            width: CrowdTokens.s12,
                                          ),
                                          TextButton(
                                            onPressed: _exitVisualizer,
                                            child: Text(
                                              AppLocalizations.of(
                                                context,
                                              ).actionExit,
                                              style: CrowdTokens.body.copyWith(
                                                color: VisualizerOverlayTheme
                                                    .textMuted,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ] else ...[
                                      TextButton(
                                        onPressed: _exitVisualizer,
                                        child: Text(
                                          AppLocalizations.of(
                                            context,
                                          ).actionExit,
                                          style: CrowdTokens.body.copyWith(
                                            color: VisualizerOverlayTheme.text,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Smart audio-status overlay — minimal dimmed full-screen with
              // "No audio detected" and a diagnosed reason underneath.
              // Tapping dismisses (or opens Settings / re-requests permission
              // depending on the root cause).
              // A binary with no GIT_SHA records nothing (SessionEventLogger
              // refuses to start), so the tester has to be able to SEE that
              // before playing 81 minutes into a session that will not exist.
              // Deliberately a thin strip, not the full-screen banner: the
              // light show itself is fine, only its telemetry is void.
              if (SessionEventLogger.buildUnidentified &&
                  _currentStyle != EffectStyle.flash)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: IgnorePointer(
                      child: Container(
                        width: double.infinity,
                        color: CrowdTokens.dark.statusError.withValues(
                          alpha: 0.85,
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 8,
                        ),
                        child: Text(
                          AppLocalizations.of(context).buildUnidentifiedBanner,
                          textAlign: TextAlign.center,
                          style: CrowdTokens.tileMeta.copyWith(
                            color: CrowdTokens.dark.onHero,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // Flash stays pure black: how well the phone hears is only in
              // the status overlay (two taps).
              if (_currentStyle != EffectStyle.flash)
                Positioned.fill(
                // The banner swallows taps; count them too, so 3 taps can
                // still leave while the mic is failing (iOS has no Back).
                child: Listener(
                  onPointerUp: (_) => _handleTap(),
                  child: AudioStatusBanner(
                    status: audioStatus,
                    onRetry: () {
                      setState(() {
                        _audioBackendFailed = false;
                        _backendBannerDismissedForSession = false;
                        _silenceDismissedForSession = false;
                      });
                      // Fresh restart budget — the user explicitly asked to retry,
                      // so don't hold prior watchdog failures against this attempt.
                      _watchdogRestartCount = 0;
                      _stableAudioFrames = 0;
                      _silenceDetector.reset();
                      _startAudio();
                    },
                    onDismiss: () {
                      final status = _diagnoseAudioStatus(
                        audioController.isUsingFallback,
                      );
                      if (status == AudioStatusKind.silent) {
                        _silenceDetector.dismiss();
                        setState(() {
                          _isSilent = false;
                          _silenceDismissedForSession = true;
                        });
                      } else if (status == AudioStatusKind.backendFailed) {
                        setState(() => _backendBannerDismissedForSession = true);
                      }
                    },
                  ),
                ),
              ),
              // Gesture hint pill — compact, non-blocking, auto-dismisses after 5s
              // Not while a guest waits: it covered their Exit button and a
              // double tap does nothing there.
              if (_showHint &&
                  _currentStyle != EffectStyle.flash &&
                  (widget.role != VisualizerRole.client || _guestPhase == 1))
                Positioned(
                  bottom: bottomInset + 36,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: GestureDetector(
                      onTap: _dismissHint,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: CrowdTokens.s16,
                          vertical: CrowdTokens.s12,
                        ),
                        decoration: BoxDecoration(
                          color: VisualizerOverlayTheme.cardFill.withValues(
                            alpha: 0.85,
                          ),
                          borderRadius: BorderRadius.circular(
                            VisualizerOverlayTheme.cardRadius,
                          ),
                          border: Border.all(
                            color: VisualizerOverlayTheme.hairline,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _holdToExitEnabled
                                  ? Icons.power_settings_new_rounded
                                  : Icons.touch_app_rounded,
                              size: 15,
                              color: VisualizerOverlayTheme.textMuted,
                            ),
                            const SizedBox(width: CrowdTokens.s8),
                            Text(
                              _holdToExitEnabled
                                  ? AppLocalizations.of(context).visHoldToExit
                                  : AppLocalizations.of(context).visTapForStatus,
                              style: CrowdTokens.tileMeta.copyWith(
                                color: VisualizerOverlayTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),


              // Debug overlay — toggle with long press
              if (_debugOverlayVisible)
                ValueListenableBuilder<bool>(
                  valueListenable: _repaintNotifier,
                  builder: (context, _, child) {
                    final groupLabel = widget.role == VisualizerRole.host
                        ? 'host'
                        : widget.role == VisualizerRole.client
                        ? 'client'
                        : 'off';
                    return DebugOverlay(
                      blockLabel: _abBlockLabel,
                      analyzed: _lastAnalyzed,
                      frameTimeMs: _frameTimeMs,
                      isSimulated: audioController.isUsingFallback,
                      groupMode: groupLabel,
                      beatPhaseOverride: widget.role == VisualizerRole.client
                          ? _interpolatedBeatPhase
                          : null,
                      packetLoss: _packetLossCount,
                    );
                  },
                ),

              // Status — opened by 2× tap (or Back): how well the phone hears,
              // the group link, and how to leave (one more tap).
              if (_statusVisible)
                Positioned.fill(
                  key: const ValueKey('show-status'),
                  child: ShowStatusOverlay(
                    read: _readShowStatus,
                    edgeWidth: _edgeGuardEnabled ? _edgeGuardWidth : 0,
                    onExit: () {
                      _closeStatus();
                      unawaited(_exitVisualizer());
                    },
                    onDismiss: _closeStatus,
                  ),
                ),

              // First-run onboarding overlay — topmost so it dims everything
              // behind it. Host/solo learns swipe + exit; a joining guest only
              // learns the exit gesture.
              if (_showIntro)
                Positioned.fill(
                  child: VisualizerIntroOverlay(
                    isHost: widget.role != VisualizerRole.client,
                    onDismiss: _dismissIntro,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Client connection quality badge — 3 bars, colour-coded by recency of last packet.
// ─────────────────────────────────────────────────────────────────────────────
class _ClientSignalBadge extends StatelessWidget {
  final int lastPacketMs; // epoch ms of last received packet
  final bool isNan;

  const _ClientSignalBadge({required this.lastPacketMs, required this.isNan});

  @override
  Widget build(BuildContext context) {
    if (lastPacketMs == 0) return const SizedBox.shrink();

    const d = CrowdTokens.dark;
    final ageMs = DateTime.now().millisecondsSinceEpoch - lastPacketMs;
    // 3 bars: all green < 2s; 2 amber < 5s; 1 red otherwise
    final bars = ageMs < 2000
        ? 3
        : ageMs < 5000
        ? 2
        : 1;
    final barColor = bars == 3
        ? d.statusOk
        : bars == 2
        ? d.statusWarn
        : d.statusError;
    final dotColor =
        isNan ? d.brandTeal : d.onHero.withValues(alpha: 0.35);

    return Semantics(
      label: AppLocalizations.of(context).netConnectionTitle,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: d.bg.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(CrowdTokens.r16),
        border: Border.all(
          color: d.onHero.withValues(alpha: 0.14),
          width: 0.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          // Signal bars (3 rects, progressively taller)
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: List.generate(3, (i) {
              final active = i < bars;
              return Container(
                width: 3,
                height: 5.0 + i * 2.5,
                margin: const EdgeInsets.only(left: 2),
                decoration: BoxDecoration(
                  color: active
                      ? barColor
                      : d.onHero.withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(1),
                ),
              );
            }),
          ),
        ],
      ),
      ),
    );
  }
}

// ── Guest phase overlay ───────────────────────────────────────────────────────
// Shown on top of the visualizer when client is waiting (phase=0) or
// the show has ended (phase=2). Fades out when the show goes live (phase=1).
// ─────────────────────────────────────────────────────────────────────────────

@visibleForTesting
Widget buildGuestPhaseOverlayForTest({
  required int phase,
  required int holdingEffect,
  required VoidCallback onExit,
  String eventName = 'Main Stage',
  int? scheduledStartMs,
}) => _GuestPhaseOverlay(
  ground: VisualizerOverlayTheme.canvas,
  phase: phase,
  eventName: eventName,
  holdingEffect: holdingEffect,
  scheduledStartMs: scheduledStartMs,
  onExit: onExit,
);

class _GuestPhaseOverlay extends StatefulWidget {
  final Color ground;
  final int phase; // 0=waiting, 2=ended, 3=paused (host adjusting)
  final String eventName;
  final int holdingEffect; // 0=Dark, 1=Branding
  final int? scheduledStartMs;
  final VoidCallback onExit;

  const _GuestPhaseOverlay({
    required this.ground,
    required this.phase,
    required this.eventName,
    required this.holdingEffect,
    required this.onExit,
    this.scheduledStartMs,
  });

  @override
  State<_GuestPhaseOverlay> createState() => _GuestPhaseOverlayState();
}

class _GuestPhaseOverlayState extends State<_GuestPhaseOverlay> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    if (widget.scheduledStartMs != null && widget.phase == 0) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didUpdateWidget(_GuestPhaseOverlay old) {
    super.didUpdateWidget(old);
    if (widget.scheduledStartMs != null &&
        widget.phase == 0 &&
        _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (widget.phase != 0) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _formatCountdown() {
    final ms = widget.scheduledStartMs;
    if (ms == null) return '';
    final remaining = DateTime.fromMillisecondsSinceEpoch(
      ms,
    ).difference(DateTime.now());
    if (remaining.isNegative) return '';
    final h = remaining.inHours;
    final m = remaining.inMinutes.remainder(60);
    final s = remaining.inSeconds.remainder(60);
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:'
          '${m.toString().padLeft(2, '0')}:'
          '${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')}';
  }

  Widget _buildExitButton(BuildContext context, {bool prominent = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: CrowdTokens.s32),
      child: Semantics(
        button: true,
        label: AppLocalizations.of(context).actionExit,
        child: TextButton(
          onPressed: widget.onExit,
          style: TextButton.styleFrom(
            minimumSize: const Size(CrowdTokens.minTarget, CrowdTokens.minTarget),
          ),
          child: ExcludeSemantics(
            child: Text(
              AppLocalizations.of(context).actionExit,
              style: CrowdTokens.body.copyWith(
                color: prominent
                    ? VisualizerOverlayTheme.text
                    : VisualizerOverlayTheme.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEnded = widget.phase == 2;
    final isPaused = widget.phase == 3;
    // Countdown only makes sense before the show first starts (phase 0).
    final countdown = (isEnded || isPaused) ? '' : _formatCountdown();
    final hasCountdown = countdown.isNotEmpty;
    final l10n = AppLocalizations.of(context);

    // Dark holding mode (waiting/paused): Warm Charcoal canvas + optional Paused hint + Exit.
    if (!isEnded && widget.holdingEffect == 0) {
      return ColoredBox(
        color: widget.ground,
        child: SafeArea(
          child: Stack(
            children: [
              if (isPaused)
                Center(
                  child: Text(
                    l10n.visPaused,
                    style: CrowdTokens.body.copyWith(
                      color: VisualizerOverlayTheme.textMuted,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: _buildExitButton(context),
              ),
            ],
          ),
        ),
      );
    }

    return ColoredBox(
      color: widget.ground,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: CrowdTokens.s24),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight,
                  maxWidth: CrowdTokens.maxPageWidth,
                ),
                child: IntrinsicHeight(
                child: Column(
                  children: [
                    const Spacer(),
                    if (widget.eventName.isNotEmpty)
                      Text(
                        widget.eventName,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: CrowdTokens.pageTitle.copyWith(
                          color: VisualizerOverlayTheme.text,
                        ),
                      ),
                    const SizedBox(height: CrowdTokens.s12),
                    if (hasCountdown) ...[
                      Text(
                        countdown,
                        style: CrowdTokens.wordmark.copyWith(
                          fontSize: 36,
                          height: 40 / 36,
                          color: VisualizerOverlayTheme.text,
                          letterSpacing: 2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: CrowdTokens.s8),
                      Text(
                        l10n.visUntilShowStarts,
                        style: CrowdTokens.tileMeta.copyWith(
                          color: VisualizerOverlayTheme.textMuted,
                        ),
                      ),
                    ] else if (isPaused) ...[
                      Text(
                        l10n.visPaused,
                        style: CrowdTokens.body.copyWith(
                          color: VisualizerOverlayTheme.text,
                        ),
                      ),
                      const SizedBox(height: CrowdTokens.s4),
                      Text(
                        l10n.visHostAdjusting,
                        style: CrowdTokens.tileMeta.copyWith(
                          color: VisualizerOverlayTheme.textMuted,
                        ),
                      ),
                    ] else
                      Text(
                        isEnded ? l10n.visShowEnded : l10n.visStartingSoon,
                        style: CrowdTokens.body.copyWith(
                          color: VisualizerOverlayTheme.textMuted,
                        ),
                      ),
                    const Spacer(),
                    // Always expose Exit in waiting (0), paused (3), and ended (2).
                    _buildExitButton(context, prominent: isEnded),
                  ],
                ),
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Audience interaction overlay (guest side)
// ─────────────────────────────────────────────────────────────────────────────


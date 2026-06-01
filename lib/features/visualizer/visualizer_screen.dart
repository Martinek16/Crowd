import 'dart:async';
import 'dart:convert' as dart_convert;
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/models.dart';
import '../../audio/audio_features.dart';
import '../../audio/audio_analyzer.dart';
import '../../audio/beat_detector.dart';
import '../../audio/silence_detector.dart';
import '../../audio/audio_reactive_controller.dart';
import '../../core/binary_protocol.dart';
import '../../core/udp_transport.dart';
import '../../core/device/device_checker.dart';
import '../../common/app_state.dart' show AppStateData;
import '../../platform/torch_service.dart';
import '../../platform/channels/device_state_channel.dart';
import 'visualizer_effects.dart';
import 'visualizer_painter.dart';
import 'microphone_permission_view.dart';
import 'audio_status_banner.dart';
import 'battery_optimization_prompt.dart';
import 'debug_overlay.dart';
import '../group_mode/group_repository.dart';
import '../group_mode/group_session.dart';
import '../group_mode/group_state.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/analytics.dart';
import '../../core/app_info.dart';
import '../../core/adaptive_beat_threshold.dart';
import '../../core/beta_telemetry_service.dart';
import '../../core/dsp_params.dart';
import '../../core/session_event_logger.dart';
import '../../core/session_report.dart';
import '../../core/supabase_service.dart';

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

class _VisualizerScreenState extends ConsumerState<VisualizerScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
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
  // Auto-close after >60 s of continuous silence (battery + clean session end).
  Timer? _silenceAutoCloseTimer;
  static const Duration _silenceAutoCloseAfter = Duration(seconds: 60);

  // Watchdog: restart audio if no features arrive for too long
  Timer? _audioWatchdog;
  static const _watchdogTimeout = Duration(seconds: 4);
  int _watchdogRestartCount = 0;
  static const _watchdogMaxRestarts = 3;
  int _stableAudioFrames = 0; // consecutive frames since last watchdog timeout

  // Silence detection
  final SilenceDetector _silenceDetector = SilenceDetector();
  bool _isSilent = false;

  // Saturation detection — tracked per-frame, logged on state change
  bool _isSaturating = false;
  bool _silenceDismissedForSession = false;
  
  // Effects State — cached to avoid re-allocation
  final Map<EffectStyle, VisualizerEffect> _effectCache = {};
  VisualizerEffect? _currentEffect;
  EffectStyle? _currentStyle;
  Map<String, dynamic>? _remoteConfig;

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

  // Triple-tap state for the exit gesture
  int _tapCount = 0;
  Timer? _tapTimer;

  // Noise gate: raw RMS threshold below which effects are suppressed
  static const _noiseFloorRms = 0.020;

  // Active display colors — updated on every audio frame; read by the painter.
  // Initialized at declaration so dispose() is always safe.
  final ValueNotifier<List<Color>> _activeColorsNotifier =
      ValueNotifier(const [Color(0xFFFF00C0), Color(0xFFFFD000)]); // Glam default

  // Brightness
  double? _originalBrightness;
  double _maxBrightness = 1.0; // capped by battery level
  double _smoothBrightness = 0.3; // smoothed audio-driven brightness
  double _brightnessEnergyAvg = 0.5; // low-pass filtered energy (~4 s time constant)
  int _lastBrightnessUpdateMs = 0; // throttle screen brightness calls
  double _deviceBrightnessFactor = 1.0; // extra cap for older/low-grade devices
  bool _deviceBrightnessFactorLoaded = false;
  Timer? _brightnessRecheckTimer; // periodic battery re-check during long sessions

  // Runtime quality multiplier for SwapEffect gap floors. Computed from
  // RuntimeState (battery + thermal) at brightness setup; re-applied to any
  // SwapEffect created later in the session. 1.0 = normal, 1.5 = stressed,
  // 2.5 = critical. See SwapEffect.setRuntimeQualityMultiplier.
  double _runtimeQualityMult = 1.0;

  // Heartbeat state (group mode)
  Timer? _heartbeatSendTimer;
  Timer? _heartbeatTimeoutTimer;
  Timer? _connectionLostTimer;
  bool _isConnectionLost = false;
  bool _isHostGone = false;
  int _lastPacketReceivedMs = 0; // tracks last host packet for accurate resume detection

  // Security: source-allowlisting for group client mode.
  // Set from session.hostAddress (joinAck source); only packets from this
  // address (or from an unknown source when no address is available) are
  // processed as syncTick / settingsSync / showPhase.
  String? _allowedHostAddress;

  static const _heartbeatInterval = Duration(seconds: 3);
  static const _heartbeatTimeout = Duration(seconds: 10);
  static const _hostGoneTimeout = Duration(minutes: 2);

  // Cached provider references (safe to use in dispose/callbacks)
  late final AudioReactiveController _audioController;
  late final UdpTransport _udpTransport;
  late final GroupRepository _groupRepo;
  late final DeviceStateChannel _deviceStateChannel;

  // Disposed flag — set at the very start of dispose() so that any
  // pending async callbacks (stream events delivered after cancel())
  // can check this and skip setState / markNeedsBuild.
  bool _isDisposed = false;
  // Guards _exitVisualizer() against re-entrancy. It is reachable from several
  // paths (back button, silence auto-close, connection-loss "Leave") and is
  // async — without this a second trigger could double-pop the navigator or
  // race the rating sheet while the first exit is mid-flight.
  bool _exiting = false;
  // Guards _closeSession() so it runs at most once per screen instance.
  // _exitVisualizer() calls it explicitly (with await) so data is in Supabase
  // before the rating sheet appears; dispose() calls it as a fallback for
  // app-kill / force-close scenarios.
  bool _sessionClosed = false;

  // Sync sequence counter (for packet loss detection in group mode)
  int _syncSequence = 0;
  int _lastReceivedSequence = 0;
  int _packetLossCount = 0;

  // True once we receive a frame with native DSP fields (nativeOsf != null).
  // Written on first qualifying audio frame; read at session close.
  bool _hasNativeDsp = false;

  // Adaptive sync tick rate:
  //   Beat / high onset  → 33 ms  (30 Hz) — maximum precision on rhythmic peaks
  //   Normal signal      → 50 ms  (20 Hz) — baseline, ~0.6 KB/s per client
  //   Silence / low RMS  → 125 ms  (8 Hz) — saves ~60% bandwidth during quiet passages
  static const _syncTickIntervalBeatMs    = 33;  // 30 Hz
  static const _syncTickIntervalNormalMs  = 50;  // 20 Hz
  static const _syncTickIntervalSilentMs  = 125; //  8 Hz
  static const _syncSilenceEnergyThresh   = 0.08; // below this = silence
  int _lastSyncTickMs = 0;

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
  //   [61]     syncVersion (u8) — 0x02
  //   [62..66) msToNextBeat (f32 LE)
  //   [66..70) flywheelPhase (f32 LE)
  //   [70..72) barIndex (u16 LE, wraps at 65 535)
  //   [72]     beatInBar (u8, 0..beatsPerBar-1)
  //   [73]     musicalSection (u8 — MusicalSection.index)
  //   [74]     flags (u8 — bit0 isDownbeat, bit1 isDropEdge)
  static const _syncVersion = 0x02;
  static const _syncPayloadSize = 75;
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

  // Beat flash overlay — brief radial glow on every confirmed beat
  double _beatFlashIntensity = 0.0;

  // Triple-tap progress dots state
  int _tapVisualCount = 0;

  // Debug overlay state (toggle via long press)
  bool _debugOverlayVisible = false;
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
  // Last SwapEffect colour state we painted — lets the idle path detect a swap
  // (basic mode is a constant fill between swaps) and repaint immediately.
  bool _lastPaintedShowingA = true;

  // Frame performance tracking — sampled each ticker tick, reported at session end.
  // Capped at 3600 samples (~60s at 60fps) to bound memory; p95 is accurate above ~200 samples.
  final List<double> _frameTimesMs = [];
  static const int _maxFrameSamples = 3600;

  // ── Session event logger (timeline for graphs / replay) ──────────────────
  final SessionEventLogger _sessionEventLogger = SessionEventLogger();
  int _lastEventFlushMs = 0;
  static const int _eventFlushIntervalMs = 120000; // 2 minutes

  // ── Beta telemetry mid-session flush (crash protection) ───────────────────
  int _lastBetaFlushMs = 0;
  static const int _betaFlushIntervalMs = 120000; // 2 minutes (subsequent flushes)
  static const int _betaFirstFlushIntervalMs = 60000; // 1 minute (first flush only)
  bool _betaFirstFlushDone = false;
  // Cached group latency for client telemetry — updated via provider listener.
  double _lastGroupLatencyMs = 0.0;
  ProviderSubscription<GroupState>? _groupStateSubscription;

  // ── Session max duration (4 h hard limit) ─────────────────────────────────
  static const Duration _sessionMaxDuration = Duration(hours: 4);
  static const Duration _sessionWarnBefore  = Duration(minutes: 5);
  Timer? _sessionMaxTimer;
  Timer? _sessionWarnTimer;
  // ── Adaptive beat threshold (session-scoped self-correction) ──────────────
  final AdaptiveBeatThreshold _adaptiveThresh = AdaptiveBeatThreshold(baseThreshold: 0.45);
  /// Last-known palette name — used to detect palette changes for the log.
  String _lastLoggedPalette = '';
  /// Previous BeatClock state — used to detect transitions for event logging.
  BeatConfidence? _lastBeatClockState;
  /// Previous BPM — used to detect significant jumps (>15%) for event logging.
  double _lastLoggedBpm = 0;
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
  /// Show phase received from host: 0=waiting, 1=live, 2=ended.
  /// Initialized from session.initialGuestPhase; updated via showPhase packets.
  int _guestPhase = 0;
  /// Holding effect override from a live showPhase packet (null = use session value).
  int? _liveHoldingEffect;

  // ── Audience interaction overlay ──────────────────────────────────────────
  Map<String, dynamic>? _audienceOverlay;
  Timer? _overlayTimer;
  /// Poll: option index → vote count (for live result display)
  Map<int, int> _guestPollVotes = {};
  /// Whether the guest has already voted in the current poll
  bool _hasVoted = false;

  // ── Group status (host: connected count; client: signal quality) ──────────
  /// Host: cached connected client count (polls every 2 s).
  int _connectedCount = 0;
  Timer? _clientCountTimer;

  /// Returns beat phase interpolated forward from the last received sync tick.
  /// Only meaningful in client mode when a BPM has been detected.
  double get _interpolatedBeatPhase {
    if (_syncBeatIntervalMs <= 0 || widget.role != VisualizerRole.client) {
      return _lastAnalyzed?.beatPhase ?? 0.0;
    }
    final elapsed = DateTime.now().millisecondsSinceEpoch - _syncBeatPhaseReceivedAtMs;
    return (_syncBeatPhase + elapsed / _syncBeatIntervalMs) % 1.0;
  }

  /// Cached app state — initialised in initState(), kept current via ref.listenManual.
  /// Safe to read in dispose() and async callbacks without touching ref.
  late AppStateData _appState;
  ProviderSubscription<AppStateData>? _appStateSubscription;

  @override
  void initState() {
    super.initState();
    _guestEffectsAllowed = widget.session?.allowGuestEffects ?? false;
    _guestPhase = widget.session?.initialGuestPhase ?? 0;
    _allowedHostAddress = widget.session?.hostAddress;
    // Cache provider references before any async work
    _audioController = ref.read(audioControllerProvider);
    _udpTransport = ref.read(udpTransportProvider);
    _groupRepo = ref.read(groupRepositoryProvider);
    _deviceStateChannel = ref.read(deviceStateChannelProvider);
    // Cache app state as a plain field so dispose() and async callbacks
    // can read it without going through ref (which may already be disposed).
    _appState = ref.read(appStateProvider);
    _appStateSubscription = ref.listenManual<AppStateData>(
      appStateProvider, (_, next) { _appState = next; },
    );

    _activeColorsNotifier.value = resolveColors(_appState.settings);

    WidgetsBinding.instance.addObserver(this);
    _enterFullscreen();
    WakelockPlus.enable();
    _setupBrightness();

    // Initialize the active effect immediately so first paint isn't blank
    _updateActiveEffect(_appState.settings.style);

    // Ticker drives rendering at screen refresh rate (60fps+).
    // Audio data updates effect state; ticker ensures smooth animation.
    _renderTicker = createTicker((elapsed) {
      if (!mounted) return;
      final nowUs = elapsed.inMicroseconds;
      if (_lastTickerTimestampUs > 0) {
        _frameTimeMs = (nowUs - _lastTickerTimestampUs) / 1000.0;
        if (_frameTimesMs.length < _maxFrameSamples) _frameTimesMs.add(_frameTimeMs);
        // Decay beat flash — frame-rate-independent exp release (~100ms half-life)
        if (_beatFlashIntensity > 0.002) {
          final dt = (_frameTimeMs / 1000.0).clamp(0.0, 0.1);
          _beatFlashIntensity *= exp(-7.0 * dt);
        } else {
          _beatFlashIntensity = 0.0;
        }
      }
      _lastTickerTimestampUs = nowUs;

      // Per-effect idle throttling. The ticker callback keeps running (frame
      // stats stay accurate); we only skip the costly CustomPainter repaint
      // when nothing on screen is changing. A swap or a decaying beat-flash
      // always forces a full-rate frame; otherwise we idle at ~4fps when the
      // audio is silent or the basic (Swap) effect is showing its constant
      // fill between beats. Pulse/flow animate continuously, and flash drives
      // torch timing in paint(), so those always repaint at full rate.
      // (Throttling can only ever delay a frame, never speed up flashing, so
      // it cannot affect photosensitivity-safe flash timing.)
      final eff = _currentEffect;
      final swapChanged = eff is SwapEffect && eff.isShowingA != _lastPaintedShowingA;
      bool idle;
      if (swapChanged || _beatFlashIntensity > 0.002) {
        idle = false;
      } else if (_isSilent || _currentStyle == EffectStyle.basic) {
        idle = true;
      } else {
        idle = false;
      }
      if (idle && nowUs - _lastRepaintUs < _idleRepaintIntervalUs) return;
      if (eff is SwapEffect) _lastPaintedShowingA = eff.isShowingA;
      _lastRepaintUs = nowUs;
      _repaintNotifier.value = !_repaintNotifier.value;
    });
    _renderTicker.start();

    // 4 Hz tick for chrome that doesn't need per-frame updates (signal badge,
    // freshness indicators). Independent of the render ticker so it survives
    // ticker muting and runs even when no audio is flowing.
    _slowTickerTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && !_isDisposed) _slowTicker.value++;
    });

    // Setup silence detection
    _silenceSubscription = _silenceDetector.silenceStream.listen((isSilent) {
      if (mounted && !_isDisposed) {
        setState(() => _isSilent = isSilent);
        if (isSilent) {
          _sessionEventLogger.logSilenceStart();
          // Arm auto-close: if silence persists for >60 s, close the session.
          // Solo only — group/client sessions are tied to the host and should
          // not self-terminate just because the local mic went quiet.
          if (widget.role == VisualizerRole.solo) {
            _silenceAutoCloseTimer?.cancel();
            _silenceAutoCloseTimer = Timer(_silenceAutoCloseAfter, () {
              if (!mounted || _isDisposed) return;
              _sessionEventLogger.logSilenceAutoClose();
              _exitVisualizer(intentional: false);
            });
          }
        } else {
          _sessionEventLogger.logSilenceEnd();
          _silenceAutoCloseTimer?.cancel();
          _silenceAutoCloseTimer = null;
        }
      }
    });

    _startAudio();
    _startHeartbeat();
    _deviceStateChannel.muteForVisualizer();

    // Battery optimisation prompt (Android only, once per install) — deferred
    // until after the first frame so the visualiser is already on screen.
    // The helper short-circuits on iOS / when already granted / when the
    // user previously declined, so this is a cheap no-op in steady state.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isDisposed) return;
      BatteryOptimizationPrompt.maybeShow(context);
    });

    // Host: poll connected count every 2 s and rebuild badge when it changes.
    // When count increases (new client joined), invalidate _lastSentSettings so
    // the next audio frame immediately sends a settings sync — the newly joined
    // client otherwise has to wait for a settings change to see the correct palette.
    if (widget.role == VisualizerRole.host) {
      _clientCountTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final n = _groupRepo.memberCount - 1; // exclude host itself
        if (n != _connectedCount && mounted && !_isDisposed) {
          if (n > _connectedCount) _lastSentSettings = null; // force immediate resync
          setState(() => _connectedCount = n);
        }
      });
    }
    // Fetch remote DSP config override (non-blocking — app continues with defaults
    // immediately; override applied before first audio frame if fetch returns fast).
    SupabaseService.fetchDspVersionConfig(AppInfo.version).then((cfg) {
      if (cfg != null && mounted && !_isDisposed) {
        _remoteConfig = cfg;
        // Register values in the central DspParams registry so learners /
        // diagnostics can see the current fleet default.
        DspParams.applyMap(cfg);
        _audioController.analyzer.applyRemoteConfig(cfg);
        // Push the native subset to the plugin mid-session so updated
        // thresholds (bass veto, OSF, silence) take effect without restart.
        unawaited(_audioController.pushNativeConfig(DspParams.nativeConfigMap()));
        // Apply to any effects that are already created.
        for (final effect in _effectCache.values) {
          if (effect is SwapEffect) effect.applyRemoteConfig(cfg);
          if (effect is PulseEffectV2) effect.applyRemoteConfig(cfg);
          if (effect is FlashEffect) effect.applyRemoteConfig(cfg);
        }
        debugPrint('[Visualizer] Remote DSP config applied: $cfg');
      }
    });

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
    _lastLoggedPalette = _appState.settings.palette.name;
    _sessionEventLogger.start(
      effect:  _appState.settings.style.name,
      palette: _lastLoggedPalette,
      role:    widget.role.name,
    );
    _lastEventFlushMs = DateTime.now().millisecondsSinceEpoch;
    _lastBetaFlushMs  = _lastEventFlushMs;
    _betaFirstFlushDone = false;
    // Client role: cache group latency so it's available on the hot-path
    // without reading the provider on every audio frame (40 Hz).
    if (widget.role == VisualizerRole.client) {
      _lastGroupLatencyMs = ref.read(groupControllerProvider).latencyMs;
      _groupStateSubscription = ref.listenManual<GroupState>(
        groupControllerProvider,
        (_, next) { _lastGroupLatencyMs = next.latencyMs; },
      );
    }

    // 4-hour hard limit: warn user 5 min before, then auto-close.
    _sessionWarnTimer = Timer(_sessionMaxDuration - _sessionWarnBefore, () {
      if (mounted && !_isDisposed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Session bo samodejno zaprta čez 5 minut (4 h limit).'),
            duration: Duration(seconds: 10),
          ),
        );
      }
    });
    _sessionMaxTimer = Timer(_sessionMaxDuration, () {
      if (mounted && !_isDisposed && !_sessionClosed) {
        _exitVisualizer(intentional: true);
      }
    });

    _adaptiveThresh.reset();
    _adaptiveThresh.onThresholdChanged = (thresh, dir) {
      if (_sessionEventLogger.isStarted) {
        _sessionEventLogger.logThresholdAdaptation(
          newThreshold: thresh,
          direction: dir,
          totalBeats: _adaptiveThresh.totalBeats,
        );
      }
    };
    final deviceGrade = ref.read(sharedPreferencesProvider).getString('device_grade');
    SupabaseService.insertAppSession(
      sessionId: _supabaseSessionId,
      role: widget.role.name,
      effect: _appState.settings.style.name,
      paletteColors: sessionColors.map(colorToHex).join(','),
      appVersion: AppInfo.version,
      eventCode: widget.session?.eventCode,
      deviceGrade: deviceGrade,
    );
    // Record the DSP config for this app version (one row per version, idempotent).
    SupabaseService.upsertDspVersionConfig(
      appVersion:      AppInfo.version,
      threshBase:      _adaptiveThresh.baseThreshold,
      threshNudge:     AdaptiveBeatThreshold.kNudgeStep,
      threshMin:       AdaptiveBeatThreshold.kMinThreshold,
      threshMax:       AdaptiveBeatThreshold.kMaxThreshold,
      threshBadMax:    AdaptiveBeatThreshold.kMaxBadRatio,
      threshBadMin:    AdaptiveBeatThreshold.kMinBadRatio,
      threshWindowN:   AdaptiveBeatThreshold.kWindowBeats,
      bpmRangeMin:     BeatDetector.kMinBpm,
      bpmRangeMax:     BeatDetector.kMaxBpm,
      bpmSmoothing:    BeatDetector.kBpmSmoothing,
      bpmDecayDefault: BeatDetector.kBpmDecayBase,
      bpmMaxMissed:    BeatDetector.kMaxMissedBeats,
      phaseSnapWin:    BeatDetector.kPhaseSnapWindow,
      phaseCorrection: BeatDetector.kPhaseCorrection,
    );
    if (widget.role != VisualizerRole.solo) {
      _analyticsGroupSyncStart = DateTime.now();
    }
    if (widget.role == VisualizerRole.host) {
      Analytics.groupSyncStarted();
    }


    // Load hint dismissed state — persisted across app restarts
    _hintEverDismissed =
        ref.read(sharedPreferencesProvider).getBool('visualizer_hint_shown') ??
            false;
    _showHint = !_hintEverDismissed;
    if (_showHint) {
      _hintDismissTimer = Timer(const Duration(seconds: 5), _dismissHint);
    }
  }

  /// Start heartbeat for group mode (host sends, client monitors + replies).
  void _startHeartbeat() {
    if (widget.role == VisualizerRole.solo) return;

    if (widget.role == VisualizerRole.host) {
      // Host → clients: heartbeat every 3 s so clients know the host is alive.
      // Routes via NAN data path or UDP — same path as sync ticks — so this
      // also reaches NAN-only clients when audio analysis is briefly paused
      // (e.g. during the 4-second audio watchdog restart window).
      _heartbeatSendTimer = Timer.periodic(_heartbeatInterval, (_) {
        _groupRepo.sendSyncPacket(BinaryPacket(
          type: PacketType.heartbeat,
          payload: Uint8List(0),
        ));
      });
    } else if (widget.role == VisualizerRole.client) {
      // Client → host: send heartbeat every 20 s so the host can detect
      // silent disconnects (WiFi drop, battery saver, app killed).
      // Uses _groupRepo.sendSyncPacket so all transport paths (NAN, unicast,
      // broadcast) are tried automatically.
      _heartbeatSendTimer?.cancel();
      _heartbeatSendTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (_allowedHostAddress == null) return; // not connected yet
        _groupRepo.sendSyncPacket(BinaryPacket(
          type: PacketType.heartbeat,
          payload: Uint8List(0),
        ));
      });
      // Client: also monitor for host heartbeat timeout.
      _resetHeartbeatTimeout();
    }
  }

  /// Save original brightness and compute battery-based cap.
  /// Skips if Flash mode is active (screen stays dark).
  Future<void> _setupBrightness() async {
    try {
      _originalBrightness ??= await ScreenBrightness.instance.application;
      // Don't override brightness in Flash mode — screen should stay dark
      if (_currentStyle == EffectStyle.flash) return;
      await _loadDeviceBrightnessFactor();
      // Compute battery/thermal cap and SwapEffect quality multiplier.
      await _recomputeBrightnessCap();
      // Seed both the energy average and smoothBrightness to the midpoint of
      // the palette-aware range so the first frame isn't jarring.
      final (seedFloor, seedCeiling) = _brightnessRange();
      _brightnessEnergyAvg = 0.5;
      _smoothBrightness = (seedFloor + seedCeiling) / 2.0;
      // Apply immediately — don't wait for first audio frame
      final initialBrightness = _appState.settings.autoBrightness
          ? _smoothBrightness
          : 0.60 * _maxBrightness;
      await ScreenBrightness.instance.setApplicationScreenBrightness(initialBrightness);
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
    _maxBrightness = runtime.targetBrightness * _deviceBrightnessFactor;
    _runtimeQualityMult = runtime.shouldForceMinimal
        ? 2.5
        : (runtime.shouldReduceQuality ? 1.5 : 1.0);
    final active = _currentEffect;
    if (active is SwapEffect) {
      active.setRuntimeQualityMultiplier(_runtimeQualityMult);
    }
  }

  /// Periodically re-checks battery during a session so the brightness cap
  /// tracks a draining battery (the cap is otherwise frozen until resume).
  void _startBrightnessRecheck() {
    _brightnessRecheckTimer?.cancel();
    _brightnessRecheckTimer =
        Timer.periodic(const Duration(seconds: 90), (_) async {
      if (_isDisposed || !mounted || _currentStyle == EffectStyle.flash) return;
      try {
        await _recomputeBrightnessCap();
        if (_isDisposed) return;
        // Auto-brightness OFF won't re-apply on its own, so push the updated
        // manual level now. When ON, _updateAutoBrightness re-clamps to the
        // new palette-aware range on the next frame automatically.
        if (!_appState.settings.autoBrightness) {
          await ScreenBrightness.instance
              .setApplicationScreenBrightness(0.60 * _maxBrightness);
        }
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
  void _updateAutoBrightness(double energyLevel) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // Throttle to every ~100 ms (10 Hz)
    if (nowMs - _lastBrightnessUpdateMs < 100) return;
    _lastBrightnessUpdateMs = nowMs;

    // Low-pass on energy: α=0.025 at 10 Hz → τ ≈ 4 seconds.
    // Brightness now tracks "is this a quiet part or a loud part?"
    // rather than pulsing on every beat.
    _brightnessEnergyAvg += (energyLevel - _brightnessEnergyAvg) * 0.025;

    final (floor, ceiling) = _brightnessRange();
    final target = (floor + _brightnessEnergyAvg * (ceiling - floor))
        .clamp(floor, ceiling);

    // Slow uniform smoothing (τ ≈ 2 s) — no asymmetric attack/release
    // needed since the energy signal is already filtered above.
    _smoothBrightness += (target - _smoothBrightness) * 0.05;
    _smoothBrightness = _smoothBrightness.clamp(floor, ceiling);

    try {
      ScreenBrightness.instance.setApplicationScreenBrightness(_smoothBrightness);
    } catch (_) {}
  }

  /// Restore original brightness when leaving the visualizer.
  Future<void> _restoreBrightness() async {
    try {
      if (_originalBrightness != null) {
        await ScreenBrightness.instance.setApplicationScreenBrightness(_originalBrightness!);
      } else {
        await ScreenBrightness.instance.resetApplicationScreenBrightness();
      }
    } catch (_) {
      // Best-effort restore
    }
  }

  /// Reset the heartbeat timeout timer (called when any packet from host is received).
  void _resetHeartbeatTimeout() {
    _lastPacketReceivedMs = DateTime.now().millisecondsSinceEpoch;
    _heartbeatTimeoutTimer?.cancel();
    _connectionLostTimer?.cancel();
    if (_isConnectionLost && mounted && !_isDisposed) {
      // Reconnected — reset sequence tracking so gap detection starts fresh
      _lastReceivedSequence = 0;
      _packetLossCount = 0;
      setState(() {
        _isConnectionLost = false;
        _isHostGone = false;
      });
    }
    _heartbeatTimeoutTimer = Timer(_heartbeatTimeout, () {
      if (mounted && !_isDisposed) {
        setState(() => _isConnectionLost = true);
        _connectionLostTimer = Timer(_hostGoneTimeout, () {
          if (mounted && !_isDisposed) {
            setState(() => _isHostGone = true);
          }
        });
      }
    });
  }
  
  /// Actively rejoin the host's group (called from the Reconnect button).
  /// Restarts the UDP transport, then sends a JOIN_REQUEST so the host
  /// responds with JOIN_ACK — which in turn calls _resetHeartbeatTimeout()
  /// and clears the "Host disconnected" overlay automatically.
  Future<void> _rejoinGroup() async {
    final session = widget.session;
    if (session == null) return;
    await _startAudio(); // Restarts UDP transport (Fix 1 ensures client transport is re-wired)
    _groupRepo.sendRejoinRequest(
      session.eventCode,
      pin: session.lockPin,
    );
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

  /// Start audio capture.
  /// Permission is expected to be granted before navigating here.
  Future<void> _startAudio() async {
    if (widget.role != VisualizerRole.client) {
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
        // start() succeeded — but the controller might still have fallen back
        // to simulated audio internally (non-permission native error). Surface
        // that so the diagnostic banner can show "mic unavailable".
        if (mounted && !_isDisposed) {
          setState(() => _audioBackendFailed = _audioController.isUsingFallback);
        }
        _analyzedSubscription = _audioController.analyzedStream.listen(
          _onAnalyzedData,
          onError: (_) {},
          cancelOnError: false,
        );
        _resetWatchdog();
      } catch (e) {
        final errorMsg = e.toString().toLowerCase();
        if (errorMsg.contains('permission') || errorMsg.contains('denied')) {
          if (mounted && !_isDisposed) setState(() => _hasPermissionError = true);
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      Analytics.appBackgrounded(wasInGroup: widget.role != VisualizerRole.solo);
      TorchService.off();
      // Freeze the render ticker while backgrounded — no point driving the
      // CustomPainter when the surface is not visible. Restarted on resume.
      if (_renderTicker.isActive) _renderTicker.stop();
      _analyzedSubscription?.cancel();
      _analyzedSubscription = null;
      _audioController.stop();
      _brightnessRecheckTimer?.cancel();
      // Cancel heartbeat timeout — backgrounding is not a connection failure
      _heartbeatTimeoutTimer?.cancel();
      if (widget.role == VisualizerRole.host || widget.role == VisualizerRole.client) {
        _udpTransport.stop();
      }
    } else if (state == AppLifecycleState.resumed) {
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
      _startAudio();
      // Restore heartbeat state accurately based on time since last packet.
      // If the host went away while we were backgrounded, show disconnected.
      // If we were only backgrounded briefly, restore normal sync state.
      if (widget.role == VisualizerRole.client) {
        final elapsed = DateTime.now().millisecondsSinceEpoch - _lastPacketReceivedMs;
        if (_lastPacketReceivedMs > 0 &&
            elapsed > _heartbeatTimeout.inMilliseconds &&
            mounted && !_isDisposed) {
          final isGone = elapsed > _hostGoneTimeout.inMilliseconds;
          setState(() {
            _isConnectionLost = true;
            _isHostGone = isGone;
          });
          if (!isGone) {
            _connectionLostTimer = Timer(_hostGoneTimeout, () {
              if (mounted && !_isDisposed) setState(() => _isHostGone = true);
            });
          }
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
    // Keep portrait only — orientation is locked app-wide
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  /// Closes the session: fires PostHog events, writes ended_at + DSP batch
  /// to Supabase. Idempotent — safe to call from both _exitVisualizer() and
  /// dispose(). _exitVisualizer() awaits it so Supabase data is written before
  /// the beta rating sheet appears; dispose() calls it fire-and-forget as a
  /// fallback when the user kills the app without the normal exit flow.
  Future<void> _closeSession() async {
    if (_sessionClosed) return;
    _sessionClosed = true;
    _sessionMaxTimer?.cancel();
    _sessionWarnTimer?.cancel();

    final durationS =
        DateTime.now().difference(_analyticsSessionStart).inSeconds;

    if (widget.role != VisualizerRole.solo && _analyticsGroupSyncStart != null) {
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

    // Collect session event timeline
    final sessionEvents = _sessionEventLogger.isStarted
        ? _sessionEventLogger.finish()
        : null;

    // Compute frame rendering performance (p95 frame time and drop rate at 30fps).
    double? frameP95Ms;
    double? frameDropPct;
    if (_frameTimesMs.length > 30) {
      final sorted = List.of(_frameTimesMs)..sort();
      final idx = (sorted.length * 0.95).floor().clamp(0, sorted.length - 1);
      frameP95Ms = double.parse(sorted[idx].toStringAsFixed(1));
      final drops = sorted.where((t) => t > 33.3).length;
      frameDropPct = double.parse(((drops / sorted.length) * 100).toStringAsFixed(1));
    }

    // Compute session quality report BEFORE stopSession clears the buffers.
    final report = SessionReport.compute(
      snapshots:    BetaTelemetryService.snapshotCopy(),
      beatEvents:   BetaTelemetryService.beatEventsCopy(),
      durationS:    durationS,
      appVersion:   AppInfo.version,
      role:         widget.role.name,
      venueProfile: venueProfile,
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
      ),
      BetaTelemetryService.stopSession(
        // Packet loss is only meaningful for clients receiving syncTick packets.
        // _lastReceivedSequence approximates total packets host sent to this client.
        packetLossCount: widget.role == VisualizerRole.client ? _packetLossCount : 0,
        totalPackets: widget.role == VisualizerRole.client ? _lastReceivedSequence : 0,
      ),
    ]);
  }

  @override
  void dispose() {
    _isDisposed = true; // guard all pending async callbacks immediately
    // Fallback: close the session if _exitVisualizer() was never called
    // (e.g. OS killed the app). Fire-and-forget — dispose() is synchronous.
    _closeSession();
    WidgetsBinding.instance.removeObserver(this);
    // NOTE: SystemChrome is restored in _exitVisualizer() BEFORE pop
    WakelockPlus.disable();
    _appStateSubscription?.close();
    _groupStateSubscription?.close();
    _analyzedSubscription?.cancel();
    _settingsSubscription?.cancel();
    _udpSubscription?.cancel();
    _silenceSubscription?.cancel();
    _silenceAutoCloseTimer?.cancel();
    _silenceDetector.dispose();
    _renderTicker.dispose();
    _heartbeatSendTimer?.cancel();
    _heartbeatTimeoutTimer?.cancel();
    _brightnessRecheckTimer?.cancel();
    _connectionLostTimer?.cancel();
    _audioWatchdog?.cancel();
    _tapTimer?.cancel();
    _hintDismissTimer?.cancel();
    _clientCountTimer?.cancel();
    _overlayTimer?.cancel();
    _sessionMaxTimer?.cancel();
    _sessionWarnTimer?.cancel();
    _repaintNotifier.dispose();
    _slowTickerTimer?.cancel();
    _slowTicker.dispose();
    _activeColorsNotifier.dispose();
    // Ensure torch is off when leaving
    TorchService.off();
    // Restore notification/ring volumes (safety net)
    _deviceStateChannel.unmuteForVisualizer();
    // Restore brightness (safety net — _exitVisualizer should handle this)
    _restoreBrightness();
    // Stop audio capture to release microphone
    _audioController.stop();
    // Release effect cache (dispose releases sensor subscriptions etc.)
    for (final effect in _effectCache.values) {
      effect.reset();
      effect.dispose();
    }
    _effectCache.clear();
    super.dispose();
  }



  /// Reset the watchdog timer — called on every audio frame.
  void _resetWatchdog() {
    // Only reset the restart counter after 60 consecutive stable frames (~2s).
    // Resetting on every frame would allow a single transient frame after a
    // watchdog restart to clear the counter, causing infinite restart loops
    // on intermittently failing microphones.
    _stableAudioFrames++;
    if (_stableAudioFrames >= 60) {
      _watchdogRestartCount = 0;
      _stableAudioFrames = 60; // cap to prevent overflow
    }
    _audioWatchdog?.cancel();
    _audioWatchdog = Timer(_watchdogTimeout, _onWatchdogTimeout);
  }

  void _onWatchdogTimeout() {
    if (!mounted) return;
    _stableAudioFrames = 0; // reset stable-audio counter on timeout
    _watchdogRestartCount++;
    if (_watchdogRestartCount > _watchdogMaxRestarts) {
      _sessionEventLogger.logError('audio_watchdog',
          'No audio frames for ${_watchdogTimeout.inSeconds}s — giving up after $_watchdogMaxRestarts restarts');
      // Backend failure (mic occupied, native crash, etc.) — NOT a permission
      // problem. Show the diagnostic banner so the user can retry without
      // being told to "Allow microphone" they already granted.
      if (mounted && !_isDisposed) {
        setState(() => _audioBackendFailed = true);
      }
      return;
    }
    _sessionEventLogger.logError('audio_watchdog',
        'No audio frames for ${_watchdogTimeout.inSeconds}s — restarting ($_watchdogRestartCount/$_watchdogMaxRestarts)');
    _analyzedSubscription?.cancel();
    _analyzedSubscription = null;
    _audioController.stop().then((_) {
      if (mounted && !_isDisposed) _startAudio();
    }).catchError((_) {
      // Stop can fail if the native recorder is already torn down — the next
      // watchdog tick (or a manual retry) will attempt recovery again.
    });
  }

  void _onAnalyzedData(AnalyzedAudio analyzed) {
    if (!mounted || _isDisposed) return;
    _resetWatchdog();

    _lastFeatures = analyzed.raw;
    _lastAnalyzed = analyzed;
    if (!_hasNativeDsp && analyzed.raw.nativeOsf != null) _hasNativeDsp = true;
    BetaTelemetryService.onAudioFrame(analyzed);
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
    _sessionEventLogger.sampleBeat(
      bpm:        analyzed.bpm,
      isBeat:     analyzed.isBeat,
      bpmConf:    analyzed.bpmConfidence,
      isGoodBeat: isGoodBeat,
      clockState: analyzed.beatClockState.name,
      rms:        analyzed.normalizedRms,
      gainMult:   analyzed.gainFactor,
      onsetThresh: analyzed.onsetThreshold,
    );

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
    if (_lastBeatClockState != null && _lastBeatClockState != currentClockState) {
      _sessionEventLogger.logBeatClockTransition(
        from: _lastBeatClockState!.name,
        to:   currentClockState.name,
        bpm:  analyzed.bpm,
        conf: analyzed.bpmConfidence,
      );
    }
    _lastBeatClockState = currentClockState;

    // BPM jump detection — log when BPM changes >15% in one frame (harmonic snap).
    if (_lastLoggedBpm > 0 && analyzed.bpm > 0) {
      final ratio = (analyzed.bpm - _lastLoggedBpm).abs() / _lastLoggedBpm;
      if (ratio > 0.15) {
        _sessionEventLogger.logBpmJump(
          from: _lastLoggedBpm,
          to:   analyzed.bpm,
          conf: analyzed.bpmConfidence,
        );
      }
    }
    if (analyzed.bpm > 0) _lastLoggedBpm = analyzed.bpm;

    // Venue calibration — log once when the 5-second ambient scan completes.
    if (!_venueCalibrationLogged) {
      final analyzer = _audioController.analyzer;
      if (analyzer.isCalibrated) {
        _venueCalibrationLogged = true;
        _capturedVenueProfile = analyzer.venueProfile.name;
        final cal = analyzer.calibrationSettings;
        _sessionEventLogger.logVenueCalibration(
          profile:     analyzer.venueProfile.name,
          noiseFloor:  cal.noiseFloor,
          sensitivity: cal.onsetSensitivityMultiplier,
          reliable:    analyzer.isCalibrationReliable,
        );
      }
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Periodic event flush: write accumulated events to Supabase every 2 min
    // so data survives crashes and the final update isn't the single point of failure.
    // Uses patchAppSessionProgress — does not set ended_at (dashboard LIVE badge).
    if (_sessionEventLogger.isStarted &&
        nowMs - _lastEventFlushMs >= _eventFlushIntervalMs) {
      _lastEventFlushMs = nowMs;
      final durationS = ((nowMs - (_sessionEventLogger.startMs ?? nowMs)) / 1000).round();
      SupabaseService.patchAppSessionProgress(
        sessionId: _supabaseSessionId,
        durationS: durationS,
        peakMembers: _analyticsPeakDeviceCount,
        venueProfile: _capturedVenueProfile,
        hasNativeDsp: _hasNativeDsp,
        events: _sessionEventLogger.currentEvents,
      );
    }

    // Beta telemetry mid-session flush: UPSERT snapshots + beat events.
    // First flush after 60 s (reduces crash data-loss window from 5 min to 1 min).
    // Subsequent flushes every 5 min to keep DB load low during long sessions.
    final betaFlushInterval = _betaFirstFlushDone
        ? _betaFlushIntervalMs
        : _betaFirstFlushIntervalMs;
    if (nowMs - _lastBetaFlushMs >= betaFlushInterval) {
      _betaFirstFlushDone = true;
      _lastBetaFlushMs = nowMs;
      BetaTelemetryService.flushMidSession(_supabaseSessionId);
    }

    // Process silence detection
    _silenceDetector.process(analyzed.raw);

    // Host mode: send sync data to clients at adaptive rate:
    //   30 Hz on beat / strong onset — tight visual sync when it matters most
    //   20 Hz normal — balanced throughput during active audio
    //    8 Hz silence — minimal traffic when nothing is happening
    final syncInterval = (analyzed.isBeat || analyzed.raw.onset > 0.5)
        ? _syncTickIntervalBeatMs
        : analyzed.energyLevel < _syncSilenceEnergyThresh
            ? _syncTickIntervalSilentMs
            : _syncTickIntervalNormalMs;
    if (widget.role == VisualizerRole.host &&
        (nowMs - _lastSyncTickMs) >= syncInterval) {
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

    // Update active display colors (rainbow cycles on beat; others sync with settings)
    _updateActiveColors(settings, gated, nowMs);

    // Auto-brightness: use gated energy so ambient noise doesn't affect brightness
    if (settings.autoBrightness && _currentStyle != EffectStyle.flash) {
      _updateAutoBrightness(gated.energyLevel);
    }
    // Drive visual effects with gated audio
    _currentEffect?.onAnalyzedAudio(gated, nowMs, settings);

    // Pre-beat anticipation: warm up flash as beat approaches (80ms window).
    // beatPhase 0.82→0.90 = ~80ms before beat fires at 120BPM.
    // Max pre-warm is 10% of full flash to avoid false-positive feel.
    final preBeat = gated.bpmConfidence > 0.3 && gated.beatPhase >= 0.82
        ? ((gated.beatPhase - 0.82) / 0.08).clamp(0.0, 1.0)
        : 0.0;
    if (preBeat > 0 && _currentStyle != EffectStyle.flash &&
        _currentStyle != EffectStyle.basic &&
        _beatFlashIntensity < preBeat * 0.10) {
      _beatFlashIntensity = preBeat * 0.10;
    }

    // Beat flash — confidence-scaled radial impact on confirmed beats.
    // locked(conf>0.6)=100%, drifting(0.3–0.6)=75%, searching(<0.3)=50%
    if (gated.isBeat && _currentStyle != EffectStyle.flash) {
      final osf = analyzed.raw.nativeOsf ?? analyzed.normalizedOnset;
      // Adaptive threshold: record this beat's OSF quality (host/solo only).
      // Freeze upward adaptation during searching — beats fired then are
      // phase-wrap guesses with low OSF, not real onsets, so they must not
      // drive the threshold higher into the next stable passage.
      if (widget.role != VisualizerRole.client) {
        _adaptiveThresh.recordBeat(
          osf: osf,
          freezeUpward: gated.beatClockState == BeatConfidence.searching,
        );
      }
      // OSF gate + visual flash: skip for SwapEffect (pure color swap, no overlay).
      if (_currentStyle != EffectStyle.basic && osf >= _adaptiveThresh.current) {
        final confMult = gated.bpmConfidence < 0.3 ? 0.50
            : gated.bpmConfidence < 0.6 ? 0.75 : 1.00;
        final clockScale = switch (gated.beatClockState) {
          BeatConfidence.locked   => 1.00,
          BeatConfidence.drifting => 0.75,
          BeatConfidence.searching => 0.40,
        };
        _beatFlashIntensity = 0.22 * gated.energyLevel.clamp(0.3, 1.0) * confMult * clockScale;
      }
    }

    // Analytics: beat_detected — throttled to once per 30 s
    if (gated.isBeat && nowMs - _analyticsLastBeatEventMs >= _analyticsBeatThrottleMs) {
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
          _analyticsPeakGroupDeviceCount = max(_analyticsPeakGroupDeviceCount, count);
        } else {
          Analytics.deviceLeftGroup(reason: 'disconnect');
        }
        _analyticsLastDeviceCount = count;
      }
    }

    // Toggle physical torch when in Flash mode
    if (_currentEffect is FlashEffect) {
      TorchService.setTorch((_currentEffect as FlashEffect).active);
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
      if (_allowedHostAddress != null && src != null && src != _allowedHostAddress) {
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
      }
    }

    if (packet.type == PacketType.syncTick) {
      _resetHeartbeatTimeout();

      // Detect and count packet loss
      final seq = packet.sequence;
      if (_lastReceivedSequence > 0 && seq > _lastReceivedSequence + 1) {
        _packetLossCount += seq - _lastReceivedSequence - 1;
      }
      _lastReceivedSequence = seq;

      // Parse sync payload: audio features + host beat data
      final analyzed = _parseSyncPayload(packet.payload);
      if (analyzed != null) {
        _onAnalyzedData(analyzed);
      }
    } else if (packet.type == PacketType.heartbeat) {
      _resetHeartbeatTimeout();
    } else if (packet.type == PacketType.settingsSync &&
        widget.role == VisualizerRole.client) {
      _resetHeartbeatTimeout();
      _applyHostSettings(packet.payload);
    } else if (packet.type == PacketType.joinAck &&
        widget.role == VisualizerRole.client) {
      // Host accepted our rejoin request — clear the disconnected overlay.
      // Refresh allowed host address in case the host's IP changed (e.g. restart).
      final rejoinSrc = packet.sourceAddress ?? packet.nanPeerId;
      if (rejoinSrc != null) _allowedHostAddress = rejoinSrc;
      _resetHeartbeatTimeout();
    } else if (packet.type == PacketType.showPhase &&
        widget.role == VisualizerRole.client) {
      _resetHeartbeatTimeout();
      if (packet.payload.length >= 2) {
        final newPhase   = packet.payload[0].clamp(0, 2);
        final newHolding = packet.payload[1].clamp(0, 1);
        setState(() {
          _guestPhase = newPhase;
          // Update holdingEffect live so branding/dark choice is always current
          if (widget.session != null) {
            // We can't mutate session; store locally in the screen state
            _liveHoldingEffect = newHolding;
          }
        });
      }
    } else if (packet.type == PacketType.audienceCmd &&
        widget.role == VisualizerRole.client) {
      _handleAudienceCmd(packet.payload);
    }
  }

  void _handleAudienceCmd(Uint8List payload) {
    try {
      final map = dart_convert.jsonDecode(
          dart_convert.utf8.decode(payload)) as Map<String, dynamic>;
      final t = map['t'] as String?;
      if (t == 'pollResult') {
        // Live vote update — only update counts, no overlay change
        final raw = map['counts'] as Map<String, dynamic>?;
        if (raw != null && mounted) {
          setState(() {
            _guestPollVotes = raw.map(
                (k, v) => MapEntry(int.tryParse(k) ?? 0, v as int));
          });
        }
        return;
      }
      _overlayTimer?.cancel();
      final dur = (map['dur'] as int?) ?? 10;
      setState(() {
        _audienceOverlay = map;
        if (t == 'poll') {
          _guestPollVotes = {};
          _hasVoted       = false;
        }
      });
      if (dur > 0) {
        _overlayTimer = Timer(Duration(seconds: dur), () {
          if (mounted) setState(() => _audienceOverlay = null);
        });
      }
    } catch (_) {}
  }

  void _sendPollVote(String pollId, int optIdx) {
    if (_hasVoted) return;
    setState(() { _hasVoted = true; });
    final session = widget.session;
    if (session == null) return;
    try {
      final bytes = dart_convert.utf8.encode(
          dart_convert.jsonEncode({'t': 'vote', 'id': pollId, 'opt': optIdx}));
      ref.read(groupRepositoryProvider).sendSyncPacket(BinaryPacket(
        type:    PacketType.audienceCmd,
        payload: Uint8List.fromList(bytes),
      ));
    } catch (_) {}
  }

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
        ? List<double>.generate(blen, (i) => prevBands[i] * inv + curBands[i] * alpha,
            growable: false)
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
  /// Wire format: [Palette:U8][Style:U8][C1:U32LE][C2:U32LE][C3:U32LE][AllowGuestEffects:U8] = 15 bytes.
  void _sendSettingsSync(VisualizerSettings s) {
    final buf = Uint8List(15);
    final view = ByteData.view(buf.buffer);
    buf[0] = s.palette.index;
    buf[1] = s.style.index;
    view.setUint32(2, s.customColor1?.toARGB32() ?? 0, Endian.little);
    view.setUint32(6, s.customColor2?.toARGB32() ?? 0, Endian.little);
    view.setUint32(10, s.customColor3?.toARGB32() ?? 0, Endian.little);
    buf[14] = _guestEffectsAllowed ? 1 : 0;
    _groupRepo.sendSyncPacket(BinaryPacket(
      type: PacketType.settingsSync,
      payload: buf,
    ));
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

    final notifier = ref.read(appStateProvider.notifier);
    if (palette == ColorPalette.custom) {
      notifier.setCustomColors(
        Color(c1 != 0 ? c1 : 0xFFFFFFFF),
        Color(c2 != 0 ? c2 : 0xFFFFFFFF),
        Color(c3 != 0 ? c3 : 0xFFFFFFFF),
      );
    } else {
      notifier.setPalette(palette);
    }
    // Follow host's style only if guest effects are locked (not allowed)
    if (!_guestEffectsAllowed) {
      notifier.setStyle(style);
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
    _syncPayloadBuf[74] = flags;
    return _syncPayloadBuf;
  }

  /// Parse sync payload from host. Returns AnalyzedAudio with host's beat data.
  /// Falls back to local analysis if payload is old format (no beat data).
  AnalyzedAudio? _parseSyncPayload(Uint8List payload) {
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
      if (payload.length >= audioSize + 17 + 14 &&
          payload[audioSize + 17] == _syncVersion) {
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
      }

      // Store beat phase metadata for render-tick interpolation. The v2
      // flywheelPhase equals beatPhase for current hosts, but we keep the
      // separate variable so a future host can send a smoother flywheel
      // without breaking the client-side extrapolator here.
      _syncBeatPhase = flywheelPhase;
      _syncBeatIntervalMs = bpm > 0 ? 60000.0 / bpm : 0.0;
      _syncBeatPhaseReceivedAtMs = DateTime.now().millisecondsSinceEpoch;

      // Still run auto-gain locally for display normalization.
      final localAnalyzed = _audioController.analyzer.analyze(smoothed);

      // Clamp the section index defensively in case a future host adds
      // values we do not know about — unknown → steady.
      final safeSection = musicalSection >= 0 &&
              musicalSection < MusicalSection.values.length
          ? MusicalSection.values[musicalSection]
          : MusicalSection.steady;

      return AnalyzedAudio(
        raw: smoothed,
        normalizedEnv: localAnalyzed.normalizedEnv,
        normalizedOnset: localAnalyzed.normalizedOnset,
        normalizedRms: localAnalyzed.normalizedRms,
        bpm: bpm.toDouble(),
        bpmConfidence: bpmConfidence.toDouble(),
        beatPhase: beatPhase.toDouble(),
        isBeat: isBeat,
        spectralCentroid: localAnalyzed.spectralCentroid,
        energyLevel: energyLevel.toDouble(),
        energyProfile: localAnalyzed.energyProfile,
        gainFactor: localAnalyzed.gainFactor,
        onsetBufferCount: localAnalyzed.onsetBufferCount,
        msToNextBeat: msToNextBeat,
        flywheelPhase: flywheelPhase,
        barIndex: barIndex,
        beatInBar: beatInBar,
        isDownbeat: isDownbeat,
        musicalSection: safeSection,
        isDropEdge: isDropEdge,
      );
    } else {
      // Legacy format: run full local analysis (backward compat)
      return _audioController.analyzer.analyze(smoothed);
    }
  }

  /// Update [_activeColorsNotifier] when palette or custom colors change.
  void _updateActiveColors(VisualizerSettings settings, AnalyzedAudio gated, int nowMs) {
    final newColors = resolveColors(settings);
    final cur = _activeColorsNotifier.value;
    // Compare element values, not list identity — avoids spurious repaints
    bool changed = cur.length != newColors.length;
    if (!changed) {
      for (int i = 0; i < newColors.length; i++) {
        if (cur[i] != newColors[i]) { changed = true; break; }
      }
    }
    if (!changed) return;
    _activeColorsNotifier.value = newColors;
    // Session event log: record palette change with timestamp
    final newPalette = settings.palette.name;
    if (newPalette != _lastLoggedPalette) {
      _sessionEventLogger.logPaletteChange(from: _lastLoggedPalette, to: newPalette);
      _lastLoggedPalette = newPalette;
    }
    // Reset brightness energy average and smooth seed on palette change so the
    // screen adapts to the new palette's range immediately, not over 4 seconds.
    if (settings.autoBrightness && _currentStyle != EffectStyle.flash) {
      _brightnessEnergyAvg = 0.5;
      final (f, c) = _brightnessRange();
      _smoothBrightness = ((f + c) / 2.0).clamp(f, c);
    }
  }

  /// Noise gate: when raw RMS is below [_noiseFloorRms], proportionally
  /// suppress all audio-reactive features to prevent ambient noise from
  /// triggering colour changes. Silence detector and debug overlay are
  /// unaffected and always receive the original signal.
  AnalyzedAudio _applyNoiseGate(AnalyzedAudio a) {
    final rawRms = a.raw.rms;
    if (rawRms >= _noiseFloorRms) return a;
    final gate = (rawRms / _noiseFloorRms).clamp(0.0, 1.0);
    final gatedRaw = AudioFeatures(
      env: a.raw.env * gate,
      onset: a.raw.onset * gate,
      bands: [for (final b in a.raw.bands) b * gate],
      rms: rawRms * gate,
      peak: a.raw.peak * gate,
      timestamp: a.raw.timestamp,
      spectralCentroid: a.raw.spectralCentroid,
      spectralFlux: a.raw.spectralFlux != null ? a.raw.spectralFlux! * gate : null,
    );
    return AnalyzedAudio(
      raw: gatedRaw,
      normalizedEnv: a.normalizedEnv * gate,
      normalizedOnset: a.normalizedOnset * gate,
      normalizedRms: a.normalizedRms * gate,
      bpm: a.bpm,
      bpmConfidence: a.bpmConfidence,
      beatPhase: a.beatPhase,
      isBeat: gate > 0.6 && a.isBeat,
      spectralCentroid: a.spectralCentroid,
      energyLevel: a.energyLevel * gate,
      energyProfile: a.energyProfile,
      gainFactor: a.gainFactor,
      onsetBufferCount: a.onsetBufferCount,
    );
  }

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
    // Analytics: fire visualization_duration for the outgoing style
    if (_analyticsLastStyle != null && _analyticsLastStyle != style) {
      final secs = DateTime.now().difference(_analyticsVizStart).inSeconds;
      if (secs > 0) {
        Analytics.visualizationDuration(
          style: _analyticsLastStyle!.name,
          durationSeconds: secs,
        );
      }
      _analyticsVizStart = DateTime.now();
      // Session event log: record effect change with timestamp
      _sessionEventLogger.logEffectChange(
        from: _analyticsLastStyle!.name,
        to:   style.name,
      );
    }
    _analyticsLastStyle = style;
    _analyticsStylesUsed.add(style.name);

    // Turn off torch and restore brightness when switching away from Flash mode
    if (_currentStyle == EffectStyle.flash && style != EffectStyle.flash) {
      TorchService.off();
      _setupBrightness(); // Restore normal brightness
    }
    // Dim screen to minimum when entering Flash mode (screen looks off)
    if (style == EffectStyle.flash && _currentStyle != EffectStyle.flash) {
      try {
        ScreenBrightness.instance.setApplicationScreenBrightness(0.0);
      } catch (_) {}
    }
    _currentStyle = style;
    // Force the next ticker frame to repaint immediately — don't let the idle
    // throttle delay showing a freshly selected effect by up to 250ms.
    _lastRepaintUs = 0;
    _currentEffect = _effectCache.putIfAbsent(style, () {
      switch (style) {
        case EffectStyle.basic:
          final swap = SwapEffect();
          swap.onRotation = _audioController.analyzer.notifyVisualRotation;
          // Item A: diagnostic logging for swap trigger paths and block reasons.
          // SessionEventLogger aggregates these per 10s window inside beat_sample,
          // so this stays cheap even at >1 swap/sec.
          swap.onSwapPath    = _sessionEventLogger.logSwap;
          swap.onSwapBlocked = _sessionEventLogger.logSwapBlocked;
          swap.onSwapPhase   = (phase, isDownbeat) =>
              _sessionEventLogger.logSwapPhase(phase, isDownbeat: isDownbeat);
          if (_remoteConfig != null) swap.applyRemoteConfig(_remoteConfig!);
          // Remote config applies first so its se_strong_min_gap / gap_floor values
          // become the baseline; runtime multiplier then scales those values for
          // low-battery / thermal conditions. Order matters — runtime is the
          // outermost layer (device safety > server tuning > code defaults).
          if (_runtimeQualityMult > 1.0) {
            swap.setRuntimeQualityMultiplier(_runtimeQualityMult);
          }
          return swap;
        case EffectStyle.pulse:
          final pulse = PulseEffectV2();
          if (_remoteConfig != null) pulse.applyRemoteConfig(_remoteConfig!);
          return pulse;
        case EffectStyle.flow:
          return BarsEffect();
        case EffectStyle.flash:
          final flash = FlashEffect();
          if (_remoteConfig != null) flash.applyRemoteConfig(_remoteConfig!);
          return flash;
      }
    });
  }



  /// Dismiss gesture hint and persist so it never shows again.
  void _dismissHint() {
    _hintEverDismissed = true;
    _hintDismissTimer?.cancel();
    ref.read(sharedPreferencesProvider).setBool('visualizer_hint_shown', true);
    if (mounted && !_isDisposed) setState(() => _showHint = false);
  }

  /// Triple tap → exit visualizer and permanently dismiss the hint.
  void _handleTap() {
    _tapCount++;
    // Update visual dot indicator
    if (mounted && !_isDisposed) {
      setState(() => _tapVisualCount = _tapCount);
    }
    HapticFeedback.selectionClick();
    _tapTimer?.cancel();
    _tapTimer = Timer(const Duration(milliseconds: 550), () {
      _tapCount = 0;
      if (mounted && !_isDisposed) setState(() => _tapVisualCount = 0);
    });
    if (_tapCount >= 3) {
      _tapCount = 0;
      _tapTimer?.cancel();
      _hintEverDismissed = true;
      HapticFeedback.heavyImpact();
      if (mounted && !_isDisposed) setState(() => _tapVisualCount = 0);
      _exitVisualizer(intentional: true);
    }
  }

  /// Long press → toggle debug overlay.
  void _handleLongPress() {
    setState(() => _debugOverlayVisible = !_debugOverlayVisible);
    HapticFeedback.heavyImpact();
  }

  /// Swipe left/right → cycle through non-Flash effect styles.
  void _handleHorizontalSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 200) return;

    // Flash excluded from swipe cycle — only selectable in Settings
    const swipeable = [EffectStyle.basic, EffectStyle.pulse, EffectStyle.flow];
    final currentIndex = swipeable.indexWhere((s) => s == _currentStyle);
    final safeIndex = currentIndex < 0 ? 0 : currentIndex;

    final nextIndex = velocity < 0
        ? (safeIndex + 1) % swipeable.length
        : (safeIndex - 1 + swipeable.length) % swipeable.length;

    final nextStyle = swipeable[nextIndex];
    HapticFeedback.selectionClick();
    ref.read(appStateProvider.notifier).setStyle(nextStyle);
    _updateActiveEffect(nextStyle);
  }

  /// Restore system UI before popping to prevent visual "jump"
  /// Exit the visualizer.
  ///
  /// [intentional] — true only for explicit user-initiated exits (triple-tap,
  /// menu "Exit" button). The beta rating sheet is shown only on intentional
  /// exits; back-button presses and connection-loss "Leave" taps pass false
  /// so the sheet is skipped (the user hasn't decided to end their session,
  /// they may just be navigating to Settings or recovering from a disconnect).
  Future<void> _exitVisualizer({bool intentional = false}) async {
    if (_exiting) return;
    _exiting = true;
    // Freeze the visualizer immediately. Without this, the render ticker keeps
    // firing while the beta rating sheet is open and the effect animates in
    // the background (deltaTimeMs-driven), which is distracting. Stopping the
    // ticker leaves the last painted frame on screen until we pop.
    if (_renderTicker.isActive) _renderTicker.stop();
    _slowTickerTimer?.cancel();
    _slowTickerTimer = null;
    try {
      // Ensure torch is off before leaving
      TorchService.off();
      // Restore notification/ring volumes
      await _deviceStateChannel.unmuteForVisualizer();
      // Stop audio capture before leaving
      await _audioController.stop();
      // Restore original brightness
      await _restoreBrightness();
      // Restore system UI BEFORE popping
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      // Wait one frame for UI to stabilize
      await Future.delayed(const Duration(milliseconds: 50));
    } catch (_) {
      // Best-effort cleanup — always navigate back
    }
    // Close session (PostHog + Supabase) BEFORE showing the rating sheet so
    // that app_sessions.ended_at and beta_dsp_log are written first and the
    // rating FK reference points to a fully-closed session row.
    await _closeSession();

    // Beta rating — only on intentional exits for opted-in testers
    if (intentional && mounted && BetaTelemetryService.shouldShowRating) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFFF2EDE3),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => const _BetaRatingSheet(),
      );
    }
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
    // is hidden so padding.top is 0 on Android and equals the hardware cutout
    // height on iOS (e.g. ~59 dp on iPhone 14/15/16 Pro with Dynamic Island).
    final edgePad = MediaQuery.paddingOf(context);
    final topInset = edgePad.top; // 0 on Android, 47–59 on notch/island iPhones
    final bottomInset = edgePad.bottom; // 0 on Android, 34 on iPhones with home bar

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
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _exitVisualizer();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
        child: Scaffold(
          primary: false,
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              RepaintBoundary(
                child: GestureDetector(
                  onTap: _handleTap,
                  onLongPress: _handleLongPress,
                  onHorizontalDragEnd: _handleHorizontalSwipe,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _repaintNotifier,
                    builder: (context, _, child) {
                      return CustomPaint(
                        size: Size.infinite,
                        painter: VisualizerPainter(
                          settings: settings,
                          colors: _activeColorsNotifier.value,
                          lastFeatures: _lastFeatures,
                          currentEffect: _currentEffect,
                          deltaTimeMs: _frameTimeMs > 0 ? _frameTimeMs : 16.67,
                        ),
                      );
                    },
                  ),
                ),
              ),
              // Beat flash overlay — radial white burst on every confirmed beat.
              // Driven by the render ticker so it decays smoothly between frames.
              ValueListenableBuilder<bool>(
                valueListenable: _repaintNotifier,
                builder: (context, _, child) {
                  if (_beatFlashIntensity <= 0.001 || _currentStyle == EffectStyle.flash) {
                    return const SizedBox.shrink();
                  }
                  return IgnorePointer(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _BeatFlashPainter(_beatFlashIntensity),
                    ),
                  );
                },
              ),
              // Triple-tap progress dots — bottom-centre, auto-dismiss after timeout
              if (_tapVisualCount > 0)
                Positioned(
                  bottom: bottomInset + 16,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(3, (i) {
                        final filled = i < _tapVisualCount;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: filled
                                ? Colors.white.withValues(alpha: 0.85)
                                : Colors.white.withValues(alpha: 0.25),
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              // Demo mode badge — fades in, polished style
              Positioned(
                top: topInset + 8,
                right: 16,
                child: AnimatedOpacity(
                  opacity: audioController.isUsingFallback ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 600),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.2),
                        width: 0.5,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.sensors_rounded, size: 12, color: Colors.white),
                        SizedBox(width: 4),
                        Text(
                          'DEMO',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Host: connected-count badge — top-left, amber when near NAN limit (≥7)
              if (widget.role == VisualizerRole.host)
                Positioned(
                  top: topInset + 8,
                  left: 16,
                  child: _HostCountBadge(
                    count: _connectedCount,
                    isNan: _groupRepo.isNanReady,
                  ),
                ),

              // Client: signal quality badge — top-left (rebuilt every ticker frame)
              if (widget.role == VisualizerRole.client && !_isConnectionLost)
                Positioned(
                  top: topInset + 8,
                  left: 16,
                  child: ValueListenableBuilder<int>(
                    valueListenable: _slowTicker,
                    builder: (context, value, child) => _ClientSignalBadge(
                      lastPacketMs: _lastPacketReceivedMs,
                      isNan: _groupRepo.isNanReady,
                    ),
                  ),
                ),

              // Guest phase overlay: waiting (0) or ended (2)
              if (widget.role == VisualizerRole.client)
                Positioned.fill(
                  child: AnimatedOpacity(
                    opacity: _guestPhase == 1 ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 700),
                    child: IgnorePointer(
                      ignoring: _guestPhase == 1,
                      child: _GuestPhaseOverlay(
                        phase: _guestPhase,
                        eventName: widget.session?.eventName ?? '',
                        holdingEffect: _liveHoldingEffect ??
                            (widget.session?.holdingEffect ?? 1),
                        scheduledStartMs: widget.session?.scheduledStartMs,
                        onExit: _exitVisualizer,
                      ),
                    ),
                  ),
                ),

              // Connection lost overlay (group mode) — animated fade
              Positioned.fill(
                child: AnimatedOpacity(
                  opacity: (_isConnectionLost && widget.role == VisualizerRole.client) ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 350),
                  child: IgnorePointer(
                    ignoring: !(_isConnectionLost && widget.role == VisualizerRole.client),
                    child: GestureDetector(
                      onTap: () {},
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.85),
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.wifi_off_rounded,
                                size: 48,
                                color: Colors.white38,
                              ),
                              const SizedBox(height: 20),
                              Text(
                                _isHostGone ? 'Host not found' : 'Host disconnected',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _isHostGone
                                    ? 'The host may have left the session.'
                                    : 'They went offline or moved out of range.',
                                style: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 24),
                              if (!_isHostGone) ...[
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    TextButton(
                                      onPressed: _rejoinGroup,
                                      child: const Text(
                                        'Reconnect',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    TextButton(
                                      onPressed: _exitVisualizer,
                                      child: const Text(
                                        'Exit',
                                        style: TextStyle(
                                          color: Colors.white38,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ] else ...[
                                TextButton(
                                  onPressed: _exitVisualizer,
                                  child: const Text(
                                    'Exit',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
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
              // Smart audio-status overlay — minimal dimmed full-screen with
              // "No audio detected" and a diagnosed reason underneath.
              // Tapping dismisses (or opens Settings / re-requests permission
              // depending on the root cause).
              Positioned.fill(
                child: AudioStatusBanner(
                  status: _diagnoseAudioStatus(audioController.isUsingFallback),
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
                    final status = _diagnoseAudioStatus(audioController.isUsingFallback);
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
              // Gesture hint pill — compact, non-blocking, auto-dismisses after 5s
              if (_showHint)
                Positioned(
                  bottom: bottomInset + 36,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: GestureDetector(
                      onTap: _dismissHint,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 11),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.swipe_rounded,
                                size: 15, color: Colors.white60),
                            const SizedBox(width: 6),
                            const Text(
                              'Swipe to change',
                              style: TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.1,
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 13,
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              color: Colors.white24,
                            ),
                            const Icon(Icons.touch_app_rounded,
                                size: 15, color: Colors.white38),
                            const SizedBox(width: 6),
                            const Text(
                              'Tap 3× to exit',
                              style: TextStyle(
                                color: Colors.white38,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Audience interaction overlay (client only)
              if (_audienceOverlay != null &&
                  widget.role == VisualizerRole.client)
                _AudienceOverlay(
                  data:       _audienceOverlay!,
                  pollVotes:  _guestPollVotes,
                  hasVoted:   _hasVoted,
                  onVote:     _sendPollVote,
                  onDismiss:  () {
                    _overlayTimer?.cancel();
                    setState(() => _audienceOverlay = null);
                  },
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

            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Beat Flash — radial white gradient that fades out after each beat impact.
// Lives outside the RepaintBoundary so it composites on top of everything.
// ─────────────────────────────────────────────────────────────────────────────
class _BeatFlashPainter extends CustomPainter {
  final double intensity;
  _BeatFlashPainter(this.intensity);

  @override
  void paint(Canvas canvas, Size size) {
    if (intensity <= 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.longestSide * 0.75;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: intensity * 0.55),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(_BeatFlashPainter old) => old.intensity != intensity;
}

// ─────────────────────────────────────────────────────────────────────────────
// Host connected-count badge.
// Green < 7 clients; amber ≥ 7 (approaching 8-client NAN data path limit).
// ─────────────────────────────────────────────────────────────────────────────
class _HostCountBadge extends StatelessWidget {
  final int count;
  final bool isNan;

  const _HostCountBadge({required this.count, required this.isNan});

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();

    final nearLimit = count >= 7;
    final bgColor = nearLimit
        ? const Color(0xFFE07B2A).withValues(alpha: 0.85) // amber warning
        : Colors.black.withValues(alpha: 0.55);
    final textColor = nearLimit ? Colors.white : Colors.white70;
    // Transport dot: teal = NAN data path, dim = UDP only
    final dotColor = isNan
        ? const Color(0xFF0F7C85)
        : Colors.white.withValues(alpha: 0.35);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(
              color: textColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 3),
          Text(
            count == 1 ? 'phone' : 'phones',
            style: TextStyle(color: textColor, fontSize: 11, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Beta rating sheet — post-session quality prompt for opted-in testers.
// Shown once per session after exit, only if BetaTelemetryService.shouldShowRating.
// ─────────────────────────────────────────────────────────────────────────────
class _BetaRatingSheet extends StatefulWidget {
  const _BetaRatingSheet();

  @override
  State<_BetaRatingSheet> createState() => _BetaRatingSheetState();
}

class _BetaRatingSheetState extends State<_BetaRatingSheet> {
  int _rating = 0;
  final _commentController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_rating == 0) return;
    setState(() => _sending = true);
    await BetaTelemetryService.sendRating(
      _rating,
      comment: _commentController.text.trim(),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF0F7C85);
    const titleColor = AppColors.textPrimary;
    const subColor = Color(0xFF5E6B73);
    final bottom = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'How well did the beat sync?',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Helps us improve BPM detection',
            style: TextStyle(fontSize: 12, color: subColor),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final star = i + 1;
              return GestureDetector(
                onTap: () => setState(() => _rating = star),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    star <= _rating
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: 36,
                    color: star <= _rating ? accent : Colors.black26,
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _commentController,
            maxLines: 2,
            decoration: const InputDecoration(
              hintText: 'Anything else? (optional)',
              border: OutlineInputBorder(),
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _sending ? null : () => Navigator.pop(context),
                  child: const Text('Skip'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: (_sending || _rating == 0) ? null : _send,
                  child: _sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Send'),
                ),
              ),
            ],
          ),
        ],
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

    final ageMs = DateTime.now().millisecondsSinceEpoch - lastPacketMs;
    // 3 bars: all green < 2s; 2 yellow < 5s; 1 red otherwise
    final bars = ageMs < 2000 ? 3 : ageMs < 5000 ? 2 : 1;
    final barColor = bars == 3
        ? const Color(0xFF4CAF50)
        : bars == 2
            ? const Color(0xFFFFEB3B)
            : const Color(0xFFF44336);
    final dotColor = isNan
        ? const Color(0xFF0F7C85)
        : Colors.white.withValues(alpha: 0.35);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 0.5),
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
                  color: active ? barColor : Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(1),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

// ── Guest phase overlay ───────────────────────────────────────────────────────
// Shown on top of the visualizer when client is waiting (phase=0) or
// the show has ended (phase=2). Fades out when the show goes live (phase=1).
// ─────────────────────────────────────────────────────────────────────────────

class _GuestPhaseOverlay extends StatefulWidget {
  final int phase;           // 0=waiting, 2=ended
  final String eventName;
  final int holdingEffect;   // 0=Dark, 1=Branding
  final int? scheduledStartMs;
  final VoidCallback onExit;

  const _GuestPhaseOverlay({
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
    if (widget.scheduledStartMs != null && widget.phase == 0 && _ticker == null) {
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
    final remaining = DateTime.fromMillisecondsSinceEpoch(ms)
        .difference(DateTime.now());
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

  @override
  Widget build(BuildContext context) {
    final isEnded   = widget.phase == 2;
    final countdown = isEnded ? '' : _formatCountdown();
    final hasCountdown = countdown.isNotEmpty;

    // Dark mode (waiting only): pure black, no content
    if (!isEnded && widget.holdingEffect == 0) {
      return Stack(
        children: [
          const ColoredBox(color: Color(0xFF060606)),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 48),
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Izhod', style: TextStyle(color: Colors.white54)),
              ),
            ),
          ),
        ],
      );
    }

    return ColoredBox(
      color: const Color(0xFF060606),
      child: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            if (widget.eventName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: Text(
                  widget.eventName,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFEEEEEE),
                    height: 1.3,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            if (hasCountdown) ...[
              Text(
                countdown,
                style: const TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFCCCCCC),
                  letterSpacing: 2,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'until show starts',
                style: TextStyle(fontSize: 12, color: Color(0xFF777777)),
              ),
            ] else
              Text(
                isEnded ? 'Show ended' : 'Starting soon',
                style: const TextStyle(fontSize: 13, color: Color(0xFF555555)),
              ),
            const Spacer(),
            if (isEnded)
              Padding(
                padding: const EdgeInsets.only(bottom: 32),
                child: TextButton(
                  onPressed: widget.onExit,
                  child: const Text(
                    'Exit',
                    style: TextStyle(
                      color: Color(0xFF555555),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Audience interaction overlay (guest side)
// ─────────────────────────────────────────────────────────────────────────────

class _AudienceOverlay extends StatelessWidget {
  final Map<String, dynamic> data;
  final Map<int, int> pollVotes;
  final bool hasVoted;
  final void Function(String pollId, int optIdx) onVote;
  final VoidCallback onDismiss;

  const _AudienceOverlay({
    required this.data,
    required this.pollVotes,
    required this.hasVoted,
    required this.onVote,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF0F7C85);
    final t = data['t'] as String? ?? '';
    final totalVotes = pollVotes.values.fold(0, (a, b) => a + b);

    Widget card(Widget child) => Positioned(
      left: 20, right: 20,
      bottom: MediaQuery.of(context).padding.bottom + 24,
      child: Material(
        color: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF111111).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          padding: const EdgeInsets.all(18),
          child: child,
        ),
      ),
    );

    if (t == 'raffle') {
      final winner = data['winner'] as int?;
      final label  = data['label'] as String? ?? 'Winner';
      return card(Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('🎰  $label',
              style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600,
                color: Colors.white70, letterSpacing: 0.4)),
          const SizedBox(height: 8),
          if (winner != null)
            Text('#$winner',
                style: const TextStyle(
                  fontSize: 52, fontWeight: FontWeight.w900,
                  color: Colors.white)),
          const SizedBox(height: 4),
          const Text('is the winner!',
              style: TextStyle(fontSize: 13, color: Colors.white60)),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onDismiss,
            child: const Text('Dismiss',
                style: TextStyle(fontSize: 12, color: Colors.white38)),
          ),
        ],
      ));
    }

    if (t == 'msg') {
      final title = data['title'] as String?;
      final body  = data['body']  as String? ?? '';
      return card(Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title.isNotEmpty) ...[
            Text(title,
                style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700,
                  color: Colors.white)),
            const SizedBox(height: 6),
          ],
          Text(body,
              style: const TextStyle(
                fontSize: 14, color: Colors.white70, height: 1.4)),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onDismiss,
            child: const Text('Dismiss',
                style: TextStyle(fontSize: 12, color: Colors.white38)),
          ),
        ],
      ));
    }

    if (t == 'poll') {
      final pollId = data['id'] as String? ?? '';
      final q      = data['q']  as String? ?? '';
      final opts   = (data['opts'] as List<dynamic>?)
                         ?.map((e) => e as String).toList() ?? [];
      return card(Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('📊  $q',
              style: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w700,
                color: Colors.white)),
          const SizedBox(height: 12),
          ...opts.asMap().entries.map((e) {
            final idx   = e.key;
            final opt   = e.value;
            final votes = pollVotes[idx] ?? 0;
            final frac  = hasVoted && totalVotes > 0
                ? votes / totalVotes : 0.0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: hasVoted ? null : () => onVote(pollId, idx),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  decoration: BoxDecoration(
                    color: hasVoted
                        ? Colors.white.withValues(alpha: 0.06)
                        : accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: hasVoted
                            ? Colors.white12
                            : accent.withValues(alpha: 0.5)),
                  ),
                  clipBehavior: Clip.hardEdge,
                  child: Stack(
                    children: [
                      if (hasVoted && frac > 0)
                        Positioned.fill(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: frac,
                            child: Container(
                                color: accent.withValues(alpha: 0.25)),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(opt,
                                  style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600,
                                    color: Colors.white)),
                            ),
                            if (hasVoted)
                              Text('$votes',
                                  // ignore: prefer_const_constructors
                                  style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w700,
                                    color: accent)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (hasVoted)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: GestureDetector(
                onTap: onDismiss,
                child: const Text('Dismiss',
                    style: TextStyle(fontSize: 12, color: Colors.white38)),
              ),
            ),
        ],
      ));
    }

    return const SizedBox.shrink();
  }
}

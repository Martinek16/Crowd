import 'dart:async';
import 'dart:convert' as dart_convert;
import 'dart:io';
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
import '../../audio/silence_detector.dart';
import '../../audio/mic_diagnostics.dart';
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
import 'debug_overlay.dart';
import '../group_mode/group_repository.dart';
import '../group_mode/group_session.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/analytics.dart';
import '../../core/app_info.dart';
import '../../core/beta_telemetry_service.dart';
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

  // Watchdog: restart audio if no features arrive for too long
  Timer? _audioWatchdog;
  static const _watchdogTimeout = Duration(seconds: 4);

  // Silence detection
  final SilenceDetector _silenceDetector = SilenceDetector();
  SilenceKind _silenceKind = SilenceKind.none;
  bool _startupSilenceDismissed = false;
  bool _stalledSilenceDismissed = false;
  MicDiagnostics? _lastMicDiagnostics;
  bool _stallRecoveryAttempted = false;
  
  // Effects State — cached to avoid re-allocation
  final Map<EffectStyle, VisualizerEffect> _effectCache = {};
  VisualizerEffect? _currentEffect;
  EffectStyle? _currentStyle;

  // Permission error state
  bool _hasPermissionError = false;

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
      ValueNotifier(const [Color(0xFF5B2C6F), Color(0xFFFFEB3B)]);

  // Brightness
  double? _originalBrightness;
  double _maxBrightness = 1.0; // capped by battery level
  double _smoothBrightness = 0.3; // smoothed audio-driven brightness
  int _lastBrightnessUpdateMs = 0; // throttle screen brightness calls

  // Heartbeat state (group mode)
  Timer? _heartbeatSendTimer;
  Timer? _heartbeatTimeoutTimer;
  Timer? _connectionLostTimer;
  bool _isConnectionLost = false;
  bool _isHostGone = false;
  int _lastPacketReceivedMs = 0; // tracks last host packet for accurate resume detection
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
  // Guards _closeSession() so it runs at most once per screen instance.
  // _exitVisualizer() calls it explicitly (with await) so data is in Supabase
  // before the rating sheet appears; dispose() calls it as a fallback for
  // app-kill / force-close scenarios.
  bool _sessionClosed = false;

  // Sync sequence counter (for packet loss detection in group mode)
  int _syncSequence = 0;
  int _lastReceivedSequence = 0;
  int _packetLossCount = 0;

  // Sync tick rate limiting — max 20 Hz to avoid saturating uplink with many clients
  static const _syncTickIntervalMs = 50; // 20 Hz
  int _lastSyncTickMs = 0;

  // Pre-allocated 61-byte sync payload buffer — reused every frame (zero-alloc hot path)
  final _syncPayloadBuf = Uint8List(61);
  final _syncPayloadFloat = Float32List(4); // [BPM, BeatPhase, Conf, Energy]

  // Beat phase interpolation for client mode — smooths phase between sync ticks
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
        // Decay beat flash — frame-rate-independent exp release (~100ms half-life)
        if (_beatFlashIntensity > 0.002) {
          final dt = (_frameTimeMs / 1000.0).clamp(0.0, 0.1);
          _beatFlashIntensity *= exp(-7.0 * dt);
        } else {
          _beatFlashIntensity = 0.0;
        }
      }
      _lastTickerTimestampUs = nowUs;
      _repaintNotifier.value = !_repaintNotifier.value;
    });
    _renderTicker.start();

    // Setup silence detection
    _silenceSubscription = _silenceDetector.silenceStream.listen((kind) async {
      if (!mounted || _isDisposed) return;
      setState(() => _silenceKind = kind);
      if (kind == SilenceKind.none) {
        // Audio recovered — reset recovery flag so a future stall can retry.
        _stallRecoveryAttempted = false;
        return;
      }

      // Stalled: attempt one silent pipeline restart before the user notices.
      // If frames return, the detector will emit `none` and dismiss the
      // overlay automatically. If silence persists, the overlay stays.
      if (kind == SilenceKind.stalled && !_stallRecoveryAttempted) {
        _stallRecoveryAttempted = true;
        unawaited(_attemptStallRecovery());
      }

      final diag = await MicDiagnosticsService.fetch();
      if (mounted && !_isDisposed) {
        setState(() => _lastMicDiagnostics = diag);
      }
    });

    _startAudio();
    _startHeartbeat();
    _deviceStateChannel.muteForVisualizer();

    // Host: poll connected count every 2 s and rebuild badge when it changes.
    if (widget.role == VisualizerRole.host) {
      _clientCountTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final n = _groupRepo.memberCount - 1; // exclude host itself
        if (n != _connectedCount && mounted && !_isDisposed) {
          setState(() => _connectedCount = n);
        }
      });
    }
    // Analytics + Supabase session init
    _supabaseSessionId = Analytics.startSession();
    BetaTelemetryService.startSession(
      _supabaseSessionId,
      optIn: ref.read(analyticsOptInProvider),
    );
    Analytics.sessionStarted();
    _analyticsLastStyle = _appState.settings.style;
    _analyticsStylesUsed.add(_analyticsLastStyle!.name);
    final sessionColors = resolveColors(_appState.settings);
    SupabaseService.insertAppSession(
      sessionId: _supabaseSessionId,
      role: widget.role.name,
      effect: _appState.settings.style.name,
      paletteColors: sessionColors.map(colorToHex).join(','),
      appVersion: AppInfo.version,
      eventCode: widget.session?.eventCode,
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

  /// Start heartbeat for group mode (host sends, client monitors).
  void _startHeartbeat() {
    if (widget.role == VisualizerRole.solo) return;

    if (widget.role == VisualizerRole.host) {
      // Host: send heartbeat every 3 seconds
      _heartbeatSendTimer = Timer.periodic(_heartbeatInterval, (_) {
        final packet = BinaryPacket(
          type: PacketType.heartbeat,
          payload: Uint8List(0),
        );
        _udpTransport.send(packet, InternetAddress('255.255.255.255'), 4444);
      });
    } else if (widget.role == VisualizerRole.client) {
      // Client: monitor for heartbeat timeout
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
      // Compute max brightness based on battery level
      final runtime = await DeviceChecker.quickCheck();
      _maxBrightness = runtime.targetBrightness;
      // Seed to 50% so there's room to go up and down with audio
      _smoothBrightness = 0.50 * _maxBrightness;
      // Apply immediately — don't wait for first audio frame
      final initialBrightness = _appState.settings.autoBrightness
          ? _smoothBrightness
          : 0.70 * _maxBrightness;
      await ScreenBrightness.instance.setApplicationScreenBrightness(initialBrightness);
    } catch (_) {
      // Non-critical — brightness control not available on all devices
    }
  }

  /// Called from audio callback — smoothly adjusts screen brightness
  /// based on audio energy. Battery-relative floor/ceiling; slow release
  /// prevents jarring drops; moderate attack avoids abrupt jumps up.
  void _updateAutoBrightness(double energyLevel) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // Throttle to every ~100ms (~10 Hz)
    if (nowMs - _lastBrightnessUpdateMs < 100) return;
    _lastBrightnessUpdateMs = nowMs;

    // Floor = 10% so screen dims significantly at silence; ceiling = battery cap.
    // At energy=0.5 (typical music) → ~55% brightness; at peak → 100%.
    // Wide range ensures brightness really reacts to volume, not stuck near max.
    final floor = 0.10 * _maxBrightness;
    final target = (floor + energyLevel * (_maxBrightness - floor))
        .clamp(floor, _maxBrightness);

    // Asymmetric smoothing: moderate attack (~500 ms to 60 % of peak),
    // very slow release (~2 s) — eliminates jarring min↔max flicker.
    if (target > _smoothBrightness) {
      _smoothBrightness += (target - _smoothBrightness) * 0.18;
    } else {
      _smoothBrightness += (target - _smoothBrightness) * 0.04;
    }
    _smoothBrightness = _smoothBrightness.clamp(floor, _maxBrightness);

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
        }
        // Non-permission errors: controller already fell back to demo mode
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
      await _groupRepo.restartHostTransport();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      Analytics.appBackgrounded(wasInGroup: widget.role != VisualizerRole.solo);
      TorchService.off();
      _analyzedSubscription?.cancel();
      _analyzedSubscription = null;
      _audioController.stop();
      // Cancel heartbeat timeout — backgrounding is not a connection failure
      _heartbeatTimeoutTimer?.cancel();
      if (widget.role == VisualizerRole.host || widget.role == VisualizerRole.client) {
        _udpTransport.stop();
      }
    } else if (state == AppLifecycleState.resumed) {
      _hasPermissionError = false;
      _silenceDetector.reset();
      _startupSilenceDismissed = false;
      _stalledSilenceDismissed = false;
      _stallRecoveryAttempted = false;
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
    );
    Analytics.endSession();

    // Write session close + DSP batch to Supabase concurrently.
    await Future.wait([
      SupabaseService.updateAppSession(
        sessionId: _supabaseSessionId,
        durationS: durationS,
        peakMembers: _analyticsPeakDeviceCount,
      ),
      BetaTelemetryService.stopSession(),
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
    _analyzedSubscription?.cancel();
    _settingsSubscription?.cancel();
    _udpSubscription?.cancel();
    _silenceSubscription?.cancel();
    _silenceDetector.dispose();
    _renderTicker.dispose();
    _heartbeatSendTimer?.cancel();
    _heartbeatTimeoutTimer?.cancel();
    _connectionLostTimer?.cancel();
    _audioWatchdog?.cancel();
    _tapTimer?.cancel();
    _hintDismissTimer?.cancel();
    _clientCountTimer?.cancel();
    _overlayTimer?.cancel();
    _repaintNotifier.dispose();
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
    _audioWatchdog?.cancel();
    _audioWatchdog = Timer(_watchdogTimeout, _onWatchdogTimeout);
  }

  void _onWatchdogTimeout() {
    if (!mounted) return;
    _analyzedSubscription?.cancel();
    _analyzedSubscription = null;
    _audioController.stop().then((_) {
      if (mounted) _startAudio();
    });
  }

  /// Silent recovery for the 30s stall case: stop+restart the audio
  /// pipeline once. If frames return, the silence detector will flip back to
  /// `none` and the overlay disappears without the user seeing it.
  Future<void> _attemptStallRecovery() async {
    if (!mounted || _isDisposed) return;
    try {
      await _analyzedSubscription?.cancel();
      _analyzedSubscription = null;
      await _audioController.stop();
    } catch (_) {
      // Ignore — proceed to restart regardless.
    }
    if (!mounted || _isDisposed) return;
    _silenceDetector.reset();
    _startAudio();
  }

  /// Best-effort human-readable reason for the silence overlay.
  /// Uses controller error first, then a native diagnostics probe, then a
  /// generic fallback list if nothing specific can be determined.
  String _silenceReason(AudioReactiveController controller, bool isStalled) {
    final err = controller.errorMessage?.trim();
    if (err != null && err.isNotEmpty) {
      final lower = err.toLowerCase();
      if (lower.contains('permission') || lower.contains('denied')) {
        return 'Microphone permission was denied.\n'
            'Grant mic access in system settings, then return to the app.';
      }
      return 'Audio pipeline error:\n$err';
    }

    final specific = _lastMicDiagnostics?.probableCause();
    if (specific != null) {
      return 'Reason: $specific';
    }

    if (controller.state == AudioReadinessState.error) {
      return 'Audio pipeline reported an error.\n'
          'Try closing other apps that may be using the microphone.';
    }

    final header = isStalled
        ? 'The mic stream went silent for 30+ seconds. Possible causes:'
        : 'No sound has reached the mic yet. Possible causes:';
    return '$header\n'
        '• Another app is using the microphone (call, recorder, meeting app)\n'
        '• Microphone permission was revoked in system settings\n'
        '• Phone is muted, in silent/DND mode, or hardware mute switch is on\n'
        '• The OS suspended audio capture to save battery\n'
        '• There is simply no sound loud enough nearby';
  }

  void _onAnalyzedData(AnalyzedAudio analyzed) {
    if (!mounted || _isDisposed) return;
    _resetWatchdog();

    _lastFeatures = analyzed.raw;
    _lastAnalyzed = analyzed;
    BetaTelemetryService.onAudioFrame(analyzed);
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Process silence detection
    _silenceDetector.process(analyzed.raw);

    // Host mode: send sync data to clients at max 20 Hz to avoid saturating
    // uplink when many clients are connected (500 clients × 61 bytes × 40 Hz
    // would be ~1.2 MB/s — reduced to ~0.6 MB/s at 20 Hz).
    if (widget.role == VisualizerRole.host &&
        (nowMs - _lastSyncTickMs) >= _syncTickIntervalMs) {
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

    // Host: propagate settings to clients when palette/style changes.
    // Sent once on change (not every frame) so clients stay in sync even when
    // the host changes colours or effect mid-show.
    if (widget.role == VisualizerRole.host && settings != _lastSentSettings) {
      _lastSentSettings = settings;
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

    // Beat flash — brief radial impact on confirmed beats (non-Flash styles only)
    if (gated.isBeat && _currentStyle != EffectStyle.flash) {
      _beatFlashIntensity = 0.22 * gated.energyLevel.clamp(0.3, 1.0);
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
  /// Wire format: [Palette:U8][Style:U8][C1:U32LE][C2:U32LE][C3:U32LE] = 14 bytes.
  void _sendSettingsSync(VisualizerSettings s) {
    final buf = Uint8List(14);
    final view = ByteData.view(buf.buffer);
    buf[0] = s.palette.index;
    buf[1] = s.style.index;
    view.setUint32(2, s.customColor1?.toARGB32() ?? 0, Endian.little);
    view.setUint32(6, s.customColor2?.toARGB32() ?? 0, Endian.little);
    view.setUint32(10, s.customColor3?.toARGB32() ?? 0, Endian.little);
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
    // Write 44-byte AudioFeatures directly into the reusable buffer
    analyzed.raw.toRawBytesInto(_syncPayloadBuf);
    // Write beat data as 4 floats + 1 byte starting at offset 44
    _syncPayloadFloat[0] = analyzed.bpm;
    _syncPayloadFloat[1] = analyzed.beatPhase;
    _syncPayloadFloat[2] = analyzed.bpmConfidence;
    _syncPayloadFloat[3] = analyzed.energyLevel;
    _syncPayloadBuf.setRange(44, 60, _syncPayloadFloat.buffer.asUint8List());
    _syncPayloadBuf[60] = analyzed.isBeat ? 1 : 0;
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
      // New format: use host's beat data directly
      final beatView = ByteData.sublistView(payload, audioSize, audioSize + 17);
      final bpm = beatView.getFloat32(0, Endian.little);
      final beatPhase = beatView.getFloat32(4, Endian.little);
      final bpmConfidence = beatView.getFloat32(8, Endian.little);
      final energyLevel = beatView.getFloat32(12, Endian.little);
      final isBeat = beatView.getUint8(16) == 1;

      // Store beat phase metadata for render-tick interpolation
      _syncBeatPhase = beatPhase.toDouble();
      _syncBeatIntervalMs = bpm > 0 ? 60000.0 / bpm : 0.0;
      _syncBeatPhaseReceivedAtMs = DateTime.now().millisecondsSinceEpoch;

      // Still run auto-gain locally for display normalization
      final localAnalyzed = _audioController.analyzer.analyze(smoothed);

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
    if (cur.length != newColors.length) {
      _activeColorsNotifier.value = newColors;
      return;
    }
    for (int i = 0; i < newColors.length; i++) {
      if (cur[i] != newColors[i]) {
        _activeColorsNotifier.value = newColors;
        return;
      }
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
      bands: a.raw.bands.map((b) => b * gate).toList(),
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

  void _updateActiveEffect(EffectStyle style) {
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
    _currentEffect = _effectCache.putIfAbsent(style, () {
      switch (style) {
        case EffectStyle.basic:
          return SwapEffect();
        case EffectStyle.pulse:
          return PulseEffectV2();
        case EffectStyle.flow:
          return BarsEffect();
        case EffectStyle.flash:
          return FlashEffect();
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
        backgroundColor: const Color(0xFFF7F4EE),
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
    final appState = ref.watch(appStateProvider);
    final settings = appState.settings;
    // audioControllerProvider is a static Provider<T> — its value never changes,
    // so ref.read() is equivalent but avoids a superfluous Riverpod listener
    // that can fire markNeedsBuild() on a defunct element during teardown.
    final audioController = ref.read(audioControllerProvider);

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
                  bottom: 40,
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
                top: 48,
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
                  top: 48,
                  left: 16,
                  child: _HostCountBadge(
                    count: _connectedCount,
                    isNan: _groupRepo.isNanReady,
                  ),
                ),

              // Client: signal quality badge — top-left (rebuilt every ticker frame)
              if (widget.role == VisualizerRole.client && !_isConnectionLost)
                Positioned(
                  top: 48,
                  left: 16,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _repaintNotifier,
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
              // Silence overlay — animated fade
              Builder(builder: (context) {
                final dismissedForKind = _silenceKind == SilenceKind.startup
                    ? _startupSilenceDismissed
                    : _silenceKind == SilenceKind.stalled
                        ? _stalledSilenceDismissed
                        : true;
                final showOverlay = _silenceKind != SilenceKind.none &&
                    !audioController.isUsingFallback &&
                    !dismissedForKind;
                final isStalled = _silenceKind == SilenceKind.stalled;
                final title = isStalled
                    ? 'Audio input stalled'
                    : 'No audio detected';
                final subtitle = isStalled
                    ? 'Mic stopped delivering signal'
                    : 'Play music nearby';
                final reason = _silenceReason(audioController, isStalled);
                return Positioned.fill(
                  child: AnimatedOpacity(
                    opacity: showOverlay ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 350),
                    child: IgnorePointer(
                      ignoring: !showOverlay,
                      child: GestureDetector(
                        onTap: () {
                          final wasStalled = _silenceKind == SilenceKind.stalled;
                          _silenceDetector.dismiss();
                          setState(() {
                            _silenceKind = SilenceKind.none;
                            if (wasStalled) {
                              _stalledSilenceDismissed = true;
                            } else {
                              _startupSilenceDismissed = true;
                            }
                          });
                        },
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.78),
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.volume_off_rounded,
                                  size: 48,
                                  color: Colors.white38,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  subtitle,
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Text(
                                  reason,
                                  textAlign: TextAlign.left,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 28),
                                const Text(
                                  'Tap anywhere to close this window',
                                  style: TextStyle(
                                    color: Colors.white38,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
              // Gesture hint pill — compact, non-blocking, auto-dismisses after 5s
              if (_showHint)
                Positioned(
                  bottom: MediaQuery.of(context).padding.bottom + 36,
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
        ? const Color(0xFF1FA2AD)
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
    const accent = Color(0xFF1FA2AD);
    const titleColor = Color(0xFF121717);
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
        ? const Color(0xFF1FA2AD)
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
      return const ColoredBox(color: Color(0xFF060606));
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
                style: TextStyle(fontSize: 12, color: Color(0xFF444444)),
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
    const accent = Color(0xFF1FA2AD);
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
          GestureDetector(
            onTap: onDismiss,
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
          GestureDetector(
            onTap: onDismiss,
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

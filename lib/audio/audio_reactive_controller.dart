import 'dart:async';
import 'package:flutter/services.dart';
import 'audio_features.dart';
import 'audio_analyzer.dart';
import 'audio_reactive_bridge.dart';
import 'quality_profile.dart';
import 'simulated_audio_source.dart';
import '../performance/performance_manager.dart';

/// Readiness state of the audio reactive system.
enum AudioReadinessState {
  idle,
  initializing,
  running,
  error,
}

/// Main controller for audio-reactive features.
/// Exposes stream of audio features, quality profile, and start/stop methods.
class AudioReactiveController {
  final AudioReactiveBridge _bridge = AudioReactiveBridge();
  late final PerformanceManager _performanceManager;
  AudioAnalyzer _analyzer = AudioAnalyzer();

  final _featuresController = StreamController<AudioFeatures>.broadcast();
  final _analyzedController = StreamController<AnalyzedAudio>.broadcast();
  AudioReadinessState _state = AudioReadinessState.idle;
  StreamSubscription<AudioEvent>? _eventSubscription;
  StreamSubscription<AudioFeatures>? _simulatedSubscription;
  SimulatedAudioFeaturesSource? _simulatedSource;
  String? _errorMessage;
  bool _isUsingFallback = false;
  Completer<void>? _startCompleter;

  AudioReactiveController() {
    _performanceManager = PerformanceManager(_bridge);
  }

  /// issue-106: when true, mic frames are only published on [featuresStream]
  /// and never fed to the analyzer. A group guest uses the shared analyzer for
  /// the HOST's features, so its own mic (acoustic-lag measurement) must not
  /// touch that state. Process-wide controller: the screen that sets it resets
  /// it on dispose.
  bool featuresOnly = false;

  /// Current readiness state.
  AudioReadinessState get state => _state;

  /// Current quality profile.
  QualityProfile get currentProfile => _performanceManager.currentProfile;

  /// How many times the profile dropped this session (§13 confounder).
  int get profileDowngrades => _performanceManager.downgradeCount;

  /// UI quality level (0=low, 1=medium, 2=high).
  int get uiQualityLevel => _performanceManager.uiQualityLevel;

  /// Stream of audio features.
  Stream<AudioFeatures> get featuresStream => _featuresController.stream;

  /// Stream of analyzed audio with BPM, beat phase, auto-gain, etc.
  Stream<AnalyzedAudio> get analyzedStream => _analyzedController.stream;

  /// Access the analyzer for direct queries. Read it through this getter every
  /// time — [beginShow] may replace the instance, so never cache it in a field.
  AudioAnalyzer get analyzer => _analyzer;

  /// Marks the start of a new SHOW (a new VisualizerScreen), not of an audio
  /// session: pause/resume and the audio watchdog restart capture inside one
  /// show and must keep its config, so they never call this. The org dash does
  /// not call it yet: it reads only the frozen v1 config and its stop/start is a
  /// pause inside one event (issue-3 follow-up).
  ///
  /// This controller lives for the whole process (audioControllerProvider is
  /// not autoDispose), so its analyzer used to carry the previous show's
  /// config (~320 "absent key = keep" fields) and learned state (tempo dwell,
  /// BEX, native-source choice, …) into the next show until that show's row
  /// arrived — and some state for longer. issue-3, SPEC R7.
  ///
  /// With `show_fresh_analyzer` set on the outgoing analyzer the new show gets a
  /// new [AudioAnalyzer], i.e. the analyzer state the first show of the process
  /// starts from. Process-wide state outside the analyzer stays as it is:
  /// the DspParams registry (incl. learned DspLearner values), the `clar*`
  /// globals in visualizer_effects.dart, AbSplit and the native plugin's
  /// config. The old analyzer is dropped: it owns no timers or subscriptions,
  /// and the event callbacks read [_analyzer] per frame, so there is never a
  /// second pipeline. Returns true when the analyzer was replaced.
  bool beginShow() {
    if (!_analyzer.freshPerShow) return false;
    _analyzer = AudioAnalyzer();
    return true;
  }

  /// Last effective direct-onset gate reported by native telemetry (~1 Hz).
  /// 0.0 until the first telemetry event arrives (or on builds that don't
  /// report it). Equals native_osf_beat_thresh unless the adaptive path
  /// lowered it — logged per beat_sample window as `osf_gate`.
  /// The device's own measured mic->emit latency (ms), 0 until it reports one.
  double get lastCaptureLatencyMs => _lastCaptureLatencyMs;
  double _lastCaptureLatencyMs = 0.0;

  double get lastAdaptiveOsfThresh => _lastAdaptiveOsfThresh;
  double _lastAdaptiveOsfThresh = 0.0;

  /// Mean native `processFrame` time (ms) over the last ~1 s telemetry window,
  /// measured WITHOUT the blocking capture read. 0 until the first event, and
  /// on builds/platforms that don't report it — see [TelemetryData.dspOnlyMs].
  double get lastDspOnlyMs => _lastDspOnlyMs;
  double _lastDspOnlyMs = 0.0;

  /// Cumulative native octave demotions (2×-lock halvings) this capture, logged
  /// per beat_sample window as `oct`. Tells a deliberate demotion apart from a
  /// resonator locking onto the sub-harmonic — see [TelemetryData.dspOctaveHalves].
  int get lastOctaveHalves => _lastOctaveHalves;
  int _lastOctaveHalves = 0;

  /// Push a native DSP config update without restarting capture.
  /// Called by [VisualizerScreen] after the `dsp_version_config` fetch
  /// completes, so values learned by the fleet reach the plugin immediately.
  /// Errors are swallowed — a failed push must never kill the audio pipeline.
  /// Latest published tempo → native PLL (`pll_tempo_inject`).
  Future<void> pushPublishedTempo(double bpm) => _bridge.setPublishedTempo(bpm);

  /// Load times of the beat model, numbers only (issue-164).
  Future<Map<String, num>?> modelLoad() => _bridge.getModelLoad();

  Future<void> pushNativeConfig(Map<String, dynamic> config) async {
    try {
      await _bridge.setConfig(config);
    } catch (_) {
      // Plugin may not be running (simulated fallback) — safe to ignore.
    }
  }

  /// Which capture source the native layer initialized (see
  /// [AudioReactiveBridge.getMicSource]); null on fallback / old plugins.
  Future<String?> micSourceLabel() => _bridge.getMicSource();

  /// Error message if state is error.
  String? get errorMessage => _errorMessage;

  /// Check if self-test is complete.
  bool get isSelfTestComplete => _performanceManager.isSelfTestComplete;

  /// Check if using fallback/demo mode.
  bool get isUsingFallback => _isUsingFallback;

  /// Start audio capture and feature stream.
  Future<void> start() async {
    // On demo frames the state is also `running`: a new start() (Retry, or
    // the watchdog) must ask for the real mic again.
    if (_state == AudioReadinessState.running && !_isUsingFallback) {
      return; // Already running
    }

    // Prevent concurrent start calls
    if (_startCompleter != null && !_startCompleter!.isCompleted) {
      return _startCompleter!.future;
    }
    _startCompleter = Completer<void>();

    // Leaving demo frames: drop the source and what the analyzer learnt from it.
    if (_isUsingFallback) {
      _simulatedSubscription?.cancel().ignore();
      _simulatedSubscription = null;
      _simulatedSource?.dispose();
      _simulatedSource = null;
      if (!featuresOnly) _analyzer.reset();
    }

    try {
      _state = AudioReadinessState.initializing;
      _errorMessage = null;
      _isUsingFallback = false;

      // Try to initialize performance manager (device profiling)
      try {
        await _performanceManager.initialize();
      } catch (e) {
        // If platform info fails, continue with fallback
        // Performance manager will use default profile
      }

      // Try to start native audio
      try {
        final config = AudioConfig.fromProfile(_performanceManager.currentProfile);
        await _bridge.start(config.toMap());

        // Subscribe to event stream — keep alive on transient errors
        _eventSubscription = _bridge.audioEventStream.listen(
          _onAudioEvent,
          onError: _onStreamError,
          onDone: _onStreamDone,
          cancelOnError: false,
        );

        // Start self-test
        _performanceManager.startSelfTest();
      } on AudioBridgeException catch (e) {
        // Permission errors should be surfaced to the UI
        if (e.message.toLowerCase().contains('permission') ||
            e.message.toLowerCase().contains('denied')) {
          rethrow;
        }
        // All other native audio failures -> fallback to simulated audio
        await _startFallbackMode();
      }

      _state = AudioReadinessState.running;
      _startCompleter?.complete();
    } catch (e) {
      _state = AudioReadinessState.error;
      _errorMessage = e.toString();
      _startCompleter?.completeError(e);
      rethrow;
    } finally {
      _startCompleter = null;
    }
  }

  /// Start fallback mode with simulated audio.
  Future<void> _startFallbackMode() async {
    _isUsingFallback = true;
    _simulatedSource = SimulatedAudioFeaturesSource();
    _simulatedSource!.start();

    _simulatedSubscription = _simulatedSource!.stream.listen(
      (features) {
        _featuresController.add(features);
        if (featuresOnly) return;
        final analyzed = _analyzer.analyze(features);
        _analyzedController.add(analyzed);
      },
      onError: _onStreamError,
    );
  }

  /// Stop audio capture.
  Future<void> stop() async {
    if (_state == AudioReadinessState.idle) {
      return; // Already stopped
    }

    try {
      // Cancel event subscription BEFORE stopping native to avoid
      // PlatformException("No active stream to cancel") when native shuts
      // down the EventChannel as part of its own stop sequence.
      try {
        await _eventSubscription?.cancel();
      } on PlatformException catch (_) {
        // Native EventChannel already closed — stream is gone, which is fine.
      }
      _eventSubscription = null;

      // Stop native audio if running
      if (!_isUsingFallback) {
        await _bridge.stop();
      }

      // Stop fallback mode if active — dispose closes the StreamController too
      _simulatedSource?.dispose();
      await _simulatedSubscription?.cancel();
      _simulatedSubscription = null;
      _simulatedSource = null;

      _isUsingFallback = false;
      _state = AudioReadinessState.idle;

      // Reset all DSP state so the next session starts with a clean slate.
      // Without this, VenueCalibrator retains isCalibrated=true and the 5s
      // ambient scan never runs again — the second session inherits the wrong
      // noise floor and sensitivity from the previous venue.
      // featuresOnly (guest mic): the analyzer belongs to the host feed and
      // never saw these frames, so it must not be wiped either.
      if (!featuresOnly) _analyzer.reset();
      _lastAdaptiveOsfThresh = 0.0;
      _lastCaptureLatencyMs = 0.0;
      _lastDspOnlyMs = 0.0;
      _lastOctaveHalves = 0;
    } catch (e) {
      _state = AudioReadinessState.error;
      _errorMessage = e.toString();
      rethrow;
    }
  }

  /// Handle incoming audio events.
  void _onAudioEvent(AudioEvent event) {
    switch (event) {
      case FeatureEvent(:final features):
        _featuresController.add(features);
        if (featuresOnly) break;
        // Process through analyzer and emit enriched data
        final analyzed = _analyzer.analyze(features);
        _analyzedController.add(analyzed);
        break;
      case TelemetryEvent(:final telemetry):
        if (telemetry.dspAdaptiveOsfThresh > 0) {
          _lastAdaptiveOsfThresh = telemetry.dspAdaptiveOsfThresh;
        }
        _lastOctaveHalves = telemetry.dspOctaveHalves;
        if (telemetry.dspCaptureLatencyMs > 0) {
          _lastCaptureLatencyMs = telemetry.dspCaptureLatencyMs;
        }
        if (telemetry.dspOnlyMs > 0) _lastDspOnlyMs = telemetry.dspOnlyMs;
        _performanceManager.onTelemetry(telemetry);
        break;
    }
  }

  /// Handle stream errors — attempt automatic recovery to fallback mode.
  void _onStreamError(dynamic error) {
    // Don't propagate errors to features stream (would cancel listeners).
    // Instead, try to recover silently.
    _recoverToFallback();
  }

  /// Handle native stream closing (e.g. emulator EventChannel ends).
  void _onStreamDone() {
    _recoverToFallback();
  }

  /// Recover from native audio failure by switching to simulated audio.
  Future<void> _recoverToFallback() async {
    if (_isUsingFallback) return; // Already in fallback
    try {
      // Native may have already closed the EventChannel (e.g. after an error),
      // so swallow "No active stream to cancel" PlatformExceptions.
      try {
        await _eventSubscription?.cancel();
      } on PlatformException catch (_) {}
      _eventSubscription = null;
      try { await _bridge.stop(); } catch (_) {}
      await _startFallbackMode();
      _state = AudioReadinessState.running;
    } catch (_) {
      _state = AudioReadinessState.error;
    }
  }

  /// Dispose resources.
  void dispose() {
    // issue-109: cancelling the event stream no longer stops iOS capture
    // (Android never did), so stop the native side explicitly.
    if (_state != AudioReadinessState.idle && !_isUsingFallback) {
      _bridge.stop().catchError((_) {}).ignore();
    }
    _eventSubscription?.cancel().ignore();
    _simulatedSubscription?.cancel().ignore();
    _simulatedSource?.dispose();
    _featuresController.close();
    _analyzedController.close();
    _performanceManager.dispose();
  }
}

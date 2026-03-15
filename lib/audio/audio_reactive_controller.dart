import 'dart:async';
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
  final AudioAnalyzer _analyzer = AudioAnalyzer();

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

  /// Current readiness state.
  AudioReadinessState get state => _state;

  /// Current quality profile.
  QualityProfile get currentProfile => _performanceManager.currentProfile;

  /// UI quality level (0=low, 1=medium, 2=high).
  int get uiQualityLevel => _performanceManager.uiQualityLevel;

  /// Stream of audio features.
  Stream<AudioFeatures> get featuresStream => _featuresController.stream;

  /// Stream of analyzed audio with BPM, beat phase, auto-gain, etc.
  Stream<AnalyzedAudio> get analyzedStream => _analyzedController.stream;

  /// Access the analyzer for direct queries.
  AudioAnalyzer get analyzer => _analyzer;

  /// Error message if state is error.
  String? get errorMessage => _errorMessage;

  /// Check if self-test is complete.
  bool get isSelfTestComplete => _performanceManager.isSelfTestComplete;

  /// Check if using fallback/demo mode.
  bool get isUsingFallback => _isUsingFallback;

  /// Start audio capture and feature stream.
  Future<void> start() async {
    if (_state == AudioReadinessState.running) {
      return; // Already running
    }

    // Prevent concurrent start calls
    if (_startCompleter != null && !_startCompleter!.isCompleted) {
      return _startCompleter!.future;
    }
    _startCompleter = Completer<void>();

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
      // Stop native audio if running
      if (!_isUsingFallback) {
        await _bridge.stop();
      }

      // Stop fallback mode if active
      _simulatedSource?.stop();
      await _simulatedSubscription?.cancel();
      _simulatedSubscription = null;
      _simulatedSource = null;

      await _eventSubscription?.cancel();
      _eventSubscription = null;
      _isUsingFallback = false;
      _state = AudioReadinessState.idle;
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
        // Process through analyzer and emit enriched data
        final analyzed = _analyzer.analyze(features);
        _analyzedController.add(analyzed);
        break;
      case TelemetryEvent(:final telemetry):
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
      await _eventSubscription?.cancel();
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
    _eventSubscription?.cancel();
    _simulatedSubscription?.cancel();
    _simulatedSource?.dispose();
    _featuresController.close();
    _analyzedController.close();
    _performanceManager.dispose();
  }
}

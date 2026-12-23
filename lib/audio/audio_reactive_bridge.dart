import 'dart:async';
import 'package:flutter/services.dart';
import 'audio_features.dart';
import '../core/field_trace.dart';
import '../performance/performance_metrics.dart';

/// Bridge to native audio processing via MethodChannel and EventChannel.
class AudioReactiveBridge {
  AudioReactiveBridge({this.startTimeout = defaultStartTimeout});

  /// issue-109: the first iOS start (session activation + engine start on a
  /// cold audio stack) measured over 2 s on an iPhone, and the old 2 s limit
  /// dropped the show to simulated audio while the mic came up a moment later.
  static const defaultStartTimeout = Duration(seconds: 8);

  /// How long `start` waits for the native side before giving up.
  final Duration startTimeout;

  static const _methodChannel = MethodChannel('crowd/audio_reactive');
  static const _eventChannel = EventChannel('crowd/audio_reactive_stream');

  Stream<dynamic>? _eventStream;

  /// Get the event stream (lazy initialization).
  Stream<dynamic> get eventStream {
    _eventStream ??= _eventChannel.receiveBroadcastStream();
    return _eventStream!;
  }

  /// Invalidate cached event stream so next access creates a fresh one.
  void _resetStream() {
    _eventStream = null;
  }

  /// Start audio capture with the given configuration.
  Future<void> start(Map<String, dynamic> config) async {
    try {
      await _methodChannel
          .invokeMethod('start', config)
          .timeout(startTimeout);
    } on TimeoutException {
      // The native start may still finish later: stop it, so no capture keeps
      // running behind the simulated fallback. The call queues behind start.
      _methodChannel.invokeMethod('stop').catchError((_) => null).ignore();
      throw AudioBridgeException(
        'Native audio not available (timeout). Platform may not support audio capture.',
      );
    } on PlatformException catch (e) {
      throw AudioBridgeException('Failed to start audio: ${e.message}');
    }
  }

  /// Stop audio capture.
  Future<void> stop() async {
    try {
      await _methodChannel.invokeMethod('stop');
    } on PlatformException catch (e) {
      throw AudioBridgeException('Failed to stop audio: ${e.message}');
    } finally {
      // Invalidate cached stream so restart creates a fresh EventChannel subscription
      _resetStream();
    }
  }

  /// Update configuration while running.
  /// `pll_tempo_inject`: hand the native PLL the tempo Dart publishes. Not
  /// `setConfig` — on iOS that restarts capture.
  Future<void> setPublishedTempo(double bpm) async {
    try {
      await _methodChannel.invokeMethod('setPublishedTempo', {'bpm': bpm});
    } catch (_) {
      // Older native builds do not know the method; nothing to do.
    }
  }

  /// Load the beat model before the first show (issue-164, iOS only).
  Future<void> preloadModel() async {
    try {
      await _methodChannel.invokeMethod('preloadModel');
    } catch (_) {
      // Android and older native builds do not have it.
    }
  }

  /// `loadMs`, `readyAgoMs`, `units`; null when unknown.
  Future<Map<String, num>?> getModelLoad() async {
    try {
      final r = await _methodChannel.invokeMethod('getModelLoad');
      return (r as Map?)?.cast<String, num>();
    } catch (_) {
      return null;
    }
  }

  /// What the platform knows about the stopped stream (issue-172, iOS only).
  Future<String?> getAudioDiag() async {
    try {
      final r = await _methodChannel.invokeMethod('getAudioDiag');
      return r?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> setConfig(Map<String, dynamic> config) async {
    try {
      await _methodChannel.invokeMethod('setConfig', config);
    } on PlatformException catch (e) {
      throw AudioBridgeException('Failed to set config: ${e.message}');
    }
  }

  /// Capture source the native layer actually initialized — Android returns
  /// the AudioSource name ("unprocessed" / "voice_recognition" / "camcorder" /
  /// "mic"), iOS the active input port type. Null when the plugin predates the
  /// call or isn't running; the caller falls back to the generic 'native'.
  Future<String?> getMicSource() async {
    try {
      final r = await _methodChannel
          .invokeMethod('getMicSource')
          .timeout(const Duration(seconds: 1));
      return r as String?;
    } catch (_) {
      return null;
    }
  }

  /// Get platform information for device profiling.
  Future<PlatformInfo> getPlatformInfo() async {
    try {
      final result = await _methodChannel
          .invokeMethod('getPlatformInfo')
          .timeout(const Duration(seconds: 2));
      return PlatformInfo.fromMap(result as Map<dynamic, dynamic>);
    } on TimeoutException {
      throw AudioBridgeException(
        'Platform info not available (timeout). Using fallback mode.',
      );
    } on PlatformException catch (e) {
      throw AudioBridgeException('Failed to get platform info: ${e.message}');
    }
  }

  /// Parse event stream data into typed events.
  Stream<AudioEvent> get audioEventStream {
    return eventStream.map((data) {
      if (data is! Map) {
        throw AudioBridgeException('Invalid event data format');
      }

      final type = data['type'] as String?;
      switch (type) {
        case 'features':
          FieldTrace.instance.onFeatures(data);
          return FeatureEvent(AudioFeatures.fromMap(data));
        case 'telemetry':
          return TelemetryEvent(TelemetryData.fromMap(data));
        default:
          throw AudioBridgeException('Unknown event type: $type');
      }
    });
  }
}

/// Base class for audio events.
sealed class AudioEvent {}

/// Feature event containing audio features.
class FeatureEvent extends AudioEvent {
  final AudioFeatures features;
  FeatureEvent(this.features);
}

/// Telemetry event containing performance metrics.
class TelemetryEvent extends AudioEvent {
  final TelemetryData telemetry;
  TelemetryEvent(this.telemetry);
}

/// Exception thrown by audio bridge operations.
class AudioBridgeException implements Exception {
  final String message;
  AudioBridgeException(this.message);

  @override
  String toString() => 'AudioBridgeException: $message';
}

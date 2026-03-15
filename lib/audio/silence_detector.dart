import 'dart:async';
import 'audio_features.dart';

/// Detects silence only during initial startup.
/// Once audio is detected at least once, the overlay is never shown again —
/// even if there are pauses of several seconds later.
class SilenceDetector {
  final _stateController = StreamController<bool>.broadcast();
  final Duration silenceThreshold;
  final double amplitudeThreshold;

  DateTime? _silenceStartTime;
  bool _isSilent = false;
  bool _hasEverDetectedAudio = false;

  SilenceDetector({
    this.silenceThreshold = const Duration(seconds: 5),
    this.amplitudeThreshold = 0.02,
  });

  /// Stream emits true when silence detected, false when audio returns.
  Stream<bool> get silenceStream => _stateController.stream;

  /// Current silence state.
  bool get isSilent => _isSilent;

  /// Process incoming audio features.
  void process(AudioFeatures features) {
    // Once audio has been detected, never show the overlay again.
    if (_hasEverDetectedAudio) return;

    final isQuiet = features.env < amplitudeThreshold;

    if (!isQuiet) {
      // Audio detected for the first time — permanently dismiss.
      _hasEverDetectedAudio = true;
      if (_isSilent) {
        _isSilent = false;
        if (!_stateController.isClosed) {
          _stateController.add(false);
        }
      }
      return;
    }

    // Still quiet — check if initial silence threshold reached.
    _silenceStartTime ??= DateTime.now();
    final silenceDuration = DateTime.now().difference(_silenceStartTime!);
    if (silenceDuration >= silenceThreshold && !_isSilent) {
      _isSilent = true;
      if (!_stateController.isClosed) {
        _stateController.add(true);
      }
    }
  }

  /// Reset detector state (called on app resume).
  /// Preserves _hasEverDetectedAudio so the overlay stays dismissed.
  void reset() {
    _silenceStartTime = null;
    if (_isSilent) {
      _isSilent = false;
      if (!_stateController.isClosed) {
        _stateController.add(false);
      }
    }
  }

  /// Permanently dismiss — called when user taps the overlay.
  void dismiss() {
    _hasEverDetectedAudio = true;
    reset();
  }

  /// Dispose resources.
  void dispose() {
    _stateController.close();
  }
}

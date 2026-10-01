import 'dart:async';
import 'audio_features.dart';

/// Kind of silence currently detected.
enum SilenceKind {
  /// No silence — audio is flowing or threshold not yet reached.
  none,

  /// Initial startup: app launched and never received audio above threshold.
  startup,

  /// Audio worked at some point but pipeline has been quiet for a long time —
  /// most likely the mic stream stalled or another app grabbed the input.
  stalled,
}

/// Detects silence at startup (5s) and long stalls after audio worked (30s).
/// Short mid-session pauses are ignored — only a 30s+ gap re-triggers the
/// overlay, on the assumption that the pipeline has actually broken.
///
/// Detection uses [AudioFeatures.peak] (per-frame max amplitude), not the
/// smoothed [env], because `env` underestimates quiet-but-real music and
/// fires false positives. We additionally count an audible frame whenever
/// either `peak` or `rms` crosses its respective threshold, or when
/// spectral flux indicates real spectral movement.
class SilenceDetector {
  final _stateController = StreamController<SilenceKind>.broadcast();
  final Duration silenceThreshold;
  final Duration stalledThreshold;

  /// Peak amplitude in a single frame must exceed this to count as audible.
  final double peakThreshold;

  /// RMS energy threshold — secondary check for sustained quiet signals.
  final double rmsThreshold;

  /// Spectral flux above this indicates real audio content even at low level.
  final double fluxThreshold;

  DateTime? _silenceStartTime;
  SilenceKind _kind = SilenceKind.none;
  bool _hasEverDetectedAudio = false;

  SilenceDetector({
    this.silenceThreshold = const Duration(seconds: 5),
    this.stalledThreshold = const Duration(seconds: 30),
    this.peakThreshold = 0.03,
    this.rmsThreshold = 0.008,
    this.fluxThreshold = 0.02,
  });

  /// Stream emits the current silence kind whenever it changes.
  Stream<SilenceKind> get silenceStream => _stateController.stream;

  /// Current silence kind.
  SilenceKind get kind => _kind;

  /// True if any silence is currently active.
  bool get isSilent => _kind != SilenceKind.none;

  /// Process incoming audio features.
  void process(AudioFeatures features) {
    // Audible if ANY of: peak crosses threshold, sustained RMS energy is
    // non-trivial, or spectral flux signals real content. This eliminates
    // false positives from `env` underestimating quiet but real music.
    final flux = features.spectralFlux ?? 0.0;
    final isQuiet = features.peak < peakThreshold &&
        features.rms < rmsThreshold &&
        flux < fluxThreshold;

    if (!isQuiet) {
      _hasEverDetectedAudio = true;
      _silenceStartTime = null;
      if (_kind != SilenceKind.none) {
        _kind = SilenceKind.none;
        if (!_stateController.isClosed) {
          _stateController.add(SilenceKind.none);
        }
      }
      return;
    }

    _silenceStartTime ??= DateTime.now();
    final silenceDuration = DateTime.now().difference(_silenceStartTime!);

    final nextKind = _hasEverDetectedAudio
        ? (silenceDuration >= stalledThreshold ? SilenceKind.stalled : SilenceKind.none)
        : (silenceDuration >= silenceThreshold ? SilenceKind.startup : SilenceKind.none);

    if (nextKind != SilenceKind.none && _kind != nextKind) {
      _kind = nextKind;
      if (!_stateController.isClosed) {
        _stateController.add(nextKind);
      }
    }
  }

  /// Reset detector state (called on app resume).
  /// Preserves _hasEverDetectedAudio so the startup overlay stays dismissed.
  void reset() {
    _silenceStartTime = null;
    if (_kind != SilenceKind.none) {
      _kind = SilenceKind.none;
      if (!_stateController.isClosed) {
        _stateController.add(SilenceKind.none);
      }
    }
  }

  /// User tapped the overlay — clear current state and mark audio as "seen"
  /// so the startup variant won't fire again. The 30s stall detector can
  /// still trigger later if the pipeline actually breaks.
  void dismiss() {
    _hasEverDetectedAudio = true;
    reset();
  }

  /// Dispose resources.
  void dispose() {
    _stateController.close();
  }
}

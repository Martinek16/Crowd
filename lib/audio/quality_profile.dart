import '../core/dsp_params.dart';

/// Auto-detected quality profile for audio processing.
enum QualityProfile {
  /// Low-end devices, battery saver ON, or bluetooth audio.
  /// Conservative settings to ensure stability.
  safe,

  /// Most modern devices with good performance.
  /// Balanced quality and performance.
  balanced,

  /// High-end devices with consistently stable performance.
  /// Maximum quality settings.
  high;

  int get featureHz {
    switch (this) {
      // Bumped: balanced → 60 Hz (was 45). At 180 BPM (3 Hz beat rate) and 45 Hz
      // feature rate, beats land with ±22 ms jitter; at 60 Hz it tightens to
      // ±16 ms. Combined with nativeIsBeat buffering this makes the force-swap
      // path reliably catch every kick even on dense drum'n'bass or hi-tempo
      // electronic tracks. Safe stays at 30 for BT audio / battery saver.
      case QualityProfile.safe:
        return 30;
      case QualityProfile.balanced:
        return 60;
      case QualityProfile.high:
        return 60;
    }
  }

  int get preferredBufferSize {
    // Native DSP now uses fixed 512-point FFT internally.
    // Buffer size here only affects the AudioRecord/AVAudioEngine buffer.
    switch (this) {
      case QualityProfile.safe:
        return 512;
      case QualityProfile.balanced:
        return 512;
      case QualityProfile.high:
        return 512;
    }
  }

  int get uiQualityLevel {
    switch (this) {
      case QualityProfile.safe:
        return 0; // Low particle count, simple shaders
      case QualityProfile.balanced:
        return 1; // Medium particles, moderate effects
      case QualityProfile.high:
        return 2; // High particles, complex shaders
    }
  }
}

/// Configuration for native audio processing.
class AudioConfig {
  /// Desired feature event rate in Hz (30/45/60).
  final int featureHz;

  /// Preferred audio buffer size in frames.
  final int bufferSize;

  /// UI quality level (0=low, 1=medium, 2=high).
  final int uiQualityLevel;

  const AudioConfig({
    required this.featureHz,
    required this.bufferSize,
    required this.uiQualityLevel,
  });

  factory AudioConfig.fromProfile(QualityProfile profile) {
    return AudioConfig(
      featureHz: profile.featureHz,
      bufferSize: profile.preferredBufferSize,
      uiQualityLevel: profile.uiQualityLevel,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'featureHz': featureHz,
      'bufferSize': bufferSize,
      'uiQualityLevel': uiQualityLevel,
      // Merge native DSP tunables so the plugin sees current values on `start`.
      // Values may be further updated mid-session via `setConfig` after the
      // remote config fetch completes (see VisualizerScreen).
      ...DspParams.nativeConfigMap(),
    };
  }

  @override
  String toString() {
    return 'AudioConfig(featureHz: $featureHz, bufferSize: $bufferSize, uiQuality: $uiQualityLevel)';
  }
}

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
      case QualityProfile.safe:
        return 30;
      case QualityProfile.balanced:
        return 45;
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
    };
  }

  @override
  String toString() {
    return 'AudioConfig(featureHz: $featureHz, bufferSize: $bufferSize, uiQuality: $uiQualityLevel)';
  }
}

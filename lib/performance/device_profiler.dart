import '../audio/quality_profile.dart';
import 'performance_metrics.dart';

/// Profiles device capabilities and suggests initial quality profile.
class DeviceProfiler {
  /// Guess initial profile based on device info (no mic permission needed).
  QualityProfile guessProfile(PlatformInfo info) {
    // If power saver is on, always start with SAFE.
    if (info.powerSaver) {
      return QualityProfile.safe;
    }

    // If thermal state is concerning, use SAFE.
    if (info.thermal == 'serious' || info.thermal == 'critical') {
      return QualityProfile.safe;
    }

    // Simple heuristics based on device model.
    // This is a basic implementation; you can expand with actual device databases.
    final model = info.model.toLowerCase();

    // Low-end devices (example patterns)
    if (model.contains('lite') ||
        model.contains('mini') ||
        model.contains('se') ||
        model.contains('go')) {
      return QualityProfile.safe;
    }

    // High-end devices (example patterns)
    if (model.contains('pro') ||
        model.contains('max') ||
        model.contains('ultra') ||
        model.contains('plus')) {
      return QualityProfile.high;
    }

    // Default to BALANCED for most devices.
    return QualityProfile.balanced;
  }
}

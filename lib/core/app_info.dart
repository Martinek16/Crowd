import 'package:package_info_plus/package_info_plus.dart';

/// App version info loaded once at startup.
///
/// Call [AppInfo.init] in main() before runApp, then use [AppInfo.version]
/// anywhere without async.
abstract final class AppInfo {
  static String _version = '1.0.0';
  static String _buildNumber = '1';

  /// Semantic version string, e.g. "1.0.0".
  static String get version => _version;

  /// Full label shown in UI, e.g. "v1.0.0".
  static String get versionLabel => 'v$_version';

  /// Build number, e.g. "42".
  static String get buildNumber => _buildNumber;

  /// Load version info from the platform. Call once in main() before runApp.
  static Future<void> init() async {
    try {
      final info = await PackageInfo.fromPlatform();
      _version = info.version;
      _buildNumber = info.buildNumber;
    } catch (_) {
      // Keep defaults if platform unavailable (e.g. tests).
    }
  }
}

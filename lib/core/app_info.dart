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

  /// Short git SHA of the tree this binary was built from, or `'nosha'`.
  ///
  /// `app_version` + `app_build` identify a RELEASE, not a BINARY. On
  /// 2026-09-13 two different binaries both reported 1.6.1+43 — the second
  /// carried the §12.6 default fixes — and no telemetry could tell them apart,
  /// which leaves an A/B without arms. The SHA is the only identifier that
  /// changes whenever the code does.
  ///
  /// Injected at build time, and the dirty marker is NOT optional:
  ///
  /// ```
  /// --dart-define=GIT_SHA=$(git rev-parse --short HEAD)$(git diff --quiet || echo -dirty)
  /// ```
  ///
  /// A bare SHA taken from a tree with uncommitted changes describes something
  /// that is not in the binary, which is worse than no SHA at all: it looks
  /// like an identifier and is not one. A release build
  /// without it is refused in `android/app/build.gradle.kts` (§15.31) — an
  /// absent define is silent, so something has to make the noise.
  static String get gitSha =>
      const String.fromEnvironment('GIT_SHA', defaultValue: 'nosha');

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

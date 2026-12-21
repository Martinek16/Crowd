import 'dart:io' show Platform;
import 'package:url_launcher/url_launcher.dart';

/// App Store-safe iOS Shortcuts x-callback-url helper for optional Stage Silence.
///
/// Uses only the public `shortcuts://` URL scheme with `crowd://` return URLs
/// (never private `prefs:` or `App-Prefs:` schemes).
abstract final class StageShortcuts {
  static final Uri stageOnUri = Uri.parse(
    'shortcuts://x-callback-url/run-shortcut'
    '?name=Crowd%20Stage%20On'
    '&x-success=crowd://stage-ready'
    '&x-error=crowd://stage-ready',
  );

  static final Uri stageOffUri = Uri.parse(
    'shortcuts://x-callback-url/run-shortcut'
    '?name=Crowd%20Stage%20Off'
    '&x-success=crowd://stage-done'
    '&x-error=crowd://stage-done',
  );

  /// Returns true when [uri] is a Crowd Stage Mode callback from Shortcuts
  /// (`crowd://stage-ready` or `crowd://stage-done`).
  static bool isStageCallbackUri(Uri uri) =>
      uri.scheme == 'crowd' &&
      (uri.host == 'stage-ready' || uri.host == 'stage-done');

  /// Launches the corresponding iOS Shortcut on Stage Mode entry/exit.
  /// Strictly iOS-only; returns false if unavailable or on other platforms.
  static Future<bool> launch({required bool enter}) async {
    if (!Platform.isIOS) return false;
    final uri = enter ? stageOnUri : stageOffUri;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}

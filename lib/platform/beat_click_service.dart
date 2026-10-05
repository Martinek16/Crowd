import 'dart:io';

import 'package:flutter/services.dart';

/// Sync-quality click (issue-23, flag `sync_click_enabled`): a short tone at a
/// wall-clock instant, placed by the native output clock (BeatClickPlayer.kt)
/// so per-phone audio latency does not enter the measurement. Android only;
/// elsewhere every call is a no-op.
class BeatClickService {
  static const _channel = MethodChannel('com.crowd.lightshow/platform');

  bool _running = false;
  bool get running => _running;

  Future<bool> start(int toneHz) async {
    if (!Platform.isAndroid) return false;
    try {
      _running =
          await _channel.invokeMethod<bool>('clickStart', {'toneHz': toneHz}) ??
          false;
    } catch (_) {
      _running = false;
    }
    return _running;
  }

  /// Fire-and-forget: a click at [atMs] (DateTime.now ms base).
  void clickAt(int atMs) {
    if (!_running) return;
    _channel.invokeMethod('clickAt', {'atMs': atMs}).catchError((_) {});
  }

  /// Stops the player; returns (played, late, dead) or null when it never
  /// ran. `dead`: the audio track failed mid-run (route change), so clicks
  /// stopped before this call.
  Future<({int played, int late, bool dead})?> stop() async {
    if (!_running) return null;
    _running = false;
    try {
      final m = await _channel.invokeMethod<Map>('clickStop');
      return (
        played: (m?['played'] as num?)?.toInt() ?? 0,
        late: (m?['late'] as num?)?.toInt() ?? 0,
        dead: m?['dead'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

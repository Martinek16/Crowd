import 'package:flutter/services.dart';

/// Acquires/releases the Wi-Fi locks needed for low-latency group sync.
///
/// Uses the existing platform channel. The native side acquires BOTH a
/// MulticastLock (so the radio receives UDP broadcast/multicast at all) and a
/// high-performance / low-latency WifiLock (so Wi-Fi power-save does not buffer
/// broadcast frames until the DTIM beacon — the cause of ~0.5 s sync lag).
///
/// Android only; the iOS side simply no-ops the method calls.
class NetworkLockService {
  static const _channel = MethodChannel('com.crowd.lightshow/platform');

  /// Reference count so independent owners (the discovery/browse screen and the
  /// in-session visualizer) can each hold the lock for their own lifetime. The
  /// native lock is acquired on the first owner and released only when the last
  /// owner lets go — otherwise leaving a session back to the still-open browse
  /// screen would drop the lock that discovery still needs.
  static int _refCount = 0;

  /// Acquire the group network locks. Each call must be balanced by [release].
  static void acquire() {
    _refCount++;
    if (_refCount == 1) {
      _channel.invokeMethod('acquireMulticastLock').catchError((_) {});
    }
  }

  /// Release the group network locks. Safe to call when not held (e.g. solo
  /// mode never acquired) — extra releases are ignored.
  static void release() {
    if (_refCount == 0) return;
    _refCount--;
    if (_refCount == 0) {
      _channel.invokeMethod('releaseMulticastLock').catchError((_) {});
    }
  }
}

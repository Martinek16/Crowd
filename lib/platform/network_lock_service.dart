import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/app_health_diagnostics.dart';
import '../core/logger.dart';

/// Acquires/releases the Wi-Fi locks needed for low-latency group sync.
///
/// Uses the existing platform channel. The native side always takes a
/// MulticastLock (so the radio receives UDP broadcast/multicast at all). While
/// a group SHOW holds it ([acquire] with `show: true`) and the remote flag is
/// on, it also holds the LOW_LATENCY (API 29+) and HIGH_PERF Wi-Fi locks, so
/// Wi-Fi power-save does not buffer frames until the DTIM beacon (~0.1-0.5 s
/// sync lag). Discovery screens get the multicast lock only. Native drops the
/// Wi-Fi locks while the activity is paused and takes them back on resume.
///
/// Remote flag `net_wifi_locks_enabled` (issue-23, spec M0, dark): before the
/// WAKE_LOCK permission the Wi-Fi lock threw and was never held, so OFF is
/// what every phone has run so far.
///
/// Android only; the iOS side simply no-ops the method calls.
class NetworkLockService {
  static const _channel = MethodChannel('com.crowd.lightshow/platform');
  static const Duration _timeout = Duration(seconds: 2);

  /// Reference count so independent owners (the discovery/browse screen and the
  /// in-session visualizer) can each hold the lock for their own lifetime. The
  /// native lock is acquired on the first owner and released only when the last
  /// owner lets go — otherwise leaving a session back to the still-open browse
  /// screen would drop the lock that discovery still needs.
  static int _refCount = 0;

  /// Owners that are a running group show — the only ones the Wi-Fi locks are for.
  static int _showRefCount = 0;

  static bool _wifiLocksEnabled = false;
  static bool _wifiLocksRequested = false;

  static bool get _wantWifiLocks => _wifiLocksEnabled && _showRefCount > 0;

  /// Locks the native side reported as held, e.g. "mc+ll+hp"; "" when none.
  /// Telemetry reads it.
  static String heldLocks = '';

  /// Apply `net_wifi_locks_enabled` (numeric, on at >= 0.5). Takes effect at
  /// once when a show holds the locks, else at the next show [acquire].
  /// Completes when the native side has answered (or at once with nothing to
  /// change), so [heldLocks] is current afterwards.
  static Future<void> applyRemoteConfig(Map<String, dynamic> cfg) {
    final v = cfg['net_wifi_locks_enabled'];
    _wifiLocksEnabled = v is num && v >= 0.5;
    // Parses its own key, so DspParams' count never shows it — log it.
    AppLogger.i('NetLock', 'net_wifi_locks_enabled=$_wifiLocksEnabled');
    return _syncWifiLocks();
  }

  /// Acquire the group network locks. Each call must be balanced by [release]
  /// with the same [show].
  static void acquire({bool show = false}) {
    _refCount++;
    if (show) _showRefCount++;
    if (_refCount == 1) {
      _wifiLocksRequested = _wantWifiLocks;
      unawaited(_acquireNative(_wifiLocksRequested));
    } else {
      unawaited(_syncWifiLocks());
    }
  }

  static Future<void> _acquireNative(bool wifiLocks) =>
      _invokeLockProbe('acquireMulticastLock', {'wifiLocks': wifiLocks});

  /// Release the group network locks. Safe to call when not held (e.g. solo
  /// mode never acquired) — extra releases are ignored.
  static void release({bool show = false}) {
    if (_refCount == 0) return;
    _refCount--;
    if (show && _showRefCount > 0) _showRefCount--;
    if (_refCount == 0) {
      final hadLocks = heldLocks.isNotEmpty;
      _showRefCount = 0;
      _wifiLocksRequested = false;
      heldLocks = '';
      final diag = AppHealthDiagnostics.instance;
      if (hadLocks || diag.radioBreaker.allow('wifi_lock', diag.nowMs)) {
        _channel
            .invokeMethod('releaseMulticastLock')
            .catchError((_) {});
      }
    } else {
      unawaited(_syncWifiLocks());
    }
  }

  static Future<void> _syncWifiLocks() async {
    if (_refCount == 0 || _wantWifiLocks == _wifiLocksRequested) return;
    _wifiLocksRequested = _wantWifiLocks;
    await _invokeLockProbe('setWifiLocks', {'enabled': _wifiLocksRequested});
  }

  static Future<void> _invokeLockProbe(
    String method,
    Map<String, Object?> args,
  ) async {
    final diag = AppHealthDiagnostics.instance;
    if (!diag.radioBreaker.allow('wifi_lock', diag.nowMs)) return;
    final sw = Stopwatch()..start();
    var ok = false;
    var timedOut = false;
    var countAsFailure = true;
    String? err;
    try {
      final state = await _channel.invokeMethod(method, args).timeout(_timeout);
      _record(state);
      ok = true;
    } on TimeoutException {
      timedOut = true;
      err = 'timeout';
    } on MissingPluginException {
      // Expected on iOS (AppDelegate platform channel only implements setTorch).
      countAsFailure = false;
      err = 'unimplemented';
    } on PlatformException catch (e) {
      err = e.code;
    } catch (e) {
      err = e.runtimeType.toString();
    } finally {
      sw.stop();
      diag.radioBreaker.record(
        'wifi_lock',
        nowMs: diag.nowMs,
        durationMs: sw.elapsedMilliseconds,
        ok: ok,
        timedOut: timedOut,
        countAsFailure: countAsFailure,
        error: err,
      );
    }
  }

  @visibleForTesting
  static void debugReset() {
    _refCount = 0;
    _showRefCount = 0;
    _wifiLocksEnabled = false;
    _wifiLocksRequested = false;
    heldLocks = '';
    AppHealthDiagnostics.instance.radioBreaker.reset();
  }

  static void _record(Object? state) {
    // A late answer after the last release must not report locks as held.
    if (state is! Map || _refCount == 0) return;
    heldLocks = [
      if (state['multicast'] == true) 'mc',
      if (state['lowLatency'] == true) 'll',
      if (state['highPerf'] == true) 'hp',
    ].join('+');
  }
}

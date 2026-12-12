/// Non-blocking radio circuit breaker and full app-health diagnostics.
///
/// Captures cold-start duration, Home/UI frame timing outside the visualizer,
/// and per-subsystem native platform-channel latencies/stalls/errors
/// (`wifi_lock`, `nan`, `ble`). On devices with damaged or wedged Wi-Fi/BT
/// hardware (e.g. Samsung Z Fold4), the circuit breaker stops Home's 20 s
/// discovery timer from repeatedly calling failing native HAL endpoints.
///
/// Pure Dart: no `package:flutter` imports, deterministic with injected clock
/// [clockMs], remote kill-switches (`app_radio_breaker_enabled`,
/// `app_home_anim_jank_guard`), and `reset()`.
library;

/// Trips when a native radio subsystem throws, times out, or stalls repeatedly.
class RadioCircuitBreaker {
  bool enabled = true;
  int stallThresholdMs = 400;
  int tripThreshold = 2;
  int cooldownMs = 60000;

  final Map<String, _ProbeState> _probes = {};

  /// Returns whether calls to [subsystem] should proceed at [nowMs].
  bool allow(String subsystem, int nowMs) {
    if (!enabled) return true;
    final st = _probes[subsystem];
    if (st == null) return true;
    return nowMs >= st.openUntilMs;
  }

  /// Whether the breaker for [subsystem] is currently open at [nowMs].
  bool isOpen(String subsystem, int nowMs) => !allow(subsystem, nowMs);

  /// Record the outcome and duration of one native call on [subsystem].
  ///
  /// Set [countAsFailure] to `false` for fast expected user/hardware states
  /// (e.g. Bluetooth/Wi-Fi switched off or missing runtime permission); a
  /// timeout or stall (`>= stallThresholdMs`) always counts toward tripping.
  void record(
    String subsystem, {
    required int nowMs,
    required int durationMs,
    required bool ok,
    bool timedOut = false,
    bool countAsFailure = true,
    String? error,
  }) {
    final st = _probes.putIfAbsent(subsystem, _ProbeState.new);
    final dur = durationMs < 0 ? 0 : durationMs;
    st.calls++;
    st.lastMs = dur;
    if (dur > st.maxMs) st.maxMs = dur;

    final isStall = dur >= stallThresholdMs;
    if (isStall) st.stalls++;
    if (timedOut) st.timeouts++;
    if (!ok) {
      st.errs++;
      if (error != null && error.isNotEmpty) {
        st.lastErr = error.length > 64 ? error.substring(0, 64) : error;
      }
    }

    if (ok && !timedOut && !isStall) {
      st.consecutiveFailures = 0;
      return;
    }

    if (!timedOut && !isStall && !countAsFailure) {
      return;
    }

    st.consecutiveFailures++;
    if (!enabled) return;
    if (timedOut || st.consecutiveFailures >= tripThreshold) {
      final wasOpen = nowMs < st.openUntilMs;
      st.openUntilMs = nowMs + cooldownMs;
      if (!wasOpen) st.trips++;
    }
  }

  /// Whether any monitored subsystem has tripped, timed out, or stalled.
  bool get anyDegraded =>
      _probes.values.any((s) => s.trips > 0 || s.timeouts > 0 || s.stalls > 0);

  /// Compact per-subsystem diagnostic snapshot for `app_sessions.report.app_health`.
  Map<String, dynamic> probeSnapshot(String subsystem, int nowMs) {
    final st = _probes[subsystem];
    if (st == null) return const {};
    return {
      'calls': st.calls,
      'errs': st.errs,
      'timeouts': st.timeouts,
      'stalls': st.stalls,
      'max_ms': st.maxMs,
      'last_ms': st.lastMs,
      'breaker_trips': st.trips,
      'open': isOpen(subsystem, nowMs),
      if (st.lastErr != null) 'last_err': st.lastErr,
    };
  }

  /// Snapshots for all probed subsystems.
  Map<String, Map<String, dynamic>> allProbesSnapshot(int nowMs) {
    final out = <String, Map<String, dynamic>>{};
    for (final entry in _probes.entries) {
      out[entry.key] = probeSnapshot(entry.key, nowMs);
    }
    return out;
  }

  /// Apply remote config overrides (`app_radio_*`) with safe clamps.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = cfg['app_radio_breaker_enabled'];
    if (en is num && en.isFinite) enabled = en >= 0.5;
    final stall = cfg['app_radio_stall_ms'];
    if (stall is num && stall.isFinite) {
      stallThresholdMs = stall.round().clamp(100, 5000);
    }
    final cd = cfg['app_radio_breaker_cooldown_ms'];
    if (cd is num && cd.isFinite) {
      cooldownMs = cd.round().clamp(5000, 300000);
    }
    final thr = cfg['app_radio_trip_threshold'];
    if (thr is num && thr.isFinite) {
      tripThreshold = thr.round().clamp(1, 10);
    }
  }

  /// Reset all recorded probe statistics, breaker windows, and tuned bounds.
  void reset() {
    enabled = true;
    stallThresholdMs = 400;
    tripThreshold = 2;
    cooldownMs = 60000;
    _probes.clear();
  }
}

class _ProbeState {
  int calls = 0;
  int errs = 0;
  int timeouts = 0;
  int stalls = 0;
  int trips = 0;
  int maxMs = 0;
  int lastMs = 0;
  int consecutiveFailures = 0;
  int openUntilMs = 0;
  String? lastErr;
}

/// Process-wide (plus testable instance) startup, Home UI, and radio diagnostics.
class AppHealthDiagnostics {
  static final AppHealthDiagnostics instance = AppHealthDiagnostics();

  AppHealthDiagnostics({int Function()? clockMs})
      : _clockMs = clockMs ?? _defaultClockMs;

  static int _defaultClockMs() => DateTime.now().millisecondsSinceEpoch;

  final int Function() _clockMs;
  final RadioCircuitBreaker radioBreaker = RadioCircuitBreaker();

  /// Set while [VisualizerScreen] is mounted so non-visualizer UI frame
  /// metrics stay isolated from intentional 60 Hz light-show rendering.
  bool inVisualizer = false;

  /// Remote kill-switch for pausing Home background gradient animation on jank.
  bool homeAnimJankGuardEnabled = true;

  /// Remote kill-switch for adaptive fast discovery schedule (`net_fast_discovery_enabled`).
  bool fastDiscoveryEnabled = true;

  /// Dark-launch flag for Android 10+ `WifiNetworkSpecifier` hotspot join
  /// (`net_android_hotspot_join_enabled`, default OFF).
  bool androidHotspotJoinEnabled = false;

  /// Dark-launch flag for embedding & parsing offline hotspot credentials in
  /// Invite QR fragments (`net_qr_hotspot_enabled`, default OFF).
  bool qrHotspotEnabled = false;

  /// Dark-launch flag (issue-110): Bonjour/NSD + unicast LAN path that works
  /// on a free-Apple-ID iPhone (`net_lan_direct_enabled`, default OFF).
  bool lanDirectEnabled = false;

  /// Dark-launch flag (issue-110): one-tap prompts that turn Wi-Fi on and ask
  /// for Do Not Disturb access before a show (`app_conn_guidance_enabled`,
  /// default OFF).
  bool connGuidanceEnabled = false;

  /// True once `HeroBackground` stopped its animation loop due to UI jank.
  bool animPausedForJank = false;

  int? _appStartMs;
  int? _bootstrapDoneMs;
  int? _firstFrameMs;

  static const int _maxUiWindow = 600;
  final List<double> _uiFrameWindow = [];
  int _uiFrames = 0;
  int _uiJankFrames = 0;
  int _uiSevereJankFrames = 0;
  double _uiMaxMs = 0.0;

  int get nowMs => _clockMs();

  /// Mark process/bootstrap entry timestamp.
  void markAppStart([int? tsMs]) {
    _appStartMs ??= tsMs ?? _clockMs();
  }

  /// Mark end of synchronous/early async bootstrap right before `runApp`.
  void markBootstrapDone([int? tsMs]) {
    _bootstrapDoneMs ??= tsMs ?? _clockMs();
  }

  /// Mark completion of the first Flutter frame after `runApp`.
  void markFirstFrame([int? tsMs]) {
    _firstFrameMs ??= tsMs ?? _clockMs();
  }

  int? get bootstrapMs => _diffMs(_appStartMs, _bootstrapDoneMs);
  int? get firstFrameMs => _diffMs(_bootstrapDoneMs, _firstFrameMs);
  int? get coldStartMs => _diffMs(_appStartMs, _firstFrameMs);

  static int? _diffMs(int? start, int? end) {
    if (start == null || end == null) return null;
    final d = end - start;
    return d < 0 ? 0 : d;
  }

  /// Record one UI frame duration in milliseconds (ignored inside Visualizer).
  void recordUiFrameMs(double totalMs) {
    if (inVisualizer || !totalMs.isFinite || totalMs < 0) return;
    _uiFrames++;
    if (totalMs > 20.0) _uiJankFrames++;
    if (totalMs > 50.0) _uiSevereJankFrames++;
    if (totalMs > _uiMaxMs) _uiMaxMs = totalMs;
    if (_uiFrameWindow.length >= _maxUiWindow) {
      _uiFrameWindow.removeAt(0);
    }
    _uiFrameWindow.add(totalMs);
  }

  int get uiFrames => _uiFrames;
  int get uiSevereJankFrames => _uiSevereJankFrames;
  double get uiMaxMs => _uiMaxMs;

  double? get uiP95Ms {
    if (_uiFrameWindow.isEmpty) return null;
    final sorted = List<double>.from(_uiFrameWindow)..sort();
    final idx = ((sorted.length - 1) * 0.95).round();
    return (sorted[idx] * 10).roundToDouble() / 10;
  }

  double? get uiJankPct {
    if (_uiFrames <= 0) return null;
    return ((_uiJankFrames * 1000) / _uiFrames).roundToDouble() / 10;
  }

  /// True once enough non-visualizer frames exist and frame jank exceeds healthy limits.
  bool get uiDegraded {
    if (_uiFrames < 30) return false;
    final jank = uiJankPct ?? 0.0;
    final p95 = uiP95Ms ?? 0.0;
    return jank >= 15.0 || p95 >= 32.0;
  }

  /// Whether [HeroBackground] should stop animating to save GPU/UI thread budget.
  bool get shouldPauseHomeAnimation => homeAnimJankGuardEnabled && uiDegraded;

  bool get radioDegraded => radioBreaker.anyDegraded;

  static bool? _parseBoolFlag(Object? value) {
    final v = value is num
        ? value.toDouble()
        : value is String
        ? double.tryParse(value.trim())
        : null;
    if (v == null || !v.isFinite) return null;
    return v >= 0.5;
  }

  /// Apply remote config overrides (`app_*`, `net_*`).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    radioBreaker.applyRemoteConfig(cfg);
    final animGuard = cfg['app_home_anim_jank_guard'];
    if (animGuard is num && animGuard.isFinite) {
      homeAnimJankGuardEnabled = animGuard >= 0.5;
    }
    final fastDisc = cfg['net_fast_discovery_enabled'];
    if (fastDisc is num && fastDisc.isFinite) {
      fastDiscoveryEnabled = fastDisc >= 0.5;
    }
    final androidHotspot = _parseBoolFlag(
      cfg['net_android_hotspot_join_enabled'],
    );
    if (androidHotspot != null) {
      androidHotspotJoinEnabled = androidHotspot;
    }
    final qrHotspot = _parseBoolFlag(cfg['net_qr_hotspot_enabled']);
    if (qrHotspot != null) {
      qrHotspotEnabled = qrHotspot;
    }
    final lanDirect = _parseBoolFlag(cfg['net_lan_direct_enabled']);
    if (lanDirect != null) {
      lanDirectEnabled = lanDirect;
    }
    final setupPrompts = _parseBoolFlag(cfg['app_conn_guidance_enabled']);
    if (setupPrompts != null) {
      connGuidanceEnabled = setupPrompts;
    }
  }

  /// Compact serializable snapshot for `SessionReport` (`app_sessions.report.app_health`).
  Map<String, dynamic> toJson([int? atMs]) {
    final t = atMs ?? _clockMs();
    final cold = coldStartMs;
    final boot = bootstrapMs;
    final ff = firstFrameMs;
    final p95 = uiP95Ms;
    final jank = uiJankPct;
    final probes = radioBreaker.allProbesSnapshot(t);
    return {
      'v': 1,
      'cold_start_ms': ?cold,
      'bootstrap_ms': ?boot,
      'first_frame_ms': ?ff,
      'ui_frames': _uiFrames,
      'ui_p95_ms': ?p95,
      'ui_jank_pct': ?jank,
      'ui_severe_jank_frames': _uiSevereJankFrames,
      if (_uiFrames > 0) 'ui_max_ms': (_uiMaxMs * 10).roundToDouble() / 10,
      'ui_degraded': uiDegraded,
      'radio_degraded': radioDegraded,
      'anim_paused_jank': animPausedForJank,
      if (probes.isNotEmpty) 'probes': probes,
    };
  }

  /// Clear all captured startup, frame, and probe diagnostics.
  void reset() {
    radioBreaker.reset();
    inVisualizer = false;
    homeAnimJankGuardEnabled = true;
    fastDiscoveryEnabled = true;
    androidHotspotJoinEnabled = false;
    qrHotspotEnabled = false;
    lanDirectEnabled = false;
    connGuidanceEnabled = false;
    animPausedForJank = false;
    _appStartMs = null;
    _bootstrapDoneMs = null;
    _firstFrameMs = null;
    _uiFrameWindow.clear();
    _uiFrames = 0;
    _uiJankFrames = 0;
    _uiSevereJankFrames = 0;
    _uiMaxMs = 0.0;
  }
}

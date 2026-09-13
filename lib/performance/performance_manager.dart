import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import '../audio/quality_profile.dart';
import '../audio/audio_reactive_bridge.dart';
import '../core/device/device_checker.dart';
import 'device_profiler.dart';
import 'runtime_monitor.dart';
import 'performance_metrics.dart';

/// Manages auto-optimization of quality profile based on device and runtime performance.
class PerformanceManager {
  final AudioReactiveBridge _bridge;
  final DeviceProfiler _profiler = DeviceProfiler();
  final RuntimeMonitor _monitor = RuntimeMonitor();

  QualityProfile _currentProfile = QualityProfile.balanced;
  bool _selfTestComplete = false;
  Timer? _selfTestTimer;
  
  // Track time for upgrade logic
  DateTime? _lastProfileChange;
  DateTime? _lastStableCheck;
  bool _canUpgrade = false;

  PerformanceManager(this._bridge);

  QualityProfile get currentProfile => _currentProfile;

  /// How many times the profile has been downgraded this session.
  ///
  /// Recorded, not acted on. The downgrade trigger is `audioDrops`, which
  /// counts a different event on each platform — an `AudioRecord.read` error
  /// per frame on Android, a failed restart after an audio-session interruption
  /// on iOS (§15.26, G-18). Fixing that changes which devices run which
  /// profile, so it must not land while the A arm of the GridEngine A/B is
  /// being collected: the baseline would then contain two configurations
  /// reported as one. Logging the confounder is what makes the baseline
  /// segmentable in the meantime — the same treatment battery level got.
  int get downgradeCount => _downgradeCount;
  int _downgradeCount = 0;
  bool get isSelfTestComplete => _selfTestComplete;
  int get uiQualityLevel => _currentProfile.uiQualityLevel;

  /// Initialize: get platform info and set initial profile.
  Future<void> initialize() async {
    final platformInfo = await _bridge.getPlatformInfo();
    
    // Try to load persisted profile
    final persistedProfile = await _loadPersistedProfile();
    
    if (persistedProfile != null) {
      _currentProfile = persistedProfile;
    } else {
      // Use device profiler to guess initial profile
      _currentProfile = _profiler.guessProfile(platformInfo);
      // Seed from the first-launch CPU benchmark (DeviceChecker grade) —
      // previously that grade never reached the audio config, so a
      // benchmark-proven low-end phone still started at balanced/60 Hz.
      // Initial guess only: the self-test and runtime monitor can still
      // upgrade the profile once real FPS/audio stability is measured.
      try {
        final grade = (await DeviceChecker.loadCachedProfile()).grade;
        if (grade == DeviceGrade.low &&
            _currentProfile != QualityProfile.safe) {
          _currentProfile = QualityProfile.safe;
        }
      } catch (_) {
        // No cached grade (first launch before profiling) — keep the guess.
      }
    }

    // If power saver is on, force SAFE regardless of persisted profile
    if (platformInfo.powerSaver) {
      _currentProfile = QualityProfile.safe;
    }
  }

  /// Start self-test after audio begins (3-5s window).
  void startSelfTest() {
    _selfTestComplete = false;
    _monitor.reset();
    _monitor.startFpsMonitoring();

    // Run self-test for 8 seconds — longer window gives more reliable FPS/audio samples.
    _selfTestTimer = Timer(const Duration(seconds: 8), _completeSelfTest);
  }

  void _completeSelfTest() {
    _selfTestComplete = true;

    // Analyze collected metrics
    final hasFpsIssues = _monitor.hasPersistentFpsDrops;
    final hasAudioIssues = _monitor.hasAudioDrops;

    // Decide profile based on test results
    if (hasAudioIssues) {
      // Audio instability -> SAFE
      _currentProfile = QualityProfile.safe;
    } else if (hasFpsIssues) {
      // FPS drops -> BALANCED (if not already SAFE)
      if (_currentProfile == QualityProfile.high) {
        _currentProfile = QualityProfile.balanced;
      }
    } else {
      // Stable performance -> can try HIGH if we started lower
      if (_currentProfile == QualityProfile.balanced) {
        _currentProfile = QualityProfile.high;
      }
    }

    // Persist chosen profile
    _persistProfile(_currentProfile);

    // Apply the final profile
    _applyProfile(_currentProfile);
  }

  /// Record telemetry and check for runtime degradation.
  void onTelemetry(TelemetryData telemetry) {
    _monitor.recordTelemetry(telemetry);

    // If self-test is complete, check for runtime degradation
    if (_selfTestComplete) {
      // Check for power saver or thermal issues
      if (telemetry.powerSaver || telemetry.thermal == 'serious' || telemetry.thermal == 'critical') {
        if (_currentProfile != QualityProfile.safe) {
          _currentProfile = QualityProfile.safe;
          _applyProfile(_currentProfile);
          _lastProfileChange = DateTime.now();
        }
        _canUpgrade = false; // Disable upgrade while throttled
      } else {
        // Conditions are good - allow future upgrades
        _canUpgrade = true;
      }

      // Check for high-latency route (bluetooth)
      if (telemetry.isHighLatencyRoute && _currentProfile == QualityProfile.high) {
        _currentProfile = QualityProfile.balanced;
        _applyProfile(_currentProfile);
        _lastProfileChange = DateTime.now();
      }

      // Check for persistent performance issues
      if (_monitor.hasPersistentFpsDrops || _monitor.hasAudioDrops) {
        _downgradeProfile();
      } else {
        // Performance is stable - check if we can upgrade
        _checkForUpgrade(telemetry);
      }
    }
  }
  
  /// Check if we can upgrade the profile after sustained stability.
  void _checkForUpgrade(TelemetryData telemetry) {
    if (!_canUpgrade) return;
    if (_currentProfile == QualityProfile.high) return; // Already at max
    
    final now = DateTime.now();
    
    // Don't upgrade too quickly after a change
    if (_lastProfileChange != null) {
      final timeSinceChange = now.difference(_lastProfileChange!);
      if (timeSinceChange.inSeconds < 60) return; // Wait 60s
    }
    
    // Check stability window
    _lastStableCheck ??= now;
    final stableDuration = now.difference(_lastStableCheck!);
    
    if (stableDuration.inSeconds >= 60) {
      // 60s of stable performance - try upgrade
      if (!telemetry.powerSaver && 
          (telemetry.thermal == 'nominal' || telemetry.thermal == 'fair')) {
        _upgradeProfile();
      }
      _lastStableCheck = now; // Reset check window
    }
  }
  
  /// Upgrade profile if performance allows.
  void _upgradeProfile() {
    final oldProfile = _currentProfile;

    if (_currentProfile == QualityProfile.safe) {
      _currentProfile = QualityProfile.balanced;
    } else if (_currentProfile == QualityProfile.balanced) {
      _currentProfile = QualityProfile.high;
    }

    // Only apply if actually changed
    if (oldProfile != _currentProfile) {
      _applyProfile(_currentProfile);
      _persistProfile(_currentProfile);
      _lastProfileChange = DateTime.now();
      _lastStableCheck = null; // Reset for next potential upgrade
    }
  }

  /// Downgrade profile if performance degrades.
  void _downgradeProfile() {
    final oldProfile = _currentProfile;

    if (_currentProfile == QualityProfile.high) {
      _currentProfile = QualityProfile.balanced;
    } else if (_currentProfile == QualityProfile.balanced) {
      _currentProfile = QualityProfile.safe;
    }

    // Only apply if actually changed
    if (oldProfile != _currentProfile) {
      // Counted HERE and not at the top of the method: a phone already on
      // `safe` calls this on every telemetry frame that shows drops and changes
      // nothing, so counting attempts would climb without bound and the
      // confounder would read as a broken device.
      _downgradeCount++;
      _applyProfile(_currentProfile);
      _persistProfile(_currentProfile);
      _lastProfileChange = DateTime.now();
      _lastStableCheck = null; // Reset upgrade check
      _canUpgrade = false; // Wait before allowing upgrade again
    }
  }

  /// Apply profile to native and internal state.
  void _applyProfile(QualityProfile profile) {
    final config = AudioConfig.fromProfile(profile);
    _bridge.setConfig(config.toMap());
  }

  /// Load persisted profile from local storage.
  Future<QualityProfile?> _loadPersistedProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final profileName = prefs.getString('audio_quality_profile');
      if (profileName != null) {
        return QualityProfile.values.firstWhere(
          (p) => p.name == profileName,
          orElse: () => QualityProfile.balanced,
        );
      }
    } catch (e) {
      // Ignore errors, use default
    }
    return null;
  }

  /// Persist profile to local storage.
  Future<void> _persistProfile(QualityProfile profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('audio_quality_profile', profile.name);
    } catch (e) {
      // Ignore errors
    }
  }

  /// Dispose resources.
  void dispose() {
    _selfTestTimer?.cancel();
    _monitor.dispose();
  }
}

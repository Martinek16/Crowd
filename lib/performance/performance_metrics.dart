/// Telemetry data from native audio processing.
class TelemetryData {
  /// Actual sample rate being used.
  final int sampleRate;

  /// Actual buffer size being used.
  final int bufferSize;

  /// Count of audio drops/underruns since start.
  final int audioDrops;

  /// **Not DSP time on Android, and not the same quantity on the two
  /// platforms.** Reporting only — nothing decides on it, and nothing should
  /// until `dsp_frame_ms` replaces it.
  ///
  /// Android takes the timestamp BEFORE the blocking `AudioRecord.read`, so the
  /// figure is dominated by the ~10.67 ms hop wait and says almost nothing
  /// about processing cost. iOS measures inside an `installTap` callback, where
  /// there is no blocking read, so it really is processing time. Same name,
  /// same field, two different quantities (§15.26).
  ///
  /// A `hasPerformanceIssues` getter used to test this against 5.0 ms. Nothing
  /// called it, and had anything called it every Android device would have
  /// reported trouble permanently. Deleted rather than re-thresholded: the
  /// threshold would have to be calibrated against a measurement that does not
  /// exist yet (§15.27).
  final double avgDspMs;

  /// Android only: mean `processFrame` time per DSP buffer, in ms, timed from
  /// INSIDE the frame so the blocking `AudioRecord.read` is not in the figure.
  ///
  /// This is the quantity [avgDspMs] was always read as and never was. It is
  /// the one that can be held against the hop budget: 512 samples at 48 kHz is
  /// 10.667 ms, so a mean approaching that means the audio thread is out of
  /// headroom. 0.0 on iOS and on builds that predate the field — on iOS
  /// [avgDspMs] already measures processing time, there being no blocking read
  /// inside an `installTap` callback.
  final double dspOnlyMs;

  /// Audio route (e.g., "built-in", "headphones", "bluetooth").
  final String route;

  /// Power saver mode enabled (iOS: Low Power Mode, Android: Battery Saver).
  final bool powerSaver;

  /// Thermal state ("nominal", "fair", "serious", "critical").
  final String thermal;

  /// Timestamp in milliseconds since epoch.
  final int timestamp;

  // DSP diagnostic fields — present only when native sends them (Android with new build).
  // Use these to find the exact bands/osf values at the moment of a false beat trigger.

  /// 6-band energies: [sub_bass, bass, low_mid, mid, high_mid, treble] — each 0.0–1.0.
  final List<double> dspBands;

  /// Mel-weighted onset strength (0–1). At false triggers, log this to calibrate threshold.
  final double dspOsf;

  /// BPM lock confidence (0–1). Low value = uncertain tempo, high = well-locked.
  final double dspTempoConf;

  /// Running OSF normalization max — useful to see if it collapsed during a breakdown.
  final double dspOsfMax;

  /// True when silence gate is active (rms < 0.006).
  final bool dspIsSilent;

  /// Current BPM estimate.
  final double dspBpm;

  /// Effective direct-onset gate the native PLL is using right now.
  /// Equals native_osf_beat_thresh unless the adaptive path lowered it
  /// (floor 0.35). 0.0 = not reported by this native build.
  final double dspAdaptiveOsfThresh;

  /// The mic->emit latency the native side MEASURED for this device, in ms.
  ///
  /// It has been computed since the capture path was written and dropped on the
  /// floor here: Kotlin puts `dspCaptureLatencyMs` in every telemetry event and
  /// `fromMap` never read it. That is the one number that says whether the
  /// timestamps reaching Dart are already latency-compensated — and therefore
  /// whether the fire lead is correcting an error or creating one. Two rounds
  /// of tuning `se_lead_target_early_ms` by eye (65 -> 90 -> 65 -> 90) were
  /// spent on a question this field answers.
  ///
  /// 0 means the device never reported a usable AudioTimestamp, which is itself
  /// the answer: nothing is being compensated.
  final double dspCaptureLatencyMs;

  /// Cumulative count of native octave DEMOTIONS (2×-lock halvings) since
  /// capture started — `octaveHalvesCount` in AudioReactivePlugin.kt.
  ///
  /// Added 2026-07-30: the native estimator was observed sitting at exactly
  /// half the Dart IOI tempo (95.5 vs 192.0, 108.2 vs 192.0, …) in every
  /// session where the arbiter picked the native source, and the visual
  /// consequence was a colour that changed on every other musical beat. The
  /// halving path existed in Kotlin but was invisible to telemetry, so there
  /// was no way to tell a deliberate demotion from a resonator that simply
  /// locked onto the sub-harmonic — two different bugs with two different
  /// fixes. This exposes it. 0 = never demoted (or a build that predates this).
  final int dspOctaveHalves;

  const TelemetryData({
    required this.sampleRate,
    required this.bufferSize,
    required this.audioDrops,
    required this.avgDspMs,
    this.dspOnlyMs = 0.0,
    required this.route,
    required this.powerSaver,
    required this.thermal,
    required this.timestamp,
    this.dspBands = const [],
    this.dspOsf = 0.0,
    this.dspTempoConf = 0.0,
    this.dspOsfMax = 0.0,
    this.dspIsSilent = false,
    this.dspBpm = 0.0,
    this.dspAdaptiveOsfThresh = 0.0,
    this.dspCaptureLatencyMs = 0.0,
    this.dspOctaveHalves = 0,
  });

  factory TelemetryData.fromMap(Map<dynamic, dynamic> map) {
    return TelemetryData(
      sampleRate: (map['sampleRate'] as num?)?.toInt() ?? 48000,
      bufferSize: (map['bufferSize'] as num?)?.toInt() ?? 512,
      audioDrops: (map['audioDrops'] as num?)?.toInt() ?? 0,
      avgDspMs: (map['avgDspMs'] as num?)?.toDouble() ?? 0.0,
      dspOnlyMs: (map['dspOnlyMs'] as num?)?.toDouble() ?? 0.0,
      route: (map['route'] as String?) ?? 'unknown',
      powerSaver: (map['powerSaver'] as bool?) ?? false,
      thermal: (map['thermal'] as String?) ?? 'nominal',
      timestamp: (map['t'] as num?)?.toInt() ?? 0,
      dspBands: (map['dspBands'] as List?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          const [],
      dspOsf: (map['dspOsf'] as num?)?.toDouble() ?? 0.0,
      dspTempoConf: (map['dspTempoConf'] as num?)?.toDouble() ?? 0.0,
      dspOsfMax: (map['dspOsfMax'] as num?)?.toDouble() ?? 0.0,
      dspIsSilent: (map['dspIsSilent'] as bool?) ?? false,
      dspBpm: (map['dspBpm'] as num?)?.toDouble() ?? 0.0,
      dspAdaptiveOsfThresh:
          (map['dspAdaptiveOsfThresh'] as num?)?.toDouble() ?? 0.0,
      dspCaptureLatencyMs:
          (map['dspCaptureLatencyMs'] as num?)?.toDouble() ?? 0.0,
      dspOctaveHalves: (map['dspOctaveHalves'] as num?)?.toInt() ?? 0,
    );
  }

  /// Check if audio route is high-latency (bluetooth).
  bool get isHighLatencyRoute {
    return route.toLowerCase().contains('bluetooth');
  }

  @override
  String toString() {
    final bandsStr = dspBands.isNotEmpty
        ? dspBands.map((b) => b.toStringAsFixed(2)).join(',')
        : '-';
    return 'Telemetry(sr: $sampleRate, drops: $audioDrops, '
        'dsp: ${avgDspMs.toStringAsFixed(2)}ms, route: $route, '
        'thermal: $thermal | '
        'osf: ${dspOsf.toStringAsFixed(2)}, conf: ${dspTempoConf.toStringAsFixed(2)}, '
        'bpm: ${dspBpm.toStringAsFixed(0)}, silent: $dspIsSilent, '
        'bands: [$bandsStr])';
  }
}

/// Platform information for device profiling.
class PlatformInfo {
  final String model;
  final String osVersion;
  final bool powerSaver;
  final String thermal;

  const PlatformInfo({
    required this.model,
    required this.osVersion,
    required this.powerSaver,
    required this.thermal,
  });

  factory PlatformInfo.fromMap(Map<dynamic, dynamic> map) {
    return PlatformInfo(
      model: (map['model'] as String?) ?? 'unknown',
      osVersion: (map['osVersion'] as String?) ?? 'unknown',
      powerSaver: (map['powerSaver'] as bool?) ?? false,
      thermal: (map['thermal'] as String?) ?? 'nominal',
    );
  }

  @override
  String toString() {
    return 'PlatformInfo(model: $model, os: $osVersion, powerSaver: $powerSaver, thermal: $thermal)';
  }
}

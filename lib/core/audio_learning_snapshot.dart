/// Typed, versioned view of the audio-learning data kept on this device.
///
/// The learner persists a loosely typed map because it evolves independently
/// from the UI. This class is the boundary used by the Audio page and can also
/// be serialized unchanged when these diagnostics are later stored remotely.
class AudioLearningSnapshot {
  const AudioLearningSnapshot({
    required this.sessionCount,
    required this.lastSessionAt,
    required this.frames,
    required this.freezePct,
    required this.searchingPct,
    required this.swapRateHz,
    required this.forceSwapRatio,
    required this.kickRefractoryRatio,
    required this.score,
    required this.scoreVersion,
    required this.phaseSpreadFrac,
    required this.learnedOverrides,
  });

  factory AudioLearningSnapshot.fromStored(
    Map<String, dynamic> stats,
    Map<String, double> learnedOverrides,
  ) {
    double? finite(String key) {
      final value = stats[key];
      return value is num && value.isFinite ? value.toDouble() : null;
    }

    DateTime? timestamp() {
      final value = stats['last_session_at'];
      if (value is! String) return null;
      return DateTime.tryParse(value)?.toLocal();
    }

    int? integer(String key) {
      final value = stats[key];
      return value is num && value.isFinite ? value.toInt() : null;
    }

    return AudioLearningSnapshot(
      sessionCount: switch (integer('session_count')) {
        final int value when value > 0 => value,
        _ => 0,
      },
      lastSessionAt: timestamp(),
      frames: integer('frames'),
      freezePct: finite('freeze_pct'),
      searchingPct: finite('searching_pct'),
      swapRateHz: finite('swap_rate_hz'),
      forceSwapRatio: finite('force_swap_ratio'),
      kickRefractoryRatio: finite('kick_refractory_ratio'),
      score: finite('learn_score')?.clamp(0, 100),
      scoreVersion: integer('learn_score_ver'),
      phaseSpreadFrac: finite('phase_spread_frac'),
      learnedOverrides: Map.unmodifiable(learnedOverrides),
    );
  }

  static const empty = AudioLearningSnapshot(
    sessionCount: 0,
    lastSessionAt: null,
    frames: null,
    freezePct: null,
    searchingPct: null,
    swapRateHz: null,
    forceSwapRatio: null,
    kickRefractoryRatio: null,
    score: null,
    scoreVersion: null,
    phaseSpreadFrac: null,
    learnedOverrides: {},
  );

  /// Schema version for database ingestion. Increment when fields change
  /// meaning, not merely when the page layout changes.
  static const schemaVersion = 1;

  final int sessionCount;
  final DateTime? lastSessionAt;
  final int? frames;
  final double? freezePct;
  final double? searchingPct;
  final double? swapRateHz;
  final double? forceSwapRatio;
  final double? kickRefractoryRatio;
  final double? score;
  final int? scoreVersion;
  final double? phaseSpreadFrac;
  final Map<String, double> learnedOverrides;

  bool get hasSession => sessionCount > 0;

  /// Stable snake_case payload ready for a future database writer. Nulls are
  /// retained so a missing measurement is distinguishable from a measured 0.
  Map<String, dynamic> toJson() => {
    'schema_version': schemaVersion,
    'session_count': sessionCount,
    'last_session_at': lastSessionAt?.toUtc().toIso8601String(),
    'frames': frames,
    'freeze_pct': freezePct,
    'searching_pct': searchingPct,
    'swap_rate_hz': swapRateHz,
    'force_swap_ratio': forceSwapRatio,
    'kick_refractory_ratio': kickRefractoryRatio,
    'learn_score': score,
    'learn_score_ver': scoreVersion,
    'phase_spread_frac': phaseSpreadFrac,
    'learned_overrides': learnedOverrides,
  };
}

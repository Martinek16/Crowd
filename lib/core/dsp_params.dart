/// Central registry of tunable DSP parameters with safety bounds.
///
/// **Four-layer resolution model** (highest wins):
///   1. [DspParam.defaultValue]    — compile-time default (this file)
///   2. Fleet remote config         — applied via `applyRemoteConfig(...)`
///   3. Per-device learned override — applied via `DeviceParamStore`
///   4. Session runtime             — `VenueCalibrator`, `AdaptiveBeatThreshold`
///
/// **Every value is clamped to [min, max]** at read time so neither a bad
/// server push nor a runaway learner can drive the DSP outside its safe
/// operating envelope. Parameters are grouped by module.
///
/// Add new parameters to the appropriate section below. Never reference
/// a magic number in DSP code — look it up here first.
library;

// ── Reading a remote config value ───────────────────────────────────────────
//
// `dsp_version_config` is 448 numeric columns (426 double precision, 12
// numeric, 10 integer) and exactly two genuine booleans. Supabase therefore
// hands almost every key to Dart as a `num`, and a cast to any other type
// silently yields null:
//
//     (cfg['bc_downbeat_anchor'] as bool?) ?? _enabled   // ALWAYS _enabled
//
// That is not a compile error and not a runtime error. The key simply stops
// existing, the Dart default wins forever, and the flag reads as "set" in the
// database while doing nothing on the device. `bc_downbeat_anchor` shipped
// that way (fixed 2026-09-21); it is the second time this class of bug has
// cost an investigation, after the `remote_cfg n` count that cannot see
// prefix-parsed keys.
//
// Use these three helpers for anything new. They accept whatever JSON type
// the column produces — num, bool or the string form Postgres sometimes
// returns for `numeric` — so the Dart side stops depending on a column type
// it cannot see. A guard test (test/core/config_cast_test.dart) fails the
// build if a `cfg[...] as bool?/int?/String?` reappears.

/// Numeric remote value, or null when the key is absent or unparseable.
double? cfgDouble(Map<String, dynamic> cfg, String key) {
  final v = cfg[key];
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1.0 : 0.0;
  if (v is String) return double.tryParse(v);
  return null;
}

/// Remote flag. The project's wire convention for a numeric column is
/// `>= 0.5` ⇒ on; a real boolean column and the strings "true"/"false" are
/// accepted too, so a key can change column type without changing meaning.
bool? cfgBool(Map<String, dynamic> cfg, String key) {
  final v = cfg[key];
  if (v == null) return null;
  if (v is bool) return v;
  if (v is num) return v >= 0.5;
  if (v is String) {
    final l = v.toLowerCase();
    if (l == 'true') return true;
    if (l == 'false') return false;
    final d = double.tryParse(v);
    return d == null ? null : d >= 0.5;
  }
  return null;
}

/// Remote integer, rounded from whatever numeric form arrives.
int? cfgInt(Map<String, dynamic> cfg, String key) =>
    cfgDouble(cfg, key)?.round();

/// A single tunable DSP parameter with hard bounds.
///
/// `value` is the resolved current value after overrides.
/// Call [setOverride] to push a remote / learned value; it is clamped.
class DspParam {
  final String key;
  final double defaultValue;
  final double min;
  final double max;
  final String description;

  double _override;
  bool _hasOverride = false;

  /// True only for values the device itself learned (DspLearner nudges, and
  /// values restored from the device store). Fleet config arrives through the
  /// same [setOverride], and persisting it turned every A/B value into a
  /// permanent per-device override that outranked the next fetch: the retired
  /// `native_mic_src = 1` arm kept opening VOICE_RECOGNITION a week after the
  /// column went back to null (session bfde5630, clipping at −6 dBFS).
  bool _learned = false;

  /// Whether this parameter currently holds a device-learned override.
  bool get isLearned => _learned;

  DspParam(
    this.key, {
    required this.defaultValue,
    required this.min,
    required this.max,
    required this.description,
  }) : assert(
         min <= defaultValue && defaultValue <= max,
         'defaultValue must lie in [min, max] for $key',
       ),
       _override = defaultValue;

  /// Current resolved value (clamped).
  double get value => (_hasOverride ? _override : defaultValue).clamp(min, max);

  /// Integer convenience accessor (rounded).
  int get intValue => value.round();

  /// Push a new override. Values outside [min, max] are silently clamped
  /// (never throw — a bad remote config should not crash the audio pipeline).
  void setOverride(double v, {bool learned = false}) {
    _override = v.clamp(min, max);
    _hasOverride = true;
    if (learned) _learned = true;
  }

  /// Nudge the current override by [delta] (clamped to bounds).
  /// Used by [DspLearner] for per-device adaptation.
  void nudge(double delta) {
    setOverride(value + delta, learned: true);
  }

  /// Drop any override; future reads return [defaultValue].
  void resetOverride() {
    _override = defaultValue;
    _hasOverride = false;
    _learned = false;
  }

  @override
  String toString() =>
      '$key=${value.toStringAsFixed(3)} (def=$defaultValue, '
      'range=[$min, $max]${_hasOverride ? ", override" : ""})';
}

/// Static registry — access via [DspParams.<name>.value].
///
/// `registry` is exposed so adaptive layers can iterate or look up by key.
abstract final class DspParams {
  // ═══════════════════════════════════════════════════════════════════════
  // BeatDetector (Dart IOI)
  // ═══════════════════════════════════════════════════════════════════════

  static final threshBase = DspParam(
    'thresh_base',
    defaultValue: 0.15,
    min: 0.05,
    max: 0.35,
    description: 'Base onset detection threshold (pre-EMA).',
  );

  static final bpmDecayDefault = DspParam(
    'bpm_decay_default',
    defaultValue: 0.94,
    min: 0.70,
    max: 0.98,
    description: 'BPM confidence decay factor per missed beat.',
  );

  static final phaseSnapWin = DspParam(
    'phase_snap_win',
    defaultValue: 0.15,
    min: 0.05,
    max: 0.30,
    description: 'Phase window (fraction of beat) that counts as "on beat".',
  );

  static final phaseCorrection = DspParam(
    'phase_correction',
    defaultValue: 0.30,
    min: 0.10,
    max: 0.60,
    description: 'How strongly onsets pull the phase oscillator.',
  );

  static final bpmMaxMissed = DspParam(
    'bpm_max_missed',
    defaultValue: 8,
    min: 3,
    max: 16,
    description: 'Predicted beats allowed to miss before confidence collapses.',
  );

  // bd_* keys are consumed by BeatDetector.applyRemoteConfig (module-owned
  // clamps identical to the ranges below); registered here for webapp /
  // telemetry visibility and range documentation.
  static final bdSnapConfFloor = DspParam(
    'bd_snap_conf_floor',
    defaultValue: 0.62,
    min: 0.50,
    max: 0.80,
    description: 'Min histogram confidence to consider a big tempo snap.',
  );
  static final bdSnapConfirmWindows = DspParam(
    'bd_snap_confirm_windows',
    defaultValue: 3,
    min: 2,
    max: 6,
    description: 'Consecutive agreeing windows before a tempo snap commits.',
  );
  static final bdEmitArmConf = DspParam(
    'bd_emit_arm_conf',
    defaultValue: 0.42,
    min: 0.30,
    max: 0.60,
    description: 'BPM confidence above which beat emission arms.',
  );
  static final bdEmitDisarmConf = DspParam(
    'bd_emit_disarm_conf',
    defaultValue: 0.25,
    min: 0.10,
    max: 0.40,
    description: 'BPM confidence below which beat emission disarms.',
  );
  static final bdEnvGate = DspParam(
    'bd_env_gate',
    defaultValue: 0.30,
    min: 0.15,
    max: 0.60,
    description: 'Onset must exceed envelope × this fraction to count.',
  );
  static final bdAdaptiveCeiling = DspParam(
    'bd_adaptive_ceiling',
    defaultValue: 0.55,
    min: 0.40,
    max: 0.80,
    description: 'Upper clamp of the adaptive onset threshold.',
  );
  static final bdOnsetGapFrac = DspParam(
    'bd_onset_gap_frac',
    defaultValue: 0.45,
    min: 0.30,
    max: 0.60,
    description: 'Min onset gap as fraction of beat interval.',
  );
  static final bdMemMatchTol = DspParam(
    'bd_mem_match_tol',
    defaultValue: 0.12,
    min: 0.06,
    max: 0.20,
    description: 'Interval-ratio tolerance for BPM-memory fast re-lock.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // BeatClock (flywheel)
  // ═══════════════════════════════════════════════════════════════════════

  static final bcBpmMin = DspParam(
    'bc_bpm_min',
    defaultValue: 60,
    min: 40,
    max: 90,
    description: 'BeatClock BPM clamp minimum.',
  );
  static final bcBpmMax = DspParam(
    'bc_bpm_max',
    defaultValue: 200,
    min: 140,
    max: 240,
    description: 'BeatClock BPM clamp maximum.',
  );

  static final bcBlendLocked = DspParam(
    'bc_blend_locked',
    defaultValue: 0.02,
    min: 0.005,
    max: 0.10,
    description: 'How much IOI BPM blends in when locked.',
  );
  static final bcBlendDrifting = DspParam(
    'bc_blend_drifting',
    defaultValue: 0.05,
    min: 0.02,
    max: 0.20,
    description: 'IOI BPM blend weight when drifting.',
  );
  static final bcBlendSearching = DspParam(
    'bc_blend_searching',
    defaultValue: 0.20,
    min: 0.05,
    max: 0.50,
    description: 'IOI BPM blend weight when searching.',
  );

  static final bcSteerLocked = DspParam(
    'bc_steer_locked',
    defaultValue: 0.05,
    min: 0.01,
    max: 0.20,
    description: 'Native PLL phase steer when locked.',
  );
  static final bcSteerDrifting = DspParam(
    'bc_steer_drifting',
    defaultValue: 0.15,
    min: 0.05,
    max: 0.40,
    description: 'Native PLL phase steer when drifting.',
  );
  static final bcSteerSearching = DspParam(
    'bc_steer_searching',
    defaultValue: 0.30,
    min: 0.10,
    max: 0.80,
    description: 'Native PLL phase steer when searching.',
  );

  static final bcCorrLocked = DspParam(
    'bc_corr_locked',
    defaultValue: 0.08,
    min: 0.02,
    max: 0.25,
    description: 'Onset phase correction when locked.',
  );
  static final bcCorrDrifting = DspParam(
    'bc_corr_drifting',
    defaultValue: 0.25,
    min: 0.05,
    max: 0.60,
    description: 'Onset phase correction when drifting.',
  );
  static final bcCorrSearching = DspParam(
    'bc_corr_searching',
    defaultValue: 0.50,
    min: 0.10,
    max: 0.90,
    description: 'Onset phase correction when searching.',
  );

  static final bcOnsetThreshLocked = DspParam(
    'bc_onset_thresh_locked',
    defaultValue: 0.50,
    min: 0.30,
    max: 0.85,
    description: 'Onset magnitude needed for phase correction when locked.',
  );
  static final bcOnsetThreshDrifting = DspParam(
    'bc_onset_thresh_drifting',
    defaultValue: 0.40,
    min: 0.20,
    max: 0.70,
    description: 'Onset magnitude needed when drifting.',
  );
  static final bcOnsetThreshSearching = DspParam(
    'bc_onset_thresh_searching',
    defaultValue: 0.25,
    min: 0.10,
    max: 0.55,
    description: 'Onset magnitude needed when searching.',
  );

  static final bcRefractoryPct = DspParam(
    'bc_refractory_pct',
    defaultValue: 0.55,
    min: 0.30,
    max: 0.80,
    description: 'Fraction of beat period that must pass between beats.',
  );
  static final bcMissLocked = DspParam(
    'bc_miss_locked',
    defaultValue: 8,
    min: 3,
    max: 16,
    description: 'Missed predictions to demote locked → drifting.',
  );
  static final bcMissDrifting = DspParam(
    'bc_miss_drifting',
    defaultValue: 8,
    min: 3,
    max: 16,
    description: 'Missed predictions to demote drifting → searching.',
  );
  static final bcConfirmDrifting = DspParam(
    'bc_confirm_drifting',
    defaultValue: 4,
    min: 2,
    max: 10,
    description: 'Confirmed beats to promote drifting → locked.',
  );
  static final bcConfirmSearching = DspParam(
    'bc_confirm_searching',
    defaultValue: 4,
    min: 2,
    max: 10,
    description: 'Confirmed beats to promote searching → drifting.',
  );
  static final bcConfirmOnset = DspParam(
    'bc_confirm_onset',
    defaultValue: 0.45,
    min: 0.20,
    max: 0.75,
    description: 'Onset magnitude that counts as a confirmed beat.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // SignalMemory (BPM stability window)
  // ═══════════════════════════════════════════════════════════════════════

  static final smMaxVariance = DspParam(
    'sm_max_variance',
    defaultValue: 9.0,
    min: 2.0,
    max: 36.0,
    description: 'Max BPM variance to be considered steady state.',
  );
  static final smMinConfMean = DspParam(
    'sm_min_conf_mean',
    defaultValue: 0.30,
    min: 0.10,
    max: 0.70,
    description: 'Min mean confidence for steady state.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // PulseDetector
  // ═══════════════════════════════════════════════════════════════════════

  static final pdFactorMin = DspParam(
    'pd_factor_min',
    defaultValue: 1.3,
    min: 1.0,
    max: 1.6,
    description: 'Pulse adaptive factor lower bound (steady audio).',
  );
  static final pdFactorMax = DspParam(
    'pd_factor_max',
    defaultValue: 2.0,
    min: 1.6,
    max: 3.0,
    description: 'Pulse adaptive factor upper bound (chaotic audio).',
  );
  static final pdFluxThreshMult = DspParam(
    'pd_flux_thresh_mult',
    defaultValue: 1.25,
    min: 1.05,
    max: 1.80,
    description: 'Multiplier on flux mean for flux gate.',
  );
  static final pdStrongBypassMult = DspParam(
    'pd_strong_bypass_mult',
    defaultValue: 2.0,
    min: 1.5,
    max: 3.0,
    description: 'Energy delta ratio that bypasses anti-spam.',
  );
  static final pdConfDeltaWeight = DspParam(
    'pd_conf_delta_w',
    defaultValue: 0.35,
    min: 0.10,
    max: 0.60,
    description: 'Confidence weight for energy delta term.',
  );
  static final pdConfFluxWeight = DspParam(
    'pd_conf_flux_w',
    defaultValue: 0.25,
    min: 0.10,
    max: 0.60,
    description: 'Confidence weight for flux term.',
  );
  static final pdConfRhythmWeight = DspParam(
    'pd_conf_rhythm_w',
    defaultValue: 0.40,
    min: 0.10,
    max: 0.80,
    description: 'Confidence weight for rhythm score.',
  );
  // Phase 2 additions
  static final pdPreferSlowRatio = DspParam(
    'pd_prefer_slow_ratio',
    defaultValue: 0.40,
    min: 0.20,
    max: 0.70,
    description:
        'Score ratio (secondary/primary) at which dominant interval switches to the slower 2× bin. Lower = more aggressive slower-beat preference.',
  );
  static final pdSubBassGate = DspParam(
    'pd_sub_bass_gate',
    defaultValue: 0.80,
    min: 0.0,
    max: 1.50,
    description:
        'Sub-bass/upper-band ratio floor below which non-strong pulses are rejected. 0 disables the gate (e.g. for saturating mics).',
  );
  static final pdRefractoryLockMult = DspParam(
    'pd_refractory_lock_mult',
    defaultValue: 0.55,
    min: 0.35,
    max: 0.80,
    description:
        'Multiplier of the dominant interval used as refractory when the beat flywheel is locked. Tighter when higher.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // AutoGain
  // ═══════════════════════════════════════════════════════════════════════

  static final agAttack = DspParam(
    'ag_attack',
    defaultValue: 0.65,
    min: 0.40,
    max: 0.90,
    description: 'AutoGain attack smoothing (volume up).',
  );
  static final agRelease = DspParam(
    'ag_release',
    defaultValue: 0.94,
    min: 0.80,
    max: 0.995,
    description: 'AutoGain release smoothing (volume down).',
  );
  static final agMaxChangePerFrame = DspParam(
    'ag_max_change',
    defaultValue: 0.04,
    min: 0.01,
    max: 0.15,
    description: 'Max gain change per frame (pump rate limit).',
  );
  static final agPeakClipThresh = DspParam(
    'ag_peak_clip',
    defaultValue: 1.2,
    min: 1.0,
    max: 1.8,
    description: 'Normalized peak above which gain is forced down.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // AudioAnalyzer (derived signals)
  // ═══════════════════════════════════════════════════════════════════════

  static final aaNoiseGateKnee = DspParam(
    'aa_ng_knee',
    defaultValue: 0.8,
    min: 0.3,
    max: 1.5,
    description: 'SNR ratio where noise gate starts opening.',
  );
  static final aaNoiseGateSlope = DspParam(
    'aa_ng_slope',
    defaultValue: 0.5,
    min: 0.2,
    max: 1.5,
    description: 'SNR range over which gate ramps to 1.0.',
  );
  static final aaSubBassBoost = DspParam(
    'aa_sub_bass_boost',
    defaultValue: 0.45,
    min: 0.0,
    max: 1.0,
    description: 'Sub-bass multiplier added to fallback onset.',
  );
  static final aaEnergyAttack = DspParam(
    'aa_energy_attack',
    defaultValue: 0.25,
    min: 0.10,
    max: 0.60,
    description: 'Energy smoothing alpha when rising.',
  );
  static final aaEnergyRelease = DspParam(
    'aa_energy_release',
    defaultValue: 0.08,
    min: 0.02,
    max: 0.30,
    description: 'Energy smoothing alpha when falling.',
  );
  static final aaBeatConfMin = DspParam(
    'aa_beat_conf_min',
    defaultValue: 0.30,
    min: 0.15,
    max: 0.55,
    description: 'Min confidence for phase-crossing beat detection.',
  );
  static final aaPhaseIntConfMin = DspParam(
    'aa_phase_int_conf',
    defaultValue: 0.15,
    min: 0.05,
    max: 0.40,
    description: 'Min confidence to emit phaseIntensity.',
  );
  static final aaBpmSrcHystEnabled = DspParam(
    'aa_bpm_src_hyst_enabled',
    defaultValue: 1.0,
    min: 0.0,
    max: 1.0,
    description:
        'BPM source arbiter hysteresis (2026-07-06): enter native '
        'tempo above conf 0.18, leave below 0.08, max one switch per 3s. '
        'Fixes the two-value BPM ping-pong (native vs Dart IOI alias) when '
        'nativeConf hovers at the old single 0.12 threshold. 0 = legacy '
        'selector.',
  );
  static final aaTempoDwellEnabled = DspParam(
    'aa_tempo_dwell_enabled',
    defaultValue: 1.0,
    min: 0.0,
    max: 1.0,
    description:
        'Fused-output tempo dwell guard (2026-07-10): a >=25% BPM '
        'change must persist (within 8% of the pending value) before it '
        'propagates — 6 s for metrical-alias ratios (3:2/4:3/2:1), 2.5 s '
        'otherwise; bypass only on SMOOTHED conf >= 0.45 (instant native '
        'conf spikes to 0.47-0.61 exactly at alias bin-hops, session '
        '56e1b34a). Targets 68% of fleet bpm_jumps, 77-87% native-sourced. '
        '0 = pass-through.',
  );

  static final bexHoldMaxMs = DspParam(
    'bex_hold_max_ms',
    defaultValue: 0.0,
    min: 0.0,
    max: 60000.0,
    description:
        'Max ms to hold stale BEX tempo before yielding to live arbiter (0=disabled).',
  );

  static final tdwSupportSourcesOnly = DspParam(
    'tdw_support_sources_only',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description:
        'TempoDwell Leg D evaluates support strictly against independent sources (0=disabled).',
  );

  static final tdwLowClarMult = DspParam(
    'tdw_low_clar_mult',
    defaultValue: 1.0,
    min: 1.0,
    max: 4.0,
    description:
        'Dwell time multiplier when clarity < 0.40 to prevent premature jumps on dense material.',
  );

  static final bexOctIoiConf = DspParam(
    'bex_oct_ioi_conf',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description:
        'Min Dart IOI confidence to corroborate octave release when BEX is unstable (0=disabled).',
  );

  static final blStrideCap = DspParam(
    'bl_stride_cap',
    defaultValue: 1.0,
    min: 0.0,
    max: 1.0,
    description:
        'Every beat up to bl_stride_cap_bpm, every second above (0=disabled, fallback to slow/fast dead band).',
  );

  static final blStrideCapBpm = DspParam(
    'bl_stride_cap_bpm',
    defaultValue: 170.0,
    min: 100.0,
    max: 220.0,
    description:
        'Ceiling tempo in BPM for swapping on every beat under bl_stride_cap.',
  );

  static final blJumpPct = DspParam(
    'bl_jump_pct',
    defaultValue: 0.0,
    min: 0.0,
    max: 20.0,
    description:
        'Threshold percentage for instant BarCadence tempo jump on new song (0 = off, ~6.0 recommended).',
  );

  static final blJumpBeats = DspParam(
    'bl_jump_beats',
    defaultValue: 3.0,
    min: 1.0,
    max: 8.0,
    description:
        'Number of consistent beats before BarCadence reseeds to new jumped tempo.',
  );

  static final blJumpMinConf = DspParam(
    'bl_jump_min_conf',
    defaultValue: 0.8,
    min: 0.0,
    max: 1.0,
    description:
        'Minimum confidence required for instant BarCadence tempo jump.',
  );

  static final aaSilenceFlushMs = DspParam(
    'aa_silence_flush_ms',
    defaultValue: 0.0,
    min: 0.0,
    max: 10000.0,
    description:
        'Silence duration in ms before flushing BEX and Dwell tempo across song transitions (0 = off, ~1500ms recommended).',
  );

  static final seFireLeadMs = DspParam(
    'se_fire_lead_ms',
    defaultValue: 40.0,
    min: 0.0,
    max: 120.0,
    description:
        'Fallback base fire anticipation lead in ms for SwapEffect before closed loop converges.',
  );

  static final seLeadTargetEarlyMs = DspParam(
    'se_lead_target_early_ms',
    defaultValue: 90.0,
    min: 40.0,
    max: 140.0,
    description:
        'Target fire-before-onset anticipation distance (ms) for AdaptiveFireLead.',
  );

  static final aflLagMaxMs = DspParam(
    'afl_lag_max_ms',
    defaultValue: 25.0,
    min: 0.0,
    max: 120.0,
    description:
        'Ceiling on commit-lag correction (ms) in AdaptiveFireLead.',
  );

  static final aflLagEnabled = DspParam(
    'afl_lag_enabled',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description:
        'Enable commit-lag feedforward addition in AdaptiveFireLead.',
  );

  static final aflSlowAlpha = DspParam(
    'afl_slow_alpha',
    defaultValue: 0.0,
    min: 0.0,
    max: 0.04,
    description:
        'Long-run lead smoothing alpha in AdaptiveFireLead (0 = off, ~0.005 recommended).',
  );

  static final aflWindowFrac = DspParam(
    'afl_window_frac',
    defaultValue: 0.0,
    min: 0.0,
    max: 0.5,
    description:
        'Beat-relative goff sample acceptance window in AdaptiveFireLead (0 = inert, ~0.25 recommended).',
  );

  static final aflMinLeadMs = DspParam(
    'afl_min_lead_ms',
    defaultValue: -80.0,
    min: -80.0,
    max: 120.0,
    description:
        'Floor under adaptive lead (ms) in AdaptiveFireLead (~75.0 to prevent display lag).',
  );

  static final aflQuietBoost = DspParam(
    'afl_quiet_boost',
    defaultValue: 1.0,
    min: 0.0,
    max: 1.0,
    description:
        'Enable quiet-level fire lead compensation (1 = on, 0 = off).',
  );

  static final aflQuietBoostMs = DspParam(
    'afl_quiet_boost_ms',
    defaultValue: 25.0,
    min: 0.0,
    max: 60.0,
    description:
        'Maximum lead boost (ms) added during low-RMS audio.',
  );

  static final aflQuietRmsThresh = DspParam(
    'afl_quiet_rms_thresh',
    defaultValue: 0.18,
    min: 0.05,
    max: 0.40,
    description:
        'RMS threshold below which quiet lead compensation scales up.',
  );

  static final seDensityCadence = DspParam(
    'se_density_cadence',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description:
        'Enable note-density driven colour stride adaptation (OnsetDensityCadence).',
  );

  static final seDensityAlpha = DspParam(
    'se_density_alpha',
    defaultValue: 0.15,
    min: 0.01,
    max: 1.0,
    description:
        'EMA weight per measured beat span for OnsetDensityCadence.',
  );

  static final seDensityHysteresis = DspParam(
    'se_density_hysteresis',
    defaultValue: 0.35,
    min: 0.0,
    max: 1.0,
    description:
        'Deadband around stride levels in onsets-per-beat for OnsetDensityCadence.',
  );

  static final seDensityMinDwellMs = DspParam(
    'se_density_min_dwell_ms',
    defaultValue: 3000.0,
    min: 500.0,
    max: 10000.0,
    description:
        'Minimum hold time for a stride level in OnsetDensityCadence.',
  );

  static final calmRequireBass = DspParam(
    'calm_require_bass',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description:
        'Require low-end (bands 0/1) rise for PulseState attacks, keeping acoustic guitars in NO PULSE.',
  );

  static final calmFastBass = DspParam(
    'calm_fast_bass',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description:
        'Require low-end (bands 0/1) rise for PulseState fast-return attacks.',
  );

  static final hgsFireLeadMs = DspParam(
    'hgs_fire_lead_ms',
    defaultValue: 0.0,
    min: 0.0,
    max: 200.0,
    description:
        'Fire lead anticipation (ms) subtracted in HostGridSteer to eliminate display lag.',
  );

  static final blPlBiasBassMs = DspParam(
    'bl_pl_bias_bass_ms',
    defaultValue: 13.0,
    min: -150.0,
    max: 150.0,
    description:
        'Phase offset for bass kick tracker in PhaseSourceSelector (+ shifts swap later).',
  );

  static final dropBandCombo = DspParam(
    'drop_band_combo',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description:
        'Fuse band 0 and band 1 (kick fundamental) for drop detection on mobile microphones.',
  );

  static final blSymmetryGuard = DspParam(
    'bl_symmetry_guard',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description:
        'Push BarCadence nextMs by at least 1 beat after an external swap, eliminating asymmetric sub-beat bounce back.',
  );

  // Beat-alignment windows (±ms) for isOnBeatPulse
  static final aaPulseWinHi = DspParam(
    'aa_pulse_win_hi',
    defaultValue: 85.0,
    min: 40.0,
    max: 150.0,
    description: 'Beat-alignment window at high confidence (ms).',
  );
  static final aaPulseWinMid = DspParam(
    'aa_pulse_win_mid',
    defaultValue: 130.0,
    min: 60.0,
    max: 220.0,
    description: 'Beat-alignment window at mid confidence (ms).',
  );
  static final aaPulseWinLo = DspParam(
    'aa_pulse_win_lo',
    defaultValue: 130.0,
    min: 100.0,
    max: 400.0,
    description:
        'Beat-alignment window at low confidence (ms). Tightened 220->130 on 2026-06-22.',
  );
  // Phase 3 additions — perceptual beat intensity
  static final aaBeatIntensityFloor = DspParam(
    'aa_beat_intensity_floor',
    defaultValue: 0.55,
    min: 0.30,
    max: 0.80,
    description:
        'Minimum beatIntensity emitted on a confirmed real beat. Higher keeps weak beats visually lively; too high compresses dynamics.',
  );
  static final aaBeatIntensityFallbackFloor = DspParam(
    'aa_beat_intensity_fallback_floor',
    defaultValue: 0.35,
    min: 0.15,
    max: 0.60,
    description:
        'Minimum beatIntensity emitted on a fallback-only pulse (no real beat).',
  );
  static final aaBeatIntensityHalflifeMs = DspParam(
    'aa_beat_intensity_halflife_ms',
    defaultValue: 220.0,
    min: 80.0,
    max: 600.0,
    description: 'Half-life (ms) of beatIntensity decay between beat events.',
  );
  static final aaPeakReleasePerSec = DspParam(
    'aa_peak_release_per_sec',
    defaultValue: 0.173,
    min: 0.05,
    max: 0.70,
    description:
        'Release rate (per second) of the running peak composite used to normalise beat intensity. Higher = faster decay.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // SwapEffect (visualizer)
  // ═══════════════════════════════════════════════════════════════════════

  static final seFreezeEscapeMs = DspParam(
    'se_freeze_escape_ms',
    defaultValue: 1200,
    min: 600,
    max: 4000,
    description: 'Ms of frozen screen + audio before pulse can break it.',
  );
  static final seKickRefractoryMs = DspParam(
    'se_kick_refractory_ms',
    defaultValue: 200,
    min: 80,
    max: 400,
    description: 'Min ms between kick-triggered swaps (reverb guard).',
  );
  static final seGapFloorSearching = DspParam(
    'se_gap_floor_searching',
    defaultValue: 600.0,
    min: 334.0,
    max: 900.0,
    description: 'Min swap gap when BeatClock is searching (ms).',
  );
  static final seGapFloorLocked = DspParam(
    'se_gap_floor_locked',
    defaultValue: 350.0,
    min: 250.0,
    max: 600.0,
    description: 'Min swap gap when BeatClock is locked (ms).',
  );
  static final seBeatGapMult = DspParam(
    'se_beat_gap_mult',
    defaultValue: 0.78,
    min: 0.50,
    max: 0.95,
    description: 'Fraction of beat period used as dynamic swap gap.',
  );
  static final seKickBoostMax = DspParam(
    'se_kick_boost_max',
    defaultValue: 0.20,
    min: 0.0,
    max: 0.50,
    description: 'Max shortening of gap on strong kick.',
  );
  static final seWarmupConfThresh = DspParam(
    'se_warmup_conf_thresh',
    defaultValue: 0.28,
    min: 0.15,
    max: 0.50,
    description: 'BPM confidence below which heuristic pulses are blocked.',
  );
  static final sePulseConfThresh = DspParam(
    'se_pulse_conf_thresh',
    defaultValue: 0.60,
    min: 0.30,
    max: 0.90,
    description: 'Min pulseConfidence for low-conf swap trigger.',
  );
  static final seFlywheelHigh = DspParam(
    'se_flywheel_high',
    defaultValue: 0.85,
    min: 0.65,
    max: 0.95,
    description: 'Flywheel phase crossing threshold (high).',
  );
  static final seFlywheelLow = DspParam(
    'se_flywheel_low',
    defaultValue: 0.15,
    min: 0.05,
    max: 0.35,
    description: 'Flywheel phase crossing threshold (low).',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // SwapEffect — P0 force-swap bypass (strong beat override)
  // ═══════════════════════════════════════════════════════════════════════

  static final seStrongOsf = DspParam(
    'se_strong_osf',
    defaultValue: 0.78,
    min: 0.55,
    max: 0.95,
    description: 'Native OSF above which a beat is "strong" (bypass hold).',
  );
  static final seStrongConf = DspParam(
    'se_strong_conf',
    defaultValue: 0.55,
    min: 0.30,
    max: 0.90,
    description: 'BPM confidence required for strong-beat bypass.',
  );
  static final seStrongSubBass = DspParam(
    'se_strong_sub_bass',
    defaultValue: 0.30,
    min: 0.10,
    max: 0.80,
    description: 'Sub-bass energy required for strong-beat bypass.',
  );
  static final seStrongMinGap = DspParam(
    'se_strong_min_gap',
    defaultValue: 180.0,
    min: 120.0,
    max: 334.0,
    description:
        'Absolute floor between strong-beat swaps (ms, WCAG ≥334 safe).',
  );

  // ── Groove follower ───────────────────────────────────────────────────────
  // These shape the "quiet rhythmic" path — music that has a groove but no
  // loud onsets (ambient, vocal-led, downtempo). Without this path the app
  // freezes on such content because every OSF-based threshold stays below
  // its trigger. All parameters are cheap scalar gates on the existing
  // flywheel path, so enabling groove costs zero extra DSP per frame.

  /// Master enable for the groove-follower path. Stored as a float (0.0 / 1.0)
  /// so it rides the same remote-config / learner pipeline as the others.
  static final seGrooveEnabled = DspParam(
    'se_groove_enabled',
    defaultValue: 1.0,
    min: 0.0,
    max: 1.0,
    description: 'Enable flywheel-only "groove" swaps when OSF is quiet.',
  );

  /// Scale applied to peakIntensity when a swap is driven purely by the
  /// flywheel (no OSF evidence). Lower = subtler flip suitable for quiet
  /// music; 1.0 = same intensity as a PLL-driven swap.
  static final seGrooveIntensityScale = DspParam(
    'se_groove_intensity_scale',
    defaultValue: 0.55,
    min: 0.25,
    max: 1.0,
    description: 'Intensity scale for flywheel-only "groove" swaps.',
  );

  /// Minimum stability score (SignalMemory.stabilityScore) required to allow
  /// flywheel swaps while BeatClock is searching. Below this, we refuse to
  /// fabricate swaps from an uncertain flywheel.
  static final seGrooveMinStability = DspParam(
    'se_groove_min_stability',
    defaultValue: 0.45,
    min: 0.20,
    max: 0.85,
    description: 'Min stability for flywheel swaps in searching state.',
  );

  /// Relative-OSF multiplier: the strong-beat path also fires when OSF
  /// exceeds (local OSF EMA × this factor). Gives a per-song adaptive
  /// threshold without any ring buffer or sort.
  static final seRelOsfMult = DspParam(
    'se_rel_osf_mult',
    defaultValue: 1.6,
    min: 1.15,
    max: 3.0,
    description: 'OSF / local-EMA multiplier for adaptive strong beat.',
  );

  // ── Beat-phase proximity gate ─────────────────────────────────────────────
  // Every swap candidate that is not the PLL beat edge must land close to
  // the flywheel beat position (phase ~0 or ~1).  Triggers in the middle
  // of the beat interval are almost always subdivisions (snare, hi-hat)
  // and produce visual flicker without adding musicality.
  static final sePhaseProximity = DspParam(
    'se_phase_proximity',
    defaultValue: 0.18,
    min: 0.08,
    max: 0.35,
    description: 'Max |phase-0| or |phase-1| allowed for non-edge swaps.',
  );

  // ── SwapCadenceRegulator ──────────────────────────────────────────────────
  // Hysteresis ladders (swaps / sec) for automatic half-time / bar-only
  // downshifts in busy music.  See SwapCadenceRegulator for the full rules.
  static final scRaiseHalf = DspParam(
    'sc_raise_half',
    defaultValue: 1.8,
    min: 1.0,
    max: 4.0,
    description: 'Density above which cadence shifts to half-time.',
  );
  static final scRaiseBar = DspParam(
    'sc_raise_bar',
    defaultValue: 3.0,
    min: 1.5,
    max: 6.0,
    description: 'Density above which cadence shifts to bar-only.',
  );
  static final scLowerHalf = DspParam(
    'sc_lower_half',
    defaultValue: 2.2,
    min: 1.0,
    max: 5.0,
    description: 'Density below which bar-only relaxes to half-time.',
  );
  static final scLowerFull = DspParam(
    'sc_lower_full',
    defaultValue: 1.2,
    min: 0.5,
    max: 3.0,
    description: 'Density below which half-time relaxes to full.',
  );

  // ── AcousticEvidence ──────────────────────────────────────────────────────
  // Short/long-window RMS + last-PLL-beat tracker. Gates all predictive
  // paths so we never fabricate beats during silence and always predict
  // during masked (audio-present-but-beatless) passages.
  static final aePresenceThresh = DspParam(
    'ae_presence_thresh',
    defaultValue: 0.08,
    min: 0.03,
    max: 0.20,
    description: 'Short-EMA energy level above which music is present.',
  );
  static final aeSilenceThresh = DspParam(
    'ae_silence_thresh',
    defaultValue: 0.03,
    min: 0.005,
    max: 0.08,
    description: 'Short-EMA energy below which we call silence.',
  );
  static final aeMaskedMultiplier = DspParam(
    'ae_masked_multiplier',
    defaultValue: 1.5,
    min: 1.0,
    max: 3.0,
    description: 'Beat periods since last PLL beat before we call it masked.',
  );

  // ── MainBeatGate ──────────────────────────────────────────────────────────
  // Proactive "main + half-time side" swap gate.  Every swap that is not a
  // downbeat / drop / force-swap / freeze-escape must wait at least
  // [mbgSideGapBeats] × beat interval since the last swap — so beats 2/4
  // are rejected and beat 3 is accepted, producing half-time by default.
  static final mbgSideGapBeats = DspParam(
    'mbg_side_gap_beats',
    defaultValue: 1.0,
    min: 0.5,
    max: 4.0,
    description:
        'Beat intervals between last swap and a side-beat swap '
        '(1.0 = rate floor only, 1.5 = strict half-time).',
  );
  static final mbgMainMinGapMs = DspParam(
    'mbg_main_min_gap_ms',
    defaultValue: 200,
    min: 80,
    max: 500,
    description: 'Absolute min gap (ms) between main-beat swaps.',
  );
  static final mbgUnknownFallback = DspParam(
    'mbg_unknown_fallback',
    defaultValue: 400,
    min: 150,
    max: 900,
    description: 'Fallback gap (ms) for side swaps when BPM is unknown.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // PulseEffectV2 / FlashEffect
  // ═══════════════════════════════════════════════════════════════════════

  static final peMinHoldMs = DspParam(
    'pe_min_hold_ms',
    defaultValue: 220,
    min: 120,
    max: 400,
    description: 'PulseEffect VSM min hold.',
  );
  static final peCentroidLerp = DspParam(
    'pe_centroid_lerp',
    defaultValue: 0.12,
    min: 0.04,
    max: 0.40,
    description: 'PulseEffect centroid smoothing alpha.',
  );
  static final peImpactDecayK = DspParam(
    'pe_impact_decay_k',
    defaultValue: 14.0,
    min: 6.0,
    max: 30.0,
    description: 'Impact flash decay (exp -k·dt).',
  );
  static final peSpeed = DspParam(
    'pe_speed',
    defaultValue: 1.0,
    min: 0.5,
    max: 2.0,
    description:
        'PulseEffect ring expansion speed; higher = faster, fewer overlapping rings.',
  );
  static final peThickness = DspParam(
    'pe_thickness',
    defaultValue: 1.0,
    min: 0.4,
    max: 2.5,
    description:
        'PulseEffect ring band width multiplier (soft, borderless band).',
  );
  static final feFlashEveryNBeats = DspParam(
    'fe_flash_every_n',
    defaultValue: 2.0,
    min: 1.0,
    max: 8.0,
    description:
        'FlashEffect cadence: toggle flash state every N qualifying beats.',
  );
  static final feMinToggleGapMs = DspParam(
    'fe_min_toggle_gap_ms',
    defaultValue: 700.0,
    min: 334.0,
    max: 5000.0,
    description:
        'FlashEffect hard floor between state changes (ms); photosensitivity guard.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // VisualizerScreen
  // ═══════════════════════════════════════════════════════════════════════

  static final vsNoiseGateCutoff = DspParam(
    'vs_noise_gate_cutoff',
    defaultValue: 0.6,
    min: 0.3,
    max: 0.9,
    description: 'Noise-gate mask above which isBeat is accepted.',
  );
  static final vsPreBeatPhase = DspParam(
    'vs_pre_beat_phase',
    defaultValue: 0.82,
    min: 0.70,
    max: 0.95,
    description: 'Beat phase at which pre-beat flash starts ramping.',
  );
  static final vsBeatFlashDecayK = DspParam(
    'vs_beat_flash_decay_k',
    defaultValue: 7.0,
    min: 3.0,
    max: 15.0,
    description: 'Beat-flash overlay decay (exp -k·dt).',
  );
  static final vsAdaptiveBeatBase = DspParam(
    'vs_adaptive_beat_base',
    defaultValue: 0.45,
    min: 0.30,
    max: 0.75,
    description: 'AdaptiveBeatThreshold base value.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // P1 — Pre-scheduling (latency compensation)
  // ═══════════════════════════════════════════════════════════════════════

  static final preScheduleMaxMs = DspParam(
    'ps_max_ms',
    defaultValue: 120.0,
    min: 40.0,
    max: 250.0,
    description: 'Max lookahead window for pre-scheduled swap.',
  );
  static final systemLatencyMs = DspParam(
    'ps_system_latency_ms',
    defaultValue: 40.0,
    min: 0.0,
    max: 120.0,
    description:
        'Target audio→screen delay for pre-fire (ms). Learned from telemetry a2v samples.',
  );
  static final psFireWindowMs = DspParam(
    'ps_fire_window_ms',
    defaultValue: 28.0,
    min: 10.0,
    max: 55.0,
    description:
        'Pre-schedule band width in ms. Wider = fewer 30Hz misses, slightly looser lock.',
  );
  static final psScheduleBiasMs = DspParam(
    'ps_schedule_bias_ms',
    defaultValue: 0.0,
    min: -12.0,
    max: 24.0,
    description:
        'Added to system latency. Positive nudges pre-fire earlier (less perceived lag).',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // P2 — Musical structure (bar / downbeat / drop)
  // ═══════════════════════════════════════════════════════════════════════

  static final beatsPerBar = DspParam(
    'ms_beats_per_bar',
    defaultValue: 4,
    min: 3,
    max: 8,
    description: 'Beats per bar (4/4 default).',
  );
  static final msDropEnergyDelta = DspParam(
    'ms_drop_energy_delta',
    defaultValue: 0.35,
    min: 0.15,
    max: 0.80,
    description: 'Energy rise vs buildup avg that counts as a drop.',
  );
  static final msDropSubBassDelta = DspParam(
    'ms_drop_sub_bass_delta',
    defaultValue: 0.25,
    min: 0.10,
    max: 0.70,
    description: 'Sub-bass rise that counts as a drop.',
  );
  static final msBreakRmsMult = DspParam(
    'ms_break_rms_mult',
    defaultValue: 1.5,
    min: 1.0,
    max: 3.0,
    description: 'RMS multiplier of noise floor that ends a break.',
  );
  static final msBreakMinBars = DspParam(
    'ms_break_min_bars',
    defaultValue: 2,
    min: 1,
    max: 8,
    description: 'Bars of low energy to classify as break.',
  );
  static final msBreakStrict = DspParam(
    'ms_break_strict',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        '1 = a break needs RMS *below* the running average by '
        'ms_break_rms_mult; 0 = legacy test that is true almost always.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // SessionReport — quality-score OSF gate (NOT live DSP)
  //
  // Gates report.beat.good_ratio by bass_ratio bucket. Affects the session
  // quality score only — never visuals or beat detection. Remote-tunable so
  // the webapp OSF-calibration tab can push recalibrated gates to the fleet
  // without an app release.
  // ═══════════════════════════════════════════════════════════════════════

  static final srOsfGateLo = DspParam(
    'sr_osf_gate_lo',
    defaultValue: 0.62,
    min: 0.40,
    max: 0.90,
    description: 'Good-beat OSF gate when bass_ratio < 0.35 (score only).',
  );
  static final srOsfGateMid = DspParam(
    'sr_osf_gate_mid',
    defaultValue: 0.72,
    min: 0.40,
    max: 0.90,
    description:
        'Good-beat OSF gate when 0.35 ≤ bass_ratio < 0.50 '
        '(score only).',
  );
  static final srOsfGateHi = DspParam(
    'sr_osf_gate_hi',
    defaultValue: 0.79,
    min: 0.40,
    max: 0.95,
    description: 'Good-beat OSF gate when bass_ratio ≥ 0.50 (score only).',
  );
  // Dark launch 2026-09-13. The three gates above are absolute, but the native
  // OSF is normalised by a running max, so any change to the onset function
  // rescales it (native_superflux_enabled on 2026-09-12: osf_avg halved,
  // good_ratio 0.40 → 0.25, while onset contrast actually improved). Anchoring
  // the gate to the session's own median adaptive threshold removes the scale:
  // k = 1.0 reads 0.594/0.598/0.573/0.607 across the four field days that span
  // the step. 0 = off (absolute gates).
  static final srOsfGateRelK = DspParam(
    'sr_osf_gate_rel_k',
    defaultValue: 0.0,
    min: 0.0,
    max: 3.0,
    description:
        'Good-beat gate as k × osf_gate_eff_p50; 0 = use the '
        'absolute sr_osf_gate_lo/mid/hi (score only).',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // Native DSP (Android + iOS) — mirrored parameters
  //
  // Sent through `AudioReactivePlugin.setConfig` map.
  // ═══════════════════════════════════════════════════════════════════════

  // 0.70 -> 0.55 on 2026-07-31: the fleet has run 0.55 via dsp_version_config
  // for months, and measurement says the old default was simply too strict.
  // Normalized OSF at detected beats sits at p50 0.59 / p90 0.88 (session
  // 880ea8ab, 43 min), so 0.70 admits only ~25 % of beats where 0.55 admits
  // ~63 %. Leaving the compile-time default above the value every device
  // actually uses means a first launch with no network — the one case the LKG
  // cache cannot cover — runs a materially worse detector than every other
  // session, which is exactly the kind of hidden divergence that made
  // half-tempo faults so hard to find. The remote key still overrides this.
  static final nativeOsfBeatThresh = DspParam(
    'native_osf_beat_thresh',
    defaultValue: 0.55,
    min: 0.45,
    max: 0.90,
    description: 'OSF above which native PLL fires a beat.',
  );
  static final nativeBassVetoMin = DspParam(
    'native_bass_veto_min',
    defaultValue: 0.13,
    min: 0.0,
    max: 0.40,
    description: 'bands[1] floor; below vetoes nativeIsBeat. 0 disables.',
  );
  static final nativeSilenceRms = DspParam(
    'native_silence_rms',
    defaultValue: 0.003,
    min: 0.001,
    max: 0.030,
    description:
        'RMS below which audio is "silent" (gates OSF). 0.003 '
        'keeps the native OSF alive at ~1m listening distance '
        '(rms 0.003–0.008); raise remotely to 0.006 for the old gate. '
        'Floor 0.001 (was 0.002): session c76ec969 played at rms ~0.0018 '
        '(−55 dBFS) and the old floor gated the music out entirely.',
  );
  static final nativeRefractoryPct = DspParam(
    'native_refractory_pct',
    defaultValue: 0.60,
    min: 0.30,
    max: 0.85,
    description: 'Fraction of beat period as native PLL refractory.',
  );
  static final nativeRefractoryMinMs = DspParam(
    'native_refractory_min_ms',
    defaultValue: 280,
    min: 150,
    max: 450,
    description: 'Absolute floor on native PLL refractory (ms).',
  );
  // ── Native capture (mic path) — 2026-08-05 far-field A/B ─────────────────
  // Telemetry (1.4.4, 16 sessions / ~17 h): avg RMS −21..−35.5 dBFS, SNR
  // 3–16 dB. The UNPROCESSED-first source order is deliberately raw but has
  // documented-low gain — the main reason capture dies past ~1 m. These keys
  // let the fleet trade rawness for sensitivity without an app release.
  static final nativeMicSrc = DspParam(
    'native_mic_src',
    defaultValue: 0,
    min: 0,
    max: 3,
    description:
        'Android capture source order: 0 = UNPROCESSED→CAMCORDER→'
        'MIC (status quo), 1 = VOICE_RECOGNITION first, 2 = CAMCORDER '
        'first, 3 = MIC first. Applied at the next capture start.',
  );
  static final nativeMicFieldDim = DspParam(
    'native_mic_field_dim',
    defaultValue: 0,
    min: -1,
    max: 1,
    description:
        'Android mic field dimension (API 29+): −1 wide … 1 zoom. '
        '0 = leave the OS default (no call). Applied live.',
  );
  static final nativeInputGain = DspParam(
    'native_input_gain',
    defaultValue: -1,
    min: -1,
    max: 1,
    description:
        'iOS analog input gain 0..1 where settable; '
        '−1 = do not touch (status quo).',
  );
  static final nativePcmFloat = DspParam(
    'native_pcm_float',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Android f32 capture (ENCODING_PCM_FLOAT) instead of '
        'pcm16 — resolution headroom at distance on devices with a 24-bit '
        'HAL path. Falls back to pcm16 if float refuses to init; active '
        'sessions carry a "_f32" source suffix. Next capture start.',
  );
  static final nativeTsLpfEnabled = DspParam(
    'native_ts_lpf_enabled',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Dark launch (issue-139): filter Android AudioTimestamp capture-latency '
        'readings via lower-quartile ring (16 samples) to reject OS scheduling '
        'jitter. 0 = raw single-sample write (status quo).',
  );
  static final nativeBtlEnabled = DspParam(
    'native_btl_enabled',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Dark launch (issue-140): run on-device Beat This! Live (INT8 ONNX / '
        'iOS CoreML) every 240 ms on background thread. 0 = unloaded.',
  );
  static final nativeBtlThresh = DspParam(
    'native_btl_thresh',
    defaultValue: 0.0,
    min: -1.0,
    max: 2.0,
    description:
        'Beat This! Live SCLM beat logit threshold (issue-140). 0.0 = 50% '
        'probability (recommended for live phone mic); 1.0 = 73% (studio).',
  );
  static final nativeAudioFastRestart = DspParam(
    'native_audio_fast_restart',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Dark launch (issue-176, iOS): restart the microphone after 1 s without '
        'frames, or at once when an engine configuration change stopped it, '
        'instead of after the 4 s watchdog. Never during a call.',
  );
  // Octave fix (deploy-polish 2026-07-03): the resonator bank has no octave
  // logic, so ~96 BPM music can lock at 192 (half-beat colour swaps + stride
  // parity flips). Demotion keys off beat-strength ALTERNATION (weak hi-hat
  // every 2nd "beat"), never resonator score — autocorrelation at 2x lag is
  // full strength for any periodic signal, so a score test would also halve
  // correct 170–190 BPM locks.
  static final nativeOctaveFixEnabled = DspParam(
    'native_octave_fix_enabled',
    defaultValue: 1,
    min: 0,
    max: 1,
    description: 'Enables alternation-based octave demotion (0 disables).',
  );
  static final nativeAltRatio = DspParam(
    'native_alt_ratio',
    defaultValue: 0.55,
    min: 0.30,
    max: 0.80,
    description:
        'weak/strong beat-OSF EMA ratio below which the lock is '
        'judged a 2x octave error.',
  );
  static final nativeAltMinBpm = DspParam(
    'native_alt_min_bpm',
    defaultValue: 130,
    min: 110,
    max: 160,
    description: 'Demotion only considered at/above this BPM.',
  );
  static final nativeAltBeats = DspParam(
    'native_alt_beats',
    defaultValue: 8,
    min: 4,
    max: 32,
    description: 'Beats of alternation evidence required before demoting.',
  );
  static final nativeOctaveStickyFrames = DspParam(
    'native_octave_sticky_frames',
    defaultValue: 135,
    min: 45,
    max: 450,
    description:
        'Consecutive frames a clean 2x/0.5x challenger must '
        'persist before the output blend accepts it (~3 s at 45 Hz).',
  );
  // Android pipeline pass 2026-07-06: capture-latency compensation, adaptive
  // whitening + SuperFlux onset diff, AGC-proof adaptive OSF threshold, and
  // the bass-alternation octave guard (every-beat mandate).
  // 2026-07-06 evening A/B: whitening/SuperFlux/adaptive-OSF defaults turned
  // OFF — live v1.2.3 telemetry showed BPM-estimator thrash (60-80 jumps/min,
  // 88-195 BPM wander) and swap-phase smear vs v1.2.2; suspected cause is the
  // extra offbeat onsets these feed the estimator. Remote keys can re-enable.
  static final nativeTsCompEnabled = DspParam(
    'native_ts_comp_enabled',
    defaultValue: 1,
    min: 0,
    max: 1,
    description:
        'AudioTimestamp capture-latency compensation of emitted '
        'feature timestamps (0 disables).',
  );
  static final nativeWhiteningEnabled = DspParam(
    'native_whitening_enabled',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Per-bin adaptive whitening before the OSF diff '
        '(0 disables).',
  );
  static final nativeSuperfluxEnabled = DspParam(
    'native_superflux_enabled',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'SuperFlux max-filter (radius 2) on the previous frame in '
        'the OSF diff (0 disables).',
  );
  static final nativeAdaptiveOsfEnabled = DspParam(
    'native_adaptive_osf_enabled',
    defaultValue: 1,
    min: 0,
    max: 1,
    description:
        'Adaptive direct-onset threshold p50+k*(p90-p50); only '
        'lowers the fixed threshold (0 disables). Re-enabled 2026-07-07 in '
        'isolation (whitening/superflux stay off) — the v1.2.3 smear was the '
        'Dart BPM source flap, not this.',
  );
  static final nativeAdaptiveOsfK = DspParam(
    'native_adaptive_osf_k',
    defaultValue: 1.5,
    min: 0.5,
    max: 3.0,
    description: 'k in the adaptive OSF threshold formula.',
  );
  static final nativeAdaptiveOsfIos = DspParam(
    'native_adaptive_osf_ios',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Dark-launch gate for the iOS port of the adaptive OSF '
        'threshold (2026-07-12). iOS activates the adaptive path only when '
        'BOTH native_adaptive_osf_enabled and this are >= 0.5; Android '
        'ignores this key. 0 = iOS keeps the fixed osfBeatThresh.',
  );
  static final nativeAdaptiveOsfFloor = DspParam(
    'native_adaptive_osf_floor',
    defaultValue: 0.35,
    min: 0.20,
    max: 0.50,
    description:
        'Lower clamp of the adaptive OSF threshold '
        '(p50+k*(p90-p50), clamped to [floor, osfBeatThresh]). The floor only '
        'binds when the OSF distribution is compressed and low — i.e. at '
        'distance/low SNR — so lowering it lets weak distant kicks fire and '
        'produces more effect swaps far from the source. Close-mic is '
        'unaffected: there the threshold is p90-driven and never reaches the '
        'floor. False beats in true silence stay bounded by the silence gate '
        '(adaptive ring only fills on non-silent frames). Default 0.35.',
  );
  static final nativeAltBassRatio = DspParam(
    'native_alt_bass_ratio',
    defaultValue: 1.0,
    min: 0.2,
    max: 1.0,
    description:
        'Octave demotion additionally requires bass alternation: '
        'weak-parity bass < ratio x strong-parity bass. 1.0 = guard off '
        '(default since 2026-07-06: sustained basslines defeat the level-'
        'based guard and pin the grid at 2x tempo).',
  );
  static final natSalienceLock = DspParam(
    'nat_salience_lock',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Require tempo-bank salience >= nat_salience_min before '
        'BeatClock may enter locked. Without it 90 s of pink noise replays '
        'as 97.8 % locked with 146 colour swaps. 0 = off.',
  );
  static final natSalienceMin = DspParam(
    'nat_salience_min',
    defaultValue: 2.3,
    min: 1.0,
    max: 6.0,
    description:
        'Salience needed to lock (leaves 0.4 lower — hysteresis). '
        'Measured medians: pink 1.11, speech 1.84, open-hat 2.69, house 4.13, '
        'plain kick 10-21.',
  );
  static final learnScoreV2 = DspParam(
    'learn_score_v2',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Score the DspLearner optimises. 0 = legacy '
        '(searching+freeze only, which sits at 97-100 in every field '
        'session and cannot tell a doubled 190 BPM grid from a correct '
        'one — the learner adapts blind). 1 = consistency score: adds '
        'tempo stability between windows and beat events per real beat, '
        'the two signals that actually discriminate. Scores are on '
        'different scales; the regret brake ignores history from the '
        'other scorer instead of reading the switch as a regression.',
  );
  static final learnScoreV3 = DspParam(
    'learn_score_v3',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Adds a swap-phase consistency term to the learner score '
        '(requires learn_score_v2). v2 measures WHETHER the tempo holds and '
        'whether one beat event lands per beat, but never WHERE inside the '
        'beat the colour commits — a session whose swap phase wandered from '
        'before the beat to mid-beat and back scores the same as one that '
        'held it. The term is the per-window goff spread normalised to the '
        'beat length, so it is octave- and tempo-independent, and it uses '
        'the SPREAD rather than the mean because the mean goff is a known '
        'threshold artifact. Scores are on different scales; the regret '
        'brake ignores history from another scorer.',
  );
  static final learnLegacyRulesOff = DspParam(
    'learn_legacy_rules_off',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Disable legacy DspLearner rules r1-r5 (obsolete under BarCadence + '
        'BeatThisLive; r3 swapRateHz > 4.5 is unreachable under the 334 ms '
        'WCAG floor). 0 = legacy ON (default), 1 = legacy OFF (only r6/r7 run).',
  );
  static final learnLeadEnabled = DspParam(
    'learn_lead_enabled',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Persist converged AdaptiveFireLead into se_fire_lead_ms across '
        'sessions (r7) so each device warm-starts on the beat instead of '
        're-converging from the fleet default. 0 = off (default), 1 = on.',
  );
  static final pllTempoInject = DspParam(
    'pll_tempo_inject',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Native PLL period follows the tempo Dart publishes '
        '(setPublishedTempo) instead of the bank winner / memorisedBpm '
        '(2026-09-26, dark). The phase still comes from the onsets.',
  );

  static final nbV2 = DspParam(
    'nb_v2',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Native resonator bank v2 (Android): 2-BPM candidates, '
        'fractional 1/2/3-period comb, 0.98 memory, winner hysteresis, '
        'kick band in the input (2026-09-26, dark). Fixes the 5-BPM '
        'grid 3:2 lock (85 for 128) of session 2def916a.',
  );

  static final nbV2KickMix = DspParam(
    'nb_v2_kick_mix',
    defaultValue: 0.7,
    min: 0,
    max: 1,
    description:
        'nb_v2: share of the 40-250 Hz kick rise in the bank '
        'input (rest = full-band OSF). 0.7: 16th hi-hats otherwise make '
        '4:3 the strongest periodicity (golden x3_96_rolls).',
  );

  static final pllKickPhase = DspParam(
    'pll_kick_phase',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'With nb_v2: the native PLL (phase correction and onset '
        'beat) and its adaptive threshold hear the kick-mixed bank input '
        'instead of the full-band OSF (2026-09-26, dark).',
  );

  static final nativeStaleEnabled = DspParam(
    'native_stale_enabled',
    defaultValue: 0,
    min: 0,
    max: 1,
    description:
        'Dark-launch gate for native tempo staleness (2026-07-27). '
        'When on: nativeTempoConf decays ~0.98/s while the resonator winner '
        'has not been re-blended for > 8 s, and a nativeTempoStale bit is '
        'emitted in the feature map (Dart arbiter uses it instead of its '
        'local freshness heuristic). Fixes the limbo class — sessions '
        '0c7c3266/11f52ea2/2b2e5d2f: raw conf ~0.13 below the re-blend '
        'gate, wrong tempo never revalidated. 0 = legacy behaviour.',
  );
  static final nativeReblendConf = DspParam(
    'native_reblend_conf',
    defaultValue: 0.30,
    min: 0.05,
    max: 0.60,
    description:
        'Resonator confidence gate above which the winner is '
        're-blended into nativeTempoBpm (revalidation). Default stays at '
        'the historical 0.3; lower via remote config to let low-conf '
        'sources revalidate (68% of bpm jumps are 3:2/4:3 aliases at raw '
        'conf ~0.13, permanently below the 0.3 gate).',
  );
  static final nativeBandNormEnabled = DspParam(
    'native_band_norm_enabled',
    defaultValue: 1,
    min: 0,
    max: 1,
    description:
        'Per-band running-max normalization in computeBands + ring-'
        'buffer sub-bass (2026-07-10): bass_raw telemetry shows p50~50/'
        'max~108 vs the 1.0 clamp, so every band pins at 1.0 whenever music '
        'plays (binary channel, no dynamics for effects). Running max '
        'decays 0.2%/frame, frozen during silence. Default ON since '
        '2026-07-10 (A/B verified in sessions f3354f12 + 9a13dff2: full '
        '0.1-1.0 dynamics, no lock/score regression). 0 = legacy clamp '
        '(kill switch).',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // Registry (iterated by DspLearner, webapp, telemetry)
  // ═══════════════════════════════════════════════════════════════════════

  // ── EvidenceGate (evidence_gate) ──────────────────────────────────────────
  //
  // Only the entry threshold lives here, on the owner's request after the
  // +89/+90 field test: it is the one knob he wants to shorten between two
  // sets without a build, and a module that parses its own prefix never moves
  // the `remote_cfg n` count. Everything else `eg_*` is parsed by the module.
  static final egFillBeats = DspParam(
    'eg_fill_beats',
    defaultValue: 8.0,
    min: 2.0,
    max: 32.0,
    description:
        'Beats without a confirmed onset still treated as a fill (state B) '
        'before the evidence gate calls it "no beat" (state C).',
  );

  // ── BpTempoHold v2 (bph_v2) ───────────────────────────────────────────────
  //
  // In the registry rather than in the module's own prefix parse so
  // `remote_cfg n` moves when they arrive: these are the two knobs that decide
  // how long a wrong hold can live, and a9d89c8a / c0136f4a showed that a hold
  // with no ceiling runs to the end of the session.
  static final bphMaxBars = DspParam(
    'bph_max_bars',
    defaultValue: 32.0,
    min: 4.0,
    max: 128.0,
    description:
        'Closed bars a bp_tempo_hold may last before it releases whatever the '
        'beat presence says. 32 bars is ~1 min at 128 BPM.',
  );

  static final bphMissBars = DspParam(
    'bph_miss_bars',
    defaultValue: 4.0,
    min: 1.0,
    max: 16.0,
    description:
        'Consecutive bars whose measured onset period is not a 1/2/half '
        'harmonic of the held tempo before the hold is dropped. Only bars with '
        'at least two regular onsets count — no evidence means hold.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // AcousticClippingReconstructor (Sector 3 — Festival Robustness)
  // ═══════════════════════════════════════════════════════════════════════

  static final acrEnabled = DspParam(
    'acr_enabled',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description: 'Enable acoustic clipping and dynamic onset reconstruction.',
  );

  static final acrClipThresh = DspParam(
    'acr_clip_thresh',
    defaultValue: 0.98,
    min: 0.80,
    max: 1.0,
    description: 'Peak amplitude threshold above which clipping is suspected.',
  );

  static final acrCrestMin = DspParam(
    'acr_crest_min',
    defaultValue: 1.18,
    min: 1.0,
    max: 2.0,
    description: 'Crest factor ceiling below which waveform squaring is declared.',
  );

  static final acrExpansionGain = DspParam(
    'acr_expansion_gain',
    defaultValue: 1.8,
    min: 1.0,
    max: 4.0,
    description: 'Gain applied to low-frequency flux to expand reconstructed onsets.',
  );

  static final acrDecayAlpha = DspParam(
    'acr_decay_alpha',
    defaultValue: 0.15,
    min: 0.01,
    max: 0.5,
    description: 'Exponential decay alpha for reconstructed envelope dynamics.',
  );

  static final acrSustainFrames = DspParam(
    'acr_sustain_frames',
    defaultValue: 3.0,
    min: 1.0,
    max: 20.0,
    description: 'Consecutive frames meeting clipping criteria before declaring active state.',
  );

  static final acrSubWeight = DspParam(
    'acr_sub_weight',
    defaultValue: 0.70,
    min: 0.0,
    max: 1.0,
    description: 'Weight of sub-bass band in flux calculation.',
  );

  static final acrBassWeight = DspParam(
    'acr_bass_weight',
    defaultValue: 0.30,
    min: 0.0,
    max: 1.0,
    description: 'Weight of bass band in flux calculation.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // MuffledMicCompensator (Sector 3 — Festival Robustness)
  // ═══════════════════════════════════════════════════════════════════════

  static final mmcEnabled = DspParam(
    'mmc_enabled',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description: 'Enable muffled mic detection and sub-bass dynamic boost.',
  );

  static final mmcCentroidThresh = DspParam(
    'mmc_centroid_thresh',
    defaultValue: 0.22,
    min: 0.05,
    max: 0.40,
    description: 'Centroid ceiling below which high-frequency loss is suspected.',
  );

  static final mmcTiltThresh = DspParam(
    'mmc_tilt_thresh',
    defaultValue: 0.08,
    min: 0.01,
    max: 0.30,
    description: 'Spectral tilt ceiling: (treble + highMid) / (subBass + bass).',
  );

  static final mmcSubBoost = DspParam(
    'mmc_sub_boost',
    defaultValue: 2.2,
    min: 1.0,
    max: 4.0,
    description: 'Maximum dynamic gain applied to sub-bass energy during occlusion.',
  );

  static final mmcMinBass = DspParam(
    'mmc_min_bass',
    defaultValue: 0.05,
    min: 0.01,
    max: 0.30,
    description: 'Minimum bass energy required to confirm music presence.',
  );

  static final mmcSustainFrames = DspParam(
    'mmc_sustain_frames',
    defaultValue: 3.0,
    min: 1.0,
    max: 20.0,
    description: 'Consecutive frames required to confirm muffled microphone state.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // VocalScreamGate (Sector 3 — Festival Robustness)
  // ═══════════════════════════════════════════════════════════════════════

  static final vsgEnabled = DspParam(
    'vsg_enabled',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description: 'Enable crowd scream and vocal formant gating during breakdowns.',
  );

  static final vsgMidRatioThresh = DspParam(
    'vsg_mid_ratio_thresh',
    defaultValue: 0.65,
    min: 0.40,
    max: 0.90,
    description: 'Mid vocal formant energy ratio threshold to trigger scream gate.',
  );

  static final vsgSubBassMax = DspParam(
    'vsg_sub_bass_max',
    defaultValue: 0.12,
    min: 0.01,
    max: 0.30,
    description: 'Sub-bass ceiling below which mid-band spikes are treated as vocal/screams.',
  );

  static final vsgSuppressionFactor = DspParam(
    'vsg_suppression_factor',
    defaultValue: 0.15,
    min: 0.0,
    max: 0.50,
    description: 'Attenuation factor applied to onsets during crowd vocal scream events.',
  );

  static final vsgSustainFrames = DspParam(
    'vsg_sustain_frames',
    defaultValue: 2.0,
    min: 1.0,
    max: 20.0,
    description: 'Consecutive frames required to trigger vocal scream suppression.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // DropRecoveryController (Sector 3 — Festival Robustness)
  // ═══════════════════════════════════════════════════════════════════════

  static final dropRecEnabled = DspParam(
    'drop_rec_enabled',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description: 'Enable instantaneous phase snap on breakdown-to-drop transition.',
  );

  static final dropCalmMs = DspParam(
    'drop_calm_ms',
    defaultValue: 1200.0,
    min: 500.0,
    max: 5000.0,
    description: 'Calm or breakdown duration required before qualifying for drop snap.',
  );

  static final dropSubThresh = DspParam(
    'drop_sub_thresh',
    defaultValue: 0.45,
    min: 0.20,
    max: 0.80,
    description: 'Sub-bass energy surge threshold to trigger drop snap.',
  );

  static final dropRmsThresh = DspParam(
    'drop_rms_thresh',
    defaultValue: 0.35,
    min: 0.10,
    max: 0.80,
    description: 'RMS envelope surge threshold to trigger drop snap.',
  );

  static final dropRefractoryMs = DspParam(
    'drop_refractory_ms',
    defaultValue: 2000.0,
    min: 1000.0,
    max: 5000.0,
    description: 'Refractory lockout period in ms after a drop snap.',
  );

  // ═══════════════════════════════════════════════════════════════════════
  // Shared-Grid Photosensitivity & Steer
  // ═══════════════════════════════════════════════════════════════════════

  static final gsFlipFloorEnabled = DspParam(
    'gs_flip_floor_enabled',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description: 'Enforce photosensitivity floor (≥334ms) on shared-grid flips.',
  );

  static final hgsEnabled = DspParam(
    'hgs_enabled',
    defaultValue: 0.0,
    min: 0.0,
    max: 1.0,
    description: 'Host grid steer: continuous retempo and phase slew without boundary jumps.',
  );

  static final List<DspParam> registry = [
    // BeatDetector
    threshBase, bpmDecayDefault, phaseSnapWin, phaseCorrection, bpmMaxMissed,
    bdSnapConfFloor, bdSnapConfirmWindows, bdEmitArmConf, bdEmitDisarmConf,
    bdEnvGate, bdAdaptiveCeiling, bdOnsetGapFrac, bdMemMatchTol,
    // BeatClock
    bcBpmMin, bcBpmMax,
    bcBlendLocked, bcBlendDrifting, bcBlendSearching,
    bcSteerLocked, bcSteerDrifting, bcSteerSearching,
    bcCorrLocked, bcCorrDrifting, bcCorrSearching,
    bcOnsetThreshLocked, bcOnsetThreshDrifting, bcOnsetThreshSearching,
    bcRefractoryPct, bcMissLocked, bcMissDrifting,
    bcConfirmDrifting, bcConfirmSearching, bcConfirmOnset,
    // SignalMemory
    smMaxVariance, smMinConfMean,
    // PulseDetector
    pdFactorMin, pdFactorMax, pdFluxThreshMult, pdStrongBypassMult,
    pdConfDeltaWeight, pdConfFluxWeight, pdConfRhythmWeight,
    pdPreferSlowRatio, pdSubBassGate, pdRefractoryLockMult,
    // AutoGain
    agAttack, agRelease, agMaxChangePerFrame, agPeakClipThresh,
    // AudioAnalyzer
    aaNoiseGateKnee, aaNoiseGateSlope, aaSubBassBoost,
    aaEnergyAttack, aaEnergyRelease,
    aaBeatConfMin, aaPhaseIntConfMin, aaBpmSrcHystEnabled, aaTempoDwellEnabled,
    bexHoldMaxMs, tdwSupportSourcesOnly, tdwLowClarMult, bexOctIoiConf,
    aaPulseWinHi, aaPulseWinMid, aaPulseWinLo,
    aaBeatIntensityFloor, aaBeatIntensityFallbackFloor,
    aaBeatIntensityHalflifeMs, aaPeakReleasePerSec,
    // SwapEffect
    seFreezeEscapeMs, seKickRefractoryMs,
    seGapFloorSearching, seGapFloorLocked, seBeatGapMult, seKickBoostMax,
    seWarmupConfThresh, sePulseConfThresh, seFlywheelHigh, seFlywheelLow,
    seStrongOsf, seStrongConf, seStrongSubBass, seStrongMinGap,
    seGrooveEnabled, seGrooveIntensityScale, seGrooveMinStability, seRelOsfMult,
    sePhaseProximity, scRaiseHalf, scRaiseBar, scLowerHalf, scLowerFull,
    // PulseEffect / FlashEffect
    peMinHoldMs, peCentroidLerp, peImpactDecayK, peSpeed, peThickness,
    feFlashEveryNBeats, feMinToggleGapMs,
    // EvidenceGate
    egFillBeats,
    // BpTempoHold v2
    bphMaxBars, bphMissBars,
    // AcousticClippingReconstructor
    acrEnabled, acrClipThresh, acrCrestMin, acrExpansionGain,
    acrDecayAlpha, acrSustainFrames, acrSubWeight, acrBassWeight,
    // MuffledMicCompensator
    mmcEnabled, mmcCentroidThresh, mmcTiltThresh, mmcSubBoost,
    mmcMinBass, mmcSustainFrames,
    // VocalScreamGate
    vsgEnabled, vsgMidRatioThresh, vsgSubBassMax, vsgSuppressionFactor,
    vsgSustainFrames,
    // DropRecoveryController
    dropRecEnabled, dropCalmMs, dropSubThresh, dropRmsThresh,
    dropRefractoryMs,
    // Shared-Grid Photosensitivity & Steer
    gsFlipFloorEnabled, hgsEnabled,
    // Stride Cadence Cap & Fire Lead Anticipation
    blStrideCap, blStrideCapBpm, blJumpPct, blJumpBeats, blJumpMinConf,
    aaSilenceFlushMs,
    seFireLeadMs, seLeadTargetEarlyMs, aflLagMaxMs, aflLagEnabled,
    aflSlowAlpha, aflWindowFrac, aflMinLeadMs,
    aflQuietBoost, aflQuietBoostMs, aflQuietRmsThresh,
    seDensityCadence, seDensityAlpha, seDensityHysteresis, seDensityMinDwellMs,
    calmRequireBass, calmFastBass, hgsFireLeadMs, blPlBiasBassMs,
    dropBandCombo, blSymmetryGuard,
    // VisualizerScreen
    vsNoiseGateCutoff, vsPreBeatPhase, vsBeatFlashDecayK, vsAdaptiveBeatBase,
    // P1
    preScheduleMaxMs, systemLatencyMs, psFireWindowMs, psScheduleBiasMs,
    // P2
    beatsPerBar, msDropEnergyDelta, msDropSubBassDelta,
    msBreakRmsMult, msBreakMinBars, msBreakStrict,
    // SessionReport score gate
    srOsfGateLo, srOsfGateMid, srOsfGateHi, srOsfGateRelK,
    // Native
    nativeOsfBeatThresh, nativeBassVetoMin, nativeSilenceRms,
    nativeRefractoryPct, nativeRefractoryMinMs,
    nativeOctaveFixEnabled, nativeAltRatio, nativeAltMinBpm,
    nativeAltBeats, nativeOctaveStickyFrames,
    nativeTsCompEnabled, nativeWhiteningEnabled, nativeSuperfluxEnabled,
    nativeAdaptiveOsfEnabled, nativeAdaptiveOsfK, nativeAdaptiveOsfIos,
    nativeAdaptiveOsfFloor,
    nativeAltBassRatio, nativeBandNormEnabled,
    nativeStaleEnabled, nativeReblendConf, pllTempoInject, nbV2, nbV2KickMix,
    pllKickPhase,
    nativeMicSrc, nativeMicFieldDim, nativeInputGain, nativePcmFloat,
    nativeTsLpfEnabled, nativeBtlEnabled, nativeBtlThresh,
    nativeAudioFastRestart,
    natSalienceLock, natSalienceMin,
    // Learner
    learnScoreV2, learnScoreV3, learnLegacyRulesOff, learnLeadEnabled,
  ];

  /// Cached by key for O(1) lookup; built once lazily.
  static final Map<String, DspParam> _byKey = {
    for (final p in registry) p.key: p,
  };

  /// Resolve a parameter by its wire key.
  static DspParam? byKey(String key) => _byKey[key];

  /// Apply a remote / learned config map. Unknown keys are silently ignored.
  /// Returns the number of keys applied (for telemetry).
  ///
  /// [learned] must stay false for fleet config — see [DspParam._learned].
  static int applyMap(Map<String, dynamic> cfg, {bool learned = false}) {
    int applied = 0;
    cfg.forEach((k, v) {
      if (v is num) {
        final p = _byKey[k];
        if (p != null) {
          p.setOverride(v.toDouble(), learned: learned);
          applied++;
        }
      }
    });
    return applied;
  }

  /// Serialize the device-learned parameters for persistence.
  /// Only parameters this device learned AND that differ from [defaultValue]
  /// are written — fleet config is never persisted.
  static Map<String, double> learnedOverrides() {
    final out = <String, double>{};
    for (final p in registry) {
      if (p._learned && p._override != p.defaultValue) {
        out[p.key] = p.value;
      }
    }
    return out;
  }

  /// Wipe all overrides — used by "Reset audio learning" in settings.
  static void resetAll() {
    for (final p in registry) {
      p.resetOverride();
    }
  }

  /// Keys that should be sent to the native plugin via setConfig.
  /// Everything else stays Dart-side.
  static const Set<String> nativeKeys = {
    'native_osf_beat_thresh',
    'native_bass_veto_min',
    'native_silence_rms',
    'native_refractory_pct',
    'native_refractory_min_ms',
    'native_octave_fix_enabled',
    'native_alt_ratio',
    'native_alt_min_bpm',
    'native_alt_beats',
    'native_octave_sticky_frames',
    'native_ts_comp_enabled',
    'native_whitening_enabled',
    'native_superflux_enabled',
    'native_adaptive_osf_enabled',
    'native_adaptive_osf_k',
    'native_adaptive_osf_ios',
    'native_adaptive_osf_floor',
    'native_alt_bass_ratio',
    'native_band_norm_enabled',
    'native_stale_enabled',
    'native_reblend_conf',
    'pll_tempo_inject',
    'nb_v2',
    'nb_v2_kick_mix',
    'pll_kick_phase',
    'native_mic_src',
    'native_mic_field_dim',
    'native_input_gain',
    'native_pcm_float',
    'native_ts_lpf_enabled',
    'native_btl_enabled',
    'native_btl_thresh',
    'native_audio_fast_restart',
  };

  /// Build the native subset of the config map (strips Dart-only keys).
  static Map<String, dynamic> nativeConfigMap() {
    final m = <String, dynamic>{};
    for (final p in registry) {
      if (nativeKeys.contains(p.key)) {
        m[p.key] = p.value;
      }
    }
    return m;
  }
}

/// Which of [expected] the server did not deliver — absent from [cfg], or
/// present but null.
///
/// **Why this exists.** `BasicShow` never ran in the field, and the reason was
/// not a bug in `BasicShow`: the `basic_*` columns were never added to
/// `dsp_version_config`, so `applyRemoteConfig` read nothing, the module kept
/// its Dart default of off, and nothing anywhere said so. `se_beat_refractory`
/// failed the same way from the other side — a column that was there and set to
/// 0, silently removing the only guard on the main swap path.
///
/// Neither failure is detectable from `remote_cfg.n`: that counts only keys the
/// `DspParams` registry knows, so a module parsing its own prefix (`fl_*`,
/// `htg_*`, `toa_*`, and soon `grid_*`) never moves it. `k` and `h` prove
/// *something* arrived; this proves *what did not*.
///
/// Spec rule (v3 §12.2): a module must report its missing keys, and a missing
/// column must never disable a feature by accident. A default of off that the
/// code chose on purpose — a dark launch — is not an accident and is unaffected;
/// this only makes the absence visible.
///
/// Result is sorted so the telemetry value is stable across runs and two
/// sessions can be compared directly.
List<String> missingConfigKeys(
  Map<String, dynamic> cfg,
  Iterable<String> expected,
) {
  final missing = <String>[
    for (final k in expected)
      if (!cfg.containsKey(k) || cfg[k] == null) k,
  ]..sort();
  return missing;
}

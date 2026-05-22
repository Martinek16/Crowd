/// Visual boredom detector — Phase 7.
///
/// Watches the audio stream for "music changed but the visual didn't" — the
/// single most visible failure mode in venues. When the song drops, the
/// energy profile shifts, or the same visual has been on screen too long,
/// the detector emits a hint (or a force) to the rotator.
///
/// Stateless-per-tick rule engine, like [PipelineWatchdog]. Internal memory:
///   • last-rotation timestamp (set by the consumer via [notifyRotation])
///   • last-emitted-soft-hint timestamp (rate-limit soft storms)
///   • accumulator of consecutive high-energy ms
///   • last-seen [EnergyProfile] (to detect transitions)
///
/// Design rules:
///   • Force is irreversible — caller is expected to actually rotate. The
///     detector keeps returning force every tick until [notifyRotation] is
///     called, which is fine because forces are idempotent at the visual.
///   • Soft hints are advisory and rate-limited (one per 8 s).
///   • Cooldown after a fresh rotation suppresses drop-forces so the new
///     visual gets at least 8 s on screen.
///   • Hard ceiling (60 s) is unconditional — even on the calmest ambient
///     song, no single visual stays on screen for over a minute.
library;

import 'audio_analyzer.dart' show EnergyProfile;

enum RotateUrgency {
  /// Stay on the current visual.
  none,

  /// Suggested rotation — caller may honour or skip based on context.
  soft,

  /// Caller should rotate as soon as it can.
  force,
}

/// Per-tick snapshot fed into the detector.
class BoredomInput {
  /// Wall-clock ms (monotonic) at the time of the tick.
  final int nowMs;

  /// Beat intensity from the analyzer this frame (0–1). Used to detect
  /// "this song is genuinely high-energy and we've been on the same visual
  /// for ages".
  final double beatIntensity;

  /// Coarse energy profile reported by the analyzer. Transitions between
  /// profiles (calm ↔ moderate ↔ intense) are a strong signal that the
  /// music character changed and the visual probably should too.
  final EnergyProfile profile;

  /// True for the single tick where the analyzer signals a drop edge.
  final bool isDropEdge;

  const BoredomInput({
    required this.nowMs,
    required this.beatIntensity,
    required this.profile,
    required this.isDropEdge,
  });
}

class BoredomVerdict {
  final RotateUrgency urgency;

  /// Short tag for telemetry / debug overlay. e.g. "drop", "hard_ceiling".
  final String reason;

  const BoredomVerdict({required this.urgency, required this.reason});
}

class VisualBoredomDetector {
  /// After a real rotation, suppress drop-forces and re-arm timers for this
  /// long. Prevents thrashing when drops cluster.
  static const int _cooldownMs = 8000;

  /// Unconditional ceiling — no visual stays on screen longer than this.
  static const int _hardCeilingMs = 60000;

  /// How many consecutive ms of high beatIntensity (> 0.5) count as
  /// "the song is clearly running" for the sustained-energy rule.
  static const int _sustainedHighEnergyMs = 10000;

  /// The sustained-energy rule only fires once the current visual has been
  /// on screen for this long. Below this we trust the rotator's own beat
  /// hooks; above this we assume the rotator missed something.
  static const int _sustainedRotationGapMs = 30000;

  /// A profile change must come at least this long after the last rotation
  /// to count — otherwise every freshly rotated visual would be hinted away
  /// the moment the analyzer's profile EMA crosses a threshold.
  static const int _profileChangeMinGapMs = 5000;

  /// Threshold above which beatIntensity counts toward the high-energy
  /// accumulator. Matches the analyzer's "this is a strong beat" intuition.
  static const double _highEnergyThreshold = 0.5;

  /// Soft hints are rate-limited to one per this window so a flapping
  /// profile EMA can't nag the rotator dozens of times per second.
  static const int _softCooldownMs = 8000;

  int? _lastRotationMs;
  int? _firstTickMs;
  int _lastTickMs = 0;
  bool _initialized = false;
  int _highEnergyAccumMs = 0;
  EnergyProfile? _lastProfile;

  /// Initialised so the first profile change after construction is allowed.
  int _lastSoftHintMs = -_softCooldownMs;

  /// The consumer must call this whenever it actually rotates the visual.
  /// Resets the stale-state accumulators so the new visual gets a fair
  /// shake at staying on screen.
  void notifyRotation(int nowMs) {
    _lastRotationMs = nowMs;
    _highEnergyAccumMs = 0;
  }

  BoredomVerdict tick(BoredomInput input) {
    final now = input.nowMs;

    // ── dt tracking (clamp protects against frame drops) ─────────────────
    final dtMs = _initialized ? (now - _lastTickMs).clamp(0, 200) : 0;
    _lastTickMs = now;
    _initialized = true;
    _firstTickMs ??= now;

    // ── high-energy accumulator ──────────────────────────────────────────
    if (input.beatIntensity > _highEnergyThreshold) {
      _highEnergyAccumMs += dtMs;
    } else {
      _highEnergyAccumMs = 0;
    }

    // ── reference: time-since-rotation (or detector start, if never rotated)
    final referenceMs = _lastRotationMs ?? _firstTickMs!;
    final timeSinceReference = now - referenceMs;
    final inCooldown = _lastRotationMs != null &&
        (now - _lastRotationMs!) < _cooldownMs;

    // ── profile transition detection ─────────────────────────────────────
    final previousProfile = _lastProfile;
    _lastProfile = input.profile;
    final profileChanged =
        previousProfile != null && previousProfile != input.profile;

    // ── Rule 1: drop edge → force (unless cooldown is still active) ──────
    if (input.isDropEdge && !inCooldown) {
      return const BoredomVerdict(
          urgency: RotateUrgency.force, reason: 'drop');
    }

    // ── Rule 2: 60 s hard ceiling — never let one visual outlast a minute
    if (timeSinceReference >= _hardCeilingMs) {
      return const BoredomVerdict(
          urgency: RotateUrgency.force, reason: 'hard_ceiling');
    }

    // ── Rule 3: 30 s on the same visual + 10 s of sustained high energy ──
    if (timeSinceReference >= _sustainedRotationGapMs &&
        _highEnergyAccumMs >= _sustainedHighEnergyMs) {
      return const BoredomVerdict(
          urgency: RotateUrgency.force, reason: 'sustained_high_energy');
    }

    // ── Rule 4: profile transition → soft hint (rate-limited) ────────────
    if (profileChanged &&
        timeSinceReference >= _profileChangeMinGapMs &&
        (now - _lastSoftHintMs) >= _softCooldownMs) {
      _lastSoftHintMs = now;
      return const BoredomVerdict(
          urgency: RotateUrgency.soft, reason: 'profile_change');
    }

    return const BoredomVerdict(urgency: RotateUrgency.none, reason: '');
  }

  /// Forget all state. Call when the analyzer itself is hard-reset.
  void reset() {
    _lastRotationMs = null;
    _firstTickMs = null;
    _lastTickMs = 0;
    _initialized = false;
    _highEnergyAccumMs = 0;
    _lastProfile = null;
    _lastSoftHintMs = -_softCooldownMs;
  }
}

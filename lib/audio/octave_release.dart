import 'dart:math';

/// Releases a held tempo that the live evidence says is an octave off
/// (`bex_oct_release`, 2026-09-26). Dark: off by default.
///
/// Field session d5b04e8a (1.6.7+78): for the last six minutes the published
/// tempo sat at 195–217 BPM while the Dart IOI detector said 92–107. The tempo
/// measure (BEX) had taken a 2× answer (`bex_bpm` 207.7 at take 0.89) and
/// then both of the "hold on evidence" mechanisms kept it — BEX's own hold
/// (`bex_hold` up to 1.0) and the tempo dwell guard (`dwl_hold` 330–501 frames
/// per 10 s window). Reproduced offline: golden x1/x2/x3 (8th-note kicks, then
/// plain quarters at the same tempo) keep 2× for 25 s, 30 s and forever after
/// the change.
///
/// Rule: when BEX's live answer and the IOI detector agree with each other
/// (±[agreeTol]) on a tempo that is ≈ ½ or ≈ 2× the held one (±[octaveTol])
/// continuously for [beats] beats of that tempo, release to BEX's live value.
/// ONE value, never an average — session 56c7ab48 averaged two sources into a
/// tempo neither of them said (149 while both sat near 128).
///
/// Pure Dart, injected time.
class OctaveRelease {
  /// `bex_oct_release`.
  bool enabled = false;

  /// `bex_oct_beats`: agreement length, in beats of the candidate tempo.
  double beats = 8;

  /// `bex_oct_ioi_conf`: min IOI confidence required for standalone octave release
  /// when BEX is unstable (0 = disabled).
  double ioiConfThresh = 0.0;

  static const double agreeTol = 0.04;
  static const double octaveTol = 0.06;

  double _sinceMs = -1;
  double _candidate = 0;
  int _releases = 0;

  /// How many times a hold was released (telemetry).
  int get releases => _releases;

  void reset() {
    _sinceMs = -1;
    _candidate = 0;
  }

  /// Feed one frame. Returns the tempo to switch to, or null to keep [heldBpm].
  double? onFrame({
    required double nowMs,
    required double heldBpm,
    required double bexLiveBpm,
    required double ioiBpm,
    double ioiConf = 0.0,
    bool ioiRailed = false,
    double nativeBankBpm = 0.0,
  }) {
    if (!enabled || heldBpm <= 0) return null;

    final standardMatch = bexLiveBpm > 0 &&
        ioiBpm > 0 &&
        (bexLiveBpm / ioiBpm - 1).abs() <= agreeTol &&
        _isOctave(bexLiveBpm / heldBpm);

    final ioiMatch = !standardMatch &&
        ioiConfThresh > 0 &&
        ioiConf >= ioiConfThresh &&
        !ioiRailed &&
        ioiBpm > 0 &&
        _isOctave(ioiBpm / heldBpm);

    if (!standardMatch && !ioiMatch) {
      reset();
      return null;
    }

    final double candBpm;
    final double beatsNeeded;
    if (standardMatch) {
      candBpm = bexLiveBpm;
      beatsNeeded = beats;
    } else {
      candBpm = ioiBpm;
      final corroborated = nativeBankBpm > 0 &&
          (nativeBankBpm / ioiBpm - 1).abs() <= agreeTol;
      beatsNeeded = corroborated ? beats : max(beats * 2, 16.0);
    }

    // The candidate may drift a little inside the agreement band; a jump
    // restarts the count.
    if (_sinceMs < 0 || (candBpm / _candidate - 1).abs() > agreeTol) {
      _sinceMs = nowMs;
      _candidate = candBpm;
      return null;
    }
    if (nowMs - _sinceMs < beatsNeeded * 60000.0 / candBpm) return null;
    _releases++;
    reset();
    return candBpm;
  }

  static bool _isOctave(double r) =>
      (r / 0.5 - 1).abs() <= octaveTol || (r / 2.0 - 1).abs() <= octaveTol;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bex_oct_release'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final b = (cfg['bex_oct_beats'] as num?)?.toDouble();
    if (b != null) beats = b.clamp(4.0, 32.0);
    final conf = (cfg['bex_oct_ioi_conf'] as num?)?.toDouble();
    if (conf != null) {
      ioiConfThresh = conf <= 0.0 ? 0.0 : conf.clamp(0.45, 0.90);
    }
  }
}

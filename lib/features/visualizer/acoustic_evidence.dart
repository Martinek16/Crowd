// Acoustic-evidence gate for predictive swaps.
//
// The BeatClock flywheel keeps ticking for seconds after a song ends, so any
// swap path that relies purely on "rhythmic confidence" (locked phase,
// known BPM) will happily fire phantom beats during silence.  Symmetrically,
// when a drum is briefly masked by a vocal or synth, the PLL stops firing
// and any path that requires `isBeat` freezes for several bars.
//
// This class measures whether audio is actually present *right now* so
// predictive paths can distinguish three very different states:
//
//   • **silent** — both short- and long-window energy are near zero.
//     Flywheel prediction is almost certainly wrong; refuse everything.
//   • **playing + recent PLL beat** — normal case.  Prediction is safe.
//   • **masked** — energy is high but no PLL beat for > 1.5 beat periods.
//     Prediction is the ONLY way to keep the visual alive.  Encourage it.
//
// Costs per frame: two exp()s (already computed elsewhere for other EMAs;
// we reuse dtMs), two multiplies, two adds, one compare.  No allocations,
// no ring buffers.  The whole object is ~80 bytes.
library;

import 'dart:math' show exp;
import '../../audio/audio_analyzer.dart';

class AcousticEvidence {
  /// Short EMA of `energyLevel` (τ ≈ 400 ms) — captures current loudness.
  double _energyShort = 0.0;

  /// Long EMA (τ ≈ 4 s) — captures whether the venue is "at all active".
  /// Used as a sanity baseline for [isSilent] so a momentary dip in a
  /// normally-loud venue does not flip us into "silence" for one frame.
  double _energyLong = 0.0;

  /// Timestamp of the last rising-edge PLL beat (`a.isBeat == true` and the
  /// previous frame was not).  0 means we have never seen a real beat.
  int _lastPllBeatMs = 0;
  bool _prevBeat = false;

  /// Scalar in [0, 1] describing how confident we are that audible music
  /// is present at this instant.  Computed from `_energyShort`.
  double _presence = 0.0;

  /// Hysteretic silence state.  Updated in [update]; read by [isSilent].
  /// Stays sticky for [_silenceHoldMs] after each flip so vocal bridges /
  /// breath gaps in otherwise-loud music do not flap silent⇄playing
  /// dozens of times per minute (which gates predictive swaps off/on).
  bool _isSilentState = false;
  int _lastSilenceFlipMs = 0;
  static const int _silenceHoldMs = 200;

  // ── Tunables (exposed to DspParams) ─────────────────────────────────────
  /// Energy level above which we are confident music is active.  Default
  /// chosen so normal concert mic input sits well above this. Lowered
  /// 0.08 → 0.06 (deploy-polish 2026-07-03) so distant/quiet playback
  /// reaches full presence; true silence (energyLevel ≈ 0.008) keeps a
  /// ~2.5× margin below the silence threshold.
  double _presenceThresh = 0.06;

  /// Energy level below which we call it silence.  Must be < presenceThresh
  /// so the ramp from silent → playing has a well-defined slope.
  /// Lowered 0.03 → 0.02 with presenceThresh (same rationale).
  double _silenceThresh = 0.02;

  /// Bar multiplier that decides when flywheel-only prediction is
  /// encouraged: once `sinceLastBeat > maskedMultiplier × beatIntervalMs`
  /// the PLL has missed more beats than it typically would → masking.
  double _maskedMultiplier = 1.5;

  double get presence => _presence;

  /// Convenience boolean for the "we definitely hear music now" case.
  bool get isPlaying => _presence > 0.5;

  /// True when both EMAs are near zero — probably song ended.  Hysteretic:
  /// once silent, requires energy to clearly rise (exit band ≈ 1.6× silence
  /// thresh) before flipping back, and vice versa.  A 200 ms hold prevents
  /// rapid flapping during vocal bridges or breath gaps.
  bool get isSilent => _isSilentState;

  /// ms since the last real (rising-edge) PLL beat; returns a large value
  /// so callers can treat "never" as "a long time ago" without null-checks.
  int sinceLastBeat(int nowMs) {
    if (_lastPllBeatMs == 0) return 999999;
    return nowMs - _lastPllBeatMs;
  }

  /// True when: audio is playing AND no real PLL beat has arrived for
  /// longer than [_maskedMultiplier] × one beat period.  This is the
  /// "flywheel must carry us" state — refusing to predict here is what
  /// causes the screen to freeze during vocal-led or breakdown sections.
  bool isMasked(int nowMs, double bpm) {
    if (!isPlaying) return false;
    if (bpm <= 0) return false;
    final beatMs = 60000.0 / bpm;
    return sinceLastBeat(nowMs) > beatMs * _maskedMultiplier;
  }

  void update(AnalyzedAudio a, int nowMs, double dtMs) {
    // Clamp dt to a sensible range so a device stall does not flip the
    // EMAs to extreme values in one frame.
    final safeDt = dtMs.clamp(1.0, 200.0);
    final shortAlpha = 1.0 - exp(-safeDt / 400.0);
    final longAlpha  = 1.0 - exp(-safeDt / 4000.0);
    _energyShort = _energyShort * (1.0 - shortAlpha) + a.energyLevel * shortAlpha;
    _energyLong  = _energyLong  * (1.0 - longAlpha)  + a.energyLevel * longAlpha;

    // Rising-edge detection on isBeat so one `isBeat=true` frame sets the
    // last-beat timestamp exactly once.
    if (a.isBeat && !_prevBeat) _lastPllBeatMs = nowMs;
    _prevBeat = a.isBeat;

    // Presence ramp: 0 at _silenceThresh, 1 at _presenceThresh.
    final span = (_presenceThresh - _silenceThresh).abs();
    if (span < 1e-6) {
      _presence = _energyShort > _presenceThresh ? 1.0 : 0.0;
    } else {
      _presence = ((_energyShort - _silenceThresh) / span).clamp(0.0, 1.0);
    }

    // Hysteretic silence with 200 ms hold.
    //  - Entry (→silent):  both EMAs low, using the strict 1.0×/1.5× band.
    //  - Exit  (→playing): EITHER EMA clearly above the 1.6×/2.4× band.
    // The dead-band (silenceThresh × 1.6 vs silenceThresh × 1.0) absorbs
    // ~60 % swing without flipping state.
    final enterSilent =
        _energyShort < _silenceThresh && _energyLong < _silenceThresh * 1.5;
    final exitSilent =
        _energyShort > _silenceThresh * 1.6 ||
        _energyLong > _silenceThresh * 2.4;
    final canFlip = (nowMs - _lastSilenceFlipMs) >= _silenceHoldMs;
    if (canFlip) {
      if (_isSilentState && exitSilent) {
        _isSilentState = false;
        _lastSilenceFlipMs = nowMs;
      } else if (!_isSilentState && enterSilent) {
        _isSilentState = true;
        _lastSilenceFlipMs = nowMs;
      }
    }
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _presenceThresh   = (cfg['ae_presence_thresh']   as num?)?.toDouble() ?? _presenceThresh;
    _silenceThresh    = (cfg['ae_silence_thresh']    as num?)?.toDouble() ?? _silenceThresh;
    _maskedMultiplier = (cfg['ae_masked_multiplier'] as num?)?.toDouble() ?? _maskedMultiplier;
    // Enforce ordering: silence < presence, else presence computation is
    // undefined.  If a bad config arrives, spread them apart minimally.
    if (_silenceThresh >= _presenceThresh) {
      _presenceThresh = _silenceThresh + 0.02;
    }
  }

  void reset() {
    _energyShort = 0.0;
    _energyLong = 0.0;
    _lastPllBeatMs = 0;
    _prevBeat = false;
    _presence = 0.0;
    _isSilentState = false;
    _lastSilenceFlipMs = 0;
  }
}

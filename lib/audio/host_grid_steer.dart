import 'dart:math' as math;

/// Host grid steer — the single owner of the group host's shared swap grid
/// (anchor / stride / epoch) that every device in the room extrapolates.
///
/// Motivation (group-sync review 2026-10-01, batch 3): the legacy steerer set
/// the anchor once per epoch (first frame, then only on a stride change) and
/// fed the LIVE detected bpm into the SwapScheduler every frame. A boundary is
/// `anchor + k·swapMs`, so any bpm wobble moves boundary k by `k·ΔswapMs`: at
/// swap index 500, stride 1, a 128 → 128.5 BPM wobble (Δbeat 1.83 ms) moves the
/// current boundary ~0.9 s — the index runs back and forth, every follower
/// holds (forward-only guard) or skips. Between stride changes nothing ever
/// pulled the grid back onto the music, so phase error from tempo error was
/// unbounded. That legacy behaviour is kept bit-for-bit while the flag is off
/// (`test/audio/host_grid_steer_test.dart` pins it, drift included).
///
/// ON (`hgs_enabled` >= 0.5):
/// - **Retempo, index-continuous**, every update: with idx the current swap
///   interval, keep its start `B = anchor + idx·s_old` fixed and set
///   `anchor' = B − idx·s_new`. The tempo applies from the current interval
///   on; no boundary already passed moves, the index never jumps.
/// - **Phase slew**, once per swap interval at the first update past
///   mid-interval, only while the beat clock is locked:
///   `e = wrap((now + msToNextBeat) − anchor, beatMs)` into ±beatMs/2,
///   `anchor += clamp(0.5·e, ±min(hgs_max_step_ms, swapMs/8))`. Mid-interval
///   plus the swapMs/8 cap means a slew can never move a boundary across now.
/// - **Epoch re-anchor** (the legacy path, incl. the sl_stride downbeat
///   offset) only on: a stride change; |Δbpm|/bpm > 4 % in one update; or
///   |e| > 0.25 beat on 4 consecutive locked intervals (the grid sits on the
///   wrong half of the beat and the bounded slew would need too long).
/// - The anchor is kept as a double and published rounded (the wire carries
///   int ms); the rounding is nudged so the published current interval never
///   starts after now (the index seen by the host scheduler never drops).
///
/// Sign convention: e > 0 ⇒ the predicted beat comes AFTER the nearest grid
/// beat ⇒ grid EARLY ⇒ the anchor moves later. This is the OPPOSITE of goff
/// (positive goff = grid LATE).
///
/// Wire format unchanged: anchor/stride/epoch still ride GridDescriptor and the
/// bpm still rides byte 44, so a follower of any version runs the same math.
/// The caller must feed the host SwapScheduler exactly [anchorMs] and the same
/// bpm it passed here (the one written to byte 44).
///
/// Pure Dart, injected time, no I/O. Dark-launched: default OFF.
class HostGridSteer {
  /// One-update tempo jump that re-anchors instead of retempoing (a different
  /// tempo hypothesis, not a drift — the old phase means nothing).
  static const double retempoJumpFrac = 0.04;

  /// |e| above this fraction of a beat counts as a bad interval.
  static const double badPhaseFrac = 0.25;

  /// Consecutive bad locked intervals that force a re-anchor.
  static const int badIntervalsToReanchor = 4;

  bool _enabled = false;
  double _maxStepMs = 6.0;
  double _fireLeadMs = 0.0;

  int _anchorMs = 0; // published (wire) anchor; 0 = not seeded
  double _anchorExact = 0.0;
  int _stride = 1;
  int _epoch = 0;
  double _bpm = 0.0; // bpm of the last accepted update; 0 = none
  int? _lastSlewIdx;
  int _badRun = 0;

  bool get enabled => _enabled;
  double get maxStepMs => _maxStepMs;

  /// Published anchor (host ms). 0 until the first valid update.
  int get anchorMs => _anchorMs;

  /// Unrounded anchor (tests / diagnostics).
  double get anchorExactMs => _anchorExact;
  int get stride => _stride;
  int get epoch => _epoch;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = cfg['hgs_enabled'];
    if (en is num && en.isFinite) _enabled = en >= 0.5;
    final step = cfg['hgs_max_step_ms'];
    if (step is num && step.isFinite) {
      _maxStepMs = step.toDouble().clamp(0.0, 20.0);
    }
    final fl = cfg['hgs_fire_lead_ms'];
    if (fl is num && fl.isFinite) {
      _fireLeadMs = fl.toDouble().clamp(0.0, 200.0);
    }
  }

  /// Feed one analysis frame. [stride] is the already-resolved beats per swap
  /// (sl_stride override or the tempo band); [sectionStride] says whether the
  /// sl_stride downbeat offset applies on a re-anchor. Returns true when the
  /// swap-index timeline was (re)seeded — first anchor or an epoch bump — so
  /// the caller re-seeds its parity tracker.
  bool update({
    required int nowMs,
    required double bpm,
    required double msToNextBeat,
    required int stride,
    required bool locked,
    required int beatInBar,
    required int beatsPerBar,
    required bool sectionStride,
  }) {
    if (!(bpm > 0) || !bpm.isFinite || stride < 1) return false;
    final targetLead = msToNextBeat - _fireLeadMs;
    final lead = targetLead.isFinite ? targetLead.clamp(0.0, 5000.0) : 0.0;
    final beatAnchor = nowMs + lead.round();

    if (!_enabled) {
      // Legacy path, bit-for-bit (incl. the k·Δ drift documented above).
      var reseed = false;
      if (_anchorMs == 0) {
        _anchorMs = beatAnchor;
        reseed = true;
      }
      if (stride != _stride) {
        _stride = stride;
        _epoch = (_epoch + 1) & 0xFFFF;
        _anchorMs = _downbeatAnchor(
          beatAnchor,
          bpm,
          sectionStride,
          beatInBar,
          beatsPerBar,
        );
        reseed = true;
      }
      // Keep the exact state in step so a mid-session switch ON is seamless.
      _anchorExact = _anchorMs.toDouble();
      _bpm = bpm;
      return reseed;
    }

    final beatMs = 60000.0 / bpm;
    final sNew = beatMs * stride;

    if (_anchorMs == 0) {
      _anchorMs = beatAnchor;
      _anchorExact = beatAnchor.toDouble();
      _lastSlewIdx = null;
      _badRun = 0;
      if (stride != _stride) {
        _reanchor(beatAnchor, bpm, stride, sectionStride, beatInBar, beatsPerBar);
      }
      _bpm = bpm;
      return true;
    }

    final jump = _bpm > 0 && (bpm - _bpm).abs() / _bpm > retempoJumpFrac;
    if (stride != _stride || jump) {
      _reanchor(beatAnchor, bpm, stride, sectionStride, beatInBar, beatsPerBar);
      _bpm = bpm;
      return true;
    }

    // Retempo around the current interval (index as the scheduler sees it).
    final sOld = 60000.0 / _bpm * _stride;
    final idx = ((nowMs - _anchorMs) / sOld).floor();
    _anchorExact += idx * (sOld - sNew);
    _bpm = bpm;
    _publish(nowMs, idx, sNew);

    if (!locked) {
      _badRun = 0;
      return false;
    }
    // Re-read the index: a shorter interval may already have ended at now.
    final cur = ((nowMs - _anchorMs) / sNew).floor();
    final start = _anchorMs + cur * sNew;
    if (cur == _lastSlewIdx || nowMs - start < sNew / 2) return false;
    _lastSlewIdx = cur;

    var e = ((nowMs + lead) - _anchorExact) % beatMs;
    if (e > beatMs / 2) e -= beatMs;
    if (e.abs() > badPhaseFrac * beatMs) {
      if (++_badRun >= badIntervalsToReanchor) {
        _reanchor(beatAnchor, bpm, stride, sectionStride, beatInBar, beatsPerBar);
        return true;
      }
    } else {
      _badRun = 0;
    }
    final cap = math.min(_maxStepMs, sNew / 8);
    _anchorExact += (0.5 * e).clamp(-cap, cap);
    _publish(nowMs, cur, sNew);
    return false;
  }

  /// Clears all evidence and starts a new timeline. The epoch is bumped (not
  /// zeroed) so every follower re-seeds rather than reading the new anchor
  /// through an old epoch.
  void reset() {
    _anchorMs = 0;
    _anchorExact = 0.0;
    _stride = 1;
    _epoch = (_epoch + 1) & 0xFFFF;
    _bpm = 0.0;
    _lastSlewIdx = null;
    _badRun = 0;
  }

  void _reanchor(
    int beatAnchor,
    double bpm,
    int stride,
    bool sectionStride,
    int beatInBar,
    int beatsPerBar,
  ) {
    _stride = stride;
    _epoch = (_epoch + 1) & 0xFFFF;
    _anchorMs = _downbeatAnchor(
      beatAnchor,
      bpm,
      sectionStride,
      beatInBar,
      beatsPerBar,
    );
    _anchorExact = _anchorMs.toDouble();
    _lastSlewIdx = null;
    _badRun = 0;
  }

  /// sl_stride: a stride change starts on the next downbeat, so the group's
  /// gaps stay 1/2/4 beats and stride 4 lands on beat 1 (legacy arithmetic).
  static int _downbeatAnchor(
    int beatAnchor,
    double bpm,
    bool sectionStride,
    int beatInBar,
    int beatsPerBar,
  ) {
    if (!sectionStride || beatInBar < 0) return beatAnchor;
    final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
    final k = (bpb - (beatInBar + 1) % bpb) % bpb;
    return beatAnchor + (k * 60000 / bpm).round();
  }

  /// Round the exact anchor for the wire, but never so that the interval
  /// containing [nowMs] (index [idx]) appears to start after now — that would
  /// read as a one-step index drop on the host scheduler.
  void _publish(int nowMs, int idx, double s) {
    var a = _anchorExact.round();
    for (var i = 0; i < 4 && ((nowMs - a) / s).floor() < idx; i++) {
      a -= 1;
    }
    _anchorMs = a;
  }
}

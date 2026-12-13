import 'bar_cadence.dart';

/// One steady beat for Pulse and Flash, from the same flywheel Basic swaps on
/// (issue-117, dark `egb_enabled`).
///
/// Motivation (iPhone 12, 1.0.0+154/155, webapp rules v15, 2026-12-12/13):
/// the first nights Pulse and Flash were measured (efx_tel, issue-112) they
/// scored 7.3–7.7/10 against Basic's 8.1–8.3 on the same evenings, and the
/// whole gap is "Uneven rhythm": swap_interval_cv > 0.2 in 88–93 % of Pulse
/// windows (5a4a69c0, e9a6b5b0, 3d92231d) and 60 % of Flash (5df6b18a),
/// against 15–18 % for Basic. Cause, in code: both effects fire on
/// `a.isBeat`, which on a phone with native DSP is the native PLL tick gated
/// by grid trust (audio_analyzer `effectiveIsBeat`). The PLL runs at the
/// bank's tempo, which often is not the published one (3d92231d at 30 s:
/// native 80 BPM, published 128, BEX 110), and the trust gate drops ticks, so
/// rings landed 0.4 / 0.8 / 1.1 / 1.9 s apart at a steady song. Basic never
/// sees this: BarCadence keeps its own flywheel, period from the smoothed
/// published tempo, phase only gently pulled by the grid, and ignores grid
/// crossings while the PLL runs at another tempo (`bl_src_consistency`).
///
/// This module gives the other effects that same flywheel — a private
/// [BarCadence] with the same `bl_*` config — and reports EVERY flywheel beat
/// (not only Basic's colour-swap beats). Each effect keeps its own stride on
/// top (Pulse sharp: every beat / every 2nd; Flash: FlashStride), counting
/// from [pos], which is aligned to the bar once when the flywheel (re)starts
/// and never realigned mid-pattern — a realign IS an uneven gap.
///
/// Phase source: the published grid phase (`a.beatPhase`) while it is
/// trusted, otherwise the analyzer's flywheel phase — Basic's
/// `_beatAlignmentPhase` rule. Basic's extra live phase trackers (onset /
/// resolver) are deliberately not copied: the point here is evenness, and
/// the flywheel already supplies it.
///
/// Off ⇒ [onFrame] returns false without touching state and callers keep
/// their legacy edge, bit-exact. Pure Dart, injected time.
class EffectBeatGrid {
  bool _enabled = false;
  final BarCadence _cadence = BarCadence();

  int _lastBeats = 0;
  int _pos = -1;
  int _bpb = 4;
  int _lastSeeds = 0;
  int _lastResumes = 0;
  bool _anchored = false;
  double _lastFrameMs = -1;
  double _lastTickMs = -1;

  /// A tick older than this many published beats no longer sets the phase;
  /// the grid phase does until the next one. Long on purpose: extrapolating
  /// the last tick at the published tempo is the flywheel itself, while a
  /// switch of phase source can fake a crossing.
  static const double _tickMaxBeats = 16;

  /// A tick closer than this (published beats) to the last one taken is a
  /// PLL at 2x (or a double tick): skipped, so the phase ramp still spans a
  /// whole beat and its crossings stay visible to the flywheel.
  static const double _tickMinBeats = 0.75;

  void _noteTick(double nowMs, double bpm) {
    if (_lastTickMs >= 0 &&
        bpm > 0 &&
        nowMs >= _lastTickMs &&
        nowMs - _lastTickMs < _tickMinBeats * 60000.0 / bpm) {
      return;
    }
    _lastTickMs = nowMs;
  }

  bool get enabled => _enabled;

  /// Beats since the bar-aligned anchor of the last beat [onFrame] reported
  /// (0 = a downbeat); before the first downbeat it counts from the start.
  int get pos => _pos;

  /// True while [pos] is counted from a downbeat.
  bool get anchored => _anchored;

  /// Smoothed tempo the flywheel runs on (0 before the first beat). Steadier
  /// than the published bpm for choosing a stride.
  double get bpm => _cadence.anchorBpm;

  /// Keys: `egb_enabled` (>= 0.5 on) plus every `bl_*` key BarCadence reads,
  /// so the flywheel is tuned exactly like Basic's.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    _cadence.applyRemoteConfig(cfg);
    final v = cfg['egb_enabled'];
    if (v is! num) return;
    final on = v >= 0.5;
    if (on != _enabled) reset();
    _enabled = on;
  }

  /// One analyzed, non-silent frame. Returns true when this frame is a beat
  /// instant ([leadMs] before the beat itself); [pos] then names it.
  ///
  /// [trusted]: the grid is in scope (not searching). Outside it the flywheel
  /// is not fed — the next trusted frame after a gap > 1 s is handled as a
  /// coast by BarCadence (same tempo keeps the phase, a new one reseeds).
  /// [nativeBpm] the PLL's own tempo (0 unknown) — crossings of a PLL at
  /// another tempo are not beats of this song.
  bool onFrame({
    required double nowMs,
    required bool trusted,
    required double phase,
    required double bpm,
    required double bpmConfidence,
    required double leadMs,
    required int beatInBar,
    required int beatsPerBar,
    double nativeBpm = 0,
    bool tick = false,
  }) {
    if (!_enabled || !nowMs.isFinite) return false;
    if (_lastFrameMs >= 0 && nowMs < _lastFrameMs) {
      // A clock switch: start over rather than freeze until time catches
      // up. A small step back (frame reorder) is just skipped.
      if (_lastFrameMs - nowMs <= 1000) return false;
      reset();
    }
    // A gap in the fed frames (untrusted stretch, silence) loses the beats
    // inside it, so the bar count is re-anchored at the next downbeat.
    if (!trusted) {
      if (tick) _noteTick(nowMs, bpm);
      _anchored = false;
      return false;
    }
    // A frame gap > 1 s (silence) also loses beats, whatever bl_coast_ms.
    if (_lastFrameMs >= 0 && nowMs - _lastFrameMs > 1000) _anchored = false;
    _lastFrameMs = nowMs;
    if (tick) _noteTick(nowMs, bpm);
    // Phase from the last heard beat tick, counted in published beats: the
    // tick sits on an onset even when the PLL behind it runs at another
    // tempo, so its crossings mark where the beat is HEARD; the flywheel
    // keeps the period and smooths the rest.
    var ph = phase;
    if (_lastTickMs >= 0 && bpm > 0) {
      final beatMs = 60000.0 / bpm;
      final since = nowMs - _lastTickMs;
      if (since < _tickMaxBeats * beatMs) {
        ph = (since / beatMs) % 1.0;
      }
    }
    final pllTrusted =
        !_cadence.srcConsistency ||
        BarCadence.tempiAgree(nativeBpm, bpm, _cadence.srcTol);
    _cadence.onFrame(
      nowMs: nowMs,
      phase: ph,
      bpm: bpm,
      leadMs: leadMs,
      beatInBar: beatInBar,
      beatsPerBar: beatsPerBar,
      jumpAllowed: bpmConfidence >= _cadence.jumpMinConf,
      pllTrusted: pllTrusted,
    );
    // A reseed (new song / tempo) or a coast resume: re-anchor the bar too.
    if (_cadence.seeds != _lastSeeds || _cadence.resumes != _lastResumes) {
      _lastSeeds = _cadence.seeds;
      _lastResumes = _cadence.resumes;
      _anchored = false;
    }
    final beats = _cadence.beats;
    if (beats == _lastBeats) return false;
    _lastBeats = beats;
    // The beat fires a lead before the edge, so the bar position that counts
    // is the UPCOMING beat's (bar_cadence `_onBeat` uses the same rule).
    final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
    _bpb = bpb;
    final upcoming = beatInBar < 0
        ? -1
        : (phase > 0.5 ? beatInBar + 1 : beatInBar) % bpb;
    if (!_anchored && upcoming == 0) {
      // Never realigned mid-pattern; only (re)anchored after a gap, reseed
      // or resume, where the beats in between were not counted anyway.
      _anchored = true;
      _pos = 0;
    } else {
      _pos++;
    }
    return true;
  }

  /// True when the beat just reported starts a bar (anchored pattern only).
  bool get onDownbeat => _anchored && _pos % _bpb == 0;

  void reset() {
    _cadence.reset();
    // BarCadence keeps its lifetime beat count across reset().
    _lastBeats = _cadence.beats;
    _pos = -1;
    _bpb = 4;
    _lastSeeds = _cadence.seeds;
    _lastResumes = _cadence.resumes;
    _anchored = false;
    _lastFrameMs = -1;
    _lastTickMs = -1;
  }
}

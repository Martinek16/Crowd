/// Colour cadence read off the MEASURED note density instead of the tempo.
///
/// Owner report 2026-08-15 (Für Elise remix, session cbaf02cf): the solo-piano
/// intro "preveč spreminja in utripa" — the colour changed once per beat for
/// its whole two minutes, which on a stream of sixteenths reads as flicker,
/// while the same one-per-beat cadence is right in the drum sections.
///
/// The two passages are not separated by tempo (both sit near 100 BPM), they
/// are separated by how many notes land inside a beat. Measured per 10 s
/// window in that session, gated onsets per beat:
///   piano intro (t=20–220 s)   2.9 – 6.4   (median ~3.6)
///   drum sections (t=280–880)  0.4 – 1.6
/// So the stride is taken from that measurement: the largest bar subdivision
/// (1, 2, 4) that fits under the running onsets-per-beat. Nothing is keyed on
/// a tempo threshold or a genre — dense material widens the cadence by itself,
/// sparse material narrows it back.
///
/// One level per update plus a dwell time: the cadence walks 1→2→4 rather than
/// jumping, so an intro that opens dense cannot snap the palette to bar rate
/// inside a single beat.
class OnsetDensityCadence {
  /// se_density_cadence. Dark launch: [stride] is 1 (inert) while off.
  bool enabled = false;

  /// EMA weight per measured beat span (se_density_alpha).
  double alpha = 0.15;

  /// Dead band around a level, in onsets per beat. The density must clear a
  /// level by this much to widen the cadence and fall this far below it to
  /// narrow again, so material sitting exactly on 2.0 cannot flap.
  double hysteresis = 0.35;

  /// Minimum time a stride must hold before the next change.
  double minDwellMs = 3000;

  double _density = 1.0;
  int _onsets = 0;
  double _spanStartMs = 0;
  int _stride = 1;
  double _strideSinceMs = 0;

  /// Running gated onsets per beat.
  double get density => _density;

  /// Colour stride implied by the density; 1 while disabled.
  int get stride => enabled ? _stride : 1;

  void reset() {
    _density = 1.0;
    _onsets = 0;
    _spanStartMs = 0;
    _stride = 1;
    _strideSinceMs = 0;
  }

  /// One gated-onset rising edge — a real spectral onset, not a grid tick.
  void onOnset() {
    if (enabled) _onsets++;
  }

  /// Call every frame with the current beat length. Counts are folded into the
  /// EMA once per elapsed beat, so the rate is independent of frame rate.
  void update({required double nowMs, required double beatMs}) {
    if (!enabled || beatMs <= 0) return;
    if (_spanStartMs <= 0) {
      _spanStartMs = nowMs;
      _strideSinceMs = nowMs;
      return;
    }
    final span = nowMs - _spanStartMs;
    if (span < beatMs) return;
    final perBeat = _onsets / (span / beatMs);
    _onsets = 0;
    _spanStartMs = nowMs;
    _density += alpha.clamp(0.01, 1.0) * (perBeat - _density);
    _settleStride(nowMs);
  }

  void _settleStride(double nowMs) {
    if (nowMs - _strideSinceMs < minDwellMs) return;
    final next = _nextStride();
    if (next == _stride) return;
    _stride = next;
    _strideSinceMs = nowMs;
  }

  int _nextStride() {
    final h = hysteresis;
    if (_stride == 1) return _density >= 2 + h ? 2 : 1;
    if (_stride == 2) {
      if (_density < 2 - h) return 1;
      return _density >= 4 + h ? 4 : 2;
    }
    return _density < 4 - h ? 2 : 4;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['se_density_cadence'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final a = (cfg['se_density_alpha'] as num?)?.toDouble();
    if (a != null) alpha = a.clamp(0.01, 1.0);
    final h = (cfg['se_density_hysteresis'] as num?)?.toDouble();
    if (h != null) hysteresis = h.clamp(0.0, 1.5);
    final d = (cfg['se_density_dwell_ms'] as num?)?.toDouble();
    if (d != null) minDwellMs = d.clamp(0.0, 20000.0);
  }
}

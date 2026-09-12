import 'dart:math';
import 'audio_analyzer.dart';

/// Host-authored, finite visual timeline. Times are monotonic milliseconds.
/// A retained event is immutable: a new tempo never moves an announced flash.
class BasicCue {
  final int id, atMs, durationMs;
  final double from, to, pulse;
  const BasicCue(this.id, this.atMs, this.durationMs, this.from, this.to, this.pulse);
  List<num> toJson() => [id, atMs, durationMs, from, to, pulse];
  static BasicCue? parse(dynamic value) {
    if (value is! List || value.length != 6 ||
        value.any((v) => v is! num || !v.isFinite)) {
      return null;
    }
    final n = value.cast<num>();
    if (n[0] < 0 || n[1] < 0 || n[2] < 0 || n[2] > 2000 ||
        n.skip(3).any((v) => v < 0 || v > 1)) {
      return null;
    }
    return BasicCue(n[0].toInt(), n[1].toInt(), n[2].toInt(),
        n[3].toDouble(), n[4].toDouble(), n[5].toDouble());
  }
}

class BasicFrame {
  final double mix, pulse;
  const BasicFrame(this.mix, this.pulse);
}

/// Evidence-first cadence, shared by solo, host dashboard and group display.
/// Motivated by the held-note / weak-audio bursts reported in 1.4.9.
/// No timers, Flutter, wall clock or locally invented follower beats.
class BasicShow {
  bool enabled = false;
  int targetMs = 900, calmMs = 1800, minGapMs = 600, leadMs = 120;
  final List<BasicCue> _cues = [];
  int _nextId = 0, _lastBeat = -1, _lastSwap = -10000;
  int _weak = 0, _strong = 0, _lastOnset = -10000, _lastInput = -1;
  double _previousOsf = 0, _centroid = 0.5, _mix = 0;
  bool _calm = false;
  int revision = 0;
  int validUntilMs = 0;
  List<BasicCue> get cues => List.unmodifiable(_cues);

  Map<String, num> get effectiveConfig => {
    'basic_show_enabled': enabled ? 1 : 0,
    'basic_target_ms': targetMs, 'basic_calm_ms': calmMs,
    'basic_min_gap_ms': minGapMs, 'basic_lead_ms': leadMs,
  };

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    int read(String k, int fallback, int lo, int hi) {
      final v = cfg[k];
      return v is num && v.isFinite ? v.round().clamp(lo, hi) : fallback;
    }
    final was = enabled;
    enabled = read('basic_show_enabled', enabled ? 1 : 0, 0, 1) == 1;
    targetMs = read('basic_target_ms', targetMs, 600, 2400);
    calmMs = read('basic_calm_ms', calmMs, 1200, 4000);
    minGapMs = read('basic_min_gap_ms', minGapMs, 600, 1500);
    leadMs = read('basic_lead_ms', leadMs, 80, 300);
    if (was != enabled) reset();
  }

  void observe(AnalyzedAudio a, int nowMs, {int captureAgeMs = 0}) {
    if (!enabled || nowMs <= _lastInput) return;
    final dt = _lastInput < 0 ? 0 : nowMs - _lastInput;
    _lastInput = nowMs;
    final silent = a.gatingMask < 0.15 || a.raw.rms <= 0 || a.pluginFrozen;
    final threshold = max(0.015, a.onsetThreshold);
    final onset = !silent && a.gatedOsf >= threshold &&
        _previousOsf < threshold && nowMs - _lastOnset >= 120;
    _previousOsf = a.gatedOsf;
    if (onset) _lastOnset = nowMs;
    final beatMs = a.bpm > 0 ? 60000 / a.bpm : 0.0;
    final trusted = !silent && beatMs > 0 &&
        a.beatClockState != BeatConfidence.searching && a.liveConf >= 0.12;
    // A bounded lease distinguishes continuing music from a stopped source.
    validUntilMs = nowMs + (trusted ? min(2000, 2 * beatMs).round() : 1000);
    _cues.removeWhere((c) => c.atMs + max(c.durationMs, 600) < nowMs - 2000);
    if (silent) return;

    if (trusted && a.beatSerial != _lastBeat) {
      _lastBeat = a.beatSerial;
      final corroborated = nowMs - _lastOnset <= beatMs * 1.25;
      if (corroborated) { _strong++; _weak = 0; }
      else { _weak++; _strong = 0; }
      if (_weak >= 2) _calm = true;
      if (_strong >= 4) _calm = false;
      final calm = _calm || a.musicalSection == MusicalSection.breakSection;
      final desired = calm ? calmMs : targetMs;
      final stride = [1, 2, 4].reduce((x, y) =>
          (x * beatMs - desired).abs() <= (y * beatMs - desired).abs() ? x : y);
      var next = nowMs + a.msToNextBeat.round() - captureAgeMs.clamp(0, 500);
      while (next < nowMs + leadMs) { next += beatMs.round().clamp(1, 2000); }
      // Do not let a coasting oscillator manufacture evidence indefinitely.
      final recent = nowMs - _lastOnset <= min(2000, 2 * beatMs);
      if (recent && a.beatSerial % stride == 0 && next - _lastSwap >= minGapMs) {
        _append(next, calm ? 350 : 80, true, corroborated ? 0.18 : 0.06);
      } else if (corroborated && next - _lastSwap >= 200) {
        _append(next, 0, false, 0.10);
      }
    } else if (!trusted && onset &&
        (a.spectralCentroid - _centroid).abs() > 0.035 &&
        nowMs + leadMs - _lastSwap >= 1500) {
      _append(nowMs + leadMs, 900, true, 0.04);
    }
    // Smooth only the visual background; never use this as tempo evidence.
    _centroid += (a.spectralCentroid - _centroid) * (1 - exp(-dt / 800));
  }

  void _append(int at, int duration, bool swap, double pulse) {
    // Already-announced events own their deadline. No rephasing or catch-up.
    if (_cues.isNotEmpty && at <= _cues.last.atMs + 80) return;
    final to = swap ? 1.0 - _mix : _mix;
    _cues.add(BasicCue(_nextId++, at, duration, _mix, to, pulse));
    if (swap) _lastSwap = at;
    _mix = to;
    revision++;
    if (_cues.length > 12) _cues.removeAt(0);
  }

  BasicFrame frame(int hostMs) {
    var mix = _cues.isEmpty ? _mix : _cues.first.from;
    var pulse = 0.0;
    for (final c in _cues) {
      if (c.atMs > hostMs || c.atMs > validUntilMs) break;
      final age = hostMs - c.atMs;
      final t = c.durationMs == 0 ? 1.0 : (age / c.durationMs).clamp(0.0, 1.0);
      mix = c.from + (c.to - c.from) * t;
      pulse = max(pulse, c.pulse * exp(-age / 160));
    }
    // Very small breathing while music is present, also on held tones.
    if (hostMs <= validUntilMs) pulse += 0.015 * (1 + sin(hostMs / 700));
    return BasicFrame(mix, pulse.clamp(0.0, 0.25));
  }

  bool install({required int revision, required int validUntilMs,
      required List<BasicCue> cues}) {
    if (revision < this.revision || cues.length > 12) return false;
    for (var i = 1; i < cues.length; i++) {
      if (cues[i].id <= cues[i - 1].id || cues[i].atMs <= cues[i - 1].atMs) return false;
    }
    this.revision = revision;
    this.validUntilMs = validUntilMs;
    _cues..clear()..addAll(cues);
    return true;
  }

  void reset() {
    _cues.clear(); _nextId = 0; _lastBeat = -1; _lastSwap = -10000;
    _weak = 0; _strong = 0; _lastOnset = -10000; _lastInput = -1;
    _previousOsf = 0; _centroid = 0.5; _mix = 0; _calm = false;
    revision = 0; validUntilMs = 0;
  }
}

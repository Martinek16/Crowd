import 'pulse_periodicity.dart';

/// CONFIDENT PULSE or NO PULSE (SPEC R1), from what is heard — `calm_enabled`,
/// 2026-09-30. Dark: off by default.
///
/// Owner: "a steady beat works; the moment the beat ends and only singing,
/// guitar or piano is left, the show must calm down onto the tempo at once".
/// Every no_pulse corpus track failed the calm gate: BarCadence keeps its
/// stride on the coasting flywheel, bl_heard swaps on every sung or played note,
/// and the watchdog / wake / textural paths fire on top (eval 2026-09-30,
/// 27 tracks: 26 FAIL, calm violations 20–131 per no_pulse track).
///
/// WHAT DECIDES. The periodicity of broadband attacks: per frame, how many of
/// the six bands rose by more than [rise] at once — counted only from two up (a
/// kick, a snare, a hat or a strum lifts several; a sung or played note lifts
/// one, which counts as nothing) — fed through
/// [PulsePeriodicity] over the last [windowMs]. Offline over the corpus that
/// measure separates the reference's pulse / no_pulse labels with AUC 0.993
/// (native OSF alone: 0.980); the reference labels come from HPSS percussive
/// energy, so this is the causal twin of the rule the reference is built on.
///
/// STATE. Into NO PULSE when the clarity stays below [lo] for [holdMs]. Back to
/// PULSE when it reaches [hi] on two measures in a row — or at once, when the
/// last four broadband attacks are evenly spaced at a pulse-like rate: the beat
/// is back and the owner wants the show back with it, not after a 3 s window
/// has refilled.
///
/// Pure Dart, injected time.
class PulseState {
  bool enabled = false;
  double lo = 0.35;
  double hi = 0.60;
  double holdMs = 500;
  double windowMs = 3000;
  double rise = 0.15;
  double fastTol = 0.08;
  int broadBands = 2;
  int fastBeats = 3;

  /// No fast return this soon after the clarity called NO PULSE: the attacks
  /// that briefly lined up are the ones the window just outvoted.
  double fastRefractoryMs = 1500;

  /// Shortest mean attack spacing that counts as a pulse (an eighth at
  /// ~150 BPM is 200 ms).
  double fastMinMs = 200;

  /// `calm_fast_bass` (dark-launched, default false): whether fast return
  /// attacks require low-end (bands 0 or 1) rise so guitar strums without kicks
  /// cannot trigger fast return.
  bool fastRequireBass = false;

  /// `calm_require_bass` (dark-launched, default false): whether all broadband
  /// attacks feeding [PulsePeriodicity] require low-end (bands 0 or 1) rise so
  /// strumming steel-string acoustic guitars without kicks stays in NO PULSE.
  bool requireBass = false;
  double _calmSinceMs = -1e9;
  double _nowMs = 0;

  /// Start in NO PULSE (`calm_start`): nothing is known yet, so nothing is
  /// swapped on — the first three on-beat attacks bring the show in (fast
  /// return, ~1.5 beats), a talk or a piano intro never does.
  bool startCalm = true;

  static const double _measureEveryMs = 250;

  final PulsePeriodicity _p = PulsePeriodicity(600); // 6 s max window
  List<double>? _prev;
  bool _pulse = false;
  double _clarity = 1;
  double _belowMs = 0;
  int _aboveN = 0;
  double _nextMeasureMs = -1;
  double _lastMeasureMs = -1;
  final List<double> _attacks = [];
  int _entries = 0;
  int _exits = 0;
  bool _changed = false;
  String _why = '';

  /// What made the last change: `clarity`, `fast` or `start`.
  String get why => _why;

  /// True unless the module is on and hears no pulse.
  bool get pulse => !enabled || _pulse;
  bool get calm => enabled && !_pulse;
  double get clarity => _clarity;
  int get calmEntries => _entries;
  int get calmExits => _exits;

  /// True once after every state change (for telemetry / a grid snap).
  bool takeChanged() {
    final c = _changed;
    _changed = false;
    return c;
  }

  void onFrame({
    required double nowMs,
    required List<double> bands,
    required double bpm,
  }) {
    if (!enabled) return;
    _nowMs = nowMs;
    var n = 0;
    var bassRise = false;
    var low0Rise = false;
    var low1Rise = false;
    final prev = _prev;
    if (prev != null && prev.length == bands.length) {
      for (var i = 0; i < bands.length; i++) {
        if (bands[i] - prev[i] > rise) {
          n++;
          if (i <= 1) bassRise = true;
          if (i == 0) low0Rise = true;
          if (i == 1) low1Rise = true;
        }
      }
    }
    _prev = List<double>.of(bands);
    // A rise in a single band is a note, not an attack: it adds nothing, so a
    // melody alone leaves the signal flat instead of randomly periodic.
    // A 2-band rise only counts as a percussive attack if it is a sub-bass + bass
    // kick (bands 0 and 1 both rising); mid/high rises without a 2-band low kick
    // need >= 3 bands so piano/vocal notes straddling two adjacent FFT bins
    // (e.g. bands 1 & 2) do not trigger pulse.
    // When requireBass is enabled, broadband attacks always require low-end rise.
    final kick2Band = low0Rise && low1Rise;
    final effBroadBands = kick2Band ? broadBands : (broadBands < 3 ? 3 : broadBands);
    final isAttack = n >= effBroadBands && (!requireBass || bassRise);
    _p.onFrame(nowMs: nowMs, osf: isAttack && bands.isNotEmpty ? n / bands.length : 0);

    if (isAttack && (!fastRequireBass || bassRise)) {
      _attacks.add(nowMs);
      while (_attacks.isNotEmpty && nowMs - _attacks.first > 4000) {
        _attacks.removeAt(0);
      }
      if (!_pulse && nowMs - _calmSinceMs >= fastRefractoryMs && _fastReturn(bpm)) {
        _set(true, 'fast');
      }
    }

    if (_nextMeasureMs < 0) _nextMeasureMs = nowMs + _measureEveryMs;
    if (nowMs < _nextMeasureMs) return;
    final dt = _lastMeasureMs < 0 ? _measureEveryMs : nowMs - _lastMeasureMs;
    _lastMeasureMs = nowMs;
    _nextMeasureMs = nowMs + _measureEveryMs;
    final want = (windowMs / PulsePeriodicity.stepMs).round();
    if (_p.filled < want) return; // no verdict before the window is full
    _clarity = _p.measure(want).$1;
    if (_pulse) {
      _belowMs = _clarity < lo ? _belowMs + dt : 0;
      if (_belowMs >= holdMs) _set(false, 'clarity');
    } else {
      // Two measures in a row (500 ms): one lucky window of notes is not a beat.
      _aboveN = _clarity >= hi ? _aboveN + 1 : 0;
      if (_aboveN >= 2) _set(true, 'clarity');
    }
  }

  /// The last [fastBeats] + 1 attacks, evenly spaced (every gap within
  /// ±[fastTol] of their mean) at a pulse-like rate ([fastMinMs]–1000 ms). Needs no
  /// tempo: at the start and after a break the app's tempo is not to be
  /// trusted, the drums' own spacing is. Kick on the beat, kick on the eighth,
  /// a hat on every eighth — all even, down to [fastMinMs]. Syllables of speech rarely line up four
  /// in a row; single-band notes are not attacks at all.
  bool _fastReturn(double bpm) {
    final need = fastBeats + 1;
    if (_attacks.length < need) return false;
    final a = _attacks.sublist(_attacks.length - need);
    final gaps = [for (var i = 1; i < a.length; i++) a[i] - a[i - 1]];
    final mean = gaps.reduce((x, y) => x + y) / gaps.length;
    if (mean < fastMinMs || mean > 1000) return false;
    for (final g in gaps) {
      if ((g - mean).abs() > fastTol * mean) return false;
    }
    return true;
  }

  void _set(bool pulse, String why) {
    if (pulse == _pulse) return;
    _why = why;
    _pulse = pulse;
    _belowMs = 0;
    _aboveN = 0;
    if (!pulse && why == 'clarity') _calmSinceMs = _nowMs;
    _changed = true;
    if (pulse) {
      _exits++;
    } else {
      _entries++;
    }
  }

  void reset() {
    _prev = null;
    _pulse = !startCalm;
    _clarity = 1;
    _belowMs = 0;
    _nextMeasureMs = -1;
    _lastMeasureMs = -1;
    _attacks.clear();
    _changed = false;
    _calmSinceMs = -1e9;
  }

  /// Remote keys `calm_*`, each clamped.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? d(String k) => (cfg[k] as num?)?.toDouble();
    final sc = d('calm_start');
    if (sc != null) startCalm = sc >= 0.5;
    final en = d('calm_enabled');
    if (en != null) {
      final on = en >= 0.5;
      if (on != enabled) reset();
      enabled = on;
    }
    lo = (d('calm_lo') ?? lo).clamp(0.05, 0.9);
    hi = (d('calm_hi') ?? hi).clamp(lo, 0.95);
    holdMs = (d('calm_hold_ms') ?? holdMs).clamp(0.0, 10000.0);
    windowMs = (d('calm_window_ms') ?? windowMs).clamp(1500.0, 6000.0);
    rise = (d('calm_rise') ?? rise).clamp(0.02, 0.6);
    fastTol = (d('calm_fast_tol') ?? fastTol).clamp(0.02, 0.3);
    broadBands = (d('calm_broad_bands') ?? broadBands.toDouble()).clamp(2.0, 6.0).round();
    fastBeats = (d('calm_fast_beats') ?? fastBeats.toDouble()).clamp(2.0, 4.0).round();
    fastRefractoryMs = (d('calm_fast_refractory_ms') ?? fastRefractoryMs).clamp(0.0, 10000.0);
    fastMinMs = (d('calm_fast_min_ms') ?? fastMinMs).clamp(120.0, 600.0);
    final fb = d('calm_fast_bass');
    if (fb != null) fastRequireBass = fb >= 0.5;
    final rb = d('calm_require_bass');
    if (rb != null) requireBass = rb >= 0.5;
  }
}

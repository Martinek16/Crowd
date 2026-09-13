/// §4.3's attack rule, and the module that owns it.
///
/// Until now nothing did. `GridInput.attackDetected` was documented as "all
/// four clauses already applied by the analyser", and the analyser applied
/// none of them — the trace mapping stood in a threshold crossing and said so
/// in a comment. This is the owner.
///
/// ```
/// attack(t) ⟺  osf[t] >= 0.25                          ← absolute floor, first
///          ∧  osf[t] is a local maximum over ±3 frames
///          ∧  osf[t] > 1.6 × median(osf[t−5..t−1])
///          ∧  ∃ k ∈ {1,2,3} : osf[t+k] < 0.5 × osf[t]
/// ```
///
/// **The absolute floor is first because it is cheapest and removes the most.**
/// Without it every clause is relative, and when `median(before) ≈ 0` the
/// `> 1.6 ×` test passes anything. Measured with
/// `tool/measure_attack_robustness.dart`: a clean 128 BPM click in a dry room
/// produced **2.60 false attacks/s** without the floor and 0.00 with it, and
/// one club kick produced 17 detections across 832 ms without it and 1 with it.
/// The worst case is CLEAN audio, which is the opposite of the intuition and
/// the reason this would have been found late in the field.
///
/// **No rise requirement.** An earlier version asked for a rise over ≥ 2
/// frames, on the theory that rise speed separates a transient from a sustained
/// tone. It does not: a dry, close-miked drum rises inside one 10.67 ms frame,
/// so the rule would reject a sharp percussion hit. What separates it is the
/// DECAY that follows — the last clause.
///
/// **Why Dart and not Kotlin, where the OSF is computed.** The fourth clause
/// needs three frames of FUTURE, so an attack is only ever confirmed ~32 ms
/// late. Deciding it natively would put that delay on every feature emission
/// for a rule one consumer needs, and there is no Kotlin test harness in this
/// project, which CLAUDE.md rule 8 requires for new DSP work. Here the delay
/// costs nothing: the event carries the ORIGINAL timestamp, and 32 ms sits
/// inside the `leadUs` budget of §10.1.
///
/// Input is one scalar — the mel-weighted OSF as the native pipeline produced
/// it, before the venue gate and before device normalisation. The density guard
/// and the isolation rule are NOT here: they are state-machine rules and live
/// in `GridEngine` (§4.3, "this is not a patch for the detector").
///
/// Dark-launched: `atk_enabled = 1` turns it on.
library;

/// One confirmed attack, timestamped when it HAPPENED.
class AttackEvent {
  const AttackEvent({required this.tUs, required this.strength});

  /// The frame the attack was on, not the frame it was confirmed on.
  final int tUs;

  /// The OSF value at [tUs], 0–1.
  final double strength;
}

class AttackDetector {
  bool _enabled = false;

  /// §4.3 clause 1. The one number the measurements are about.
  static const double kDefaultFloor = 0.25;

  /// §4.3 clause 3.
  static const double kDefaultMedianMult = 1.6;

  /// §4.3 clause 4.
  static const double kDefaultDecayFrac = 0.5;

  double _floor = kDefaultFloor;
  double _medianMult = kDefaultMedianMult;
  double _decayFrac = kDefaultDecayFrac;

  /// Frames either side for the local-maximum test, and frames of lookahead
  /// for the decay test. Structural, not configurable: changing it changes how
  /// late an attack can be confirmed, which is a latency-budget decision (§10.1)
  /// and not a threshold.
  static const int _halfWindow = 3;

  /// How many frames behind the newest one the confirmed attack sits.
  ///
  /// Public because a caller that feeds the grid has to delay its own input
  /// stream by exactly this much, or every attack lands a frame late and the
  /// two drift apart the moment either number changes.
  static const int lookaheadFrames = _halfWindow;

  /// Frames of history for the median. Structural for the same reason.
  static const int _medianFrames = 5;

  /// Candidate sits here; [_medianFrames] before it, [_halfWindow] after.
  static const int _candidate = _medianFrames;
  static const int _bufferFrames = _medianFrames + _halfWindow + 1;

  final List<double> _osf = <double>[];
  final List<int> _tUs = <int>[];

  bool get enabled => _enabled;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['atk_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
    _floor = ((cfg['atk_floor'] as num?)?.toDouble() ?? _floor).clamp(0.0, 1.0);
    _medianMult =
        ((cfg['atk_median_mult'] as num?)?.toDouble() ?? _medianMult)
            .clamp(1.0, 5.0);
    _decayFrac = ((cfg['atk_decay_frac'] as num?)?.toDouble() ?? _decayFrac)
        .clamp(0.1, 1.0);
  }

  /// Feed one frame. Returns the attack CONFIRMED by this frame — which
  /// happened [_halfWindow] frames ago — or null.
  ///
  /// Returning the old timestamp rather than `tUs` is the whole point: the
  /// epoch an attack mints is anchored where the sound was, not where the
  /// evidence finished arriving.
  AttackEvent? ingest({required int tUs, required double osf}) {
    if (!_enabled) return null;

    _osf.add(osf);
    _tUs.add(tUs);
    if (_osf.length > _bufferFrames) {
      _osf.removeAt(0);
      _tUs.removeAt(0);
    }
    if (_osf.length < _bufferFrames) return null;

    final v = _osf[_candidate];

    // 1. Absolute floor. First, and it removes the most.
    if (v < _floor) return null;

    // 2. Local maximum over ±_halfWindow. Ties are broken towards the EARLIER
    //    frame — strictly greater going back, greater-or-equal going forward —
    //    so a flat top fires once, on the frame the sound arrived, not on the
    //    frame it finished being loud. An attack is where the sound starts.
    for (var i = _candidate - _halfWindow; i < _candidate; i++) {
      if (_osf[i] >= v) return null;
    }
    for (var i = _candidate + 1; i <= _candidate + _halfWindow; i++) {
      if (_osf[i] > v) return null;
    }

    // 3. Above the recent median by a clear margin.
    final before = _osf.sublist(0, _medianFrames)..sort();
    final median = before[before.length ~/ 2];
    if (v <= median * _medianMult) return null;

    // 4. A decay follows. This is what separates a transient from the onset of
    //    a sustained note, and it is why the detector needs a future.
    var decayed = false;
    for (var i = _candidate + 1; i <= _candidate + _halfWindow; i++) {
      if (_osf[i] < v * _decayFrac) {
        decayed = true;
        break;
      }
    }
    if (!decayed) return null;

    return AttackEvent(tUs: _tUs[_candidate], strength: v);
  }

  void reset() {
    _osf.clear();
    _tUs.clear();
  }
}

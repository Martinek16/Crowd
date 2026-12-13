/// Hands the published tempo to the native bank when the two sit on a
/// harmonic ratio (`bank_veto`, 2026-09-27). Dark: off by default.
///
/// Field 63f72239 (+85, nb_v2 on), 80–160 s of Levels (128): the v2 bank and
/// the PLL said 128.0 steadily, the published tempo said 191.8 — BEX held 2×
/// the Dart IOI's 96 (= 3/4 of 128), `bk_r32` = 1.0 for 8 windows. Neither
/// the dwell guard nor `bex_oct_release` (octaves only) could let go.
///
/// Rule: when the bank has held one tempo (±1.5 %) for [stableMs], its
/// confidence is at least [minConf], and published / bank is 2, ½, 3:2, 2:3,
/// 4:3 or 3:4 (±4 %) — the published value takes the bank's. Stability, not
/// confidence, is the main gate: on 63f72239 the bank was right at a
/// bank_conf of 0.10–0.16, the same range it shows when wandering, so a
/// confidence threshold alone could not tell the two apart. [minConf] stays
/// configurable until field data says which value is reliable.
///
/// Pure Dart, injected time.
class BankVeto {
  bool enabled = false;

  /// `nb_v2` is on: only the v2 bank is trusted (the 5-BPM bank sat on 85
  /// for 128 in 2def916a). Read from the same config row.
  bool bankV2 = false;
  double minConf = 0.0;
  double stableMs = 8000;

  /// `bank_veto_cooldown_ms` (issue-71): conflict-triggered backoff (ms) when
  /// [TempoConsensus] overrides a recent veto within 200 ms, breaking 25 Hz
  /// `BankVeto <-> TempoConsensus` ping-pong without touching normal pull-downs.
  /// Default 0 (OFF).
  double cooldownMs = 0.0;

  /// `bank_veto_override_ms` (issue-124, dark): how long after a veto a
  /// [TempoConsensus] override still counts as overriding it. Legacy 200 ms
  /// (the default, bit-exact): a veto is only ever overridden in the frame
  /// it fires, but [TempoConsensus] confirms a new pair only after
  /// `tc_fast_ms` / `tc_agree_ms` (1-4 s live) — so when the veto lands
  /// while the consensus is unconfirmed, its later override is never seen
  /// as one, the cooldown never starts, and the two trade the published
  /// tempo (82 <-> 168 at ~84 BPM, iPhone 5b10ff3b on 158: 47-97 jumps/h).
  /// Above 200 the override must replace the vetoed tempo (the published
  /// value it overrides is the veto's, ±4 %) with another one (> 4 % off),
  /// so a consensus that agrees with the veto, or one that moves an
  /// unrelated tempo seconds later (a new song), never blocks it.
  double overrideWindowMs = 200.0;

  /// `bank_veto_oct` (issue-19): accept ×2 / ½ only, never 3:2 / 2:3 / 4:3 /
  /// 3:4 — every loss of the full veto on phone clips was a non-octave
  /// adoption of a bank alias (edm_detection crowd 3:4, strum far 3:2,
  /// songwriter far 4:3), every win an octave (Entertainer, ballad: BEX on the
  /// eighths). Paired phone replay, tempo ±4 % on real devreal_P tracks
  /// 42.8 → 56.2 (full veto 55.8), every full-veto loser back at base; corpus
  /// 63.24 → 64.30 with no track below −2 (full veto: straight −7.5).
  bool octaveOnly = false;

  /// `bank_veto_down` (issue-19, on its own or with `bank_veto_oct`): accept ×2
  /// only — never the full ratio set, whatever `bank_veto_oct` says. The
  /// bank may pull the published tempo DOWN an octave, never up. On the
  /// 66 loud-room base_n traces (2026-10-05) every gain of the octave veto was
  /// a pull down (Entertainer 184 → 92, +15…+19) and every loss a push up in
  /// a far / crowd cell, where the bank sat on ×2 of a right published tempo
  /// (songwriter 66.7 → 133: −14.2 / −10.0, strum far −22.7).
  bool downOnly = false;

  static const double _stableTol = 0.015;
  static const double _ratioTol = 0.04;
  static const List<double> _ratios = [2, 0.5, 1.5, 2 / 3, 4 / 3, 0.75];
  static const List<double> _octaves = [2, 0.5];
  static const List<double> _down = [2];

  double _ref = 0;
  double _sinceMs = -1;
  double _lastVetoMs = -1;
  double _lastVetoBpm = 0;
  int _backoffs = 0;
  double _backoffUntilMs = -1;
  int _vetoes = 0;

  /// How many times the published tempo was handed to the bank.
  int get vetoes => _vetoes;

  /// How many times an override started the cooldown.
  int get backoffs => _backoffs;

  void reset() {
    _ref = 0;
    _sinceMs = -1;
    _lastVetoMs = -1;
    _lastVetoBpm = 0;
    _backoffUntilMs = -1;
  }

  /// Record that a downstream authority (`TempoConsensus`) overrode the veto.
  /// When [cooldownMs] > 0 and this veto fired within 200 ms, back off for
  /// [cooldownMs] instead of strobing frame-by-frame.
  /// [agreedBpm] is the tempo the consensus published, [overriddenBpm] the
  /// one it replaced (both in the published domain); only read when
  /// [overrideWindowMs] is above the legacy 200 ms.
  void notifyOverridden(
    double nowMs, {
    double agreedBpm = 0,
    double overriddenBpm = 0,
  }) {
    if (!(cooldownMs > 0) || _lastVetoMs < 0 || nowMs < _lastVetoMs) return;
    final dt = nowMs - _lastVetoMs;
    if (overrideWindowMs <= 200.0) {
      if (dt > 200.0) return;
    } else {
      if (dt > overrideWindowMs) return;
      if (!(_lastVetoBpm > 0) || !(agreedBpm > 0) || !(overriddenBpm > 0)) {
        return;
      }
      // Not the veto's tempo that was overridden: no conflict with the veto.
      if ((overriddenBpm / _lastVetoBpm - 1).abs() > _ratioTol) return;
      // An "override" that keeps the vetoed tempo is no conflict either.
      if ((agreedBpm / _lastVetoBpm - 1).abs() <= _ratioTol) return;
      // One cooldown per veto: a consensus that keeps overriding every frame
      // must not push the end of the cooldown forward forever.
      if (_backoffUntilMs >= 0 && nowMs < _backoffUntilMs) return;
    }
    _backoffUntilMs = nowMs + cooldownMs;
    _sinceMs = nowMs;
    _backoffs++;
  }

  /// Feed one frame. Returns the bank tempo to publish, or null.
  double? onFrame({
    required double nowMs,
    required double publishedBpm,
    required double bankBpm,
    required double bankConf,
  }) {
    if (!(bankBpm > 0)) {
      reset();
      return null;
    }
    if (_ref > 0 && (bankBpm / _ref - 1).abs() <= _stableTol) {
      // still the same tempo
    } else {
      _ref = bankBpm;
      _sinceMs = nowMs;
    }
    if (!enabled || !bankV2 || !(publishedBpm > 0)) return null;
    if (cooldownMs > 0 && _backoffUntilMs >= 0 && nowMs < _backoffUntilMs) {
      return null;
    }
    if (nowMs - _sinceMs < stableMs || bankConf < minConf) return null;
    final r = publishedBpm / bankBpm;
    final ratios = downOnly ? _down : (octaveOnly ? _octaves : _ratios);
    final harmonic = ratios.any((m) => (r / m - 1).abs() <= _ratioTol);
    if (!harmonic) return null;
    _lastVetoMs = nowMs;
    _lastVetoBpm = _ref;
    _vetoes++;
    return _ref;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bank_veto'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final v2 = (cfg['nb_v2'] as num?)?.toDouble();
    if (v2 != null) bankV2 = v2 >= 0.5;
    final c = (cfg['bank_veto_min_conf'] as num?)?.toDouble();
    if (c != null) minConf = c.clamp(0.0, 1.0);
    final o = (cfg['bank_veto_oct'] as num?)?.toDouble();
    if (o != null) octaveOnly = o >= 0.5;
    final d = (cfg['bank_veto_down'] as num?)?.toDouble();
    if (d != null) downOnly = d >= 0.5;
    final s = (cfg['bank_veto_stable_ms'] as num?)?.toDouble();
    if (s != null) stableMs = s.clamp(2000.0, 30000.0);
    final cd = (cfg['bank_veto_cooldown_ms'] as num?)?.toDouble();
    if (cd != null) cooldownMs = cd.clamp(0.0, 60000.0);
    final ow = (cfg['bank_veto_override_ms'] as num?)?.toDouble();
    if (ow != null && ow.isFinite) overrideWindowMs = ow.clamp(200.0, 20000.0);
  }
}

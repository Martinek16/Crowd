/// Learns WHICH beat of a repeating group carries the main drum, so the colour
/// can change on that beat instead of on an arithmetic subdivision of the
/// tempo.
///
/// ## Why this exists
///
/// The colour cadence has, until now, contained no music at all. With
/// `cm_target_ms` set it is one line:
///
///     stride = round(cm_target_ms / beatMs).clamp(1, 4)
///
/// — a function of tempo and nothing else. The consequence is measurable.
/// Session `0d5a1cae` (2026-09-12, 8 min, 506 beats, rock material):
///
///   * `sdb` = 2, `sob` = 351 — **0.6 %** of colour swaps landed on the
///     downbeat. The bar position of a swap was effectively random.
///   * `sphase` = [26, 27, 23, 19, 13, 46, 143, 56] — 70 % of swaps sat in
///     buckets 5–7, i.e. just before a beat edge. The *phase* was fine; the
///     fire lead works. What was wrong was WHICH beat got the colour.
///
/// The owner's description of the target behaviour: "bi moral menjati na vsak
/// tretji beat, ki se sliši glavni boben — ker je glavni, in potem dva udarca
/// in potem to". That is an ACCENT PERIOD, not a tempo. Two beats can share a
/// tempo and differ completely in whether the kick is on them.
///
/// ## Why [BeatClock]'s existing accent memory cannot answer it
///
/// `BeatClock._beatAccent` already keeps a per-slot EMA of sub-bass accent, but
/// the number of slots is `_beatsPerBar`, hard-wired to 4 and only ever changed
/// by the `ms_beats_per_bar` config key — never measured. A pattern that
/// repeats every 3 beats therefore cannot be represented at all: the rotation
/// just spins. And the result is used only to relabel "beat 0"; it never
/// reaches the colour decision.
///
/// ## Mechanism
///
/// For each candidate cycle length N the module keeps one accent EMA per slot
/// `beatIndex % N`, and scores N by CONTRAST — the loudest slot against the
/// mean of all slots. A cycle that matches the music concentrates the kick in
/// one slot and scores high; a wrong N smears it across slots and scores ~1.
///
/// Worked example, kick + two weaker hits (accents 1.0, 0.3, 0.3 repeating):
///
///     N=2 → slots average out to (0.53, 0.53)      contrast 1.00  (no)
///     N=3 → slots (1.00, 0.30, 0.30)               contrast 1.88  (yes)
///     N=4 → the kick lands in a different slot each bar, smeared  (no)
///     N=6 → (1.0, .3, .3, 1.0, .3, .3)             contrast 1.88  (tie with 3)
///
/// Ties and near-ties go to the SMALLEST cycle: 6 is 3 stated twice, and the
/// shorter description is the one the ear hears. A longer cycle must beat the
/// incumbent by [switchMargin] to take over.
///
/// ## Why this is predictive rather than reactive
///
/// Once (cycle, slot) is known, the time of the next accent is known: it is the
/// next beat whose index is congruent to `slot` mod `cycle`. The existing grid
/// already predicts beat times, and the existing fire lead already fires before
/// them — so the colour lands ON the accent rather than after it, without
/// waiting to hear the drum. Learning the pattern is what buys the lookahead;
/// no single note is ever predicted.
///
/// ## Sign conventions and vocabulary
///
///   * `accent`  — the per-beat kick evidence (sub-bass/bass), same signal
///     `BeatClock` feeds its downbeat anchor. Higher = more kick.
///   * `cycle`   — beats per accent group. 0 means "no verdict".
///   * `slot`    — index within the cycle that carries the accent.
///   * `phase`   — `(beatIndex - slot) mod cycle` for the beat just observed.
///     **0 = this beat IS the accent.**
///   * `contrast` — loudest slot ÷ mean slot. 1.0 = flat = no pattern.
///
/// ## What it deliberately does NOT do
///
/// It never claims a verdict on flat material. When the contrast collapses —
/// pads, sustained vocals, ambient, anything without a drum — [cycle] returns 0
/// and the caller keeps its tempo-derived stride. The module answers "which
/// beat", never "is there a beat"; tempo and lock remain [BeatClock]'s job.
///
/// Dark launch: [enabled] is false, [cycle] is then always 0 and every caller
/// is bit-exact unchanged.
library;

import 'dart:math';
import 'dart:typed_data';

/// Candidate cycle lengths, ascending. 2 and 4 cover common 4/4 backbeat and
/// bar-length patterns, 3 covers the three-beat groups the owner described (and
/// 3/4 material), 6 exists only so a 3-cycle with alternating strength is not
/// forced to look like noise — it resolves to 3 by the smallest-cycle rule
/// unless it genuinely differs. Longer cycles are excluded on purpose: at 120
/// BPM an 8-beat cycle is 4 s of one colour, which the watchdog would cut
/// anyway, and every extra candidate is another chance to over-fit.
const List<int> kAccentCycles = [2, 3, 4, 6];

/// Widest cycle in [kAccentCycles] — slot storage width.
const int _maxCycle = 6;

class AccentProfile {
  /// ap_enabled. Dark launch OFF: [cycle] stays 0 and callers are unchanged.
  bool enabled = false;

  /// ap_alpha. Per-slot accent EMA rate. 0.2 ≈ 5 observations of a slot to
  /// reach ~2/3 of a step, i.e. ~5 cycles — fast enough to follow a song
  /// change, slow enough that one missed kick does not move the verdict.
  double alpha = 0.20;

  /// ap_min_contrast. Loudest-slot-over-mean below which there is no pattern
  /// worth acting on. 1.0 is a perfectly flat profile; the worked example above
  /// scores 1.88. 1.45 sits between "one slot is clearly the kick" and the
  /// ~1.15 that random variation produces on flat material.
  double minContrast = 1.45;

  /// ap_switch_margin. A challenger cycle must beat the incumbent's contrast by
  /// this factor before it can take over. Without it, two cycles that describe
  /// the same music (3 and 6) trade places on noise.
  double switchMargin = 1.15;

  /// ap_hold_ms. How long the same (cycle, slot) must stay the winner before it
  /// is adopted. The same reasoning as `cm_stride_hold_ms`: a verdict that
  /// flips mid-song is worse than a slightly late one.
  double holdMs = 4000;

  /// ap_min_beats. Total beats observed before any verdict is possible. Each
  /// slot of the widest cycle needs several visits, so this is deliberately
  /// larger than the widest cycle.
  int minBeats = 24;

  /// ap_comparable. Score every candidate against ITS OWN chance level instead
  /// of against one fixed contrast for all of them. Dark: off leaves the shipped
  /// scoring untouched, bit for bit.
  ///
  /// **The defect.** `contrast` is `max(slot) / mean(slot)`, and that number is
  /// not comparable between candidates: a longer cycle has more slots, so it has
  /// more chances for one of them to come out high, and it wins on material with
  /// no pattern at all. Measured on patternless input, 6000 independent trials,
  /// the share of trials passing the gate:
  ///
  ///     cycle 2   0.2 %      cycle 4   1.5 %
  ///     cycle 3   0.7 %      cycle 6   3.1 %
  ///
  /// Fourteen times more often for six than for two, on noise. The field
  /// verdicts follow that order exactly, which is how the defect was found.
  ///
  /// **The correction.** The same beats, SHUFFLED, are what chance looks like
  /// for this material and this candidate. Scoring the observed contrast against
  /// the median shuffled contrast makes every candidate's chance level 1.0 by
  /// construction, whatever its slot count and whatever the accents are
  /// distributed like. Nothing is assumed about the noise: it is measured from
  /// the material itself, every time.
  ///
  /// `minContrast` keeps its key and changes meaning under this flag — from
  /// "the loudest slot is this many times the mean" to "this many times better
  /// than the same beats in a random order". That is why the flag is separate
  /// from `ap_enabled`: the two arms are not the same experiment.
  bool comparable = false;

  /// ap_max_slot_gap_ms. A beat arriving later than this after the previous one
  /// is a break in the sequence, not the next beat of the pattern — the beat
  /// index would otherwise carry a silent gap into the slot arithmetic and
  /// rotate the whole profile. Evidence is frozen (not cleared) across it.
  double maxSlotGapMs = 2500;

  // ── State ─────────────────────────────────────────────────────────────────

  /// Slot EMAs, one row per candidate cycle, `_maxCycle` wide.
  final List<Float64List> _slots =
      List.generate(kAccentCycles.length, (_) => Float64List(_maxCycle));

  /// Observation counts per slot — a slot never visited must not be treated as
  /// a silent one, or an unvisited slot would drag the mean down and invent
  /// contrast out of nothing.
  final List<Int32List> _seen =
      List.generate(kAccentCycles.length, (_) => Int32List(_maxCycle));

  /// Recent beat accents, for the shuffled comparison. Raw, not smoothed: the
  /// null has to be built from the same numbers the observation is built from,
  /// or it is a null for some other quantity.
  static const int _recentCap = 64;

  /// Shuffles per decision. Odd, so the median is an actual draw rather than an
  /// average of two. Enough to place the observation against chance; this is a
  /// gate, not a p-value anyone will quote.
  static const int _nullDraws = 31;

  final Float64List _recent = Float64List(_recentCap);
  int _recentN = 0;
  int _recentAt = 0;

  int _beatIndex = 0;
  int _beatsSeen = 0;
  double _lastBeatMs = -1;

  int _cycle = 0;
  int _slot = 0;
  double _contrast = 0.0;
  int _phase = -1;

  int _candCycle = 0;
  int _candSlot = 0;
  double _candSinceMs = -1;

  int _adoptions = 0;

  final Map<int, double> _candidateScores = {};

  /// Latest score before winner selection and dwell; 0 without enough evidence.
  double candidateScore(int n) => _candidateScores[n] ?? 0;

  /// The actual per-candidate gate, separately observable from winner selection.
  ///
  /// Under [comparable] there is NO THRESHOLD: a candidate passes when its
  /// contrast beats every one of the shuffled arrangements of the same beats.
  /// The chance of passing on patternless material is then exactly
  /// `1 / (draws + 1)` for every candidate, whatever its slot count — equal by
  /// construction rather than by a number chosen to make it so.
  ///
  /// This matters at BOTH ends, and the first version of the correction fixed
  /// only one. `max/mean` over n slots cannot exceed n, so a fixed threshold of
  /// 1.45 sits near the ceiling for a cycle of 2 (whose maximum is 2.0) and is
  /// trivial for a cycle of 6 (maximum 6.0). Correcting the chance level alone
  /// still left a gate that rejected a real backbeat while waving a six
  /// through — which a test caught.
  bool candidatePasses(int n) => enabled &&
      (comparable
          ? (_candidateBeatsChance[n] ?? false)
          : candidateScore(n) >= minContrast);

  final Map<int, bool> _candidateBeatsChance = {};

  // ── Outputs ───────────────────────────────────────────────────────────────

  /// Beats per accent group, or 0 when there is no verdict. 0 means the caller
  /// must fall back to its own cadence rule.
  int get cycle => enabled ? _cycle : 0;

  /// Slot within [cycle] that carries the accent. Meaningless while [cycle] is 0.
  int get slot => _slot;

  /// Loudest slot ÷ mean slot of the winning cycle. 1.0 = flat.
  double get contrast => _contrast;

  /// Position of the beat most recently passed to [onBeat] within the accent
  /// cycle: 0 = that beat IS the accent. -1 while there is no verdict.
  int get phase => (enabled && _cycle > 0) ? _phase : -1;

  /// True when the beat most recently passed to [onBeat] is the accent beat.
  bool get onAccent => phase == 0;

  /// Diagnostics: how many times a verdict has been adopted this session. A
  /// value that keeps climbing inside one song means the module is chasing
  /// noise and the hold/margin are too loose.
  int get adoptions => _adoptions;

  /// Diagnostics: beats observed since the last [reset].
  int get beatsSeen => _beatsSeen;

  // ── Input ─────────────────────────────────────────────────────────────────

  /// Feed exactly one CONFIRMED beat, with its kick evidence.
  ///
  /// [accent] is the same per-beat sub-bass/bass measure `BeatClock` feeds its
  /// downbeat anchor; negative or non-finite values are ignored rather than
  /// clamped, because a bad frame must not be recorded as "this slot is quiet".
  /// [nowMs] is injected — never read a clock inside the loop.
  void onBeat({required double accent, required double nowMs}) {
    if (!enabled) return;
    if (!accent.isFinite || accent < 0) return;

    // A long gap means beats were missed; advancing the index across it would
    // rotate every slot. Restart the index, keep the learned profile.
    if (_lastBeatMs >= 0 && nowMs - _lastBeatMs > maxSlotGapMs) {
      _beatIndex = 0;
      _candCycle = 0;
      _candSinceMs = -1;
    }
    _lastBeatMs = nowMs;

    for (var c = 0; c < kAccentCycles.length; c++) {
      final n = kAccentCycles[c];
      final i = _beatIndex % n;
      final row = _slots[c];
      final seen = _seen[c];
      row[i] = seen[i] == 0 ? accent : row[i] + alpha * (accent - row[i]);
      if (seen[i] < 1 << 20) seen[i]++;
    }

    _recent[_recentAt] = accent;
    _recentAt = (_recentAt + 1) % _recentCap;
    if (_recentN < _recentCap) _recentN++;

    _beatIndex++;
    if (_beatsSeen < 1 << 20) _beatsSeen++;

    _evaluate(nowMs);

    // Phase of the beat just recorded — its index was _beatIndex - 1.
    if (_cycle > 0) {
      final idx = (_beatIndex - 1) % _cycle;
      _phase = (idx - _slot + _cycle) % _cycle;
    } else {
      _phase = -1;
    }
  }

  /// `(contrast, loudest slot)` over the retained beats, grouped the way the
  /// beat index groups them. The same statistic the shuffles produce, so the
  /// two can be compared at all.
  (double, int)? _windowContrast(int n) {
    if (_recentN < n * 2) return null;
    final sums = Float64List(n);
    final counts = Int32List(n);
    for (var i = 0; i < _recentN; i++) {
      final v = _recent[(_recentAt - _recentN + i + _recentCap) % _recentCap];
      // The global index of this beat, so the slot labels do not rotate.
      final g = (_beatIndex - _recentN + i) % n;
      sums[g] += v;
      counts[g]++;
    }
    var total = 0.0;
    var max = -1.0;
    var maxAt = 0;
    for (var i = 0; i < n; i++) {
      if (counts[i] == 0) return null;
      final m = sums[i] / counts[i];
      total += m;
      if (m > max) {
        max = m;
        maxAt = i;
      }
    }
    final mean = total / n;
    if (mean <= 1e-9) return null;
    return (max / mean, maxAt);
  }

  /// What `max/mean` this candidate reaches on the SAME beats in a random
  /// order — every one of [_nullDraws] shuffles, ascending.
  ///
  /// Deterministic: seeded from the beat index, so a replay of a trace gives
  /// the same answer every time. A clock-seeded shuffle here would make the
  /// whole module untestable offline.
  Float64List _chanceDraws(int n) {
    if (_recentN < n * 2) return Float64List(0);
    final buf = Float64List(_recentN);
    for (var i = 0; i < _recentN; i++) {
      buf[i] = _recent[(_recentAt - _recentN + i + _recentCap) % _recentCap];
    }
    final rng = Random(0x5eed ^ (_beatIndex * 31 + n));
    final draws = Float64List(_nullDraws);
    final sums = Float64List(n);
    final counts = Int32List(n);
    for (var d = 0; d < _nullDraws; d++) {
      for (var i = buf.length - 1; i > 0; i--) {
        final j = rng.nextInt(i + 1);
        final t = buf[i];
        buf[i] = buf[j];
        buf[j] = t;
      }
      for (var i = 0; i < n; i++) {
        sums[i] = 0;
        counts[i] = 0;
      }
      for (var i = 0; i < buf.length; i++) {
        sums[i % n] += buf[i];
        counts[i % n]++;
      }
      var total = 0.0;
      var max = -1.0;
      for (var i = 0; i < n; i++) {
        final m = counts[i] == 0 ? 0.0 : sums[i] / counts[i];
        total += m;
        if (m > max) max = m;
      }
      final mean = total / n;
      draws[d] = mean <= 1e-9 ? 1.0 : max / mean;
    }
    draws.sort();
    return draws;
  }

  /// Pick the winning cycle and apply the hold timer.
  void _evaluate(double nowMs) {
    _candidateScores.clear();
    _candidateBeatsChance.clear();
    if (_beatsSeen < minBeats) return;

    var bestCycle = 0;
    var bestSlot = 0;
    var bestContrast = 0.0;

    for (var c = 0; c < kAccentCycles.length; c++) {
      final n = kAccentCycles[c];
      final row = _slots[c];
      final seen = _seen[c];
      var sum = 0.0;
      var max = -1.0;
      var maxAt = 0;
      var complete = true;
      for (var i = 0; i < n; i++) {
        if (seen[i] < 2) {
          complete = false;
          break;
        }
        sum += row[i];
        if (row[i] > max) {
          max = row[i];
          maxAt = i;
        }
      }
      if (!complete) continue;
      final mean = sum / n;
      if (mean <= 1e-9) continue;
      final contrast = max / mean;
      // Against this candidate's OWN chance level, not against a single number
      // shared by candidates that do not face the same odds.
      if (comparable) {
        // The observation and the null MUST be the same quantity. The first
        // version compared an EMA-weighted contrast against a null built from
        // plain group means, and the pass rates came out 24 / 19 / 13 / 5 % —
        // further apart than before the correction. Two statistics, one
        // comparison, no meaning.
        final obs = _windowContrast(n);
        if (obs == null) continue;
        final draws = _chanceDraws(n);
        if (draws.isEmpty) continue;
        final mid = draws[draws.length ~/ 2];
        _candidateScores[n] = mid > 1e-9 ? obs.$1 / mid : obs.$1;
        _candidateBeatsChance[n] = obs.$1 > draws[draws.length - 1];
        maxAt = obs.$2;
      } else {
        _candidateScores[n] = contrast;
      }
      if (!candidatePasses(n)) continue;
      // Smallest cycle wins ties and near-ties: a 6 that scores like a 3 IS a
      // 3 stated twice. kAccentCycles is ascending, so the incumbent here is
      // always the smaller one and the challenger must clear the margin.
      // The ordering uses the SAME comparable number as the gate. Ordering on
      // raw contrast while gating on a corrected one would let the bias back in
      // through the tie-break, which is the half nobody would have looked at.
      final ranked = _candidateScores[n]!;
      if (bestCycle == 0 || ranked > bestContrast * switchMargin) {
        bestCycle = n;
        bestSlot = maxAt;
        bestContrast = ranked;
      }
    }

    if (bestCycle == 0) {
      // Evidence has gone flat. Drop the verdict rather than coasting on a
      // stale one — a wrong "which beat" is worse than none, because the caller
      // can fall back to a cadence that at least tracks the tempo.
      _cycle = 0;
      _contrast = 0.0;
      _candCycle = 0;
      _candSinceMs = -1;
      return;
    }

    _contrast = bestContrast;

    // Already what we are using: nothing to time.
    if (bestCycle == _cycle && bestSlot == _slot) {
      _candCycle = 0;
      _candSinceMs = -1;
      return;
    }

    if (bestCycle != _candCycle || bestSlot != _candSlot) {
      _candCycle = bestCycle;
      _candSlot = bestSlot;
      _candSinceMs = nowMs;
      return;
    }
    if (nowMs - _candSinceMs >= holdMs) {
      _cycle = bestCycle;
      _slot = bestSlot;
      _candCycle = 0;
      _candSinceMs = -1;
      _adoptions++;
    }
  }

  // ── Config ────────────────────────────────────────────────────────────────

  /// Remote config, `ap_` prefix. Every value clamped; the enable flag is
  /// numeric (>= 0.5 ⇒ on) like every other module in this pipeline.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? fin(String key) {
      final raw = cfg[key];
      if (raw is! num) return null;
      final v = raw.toDouble();
      return v.isFinite ? v : null;
    }

    final en = fin('ap_enabled');
    if (en != null) {
      final on = en >= 0.5;
      if (on != enabled) reset();
      enabled = on;
    }
    final a = fin('ap_alpha');
    if (a != null) alpha = a.clamp(0.02, 0.60);
    final mc = fin('ap_min_contrast');
    if (mc != null) minContrast = mc.clamp(1.05, 4.0);
    final sm = fin('ap_switch_margin');
    if (sm != null) switchMargin = sm.clamp(1.0, 2.0);
    final h = fin('ap_hold_ms');
    if (h != null) holdMs = h.clamp(500.0, 30000.0);
    final mb = fin('ap_min_beats');
    if (mb != null) minBeats = mb.round().clamp(8, 128);
    final cmp = fin('ap_comparable');
    if (cmp != null) comparable = cmp >= 0.5;
    final gap = fin('ap_max_slot_gap_ms');
    if (gap != null) maxSlotGapMs = gap.clamp(500.0, 10000.0);
  }

  /// Clear all evidence. Called on lock loss — the beat index belongs to the
  /// grid that was just lost, so every slot label is meaningless.
  void reset() {
    _candidateScores.clear();
    for (var c = 0; c < kAccentCycles.length; c++) {
      _slots[c].fillRange(0, _maxCycle, 0.0);
      _seen[c].fillRange(0, _maxCycle, 0);
    }
    _beatIndex = 0;
    _beatsSeen = 0;
    _lastBeatMs = -1;
    _cycle = 0;
    _slot = 0;
    _contrast = 0.0;
    _phase = -1;
    _candCycle = 0;
    _candSlot = 0;
    _candSinceMs = -1;
  }
}

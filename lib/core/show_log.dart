import 'dart:convert';

import '../audio/audio_analyzer.dart';
import '../audio/show_state.dart';

/// The show log: one JSON row per visual event, the SAME schema on the phone
/// and in the offline eval (`tools/eval/run_eval.dart` drives this class too),
/// so a field session and an eval run are scored by the same code
/// (`tools/eval/metrics.py`) and replayed by the same page (`tools/eval/replay.html`).
///
/// Every row has every field:
///
/// | field | meaning |
/// |---|---|
/// | `t` | audio time of the frame, ms since the first frame of the show |
/// | `c` | colour on screen after this row: 0 = A, 1 = B |
/// | `b` | panel brightness 0–1 as last written (null = not known) |
/// | `why` | `swap:<path>`, `beat` (published grid), `gbeat` (BarCadence's grid), `tick`, `pulse`, `cfg`, `start`, `end`, `header` |
/// | `bpm`, `conf`, `st` | published tempo, `bpmConfidence`, BeatClock state |
/// | `rms` | raw (un-gated) rms: on `tick` rows the loudest frame since the previous tick, elsewhere the current frame. Lets a device log be aligned to the audio file (a 30 ms click survives 10 Hz ticks) |
/// | `pk` | `tick` rows only: `t` of that loudest frame (frame resolution, ~21 ms) |
///
/// Optional, added 2026-12 (work/issue-95.md) — schema stays 1, every old
/// field keeps its meaning, a reader that filters on `why` sees nothing new:
///
/// | field / row | meaning |
/// |---|---|
/// | `lconf` | `tick` rows: RAW tempo confidence (`AnalyzedAudio.liveConf`). `conf` is `bpmConfidence`, which is `max(raw, 0.85 locked / 0.55 drifting / 0.20 searching)` and therefore reads 0.85 whenever the clock is locked |
/// | `np` | `tick` rows: 1 = NO PULSE, 0 = CONFIDENT PULSE (SPEC R1) as the running effect decides it; absent when not known |
/// | `sm`, `su` | `tick` rows: the shared engine's mode (0 normal, 1 waiting for the beat, 2 drop, 3 calm) and 0 while it holds changes back for an unsure tempo, else 1 (issue-156); absent without the engine |
/// | `lo`, `sr` | `tick` rows: low end (largest since the last tick) and raw tempo sureness 0–1 as the shared engine gets them (issue-161) |
/// | `br`, `bc` | `tick` rows: the tempo model's raw BPM and confidence, before the tracker (issue-163); absent while it has no reading |
/// | `why: held:<r>` | a swap the effect withheld, `r` = its block reason (`gap`, `pg`, `fl`, …). Max one row per 250 ms, or per 100 ms when the reason changes |
/// | `why: onset` | a REGULAR onset (`BeatPresence.regularEdge`) — at most the tempo rate |
/// | `why: swap:pu` / `swap:fx` / `swap:fxk` | Pulse ring / Flash beat change / Flash keep-alive (issue-118). Pulse rows add `life` (ring ms) and `s` (strength 0–1); on Flash `c` is the torch, 1 = on |
/// | `why: torch` | Flash torch changed without a beat event (silence / no-pulse off, group follower); `c` = torch |
///
/// `header` is the first row and carries the build / config / device identity
/// in extra fields. Pure Dart: time comes in, nothing is read from a clock.
class ShowLog {
  ShowLog(this.sink, {int Function()? now})
      : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Wall clock, the epoch the native frame times are on.
  final int Function() _now;

  /// Receives one finished JSONL line per row (no trailing newline).
  final void Function(String line) sink;

  int? _t0;
  int _t = 0;
  int _colour = 0;
  double _b = double.nan;
  double _bpm = 0;
  double _conf = 0;
  String _st = 'searching';
  double _rms = 0;
  double _rmsPeak = 0;
  int _rmsPeakT = 0;
  double _prevPhase = 0;
  double _lconf = 0;
  bool? _noPulse;
  int _heldT = -1;
  String _heldWhy = '';

  // issue-168: how far each change is from the kick the microphone heard.
  static const int _kickBeforeMs = 250, _kickAfterMs = 300, _kickRefMs = 2000;
  double _lastBass = -1;
  int _frameT = -1, _prevFrameT = -1;
  final List<(int, double)> _rises = [];
  final List<(int, String)> _changes = [];

  int get colour => _colour;
  bool get started => _t0 != null;

  // null, not NaN: the log is read by JSON.parse in the replay page too.
  static String _f(double v, int d) => v.isFinite ? v.toStringAsFixed(d) : 'null';

  void _row(String why, [Map<String, Object?> extra = const {}]) {
    final buf = StringBuffer()
      ..write('{"t":$_t,"c":$_colour,"b":${_f(_b, 3)},"why":')
      ..write(jsonEncode(why))
      ..write(',"bpm":${_f(_bpm, 1)},"conf":${_f(_conf, 2)},"st":"$_st",')
      ..write('"rms":${_f(_rms, 4)}');
    for (final e in extra.entries) {
      buf
        ..write(',')
        ..write(jsonEncode(e.key))
        ..write(':')
        ..write(jsonEncode(e.value));
    }
    buf.write('}');
    sink(buf.toString());
  }

  /// First row. [t0] is the audio time (ms, any epoch) of the show's first
  /// frame; every later `t` is relative to it.
  void header(int t0, Map<String, Object?> identity) {
    _t0 = t0;
    _t = 0;
    _row('header', {'schema': 1, 't0': t0, ...identity});
  }

  /// Once per analysed frame, before anything else acts on it. [tMs] is the
  /// frame's audio time on the same epoch as [header]'s `t0`. Emits a `beat`
  /// row when the published grid's phase wraps.
  void frame(int tMs, AnalyzedAudio a) {
    _t0 ??= tMs;
    _t = tMs - _t0!;
    _kickFrame(tMs, a);
    _bpm = a.bpm;
    _conf = a.bpmConfidence;
    _lconf = a.liveConf;
    _st = a.beatClockState.name;
    _rms = a.raw.rms;
    _beatInBar = a.beatInBar;
    _barSure = a.smcBarSure;
    if (_rms > _rmsPeak) {
      _rmsPeak = _rms;
      _rmsPeakT = _t;
    }
    if (_bpm > 0 && a.beatPhase < _prevPhase - 0.5) _row('beat');
    _prevPhase = a.beatPhase;
  }

  void _kickFrame(int tMs, AnalyzedAudio a) {
    final bands = a.raw.bands;
    final bass =
        a.raw.nativeBassRaw ??
        (bands.length > 1 ? bands[0] + bands[1] : 0.0);
    if (!bass.isFinite) return;
    _prevFrameT = _frameT;
    _frameT = tMs;
    if (_lastBass >= 0) {
      _rises.add((tMs, bass > _lastBass ? bass - _lastBass : 0.0));
    }
    _lastBass = bass;
    _rises.removeWhere((r) => tMs - r.$1 > _kickRefMs);
    while (_changes.isNotEmpty && tMs - _changes.first.$1 >= _kickAfterMs) {
      final (cmd, path) = _changes.removeAt(0);
      _kickRow(cmd, path);
    }
  }

  /// A `kick` row: `ko` = ms from the attack to the change (positive: the
  /// change came after it), `n` = attacks in the window (more than one: the
  /// pick may be another note), `at` = the change on the log's clock, `res` = the
  /// gap between the last two frames. No row when no clear attack is near.
  void _kickRow(int cmd, String path) {
    var ref = 0.0;
    for (final (_, rise) in _rises) {
      if (rise > ref) ref = rise;
    }
    if (ref <= 0) return;
    int? attack;
    var strength = 0.0;
    var found = 0;
    for (final (t, rise) in _rises) {
      if (rise < 0.4 * ref) continue;
      if (t < cmd - _kickBeforeMs || t > cmd + _kickAfterMs) continue;
      found++;
      if (attack == null || (t - cmd).abs() < (attack - cmd).abs()) {
        attack = t;
        strength = rise / ref;
      }
    }
    if (attack == null) return;
    _row('kick', {
      'ko': cmd - attack,
      'at': cmd - _t0!,
      'k': (strength * 100).round() / 100,
      'n': found,
      'of': path,
      'res': _frameT - _prevFrameT,
    });
  }

  void _changed(String path) {
    final now = _now();
    // Frame times on another clock (simulated audio): nothing to compare.
    if (_frameT < 0 || (now - _frameT).abs() > 2000) return;
    _changes.add((now, path));
  }

  /// A committed colour swap, tagged with SwapEffect's path.
  void swap(String path) {
    _colour = 1 - _colour;
    _changed(path);
    _row('swap:$path', _bar);
  }

  /// A visible event of a non-Basic effect (issue-118): a Pulse ring (`pu`)
  /// or a Flash torch change (`fx` beat, `fxk` keep-alive), written as a
  /// `swap:<path>` row so the same readers (webapp show-log panel, metrics.py)
  /// time it against the beat. [c] is the state after the event when the
  /// effect has one (Flash: 1 = torch on); null keeps the current colour.
  /// [extra] carries the event's character (Pulse: ring `life` ms, `s` 0–1).
  void effectEvent(String path,
      {int? c, Map<String, Object?> extra = const {}}) {
    if (c != null) _colour = c;
    _changed(path);
    _row('swap:$path', {...extra, ..._bar});
  }

  /// The effect's own A/B state after a change it did not report as a swap
  /// (group follower). Only logs when it differs.
  void colourIs(int c, String why) {
    if (c == _colour) return;
    _colour = c;
    _row(why);
  }

  /// A beat of the grid the colour follows (BarCadence's flywheel), when that
  /// differs from the published grid (`beat`).
  void gridBeat() => _row('gbeat');

  /// In-canvas white pulse (visible only when `se_pulse_gain` > 0).
  void pulse() => _row('pulse');

  /// The SPEC R1 state as the running effect decides it (true = NO PULSE),
  /// null when not known. Written on the next `tick` row.
  set noPulse(bool? v) => _noPulse = v;

  /// The shared engine's state, for the `tick` rows.
  ShowState? showState;

  double? _low;
  double? _sureness;

  /// The beat source of the colour (or Flash light), written on `tick` rows as
  /// `ps`; empty before the first change.
  String phaseSource = '';

  // The beat in the bar (0 = the first, -1 unknown) and whether it is sure.
  int _beatInBar = -1;
  bool _barSure = false;

  Map<String, Object?> get _bar =>
      _beatInBar < 0 ? const {} : {'bi': _beatInBar};

  /// What the shared engine was fed this frame (issue-161): raw low end and
  /// tempo sureness 0–1. The next `tick` row carries the largest low end since
  /// the last one (`lo`) and the sureness (`sr`): with them a replay is exact,
  /// and a 90 / 180 tempo doubt shows in how the low end repeats.
  void engineInput(double low, double sureness) {
    if (low.isFinite && (_low == null || low > _low!)) _low = low;
    _sureness = sureness.isFinite ? sureness : null;
  }

  double? _modelBpm;
  double? _modelConf;

  /// The tempo model's reading as it arrived (issue-163), before the tracker
  /// folds, smooths or accepts it. On `tick` rows as `br` / `bc`: with them a
  /// wrong tempo can be told from a wrong reaction to it.
  void modelInput(double? bpm, double? conf) {
    _modelBpm = bpm != null && bpm.isFinite && bpm > 0 ? bpm : null;
    _modelConf = conf != null && conf.isFinite ? conf : null;
  }

  /// A swap the effect withheld, with its block reason. Throttled on audio
  /// time like `SessionEventLogger.logSwapBlocked`: blocks can fire every frame.
  void held(String reason) {
    if (_heldT >= 0 &&
        _t - _heldT < 250 &&
        (reason == _heldWhy || _t - _heldT < 100)) {
      return;
    }
    _heldT = _t;
    _heldWhy = reason;
    _row('held:$reason');
  }

  /// A regular onset (BeatPresence.regularEdge).
  void onset() => _row('onset');

  // The lamp: the level sent last, and the highest since the last `tick` (a
  // flash can be shorter than a tick). Null until the lamp is first used.
  double? _torch;
  double _torchPeak = 0;

  /// A level that went to the lamp, 0 = off, 1 = full.
  void torchSent(double level) {
    _torch = level;
    if (level > _torchPeak) _torchPeak = level;
  }

  // How long the phone took to switch the lamp on: the longest since the last
  // `tick`, and how many times it refused.
  double? _torchWait;
  int _torchRefused = 0;

  /// The phone answered a "light on" after [ms].
  void torchAnswered(double ms, bool ok) {
    if (!ok) {
      _torchRefused++;
    } else if (ms.isFinite && ms >= 0 && ms > (_torchWait ?? -1)) {
      _torchWait = ms;
    }
  }

  /// A change of the lamp that was due but never made: the flash limit held it
  /// for [ms], and by then the light was wanted as it was. Never throttled, so
  /// the rows can be counted.
  void torchLost(int ms) => _row('held:lost', {'dl': ms});

  /// The panel brightness as last written; sampled at 10 Hz.
  void tick(double brightness) {
    _b = brightness;
    final frameRms = _rms;
    _rms = _rmsPeak;
    final np = _noPulse;
    _row('tick', {
      'pk': _rmsPeak > 0 ? _rmsPeakT : _t,
      'lconf': _lconf.isFinite ? (_lconf * 100).round() / 100 : null,
      'np': ?(np == null ? null : (np ? 1 : 0)),
      'sm': ?showState?.mode.index,
      // The show reads as over: the light rests (issue-167).
      'ov': ?((showState?.over ?? false) ? 1 : null),
      'su': ?(showState == null ? null : (showState!.sureness < 0.35 ? 0 : 1)),
      'lo': ?_round(_low),
      'sr': ?_round(_sureness),
      'br': ?_round(_modelBpm),
      'bc': ?_round(_modelConf),
      // What "the music is over" compares (`ov`): usual level and level now.
      'rf': ?_level(showState?.musicRef),
      'sl': ?_level(showState?.musicNow),
      if (phaseSource.isNotEmpty) 'ps': phaseSource,
      ..._bar,
      if (_barSure) 'bs': 1,
      'tl': ?_round(_torch),
      if (_torch != null) 'th': _round(_torchPeak),
      'tw': ?_torchWait?.round(),
      if (_torchRefused > 0) 'tx': _torchRefused,
    });
    _torchPeak = _torch ?? 0;
    _torchWait = null;
    _torchRefused = 0;
    _rms = frameRms;
    _rmsPeak = 0;
    _low = null;
  }

  // As `rms`: four places, the quiet end matters.
  static double? _level(double? v) =>
      v == null || !(v > 0) ? null : (v * 10000).round() / 10000;

  static double? _round(double? v) =>
      v == null ? null : (v * 100).round() / 100;

  /// Anything else worth a row (`cfg`, `start`, `end`), with extra fields.
  void marker(String why, [Map<String, Object?> extra = const {}]) => _row(why, extra);
}

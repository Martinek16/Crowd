// Reads probe_out.jsonl (written on device by lib/core/beat_probe.dart) and
// answers the one question no existing metric answers: does the colour swap
// land on the kick the phone actually HEARS, or half a beat off?
//
//   dart run tools/analyze_probe.dart probe_out.jsonl --bpm 124
//
// sphase / goff / swap_bar all measure the swap against the GRID, so a grid
// sitting on the wrong half of the beat scores perfectly while the light show
// is visibly wrong. Everything here is measured against the audio instead.
//
// --bpm is the tempo of the signal that was played (tools/gen_signals.dart
// prints it). It is required: inferring the period from the kicks alone is
// ambiguous on b3_124_house, whose off-beat bass also registers in bands 0+1.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// A swap this close to a beat (or to a half-beat) counts as on it.
const _toleranceMs = 60.0;

/// Output sink. Redirected by [_selfTest] so it can assert on the report it
/// just produced instead of eyeballing it.
StringBuffer? _capture;
void _say(String s) =>
    _capture == null ? stdout.writeln(s) : _capture!.writeln(s);

void main(List<String> args) {
  if (args.contains('--selftest')) return _selfTest();
  final path = args.isNotEmpty ? args.first : 'probe_out.jsonl';
  final bpmArg = args.indexOf('--bpm');
  if (bpmArg < 0 || bpmArg + 1 >= args.length) {
    stderr.writeln('usage: dart run tools/analyze_probe.dart <log> --bpm <n>');
    exit(2);
  }
  final bpm = double.parse(args[bpmArg + 1]);
  final beatMs = 60000.0 / bpm;

  final kicks = <_Kick>[];
  final swaps = <_Swap>[];
  final states = <Map<String, dynamic>>[];
  final blocks = <String, int>{};
  var bad = 0;

  for (final line in File(path).readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    try {
      final j = jsonDecode(line) as Map<String, dynamic>;
      final t = (j['t'] as num).toDouble();
      switch (j['e']) {
        case 'kick':
          kicks.add(_Kick(t, (j['r'] as num).toDouble()));
        case 'swap':
          swaps.add(_Swap(t, j['p'] as String, (j['str'] as num).toInt()));
        case 'st':
          states.add(j);
        case 'blk':
          blocks[j['r'] as String] = (blocks[j['r'] as String] ?? 0) + 1;
      }
    } catch (_) {
      bad++;
    }
  }

  if (kicks.length < 20 || swaps.length < 10) {
    stderr.writeln('too little data: ${kicks.length} kicks, ${swaps.length} '
        'swaps — was the probe armed and was the signal loud enough?');
    // Non-zero exit is what run_probe.sh keys on to print a "?" row and carry
    // on with the next signal.
    exit(1);
  }

  // b3_124_house puts a bass note on the "and" that lands in bands 0+1 too.
  // The on-beat rise is ~3.5x stronger there, so the grid is fitted from the
  // upper half of the rise distribution only. On every other signal this is a
  // no-op: all kicks are the same size, so the split is arbitrary and the
  // fitted phase is unchanged.
  final rs = kicks.map((k) => k.rise).toList()..sort();
  final cut = rs[rs.length ~/ 2];
  final strong = kicks.where((k) => k.rise >= cut).toList();

  final origin = _fitPhase(strong.map((k) => k.t).toList(), beatMs);

  _say('log            $path');
  _say('signal         ${bpm.toStringAsFixed(0)} BPM  '
      '(beat ${beatMs.toStringAsFixed(1)} ms)');
  final span = (kicks.last.t - kicks.first.t) / 1000.0;
  _say('span           ${span.toStringAsFixed(0)} s   '
      '${kicks.length} kicks (${strong.length} strong), '
      '${swaps.length} swaps${bad > 0 ? ", $bad unparsed lines" : ""}');
  _say('kick rate      '
      '${(kicks.length / span * 60).toStringAsFixed(1)}/min  '
      '(expected ${bpm.toStringAsFixed(0)} if every beat)');
  _say('swap rate      '
      '${(swaps.length / span * 60 / bpm).toStringAsFixed(2)} swaps/beat');
  _say('');

  // --truth <name>.truth.json (tools/gen_signals.dart transition signals):
  // time from the transition to the 4th of four consecutive swaps that are
  // each on the NEW grid (±60 ms after removing the steady-state lead) with
  // gaps of stride × beat ±10 %.
  final truthArg = args.indexOf('--truth');
  if (truthArg >= 0 && truthArg + 1 < args.length) {
    final truth = jsonDecode(File(args[truthArg + 1]).readAsStringSync())
        as Map<String, dynamic>;
    final r = readaptMs(
      swaps.map((s) => (s.t, s.stride)).toList(),
      transitionMs: (truth['transition_ms'] as num).toDouble(),
      bpmAfter: (truth['bpm_after'] as num).toDouble(),
      beat0AfterMs: (truth['beat0_after_ms'] as num).toDouble(),
      bpmBefore: (truth['bpm_before'] as num?)?.toDouble(),
      beat0BeforeMs: (truth['beat0_before_ms'] as num?)?.toDouble(),
    );
    // The same, judged against where the swaps SETTLED after the transition
    // instead of the true beat: separates "BarCadence is slow" from "the grid
    // re-locked somewhere else" (golden t1/t4/t5 settle ~0.5 beat off).
    final rs = readaptMs(
      swaps.map((s) => (s.t, s.stride)).toList(),
      transitionMs: (truth['transition_ms'] as num).toDouble(),
      bpmAfter: (truth['bpm_after'] as num).toDouble(),
      beat0AfterMs: (truth['beat0_after_ms'] as num).toDouble(),
    );
    _say('READAPT');
    _say('  readapt_ms         ${r == null ? 'never' : r.toStringAsFixed(0)}'
        '   (vs the true beat)');
    _say('  readapt_settled_ms ${rs == null ? 'never' : rs.toStringAsFixed(0)}'
        '   (vs where the swaps settled)');
    _say('');
  }

  // ── Where do the swaps land? ───────────────────────────────────────────────
  String clkAt(double t) {
    String? best;
    for (final s in states) {
      if ((s['t'] as num).toDouble() <= t) best = s['clk'] as String;
    }
    return best ?? '?';
  }

  var onBeat = 0;
  var onOff = 0;
  var nearKick = 0;
  final offsets = <double>[];
  final lockedOffsets = <double>[];
  for (final s in swaps) {
    final d = _signedOffset(s.t - origin, beatMs);
    offsets.add(d);
    if (clkAt(s.t) == 'locked') lockedOffsets.add(d);
    if (d.abs() <= _toleranceMs) onBeat++;
    if ((d.abs() - beatMs / 2).abs() <= _toleranceMs) onOff++;
    if (_nearestKickMs(s.t, kicks) <= _toleranceMs) nearKick++;
  }
  final n = swaps.length;
  String pct(int v) => '${(100.0 * v / n).toStringAsFixed(1)} %';

  _say('SWAP PLACEMENT (+/-${_toleranceMs.toStringAsFixed(0)} ms)');
  _say('  on the beat        ${pct(onBeat)}');
  _say('  on the "and"       ${pct(onOff)}');
  _say('  neither            ${pct(n - onBeat - onOff)}');
  _say('  near a heard kick  ${pct(nearKick)}   '
      '(raw cross-check, ignores the grid)');
  offsets.sort();
  _say('  offset median      '
      '${offsets[offsets.length ~/ 2].toStringAsFixed(1)} ms   '
      'p10 ${offsets[(n * 0.1).floor()].toStringAsFixed(1)}  '
      'p90 ${offsets[(n * 0.9).floor()].toStringAsFixed(1)}');
  // Speaker -> air -> mic is a CONSTANT delay: the phone hears every kick the
  // same number of ms after it was played, so every swap measures late by that
  // same amount and the raw "on the beat %" above is systematically understated.
  // Estimated as the median offset over LOCKED swaps only — while unlocked the
  // offset carries real timing error, which is exactly what must NOT be
  // calibrated away. A narrow p10/p90 around the median is what makes this a
  // path delay rather than jitter; if the spread is wide, ignore the compensated
  // number.
  if (lockedOffsets.length >= 5) {
    lockedOffsets.sort();
    final delay = lockedOffsets[lockedOffsets.length ~/ 2];
    var onBeatC = 0;
    var onOffC = 0;
    for (final d in offsets) {
      final c = _signedOffset(d - delay, beatMs);
      if (c.abs() <= _toleranceMs) onBeatC++;
      if ((c.abs() - beatMs / 2).abs() <= _toleranceMs) onOffC++;
    }
    _say('  const offset       ${delay.toStringAsFixed(1)} ms   '
        '(median of ${lockedOffsets.length} locked swaps)');
    _say('  on the beat, comp. ${pct(onBeatC)}   '
        '(was ${pct(onBeat)})');
    _say('  on the "and", comp ${pct(onOffC)}');
  } else {
    _say('  const offset       n/a (${lockedOffsets.length} locked swaps, '
        'need 5)');
  }
  _say('');

  // ── Cadence ────────────────────────────────────────────────────────────────
  final buckets = <int, int>{};
  var gaps = 0;
  for (var i = 1; i < swaps.length; i++) {
    final b = ((swaps[i].t - swaps[i - 1].t) / beatMs).round();
    if (b < 1) continue;
    buckets[b > 4 ? 5 : b] = (buckets[b > 4 ? 5 : b] ?? 0) + 1;
    gaps++;
  }
  _say('GAP BETWEEN SWAPS');
  for (final b in [1, 2, 3, 4, 5]) {
    final c = buckets[b] ?? 0;
    _say('  ${b == 5 ? '5+' : '$b '} beats            '
        '${(100.0 * c / gaps).toStringAsFixed(1)} %   ($c)');
  }
  _say('');

  // ── The two things the eye complains about ─────────────────────────────────
  // "Two quick flashes instead of one" and "it stops for a moment, then carries
  // on" are invisible in the bucket table above: a double lands in bucket 1
  // rounded down to 0 and is dropped, and a four-beat hole is one row of a
  // percentage. Both are named here, with the clock state at the time, because
  // the fix is different depending on whether the pipeline was locked.
  var doubles = 0;
  final holes = <({double t, double beats})>[];
  for (var i = 1; i < swaps.length; i++) {
    final b = (swaps[i].t - swaps[i - 1].t) / beatMs;
    if (b < 0.4) doubles++;
    if (b >= 3.5) holes.add((t: swaps[i - 1].t, beats: b));
  }
  String clockAt(double t) {
    Map<String, dynamic>? best;
    for (final s in states) {
      if ((s['t'] as num).toDouble() <= t) best = s;
    }
    return best == null
        ? '?'
        : '${best['clk']} ${(best['bpm'] as num).toStringAsFixed(0)} bpm';
  }

  _say('DOUBLES AND HOLES');
  _say('  double flashes     '
      '${(100.0 * doubles / max(1, swaps.length - 1)).toStringAsFixed(1)} % '
      'of gaps under 0.4 beat  ($doubles)');
  holes.sort((a, b) => b.beats.compareTo(a.beats));
  if (holes.isEmpty) {
    _say('  holes >= 3.5 beats none');
  } else {
    _say('  holes >= 3.5 beats ${holes.length}, longest:');
    for (final h in holes.take(5)) {
      _say('    at ${((h.t - swaps.first.t) / 1000).toStringAsFixed(0)}s  '
          '${h.beats.toStringAsFixed(1)} beats '
          '(${(h.beats * beatMs / 1000).toStringAsFixed(1)} s)  '
          '— ${clockAt(h.t)}');
    }
  }
  _say('');

  // ── Does the phase move during the session? ────────────────────────────────
  // A grid that is half a beat out from the start scores 0 % on the beat and
  // stays there. A grid that FLIPS mid-session shows up as a jump here and
  // nowhere else.
  _say('PHASE OVER TIME (mean swap offset per 10 s)');
  const windowMs = 10000.0;
  final t0 = swaps.first.t;
  final windows = <int, List<double>>{};
  for (final s in swaps) {
    windows
        .putIfAbsent(((s.t - t0) / windowMs).floor(), () => [])
        .add(_signedOffset(s.t - origin, beatMs));
  }
  double? prev;
  var shifts = 0;
  final keys = windows.keys.toList()..sort();
  for (final w in keys) {
    final v = windows[w]!;
    if (v.length < 3) continue;
    final m = _circularMean(v.map((x) => x / beatMs + 1.0).toList()) * beatMs;
    final bar = '#' * (1 + (v.length / 3).round());
    _say('  ${(w * 10).toString().padLeft(3)} s  '
        '${m.toStringAsFixed(0).padLeft(5)} ms  $bar');
    if (prev != null && (_signedOffset(m - prev, beatMs)).abs() > beatMs * 0.25) {
      shifts++;
    }
    prev = m;
  }
  _say(shifts == 0
      ? '  => phase stable, no shift'
      : '  => $shifts phase shift(s) larger than a quarter beat');
  _say('');

  // ── What was driving it? ───────────────────────────────────────────────────
  final srcs = <String, int>{};
  final clks = <String, int>{};
  final bpms = <double>[];
  for (final s in states) {
    srcs[s['src'] as String] = (srcs[s['src'] as String] ?? 0) + 1;
    clks[s['clk'] as String] = (clks[s['clk'] as String] ?? 0) + 1;
    bpms.add((s['bpm'] as num).toDouble());
  }
  final strides = <int, int>{};
  for (final s in swaps) {
    strides[s.stride] = (strides[s.stride] ?? 0) + 1;
  }
  bpms.sort();
  _say('PIPELINE');
  _say('  phase source  ${_share(srcs)}');
  _say('  clock state   ${_share(clks)}');
  _say('  swap path     '
      '${_share({for (final s in swaps) s.path: swaps.where((x) => x.path == s.path).length})}');
  _say('  stride        ${_share(strides.map((k, v) => MapEntry('$k', v)))}');
  if (bpms.isNotEmpty) {
    _say('  bpm median    ${bpms[bpms.length ~/ 2].toStringAsFixed(1)} '
        '(played ${bpm.toStringAsFixed(0)})');
  }
  // Why each withheld swap was withheld. Only present when the log comes from
  // a build with the `_logBlock` probe hook; an older log simply has none.
  if (blocks.isNotEmpty) {
    final total = blocks.values.reduce((a, b) => a + b);
    final sorted = blocks.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    _say('');
    _say('WITHHELD SWAPS  $total blocked, ${swaps.length} committed');
    for (final e in sorted) {
      _say('  ${e.key.padRight(5)}${e.value.toString().padLeft(6)}   '
          '${(100.0 * e.value / total).toStringAsFixed(1).padLeft(5)} %');
    }
  }
}

/// `dart run tools/analyze_probe.dart --selftest`
///
/// Synthesizes three logs whose answer is known and checks the script reports
/// it. Without this, a sign error in [_signedOffset] or a wrap bug in
/// [_circularMean] would quietly turn "half a beat out" into "perfect".
void _selfTest() {
  const beat = 468.75; // 128 BPM
  List<String> log(double swapOffset, {double flipAt = -1}) {
    final out = <String>[];
    for (var b = 0; b < 240; b++) {
      final t = 5000 + b * beat;
      out.add('{"t":${t.round()},"e":"kick","r":0.4}');
      final off = (flipAt > 0 && t > flipAt) ? swapOffset + beat / 2 : swapOffset;
      out.add('{"t":${(t + off).round()},"e":"swap","p":"uc","str":1}');
    }
    return out;
  }

  for (final c in [
    (name: 'on the beat', lines: log(0), wantBeat: true, wantShift: false),
    (name: 'half a beat out', lines: log(beat / 2), wantBeat: false, wantShift: false),
    (name: 'flips mid-session', lines: log(0, flipAt: 60000), wantBeat: false, wantShift: true),
  ]) {
    final f = File('${Directory.systemTemp.path}/probe_selftest.jsonl')
      ..writeAsStringSync(c.lines.join('\n'));
    final buf = _capture = StringBuffer();
    main([f.path, '--bpm', '128']);
    _capture = null;
    final out = buf.toString();
    final onBeat = double.parse(
        RegExp(r'on the beat\s+([\d.]+) %').firstMatch(out)!.group(1)!);
    final shifted = out.contains('phase shift(s)');
    final ok = (onBeat > 90) == c.wantBeat && shifted == c.wantShift;
    _say('${ok ? "ok  " : "FAIL"} ${c.name.padRight(20)} '
        'on-beat ${onBeat.toStringAsFixed(0)} %, shifted $shifted');
    if (!ok) exit(1);
    f.deleteSync();
  }

  // readapt_ms: a clean train on the new grid from 2 s after the transition
  // (stride 1, lead 80 ms) must read ~2 s + 3 beats; an off-grid train never.
  const bMs = 500.0;
  final good = <(double, int)>[
    for (var k = 0; k < 60; k++) (10000 + k * bMs - 80, 1),
    for (var k = 0; k < 60; k++) (40000 + 2000 + k * bMs - 80, 1),
  ];
  final r = readaptMs(good,
      transitionMs: 40000, bpmAfter: 120, beat0AfterMs: 40000);
  final bad = <(double, int)>[
    for (var k = 0; k < 60; k++) (40000 + k * 1.37 * bMs, 1),
  ];
  final rb = readaptMs(bad,
      transitionMs: 40000, bpmAfter: 120, beat0AfterMs: 40000);
  final ok = r != null && (r - 3420).abs() < 30 && rb == null;
  _say('${ok ? "ok  " : "FAIL"} readapt_ms           $r / $rb');
  if (!ok) exit(1);
}

class _Kick {
  _Kick(this.t, this.rise);
  final double t;
  final double rise;
}

/// `readapt_ms`: from [transitionMs] to the 4th of four consecutive swaps on
/// the new grid. Each swap's offset to the TRUE new grid, minus the fire lead,
/// must be within ±60 ms. The lead is the median offset of the 20 s BEFORE the
/// transition against the true old grid ([bpmBefore]/[beat0BeforeMs]) — not
/// the settled offset after it, which would score a grid that re-locks on the
/// "and" after a break as correct (golden t4: both arms ~0.5 beat off after
/// the break). Without the before-grid, the last 20 s are used. each gap must be `stride × beat` ±10 % using the
/// stride the swap reports (0 = not a cadence swap = fails). Null = never.
double? readaptMs(
  List<(double, int)> swaps, {
  required double transitionMs,
  required double bpmAfter,
  required double beat0AfterMs,
  double? bpmBefore,
  double? beat0BeforeMs,
}) {
  final beatMs = 60000.0 / bpmAfter;
  final after = swaps.where((s) => s.$1 >= transitionMs).toList();
  if (after.length < 4) return null;
  final List<double> ref;
  if (bpmBefore != null && beat0BeforeMs != null) {
    final beforeMs = 60000.0 / bpmBefore;
    ref = swaps
        .where((s) =>
            s.$1 < transitionMs - 8000 && s.$1 >= transitionMs - 28000)
        .map((s) => _signedOffset(s.$1 - beat0BeforeMs, beforeMs))
        .toList();
  } else {
    final endMs = after.last.$1;
    ref = after
        .where((s) => s.$1 >= endMs - 20000)
        .map((s) => _signedOffset(s.$1 - beat0AfterMs, beatMs))
        .toList();
  }
  if (ref.isEmpty) return null;
  ref.sort();
  final comp = ref[ref.length ~/ 2];
  bool onGrid((double, int) s) =>
      _signedOffset(s.$1 - beat0AfterMs - comp, beatMs).abs() <= 60;
  bool gapOk((double, int) a, (double, int) b) {
    if (b.$2 <= 0) return false;
    final want = b.$2 * beatMs;
    return ((b.$1 - a.$1) - want).abs() <= 0.1 * want;
  }

  for (var i = 0; i + 3 < after.length; i++) {
    var ok = onGrid(after[i]);
    for (var k = 1; ok && k <= 3; k++) {
      ok = onGrid(after[i + k]) && gapOk(after[i + k - 1], after[i + k]);
    }
    if (ok) return after[i + 3].$1 - transitionMs;
  }
  return null;
}

class _Swap {
  _Swap(this.t, this.path, this.stride);
  final double t;
  final String path;
  final int stride;
}

/// Signed distance to the nearest grid line, in ms, in (-beatMs/2, beatMs/2].
double _signedOffset(double dt, double beatMs) {
  var r = dt % beatMs;
  if (r < 0) r += beatMs;
  return r <= beatMs / 2 ? r : r - beatMs;
}

/// Time of the grid line the kicks agree on. Circular mean, because the phases
/// wrap: averaging 0.01 and 0.99 arithmetically gives 0.5, which is the exact
/// wrong answer.
double _fitPhase(List<double> times, double beatMs) {
  final phases = times.map((t) {
    var p = (t / beatMs) % 1.0;
    return p < 0 ? p + 1 : p;
  }).toList();
  return _circularMean(phases) * beatMs;
}

/// Mean of phases in [0,1), returned in [0,1).
double _circularMean(List<double> phases) {
  var x = 0.0;
  var y = 0.0;
  for (final p in phases) {
    x += cos(2 * pi * p);
    y += sin(2 * pi * p);
  }
  var m = atan2(y, x) / (2 * pi);
  if (m < 0) m += 1.0;
  return m;
}

double _nearestKickMs(double t, List<_Kick> kicks) {
  var lo = 0;
  var hi = kicks.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    if (kicks[mid].t < t) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  var best = (kicks[lo].t - t).abs();
  if (lo > 0) best = min(best, (kicks[lo - 1].t - t).abs());
  return best;
}

String _share(Map<String, int> m) {
  if (m.isEmpty) return '-';
  final total = m.values.reduce((a, b) => a + b);
  final e = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return e
      .take(4)
      .map((x) => '${x.key} ${(100.0 * x.value / total).toStringAsFixed(0)}%')
      .join('  ');
}

// sl_dyn: the colour RATE level QUIET / NORMAL / DROP. Written to break it:
// steady loud music must never leave NORMAL, a breakdown must be QUIET within
// 3 bars and stay QUIET, a filtered build must not be QUIET, a song quiet from
// the start must never be QUIET, a long quiet outro must be released, and the
// flag off must keep NORMAL whatever is heard.
import 'dart:math';

import 'package:crowd/audio/section_level.dart';
import 'package:flutter_test/flutter_test.dart';

const double _hop = 23.0;

/// 4/4 at [bpm]; [level] gives (raw rms, bass) at time t. Returns the rate at
/// every closed bar as (bar start s, rate).
List<(double, DynRate)> _run(
  SectionLevel sl, {
  required double fromMs,
  required double toMs,
  required (double, double) Function(double t) level,
  double bpm = 120,
}) {
  final beatMs = 60000 / bpm;
  final out = <(double, DynRate)>[];
  for (var t = fromMs; t < toMs; t += _hop) {
    final (rms, bass) = level(t);
    final beat = (t / beatMs).floor();
    final closed = sl.onFrame(
      nowMs: t,
      rawRms: rms,
      bassEnergy: bass,
      onset: t - beat * beatMs < 60 ? 1.0 : 0.0,
      beatInBar: beat % 4,
      beatsPerBar: 4,
      bpm: bpm,
    );
    if (closed) out.add((t / 1000, sl.dynRate));
  }
  return out;
}

SectionLevel _on() => SectionLevel()..applyRemoteConfig({'sl_dyn': 1});

int _changes(List<(double, DynRate)> bars) {
  var n = 0;
  for (var i = 1; i < bars.length; i++) {
    if (bars[i].$2 != bars[i - 1].$2) n++;
  }
  return n;
}

void main() {
  test('off: NORMAL whatever is heard', () {
    final sl = SectionLevel();
    final bars = _run(sl, fromMs: 0, toMs: 120000,
        level: (t) => t < 60000 ? (0.2, 1.0) : (0.02, 0.05));
    expect(bars.every((b) => b.$2 == DynRate.normal), isTrue);
  });

  test('steady loud music with ±20 % per-bar jitter: no rate change in 10 min', () {
    final rng = Random(3);
    var barLevel = 1.0;
    var lastBar = -1;
    final sl = _on();
    final bars = _run(sl, fromMs: 0, toMs: 600000, level: (t) {
      final bar = (t / 2000).floor();
      if (bar != lastBar) {
        lastBar = bar;
        barLevel = 0.8 + 0.4 * rng.nextDouble();
      }
      return (0.2 * barLevel, 1.0 * barLevel);
    });
    expect(_changes(bars.skip(4).toList()), 0);
  });

  test('a 16-bar breakdown (level ×0.4, bass ×0.2): QUIET within 3 bars, held, out after it', () {
    final sl = _on();
    // 64 s loud, 32 s (16 bars at 120) breakdown, 32 s loud.
    final bars = _run(sl, fromMs: 0, toMs: 128000, level: (t) {
      if (t >= 64000 && t < 96000) return (0.08, 0.2);
      return (0.2, 1.0);
    });
    final firstQuiet = bars.firstWhere((b) => b.$2 == DynRate.quiet).$1;
    expect(firstQuiet, inInclusiveRange(64.0, 64.0 + 4 * 2 + 0.1));
    final inside = bars.where((b) => b.$1 >= firstQuiet && b.$1 < 96).toList();
    expect(inside.every((b) => b.$2 == DynRate.quiet), isTrue, reason: '$inside');
    final after = bars.where((b) => b.$1 >= 96 + 3 * 2 + 0.1).toList();
    expect(after.every((b) => b.$2 != DynRate.quiet), isTrue, reason: '$after');
  });

  test('a filtered build (bass ×0.2, level kept) is never QUIET', () {
    final sl = _on();
    final bars = _run(sl, fromMs: 0, toMs: 96000, level: (t) {
      if (t >= 64000) return (0.2, 0.2);
      return (0.2, 1.0);
    });
    expect(bars.any((b) => b.$2 == DynRate.quiet), isFalse);
  });

  test('a song quiet from the start is never QUIET', () {
    final sl = _on();
    final bars = _run(sl, fromMs: 0, toMs: 120000, level: (t) => (0.03, 0.1));
    expect(bars.any((b) => b.$2 == DynRate.quiet), isFalse);
  });

  test('a long quiet outro is released after sl_dyn_max_bars and not re-entered', () {
    final sl = _on()..applyRemoteConfig({'sl_dyn_max_bars': 16});
    final bars = _run(sl, fromMs: 0, toMs: 64000 + 160000,
        level: (t) => t < 64000 ? (0.2, 1.0) : (0.05, 0.1));
    final quiet = bars.where((b) => b.$2 == DynRate.quiet).toList();
    expect(quiet, isNotEmpty);
    expect(quiet.length, lessThanOrEqualTo(17));
    final tail = bars.where((b) => b.$1 > quiet.last.$1).toList();
    expect(tail.every((b) => b.$2 == DynRate.normal), isTrue);
  });

  test('a drop after a breakdown: DROP on its first loud bar, NORMAL after sl_dyn_drop_bars', () {
    final sl = _on();
    final bars = _run(sl, fromMs: 0, toMs: 160000, level: (t) {
      if (t >= 64000 && t < 96000) return (0.08, 0.2);
      return (0.2, 1.0);
    });
    final drop = bars.where((b) => b.$2 == DynRate.drop).toList();
    expect(drop, isNotEmpty);
    expect(drop.first.$1, inInclusiveRange(96.0, 96.0 + 2 * 2 + 0.1));
    // The step is seen on the first loud bar and, against the 4-bar mean, on
    // the next one too: a second drop re-arms the hold.
    expect(drop.length, lessThanOrEqualTo(8 + 2));
    expect(bars.last.$2, DynRate.normal);
  });

  test('a loud step without a quiet part before it is not a DROP', () {
    final sl = _on();
    // soft verse (level ×0.7, bass ×0.6 — above the QUIET line) -> chorus ×2
    final bars = _run(sl, fromMs: 0, toMs: 128000, level: (t) {
      if (t < 32000) return (0.2, 1.0);
      if (t < 64000) return (0.15, 0.7);
      return (0.3, 1.5);
    });
    expect(bars.any((b) => b.$2 == DynRate.drop), isFalse);
  });

  test('a 2-bar dip (a fill) is neither QUIET nor followed by a DROP', () {
    final sl = _on();
    final bars = _run(sl, fromMs: 0, toMs: 100000, level: (t) {
      if (t >= 64000 && t < 68000) return (0.08, 0.2);
      return (0.2, 1.0);
    });
    expect(bars.any((b) => b.$2 != DynRate.normal), isFalse, reason: '$bars');
  });

  test('a quiet part shorter than 4 bars is not followed by a DROP', () {
    // The QUIET path alone: the 4 low bars are also a bass-less run.
    final sl = _on()..applyRemoteConfig({'sl_dyn_nobass_bars': 0});
    // 3 low bars to enter, 1 bar in QUIET, then a loud step ×1.5.
    final bars = _run(sl, fromMs: 0, toMs: 120000, level: (t) {
      if (t >= 64000 && t < 72000) return (0.08, 0.2);
      if (t >= 72000) return (0.3, 1.5);
      return (0.2, 1.0);
    });
    expect(bars.any((b) => b.$2 == DynRate.quiet), isTrue, reason: 'entered QUIET');
    expect(bars.any((b) => b.$2 == DynRate.drop), isFalse, reason: '$bars');
  });

  // ── DROP out of a part without bass (2026-10-02) ──────────────────────
  // The EDM build: kick, hats, riser at full level, bass gone; then the drop.
  (double, double) build(double t, {double from = 64000, double to = 80000}) {
    if (t >= from && t < to) return (0.14, 0.2);
    return (0.2, 1.0);
  }

  test('an 8-bar filtered build then the bass back: DROP on the return, not QUIET', () {
    final sl = _on();
    final bars = _run(sl, fromMs: 0, toMs: 128000, level: build);
    expect(bars.any((b) => b.$2 == DynRate.quiet), isFalse);
    final drop = bars.where((b) => b.$2 == DynRate.drop).toList();
    expect(drop, isNotEmpty, reason: '$bars');
    expect(drop.first.$1, inInclusiveRange(80.0, 80.0 + 2 * 2 + 0.1));
    expect(bars.last.$2, DynRate.normal);
  });

  test('a 2- or 3-bar bass dropout (a fill) is not followed by a DROP', () {
    for (final len in [4000.0, 6000.0]) {
      final sl = _on();
      final bars = _run(sl, fromMs: 0, toMs: 110000,
          level: (t) => build(t, to: 64000 + len));
      expect(bars.any((b) => b.$2 != DynRate.normal), isFalse, reason: '$len: $bars');
    }
  });

  test('the bass fading back in over 8 bars is not a DROP', () {
    final sl = _on();
    final bars = _run(sl, fromMs: 0, toMs: 140000, level: (t) {
      if (t >= 64000 && t < 80000) return (0.2, 0.2);
      if (t >= 80000 && t < 96000) return (0.2, 0.2 + 0.8 * (t - 80000) / 16000);
      return (0.2, 1.0);
    });
    expect(bars.any((b) => b.$2 == DynRate.drop), isFalse, reason: '$bars');
  });

  test('sl_dyn_nobass_bars 0: a build then the bass back stays NORMAL', () {
    final sl = _on()..applyRemoteConfig({'sl_dyn_nobass_bars': 0});
    final bars = _run(sl, fromMs: 0, toMs: 128000, level: build);
    expect(bars.every((b) => b.$2 == DynRate.normal), isTrue, reason: '$bars');
  });

  test('two builds in a row: each drop re-arms only after its own bass-less run', () {
    final sl = _on();
    final bars = _run(sl, fromMs: 0, toMs: 200000, level: (t) {
      if ((t >= 64000 && t < 80000) || (t >= 128000 && t < 144000)) return (0.14, 0.2);
      return (0.2, 1.0);
    });
    var runs = 0;
    for (var i = 0; i < bars.length; i++) {
      if (bars[i].$2 == DynRate.drop && (i == 0 || bars[i - 1].$2 != DynRate.drop)) runs++;
    }
    expect(runs, 2, reason: '$bars');
  });

  test('sl_dyn_drop_bars 0: never DROP', () {
    final sl = _on()..applyRemoteConfig({'sl_dyn_drop_bars': 0});
    final bars = _run(sl, fromMs: 0, toMs: 160000, level: (t) {
      if (t >= 64000 && t < 96000) return (0.08, 0.2);
      return (0.2, 1.0);
    });
    expect(bars.any((b) => b.$2 == DynRate.drop), isFalse);
  });

  test('a tempo change inside QUIET keeps QUIET', () {
    final sl = _on();
    final b1 = _run(sl, fromMs: 0, toMs: 64000, level: (t) => (0.2, 1.0));
    expect(b1.last.$2, DynRate.normal);
    final b2 = _run(sl, fromMs: 64000, toMs: 84000, level: (t) => (0.08, 0.2));
    expect(b2.last.$2, DynRate.quiet);
    final b3 = _run(sl, fromMs: 84000, toMs: 104000, level: (t) => (0.08, 0.2), bpm: 100);
    expect(b3.every((b) => b.$2 == DynRate.quiet), isTrue);
  });

  test('silent bars are skipped, not counted as quiet music', () {
    final sl = _on();
    _run(sl, fromMs: 0, toMs: 64000, level: (t) => (0.2, 1.0));
    final bars = _run(sl, fromMs: 64000, toMs: 100000, level: (t) => (0.0005, 0.0));
    expect(bars.every((b) => b.$2 == DynRate.normal), isTrue);
  });

  test('reset goes back to NORMAL with no baseline', () {
    final sl = _on();
    _run(sl, fromMs: 0, toMs: 64000, level: (t) => (0.2, 1.0));
    _run(sl, fromMs: 64000, toMs: 84000, level: (t) => (0.08, 0.2));
    expect(sl.dynRate, DynRate.quiet);
    sl.reset();
    expect(sl.dynRate, DynRate.normal);
    final bars = _run(sl, fromMs: 0, toMs: 30000, level: (t) => (0.08, 0.2));
    expect(bars.any((b) => b.$2 == DynRate.quiet), isFalse, reason: 'baseline re-seeds on the quiet part');
  });

  test('config is clamped', () {
    final sl = SectionLevel()
      ..applyRemoteConfig({'sl_dyn': 1, 'sl_dyn_lvl': 5, 'sl_dyn_bass': -1, 'sl_dyn_max_bars': 1000, 'sl_dyn_drop_bars': -4, 'sl_dyn_out_bars': 0, 'sl_dyn_in_bars': 99});
    expect(sl.dynLvl, 0.9);
    expect(sl.dynBass, 0.1);
    expect(sl.dynMaxBars, 64);
    expect(sl.dynDropBars, 0);
    expect(sl.dynOutBars, 1);
    expect(sl.dynInBars, 8);
    sl.applyRemoteConfig({'sl_dyn_nobass_bars': 99});
    expect(sl.dynNoBassBars, 16);
    sl.applyRemoteConfig({'sl_dyn_nobass_bars': -3});
    expect(sl.dynNoBassBars, 0);
  });
}

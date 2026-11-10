// test/audio/bp_tempo_hold_test.dart — 2def916a One More Time: drums out,
// BEX took 79.9 for 123. The hold must keep 123, let go when the drums come
// back, and never hold on a song that never had drums.
import 'package:crowd/audio/bp_tempo_hold.dart';
import 'package:flutter_test/flutter_test.dart';

BpTempoHold _on() => BpTempoHold()..applyRemoteConfig({'bp_tempo_hold': 1});

void main() {
  test('drums out for 2 bars: the last good tempo is held', () {
    final h = _on();
    for (var i = 0; i < 8; i++) {
      h.onBar(0.9, 123);
    }
    h.onBar(0.1, 123);
    expect(h.holding, isFalse, reason: 'one quiet bar is not a breakdown');
    h.onBar(0.05, 79.9);
    expect(h.holding, isTrue);
    expect(h.apply(79.9), 123);
    for (var i = 0; i < 40; i++) {
      h.onBar(0.02, 79.9);
    }
    expect(h.apply(79.9), 123, reason: 'the breakdown tempo never gets in');
    expect(h.holds, 1);
  });

  test('drums back: the normal path decides again at once', () {
    final h = _on();
    for (var i = 0; i < 8; i++) {
      h.onBar(0.9, 123);
    }
    h.onBar(0.1, 90);
    h.onBar(0.1, 90);
    expect(h.holding, isTrue);
    h.onBar(0.6, 128);
    expect(h.holding, isFalse);
    expect(h.apply(128), 128);
  });

  test('never had drums (a ballad): nothing to hold', () {
    final h = _on();
    for (var i = 0; i < 20; i++) {
      h.onBar(0.05, 72);
    }
    expect(h.holding, isFalse);
    expect(h.apply(72), 72);
  });

  test('flag off: pass-through', () {
    final h = BpTempoHold();
    for (var i = 0; i < 8; i++) {
      h.onBar(0.9, 123);
    }
    for (var i = 0; i < 4; i++) {
      h.onBar(0.0, 80);
    }
    expect(h.apply(80), 80);
  });

  test('remote config clamps', () {
    final h = BpTempoHold()
      ..applyRemoteConfig({'bp_hold_low': 5, 'bp_hold_bars': 0});
    expect(h.lowPresence, 0.6);
    expect(h.lowBars, 1);
  });

  // ── bph_v2 ─────────────────────────────────────────────────────────────────
  //
  // a9d89c8a / c0136f4a: the hold remembered 160, 174, 103, 171 and 188 and
  // then protected them. Written to break v2, not to confirm it — the first
  // three tests below each failed against a naive version of the rule.
  group('bph_v2', () {
    BpTempoHold v2({int maxBars = 32, int missBars = 4}) => BpTempoHold()
      ..applyRemoteConfig({
        'bp_tempo_hold': 1,
        'bph_v2': 1,
        'bph_max_bars': maxBars,
        'bph_miss_bars': missBars,
      });

    /// A bar with drums, corroborated: two sources on the unison.
    void good(BpTempoHold h, double bpm) => h.onBar(
      0.9,
      bpm,
      bankBpm: bpm,
      ioiBpm: bpm,
      bexBpm: bpm,
      measuredPeriodMs: 60000 / bpm,
      regularInBar: 4,
    );

    test('v2 off is byte-identical to v1 on the same bars', () {
      final a = _on();
      final b = _on();
      for (var i = 0; i < 8; i++) {
        a.onBar(0.9, 123);
        good(b, 123);
      }
      for (var i = 0; i < 6; i++) {
        a.onBar(0.05, 79.9);
        b.onBar(
          0.05,
          79.9,
          bankBpm: 79.9,
          ioiBpm: 79.9,
          bexBpm: 79.9,
          measuredPeriodMs: 60000 / 79.9,
          regularInBar: 4,
        );
      }
      // Same holding state and same held value: the extra arguments are inert
      // while the flag is off, including the ones that would release a hold.
      expect(a.holding, b.holding);
      expect(a.apply(79.9), b.apply(79.9));
      expect(b.capReleases, 0);
      expect(b.missReleases, 0);
    });

    test('entry: an uncorroborated tempo is never remembered', () {
      final h = v2();
      // Eight bars of drums at a stable 188, but only ONE source agrees and the
      // other two sit on the true 125 — which is what 3:2 looks like.
      for (var i = 0; i < 8; i++) {
        h.onBar(
          0.9,
          188,
          bankBpm: 125,
          ioiBpm: 125,
          bexBpm: 188,
          measuredPeriodMs: 60000 / 125,
          regularInBar: 4,
        );
      }
      for (var i = 0; i < 6; i++) {
        h.onBar(0.02, 90);
      }
      expect(h.holding, isFalse, reason: '1 of 3 sources is not corroboration');
      expect(h.apply(90), 90);
    });

    test('entry: 3:2 and 2:3 do NOT count as agreement', () {
      final h = v2();
      for (var i = 0; i < 8; i++) {
        // Both other sources are a fifth away: 188 = 1.5 x 125, 83 = 2/3 x 125.
        h.onBar(
          0.9,
          125,
          bankBpm: 188,
          ioiBpm: 83.3,
          measuredPeriodMs: 60000 / 125,
          regularInBar: 4,
        );
      }
      for (var i = 0; i < 4; i++) {
        h.onBar(0.02, 90);
      }
      expect(h.holding, isFalse);
    });

    test('entry: an octave counts, and so does the unison', () {
      final h = v2();
      for (var i = 0; i < 8; i++) {
        // Bank on the double, IOI on the half — both the same song.
        h.onBar(
          0.9,
          125,
          bankBpm: 250,
          ioiBpm: 62.5,
          measuredPeriodMs: 60000 / 125,
          regularInBar: 4,
        );
      }
      h.onBar(0.02, 90);
      h.onBar(0.02, 90);
      expect(h.holding, isTrue);
      expect(h.apply(90), 125);
    });

    test('entry: a tempo still moving is not remembered', () {
      final h = v2();
      // Corroborated every bar, but the published value drifts more than 2 %
      // per bar, so it never accumulates four stable bars.
      for (var i = 0; i < 10; i++) {
        final bpm = 120 + i * 4.0;
        h.onBar(
          0.9,
          bpm,
          bankBpm: bpm,
          ioiBpm: bpm,
          measuredPeriodMs: 60000 / bpm,
          regularInBar: 4,
        );
      }
      for (var i = 0; i < 4; i++) {
        h.onBar(0.02, 90);
      }
      expect(h.holding, isFalse, reason: 'no stable value existed to remember');
    });

    test('ceiling: a hold cannot outlive bph_max_bars', () {
      final h = v2(maxBars: 8);
      for (var i = 0; i < 8; i++) {
        good(h, 125);
      }
      // Silent bars: nothing to measure, so only the ceiling can end this.
      for (var i = 0; i < 2; i++) {
        h.onBar(0.02, 90);
      }
      expect(h.holding, isTrue);
      for (var i = 0; i < 8; i++) {
        h.onBar(0.02, 90);
      }
      expect(h.holding, isFalse);
      expect(h.capReleases, 1);
      expect(
        h.apply(90),
        90,
        reason: 'the release forgets the value, so the measured tempo stands',
      );
    });

    test('disagreement: 188 held against onsets at 125 is released', () {
      final h = v2(missBars: 4);
      for (var i = 0; i < 8; i++) {
        good(h, 188);
      }
      h.onBar(0.02, 90);
      h.onBar(0.02, 90);
      expect(h.holding, isTrue, reason: 'the hold arms on corroborated 188');
      // The drums are irregular enough to keep the presence down, but there ARE
      // regular onsets, and their period is the true 125 — 1.5x the held one.
      for (var i = 0; i < 4; i++) {
        h.onBar(
          0.1,
          90,
          measuredPeriodMs: 60000 / 125,
          regularInBar: 3,
        );
      }
      expect(h.holding, isFalse);
      expect(h.missReleases, 1);
      expect(h.apply(90), 90);
    });

    test('misses must be consecutive, and confidence is never a condition', () {
      final h = v2(missBars: 4);
      for (var i = 0; i < 8; i++) {
        good(h, 188);
      }
      h.onBar(0.02, 90);
      h.onBar(0.02, 90);
      // Three misses, then one bar that agrees: the counter resets and the hold
      // survives. A single noisy bar must not drop a good hold.
      for (var i = 0; i < 3; i++) {
        h.onBar(0.1, 90, measuredPeriodMs: 60000 / 125, regularInBar: 3);
      }
      h.onBar(0.1, 90, measuredPeriodMs: 60000 / 188, regularInBar: 3);
      for (var i = 0; i < 3; i++) {
        h.onBar(0.1, 90, measuredPeriodMs: 60000 / 125, regularInBar: 3);
      }
      expect(h.holding, isTrue);
      expect(h.missReleases, 0);
    });

    test('no evidence is not disagreement: the breakdown hold survives', () {
      final h = v2();
      for (var i = 0; i < 8; i++) {
        good(h, 123);
      }
      // 20 bars of a vocal breakdown: a period is still being reported from
      // before the drums stopped, but fewer than two regular onsets land, so
      // nothing may be concluded and the hold stands. This is the never-freeze
      // side of the rule — the 2def916a case the module was written for.
      for (var i = 0; i < 20; i++) {
        h.onBar(0.03, 79.9, measuredPeriodMs: 60000 / 79.9, regularInBar: 1);
      }
      expect(h.holding, isTrue);
      expect(h.apply(79.9), 123);
      expect(h.missReleases, 0);
    });

    test('the octave of the held tempo is not a miss', () {
      final h = v2(missBars: 2);
      for (var i = 0; i < 8; i++) {
        good(h, 125);
      }
      h.onBar(0.02, 90);
      h.onBar(0.02, 90);
      // Half-time onsets: one edge per two beats. Same song, so no release.
      for (var i = 0; i < 6; i++) {
        h.onBar(0.1, 90, measuredPeriodMs: 2 * 60000 / 125, regularInBar: 4);
      }
      expect(h.holding, isTrue);
      expect(h.apply(90), 125);
    });

    test('remote config clamps the v2 keys', () {
      final h = BpTempoHold()
        ..applyRemoteConfig({
          'bph_v2': 1,
          'bph_max_bars': 1000,
          'bph_miss_bars': 0,
          'bph_stable_bars': 99,
        });
      expect(h.v2, isTrue);
      expect(h.maxBars, 128);
      expect(h.missBars, 1);
      expect(h.stableBars, 16);
    });
  });

  group('bpHoldAlias', () {
    test('2b6e9cd5 208.3 vs ~104 is 2; d85b01ad 89.8 vs ~132 is 2/3', () {
      expect(bpHoldAlias(held: 208.3, bank: 104, ioi: 103), 2.0);
      expect(bpHoldAlias(held: 64, bank: 128, ioi: 127), 0.5);
      expect(bpHoldAlias(held: 89.8, bank: 134, ioi: 129.7), 2 / 3);
      expect(bpHoldAlias(held: 188, bank: 125, ioi: 126), 1.5);
    });

    test('a correct hold and a non-alias disagreement are not aliases', () {
      expect(bpHoldAlias(held: 128, bank: 128, ioi: 127), isNull);
      // af825476: 126.8 held, bank + IOI on ~104 (1.22) in a breakdown.
      expect(bpHoldAlias(held: 126.8, bank: 104, ioi: 103.9), isNull);
    });

    test('references that disagree with each other accuse nobody', () {
      expect(bpHoldAlias(held: 208, bank: 104, ioi: 93), isNull);
      expect(bpHoldAlias(held: 208, bank: 0, ioi: 104), isNull);
      expect(bpHoldAlias(held: 208, bank: 104, ioi: double.nan), isNull);
      expect(bpHoldAlias(held: 0, bank: 104, ioi: 104), isNull);
    });
  });

  group('bph_alias_release', () {
    BpTempoHold holding(double bpm, {bool alias = true}) {
      final h = _on()..applyRemoteConfig({'bph_alias_release': alias ? 1 : 0});
      for (var i = 0; i < 8; i++) {
        h.onBar(0.9, bpm);
      }
      h.onBar(0.1, bpm);
      h.onBar(0.1, bpm);
      expect(h.holding, isTrue);
      return h;
    }

    test('d85b01ad: 89.8 held, bank + IOI on ~132 for 2 bars: released and forgotten', () {
      final h = holding(89.8);
      h.onBar(0.1, 89.8, bankBpm: 134, ioiBpm: 129.7);
      expect(h.holding, isTrue, reason: 'one bar is not enough');
      h.onBar(0.1, 89.8, bankBpm: 132, ioiBpm: 130);
      expect(h.holding, isFalse);
      expect(h.heldBpm, 0, reason: 'forgotten, or the post-hold keeper '
          'puts the alias straight back');
      expect(h.aliasReleases, 1);
      expect(h.apply(131), 131);
    });

    test('the alias must hold on consecutive bars', () {
      final h = holding(89.8);
      for (var i = 0; i < 10; i++) {
        h.onBar(0.1, 89.8,
            bankBpm: 132, ioiBpm: i.isEven ? 130 : 100); // every other bar
      }
      expect(h.holding, isTrue);
      expect(h.aliasReleases, 0);
    });

    test('af825476: a breakdown with bank + IOI agreeing on a NON-alias keeps the hold', () {
      final h = holding(126.8);
      for (var i = 0; i < 20; i++) {
        h.onBar(0.05, 126.8, bankBpm: 104, ioiBpm: 104.5);
      }
      expect(h.holding, isTrue);
      expect(h.apply(104), 126.8);
    });

    test('bank + IOI on the SAME tempo as the hold keep it too', () {
      final h = holding(123);
      for (var i = 0; i < 20; i++) {
        h.onBar(0.05, 123, bankBpm: 123, ioiBpm: 122);
      }
      expect(h.holding, isTrue);
    });

    test('flag off: the 2:1 alias is held as before (byte-identical)', () {
      final h = holding(208.3, alias: false);
      for (var i = 0; i < 20; i++) {
        h.onBar(0.1, 208.3, bankBpm: 104, ioiBpm: 103);
      }
      expect(h.holding, isTrue);
      expect(h.aliasReleases, 0);
    });

    test('after an alias release a real good bar can be remembered again', () {
      final h = holding(89.8);
      h.onBar(0.1, 89.8, bankBpm: 132, ioiBpm: 130);
      h.onBar(0.1, 89.8, bankBpm: 132, ioiBpm: 130);
      expect(h.holding, isFalse);
      h.onBar(0.9, 131);
      h.onBar(0.1, 131);
      h.onBar(0.1, 131);
      expect(h.holding, isTrue);
      expect(h.heldBpm, 131);
    });

    test('adopt updates heldBpm when downstream authority overrides', () {
      final h = holding(188.0);
      expect(h.holding, isTrue);
      expect(h.heldBpm, 188.0);
      h.adopt(125.0);
      expect(h.heldBpm, 125.0);
      expect(h.apply(90.0), 125.0);
    });
  });
}

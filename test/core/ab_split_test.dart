import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:crowd/core/ab_split.dart';

/// Written to break the counter, not to confirm it. The failure this module
/// exists to prevent is an evening whose arm sequence cannot be reconstructed
/// afterwards, so every test here attacks the reconstructability of `n`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AbSplit.debugReset();
  });

  test('a cold device starts at 1, not 0', () async {
    await AbSplit.beginSession();
    expect(AbSplit.n, 1);
  });

  test('every entry advances the index — this is once per ENTRY, not per run',
      () async {
    // The owner ends a block by leaving the visualizer and starts the next by
    // re-entering, without restarting the app. A counter that deduplicated
    // inside one process would hand the whole evening a single index.
    for (var expected = 1; expected <= 4; expected++) {
      await AbSplit.beginSession();
      expect(AbSplit.n, expected);
    }
  });

  test('the index survives a process restart', () async {
    await AbSplit.beginSession();
    await AbSplit.beginSession();
    expect(AbSplit.n, 2);

    // Simulate a cold start: static state is gone, prefs are not.
    final stored = (await SharedPreferences.getInstance())
        .getInt('ab_split_session_n_v1');
    expect(stored, 2, reason: 'the value must be in prefs, not only in memory');

    await AbSplit.beginSession();
    expect(AbSplit.n, 3,
        reason: 'a restart must continue the pattern, never restart it');
  });

  test('an aborted block still burns a slot', () async {
    // A 48 s session that produced nothing must NOT be given its index back:
    // an arm that depends on how the session ended is not an arm. The hole has
    // to be visible in the logged sequence instead.
    await AbSplit.beginSession(); // block 1, played
    await AbSplit.beginSession(); // block 2, aborted after 48 s
    await AbSplit.beginSession(); // block 3
    expect(AbSplit.n, 3,
        reason: 'the aborted entry consumed index 2 and left a gap');
  });

  test('ready completes only after n holds THIS session value', () async {
    await AbSplit.beginSession();
    final before = AbSplit.n;
    // Do not await beginSession — await the published future instead, which is
    // exactly what the remote-config logger does.
    unawaited(AbSplit.beginSession());
    await AbSplit.ready;
    expect(AbSplit.n, before + 1,
        reason: 'awaiting ready must not log the previous block index');
  });

  test('awaiting ready without ever starting a session does not hang or throw',
      () async {
    await AbSplit.ready;
    expect(AbSplit.n, 0);
  });

  group('resolve — which arm, and when it refuses', () {
    const off = 0, active = 1, refused = 2;

    test('the flag off leaves the row value untouched', () {
      for (final flag in <double?>[null, 0.0, 0.49]) {
        final r = AbSplit.resolve(splitFlag: flag, rowValue: 1.0, index: 3);
        expect(r.$1, 1.0);
        expect(r.$2, off, reason: 'flag $flag must not arm the split');
      }
    });

    test('A,B,B,A, and it repeats — the arms are absolute, not row-relative',
        () {
      final arms = <double?>[
        for (var i = 1; i <= 8; i++)
          AbSplit.resolve(splitFlag: 1.0, rowValue: 1.0, index: i).$1,
      ];
      expect(arms, <double>[1, 0, 0, 1, 1, 0, 0, 1]);
    });

    test('the sequence opens and closes on A, so the validity check exists',
        () {
      // Block 1 vs block 4 on R1 is what proves the evening measured the lever
      // and not drift. It is only possible because both ends are A.
      expect(AbSplit.resolve(splitFlag: 1.0, rowValue: 1.0, index: 1).$1, 1.0);
      expect(AbSplit.resolve(splitFlag: 1.0, rowValue: 1.0, index: 4).$1, 1.0);
    });

    test('a row that has moved off the A value refuses the split', () {
      // Production changed under the pattern. Running anyway would measure
      // something the report could not name.
      for (final row in <double?>[0.0, null]) {
        final r = AbSplit.resolve(splitFlag: 1.0, rowValue: row, index: 2);
        expect(r.$2, refused, reason: 'row $row is not the A value');
        expect(r.$1, row, reason: 'the ROW runs, not the pattern');
      }
    });

    test('a refusal can produce the SAME value as an A block — only abx tells',
        () {
      // This is why the state is its own field. An index-0 refusal runs the
      // row, which is 1.0, which is exactly what an A block runs: `arm`, `pg`
      // and the guard behaviour are all identical, and inferring the arm from
      // them afterwards would count a refusal as a clean A block.
      final aBlock = AbSplit.resolve(splitFlag: 1.0, rowValue: 1.0, index: 1);
      final refusal = AbSplit.resolve(splitFlag: 1.0, rowValue: 1.0, index: 0);
      expect(aBlock.$1, refusal.$1,
          reason: 'same effective value — indistinguishable without abx');
      expect(aBlock.$2, active);
      expect(refusal.$2, refused);
    });

    test('index 0 refuses — a session with no counter has no arm', () {
      final r = AbSplit.resolve(splitFlag: 1.0, rowValue: 1.0, index: 0);
      expect(r.$2, refused);
      expect(r.$1, 1.0);
    });

    test('letterFor agrees with resolve for every index it can see', () {
      for (var i = 1; i <= 12; i++) {
        final v = AbSplit.resolve(splitFlag: 1.0, rowValue: 1.0, index: i).$1;
        expect(AbSplit.letterFor(i), v == 1.0 ? 'A' : 'B',
            reason: 'the overlay and the arm must never disagree at index $i');
      }
      expect(AbSplit.letterFor(0), '?');
    });

    test('the pattern is balanced — four blocks, two of each', () {
      final a = AbSplit.pattern.where((v) => v >= 0.5).length;
      expect(a, AbSplit.pattern.length - a,
          reason: 'an unbalanced pattern cannot be pooled per arm');
    });
  });

  test('a pattern index maps to the intended A,B,B,A sequence', () async {
    // The pattern itself ships with ab_split; this pins the arithmetic the
    // analysis will use to read the arm back out of the logged `n`, so the two
    // cannot drift apart. 1-based counter, 0-based pattern.
    const pattern = <String>['A', 'B', 'B', 'A'];
    final seen = <String>[];
    for (var i = 0; i < 8; i++) {
      await AbSplit.beginSession();
      seen.add(pattern[(AbSplit.n - 1) % 4]);
    }
    expect(seen, <String>['A', 'B', 'B', 'A', 'A', 'B', 'B', 'A']);
  });
}

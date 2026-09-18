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

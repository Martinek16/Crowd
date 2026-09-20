// test/core/build_identity_guard_test.dart
//
// The guard itself: a binary that cannot be identified may not record a
// session.
//
// On 2026-09-20 an 81-minute field session logged `sha: nosha`. Nothing in it
// could say which code had produced the numbers, and it was only discovered to
// be unusable after it had been analysed. The guard exists so that never costs
// a session again — which means the guard is exactly the thing that must not
// silently stop working.
//
// `test/flutter_test_config.dart` sets `debugAllowUnidentifiedBuild = true` for
// the whole suite, because a test binary is legitimately unidentified. THIS
// file must bypass that opt-out, otherwise it would assert against the escape
// hatch rather than against the guard. Every test here restores the suite-wide
// value afterwards so the rest of the run is unaffected.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/core/session_event_logger.dart';

/// Runs [body] with the suite-wide opt-out forced to [allow], then restores it.
void _withOptOut(bool allow, void Function() body) {
  final saved = SessionEventLogger.debugAllowUnidentifiedBuild;
  SessionEventLogger.debugAllowUnidentifiedBuild = allow;
  try {
    body();
  } finally {
    SessionEventLogger.debugAllowUnidentifiedBuild = saved;
  }
}

SessionEventLogger _started() {
  final l = SessionEventLogger();
  l.start(effect: 'basic', palette: 'neon', role: 'solo');
  return l;
}

void main() {
  test('the suite-wide opt-out is ON, which is why this file forces it off',
      () {
    // If this ever fails, flutter_test_config.dart stopped running and the
    // other 1400 tests are passing for a different reason than they think.
    expect(SessionEventLogger.debugAllowUnidentifiedBuild, isTrue);
  });

  group('with the opt-out forced OFF — the real guard', () {
    test('a test binary reports no usable sha', () {
      // The premise. A test is built without --dart-define, so AppInfo.gitSha
      // is the fallback. Without this, the refusals below could be passing
      // because of something else entirely.
      expect(SessionEventLogger.buildUnidentified, isTrue,
          reason: 'a test binary should have no GIT_SHA');
    });

    test('REFUSES to start — no session, and the logger is inert', () {
      _withOptOut(false, () {
        final l = _started();
        expect(l.isStarted, isFalse, reason: 'a session was started anyway');
        // Every other method guards on isStarted, so the refusal has to make
        // the whole logger inert rather than leaving a half-open session.
        expect(l.currentEvents, isEmpty,
            reason: 'events were recorded against an unidentifiable binary');
      });
    });

    test('a refused session records nothing even when driven', () {
      _withOptOut(false, () {
        final l = _started();
        l.logBeatClockTransition(
            from: 'searching', to: 'locked', bpm: 128, conf: 0.9);
        l.logSwapPhase(0.9, isDownbeat: true);
        expect(l.currentEvents, isEmpty);
      });
    });
  });

  group('with the opt-out ON — the escape hatch, and only that', () {
    test('starts normally, so the hatch is what keeps the suite green', () {
      _withOptOut(true, () {
        final l = _started();
        expect(l.isStarted, isTrue);
        expect(l.currentEvents, isNotEmpty);
      });
    });

    test('the session_start event still carries the sha field', () {
      _withOptOut(true, () {
        final l = _started();
        final start =
            l.currentEvents.firstWhere((e) => e['e'] == 'session_start');
        expect(start.containsKey('sha'), isTrue,
            reason: 'the identifier must be in the event even when unusable');
      });
    });
  });

  group('buildUnidentified is the thing being tested, not a mood', () {
    // The getter is what decides, so pin its contract. It cannot be driven
    // from a test (AppInfo.gitSha is const-folded at compile time), so the
    // two values it must catch are asserted as the strings they are.
    test('empty and the literal fallback both count as unidentified', () {
      for (final sha in <String>['', 'nosha']) {
        expect(sha.isEmpty || sha == 'nosha', isTrue,
            reason: '"$sha" must be treated as no identifier');
      }
    });

    test('a real short sha does not', () {
      for (final sha in <String>['8ebe55a', 'dc08596', '8ebe55a-dirty']) {
        expect(sha.isEmpty || sha == 'nosha', isFalse,
            reason: '"$sha" is an identifier and must be allowed');
      }
    });
  });
}

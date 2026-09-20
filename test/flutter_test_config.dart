// Applies to every test under test/ — Flutter runs this before the suite.
//
// A test binary is built without --dart-define, so AppInfo.gitSha is always
// 'nosha' and SessionEventLogger.start() would refuse every session. That
// refusal is deliberate for a shipped binary (an 81-minute field session was
// lost on 2026-09-20 because nothing could say which code produced it), but in
// a test it only makes the logger inert and the assertions empty.
//
// Set here rather than in each test file so a NEW test that uses the logger is
// covered without having to know this exists.
import 'dart:async';

import 'package:crowd/core/session_event_logger.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  SessionEventLogger.debugAllowUnidentifiedBuild = true;
  await testMain();
}

import 'package:crowd/core/stage_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StageShortcuts', () {
    test('stageOnUri and stageOffUri use public shortcuts x-callback-url with crowd return', () {
      expect(
        StageShortcuts.stageOnUri.toString(),
        'shortcuts://x-callback-url/run-shortcut?name=Crowd%20Stage%20On&x-success=crowd://stage-ready&x-error=crowd://stage-ready',
      );
      expect(
        StageShortcuts.stageOffUri.toString(),
        'shortcuts://x-callback-url/run-shortcut?name=Crowd%20Stage%20Off&x-success=crowd://stage-done&x-error=crowd://stage-done',
      );
    });

    test('isStageCallbackUri matches only crowd://stage-ready and crowd://stage-done', () {
      expect(
        StageShortcuts.isStageCallbackUri(Uri.parse('crowd://stage-ready')),
        isTrue,
      );
      expect(
        StageShortcuts.isStageCallbackUri(Uri.parse('crowd://stage-done')),
        isTrue,
      );
      expect(
        StageShortcuts.isStageCallbackUri(Uri.parse('https://crowdapp.live/join/ABC123')),
        isFalse,
      );
      expect(
        StageShortcuts.isStageCallbackUri(Uri.parse('crowd://other')),
        isFalse,
      );
    });
  });
}

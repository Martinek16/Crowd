// What happens to the show when the phone refuses the microphone for a moment
// (another app or a call holds it). The controller falls back to demo frames,
// and the banner's Retry button calls start() again.
import 'package:crowd/audio/audio_reactive_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var micStarts = 0;
  var micBusy = true;

  setUp(() {
    micStarts = 0;
    micBusy = true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('crowd/audio_reactive'), (call) async {
      if (call.method == 'start') {
        micStarts++;
        if (micBusy) throw PlatformException(code: 'busy', message: 'mic busy');
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
        const MethodChannel('crowd/audio_reactive_stream'), (_) async => null);
  });

  test('a busy mic keeps the show running on demo frames', () async {
    final controller = AudioReactiveController();
    addTearDown(controller.dispose);

    await controller.start();

    expect(controller.state, AudioReadinessState.running);
    expect(controller.isUsingFallback, isTrue);
  });

  test('stop then start gets the real mic back', () async {
    final controller = AudioReactiveController();
    addTearDown(controller.dispose);
    await controller.start();

    micBusy = false;
    await controller.stop();
    await controller.start();

    expect(micStarts, 2);
    expect(controller.isUsingFallback, isFalse);
  });

  test('Retry (a second start) gets the real mic back', () async {
    final controller = AudioReactiveController();
    addTearDown(controller.dispose);
    await controller.start();

    micBusy = false;
    await controller.start();

    expect(micStarts, 2);
    expect(controller.isUsingFallback, isFalse);
  });

  test('a retry while the mic is still busy stays on demo frames', () async {
    final controller = AudioReactiveController();
    addTearDown(controller.dispose);
    await controller.start();

    await controller.start();

    expect(micStarts, 2);
    expect(controller.state, AudioReadinessState.running);
    expect(controller.isUsingFallback, isTrue);
  });
}

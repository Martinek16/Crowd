import 'package:crowd/audio/audio_reactive_bridge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// issue-109: on an iPhone the first native start took over 2 s and the old
/// 2 s limit dropped the show to simulated audio while the mic came up anyway.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('crowd/audio_reactive');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<String> calls;
  late Duration startDelay;

  setUp(() {
    calls = [];
    startDelay = Duration.zero;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') await Future<void>.delayed(startDelay);
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('default start timeout leaves room for a slow first iOS start', () {
    expect(
      AudioReactiveBridge.defaultStartTimeout,
      greaterThanOrEqualTo(const Duration(seconds: 5)),
    );
    expect(
      AudioReactiveBridge().startTimeout,
      AudioReactiveBridge.defaultStartTimeout,
    );
  });

  test('a start slower than the old 2 s limit succeeds', () async {
    startDelay = const Duration(milliseconds: 2300);
    await AudioReactiveBridge().start(const {});
    expect(calls, ['start']);
  });

  test('a start past the timeout throws and stops the native side', () async {
    startDelay = const Duration(milliseconds: 300);
    final bridge =
        AudioReactiveBridge(startTimeout: const Duration(milliseconds: 50));
    await expectLater(
      bridge.start(const {}),
      throwsA(isA<AudioBridgeException>()),
    );
    // The stop is sent right away so it queues behind the late start natively.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(calls, ['start', 'stop']);
  });

  test('a start error is not taken for a timeout and sends no stop', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      throw PlatformException(code: 'SESSION_ERROR', message: 'busy');
    });
    await expectLater(
      AudioReactiveBridge().start(const {}),
      throwsA(isA<AudioBridgeException>()),
    );
    expect(calls, ['start']);
  });
}

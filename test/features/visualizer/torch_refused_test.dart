import 'package:crowd/platform/torch_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a torch the hot phone refuses is remembered until it lights again',
      () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.crowd.lightshow/platform');
    var answer = 'torch_unavailable';
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (c) async => c.method == 'setTorch' && c.arguments['enabled'] == false
          ? 'ok'
          : answer,
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    Future<void> set(bool on) async {
      TorchService.setTorch(on);
      await Future<void>.delayed(Duration.zero);
    }

    await set(true);
    expect(TorchService.refusedByPhone, isTrue);
    await set(false); // switching off is always accepted and proves nothing
    expect(TorchService.refusedByPhone, isTrue);
    answer = 'ok';
    await set(true);
    expect(TorchService.refusedByPhone, isFalse);
    await set(false);
  });
}

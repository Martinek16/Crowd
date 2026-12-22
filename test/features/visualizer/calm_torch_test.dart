import 'package:crowd/features/visualizer/calm_torch.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives [CalmTorch] every 20 ms and returns the times its output changed.
List<(int, bool)> _run(bool Function(int ms) want, int lengthMs) {
  final torch = CalmTorch();
  final changes = <(int, bool)>[];
  var on = false;
  for (var ms = 0; ms < lengthMs; ms += 20) {
    final next = torch.step(want(ms), ms);
    if (next != on) changes.add((ms, on = next));
  }
  return changes;
}

void main() {
  test('follows the beat edges, never faster than once per two seconds', () {
    for (final beat in [167, 350, 500, 700]) {
      final changes = _run((ms) => (ms ~/ beat).isOdd, 30000);
      expect(changes.length, greaterThan(8), reason: 'beat $beat');
      for (var i = 0; i < changes.length; i++) {
        final (ms, _) = changes[i];
        // On the effect's own edge (to the 20 ms frame).
        expect(ms % beat, lessThan(20), reason: 'beat $beat at $ms');
        if (i > 0) expect(ms - changes[i - 1].$1, greaterThanOrEqualTo(2000));
      }
    }
  });

  test('a guest following a fast host light is slowed the same way', () {
    final flash = FlashEffect();
    final torch = CalmTorch();
    final changes = <int>[];
    var on = false;
    var hostChanges = 0;
    for (var ms = 1000; ms < 21000; ms += 20) {
      final before = flash.torchOn;
      flash.applyExternalTorchState((ms ~/ 400).isOdd, ms);
      if (flash.torchOn != before) hostChanges++;
      final next = torch.step(flash.torchOn, ms);
      if (next != on) changes.add(ms);
      on = next;
    }
    expect(hostChanges, greaterThan(30));
    expect(changes.length, inInclusiveRange(5, 10));
    for (var i = 1; i < changes.length; i++) {
      expect(changes[i] - changes[i - 1], greaterThanOrEqualTo(2000));
    }
  });

  test('goes dark after the music stops, without a quick pair', () {
    final changes = _run((ms) => ms < 2500 && (ms ~/ 500).isOdd, 12000);
    expect(changes.last.$2, isFalse);
    for (var i = 1; i < changes.length; i++) {
      expect(changes[i].$1 - changes[i - 1].$1, greaterThanOrEqualTo(2000));
    }
  });

  test('a forced off is immediate and the next on still waits', () {
    final torch = CalmTorch();
    expect(torch.step(true, 0), isTrue);
    torch.forceOff(300);
    expect(torch.step(false, 320), isFalse);
    expect(torch.step(true, 900), isFalse);
    expect(torch.step(false, 2000), isFalse);
    expect(torch.step(true, 2300), isTrue);
  });
}

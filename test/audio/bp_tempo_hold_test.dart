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
}

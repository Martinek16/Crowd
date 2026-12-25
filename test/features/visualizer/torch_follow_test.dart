import 'package:crowd/audio/show_state.dart';
import 'package:crowd/features/visualizer/torch_follow.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const steps = 100;

  test('brighter music, stronger torch', () {
    double at(ShowLight l) =>
        TorchFollow().step(on: true, light: l, steps: steps);
    expect(at(ShowLight.rest), lessThan(at(ShowLight.usual)));
    expect(at(ShowLight.peak), 1.0);
  });

  test('quiet, usual and full are far apart', () {
    double at(ShowLight l, int n) =>
        TorchFollow().step(on: true, light: l, steps: n);
    expect(at(ShowLight.calm, steps), 0.125);
    expect(at(ShowLight.usual, steps), 0.25);
    expect(at(ShowLight.full, steps), 0.5);
    expect(at(ShowLight.peak, steps), 1.0);
  });

  test('a lamp with few steps still lights on every step', () {
    for (var n = 2; n <= 8; n++) {
      for (final l in ShowLight.values) {
        expect(TorchFollow().step(on: true, light: l, steps: n), greaterThan(0),
            reason: '$l $n');
      }
    }
  });

  test('the light is on exactly when asked, whatever the brightness does', () {
    final follow = TorchFollow();
    var flips = 0, wasOn = false;
    for (var i = 0; i < 400; i++) {
      final want = (i ~/ 25).isOdd;
      // The brightness step changes on every frame: no toggle may come of it.
      final level = follow.step(
        on: want,
        light: ShowLight.values[i % ShowLight.values.length],
        steps: steps,
      );
      expect(level > 0, want, reason: '$i');
      if ((level > 0) != wasOn) flips++;
      wasOn = level > 0;
    }
    expect(flips, 15);
  });

  test('the strength is held while lit and taken again at the next on', () {
    final follow = TorchFollow();
    final first = follow.step(on: true, light: ShowLight.usual, steps: steps);
    expect(follow.step(on: true, light: ShowLight.full, steps: steps), first);
    follow.step(on: false, light: ShowLight.full, steps: steps);
    expect(follow.step(on: true, light: ShowLight.peak, steps: steps), 1.0);
  });

  test('a punch lifts a lit torch to full and never lights or darkens it', () {
    final follow = TorchFollow();
    double go(bool on, {bool punch = false}) => follow.step(
        on: on, light: ShowLight.usual, steps: steps, punch: punch);
    expect(go(false, punch: true), 0);
    expect(go(true), 0.25);
    expect(go(true, punch: true), 1.0);
    expect(go(true), 1.0, reason: 'no fall while lit');
    expect(go(false), 0);
    expect(go(true), 0.25);
  });

  test('a punch does not beat the heat cut', () {
    expect(
        TorchFollow().step(
            on: true,
            light: ShowLight.usual,
            steps: steps,
            heatOk: false,
            punch: true),
        0);
  });

  test('the heat cut wins', () {
    final follow = TorchFollow();
    follow.step(on: true, light: ShowLight.full, steps: steps);
    expect(
      follow.step(on: true, light: ShowLight.full, steps: steps, heatOk: false),
      0,
    );
  });
}

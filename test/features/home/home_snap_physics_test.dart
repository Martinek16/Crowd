import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/home/home_screen.dart';

/// Home must never come to rest half-collapsed: the wordmark would sit
/// mid-colour over a half-rounded sheet. These are the four cases that decide
/// it — a nudge each way, and a fling that has business past the collapse.
void main() {
  const snap = 560.0;
  // The parent matters: it is what decides where a fling would land on its own,
  // which is the signal the snap reads before overriding anything.
  const physics = HomeSnapPhysics(snap: snap, parent: ClampingScrollPhysics());

  ScrollMetrics at(double pixels) => FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: 1200,
    pixels: pixels,
    viewportDimension: 844,
    axisDirection: AxisDirection.down,
    devicePixelRatio: 3,
  );

  double? restOf(double pixels, double velocity) => physics
      .createBallisticSimulation(at(pixels), velocity)
      ?.x(double.infinity);

  test('a nudge down finishes the collapse', () {
    expect(restOf(40, 300), closeTo(snap, 1));
  });

  test('a nudge up unwinds it again', () {
    expect(restOf(snap - 40, -300), closeTo(0, 1));
  });

  test('released still, it falls to the nearer end', () {
    expect(restOf(snap * 0.2, 0), closeTo(0, 1));
    expect(restOf(snap * 0.8, 0), closeTo(snap, 1));
  });

  test('a fling meant for the cards is left alone', () {
    // Thrown hard from just inside the collapse: it must not be cut short at
    // the collapse's own end.
    final rest = restOf(snap - 20, 4000);
    expect(rest, isNotNull);
    expect(rest, greaterThan(snap));
  });
}

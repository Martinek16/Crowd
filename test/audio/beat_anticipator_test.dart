import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/beat_anticipator.dart';

BeatAnticipator _on({Map<String, dynamic> extra = const {}}) =>
    BeatAnticipator()..applyRemoteConfig({'ant_enabled': 1, ...extra});

/// Runs a locked 120 BPM grid (500 ms beats) at [fps] and counts the fires,
/// recording how far before each real beat the fire landed.
({int fires, List<double> earlyMs}) _run(
  BeatAnticipator a, {
  int beats = 20,
  double bpm = 120,
  double fps = 60,
  bool locked = true,
}) {
  final beatMs = 60000.0 / bpm;
  final frameMs = 1000.0 / fps;
  final earlyMs = <double>[];
  var fires = 0;
  var t = 0.0;
  final end = beats * beatMs;
  var prevToNext = beatMs;
  while (t < end) {
    final phaseMs = t % beatMs;
    final toNext = beatMs - phaseMs;
    // Reactive edge: the frame on which the beat actually lands.
    final reactive = toNext > prevToNext;
    if (a.step(
      msToNextBeat: locked ? toNext : 0,
      nowMs: t,
      locked: locked,
      reactiveEdge: reactive,
    )) {
      fires++;
      earlyMs.add(toNext);
    }
    prevToNext = toNext;
    t += frameMs;
  }
  return (fires: fires, earlyMs: earlyMs);
}

void main() {
  group('BeatAnticipator — flag off is bit-exact legacy', () {
    test('disabled passes the reactive edge straight through', () {
      final a = BeatAnticipator();
      expect(a.enabled, isFalse);
      for (final reactive in [true, false, true, true]) {
        expect(
            a.step(
                msToNextBeat: 10,
                nowMs: 1000,
                locked: true,
                reactiveEdge: reactive),
            reactive);
      }
    });

    test('disabled ignores the grid entirely (no anticipated fires)', () {
      final a = BeatAnticipator();
      // Beat is 5 ms away — an enabled anticipator would fire; disabled must not.
      expect(
          a.step(
              msToNextBeat: 5, nowMs: 0, locked: true, reactiveEdge: false),
          isFalse);
    });
  });

  group('BeatAnticipator — anticipation', () {
    test('fires once per beat, ahead of it, and swallows the echo', () {
      final a = _on();
      final r = _run(a, beats: 20);
      // Exactly one fire per beat — no doubles from the reactive echo.
      expect(r.fires, inInclusiveRange(19, 20));
      // Every fire landed BEFORE the beat, within the lead window.
      for (final e in r.earlyMs) {
        expect(e, greaterThan(0.0));
        expect(e, lessThanOrEqualTo(75.0 + 1e-9));
      }
      // And meaningfully early — that is the whole point.
      final avg = r.earlyMs.reduce((x, y) => x + y) / r.earlyMs.length;
      expect(avg, greaterThan(40.0));
    });

    test('a shorter lead fires later, a zero lead falls back to reactive', () {
      final short = _run(_on(extra: {'ant_lead_ms': 20}), beats: 20);
      final avgShort =
          short.earlyMs.reduce((x, y) => x + y) / short.earlyMs.length;
      expect(avgShort, lessThan(20.0 + 1e-9));
      expect(short.fires, inInclusiveRange(19, 20));

      // lead 0: nothing can be "<= 0 ms away" before the beat, so the
      // reactive path carries it — still one fire per beat, never zero.
      final none = _run(_on(extra: {'ant_lead_ms': 0}), beats: 20);
      expect(none.fires, inInclusiveRange(19, 20));
    });

    test('lead is clamped to 150 ms', () {
      final a = _on(extra: {'ant_lead_ms': 9999});
      expect(a.leadMs, 150.0);
    });

    test('unlocked grid falls back to reactive firing (never silent)', () {
      final r = _run(_on(), beats: 20, locked: false);
      expect(r.fires, inInclusiveRange(19, 20),
          reason: 'EVERY-BEAT: an untrusted grid must still show every beat');
    });

    test('holds up at 180 BPM without double-firing', () {
      // 333 ms beats vs a 75 ms lead and a 120 ms min gap.
      final r = _run(_on(), beats: 30, bpm: 180);
      expect(r.fires, inInclusiveRange(29, 30));
    });

    test('min gap blocks a double fire from a jittering grid', () {
      final a = _on(extra: {'ant_min_gap_ms': 200});
      expect(
          a.step(
              msToNextBeat: 10, nowMs: 1000, locked: true, reactiveEdge: false),
          isTrue);
      // A second candidate 50 ms later must be refused.
      expect(
          a.step(
              msToNextBeat: 10, nowMs: 1050, locked: true, reactiveEdge: true),
          isFalse);
      // Past the gap it is allowed again.
      expect(
          a.step(
              msToNextBeat: 10, nowMs: 1400, locked: true, reactiveEdge: false),
          isTrue);
    });

    test('reset clears fire/echo state so the next session starts clean', () {
      final a = _on();
      expect(
          a.step(
              msToNextBeat: 10, nowMs: 1000, locked: true, reactiveEdge: false),
          isTrue);
      a.reset();
      // Without reset the min gap would swallow this; after reset it fires.
      expect(
          a.step(
              msToNextBeat: 10, nowMs: 1010, locked: true, reactiveEdge: false),
          isTrue);
    });

    // issue-112: telemetry needs to know which edges were anticipated.
    test('lastFireAnticipated: true for an early fire, false for reactive', () {
      final a = _on();
      expect(a.lastFireAnticipated, isFalse);
      expect(
          a.step(msToNextBeat: 50, nowMs: 1000, locked: true, reactiveEdge: false),
          isTrue);
      expect(a.lastFireAnticipated, isTrue);
      // Unlocked reactive fire.
      expect(
          a.step(msToNextBeat: 0, nowMs: 2000, locked: false, reactiveEdge: true),
          isTrue);
      expect(a.lastFireAnticipated, isFalse);
      // Locked, beat far away, reactive fallback.
      a.step(msToNextBeat: 50, nowMs: 3000, locked: true, reactiveEdge: false);
      expect(a.lastFireAnticipated, isTrue);
      expect(
          a.step(msToNextBeat: 400, nowMs: 4000, locked: true, reactiveEdge: true),
          isTrue);
      expect(a.lastFireAnticipated, isFalse);
      a.step(msToNextBeat: 50, nowMs: 5000, locked: true, reactiveEdge: false);
      a.reset();
      expect(a.lastFireAnticipated, isFalse);
    });

    test('lastFireAnticipated stays false when disabled', () {
      final a = BeatAnticipator();
      expect(
          a.step(msToNextBeat: 50, nowMs: 1000, locked: true, reactiveEdge: true),
          isTrue);
      expect(a.lastFireAnticipated, isFalse);
    });
  });
}

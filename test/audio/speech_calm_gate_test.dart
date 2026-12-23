import 'package:crowd/audio/speech_calm_gate.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drives the gate at 50 Hz.
class _Run {
  _Run([Map<String, dynamic> cfg = const {'scg_enabled': 1}]) {
    gate.applyRemoteConfig(cfg);
  }
  final gate = SpeechCalmGate();
  double now = 0;

  /// Milliseconds until the gate first stood on [until], or -1.
  double play(double seconds,
      {double sureness = 1, double? conf = 1, double? chroma, CalmStep? until}) {
    final from = now;
    var at = -1.0;
    for (; now < from + seconds * 1000; now += 20) {
      final s = gate.update(
          nowMs: now, sureness: sureness, beatConf: conf, chromaEntropy: chroma);
      if (at < 0 && s == until) at = now - from;
    }
    return at;
  }
}

void main() {
  test('scg_first_hold_ms: unsure and then clear never ends in a hold', () {
    final r = _Run(const {'scg_enabled': 1, 'scg_first_hold_ms': 8000});
    r.play(6, sureness: 0.3, conf: 0.3);
    expect(r.play(20, sureness: 0.9, conf: 0.9, until: CalmStep.hold), -1);
    expect(r.gate.step, CalmStep.none);
  });

  test('scg_first_hold_ms: a model unsure for its first seconds holds nothing',
      () {
    final r = _Run(const {'scg_enabled': 1, 'scg_first_hold_ms': 8000});
    expect(r.play(6, sureness: 0.3, conf: 0.3, until: CalmStep.hold), -1);
    // Talking that goes on still closes it.
    expect(r.play(6, sureness: 0.1, conf: 0.1, until: CalmStep.hold),
        lessThan(3000));
  });

  test('scg_open_conf: a model alone, sure for a second, ends a hold', () {
    final r = _Run(const {'scg_enabled': 1, 'scg_open_conf': 0.7})..play(20);
    r.play(10, sureness: 0.1, conf: 0.1);
    expect(r.gate.step, CalmStep.hold);
    expect(r.play(5, sureness: 0.3, conf: 0.8, until: CalmStep.none),
        inInclusiveRange(900, 1100));
    // Without the key the same stays shut.
    final s = _Run()..play(20);
    s.play(10, sureness: 0.1, conf: 0.1);
    expect(s.play(5, sureness: 0.3, conf: 0.8, until: CalmStep.none), -1);
  });

  test('off by default: never steps down', () {
    final r = _Run(const {});
    r.play(20, sureness: 0, conf: null);
    expect(r.gate.enabled, isFalse);
    expect(r.gate.step, CalmStep.none);
  });

  test('music with a beat is left alone for as long as it plays', () {
    final r = _Run();
    expect(r.play(120, sureness: 0.8, conf: 0.8, until: CalmStep.slow), -1);
    expect(r.gate.step, CalmStep.none);
  });

  test('one measure alone does not close it', () {
    // The model is unsure in a waltz; the tempo measure is not.
    final r = _Run()..play(10);
    expect(r.play(30, sureness: 1, conf: 0.25, until: CalmStep.hold), -1);
    // And the other way round.
    final s = _Run()..play(10);
    expect(s.play(30, sureness: 0.25, conf: 1, until: CalmStep.hold), -1);
  });

  test('talking after music closes it within 4 s, not at once', () {
    final r = _Run()..play(20);
    final at = r.play(10, sureness: 0.1, conf: 0.1, until: CalmStep.hold);
    expect(at, inInclusiveRange(2000, 4000));
    expect(r.gate.step, CalmStep.hold);
  });

  test('a short doubt closes nothing', () {
    final r = _Run()..play(20);
    r.play(1.5, sureness: 0.1, conf: 0.1);
    expect(r.play(10, until: CalmStep.hold), -1);
    expect(r.gate.step, CalmStep.none);
  });

  test('a show that starts in talking is held within half a second', () {
    final r = _Run();
    // The tempo measure starts at 1 before it has heard anything.
    r.play(1, sureness: 1, conf: null);
    final at = r.play(5, sureness: 0.1, conf: 0.1, until: CalmStep.hold);
    expect(at, lessThan(1500));
  });

  test('a clear beat opens it within a second and a half', () {
    final r = _Run()
      ..play(20)
      ..play(10, sureness: 0.1, conf: 0.1);
    expect(r.play(5, until: CalmStep.none), inInclusiveRange(600, 1500));
  });

  test('a half-sure beat opens it to the slow pace only', () {
    final r = _Run()
      ..play(20)
      ..play(10, sureness: 0.1, conf: 0.1)
      ..play(4, sureness: 0.72, conf: 0.72);
    expect(r.gate.step, CalmStep.slow);
    r.play(3, sureness: 0.85, conf: 0.85);
    expect(r.gate.step, CalmStep.none);
  });

  test('a level near the limit does not flap', () {
    final r = _Run()..play(20);
    var changes = 0;
    var last = r.gate.step;
    for (var i = 0; i < 60; i++) {
      r.play(1, sureness: i.isEven ? 0.55 : 0.68, conf: i.isEven ? 0.55 : 0.68);
      if (r.gate.step != last) changes++;
      last = r.gate.step;
    }
    expect(changes, lessThanOrEqualTo(1));
  });

  test('without the model the tempo measure decides alone', () {
    final r = _Run()..play(30, conf: null);
    expect(r.gate.step, CalmStep.none);
    r.play(6, sureness: 0.1, conf: null);
    expect(r.gate.step, CalmStep.hold);
  });

  test('a model that names no tempo says "no beat"', () {
    final r = _Run()..play(20);
    // It answered a moment ago; now it finds nothing and the other is torn.
    r.play(6, sureness: 0.7, conf: null);
    expect(r.gate.step, isNot(CalmStep.none));
  });

  group('noise and a speech classifier only make it quicker', () {
    const torn = 0.55; // between the two limits
    test('chroma', () {
      final r = _Run()..play(20);
      r.play(10, sureness: torn, conf: torn, chroma: 0.5);
      expect(r.gate.step, CalmStep.slow);
      final n = _Run()..play(20);
      n.play(10, sureness: torn, conf: torn, chroma: 0.95);
      expect(n.gate.step, CalmStep.hold);
    });

    test('speechScore (the place for YAMNet)', () {
      final r = _Run()..play(20);
      r.gate.speechScore = (_) => 0.9;
      r.play(10, sureness: torn, conf: torn);
      expect(r.gate.step, CalmStep.hold);
      // A wrong "speech" never stops music with a clear beat.
      final m = _Run()..gate.speechScore = (_) => 1.0;
      expect(m.play(60, until: CalmStep.hold), -1);
      // No answer is no answer.
      final q = _Run()..gate.speechScore = (_) => null;
      q.play(20);
      q.play(10, sureness: torn, conf: torn);
      expect(q.gate.step, CalmStep.slow);
    });
  });

  test('a first hit opens it at once; if it was a word it closes again', () {
    final r = _Run()
      ..play(20)
      ..play(10, sureness: 0.1, conf: 0.1);
    r.gate.openForHit(r.now);
    expect(r.gate.step, CalmStep.none);
    r.play(3, sureness: 0.1, conf: 0.1);
    expect(r.gate.step, CalmStep.none, reason: 'the measures look back');
    expect(r.gate.awaitsProof(r.now), isTrue);
    r.gate.hitWasNone();
    r.play(0.1, sureness: 0.1, conf: 0.1);
    expect(r.gate.step, CalmStep.hold);
  });

  test('a hit is proven by a beat, and doubted for 6 s at most', () {
    final r = _Run()
      ..play(20)
      ..play(10, sureness: 0.1, conf: 0.1);
    expect(r.gate.awaitsProof(r.now), isFalse);
    r.gate.openForHit(r.now);
    expect(r.gate.awaitsProof(r.now), isTrue);
    r.play(1.5);
    expect(r.gate.awaitsProof(r.now), isFalse);
    // Neither sure nor lost: the safety net is back after 6 s.
    r.play(10, sureness: 0.1, conf: 0.1);
    r.gate.openForHit(r.now);
    r.play(6.1, sureness: 0.68, conf: 0.68);
    expect(r.gate.awaitsProof(r.now), isFalse);
    expect(r.gate.step, CalmStep.none);
  });

  test('broken numbers read as no evidence, and never throw', () {
    final r = _Run()..play(20);
    r.play(6, sureness: double.nan, conf: double.nan, chroma: double.nan);
    expect(r.gate.score.isFinite, isTrue);
    r.play(6, sureness: double.infinity, conf: -5);
    expect(r.gate.score, inInclusiveRange(0, 1));
  });

  test('a clock that stands or jumps back does not break it', () {
    final r = _Run()..play(20);
    for (final t in [20000.0, 20000.0, 19000.0, 19020.0, 90000.0]) {
      r.gate.update(nowMs: t, sureness: 1, beatConf: 1);
    }
    expect(r.gate.step, CalmStep.none);
  });

  test('switching it off and on starts it anew', () {
    final r = _Run()
      ..play(20)
      ..play(10, sureness: 0.1, conf: 0.1);
    r.gate.applyRemoteConfig({'scg_enabled': 0});
    expect(r.gate.step, CalmStep.none);
    r.play(5, sureness: 0, conf: 0);
    expect(r.gate.step, CalmStep.none);
  });
}

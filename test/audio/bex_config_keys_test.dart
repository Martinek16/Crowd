import 'dart:math';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/beat_explanation.dart';
import 'package:flutter_test/flutter_test.dart';

/// §12.4 — every remote key gets a test that sets it to a NON-DEFAULT value and
/// asserts an observable difference.
///
/// A value in the database is not evidence that anything reads it. These nine
/// keys are about to be switched on in the field one at a time, and each one
/// here changes a number that can be seen from outside the module.
BeatExplanation _bex([Map<String, dynamic> cfg = const <String, dynamic>{}]) =>
    BeatExplanation()
      ..applyRemoteConfig(<String, dynamic>{'bex_enabled': 1, ...cfg});

List<(int, double)> _kick(double bpm, int spanUs,
    {bool hats = false, int jitterUs = 0, int seed = 1}) {
  final rng = Random(seed);
  final beat = (60000000 / bpm).round();
  final out = <(int, double)>[];
  for (var k = 0; k * beat < spanUs; k++) {
    final j = jitterUs == 0 ? 0 : rng.nextInt(2 * jitterUs) - jitterUs;
    out.add((k * beat + j, 0.833));
    if (hats) out.add((k * beat + beat ~/ 2 + j, 0.498));
  }
  return out;
}

BeatExplanationResult? _feed(BeatExplanation e, List<(int, double)> ev,
    {int? decideAt}) {
  for (final (t, s) in ev) {
    e.addAttack(t, strength: s);
  }
  return e.best(decideAt ?? ev.last.$1);
}

/// First decision index at which the answer became takeable, or -1.
int _firstTakeover(BeatExplanation e, List<(int, double)> ev, int spanUs) {
  var i = 0;
  var decisions = 0;
  for (var t = 0; t < spanUs; t += 250000) {
    while (i < ev.length && ev[i].$1 <= t) {
      e.addAttack(ev[i].$1, strength: ev[i].$2);
      i++;
    }
    final r = e.best(t);
    decisions++;
    if (r != null && r.stable) return decisions;
  }
  return -1;
}

void main() {
  const span = 30000000;

  group('§12.4 — each bex_* key is READ, shown by an observable difference', () {
    test('bex_enabled: 0 answers nothing, 1 answers', () {
      final off = BeatExplanation();
      for (final (t, s) in _kick(120, span)) {
        off.addAttack(t, strength: s);
      }
      expect(off.best(span), isNull);
      expect(_feed(_bex(), _kick(120, span)), isNotNull);
    });

    test('bex_window_ms: a short window forgets the old tempo sooner', () {
      // 120 BPM for 12 s, then 150. With a 4 s window the old tempo is gone by
      // 17 s; with 16 s it is still in there and still wins.
      final ev = <(int, double)>[
        ..._kick(120, 12000000),
        ...<(int, double)>[
          for (final (t, s) in _kick(150, 5000000)) (t + 12000000, s),
        ],
      ];
      final short = _feed(_bex(<String, dynamic>{'bex_window_ms': 4000}), ev)!;
      final long = _feed(_bex(<String, dynamic>{'bex_window_ms': 16000}), ev)!;
      expect(short.bpm, closeTo(150, 4), reason: 'short ${short.bpm}');
      expect((long.bpm - short.bpm).abs(), greaterThan(5),
          reason: 'long ${long.bpm} against short ${short.bpm}');
    });

    test('bex_sigma: the prior moves the pick between two legal octaves', () {
      // Plain 60 BPM kicks. 60 explains every event and fills every slot
      // (F = 1.0); 120 explains them all but leaves half its slots empty
      // (F = 0.67). Which one wins is therefore the PRIOR's decision, and
      // nothing else's — a wide prior keeps 60, a narrow one pulls to 120.
      final ev = _kick(60, span);
      final wide = _feed(_bex(<String, dynamic>{'bex_sigma': 2.0}), ev)!;
      final narrow = _feed(_bex(<String, dynamic>{'bex_sigma': 0.35}), ev)!;
      expect((wide.bpm - narrow.bpm).abs(), greaterThan(1),
          reason: 'sigma 2.0 -> ${wide.bpm}, sigma 0.35 -> ${narrow.bpm}');
    });

    test('bex_tol_div: a tighter tolerance explains fewer jittered events', () {
      final ev = _kick(120, span, jitterUs: 25000, seed: 5);
      final wide = _feed(_bex(<String, dynamic>{'bex_tol_div': 6}), ev)!;
      final tight = _feed(_bex(<String, dynamic>{'bex_tol_div': 24}), ev)!;
      expect(tight.precision, lessThan(wide.precision),
          reason: 'wide ${wide.precision}, tight ${tight.precision}');
    });

    test('bex_min_events: a high minimum stays silent on a short stream', () {
      final ev = _kick(120, 4000000); // 8 events
      expect(_feed(_bex(<String, dynamic>{'bex_min_events': 32}), ev), isNull);
      expect(_feed(_bex(<String, dynamic>{'bex_min_events': 4}), ev), isNotNull);
    });

    test('bex_stable_n: fewer decisions means an earlier takeover', () {
      final ev = _kick(120, span);
      final quick = _firstTakeover(
          _bex(<String, dynamic>{'bex_stable_n': 2}), ev, span);
      final slow = _firstTakeover(
          _bex(<String, dynamic>{'bex_stable_n': 16}), ev, span);
      expect(quick, greaterThan(0));
      expect(slow, greaterThan(quick),
          reason: 'n=2 at $quick, n=16 at $slow');
    });

    test('bex_stable_tol: a drifting tempo is stable only inside the band', () {
      // 120 BPM ramping to 160 over 30 s. Across the eight decisions the
      // stability rule looks at — two seconds — the tempo moves about 2.7 %,
      // which a 0.5 % band rejects and a 5 % band accepts.
      final ev = <(int, double)>[];
      var t = 0;
      var k = 0;
      while (t < span) {
        final bpm = 120.0 + 40.0 * (t / span);
        ev.add((t, 0.833));
        t += (60000000 / bpm).round();
        k++;
      }
      expect(k, greaterThan(50));
      final tight = _firstTakeover(
          _bex(<String, dynamic>{'bex_stable_tol': 0.005}), ev, span);
      final loose = _firstTakeover(
          _bex(<String, dynamic>{'bex_stable_tol': 0.05}), ev, span);
      expect(loose, greaterThan(0), reason: 'a loose band must take over');
      expect(tight == -1 || tight > loose, isTrue,
          reason: 'tight $tight, loose $loose');
    });

    test('bex_score_floor: a high floor refuses material a low one accepts', () {
      final ev = _kick(120, span, hats: true); // score ~0.64
      final low = _firstTakeover(
          _bex(<String, dynamic>{'bex_score_floor': 0.30}), ev, span);
      final high = _firstTakeover(
          _bex(<String, dynamic>{'bex_score_floor': 0.90}), ev, span);
      expect(low, greaterThan(0));
      expect(high, -1, reason: 'floor 0.90 took over at $high');
    });

    test('bex_tempo_src: the fused tempo follows the measure only when set',
        () {
      // The same stream twice through the analyser: 97.5 BPM of kicks with the
      // native bank claiming 200.0, which is session f7101a34.
      double run(bool on) {
        final a = AudioAnalyzer();
        a.applyRemoteConfig(<String, dynamic>{
          'bex_enabled': 1,
          'bex_tempo_src': on ? 1 : 0,
        });
        var nextBeatUs = 0;
        var bpm = 0.0;
        for (var tMs = 0; tMs < 40000; tMs += 21) {
          final isBeat = tMs * 1000 >= nextBeatUs;
          if (isBeat) nextBeatUs += 615384;
          bpm = a
              .analyze(AudioFeatures(
                env: 0.5,
                onset: isBeat ? 0.95 : 0.05,
                bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
                rms: 0.25,
                peak: 0.6,
                timestamp: tMs,
                spectralCentroid: 0.4,
                nativeTempoBpm: 200.0,
                nativeTempoConf: 0.9,
                nativeOsf: isBeat ? 0.95 : 0.05,
              ))
              .bpm;
        }
        return bpm;
      }

      expect(run(true), closeTo(97.5, 1.0));
      expect((run(false) - 97.5).abs(), greaterThan(1.0));
    });
  });
}

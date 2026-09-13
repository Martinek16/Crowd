import 'package:crowd/audio/attack_detector.dart';
import 'package:flutter_test/flutter_test.dart';

/// §14.-1: each of these was confirmed to fall when the clause it names is
/// removed from the detector. Written to break it, not to confirm it.

const int _hopUs = 10667; // 512 samples at 48 kHz, the real frame

AttackDetector _on() => AttackDetector()
  ..applyRemoteConfig(<String, dynamic>{'atk_enabled': 1.0});

/// Feeds a shape and returns every attack it confirmed.
List<AttackEvent> _run(AttackDetector d, List<double> osf) {
  final out = <AttackEvent>[];
  for (var i = 0; i < osf.length; i++) {
    final e = d.ingest(tUs: i * _hopUs, osf: osf[i]);
    if (e != null) out.add(e);
  }
  return out;
}

/// Quiet, then one spike at [at], then quiet again.
List<double> _click({int at = 10, double peak = 0.8, double floorOsf = 0.05}) =>
    <double>[
      for (var i = 0; i < 24; i++) i == at ? peak : floorOsf,
    ];

void main() {
  group('the four clauses', () {
    test('a clean click is one attack, timestamped where the sound was', () {
      final events = _run(_on(), _click(at: 10));
      expect(events.length, 1);
      // The frame it happened on, not the frame three later that confirmed it.
      expect(events.first.tUs, 10 * _hopUs);
      expect(events.first.strength, closeTo(0.8, 0.001));
    });

    test('1. under the absolute floor: nothing, however sharp', () {
      // The exact same SHAPE, scaled down. Every relative clause still passes —
      // a 0.20 spike on a 0.012 background is 16x the median, a local maximum,
      // and it decays. Only the floor rejects it, and without the floor a clean
      // room produced 2.6 of these per second.
      expect(_run(_on(), _click(peak: 0.20, floorOsf: 0.012)), isEmpty);
      expect(_run(_on(), _click(peak: 0.26, floorOsf: 0.012)), hasLength(1));
    });

    test('2. no local maximum: a plateau is not an attack', () {
      // Loud, well over the floor, well over the median, but flat: the OSF
      // steps up and stays there. That is a fader move, not a hit.
      final osf = <double>[
        for (var i = 0; i < 8; i++) 0.05,
        for (var i = 0; i < 16; i++) 0.8,
      ];
      expect(_run(_on(), osf), isEmpty);
    });

    test('2. a two-frame flat top is one attack, on its FIRST frame', () {
      // Ties break towards the earlier frame, so a hit whose peak spans two
      // frames reports where the sound arrived. Breaking them the other way
      // reports it a frame late for no reason, and a longer flat top would
      // report it later still.
      final osf = <double>[
        for (var i = 0; i < 8; i++) 0.05,
        0.8, 0.8,
        for (var i = 0; i < 12; i++) 0.05,
      ];
      final events = _run(_on(), osf);
      expect(events, hasLength(1));
      expect(events.first.tUs, 8 * _hopUs);
    });

    test('2. a louder frame within three rejects the earlier one', () {
      // Two hits 2 frames apart, the second louder. The first is not a local
      // maximum and must not be reported: otherwise a single drum whose
      // envelope wobbles on the way up is two attacks, and 334 ms apart is
      // exactly where §4.3's density guard starts counting.
      final osf = <double>[
        for (var i = 0; i < 8; i++) 0.05,
        0.6, 0.05, 0.9,
        for (var i = 0; i < 8; i++) 0.05,
      ];
      final events = _run(_on(), osf);
      expect(events, hasLength(1));
      expect(events.first.tUs, 10 * _hopUs, reason: 'reported the smaller one');
    });

    test('3. not above the recent median: a spike on a loud bed', () {
      // 0.9 against a 0.7 bed is 1.29x — under the 1.6x margin. Loud, sharp,
      // decaying, and still not an event: in a dense passage everything is a
      // local maximum.
      //
      // The decay is real here, and deliberately so. With the bed continuing
      // after the spike, clause 4 rejects it first and clause 3 is never
      // reached — which is how this test passed with the median margin removed.
      final osf = <double>[
        for (var i = 0; i < 8; i++) 0.7,
        0.9,
        for (var i = 0; i < 8; i++) 0.2,
      ];
      expect(_run(_on(), osf), isEmpty);

      // On a 0.7 bed NO spike can clear 1.6x — the OSF is capped at 1.0 — and
      // that is the rule working, not a hole in it: in a dense passage
      // everything is a local maximum and nothing is an event. Drop the bed to
      // 0.3 and the same spike is an attack.
      final loud = <double>[
        for (var i = 0; i < 8; i++) 0.3,
        0.95,
        for (var i = 0; i < 8; i++) 0.2,
      ];
      expect(_run(_on(), loud), hasLength(1));
    });

    test('3. MEDIAN, not mean: a quiet hit soon after a loud one still counts',
        () {
      // The five frames behind the second hit contain the first one. A mean
      // would carry that spike into the threshold — 0.22 against a real
      // background of 0.05 — and the quieter hit would be swallowed. A median
      // ignores it, which is the entire reason §4.3 says median.
      //
      // Musically this is a snare after a kick, or the second of a flam: the
      // failure mode is a detector that goes deaf for 50 ms after every loud
      // event.
      final osf = <double>[
        for (var i = 0; i < 8; i++) 0.05,
        0.9, 0.05, 0.05, 0.05,
        0.3,
        for (var i = 0; i < 8; i++) 0.05,
      ];
      final events = _run(_on(), osf);
      expect(events, hasLength(2), reason: 'the quiet hit was swallowed');
      expect(events[0].tUs, 8 * _hopUs);
      expect(events[1].tUs, 12 * _hopUs);
    });

    test('4. no decay: the onset of a sustained note is not an attack', () {
      // Rises sharply — a bowed string, an organ stab, a held chord — and stays
      // up. This is the clause a rise-time test cannot replace: a dry drum
      // rises inside one frame too, so rise speed separates nothing.
      final osf = <double>[
        for (var i = 0; i < 8; i++) 0.05,
        0.9, 0.88, 0.86, 0.84, 0.82, 0.80, 0.78, 0.76,
      ];
      expect(_run(_on(), osf), isEmpty);
    });

    test('4. the decay may arrive on any of the next three frames', () {
      for (final k in <int>[1, 2, 3]) {
        final osf = <double>[
          for (var i = 0; i < 8; i++) 0.05,
          0.9,
          for (var i = 1; i <= 4; i++) i < k ? 0.7 : 0.1,
          for (var i = 0; i < 8; i++) 0.05,
        ];
        expect(_run(_on(), osf), hasLength(1), reason: 'decay at k=$k');
      }
      // And not on the fourth: the lookahead is what sets the latency budget.
      final late = <double>[
        for (var i = 0; i < 8; i++) 0.05,
        0.9, 0.7, 0.7, 0.7, 0.1,
        for (var i = 0; i < 8; i++) 0.05,
      ];
      expect(_run(_on(), late), isEmpty);
    });
  });

  group('lifecycle', () {
    test('disabled by default: the module is compiled in and mute', () {
      expect(AttackDetector().enabled, isFalse);
      expect(_run(AttackDetector(), _click()), isEmpty);
    });

    test('nothing fires before the buffer has a past AND a future', () {
      // A click in the first frames cannot be judged: there is no median behind
      // it and no decay in front. Reporting one anyway would make every session
      // start with a swap.
      final d = _on();
      expect(d.ingest(tUs: 0, osf: 0.9), isNull);
      expect(d.ingest(tUs: _hopUs, osf: 0.9), isNull);
    });

    test('reset empties the buffer, it does not just forget the numbers', () {
      // A detector that kept a full buffer across a reset would judge the first
      // frames of the new session against the last frames of the old one — a
      // median from a different room, and an attack reported before the new
      // session has three frames of future to confirm it with.
      final d = _on();
      _run(d, <double>[for (var i = 0; i < 12; i++) 0.05]);
      d.reset();

      // A spike on the very first frame of the new session has no past. With a
      // buffer that survived the reset it acquires one — five frames of the old
      // room — and is reported three frames later. With a cleared buffer it is
      // never a candidate at all, because by the time there are nine frames it
      // has already slid past the candidate slot.
      for (var i = 0; i < 12; i++) {
        expect(d.ingest(tUs: i * _hopUs, osf: i == 0 ? 0.9 : 0.05), isNull,
            reason: 'frame $i judged against the previous session');
      }
    });

    test('config is clamped, and a missing key leaves the default', () {
      final d = AttackDetector()
        ..applyRemoteConfig(<String, dynamic>{
          'atk_enabled': 1.0,
          'atk_floor': 9.0,
          'atk_median_mult': 0.1,
          'atk_decay_frac': 0.0,
        });
      // floor clamped to 1.0 — nothing can reach it.
      expect(_run(d, _click(peak: 0.99)), isEmpty);

      // The clamp that is actually observable: atk_decay_frac 0.0 means "decay
      // below zero", which nothing ever does, so an unclamped module would go
      // permanently silent on one bad remote value. Clamped to 0.1 it still
      // works. (The atk_floor clamp is defensive only — 9.0 and a clamped 1.0
      // both mute the module, so no test can tell them apart, and CLAUDE.md
      // asks for the clamp regardless.)
      final decayZero = AttackDetector()
        ..applyRemoteConfig(<String, dynamic>{
          'atk_enabled': 1.0,
          'atk_decay_frac': 0.0,
        });
      expect(_run(decayZero, _click()), hasLength(1));

      // A config that mentions nothing must not silently disable the module.
      final e = _on()..applyRemoteConfig(<String, dynamic>{'unrelated': 1.0});
      expect(e.enabled, isTrue);
      expect(_run(e, _click()), hasLength(1));
    });
  });
}

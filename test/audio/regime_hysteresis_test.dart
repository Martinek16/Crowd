import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/regime_hysteresis.dart';

const _thresh = 0.15; // kChainResetBpmConf

RegimeHysteresis _enabled({Map<String, dynamic> extra = const {}}) {
  final h = RegimeHysteresis();
  h.applyRemoteConfig({'rgm_hyst_enabled': 1, ...extra});
  return h;
}

/// Drives [h] with one sample per [stepMs] over [conf] values, returning the
/// decision sequence. Time starts at [t0].
List<bool> _run(RegimeHysteresis h, List<double> conf,
    {double stepMs = 100, double t0 = 0}) {
  final out = <bool>[];
  for (var i = 0; i < conf.length; i++) {
    out.add(h.update(
        bpmConf: conf[i], threshold: _thresh, nowMs: t0 + i * stepMs));
  }
  return out;
}

void main() {
  group('RegimeHysteresis — flag off', () {
    test('disabled = raw compare frame-by-frame (adversarial hover)', () {
      final h = RegimeHysteresis();
      // Hovering right at the line — worst case for flapping.
      final conf = [0.14, 0.16, 0.15, 0.149, 0.151, 0.0, 0.9, 0.1499];
      final got = _run(h, conf);
      expect(got, conf.map((c) => c >= _thresh).toList());
    });

    test('disabled mirrors raw so a mid-session enable starts from reality',
        () {
      final h = RegimeHysteresis();
      h.update(bpmConf: 0.8, threshold: _thresh, nowMs: 0);
      expect(h.chainSide, isTrue);
      // Enable mid-session: committed side is the live raw side, so the next
      // frame does not force a spurious 1.5 s textural takeover.
      h.applyRemoteConfig({'rgm_hyst_enabled': 1});
      expect(h.update(bpmConf: 0.8, threshold: _thresh, nowMs: 100), isTrue);
    });
  });

  group('RegimeHysteresis — transitions', () {
    test('starts on the textural side', () {
      final h = _enabled();
      // conf above threshold but below threshold+delta → stays textural forever.
      for (var t = 0.0; t < 20000; t += 100) {
        expect(h.update(bpmConf: 0.17, threshold: _thresh, nowMs: t), isFalse);
      }
    });

    test('textural→chain needs threshold+delta sustained for hyst_ms', () {
      final h = _enabled(); // delta 0.05, hyst 1500
      // 0.21 >= 0.20 → streak runs; flips exactly at 1500 ms.
      for (var t = 0.0; t < 1500; t += 100) {
        expect(h.update(bpmConf: 0.21, threshold: _thresh, nowMs: t), isFalse);
      }
      expect(h.update(bpmConf: 0.21, threshold: _thresh, nowMs: 1500), isTrue);
    });

    test('chain→textural needs sub-threshold sustained for hyst_ms', () {
      final h = _enabled();
      // Reach chain side first.
      for (var t = 0.0; t <= 1500; t += 100) {
        h.update(bpmConf: 0.5, threshold: _thresh, nowMs: t);
      }
      expect(h.chainSide, isTrue);
      // 1400 ms of low conf, then recovery — the dip must NOT demote.
      for (var t = 1600.0; t < 3000; t += 100) {
        expect(h.update(bpmConf: 0.05, threshold: _thresh, nowMs: t), isTrue);
      }
      expect(h.update(bpmConf: 0.5, threshold: _thresh, nowMs: 3000), isTrue);
      // Sustained low conf demotes after a full uninterrupted window.
      for (var t = 3100.0; t < 4600; t += 100) {
        h.update(bpmConf: 0.05, threshold: _thresh, nowMs: t);
      }
      expect(h.update(bpmConf: 0.05, threshold: _thresh, nowMs: 4600), isFalse);
    });

    test('single contrary frame restarts the streak', () {
      final h = _enabled();
      // 1400 ms toward chain, one frame back under delta, 1400 ms again —
      // never a full window, never switches.
      for (var t = 0.0; t < 1500; t += 100) {
        h.update(bpmConf: 0.30, threshold: _thresh, nowMs: t);
      }
      // Streak is at 1400 ms (last update t=1400) — break it.
      h.update(bpmConf: 0.16, threshold: _thresh, nowMs: 1450);
      expect(h.update(bpmConf: 0.30, threshold: _thresh, nowMs: 1550), isFalse);
      expect(h.update(bpmConf: 0.30, threshold: _thresh, nowMs: 2900), isFalse);
      expect(h.update(bpmConf: 0.30, threshold: _thresh, nowMs: 3050), isTrue);
    });

    test('flap suppression: 0.13/0.17 oscillation never switches regimes', () {
      final h = _enabled();
      var transitions = 0;
      var prev = h.chainSide;
      var rawFlips = 0;
      var prevRaw = false;
      for (var i = 0; i < 600; i++) {
        final conf = i.isEven ? 0.13 : 0.17;
        final got =
            h.update(bpmConf: conf, threshold: _thresh, nowMs: i * 200.0);
        if (got != prev) transitions++;
        prev = got;
        final raw = conf >= _thresh;
        if (i > 0 && raw != prevRaw) rawFlips++;
        prevRaw = raw;
      }
      expect(rawFlips, greaterThan(500)); // the scenario really is adversarial
      expect(transitions, 0); // hysteresis holds one regime throughout
    });
  });

  group('RegimeHysteresis — config clamps + reset', () {
    test('rgm_hyst_ms clamped to [250, 8000]', () {
      final h = _enabled(extra: {'rgm_hyst_ms': 99999});
      // Switch must happen at 8000 ms, not 99999.
      for (var t = 0.0; t < 8000; t += 100) {
        expect(h.update(bpmConf: 0.5, threshold: _thresh, nowMs: t), isFalse);
      }
      expect(h.update(bpmConf: 0.5, threshold: _thresh, nowMs: 8000), isTrue);

      final fast = _enabled(extra: {'rgm_hyst_ms': 1});
      // Lower clamp 250 ms: a 100 ms streak is not enough.
      expect(fast.update(bpmConf: 0.5, threshold: _thresh, nowMs: 0), isFalse);
      expect(
          fast.update(bpmConf: 0.5, threshold: _thresh, nowMs: 100), isFalse);
      expect(fast.update(bpmConf: 0.5, threshold: _thresh, nowMs: 250), isTrue);
    });

    test('rgm_hyst_delta clamped to [0, 0.30]', () {
      final h = _enabled(extra: {'rgm_hyst_delta': 5.0});
      // Clamp 0.30 → re-entry bar is 0.45; conf 0.44 must never re-enter.
      for (var t = 0.0; t < 20000; t += 100) {
        expect(h.update(bpmConf: 0.44, threshold: _thresh, nowMs: t), isFalse);
      }
      for (var t = 20000.0; t < 21500; t += 100) {
        h.update(bpmConf: 0.46, threshold: _thresh, nowMs: t);
      }
      expect(
          h.update(bpmConf: 0.46, threshold: _thresh, nowMs: 21500), isTrue);
    });

    test('reset returns to the textural side and clears the streak', () {
      final h = _enabled();
      for (var t = 0.0; t <= 1500; t += 100) {
        h.update(bpmConf: 0.5, threshold: _thresh, nowMs: t);
      }
      expect(h.chainSide, isTrue);
      h.reset();
      expect(h.chainSide, isFalse);
      // Must re-earn the chain with a full fresh window.
      expect(h.update(bpmConf: 0.5, threshold: _thresh, nowMs: 1600), isFalse);
      expect(h.update(bpmConf: 0.5, threshold: _thresh, nowMs: 3000), isFalse);
      expect(h.update(bpmConf: 0.5, threshold: _thresh, nowMs: 3100), isTrue);
    });
  });
}

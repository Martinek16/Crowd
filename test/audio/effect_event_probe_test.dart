// test/audio/effect_event_probe_test.dart — issue-112. Written to break the
// probe: off must be inert, a toggle must clear evidence, an event on the beat
// must read ~0 ms against a regular onset, an event off the beat must read its
// real offset, the lead must move the reference beat, and junk inputs must
// not throw or invent results.
import 'package:crowd/audio/effect_event_probe.dart';
import 'package:crowd/audio/swap_hearing_probe.dart';
import 'package:flutter_test/flutter_test.dart';

const _bpm = 120.0;
const _beatMs = 60000 / _bpm; // 500 ms

/// Runs 20 ms frames with an OSF spike on every beat (at k * 500 ms) from 0
/// to [toMs]. [eventAt] registers an event fired at that time with [leadMs].
List<SwapHearing> _run(
  EffectEventProbe p, {
  double toMs = 20000,
  Map<double, double> eventAt = const {},
  bool beats = true,
}) {
  final out = <SwapHearing>[];
  for (var t = 0.0; t < toMs; t += 20) {
    final inBeat = t % _beatMs;
    final spike = beats && inBeat < 20;
    out.addAll(p.onFrame(nowMs: t, osf: spike ? 1.0 : 0.1, silent: false));
    final lead = eventAt[t];
    if (lead != null) p.noteEvent(nowMs: t, leadMs: lead, path: 'pu');
  }
  return out;
}

EffectEventProbe _on() =>
    EffectEventProbe()..applyRemoteConfig({'efx_tel_enabled': 1});

void main() {
  test('off by default: no state, no results, noteEvent is a no-op', () {
    final p = EffectEventProbe();
    expect(p.enabled, isFalse);
    final r = _run(p, eventAt: {for (var k = 20; k < 30; k++) k * _beatMs: 0});
    expect(r, isEmpty);
  });

  test('missing / non-numeric key keeps the current state', () {
    final p = _on();
    p.applyRemoteConfig({});
    expect(p.enabled, isTrue);
    p.applyRemoteConfig({'efx_tel_enabled': 'yes'});
    expect(p.enabled, isTrue);
    p.applyRemoteConfig({'efx_tel_enabled': 0.49});
    expect(p.enabled, isFalse);
  });

  test('an event exactly on a regular beat reads ~0 ms and regular', () {
    final p = _on();
    final r = _run(p, eventAt: {for (var k = 20; k < 30; k++) k * _beatMs: 0});
    expect(r.length, 10);
    for (final h in r) {
      expect(h.path, 'pu');
      expect(h.regular, isTrue);
      expect(h.regularOffsetMs.abs(), lessThanOrEqualTo(20));
    }
  });

  test('an event 120 ms after the beat reads ~-120 ms (onset before it)', () {
    final p = _on();
    final r = _run(p,
        eventAt: {for (var k = 20; k < 30; k++) k * _beatMs + 120: 0});
    expect(r.length, 10);
    for (final h in r) {
      expect(h.regularOffsetMs, closeTo(-120, 20));
      expect(h.regular, isFalse); // outside the 80 ms "heard" half-width
    }
  });

  test('the lead moves the reference beat: fired 75 ms early with lead 75 '
      'reads on the beat', () {
    final p = _on();
    final r = _run(p,
        eventAt: {for (var k = 20; k < 30; k++) k * _beatMs - 80: 80});
    expect(r.length, 10);
    for (final h in r) {
      expect(h.regularOffsetMs.abs(), lessThanOrEqualTo(20));
    }
  });

  test('no beat in the music: events resolve with no regular onset (NaN)', () {
    final p = _on();
    final r = _run(p,
        beats: false, eventAt: {for (var k = 20; k < 30; k++) k * _beatMs: 0});
    expect(r.length, 10);
    for (final h in r) {
      expect(h.regular, isFalse);
      expect(h.regularOffsetMs.isNaN, isTrue);
    }
  });

  test('a toggle clears pending events and onset history', () {
    final p = _on();
    _run(p, toMs: 10000, eventAt: {9900.0: 0, 9980.0: 0});
    p.applyRemoteConfig({'efx_tel_enabled': 0});
    p.applyRemoteConfig({'efx_tel_enabled': 1});
    // Pending events from before the toggle must not resolve now.
    final r = p.onFrame(nowMs: 20000, osf: 0.1, silent: false);
    expect(r, isEmpty);
  });

  test('junk inputs: NaN/inf time, NaN osf, huge lead do not throw', () {
    final p = _on();
    expect(p.onFrame(nowMs: double.nan, osf: 1, silent: false), isEmpty);
    expect(p.onFrame(nowMs: double.infinity, osf: 1, silent: false), isEmpty);
    expect(() => p.onFrame(nowMs: 100, osf: double.nan, silent: false),
        returnsNormally);
    p.noteEvent(nowMs: 200, leadMs: double.nan, path: 'fx');
    p.noteEvent(nowMs: 200, leadMs: 1e9, path: 'fx'); // clamped to 400 ms
    final r = <SwapHearing>[];
    for (var t = 220.0; t < 2000; t += 20) {
      r.addAll(p.onFrame(nowMs: t, osf: 0.1, silent: false));
    }
    expect(r.length, 2);
  });

  test('reset() empties everything but keeps the enable state', () {
    final p = _on();
    p.noteEvent(nowMs: 0, leadMs: 0, path: 'pu');
    p.reset();
    expect(p.enabled, isTrue);
    expect(p.onFrame(nowMs: 5000, osf: 0.1, silent: false), isEmpty);
  });
}

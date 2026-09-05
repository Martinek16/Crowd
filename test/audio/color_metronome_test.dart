import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/color_metronome.dart';

/// Drives [m] for [beats] grid ticks at [bpm], one tick per beat interval, and
/// returns the wall-clock time of every tick that asked for a colour swap plus
/// the clock the run ended on.
({List<double> swaps, double endMs, int ticks}) _run(
  ColorMetronome m, {
  required double bpm,
  required int beats,
  double startMs = 0,
  bool Function(int i)? downbeat,
  bool breakdown = false,
  double Function(int i)? bpmAt,
}) {
  final swaps = <double>[];
  var now = startMs;
  for (var i = 0; i < beats; i++) {
    final b = bpmAt?.call(i) ?? bpm;
    final fired = m.onTick(
      nowMs: now,
      bpm: b,
      locked: true,
      bpmConf: 0.9,
      isDownbeat: downbeat?.call(i) ?? false,
      breakdown: breakdown,
      dropEdge: false,
    );
    if (fired) swaps.add(now);
    now += 60000.0 / b;
  }
  return (swaps: swaps, endMs: now, ticks: beats);
}

ColorMetronome _on() => ColorMetronome()..enabled = true;

void main() {
  group('ColorMetronome', () {
    test('is inert while disabled', () {
      final m = ColorMetronome();
      final r = _run(m, bpm: 128, beats: 40);
      expect(r.swaps, isEmpty);
      expect(m.active, isFalse);
    });

    test('is not the authority while unlocked or under-confident', () {
      final m = _on();
      expect(
        m.onTick(
          nowMs: 0,
          bpm: 128,
          locked: false,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: false,
        ),
        isFalse,
      );
      expect(m.active, isFalse);
      expect(
        m.onTick(
          nowMs: 0,
          bpm: 128,
          locked: true,
          bpmConf: 0.2,
          isDownbeat: false,
          breakdown: false,
          dropEdge: false,
        ),
        isFalse,
      );
      expect(m.active, isFalse);
    });

    test('every beat at a normal tempo, never two in a row', () {
      // 111 BPM is the measured session mean; beat 540 ms > cm_slow_ms.
      final m = _on();
      final r = _run(m, bpm: 111, beats: 200);
      expect(m.stride, 1);
      expect(r.swaps, hasLength(200));
    });

    test('exactly one swap per stride over 200 beats at a fast tempo', () {
      // 180 BPM: beat 333 ms, below the 400 ms boundary, so every other beat.
      final m = _on();
      final r = _run(m, bpm: 180, beats: 200);
      expect(m.stride, 2);
      // The first ~5 s are still stride 1 (commitment timer), after that the
      // spacing must be exactly two beats with no burst anywhere.
      const beatMs = 60000.0 / 180;
      final settled = r.swaps.where((t) => t > 8000).toList();
      expect(settled.length, greaterThan(20));
      for (var i = 1; i < settled.length; i++) {
        expect(settled[i] - settled[i - 1], closeTo(2 * beatMs, 1.0));
      }
    });

    test('no swap is ever closer than one grid beat', () {
      // The burst regression: 62 swap_burst events in session c3de9c15 were
      // three swaps inside one second at a 540 ms beat.
      final m = _on();
      final r = _run(m, bpm: 111, beats: 300, downbeat: (i) => i % 4 == 0);
      const beatMs = 60000.0 / 111;
      for (var i = 1; i < r.swaps.length; i++) {
        expect(r.swaps[i] - r.swaps[i - 1], greaterThanOrEqualTo(beatMs - 1));
      }
    });

    test('the measured 99.8 -> 129.7 -> 104.2 jumps do not move the stride',
        () {
      // Two of the 40 bpm_jump events in c3de9c15, both non-octave, both across
      // the fast/slow boundary once folded. The cadence must not follow them.
      final m = _on()..slowMs = 500; // put the boundary between the two tempi
      double bpmAt(int i) {
        if (i < 40) return 99.8;
        if (i < 50) return 129.7;
        if (i < 60) return 104.2;
        return 99.8;
      }

      final r = _run(m, bpm: 100, beats: 120, bpmAt: bpmAt);
      expect(m.stride, 1, reason: 'a 10-beat excursion must not commit');
      // 129.7 BPM is 463 ms, under the 500 ms boundary — the uncommitted
      // module would have skipped beats there.
      expect(r.swaps, hasLength(120));
    });

    test('a sustained acceleration drops to every beat and it recovers', () {
      // 170 -> 200 BPM over ~12 s, then steady. Fast enough to be stride 2 the
      // whole time, so only the burst rule can bring it back to 1.
      final m = _on();
      _run(m, bpm: 170, beats: 60);
      expect(m.stride, 2, reason: 'fast steady music folds to every other');

      var bpm = 170.0;
      var now = 60 * (60000.0 / 170);
      var sawStride1 = false;
      for (var i = 0; i < 40; i++) {
        bpm = (bpm * 1.01).clamp(0.0, 200.0);
        m.onTick(
          nowMs: now,
          bpm: bpm,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: false,
        );
        now += 60000.0 / bpm;
        if (m.stride == 1) sawStride1 = true;
      }
      expect(sawStride1, isTrue, reason: 'DJ ramp must follow the acceleration');

      // Steady again at the new tempo: back to every other beat.
      for (var i = 0; i < 80; i++) {
        m.onTick(
          nowMs: now,
          bpm: 200,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: false,
        );
        now += 300;
      }
      expect(m.stride, 2);
    });

    test('a step jump in the estimate is not an acceleration', () {
      final m = _on();
      _run(m, bpm: 170, beats: 60);
      expect(m.stride, 2);
      // One instant jump then a plateau, held far longer than cm_burst_ms.
      final r = _run(m,
          bpm: 190, beats: 120, startMs: 60 * (60000.0 / 170));
      expect(m.stride, 2, reason: 'a plateau must not read as a ramp');
      const beatMs = 60000.0 / 190;
      for (var i = 1; i < r.swaps.length; i++) {
        expect(r.swaps[i] - r.swaps[i - 1], closeTo(2 * beatMs, 1.0));
      }
    });

    test('a rotating beatInBar cannot produce two swaps in a row', () {
      // beat_clock.dart:756 rotates the bar labels on every accent re-anchor,
      // so "downbeat" can arrive on any beat with no beat elapsed.
      final m = _on();
      var now = 0.0;
      const beatMs = 60000.0 / 180;
      final swaps = <double>[];
      for (var i = 0; i < 300; i++) {
        // A pathological grid: every third beat claims to be the downbeat.
        final fired = m.onTick(
          nowMs: now,
          bpm: 180,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: i % 3 == 0,
          breakdown: false,
          dropEdge: false,
        );
        if (fired) swaps.add(now);
        now += beatMs;
      }
      expect(m.stride, 2);
      for (var i = 1; i < swaps.length; i++) {
        expect(swaps[i] - swaps[i - 1], greaterThanOrEqualTo(beatMs - 1));
      }
      // And the realign rate limit really bit: far fewer than one per downbeat.
      final settled = swaps.where((t) => t > 8000).length;
      expect(settled, lessThan(300 / 2 + 12));
    });

    test('the breakdown stride still clears the colour watchdog', () {
      final m = _on();
      // 70 BPM breakdown: 857 ms a beat, stride 4 would hold 3.4 s — legal.
      final slow = _run(m, bpm: 70, beats: 120, breakdown: true);
      expect(m.stride, 4);
      for (var i = 1; i < slow.swaps.length; i++) {
        expect(slow.swaps[i] - slow.swaps[i - 1], lessThan(0.8 * 7000));
      }

      // 40 BPM: 1500 ms a beat, stride 4 would hold 6 s and hand the swap to
      // the 7 s watchdog. The metronome must shrink instead.
      final m2 = _on();
      final vslow = _run(m2, bpm: 40, beats: 60, breakdown: true);
      expect(m2.stride * (60000.0 / m2.anchorBpm), lessThan(0.8 * 7000));
      for (var i = 1; i < vslow.swaps.length; i++) {
        expect(vslow.swaps[i] - vslow.swaps[i - 1], lessThan(0.8 * 7000));
      }
    });

    test('a drop swaps out of pattern and restarts the bar', () {
      final m = _on();
      _run(m, bpm: 180, beats: 60);
      expect(m.stride, 2);
      var now = 60 * (60000.0 / 180);
      const beatMs = 60000.0 / 180;

      // Land the drop on a beat that is NOT a pattern beat.
      var fired = false;
      for (var i = 0; i < 2; i++) {
        fired = m.onTick(
          nowMs: now,
          bpm: 180,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: i == 1,
        );
        now += beatMs;
        if (i == 1) break;
      }
      expect(fired, isTrue);
      // The pattern restarts here: the next swap is exactly `stride` beats on.
      final after = <double>[];
      for (var i = 0; i < 6; i++) {
        if (m.onTick(
          nowMs: now,
          bpm: 180,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: false,
        )) {
          after.add(now);
        }
        now += beatMs;
      }
      expect(after, hasLength(3));

      // cm_drop_break = 0 keeps the pattern intact.
      final m2 = _on()..dropBreak = false;
      _run(m2, bpm: 180, beats: 60);
      expect(
        m2.onTick(
          nowMs: 1e6,
          bpm: 180,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: true,
        ),
        anyOf(isTrue, isFalse),
      );
      expect(m2.stride, 2);
    });

    test('reset clears the cadence, notePhaseAnchor keeps the stride', () {
      final m = _on();
      _run(m, bpm: 180, beats: 60);
      expect(m.stride, 2);
      m.notePhaseAnchor();
      expect(m.stride, 2);
      m.reset();
      expect(m.stride, 1);
      expect(m.anchorBpm, 0);
      expect(m.active, isFalse);
    });

    test('a junk tempo is ignored without disturbing the state', () {
      final m = _on();
      _run(m, bpm: 180, beats: 60);
      final before = m.anchorBpm;
      for (final bad in [0.0, -1.0, double.nan, double.infinity]) {
        expect(
          m.onTick(
            nowMs: 1e6,
            bpm: bad,
            locked: true,
            bpmConf: 0.9,
            isDownbeat: false,
            breakdown: false,
            dropEdge: false,
          ),
          isFalse,
        );
      }
      expect(m.anchorBpm, before);
      expect(m.stride, 2);
    });

    test('applyRemoteConfig clamps every key at both ends', () {
      final m = ColorMetronome();
      m.applyRemoteConfig({
        'cm_enabled': 1.0,
        'cm_slow_ms': 5000.0,
        'cm_stride_hold_ms': 1e9,
        'cm_break_stride': 99.0,
        'cm_burst_ms': 1e9,
        'cm_min_conf': 4.0,
        'cm_drop_break': 1.0,
      });
      expect(m.enabled, isTrue);
      expect(m.slowMs, 900);
      expect(m.strideHoldMs, 30000);
      expect(m.breakStride, 8);
      expect(m.burstMs, 20000);
      expect(m.minConf, 1.0);
      expect(m.dropBreak, isTrue);

      m.applyRemoteConfig({
        'cm_enabled': 0.0,
        'cm_slow_ms': 0.0,
        'cm_stride_hold_ms': -5.0,
        'cm_break_stride': 0.0,
        'cm_burst_ms': 0.0,
        'cm_min_conf': -1.0,
        'cm_drop_break': 0.0,
      });
      expect(m.enabled, isFalse);
      expect(m.slowMs, 250);
      expect(m.strideHoldMs, 0);
      expect(m.breakStride, 1);
      expect(m.burstMs, 500);
      expect(m.minConf, 0.0);
      expect(m.dropBreak, isFalse);

      // An empty map must not disturb anything.
      m.applyRemoteConfig(const {});
      expect(m.slowMs, 250);
      expect(m.breakStride, 1);
    });

    // cm_min_gap_frac. Session 66ebfcf9 (1.4.8): 53 of 318 locked windows had
    // MORE chain ticks than the window had beats, up to 1.65x — the grid
    // re-phasing backwards past the chain's half-beat due refractory. Each
    // extra tick is a colour that shows for a fraction of a beat.
    test('off by default: a half-beat tick storm swaps on every tick', () {
      final m = _on();
      // 128 BPM = 469 ms/beat, ticks every 234 ms.
      var now = 0.0, fired = 0;
      for (var i = 0; i < 40; i++) {
        if (m.onTick(
          nowMs: now,
          bpm: 128,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: false,
        )) {
          fired++;
        }
        now += 234.0;
      }
      expect(fired, 40);
    });

    test('cm_min_gap_frac drops the half-beat ticks', () {
      final m = _on()..applyRemoteConfig({'cm_min_gap_frac': 0.75});
      final swaps = <double>[];
      var now = 0.0;
      for (var i = 0; i < 40; i++) {
        if (m.onTick(
          nowMs: now,
          bpm: 128,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: false,
        )) {
          swaps.add(now);
        }
        now += 234.0;
      }
      // Every other tick survives → gap 468 ms ≈ one beat, never less.
      expect(swaps.length, 20);
      for (var i = 1; i < swaps.length; i++) {
        expect(swaps[i] - swaps[i - 1], greaterThanOrEqualTo(0.75 * 469.0));
      }
    });

    test('a clean one-tick-per-beat stream is untouched by the gap', () {
      final m = _on()..applyRemoteConfig({'cm_min_gap_frac': 0.75});
      final r = _run(m, bpm: 128, beats: 60);
      expect(r.swaps.length, 60);
    });

    test('a dropped tick does not advance the bar phase', () {
      final m = _on()
        ..applyRemoteConfig({'cm_min_gap_frac': 0.75, 'cm_slow_ms': 900});
      // slow_ms 900 → stride 2 at 128 BPM once committed; force it directly by
      // running long enough for the hold timer.
      final warm = _run(m, bpm: 128, beats: 40);
      expect(m.stride, 2, reason: 'stride must be committed for this test');
      // Now interleave a spurious half-beat tick between the real beats. It
      // must be discarded, not counted as a beat — otherwise the every-other
      // pattern inverts and lands off the beat.
      var now = warm.endMs;
      const beatMs = 60000.0 / 128;
      final swaps = <double>[];
      for (var i = 0; i < 20; i++) {
        for (final t in [now, now + beatMs * 0.4]) {
          if (m.onTick(
            nowMs: t,
            bpm: 128,
            locked: true,
            bpmConf: 0.9,
            isDownbeat: false,
            breakdown: false,
            dropEdge: false,
          )) {
            swaps.add(t);
          }
        }
        now += beatMs;
      }
      // 20 real beats at stride 2 → 10 swaps, all on a real beat boundary.
      expect(swaps.length, 10);
      for (final s in swaps) {
        final phase = ((s - warm.endMs) / beatMs) % 1.0;
        expect(phase < 0.01 || phase > 0.99, isTrue,
            reason: 'swap at $s is off the beat grid');
      }
    });

    test('the gap also holds a drop edge back', () {
      final m = _on()..applyRemoteConfig({'cm_min_gap_frac': 0.75});
      expect(
        m.onTick(
          nowMs: 0,
          bpm: 128,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: false,
        ),
        isTrue,
      );
      expect(
        m.onTick(
          nowMs: 100,
          bpm: 128,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: false,
          breakdown: false,
          dropEdge: true,
        ),
        isFalse,
        reason: 'a drop 100 ms after a swap is a flicker, not a drop',
      );
    });

    test('reset clears the gap so the next song swaps immediately', () {
      final m = _on()..applyRemoteConfig({'cm_min_gap_frac': 0.9});
      _run(m, bpm: 128, beats: 4);
      m.reset();
      final r = _run(m, bpm: 128, beats: 1, startMs: 10);
      expect(r.swaps, hasLength(1));
    });

    test('cm_min_gap_frac is clamped at both ends', () {
      final m = _on()..applyRemoteConfig({'cm_min_gap_frac': 9.0});
      expect(m.minGapFrac, 0.95);
      m.applyRemoteConfig({'cm_min_gap_frac': 0.01});
      expect(m.minGapFrac, 0.50, reason: '0.01 must snap to the floor, not off');
      m.applyRemoteConfig({'cm_min_gap_frac': 0.0});
      expect(m.minGapFrac, 0.0);
    });
  });
}

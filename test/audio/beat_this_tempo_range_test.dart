// Tempo range / octave behaviour of BeatThisLiveTracker, pinned against the
// offline replay of the corpus (2026-12-22, 23 synthetic tracks with an
// independent beat grid + 3 real): with `bpm_range_min` 80 a 72 BPM ballad
// is published at 144 BPM (89 % of frames), `piano_rubato_72` 59 %; with 60
// both are published at their real tempo, and normal/fast music is unchanged
// (no half-tempo errors, same ±70 ms hit rate).
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/beat_this_live_tracker.dart';

BeatThisLiveTracker _tracker({double minBpm = 80}) => BeatThisLiveTracker()
  ..applyRemoteConfig({
    'btl_tempo_src': 1,
    'btl_jump_dwell_ms': 1800,
    'btl_phase_lead_ms': 0,
    'bpm_range_min': minBpm,
    'bpm_range_max': 192.0,
  });

/// Feeds a steady BTL reading (one frame per 10.67 ms) for [seconds].
void _feed(BeatThisLiveTracker t, double bpm, double seconds,
    {double fromMs = 0, double conf = 0.8}) {
  final periodMs = 60000 / bpm;
  for (var ms = fromMs; ms < fromMs + seconds * 1000; ms += 10.67) {
    final age = (ms % periodMs);
    t.onFrame(
        nowMs: ms,
        btlBpm: bpm,
        btlConf: conf,
        btlBeatAgeMs: age,
        btlDownAgeMs: age,
        btlRunMs: 20);
  }
}

void main() {
  test('live range (min 80): a 72 BPM ballad is published doubled (documents today)',
      () {
    final t = _tracker(minBpm: 80);
    _feed(t, 72, 20);
    expect(t.bpm, closeTo(144, 3));
  });

  test('min 60: a 72 BPM ballad keeps its tempo', () {
    final t = _tracker(minBpm: 60);
    _feed(t, 72, 20);
    expect(t.bpm, closeTo(72, 2));
  });

  for (final bpm in [90.0, 110.0, 128.0, 140.0, 174.0]) {
    test('min 60: ${bpm.toInt()} BPM is not halved', () {
      final t = _tracker(minBpm: 60);
      _feed(t, bpm, 20);
      expect(t.bpm, closeTo(bpm, bpm * 0.03));
    });
  }

  test('min 60: halftime-ambiguous model (140 / 70 alternating) does not flap', () {
    // Corpus synth_mus_halftime_140: the raw model reports 70 and 140 in
    // turns. The published tempo may settle on one octave but must not
    // switch more than once in 60 s.
    final t = _tracker(minBpm: 60);
    var ms = 0.0, flips = 0;
    double? last;
    for (var block = 0; block < 30; block++) {
      _feed(t, block.isEven ? 140 : 70, 2, fromMs: ms);
      ms += 2000;
      if (last != null && (t.bpm - last).abs() / last > 0.25) flips++;
      last = t.bpm;
    }
    expect(flips, lessThanOrEqualTo(1), reason: 'octave flips: $flips');
  });

  test('a real tempo change (120 → 150) is followed within the dwell + 3 s', () {
    final t = _tracker(minBpm: 60);
    _feed(t, 120, 15);
    _feed(t, 150, 6, fromMs: 15000);
    expect(t.bpm, closeTo(150, 6));
  });
}

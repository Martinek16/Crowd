import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/unified_beat_chain.dart';

/// Plays [beats] beat intervals through the chain at [bpm].
///
/// [onsets] false models a HELD NOTE: loud (so clarity stays high, which is
/// exactly the trap) but with no onset anywhere. [clarity] stays high in both
/// cases on purpose — the whole point is that loudness must not stand in for
/// a beat.
({int fires, bool droughtAtEnd}) _play(
  UnifiedBeatChain chain, {
  required int beats,
  required bool onsets,
  double bpm = 120,
  double clarity = 0.9,
  double sustainedGraceBeats = 0,
  double startMs = 0,
}) {
  final beatMs = 60000.0 / bpm;
  const frameMs = 1000.0 / 60.0;
  var fires = 0;
  var t = startMs;
  final end = startMs + beats * beatMs;
  var prevPhase = 0.0;
  while (t < end) {
    final phase = ((t - startMs) % beatMs) / beatMs;
    // An onset lands on the frame the beat crosses.
    final onGridOnset = onsets && phase < prevPhase;
    prevPhase = phase;
    final r = chain.step(
      nowMs: t,
      bpm: bpm,
      bpmConf: 0.85,
      msToNextBeat: beatMs - (t - startMs) % beatMs,
      locked: true,
      clarity: clarity,
      gridTrust: 0.9,
      isSilent: false,
      weakGraceBeats: 3,
      sustainedGraceBeats: sustainedGraceBeats,
      liveOnset: onGridOnset,
    );
    if (r.decision == BeatChainDecision.fire) fires++;
    t += frameMs;
  }
  return (fires: fires, droughtAtEnd: chain.weakDrought);
}

void main() {
  group('held note — the trumpet case', () {
    test('LEGACY BUG: loud held note keeps firing, colour changes mid-tone',
        () {
      // sustainedGraceBeats 0 = today's behaviour. Clarity stays high because
      // the note is loud and the flywheel keeps the tempo confident, so the
      // drought never engages and the chain fires through the whole note.
      final chain = UnifiedBeatChain();
      final r = _play(chain, beats: 24, onsets: false, sustainedGraceBeats: 0);
      expect(r.droughtAtEnd, isFalse,
          reason: 'documents the leak: loudness alone kept the clock alive');
      expect(r.fires, greaterThan(15),
          reason: 'it kept firing through a note with no beats in it');
    });

    test('guard on: the same held note stops firing and holds', () {
      final chain = UnifiedBeatChain();
      final r = _play(chain, beats: 24, onsets: false, sustainedGraceBeats: 4);
      expect(r.droughtAtEnd, isTrue);
      // A few fires at the start before the guard has enough evidence, then
      // silence — not 20+.
      expect(r.fires, lessThan(10));
    });

    test('real beats are untouched: every beat still fires', () {
      final chain = UnifiedBeatChain();
      final r = _play(chain, beats: 24, onsets: true, sustainedGraceBeats: 4);
      expect(r.droughtAtEnd, isFalse);
      expect(r.fires, greaterThanOrEqualTo(20),
          reason: 'onsets on the grid must keep the chain firing');
    });

    test('quiet-but-real beats still fire — low clarity, onsets present', () {
      // The other failure mode: the guard must not punish quiet music. Clarity
      // below the fire floor, but onsets land on the grid.
      final chain = UnifiedBeatChain();
      final r = _play(chain,
          beats: 24, onsets: true, clarity: 0.1, sustainedGraceBeats: 4);
      expect(r.fires, greaterThanOrEqualTo(20));
      expect(r.droughtAtEnd, isFalse);
    });

    test('beats returning after a held note resume firing immediately', () {
      final chain = UnifiedBeatChain();
      final held =
          _play(chain, beats: 20, onsets: false, sustainedGraceBeats: 4);
      expect(held.droughtAtEnd, isTrue);
      // Music comes back on the same chain instance.
      final back = _play(chain,
          beats: 12,
          onsets: true,
          sustainedGraceBeats: 4,
          startMs: 20 * 500.0);
      expect(back.droughtAtEnd, isFalse, reason: 'must recover, not stay stuck');
      expect(back.fires, greaterThanOrEqualTo(9));
    });

    test('grace length controls how long loudness is trusted', () {
      int firesFor(double grace) {
        final c = UnifiedBeatChain();
        return _play(c, beats: 24, onsets: false, sustainedGraceBeats: grace)
            .fires;
      }

      // A longer grace tolerates the held note for longer before holding.
      expect(firesFor(2), lessThanOrEqualTo(firesFor(8)));
      // And 0 is the legacy path — most fires of all.
      expect(firesFor(8), lessThanOrEqualTo(firesFor(0)));
    });

    test('reset clears the onset history', () {
      final chain = UnifiedBeatChain();
      _play(chain, beats: 20, onsets: false, sustainedGraceBeats: 4);
      expect(chain.weakDrought, isTrue);
      chain.reset();
      expect(chain.weakDrought, isFalse);
    });
  });
}

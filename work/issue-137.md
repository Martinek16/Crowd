# issue-137 — Basic octave flips keep the swap rate (dark `bl_octave_stride`)

## Owner ask (2026-12-18, thread "Popiši efekte in podatkovni sloj", set 3)
First a unit test for the octave jump (200 → 100 → 200), then stride 2 ↔ 4 instead of a grid
reset, and phase-source changes only on a beat. No waltz stride 3, no downbeat accent;
`calm_enabled` later.

## Evidence
- 003b105e (iPhone 12, 166, Basic, 6 min, webapp 7.6/10): bpm_jump 200↔100 ×7, each followed by
  `sl_stride_chg` (2→1 after 200→100, 1→2 after the 8 s hold, 1→2 again after 100→200 re-seed).
- Path: ShowClock runs BarCadence with strideCap + symmetryGuard; live `bl_prefer_stride_2=1`.
  200@2 → 100: strideCap `isOctaveHalf` → 100@1 (600 ms, seamless). Tempo rule wants 2 at 100 →
  after holdMs 100@2 (1200 ms, restart). 100@2 → 200: `isOctaveDouble` needs stride 1 → no;
  the 8 % snap re-seeds → 200@2 (600 ms, restart).

## Change
`BarCadence.octaveStride` (`bl_octave_stride`): `_octaveStep` at the top of `_onBeat`.
2x: stride ×2 (max 4), count rescaled; if the grid's bar position says the old beats are the odd
new ones, the pattern moves one fast beat later. 0.5x: stride ÷2 (even strides only), on a beat
the slower grid has (its phase at the fire point), else the beat is skipped. `_octave` ≠ 0 holds
the tempo rule; re-seed / snap / reset / flag change clear it.
QA round 1 (blocker): a 0.5x step onto a slower grid on the "and" could swap 240–300 ms after the
last swap. Now the step never swaps sooner than 0.75 × the visual period after the last swap
(`_lastSwapMs`, set on every swap incl. external), it waits one slow beat instead. Also: no step on
the beat calm ends, the 0.5x step only for strides 2 / 4 (an accent stride 6 is never halved).

## Not done
`bl_src_on_beat` (ShowClock: live phase source changes only on the frame after a flywheel beat)
was built and measured: corpus 65.35 → 65.60 alone, but synth_song_4 −2.86 (gate: > 2 points).
Not added (CLAUDE.md eval rule 2). Combined with the octave flag 65.79, same song_4 fail.

## Tests
`test/audio/bar_cadence_octave_test.dart` (7): the bug reproduced with the flag off; 200→100→200
even 600 ms; seeded at 100 even 1200 ms (stride 4 at 200); 2↔4 and back; a real 100→128 change
is untouched; reset/re-seed forget the octave; 0.5x onto a slower grid shifted 0.25/0.5/0.75
beat never under the flag-off minimum gap; 2x with an odd bar index moves one fast beat later;
reset clears a held octave; config. Mutations that fail tests: no 0.75 guard (2), no bar-parity
shift (1), no reset clear (1), no tempo-rule hold, wrong count rescale.

## Eval (cloud, staged eval/out traces, live row 39 config, runs 1)
After the QA fix: total 65.35 → 65.45. Changed tracks: song_11 −2.00, piano_entertainer −0.89,
guitar_strum +0.16, x1 +0.16, x3 +0.38, song_14 +0.46, drop_halftime +1.33, s2_drums_enter +2.14,
song_23 +6.49. (Before the fix accel_break_decel was +25.7: its gain came from one swap 320 ms
after a cadence swap that the screen's floor had blocked; the 0.75 rule now waits there.)
QA fuzz (random 200↔100 flips, random slow-grid phase, 40 seeds × 4 base tempi): min gap equal to
flag off at every base tempo (910/680/550/460 ms), max gap lower (1.6 s vs 2.6 s at base 60). Field (effects_eval, 6 Android traces, Flash on the stride): CV 0.215 → 0.209;
gap-in-beats shares move by design (stride 4 at 2x counts as a 4-beat gap).

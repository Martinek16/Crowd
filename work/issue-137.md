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

## Not done
`bl_src_on_beat` (ShowClock: live phase source changes only on the frame after a flywheel beat)
was built and measured: corpus 65.35 → 65.60 alone, but synth_song_4 −2.86 (gate: > 2 points).
Not added (CLAUDE.md eval rule 2). Combined with the octave flag 65.79, same song_4 fail.

## Tests
`test/audio/bar_cadence_octave_test.dart` (7): the bug reproduced with the flag off; 200→100→200
even 600 ms; seeded at 100 even 1200 ms (stride 4 at 200); 2↔4 and back; a real 100→128 change
is untouched; reset/re-seed forget the octave; config. Breaking it: without the tempo-rule hold,
or with the wrong count parity, 2 tests fail.

## Eval (cloud, staged eval/out traces, live row 39 config, runs 1)
Total 65.35 → 65.78. Changed tracks: song_11 −2.00, piano_entertainer −0.89, guitar_strum +0.16,
x1 +0.16, x3 +0.38, song_14 +0.46, drop_halftime +1.33, s2_drums_enter +2.14, song_23 +6.49,
accel_break_decel +25.71. Field (effects_eval, 6 Android traces, Flash on the stride): CV 0.215 → 0.209;
gap-in-beats shares move by design (stride 4 at 2x counts as a 4-beat gap).

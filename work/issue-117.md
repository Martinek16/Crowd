# issue-117 — Pulse / Flash on one steady beat (`egb_enabled`, dark)

## Problem (field, webapp rules v15)
iPhone 12, 1.0.0+154/155, 2026-12-12 evening to 2026-12-13 03:00. The first nights Pulse and
Flash are measured (efx_tel, issue-112) they score 7.3–7.7/10, Basic 8.1–8.3 the same evenings.
The gap is "Uneven rhythm" (`swap_interval_cv > 0.2`): Pulse 88–93 % of windows (5a4a69c0,
e9a6b5b0, 3d92231d), Flash 60 % (5df6b18a), Basic 15–18 %. Basic itself is only slightly lower than
the day before (more "off the beat" at a quieter input; the tsg A/B is neutral: failed windows
A 38–39 % vs B 41 %). No config change of the evening explains it.

## Cause (code)
With `mc_enabled` = 1 (live) Pulse and Flash take `MusicalFrame.beatEdge` = `a.isBeat`. On a phone
with native DSP that is the native PLL tick gated by grid trust (`audio_analyzer`
`effectiveIsBeat`). The PLL runs at the bank's tempo, often not the published one (3d92231d at
30 s: native 80, published 128, BEX 110), and the trust gate drops ticks: rings 0.4 / 0.8 / 1.1 /
1.9 s apart at a steady song. Basic is immune: BarCadence keeps a flywheel (period from the
smoothed published tempo, phase gently pulled by the grid).

## Change
`lib/audio/effect_beat_grid.dart`: a private BarCadence (same `bl_*` config as Basic) that reports
every flywheel beat. Phase = time since the last heard native tick counted in published beats
(the tick sits on an onset even when its PLL runs at another tempo), else the grid phase. Bar
position anchored once on the first downbeat, never realigned. `MusicalConductor` with
`egb_enabled` >= 0.5: `beatEdge` = a grid beat while the pulse is confident, `downbeatEdge` = every
4th anchored beat, a drop waits for the next grid beat, `bpm` = the flywheel's smoothed tempo
(the effects' stride thresholds stop flapping). Off = bit-exact.

## Offline replay (six Android phone field goldens, live row 23 config, analyzer -> conductor ->
Pulse / Flash, 10 s windows, the webapp's rules)

| | irregular | off the beat (|hoffr50| > 70 ms) | any of the two |
|---|---|---|---|
| Basic (reference) | 0.23 | 0.14 | 0.34 |
| Pulse, off | 0.92 | 0.07 | 0.93 |
| Pulse, egb on | 0.22 | 0.24 | 0.41 |
| Flash irregular: off 0.80 -> on 0.20 | | | |

Off-arm "on the beat" is flattered: its events ARE native ticks, which the probe measures against
the same native OSF onsets. Tried and dropped: grid phase only (regular, but uniform phase vs
heard onsets: |offset| p50 120 ms); steady gain off / phase gain 0.4 (no change).
iPhone traces were not available; the six are Android.

QA round 1 (qa-specialist) fixes, replay unchanged after them: bar count re-anchored after an
untrusted gap / reseed / coast resume; clock jump back > 1 s resets instead of freezing; ticks
closer than 0.75 beat skipped (PLL at 2x); tick phase kept up to 16 beats; downbeat uses
beatsPerBar (3/4); a pending drop expires after 1 s.

Eval gate: `make eval` runs SwapEffect only, which this change does not touch (the conductor's off
path is bit-exact and Basic never reads it); Basic in the replay is identical in both arms.

## A/B expectation
Pulse / Flash sessions: `swap_interval_cv` fail share ~90 % -> ~25 %; webapp score up toward Basic;
"off the beat" share up from ~5 % to ~20 %. Basic unchanged (not touched).
**Enable:** `egb_enabled` = 1. **Revert:** `egb_enabled` = 0.

# issue-150: one engine — listen, decide, show

**Ask (owner, 2026-12-22):** connect what the app hears into one engine that feeds every
effect. Brightness follows the music: not full at the start (about 70 % as usual), sinks
before a drop, lifts at it, moves slowly except on real jumps. Basic holds one colour
before a drop. Pulse ring width / gaps follow the music and a ring never catches another.
A fourth effect must be able to use the same state.

## Layers

| Layer | Who | Owner |
|---|---|---|
| Listen | `AudioAnalyzer` (bands, beat, drop edge, breath), `InterludeDetector` (calm) | rhythm / drops threads |
| Decide: beat, stride | `ShowClock`, `BarCadence` | rhythm thread |
| Decide: mode, sureness, brightness | `ShowStateEngine` (new, small; detects only the loudness arc) | this issue |
| Show | Basic, Pulse, Flash read `ShowState`; no listening of their own added | this issue |

| Value | From | Basic | Pulse | Flash | Screen brightness |
|---|---|---|---|---|---|
| mode quietBeforeDrop | breath + loudness fell | holds colour (max 8 s) | no new ring | holds torch (its own dip first) | 70 → 50 % |
| mode drop, sure | drop edge after ≥1 s quiet | existing drop swap | existing | existing | → 97 % fast |
| drop, doubtful | drop edge without quiet | as before | as before | as before | +5 % |
| mode calm | `InterludeDetector`, silence | one change per 8 s at most | one ring per 4 s at most | one toggle per 8 s at most | 70 → 40 % |
| level | loudness now vs. of this song | — | ring width | — | 55–85 % |

**Replaces when on:** the brightness paths (`brt_env`, breathing, stepped, Pulse fixed
level, drop boost, `ube`). **Not reused:** `MusicalStateEngine` (`ums_*`): on recorded
traces it flips between states in speech and its effect branches bypass the shared beat.
It and `ube_*` stay off and can be deleted once this is proven.

## Proof so far (cloud, not a phone)
`tools/bench/show_state.dart` over the 78 traces of the bench (Android features, no
Beat This!): level p05 / p50 / p95 median 0.57 / 0.75 / 0.97; fast moves 3.6/min;
11.7 raw drop edges/min become 2.7 sure ones/min (still more than real music has).
Full suite: 5 red, the same 5 as before (test-suite note). `make eval` not run: no corpus
audio in the cloud; with the flags off nothing changes.

## Open
- Whether it looks right: phone only.
- Sure drops still 2.7/min; needs the better drop detector.
- Calm clips bench for `InterludeDetector` through this engine.
- Group guests follow the host's brightness, but hold / calm only via the host's colour.
- Flow is not wired (not released).

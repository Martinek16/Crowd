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
| mode quietBeforeDrop | loudness under half, or breath (max 8 s) | holds colour | one ring per 2 s | holds torch (its own dip first) | 70 → 50 % |
| mode drop, sure | drop edge after ≥1 s quiet | existing drop swap | existing | existing | → 97 % fast |
| drop, doubtful | no quiet before, or within 15 s of calm | nothing shown; beat still re-aligns | nothing shown | nothing shown | no change |
| mode calm | `InterludeDetector`, silence | one change per 8 s at most | one ring per 4 s at most | one toggle per 8 s at most | 70 → 40 % |
| level | loudness now vs. of this song | — | ring width | — | 55–85 % |

**Replaces when on:** the brightness paths (`brt_env`, breathing, stepped, Pulse fixed
level, drop boost, `ube`). **Not reused:** `MusicalStateEngine` (`ums_*`): on recorded
traces it flips between states in speech and its effect branches bypass the shared beat.
It and `ube_*` stay off and can be deleted once this is proven.

## Proof so far (cloud, not a phone)
`tools/bench/show_state.dart` over the 78 traces of the bench (Android features, no
Beat This!, first version of the engine): level p05 / p50 / p95 median 0.57 / 0.75 / 0.97; fast moves 3.6/min;
11.7 raw drop edges/min become 2.7 sure ones/min (still more than real music has).
Full suite: 5 red, the same 5 as before (test-suite note). `make eval` not run: no corpus
audio in the cloud; with the flags off nothing changes.

## After the critic's review and the video (same day)
The loudness reference now follows a quieter song down (~45 s), doubtful drops are hidden
from all effects while beat alignment still uses the raw edge, the first 5 s only learn the
level, and panel brightness is `level × show maximum` (usual = 70 %). Video of old vs new:
project files `videos/staro_novo_efekti.mp4` (ccMixter clips, desktop render of the real
effect code; the old brightness path is re-stated in the render script). In it, talk over
piano is **not** recognised as calm. Changes stay at 1 flash/s or less in every panel.

## Phone test build 1.0.0+187
- A drop is believed only when the sound is back to at least 0.9 of the usual loudness. After a
  change to a song at 40 % or 30 % loudness the critic's test showed 4/15 and 7/45 false drops,
  now 0. On the 78 traces only two synthetic tracks without a drop changed (fewer sure drops).
- InterludeDetector updated to 9f7287f (drops thread), still off.
- Switch-on: `supabase/dsp_config_2026_12_22_sst_migration.sql` (not applied). The app compares
  `min_app_version` with "1.0.0" only, never the build number, so the row reaches older builds
  too; they ignore `sst_enabled`, the only new key.

## Open
- Whether it looks right: phone only.
- False sure drops remain possible; needs the better drop detector.
- Calm clips bench for `InterludeDetector` through this engine.
- Group guests follow the host's brightness, but hold / calm only via the host's colour.
- Flow is not wired (not released).

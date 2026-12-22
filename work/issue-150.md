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

## The wait and the first hit (owner, after watching the video)
Replaces the drop rows of the table above.
- Beat gone (loudness under half for 0.5 s, low end under 0.3 for 1 s, or breath): Basic moves to
  the second colour once, Flash goes off, Pulse adds a ring every 4 s at most, light sinks to 50 %.
- First loud hit with low end: Basic goes to the primary colour, Flash on, a Pulse ring, at once.
- Extra drop brightness only if the low end stays for 0.6 s. The live drop detector (about nine
  false drops a minute, issue-146) shows nothing while `sst_enabled` is on.
- No beat for 16 s: calm (slow changes), never dark for good.
- Includes 30dc16f (`fe_bc_drop_grid`, issue-147); the Flash grid runs on under the wait.
Checked: critic's bench, 78 tracks, on-beat off -> on: Basic .80 -> .81, Flash .70 -> .68,
Pulse .68 -> .66; odd steps Flash .22 -> .03, Pulse .20 -> .03. Not measured on the drops
thread's 14 real tracks (audio on the PC). Mean 7 % of a track is spent waiting; piano chords in
a room 33-40 %. Speech can trigger a wait.

## Open
- Done: `TempoSureness` (eabef0a, `tempo_sure_enabled`) replaces talk detection. Under 0.7 the
  next change waits 8 s x (1 - s/0.7), the light sinks up to 0.2, Basic blends under 0.35; off for
  4 s after a first hit. Bench with it: changes/min outside music 45 -> 29, speech tracks 60 ->
  15-40, on-beat unchanged (Basic .81 -> .80). The InterludeDetector rows above are obsolete.
- Whether it looks right: phone only.
- False sure drops remain possible; needs the better drop detector.
- Calm clips bench for `InterludeDetector` through this engine.
- Group guests follow the host's brightness, but hold / calm only via the host's colour.
- Flow is not wired (not released).

## 2026-12-22 evening: Flash = Basic, brightness steps, build 185

- Flash with `sst_enabled` is a second `SwapEffect` with a light (`followBasic`):
  on = primary, off = second, only the torch safety limit can differ. Test:
  same change times over 3 min with gaps and hits, `fe_steady_pace` 0 and 1.
  Group guests have no `ShowState`, so their Flash still runs its own path.
- Brightness: three steps (50 / 70 / 95 %), slow glide, only a drop is fast.
  Bench, 78 tracks: brightness moving 85 % of the time -> 8 % (2.5 changes/min).
- Rhythm branch merged up to 72f1b0b. Switches for 185: `sst_enabled`,
  `tempo_sure_enabled`, `fe_steady_pace`, `btl_half_fix`, `btl_bridge`.
  `fe_fast_pace` off: Basic changes/min 62 -> 82 and about half of the gaps one
  beat with it. Without it, live -> set: on-beat Basic .80 -> .78, Flash
  .70 -> .78, Pulse .68 -> .67; odd steps .02/.22/.20 -> .03.
- Not checked: phone, group guests, a new video.

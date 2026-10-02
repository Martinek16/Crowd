# issue-13 — the colour changes when nothing happened (owner's first rule, 2026-10-02)

**Status:** investigating. Branch `feat/dynamics` (worktree `C:/Crowd/crowd_dyn`).

## Symptom

Owner, 2026-10-02: "with a beat it works well — it finds it and swaps. Weak: the parts with no clear
beat, only music, guitar, piano — there it must still find some tempo from the music and not repeat
everything pointlessly. FIRST RULE: the effect must not change if nothing happened. And when the tempo
rises or falls, where is the limit for changing."

## Evidence

### Test system (device)

The device A/B of 2026-10-02 morning was junk and is discarded:
- two batches ran at once (a `nohup` launcher survived its task) and force-stopped each other's app,
  so shows ended after ~25 s and logs were the wrong session;
- `device_test.sh` did not check that the show was running before playing, and took the newest
  session folder whatever it was.

Fixed in `tools/device/device_test.sh`: a lock (one batch per phone); the show must be capturing from
the mic (AudioService `rec update … pack:com.crowd.lightshow`, new recording id) before the marker
plays; only a session folder created by this start is pulled (the longest); a run is valid only when
the sound started after the show, the log covers the whole track and the marker aligns — otherwise it
is retried (3×) and the score is marked `valid: false`.

### Corpus

`tools/corpus/gen_music.py`: 14 `synth_mus_*` tracks of plausible music — piano, fingerpicked and
strummed guitar, rubato, pad + voice, isolated chords in a quiet room, a band with drums in/out,
accelerando 90→120, ritardando 128→100, DJ ride 124→128, a jump 100→140, half-time, a 16th
arpeggio over slow chords, a waltz. `reference.json` carries a new field `events`: every note,
chord, strum and drum hit. `metrics.py` reports `eventless_share` (swaps with no event in
[−300, +80] ms of the seen swap), its chance level, and `np_swaps_per_event` in `no_pulse`.

### Mechanisms (audio-dsp-engineer, LIVE, no_pulse)

| path | swaps/min in no_pulse | why |
|---|---|---|
| `bl` in scope | 28–86 (speech 78, s2 79, drums_fade 86, ballad 28) | the clock stays locked/drifting 95–100 % of no_pulse; `bl_heard` counts ANY OSF edge, so it never blocks |
| `blh` hit | 6–28 | follows an onset (piano_s1: 22/29 on chord changes) — but every blocked grid edge opens a "gap" |
| `wd` | 2–3 per intro | a 4.5 s timer; its "heard onset" is any OSF edge |
| `fs` | ballad pulse: 57 swaps, 51 off-beat | no hearing check, no time cap |
| calm / `sl_dyn` QUIET | — | stride-4 grid ticks with no hearing at all |

Onset proximity alone proves nothing: no_pulse audio has 136–284 onsets/min, so an "eventless"
share must be read against its chance level.

## Root cause

(to be confirmed by the arms below)

## Arms

(in progress)

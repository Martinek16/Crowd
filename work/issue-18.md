# issue-18 — (was issue-13 on feat/dynamics; renumbered at the 2026-10-03 merge) the colour changes when nothing happened (owner's first rule, 2026-10-02)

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

### Why every "beat / no beat" classifier so far failed in the field

Pulse clarity (DensityHeard's OSF autocorrelation, 4 s windows) on the synthetic corpus: `pulse`
p50 0.76, `no_pulse` p50 0.20 (AUC 0.89). On the three field traces (real, mostly drum music
through the phone mic, music windows only): p50 0.27–0.32, p25 0.15, p10 0.04–0.06. Real drum
music through a phone reads like SYNTHETIC music without a beat. The high-band (hats/snare),
low-band and mid-band flux periodicities show the same compression (field p50 0.17–0.26).
Every threshold calibrated on the synthetic corpus (calm, evidence_gate, density) therefore
misfires on real music. A detector can only be calibrated on labelled PHONE-MIC recordings of
real music: `device_test.sh TRACE=1` (native feature trace of the phone, aligned to the corpus
truth) + real CC-licensed tracks in `corpus/real_*`.

### Arms (offline, 65 tracks, `--runs 1`)

| arm | total | old 27 | songs 24 | mus 14 | field holds > 5 s | field swaps/min |
|---|---|---|---|---|---|---|
| LIVE | 65.77 | 70.92 | 60.40 | 65.03 | 0 | 109–113 |
| P (`bl_op_warm`, `bc_confirm_window_frac` .25, `ng_floor_rms` .003, `se_silent_adaptive`, `bl_slow/fast` 100/110, `sl_dyn`) | 67.72 | 71.83 | 64.33 | 65.60 | 0 | 77–80 |
| D = P + `bl_density_heard` | 68.14 | 73.89 | 63.07 | 65.72 | **19–29, longest 30–45 s** | 90–97 |

D is rejected: it freezes real music, and its every-beat level overrides the tempo stride rule
(`bar_cadence.dart` — the density branch comes before the section/tempo branches), so the rate
goes UP on beat music. P loses on `piano_s1` (−18) and `ballad_72` (−11): with the lower screen
floor the quiet piano is no longer muted and the grid + `blh` swap through it.

Event detectors (exact `events` truth): raw-rms rise ×2 against the previous 0.6 s is precise
on synthetic piano/guitar (p 0.92–1.0) but fires a median 0–18 /min on field music (compressed
masters have a flat level) — a "no swap without an event" gate built on it would freeze real
music. Band-rise / OSF edges fire 150–280 /min on field music but also 230 /min on a sung pad
and 260 /min on speech. No event detector checked so far separates them.

## Root cause

(open — needs phone-mic labelled data, see above)

## Phone evidence (2026-10-04, 13 full real tracks recorded through the phone at 0.80, muffled room)

Tool: `tools/eval/behaviour.py <replay>` — per reference section: swaps/min, swaps per beat,
`steady` (share of swap gaps that repeat the section's most common gap), pattern changes/min,
calm share, longest hold. Replays: `phone_eval.py --matrix collect_real_l --name <arm> --set ...`.

| arm (live config + …) | pulse: swaps/min, per beat, steady, changes/min | no_pulse: swaps/min, steady | holds > 5 s |
|---|---|---|---|
| live | 99.7, 0.90, 0.76, 11.7 | 86.0, 0.61 | 0 |
| `bl_slow_bpm` 100 / `bl_fast_bpm` 110 | 77.3, 0.72, 0.75, 11.8 | 69.9, 0.63 | 0 |
| + `sl_dyn` 1 | byte-identical to the row above — never enters QUIET/DROP on phone audio | | |
| + `calm_enabled` 1 (defaults) | 25.4, 0.22 — calm 90 % of PULSE time | 22.6 (calm 97 %) | 0 |
| + calm lo .20 / hi .28 | 55.6 (calm 36 %) | 45.8 (calm 52 %) | 0 |
| + calm lo .15 / hi .22 | 69.7 (calm 9 %) | 63.0 (calm 14 %) | 0 |
| + `evidence_gate` 1 | 41.3, 0.39 | 30.4 | 7 (max 8.3 s) |
| + `bl_density_heard` 1 | 91.4 | 59.4 | 11 (max 35.7 s) |
| + `bl_stride_per_song` 1 | 99.7 (no effect) | 84.1 | 0 |

- 94 % of swaps are BarCadence grid swaps (`bl`), in pulse AND no_pulse: the clock locks on
  ambient, rubato piano and speech and the grid swaps every 1–2 beats. `blh` adds ~6 %.
- Level cannot mark a quiet part on the phone: the source breakdown of edm_running is −3…−4 dB,
  the phone hears −1 dB (raw rms 0.149 → 0.13); the songwriter's drumless intro is as loud as
  the drums. That is why `sl_dyn` never fires.
- Which captured signal separates pulse / no_pulse sections (`tools/eval/pulse_features.py`, AUC,
  6 s windows, 34+12 / 230+36 / 173+123 windows in collect_real_l / base / devreal_P): OSF comb
  (4-tooth periodicity) 0.80, b5 rise autocorrelation 0.76 (0.95 on today's), onset/OSF
  autocorrelation 0.75–0.76, native tempo conf / bank conf / salience 0.66–0.68. 12 s windows do
  not raise it (0.79). No single signal is good enough for a binary beat / no-beat switch on the
  phone: ~20 % of windows go the wrong way, which is exactly how `calm`, `evidence_gate` and
  `bl_density_heard` failed in the field.

Direction (not built yet): no binary switch. Let the evidence set the RATE continuously and
slowly — strong pulse: the tempo stride; weaker: every bar; none: every 2 bars, never slower than
~4 s — on the music's tempo grid, with a hold of several bars between rate changes so a section
keeps one pattern. A wrong guess then costs "calmer but still on the tempo", never a freeze or a
flicker. Level 3: software-architect first.

## `bl_dh_rate` — DensityHeard v3 (2026-10-04, WIP, dark, NOT reviewed)

Design: software-architect GO-WITH-CHANGES — no new module; DensityHeard owns a rate LEVEL (tempo /
bar / two bars), BarCadence keeps the only stride owner, the level enters through
`sectionStrideOverride`; never a hold (gap capped at 4 s); slower step after 24 s since the last
change, faster step after 4 s of continuous evidence; `blh` hits off and grid edges always heard
below the tempo level; PulseState stands aside while it is on. v2 (`bl_density_heard` hold,
BarCadence `densityStride`) deleted — it froze the field 19–45 s.

Calibration on phone clarity (`tools/eval/dh_calibrate.py`, 14 528 half-second samples, c8 AUC
0.83): defaults ev 0.30 / 0.45 / 0.60, lo 0.24, lo2 0.15, hold 24 s, up 4 s, release 8 s →
simulated pulse 76 % at tempo, no_pulse 35 % at tempo / 53 % two bars, 2.2 level changes/min.

Phone replay, 13 full real tracks (`phone_eval.py --matrix collect_real_l`, base = live +
`bl_slow_bpm` 100 / `bl_fast_bpm` 110; flag-off output byte-identical to before, 47.30):

| arm | pulse swaps/min / steady | no_pulse swaps/min / steady | holds > 5 s |
|---|---|---|---|
| off | 77.3 / 0.75 | 69.9 / 0.63 | 0 |
| `bl_dh_rate` 1 | 66.9 / 0.69 | 51.3 / 0.51 | 0 |
| + strict (ev .32/.50/.65, lo .28/.18) | 63.7 / 0.69 | 48.0 / 0.49 | 0 |
| + max stride 8 | 66.6 / 0.70 | 50.6 / 0.52 | 0 |
| ablation (on, level forced tempo) | identical to off | | |

Per track: speech 74 → 31/min, ambient 69 → 48, fingerpick 73 → 51, Chopin 57 → 54; clear EDM
and the Entertainer unchanged. Gate (architect): no_pulse ≤ 40/min — NOT met; steady ≥ 0.75 —
NOT met (the level moving between 2- and 4-beat gaps inside a section lowers it); pulse ≥ 0.85 ×
off — met; no hold > 5 s — met.

Why not met: c8 alone (AUC 0.83) leaves no_pulse at the tempo rate ~35 % of the time, and on
ambient / rubato the clock reads fast tempi (stride 2 = 60+/min). Next, in order: (1) does the
clock's tempo on no_pulse material explain the residual rate (ambient 48/min at a "bar" stride
means ~190 BPM)? (2) a second witness for "no beat" — b5 rise periodicity / OSF comb (AUC 0.76 /
0.80, partly independent) — measured on the same windows before any code; (3) only then retune.
Not merged, no device run, no adversarial review yet.

### Graded rate (2026-10-05 night, commit after a68af90)

Findings that changed the design: (1) the first answer stamped a "change", so every calm track
swapped on every beat for its first ~33 s — fixed (the start is not a change); (2) a second
witness (b5 rise periodicity, OSF comb) and an evidence-persistence rule do NOT lower no_pulse
tempo time (collect 0.48 → 0.42 at best): the residual is a REAL played pulse (Chopin's
accompaniment c8 p50 0.28, fingerpick 0.17–0.25), not noise. So the rate is graded by strength:
tempo while c8 ≥ `bl_dh_rate_hi` 0.45 (drums: EDM 0.57–0.66), HALF (≥ every 2nd beat) on weaker
evidence or c8 ≥ `lo` 0.30, bar below, two bars under `lo2` 0.15.

| set (base = live + bl_slow/fast 100/110) | pulse swaps/min off → on | no_pulse off → on | pattern changes/min | holds > 5 s |
|---|---|---|---|---|
| collect_real_l (13, 10-04) | 77.3 → 59.7 | 69.9 → 44.2 | 11.8 → 7.6 | 0 → 0 |
| devreal_P (13, 10-01) | 73.1 → 66.1 | 75.8 → 48.3 | 11.2 → 6.8 | 3 → 3 (pre-existing, same) |

Per section (collect): EDM fotf/straight identical; edm_running 71 → 63; Entertainer 91 → 83;
ballad 86 → 49; strum 87 → 45; waltz 96 → 33; mountain_king 91 → 58; speech 75 → 27; ambient
69 → 32; fingerpick 73 → 45; Chopin 57 → 54. The architect's pulse gate (≥ 0.85 × off) is
missed on collect (0.77) BY DESIGN: the calmer "pulse" sections are drumless (ballad, strum, waltz,
orchestra) — the owner's "follow the music's tempo, calmer without a beat". Owner to judge by eye.

### Final state of the night (2026-10-04/05, d4f3b9f, review PASS round 2)

Corpus (78 tracks, base = live + `bl_slow_bpm` 100 / `bl_fast_bpm` 110): flag off 63.24 = identical
to the pre-change run on every track (max diff 0.0); flag on **64.11** (+0.87). Gains: room isolated
chords +31.9, Chopin +16.6, fingerpick +13.7, ambient +13.7, ballad_72 +12.7. **Eval gate NOT met —
four tracks below −2:** songwriter −11.4 (latency metric: 4 on-beat swaps in a row never come at
stride 2/4 with its on_beat 0.19 — the phase defect, not the rate), waltz −10.2 (the app reads the
wrong octave: a "bar" at the app's tempo is ~10 true beats), song_14 −5.5, song_6 −2.2 (latency on
the drum entry). Phone replay: collect no_pulse 69.9 → 38.5 swaps/min, pulse 77.3 → 52.6, pattern
changes 11.8 → 6.2/min, no hold > 5 s in music (speech 5.5 s); devreal_P no_pulse 75.8 → 42.3, its 3
holds > 5 s are identical with the flag off. Review history: round 1 CHANGES_REQUIRED (4 major:
upMs latch, cap on the wrong tempo, no wiring test, docs) → fixed; round 2 PASS (minors fixed in
d4f3b9f). Owner to confirm: with the flag on, the watchdog / txm may fire in PulseState NO PULSE
(PulseState stands aside; CLAUDE.md rule 7). Not for the live row until the owner accepts the four
regressions or they are fixed; device A/B + by-eye test next.

**Drum entry (2026-10-05 night):** both short windows at once (c3 and c2 ≥ 0.45) now count as strong —
drums coming back light them while the 8 s window still spans the break (song_6: c3/c2 0.53/0.66 at the
entry, c8 0.07 for 7 s more). Corpus 64.11 → 64.14, song_6 no longer below −2; still below −2: songwriter
−11.2, waltz −10.2, song_14 −5.6 (phase / octave, not the rate). Phone: collect no_pulse 38.8, pulse 55.4,
no hold > 5 s in music. Not re-reviewed (3-line change, tests green). Phone: 1.6.7+112.

**Owner decision (2026-10-05):** with `bl_dh_rate` on, the watchdog / txm firing in PulseState NO PULSE
is ACCEPTED (asked directly against CLAUDE.md rule 7: "Dovoljeno, pusti"). Not a blocker for this flag.
Device A/B `ab_rate` (28 runs, near) started 2026-10-05 on 1.6.7+112.

### Device A/B `ab_rate` (2026-10-05, 1.6.7+112, near, 7 tracks × ABBA = 28 runs) — paired replay decides

Device score (noise, for the record): near repeat |a−b| median 2.1, max 12.0. Note: marker level −44 dB on most
cells (−22 dB on 10-04) — the marker was faint, but all runs aligned (valid 1).

Paired replay of the SAME 28 traces, A = live + bl_slow/fast 100/110, B = A + `bl_dh_rate=1`
(`phone_eval --matrix ab_rate`, eval/phone/abr_off, abr_on): total 49.67 → 51.09.
- no_pulse swaps −46 % (behaviour.py ALL no_pulse 29.0 → 15.8/min; the clip is 60 s inside a 148 s
  reference section, so absolute /min is diluted — compare off vs on only); speech np_viol 54–88 → 8–13.
- edm_running_breakdown +18…+21 on 3 of 4 cells (its breakdown: no_pulse violations 25 → 0).
- **entertainer −13.7 / −11.1 on 2 of 4 cells** (−2.2, −0.7 on the others): pulse swaps 77 → 48, on_beat
  0.30 → 0.17, legal_stride_share 1.0 → None. The app reads the Entertainer at ×2 (issue-19); the
  graded "half" rate on a ×2 grid lands on the wrong half of the beat. Same defect as the corpus
  regressions (songwriter, waltz, song_14): tempo/octave, not the rate.
- straight_to_the_light, strum, ambient unchanged within ±1 (strum +0.8…+3.8).

**Verdict:** does what it was built for (no_pulse −46 %, no new hold > 5 s); not for the live row while
the ×2 tempo defect exists — re-run this paired replay after the issue-19 lever. Stays dark.

### Follow-up 2026-10-06: why `bl_dh_rate` loses songwriter and waltz (branch `feat/issue-18-dhr-losses`)

Offline only. Base = live 1.6.7 + `bl_slow_bpm=100 bl_fast_bpm=110 bank_veto=1 bank_veto_oct=1 bank_veto_down=1`
(L4), arm = base + `bl_dh_rate=1`. Corpus (78, HEAD a742aa7): `eval/t18_base` 64.28 → `eval/t18_dhr` 65.17; below −2
only songwriter −11.2 and waltz −10.2 (song_14 / song_6 no longer, L4 fixed them). Scripts: `eval/t18_diag/`.

**Diagnosis per stage (corpus traces, `eval/t18_diag/diag.py`, `swaps.py`, `win.py`):**

- **songwriter −11.2 = latency −100 (−10.0 pts) + on_beat −8 (−1.2). Not the rate, not the cold start.** Tempo is
  ×2 in both arms (app 132.2 vs truth 66.7, tempo 0), stride 100 in both. The intro (no_pulse, 0–43.5 s) drops the
  level to `half` at 31.8 s; the drums enter at 43.5 s but read WEAK on the 0.3–1 s autocorrelation for ~7 s
  (c8 0.15–0.28, c3 0.12–0.47), so `half` holds to 57.4 s. `half` is stride 2 — the SAME stride the tempo rule gives at
  132 BPM (`fast`), so the rate is unchanged (every true beat in both arms). What changes is `_dhSlow`
  (`visualizer_effects.dart:560`): below the tempo level the `blh` heard-onset hits are suppressed while the grid
  leads (`:2900`). In the base the four swaps that make the first stable run are `blh` hits on the drums
  (43.75–46.49 s, phase 0.04–0.05, latency 0.03 s) over a grid sliding 0.23 → 0.42 beat late; in the arm every swap
  is a grid edge, one per true beat, +45…+117 ms late (phase 0.03–0.13; in-⅛ 0.91 vs 0.55 in 40–50 s) — four in a
  row inside ±70 ms only at 51.7 s → latency 8.2 s → component 0. Whole track in-⅛ 0.352 → 0.362 (not worse).
- **waltz −10.2 = stride −76.9 (−11.5 pts), on_beat +9.1. The rate itself, on a wrong non-octave tempo.** Truth
  214.3 (quarters); the app reads 140 (25–67 s, 3:2) and 100 (100–150 s, 2.14×) — tempo 0.23 in both arms (issue-19:
  detection, no detector reads 214/107/71). DensityHeard reads the drumless orchestra as weak (c8 p50 0.14–0.17,
  phone 0.12, issue-21) → `bar`/`twoBars` = 4 app beats = 6.0 / 8.6 true beats → every counted pair `other`
  (0/9 legal). The base's 77 is a coincidence of the wrong tempo: 1 app beat = 2.14 true beats, counted as stride 2
  (20/26). No rate slower than one app beat can be legal on this grid. Not the cold start (the loss is in 25–150 s).
- Issue-21's cold-start fix (first window not strong) is a different mechanism (first 18 s) — not pursued here.

**Plan written before any change (falsifiers, held-out set).**
- Tune set: corpus + phone `base` + `collect1`. Held out (no constant chosen on them): phone `base_n`, `devreal_P`,
  `ab_oct`, `ab_oct_rooms`, field_eval.
- F1 (songwriter): `half` must not be "slow" while its stride equals the tempo rule's stride already in force
  (BarCadence `fast` → 2): then the level changes nothing and the onset paths stay as at `tempo`. Falsified if
  (a) corpus songwriter latency stays 0 or the corpus has any track < −2 vs base other than waltz, or (b) on the
  held-out phone sets F1 gives back more than 25 % of the arm's no_pulse violation cut (base_n arm cut measured
  below), or clear-beat on_beat / in-⅛ falls below the arm by > 0.01, or field holds > 5 s rise.
- Waltz: no rate lever is attempted (any lever that makes 4 app beats legal here is fitted to the stride metric's
  coincidence — the issue-27 failure mode). Falsifier of "it is the tempo, not DensityHeard": if a held-out phone
  waltz cell with a correct app tempo loses stride under the arm.

**Result (paired replays, same traces; `eval/t18_*`, `eval/phone/t18_{base,dhr,f1}_*`, `eval/field/t18_*`).**

Corpus (tune set, 78): base 64.28 → arm 65.17 → **F1 65.26**. F1 vs base: one track < −2, waltz −10.2 (unchanged);
songwriter −11.2 → 0.0 (latency back to 0.03 s). F1 vs arm: songwriter +11.2, worst synth_vocal_beat_stops_120 −2.1
(latency 1 run), ballad_72 −1.5. no_pulse violations/track 27.2 → 12.96 (arm) → 12.90 (F1). on_beat 0.641 → 0.643,
in-⅛ 0.598 → 0.601, tempo identical.

Phone (score mean; np_viol; clear-beat swaps/min; clear-beat on_beat / in-⅛) — base → arm → F1:

| set | score | np_viol | clear sw/min | clear on_beat | clear in-⅛ |
|---|---|---|---|---|---|
| base (tune, 66) | 47.88 → 48.22 → 48.25 | 1775 → 561 → 563 | 67.7 → 60.9 → 61.1 | .225 → .239 → .233 | .173 → .192 → .189 |
| collect1 (tune, 53) | 65.55 → 65.80 → 65.78 | 750 → 483 → 468 | 66.2 → 65.0 → 65.1 | .589 → .586 → .590 | .536 → .534 → .537 |
| **base_n (held out, 66)** | 46.84 → 47.69 → 47.33 | 1879 → 435 → 435 | 62.6 → 57.0 → 57.2 | .261 → .276 → .276 | .228 → .237 → .239 |
| **devreal_P (held out, 13)** | 48.36 → 49.88 → 49.25 | 1038 → 276 → 273 | 63.7 → 62.6 → 62.9 | .183 → .178 → .182 | .161 → .156 → .160 |
| **ab_oct (held out, 32)** | 53.52 → 54.78 → 55.43 | 276 → 105 → 105 | 66.3 → 63.2 → 63.4 | .220 → .210 → .212 | .193 → .184 → .187 |
| **ab_oct_rooms (held out, 32)** | 35.25 → 28.61 → 28.51 | 386 → 231 → 231 | — (no clear-beat cell) | — | — |

Field (held out, 3 traces, music 26/40/28 min): holds > 5 s 0 / 0 / 0 in all three arms; swaps/min base 79.9 / 80.6 /
77.1 → arm 65.7 / 59.7 / 59.6 → F1 65.2 / 60.2 / 59.2; on_grid .943/.977/.960 → .977/.989/.976 → .961/.981/.971;
NO PULSE share 0 (PulseState stands aside).

- **F1 falsifier: not falsified.** Corpus songwriter latency back, no new track < −2; held-out np_viol give-back 0 %
  (435 = 435, 273 vs 276, 105 = 105); clear-beat on_beat / in-⅛ within ±0.004 of the arm (none below by > 0.01);
  field holds unchanged (0). Per-cell F1 vs arm on held out: base_n −0.36 (songwriter 023 −13.3: stride share from
  2 → 0 pairs; jump_100_140 crowd −9.1: one stride-3 pair), devreal_P −0.64 (mountain_king latency 2.4 → 5.7 s =
  back to base; songwriter on_beat .15 → .29, in-⅛ .22 → .39, latency 58 → 25 s), ab_oct +0.65. Small-sample
  stride / latency components dominate these swings; no aggregate moved.
- **Waltz falsifier: not falsified.** devreal_P waltz (full track, held out): base 27.9, arm 26.7, F1 25.3; stride
  33 → 27 → 17 from 3–11 pairs, tempo 1.5 % in every arm — the corpus −10.2 does not reproduce on the phone at that
  size; the cause is the tempo (issue-19 detection), not DensityHeard.
- **The arm costs ab_oct_rooms −6.6** (far / crowd rooms, 20 cells < −2: strum, songwriter, Entertainer,
  mountain_king). Mechanism, from the cells: the calmer rate leaves 0–2 on-beat consecutive pairs on these wrong-tempo
  clips (tempo strict 0–0.12), so the 15-point stride component drops out (base had it at 100 from 1–8 pairs) or
  latency goes to 0. np_viol there 386 → 231. Not fixed by F1 (−0.11). A real limit of a rate lever on wrong tempi.

**Verdict.** F1 fixes the songwriter loss (its cause was `_dhSlow`, not the rate) and is kept on the branch (dark,
inside `bl_dh_rate`). **The corpus gate still fails on waltz −10.2**; no rate lever can fix it without fitting the
stride metric's coincidence on a 2.14× tempo — it needs the waltz's tempo (issue-19), or the owner's acceptance.
`bl_dh_rate` stays dark. A/B expectation if run: `blh` swaps back in `half` stretches on slow songs read ×2; no_pulse
swaps/min −45…−55 % as before; far-room clips of drumless music swap ~half as often. **Revert:** `bl_dh_rate` = 0;
code: `_dhSlow` back to `level != null && level != DhLevel.tempo`.

**Fresh held-out set `ab_dhr` (device batch of 2026-10-06, 24 near cells, 6 tracks; replayed after the code was
fixed, nothing tuned on it).** Base → arm → F1: score 46.67 → 44.84 → 44.98; np_viol 882 → 407 → 417; clear-beat
swaps/min 64.4 → 61.3 → 62.0; clear-beat on_beat .207 → **.179** → .208, in-⅛ .173 → **.143** → .173. The plain
arm lowers on-beat on clear drums here (straight 001: on_beat .59 → .28); F1 restores both to the baseline. Still
< −2 with F1: songwriter near_2 / near_3 −12.9 / −13.6 and near_1 −4.0 (swaps 56–64 → 22–39, tempo 0 at the app's
reading, so the stride component loses its 1–2 pairs and drops out), edm_detection near_2 −9.6 (stride from one
pair to none, swaps 64 → 62). **The songwriter fix is a corpus fix; on the phone songwriter still loses** where the
app's tempo is not the ×2 that F1 needs. Raw: `eval/phone/t18_{base,dhr,f1}_abd`.

### Review of F1 (2026-10-06): PASS, with a correction to the evidence

Adversarial review PASS (no blocker, no major in code); every number recomputed from the raw score.json files.
- **F1 is in-sample.** It was designed on songwriter's corpus trace. On held-out data it is NOT a confirmed gain:
  all four ab_dhr songwriter cells F1 == arm; base_n songwriter_023 F1 −13.3 vs arm. The ab_dhr "F1 restores
  clear-beat on_beat" comes from one cell (straight_to_the_light_001: arm .28, F1 .59 = base); edm_detection_007
  F1 −3.5 vs arm (on_beat .49 → .35). F1 vs arm held-out: base_n −0.36, devreal_P −0.64, ab_oct +0.65,
  ab_oct_rooms −0.11, ab_dhr +0.14 — neutral. Read ab_dhr as a passed no-harm check, not a confirmation.
- Known limits (minor, not fixed): `_dhSlow` compares DensityHeard's nominal stride, not the stride in force
  (with `bl_dh_rate_cap_ms` near its 2000 floor, `evidence_gate` or the `sl_dyn` DROP stride the same songwriter
  mechanism can return); `_tempoStride` freezes while `BarCadence.calm` is set (`sl_dyn` QUIET + `bl_dh_rate`).

**Status of `bl_dh_rate` for promotion:** fails the eval gate on waltz (−10.2, wrong tempo 140/100 vs 214, a
stride-metric artefact — not fixed on purpose) and loses −6.6 in far / crowd (ab_oct_rooms). Wins: NO PULSE
violations about halved everywhere (ab_dhr 882 → 417, base_n 1879 → 435). Promotion needs the owner's decision
on the gate (rule 1) — it cannot pass it as is.

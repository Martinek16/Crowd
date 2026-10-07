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

<<<<<<< Updated upstream
## Release / hold retune for the owner's breakdown symptom (pre-registered 2026-10-07, before any run)

Owner's eye test 2026-10-06 (live config): after clear drums, in the calm part / vocals before a drop, the
colour "changes on everything". Probe: kicks ~30 → 0–8 per 5 s, swaps stay 1.0 per beat. Replay of all
held-out phone sets: live+L4 no-pulse 80.6 swaps/min vs pulse 77.6 (no correlation); + `bl_dh_rate` 47.3
vs 58.9. Suspects: `bl_dh_release_ms` 8000 (tempo rate 8 s after the last evidence) and
`bl_dh_rate_hold_ms` 24000 (no step down within 24 s of the last level change) — a breakdown is 8–30 s.

Arms (config only, APK 1.6.7+115, no F1): base = L4 + `bl_dh_rate=1`; R2H8, R4H12, R2H24, R8H8
(release ms / hold ms). Tune on `--matrix base` + collect1 + corpus only. Held out: base_n, ab_dhr_rooms,
rep_phase.
**Kill an arm if, on the held-out sets vs base:** no-pulse swaps/min fall < 20 %, OR pulse swaps/min on
clear-beat tracks (straight, edm_detection, running_breakdown) fall below 0.9 ×, OR their
swap_in_eighth_share falls > 0.01, OR holds > 5 s appear in field_eval, OR a corpus track drops > 2 vs base
(waltz/songwriter already known).

**Result (2026-10-07): REJECTED by its own criterion.** Tune: release 2000 drives it, hold does not (base 48.22 →
R2H8 51.60 / R2H24 51.71 / R4H12 48.32 / R8H8 48.12; c1 65.80 → 66.92 best). Held-out, R2H24 vs base
(`eval/phone/ho_{base,r2}_*`): no-pulse swaps/min base_n 41.5 → 35.1 (−15 %), ab_dhr_rooms 40.1 → 33.7 (−16 %),
rep_phase −2 %, collect_bd −7 % — all under the −20 % bar; clear pulse swaps 0.91–0.97×; score base_n
+4.6, ab_dhr_rooms +9.6, rep_phase −1.1, collect_bd −2.5. Why it cannot work: on the phone running_breakdown
(collect_bd, full track) `bl_dh_rate` sits at `bar` in the drum part AND the breakdown (c8 0.16–0.31 vs 0.08–0.17),
~5 swaps per 10 s throughout — c8 has no within-song contrast there. Next: issue-29 (relative signal).

## Threshold recalibration of `bl_dh_rate` (pre-registered 2026-10-07, before any run)

issue-29 (falsified relative signal) found the cause of "drums and breakdown both at `bar`": inside
running_breakdown plain c8 does separate (within-track AUC 0.93 / 0.78), but the phone's drum part sits at
c8 p50 0.24–0.25, under `bl_dh_rate_lo` 0.30 and far under `hi` 0.45 (calibrated when EDM read 0.57–0.66).
Arms (config only): T1 hi .30 lo .20 lo2 .10 ev .20; T2 hi .25 lo .18 lo2 .10 ev .18; T3 hi .35 lo .22 lo2 .12 ev .22.
Tune on `--matrix base`, collect1, collect_real_l. Held out: base_n, ab_dhr_rooms, rep_phase, collect_bd, ab_dhr_bd.
**Keep an arm only if, on the held-out sets:** clear-beat (straight, edm_detection, running_breakdown) pulse
swaps/min ≥ 0.95 × L4-only (the drums get their rate back), AND no-pulse swaps/min ≤ 1.10 × L4+`bl_dh_rate`
default, AND clear in⅛ not down > 0.01 vs L4+`bl_dh_rate` default, AND no corpus track −2 vs it, AND no holds > 5 s
in field_eval.

**Result (2026-10-07): REJECTED.** Tune (base / collect1 / collect_real_l): T3 closest (clear pulse 0.94–0.99 × L4-only,
no-pulse 1.01–1.15 × dh default); T1/T2 worse on no-pulse. Held-out, swaps/min no-pulse · clear-pulse · clear in⅛
(L4-only → dh default → T3): base_n 84.9·60.0·.228 → 41.5·54.5·.237 → 42.1·55.1·.238; ab_dhr_rooms 76.2·67.2·.251 →
40.1·62.2·.250 → 40.4·65.4·.247; rep_phase 83.7·63.3·.206 → 41.9·59.8·.203 → 41.9·59.9·.204; collect_bd 90.0·64.6·.243 →
44.4·54.5·.228 → **57.4**·60.0·.232. Fails: collect_bd no-pulse 1.29 × (> 1.10), clear pulse 0.92–0.93 × on base_n and
collect_bd (< 0.95). Lowering the thresholds lifts the breakdowns with the drums — the c8 overlap issue-29 measured.
The `bl_dh_rate` defaults stay the best arm: no-pulse swaps/min about halved (≈ 80 → 42), clear-beat pulse rate
0.84–0.93 × L4-only, in⅛ unchanged.
=======
## `bl_dh_rate_hi` only, live stride thresholds (pre-registered 2026-10-07 16:xx, before any run)

Owner eye test: "every 2nd beat on the main beat is annoying". With LIVE thresholds (120/140) `bl_dh_rate` still
cuts edm_detection on ab_dhr 479 → 290 swaps (DH levels half/bar), drum c8 on the phone 0.24–0.40 < hi 0.45.
Arm H30: L4 + `bl_dh_rate=1` + `bl_dh_rate_hi=0.30` (lo / lo2 / ev unchanged). Tune: base, collect_real_l.
Held out: ab_dhr, collect_bd, rep_phase, base_n. **Keep only if** on held-out: clear-beat pulse swaps/min ≥ 0.90 ×
live, AND no-pulse swaps/min ≤ 1.10 × the default-dh arm, AND clear in⅛ not down > 0.01 vs live.

**Result (2026-10-07): H30 REJECTED** (held-out ab_dhr clear 0.87 × live, no-pulse 1.12 ×; collect_bd 0.83 ×, 1.16 ×,
in⅛ −0.033; rep_phase and base_n pass). Promotion batches (device 2026-10-07, live vs L4 + `bl_dh_rate`, paired):
promo_ab (edm_detection + running_breakdown, 10 cells) no-pulse 147 → 95, clear 110 → 82 (H30 98), in⅛ .202 → .183;
promo_ab2 (14 of 20 cells, JBL battery died) running_breakdown clear **62 → 30** (0.47 ×, H30 identical), no-pulse
91 → 42. Corpus vs live: L4 alone 63.28 → 64.33, 0 regressions (gate PASS); L4 + `bl_dh_rate` 64.59 with songwriter
−11.2 and waltz −10.2 (gate FAIL). field_eval L4 + dh: 0 holds, swaps/min 110 → 78.
**Verdict:** L4 is ready for the fleet. `bl_dh_rate` is not: on the phone some clear drum tracks read as weak
(running_breakdown drum c8 0.16–0.31), so it halves their beat — the owner's "every 2nd beat on the main beat".
Every threshold moves drums and calm parts together (overlap measured by issue-29). Next needs a better drum
detector, i.e. native work (issue-28 kick band: b0 late from a 2048-pt FFT every 2nd frame).
>>>>>>> Stashed changes

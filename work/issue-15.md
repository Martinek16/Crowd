# issue-15 — the show works in every condition: fixed goals, test matrix, weak points first

**Status:** goals set 2026-10-03, baseline running. Branch `feat/all-conditions` (from
`feat/dynamics` 889190f, worktree `C:\Crowd\crowd_test`). Nothing merged to main.

## Owner (2026-10-03)

"Do what you think is best so that it works in the end. Check everything, mostly the weak
points: exact — not late, not early — clear changes, no freezing. Dynamic, not the same thing
every time. First set the goals, then bring in all the agents, and do not keep changing things
in between."

## Goals — frozen for this effort

The goals are SPEC.md rules turned into pass/fail numbers. They do not move while the work runs;
only the owner changes them. "Clear beat" = `fotf_`, `drop_`, `band_`, `edm`, `gs_*`, `synth_song_*`
pulse parts; "hard" = piano, guitar, waltz, orchestral, ballad, rubato.

| id | what the owner sees | metric (tools/eval/metrics.py) | target |
|---|---|---|---|
| T1 | on time, not late, not early | `on_beat` in pulse | clear ≥ 80, hard ≥ 60 (device) |
| T1b | | `swap_offset_ms` (signed median, seen swap − nearest beat, + = late) with `swap_in_eighth_share` | \|median\| ≤ 30 ms and ≥ 0.8 within ±⅛ beat, device |
| T2 | follows the real tempo | `tempo` strict ±4 % | clear ≥ 90, hard: octave-tolerant ≥ 80 |
| T3 | never freezes while music plays | `pulse_max_hold_s` | ≤ 5 s on every pulse track |
| T4 | calm when there is no beat | `calm` gate (no forced swap, on grid, ≥ 4 beats) | 0 FAIL on tracks whose reference is checked |
| T5 | starts fast | `latency` gate: first stable swap | ≤ 5 s on every track; median ≤ 2.5 s |
| T6 | clear, regular changes | `stride` | ≥ 95 |
| T7 | every room | device score per condition vs. medium/near | no track −10 or worse, no FAIL that appears only in one condition |
| T8 | real phone mic | `field_eval.py` on the field traces | no hold > 5 s; NO PULSE share on clear-beat traces ≤ 10 % |
| T9 | same input, same show | `deterministic` | true on every track |

## Method — so nothing churns

1. Baseline once: offline eval on the whole corpus (synth 52 + synth_mus 14 + real 13), field_eval,
   device matrix on the installed build. Every later number is compared against it.
2. Reference check first: a real track's score counts only after its `reference.png` and pulse
   segments are checked (overrides.json where the tracker is wrong).
3. Weak points ranked by (goals missed × tracks affected). One lever at a time, worst first.
4. Every lever: its own `work/issue-<n>.md`, dark flag, unit tests that try to break it, offline eval
   ≥ base with no track −2, field_eval not worse, then the device — two arms back to back, two
   repetitions each, the same conditions. Adversarial review before it counts as done.
5. A lever that does not move its goal on the device is reverted, not tuned again.

## Campaign runbook — start here (any chat)

Worktree `C:\Crowd\crowd_test`, branch `feat/all-conditions`. Procedure for the lead session:
`.claude/skills/test-campaign/SKILL.md` (this branch). Bench: `bash tools/device/bench.sh check|start|status|stop`.

**Pipeline (one lever at a time, device and offline overlap):**
lever k offline (1 agent, then verify + 1 reviewer) → build APK with every passed lever, all dark →
queue `ab_<k>` → the phone runs it unattended while lever k+1 is worked offline → read
`eval/reports/ab_<k>.md` → keep (config on later) or revert.

| step | issue | what | offline gate (phone_eval + make eval) | device A/B | est. wall / tokens |
|---|---|---|---|---|---|
| L1 | 16 | `bl_snap_hold_freq` (done, dark) | passed | `ab_shf` 2026-10-04: NEUTRAL (paired 53.77 → 53.76) | done / — |
| L2 | 17 | PhaseResolver (`bl_pr`) — REJECTED 2026-10-04 on the device (paired in⅛ 0.228 → 0.181) | in⅛ up on matrix + devP, ≥ 63.65, no track −2 | `ab_pr` (A = L1, B = L1+pr), near+crowd, 32 runs, ~1 h | 1.5 h / ~250k |
| L3 | 22 | REJECTED 2026-10-04 (target 65 fails the gate on exact truth; real-clip −50 ms open) — fire lead: swaps seen ~50 ms early (lead vs reference beat, not goff) | \|swap_offset\| down on collect1 + matrix, no track −2 | `ab_lead` 32 runs, ~1 h | 2–3 h / ~350k |
| L4 | 19 | tempo on real non-EDM (octave, 3:2, held; issue-10) — `bank_veto_oct+down` KEEP on near 2026-10-06 (paired 53.17 → 53.52, entertainer strict +0.09…+0.24, 0 cells down); far/crowd `ab_oct_rooms`: bit-identical, never fires — far room puts the bank on 3:2 (entertainer 138 for 93.7), not ×2. FINAL KEEP, awaits owner field test | tempo strict up on matrix + devP | `ab_tempo` 32 runs, ~1 h | 3 h / ~400k |
| L5 | 20 | start-up T5 — NO LEVER 2026-10-05: two stages in series (cold tempo, then phone phase at chance = T1); `tc_period_min_clar` 0.3 / `bl_op_warm` / both: ≤ 5 s 15 → 14 / 15 / 16 of 131 | first-stable ≤ 5 s share up on collect1 + matrix | `ab_t5` 32 runs, ~1 h | 3 h / ~400k |
| L6 | 21 | NO PULSE T4 — DIAGNOSED 2026-10-06, no lever meets T4+T8: only `dh_c8` separates on the phone (AUC 0.877, ceiling); calm's band-rise 0.707 explains its 90 %. Best knob `bl_dh_rate` (violations base_n 2035 → 474) fails the corpus gate (songwriter −11.2, waltz −10.2); rest is cold start. Next: label field traces, then DensityHeard cold-start lever (issue-21) | calm violations down, NO PULSE on clear beat ≤ 10 % (field_eval) | `ab_t4` 32 runs, ~1 h | 3 h / ~400k |
| F | 15 | all passed levers on vs live, full matrix | — | `final` baseline plan, 66 runs, ~2 h | — |

Total: ~16 h of offline agent work (≈ 2.2 M tokens, sequential — parallel agents hit the API
session limit and lose their work) and ~7.5 h of unattended device time (one night). Then the
owner's evening field test by eye with the final arm (probe_on), then config on per lever.

**Device verdicts come from the paired replay (2026-10-04).** Two ABBA runs of the same cell
differ by up to 31 points (ab_pr), so a device score delta is unreadable on 4 tracks. Every device
batch records the phone's own feature traces; replay them through Dart with the lever off and on
(`phone_eval.py --matrix <batch> --set ...`) — same audio, no noise — and decide on that.
ab_shf: device +3.2 mean, paired 53.77 → 53.76 (neutral). ab_pr: device +3.7 mean, paired
52.27 → 51.21 and in⅛ 0.228 → 0.181 (rejected). The device run is still needed: it records the
traces at the room/volume in question.

**Room drift on 2026-10-04.** The owner put a blanket over the phone and the JBL (noise outside
the room). Same near track, trace band balance: hi(b4+b5)/b1 −1…−2 dB (10-03 base), −3…−4 dB
(10-04 15:30–16:10), −6…−10 dB after 18:00; level unchanged (raw rms p90 ~0.16 at 0.80 volume).
Today's device batches are a "muffled" room, not `near`: A vs B inside a batch holds, comparisons
with the 10-03 baseline do not. Check `hi/b1` of the first cell before trusting a new batch.

**Rules that keep it cheap:** preflight before every start; the whole plan sits in
`eval/matrix_queue.txt`; nobody watches cells live — one report per batch; offline numbers come
from `tools/eval/phone_eval.py` on recorded traces (`--matrix base`, `--matrix collect1`,
`--dir ../crowd_dyn/eval/devreal_P --marker-at start`), not from new device runs; one agent at a time,
short hand-backs; an A/B needs ABBA (two near runs differ by up to 23 points).

## Decisions on the measurement (2026-10-03, before any DSP change)

- **T1b metric.** `grid_lag_ms` is measured on `beat` rows, which on real music are spread evenly
  over the beat phase (21/22/25/21/11 % in five bins on straight_to_the_light): the median is ~0
  by symmetry, a random grid passes. T1b now reads the SWAPS the viewer sees:
  `swap_offset_ms` + `swap_in_eighth_share` (metrics.py, reported only, not in the score).
- **Reference policy B for real tracks** (eval-benchmark audit): pulse = a regular beat-level
  pulse is audible (SPEC R1 "a regular pulse is audible"), harmonic or percussive. So a stride
  piano (Entertainer), a waltz strain and a piano ostinato are pulse; rubato Chopin, fingerpick
  drift, speech, ambient are no_pulse. 11 of 13 real tracks got overrides.json (beats too on
  Mountain King: beat_this halved the level at 119 s while the music accelerates). Policy A
  (percussion only) would leave almost nothing "hard" to measure. Owner may overrule.
  To listen: ballad 7–35 s, heart_on_redial strum parts (marked provisional).
- **Sync marker after the track.** Five clicks before the track locked the clock at 122–210 BPM,
  conf 0.85, before t = 0, so device start-up measured a re-acquisition from a wrong tempo, not a
  cold start. `marker.played` now appends it; `score_device --marker-at start` rescoring old logs.
- **Known open metric gap:** `blh` (`bl_heard` hit) commits with `forced: true` but is not in
  `no_pulse_forced_paths` — left as is (scoring.json is owner-confirmed), reported here.

## Findings that rank the weak points

- **NO PULSE:** 90–93 % of no_pulse violations are ordinary BarCadence (`bl`) swaps at stride 1–2
  with the clock locked at conf 0.85 even on an ambient pad. `calm_enabled` is off live
  (killed 2026-10-01 on the phone: NO PULSE ~90 % on clear beats). Offline with it on:
  ossuary 215 → 2, speech 198 → 4, ballad 45 → 1. The open question is the detector on the phone.
- **Start-up:** (a) cold: the clock stays `searching` 23.7 s on edm_detection with bpm 128.0 ±0.2,
  conf ~0.7, `fs` swapping on its timer; 3:2 aliases (175/179 for 120/118) at the start;
  (b) after no_pulse the clock is already `locked` 0.85 on a wrong tempo from non-percussive
  material, so `bl` swaps at once but off the beat.
- **Phase:** sawtooth and slow slides (above); straight_to_the_light offline sits in anti-phase
  (−0.39 beat), edm_detection −90 ms constant.

## Device baseline, 2026-10-03 (APK c21e04a = live config, no fixes), `eval/device_matrix/base`

34 valid runs, 6 tracks × (near_a, loud, quiet, far, crowd, near_b), 60 s clips, JBL.
- **T1 (on time) is the main failure on the phone:** swap_in_eighth_share 0.02–0.77, mostly
  0.05–0.4 (target ≥ 0.8); swap_offset from −183 to +224 ms. The SAME track in the SAME room
  differs run to run: straight near_a 0.035 (+176 ms, off-beat) vs near_b 0.41 (−3 ms);
  edm_detection on_beat 0.52 vs 0.17. The phase lock lands on a random phase.
- **T5 start-up:** first stable swap mostly never (None) or 7–57 s; 2 cells ≤ 2 s.
- **T3 never-freeze: met everywhere** (max colour hold 0.6–3.6 s).
- **T2 tempo:** straight / edm_detection 0.90–0.94; songwriter 0, entertainer 0–0.7.
- `wd` fires in pulse on most cells (1 per clip).
- **T7 per room** (Δ score vs near mean): quiet +3.7, crowd −5.2, far −7.0, loud −8.0 median;
  but the near repeat itself differs by median 5.4, max 23.2 — rooms are inside the run-to-run
  noise; the phase randomness dominates. Flagged: loud entertainer −22, songwriter −20, crowd
  songwriter −19, far straight −13 (unconfirmed).
- Laptop speaker (`small`) dropped: the phone does not hear it, and the JBL powers off meanwhile.

### Full baseline done 18:27 (66 runs, 11 tracks, all valid)

T7 median Δ vs near: quiet +0.0, loud −0.2, far −0.5, crowd −2.1 (near repeat median 3.1, max 23.2).
Rooms barely move the median — the app is about equally (in)accurate in every room; the outliers
(jump −26/−32 in loud/far, entertainer −22 loud, songwriter −19/−20) are unconfirmed single runs.
T7 is not the weak point; T1/T5/T4 are.

### Phone-trace replay of the 34 device clips (`phone_eval --matrix base`)

| arm | score | swaps within ±⅛ beat (mean) | clips ≥ 0.6 |
|---|---|---|---|
| live | 48.16 | 0.236 | 2/34 |
| bl_snap_hold_freq=1 | 48.53 | 0.245 | 2/34 |
| bc_confirm_window_frac=0.25 | 47.99 | 0.222 | 2/34 |
| both | 47.89 | 0.218 | 2/34 |

0.25 is what a random phase gives: on phone input the `bl` grid is not phase-locked at all,
while offline WAV runs of the same tracks are concentrated. The phase source on phone audio is
the problem to solve (T1); the snap fix is real but small.

### Why the phone phase is wrong (2026-10-03 evening)

- Swaps on the phone ARE locked (vector strength 0.41) but often half a beat off: straight +146…+240 ms.
- Leading source on phone audio is `nb` (native isBeat tracker) or `osf`; `bass` rarely reaches its
  confidence. Offline WAV: `bass` leads and is on the beat.
- Through the JBL + phone mic the lowest band peaks on the OFF-beat on house (off-beat bass is
  louder than the kick's sub), band5 (hats) too; bassRaw / band1 peaks sit on the beat but weakly.
- No config arm helps on the 34 clips (snap fix 0.245, confirm window 0.222, phase_live=0 0.193,
  conf_min 6 / 4.5 0.241 / 0.229, antiphase guard unchanged). Needs a resolver for φ vs φ+½ beat
  (design in progress). More phone traces with exact truth: batch `collect1` (53 synth tracks).

### Three causes of off-beat swaps on the phone (DSP prototype, 2026-10-03 night)

1. **Wrong side:** `nb` puts its beat on the "and" 50 % (matrix) / 68 % (devP) of the time; `bass`
   64 % on the beat. A whitened sum of rises in bands 1–4 (sub band + hats excluded) is on the beat
   80–85 %. Prototype resolver "v5" (re-sides nb/osf by 0 or ½ beat, votes + hold, flip = snap):
   offline 63.65 → 63.78, no track −2; phone in⅛ 0.260 → 0.277 (matrix), 0.306 → 0.399 (devP);
   0 flips on random onsets. Architect review pending before implementation.
2. **Lead:** AdaptiveFireLead settles ~90 ms, so swaps are SEEN ~50 ms early (measured against the
   reference beat, not goff). Fixed 40 ms: collect1 0.645 → 0.85, but offline 7 tracks −2 and devP
   worse — needs its own issue.
3. **Tempo:** only 12 of 42 real clips have tempo_strict ≥ 0.8 — on the rest the phase cannot be right
   (songwriter 132 vs 66.7, entertainer 184 vs 91). Issue-10 territory.

## Conditions matrix (device)

`tools/device/matrix.py` (field-test-director protocol): 11 × 60 s windows (10 real + jump),
rooms rendered digitally — near (dry, JBL 0.60), loud (JBL 1.00), quiet (−18 dB), far (hall
RT60 1.8 s, −10 dB), crowd (babble SNR 0 dB), small (laptop speaker 1.00). Baseline order per
track: near_a, the five others rotated, near_b. T7 per cell = score − mean(near_a, near_b); flag at
Δ ≤ −10 or a FAIL that both near runs pass. device_test pins the DspLearner keys + ab_split=0.

## Baseline

### Offline, 2026-10-03, branch HEAD 889190f, live config, `eval/base_all` (1 run per track)

Total 62.92, FAIL 73/78, deterministic on all.

| group | n | score | calm gate FAIL | startup gate FAIL | tempo | on_beat | beat_f | latency | holds > 5 s | grid_lag median |
|---|---|---|---|---|---|---|---|---|---|---|
| real_* | 13 | 48.7 | 13 | 11 | 54.4 | 43.0 | 41.4 | 10.6 | 0/12 | −48 ms |
| synth (signals) | 27 | 70.9 | 9 | 23 | 81.5 | 67.9 | 77.3 | 9.8 | 0/25 | +8 ms |
| synth_mus_* | 14 | 65.0 | 7 | 3 | 96.1 | 78.4 | 63.6 | 37.9 | 0/8 | +19 ms |
| synth_song_* | 24 | 60.4 | 23 | 19 | 77.6 | 62.4 | 55.2 | 22.5 | 5/24 (max 6.6 s) | +9 ms |

- Calm violations (all tracks): under_4_beats:bl 2146, under_4_beats:blh 118, forced:fs 65,
  off_grid:blh 50, forced:wd 34, forced:wk 1. BarCadence keeps its beat stride in no_pulse.
- Start-up: first pulse segment, first stable swap median 6.7 s (50 of 63 over 5 s); 27 segments
  never stable. On b3 the swaps run from 1.7 s at the right rate, but 75–107 ms late until ~5 s.
- Phase on real music: straight_to_the_light sits +40…+60 ms late for 115 s, then locks on the
  off-beat (±210–245 ms) for the last 30 s; edm_detection_mode slides +177 → −54 ms over 60 s
  (wrong period, weak pull). Synthetic b1: steady sawtooth −13…−34 ms.

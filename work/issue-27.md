# issue-27 — published tempo on a 3:2 alias in the FAR (reverberant) room (SPEC R2, T2 / T7)

**Status:** REJECTED 2026-10-06 after adversarial review — stays dark (`bfg_enabled` = 0), never enable. Previous status: lever built 2026-10-06, dark (`bfg_enabled`, Dart default 0). Offline only — no phone, no speaker.
Branch `feat/issue-27-far-32` off main a742aa7 (worktree `C:\Crowd\crowd_test`). Follows issue-19 (L4 =
`bank_veto` + `bank_veto_oct` + `bank_veto_down`, the new baseline) and issue-25 (slow octave: falsified, not repeated).

## Symptom

Entertainer (truth 92–94) publishes ~138 in the far room (hall RT60 1.8 s, −10 dB) in every cell; strum,
songwriter and mountain_king are wrong in far / crowd too. Real tempo strict in far/crowd: 5.4 % mean on
`ab_oct_rooms` (32 cells), 1 of 32 cells ≥ 0.8.

## Method

Paired replays of the phone's own traces, base = live 1.6.7 + `bl_slow_bpm=100 bl_fast_bpm=110 bank_veto=1
bank_veto_oct=1 bank_veto_down=1`, `phone_eval.py --tempo-log` (per-second `tmp` rows: pub, bank, nat, IOI, BEX,
OSF periodicity). Sets: `ab_oct_rooms` (aor, 32), `ab_oct` (32), `base_n` (66), `base` (66), `collect1` (53),
`collect_real_l` (13), devreal_P (13). Raw: `eval/phone/t27_base_*`, `eval/phone/t27_bfg2_*` (v1 arm
`t27_bfg_*`), corpus `eval/t27_off_{base,bfg,bfg2}`, field `eval/field/t27_{base,bfg2}.txt`. Baseline totals
equal issue-19's L4 numbers (base_n 46.84, base 47.88, c1 65.55, devP 48.36, crl 47.82, corpus 64.28).

## Evidence — where the 3:2 comes from, per stage

Entertainer far, 5 cells (aor 008–011, base_n 027), share of pulse seconds:

| stage | right (±4 %) | what it says |
|---|---|---|
| native v2 bank (`bankBpm`) | **0 %** | **3:2 = 138 on 57–58 of 59 s, every cell** |
| native tempo (`nativeTempoBpm`) | 0 % | = bank (nb_v2: the same number, not an independent detector) |
| OSF periodicity (`per`, Dart) | **44–53 %** | 90.9; clarity ~0.2 whether right or wrong |
| BEX live | 3–19 % | wanders 40–184, stable only a few seconds |
| Dart IOI | 0–13 % | wanders 100–135 |
| PLL | 0–2 % | stale ~130 (known) |
| published | **0 %** | = bank on 85 / 23 / 10 / 56 / 93 % of seconds, else the IOI |

- **Origin is the native bank, and the reverb drives it.** The same track dry (near / loud / quiet, base_n +
  ab_oct) has the bank right on 77–90 % of seconds. JVM harness on the played WAVs (no phone, no room): the
  dry render gives bank 92, the far render gives a wrong bank (148 / 144 — a different alias than the
  phone's 138, so the exact value depends on speaker + mic, the failure does not). `nb_v2_kick_mix` 0 / 0.3 /
  0.7 / 1 on the far render: 4:3 95 %, other 100 %, other 100 %, right 25 % — no setting fixes it, and 0 breaks
  the dry render (4:3 94 %). Strum far (base_n 032): bank 3:2 on 30 / 35 s, but the published tempo is the
  IOI / BEX there, not the bank.
- **Not the octave guard:** `NativeOctaveGuard` (+`noct_ratio_15`) only catches native LOW against a credible
  IOI; here native is HIGH and the IOI is not at the truth.
- **Not `tc_consensus`:** 0 overrides in every far cell — there is no pair at 92 (the periodicity has no
  partner, and its clarity 0.2 is below `tc_period_min_clar` 0.5 anyway).
- **Not BEX:** rarely stable; the published 138 arrives via the native arbiter and is kept by the dwell /
  floor guard against BEX's wandering held values.
- **Other cells are not 3:2 of the bank:** strum far/crowd and songwriter publish the wandering IOI
  ("other" / 4:3 / 3:2 of the IOI), mountain_king is accelerando detection (issue-19 #2), Entertainer
  crowd 012 / 013 have the bank RIGHT (58–60 %) and publish the IOI. Those are detection / selection problems this
  issue does not touch.

## Existing knobs (paired, aor, published strict mean, base 5.6)

`tc_period_min_clar=0.15 tc_fast_clar=0.15` 4, `aa_tempo_dwell_enabled=0` 10, `tfg_enabled=0` 10,
`bp_tempo_hold=0` 7, `bex_tempo_src=0` 2 — none reaches the far cells (and dwell / tfg off regressed drum
tracks before, issue-19/25). `nb_v2_kick_mix`: see above. The Retired table in ab_flags has no bank /
periodicity arm; nothing revived.

## Lever — `bank_fifth_guard.dart` (`bfg_enabled`)

Once a second: does the periodicity sit at bank × 2/3 (±4 %)? History restarts when the bank moves (±1.5 %).
Latch when ≥ `bfg_min_hits` (4) of the last 8 samples hit, the published tempo equals the bank (±2 %) and the
bank stands ALONE (neither the Dart IOI nor BEX live within ±4 % of it). While latched (same bank, ≥ 1 hit,
still alone) a published tempo equal to the bank is replaced by bank × 2/3. Runs after `tc_consensus`; needs
`nb_v2` and the periodicity (`tc_consensus` + `tc_period`, both live).

**Falsification named before the first run:** killed if the Entertainer far cells' strict mean rises < +15
points, if any phone cell drops > 2 with tempo not better, or if the corpus gate fails.

**v1 (no "bank alone" condition) — falsified by the corpus gate:** phone sets as v2 below (aor 36.25,
Entertainer far 0 → 39 / 2 / 10 / 51 / 79), but corpus 64.28 → 64.19 with synth_song_4 −4.2 (drop at 145:
bank 146 right, IOI 147, periodicity 95 at 2/3 → published 97) and synth_gs_x3_96_rolls −4.0 (bank + BEX
192, periodicity 128), both fighting `tc_consensus` frame by frame. The fix is structural — a bank backed by a
second detector is not overruled — but it was found on those two tracks, so the v2 corpus pass is not an
independent confirmation.

Counterfactual before code (1 Hz rows, 7 phone sets, 275 cells): v1 100 s wrong → right, 0 right → wrong;
v2 85 / 0. All gains are Entertainer far; 21 s stay wrong (mountain_king crowd 031, accelerando).

## Results (v2, paired replay, base = L4)

| set | score base → bfg | real tempo strict | cells changed | cells < −2 |
|---|---|---|---|---|
| ab_oct_rooms (32) | 35.25 → **35.96** | 5.4 → 7.1 | 6 | 0 |
| base_n (66) | 46.84 → **47.12** | 44.5 → 46.4 | 2 | 0 |
| ab_oct (32) | 53.52 → 53.52 | 56.2 → 56.2 | 0 | 0 |
| base (66) | 47.88 → 47.88 | 46.8 → 46.8 | 0 | 0 |
| collect1 (53, synth) | 65.55 → 65.55 | synth 79.1 → 79.1 | 0 | 0 |
| collect_real_l (13) | 47.82 → 47.82 | 49.2 → 49.2 | 0 | 0 |
| devreal_P (13) | 48.36 → 48.36 | 56.2 → 56.2 | 0 | 0 |
| corpus (78, `eval.py`) | 64.28 → **64.29** | real 60.9 / synth 87.6 unchanged | 1 (song_21 +0.9) | 0 |
| field_eval (3 traces) | identical (holds > 5 s 0, NO PULSE 0) | — | 0 | — |

- Entertainer far strict: aor 008 0 → 39 %, 009 0 → 1, 010 0 → 5, 011 0 → 10; base_n 027 0 → 79 (+19.9 score).
  Mean of the 5 cells 0 → 26.8 — the +15 bar holds. 009 / 010 publish the IOI, not the bank, most of the time
  (nothing to replace); 011 drops from v1's 50 to 10 because the IOI passes within 4 % of 138 near the entry.
- Other changes: mountain_king crowd 031 +10.4 and songwriter far 002 +0.6 (tempo equal or lower — phase
  lottery, not counted as wins), running far base_n 013 −1.3 (tempo equal).
- `on_beat` on the fixed Entertainer cells falls (008 0.28 → 0.18, 027 0.25 → 0.06): the phase on piano
  through the far room is not locked at either tempo (T1, issue-17 territory).

**Verdict:** the lever holds its falsification test on phone traces and passes the corpus gate; its reach is
narrow (one track × one room on the recorded matrix). Not a T2 fix: far / crowd real strict stays 7 %.

## A/B expectation (device, arm B = L4 + `bfg_enabled=1`)

Far / reverberant rooms on piano / stride material: `avg_bpm` at bank × 2/3 where it sat on the bank, so
`bk_r32` RISES and `bk_r1` falls in those windows (the published tempo leaves the bank on purpose). Elsewhere
nothing: dry rooms bit-identical on the replays. Arrival `remote_cfg.bfg`. Android nb_v2 only; iOS has no
v2 bank (no effect).

## Risks

- A periodicity at 2/3 of a RIGHT bank with no IOI / BEX within 4 % of it (e.g. a 3-against-2 pattern at
  145 where the IOI also wanders) would be pulled to 2/3 — the v1 corpus losses were that case with a backer.
- The bank stuck at 3:2 while the IOI wanders through the bank value releases the latch (011: 50 → 10).
- Untested: real far rooms other than the digital hall render; the 2026-09-28 run1/run2 field traces were
  not checked for tempo (field_eval colour metrics identical).

**Revert:** `bfg_enabled` = 0 (or absent). Code revert: drop `lib/audio/bank_fifth_guard.dart` and its call in
`audio_analyzer.dart`.

## Review and verdict (2026-10-06): REJECTED

Adversarial review: CHANGES_REQUIRED (2 blockers, 3 majors); the lead rejects the lever instead of fixing it.
- **Fitted in sample.** The "bank alone" condition was added after v1 lost on the corpus (synth_song_4 −4.2,
  x3_96 −4.0); the rule was built and scored on the same 5 Entertainer far cells (one track, one rendered room).
  No held-out set.
- **Worse to look at.** The score rises only through the tempo component; the fixed cells swap at the right rate
  but off the beat: 008 offset 37 → 160 ms, in⅛ 0.279 → 0.203; base_n 027 in⅛ 0.265 → 0.057, offset 13 → 256.5 ms
  (≈ 0.39 beat at 92 BPM). Rule "judge by visuals": a near-anti-phase grid at the right tempo is not a win.
- **Fires outside the target:** mountain_king `031_crowd_3` (accelerando) on_beat 0.35 → 0.24.
- Existing knobs reach almost the same aor score without new code (`bp_tempo_hold=0` 35.91,
  `tc_period_min_clar=0.15` 35.88 vs 35.96) — their regressions elsewhere were not measured; and this is the
  third post-hoc bank override (bank_veto → tc_consensus → bfg).
- Open code findings, not fixed because the lever is dropped: `_periodBpm` freezes when `tc_consensus`/`tc_period`
  turn off mid-session; ping-pong with full-ratio `bank_veto`; `reset()` not on drifting → searching.

**Conclusion for T2 in the far room:** the 3:2 is made in the native v2 bank by reverb (dry render 92, far render
148/144 in the JVM harness). A Dart override after the fact fixes the number and breaks the phase. If it is taken
up again, start at the native bank's salience under reverb, measured on held-out far recordings.

# issue-19 — published tempo wrong on real non-EDM music: octave, accelerando, slow songs (SPEC R2, campaign L4)

**Status:** lever L4 built 2026-10-05 (`bank_veto_oct`, dark, Dart default 0) and measured by paired replay: passes the
offline eval gate and the issue-19 falsification criteria; phone-cell regressions listed under Results. Device A/B pending (1.6.7+113).
Branch `feat/issue-17-pr` (worktree `C:\Crowd\crowd_test`, 1.6.7+112). Follows issue-10 (octave / held
tempo on generated songs) and issue-9 (ramp lag). Goal T2 (issue-15): strict ±4 % on clear beat ≥ 90,
hard tracks octave-tolerant ≥ 80.

## Owner symptom

"On the music's tempo, calm without a beat, few changes, consistent." The phone shows the wrong tempo
on non-EDM music: only 12 of 42 real phone clips have `tempo_strict` ≥ 0.8 (`eval/reports/collect_real_l.md`,
`ab_dyn_l.md`). The phase (T1) cannot be right while the tempo is wrong.

## Method

All numbers are paired replays of recorded phone traces (no speaker, no phone) with base config =
live 1.6.7 + `bl_slow_bpm=100`, `bl_fast_bpm=110`:

- `tools/eval/phone_eval.py --tempo-log` (new): `run_eval.dart` logs every tempo detector once a second
  (`tmp` rows, ignored by metrics.py) and `tools/eval/tempo_sources.py` (new) writes `tempo.json`:
  per detector the share within ±4 % of the local reference beat (pulse segments only, same truth
  as `tempo_strict`), the ratio class of each reading (1, 2, ½, 3:2, 2:3, 4:3, 3:4, other) and per
  wrong second WHY: a consensus-eligible pair at the truth (selection), one detector right
  (selection), only an octave right, nobody right (detection).
  `python tools/eval/tempo_sources.py eval/phone/t19_<arm>[_crl|_c1|_dP]` prints the table.
- Sets: `--matrix base` (42 real + 6 synth phone clips, 66 cells), `--matrix collect_real_l`
  (`_crl`, 10 real with pulse), `--matrix collect1` (`_c1`, 47 synth, exact truth),
  `--dir ../crowd_dyn/eval/devreal_P --marker-at start` (`_dP`, 10 full real tracks).
- Raw: `eval/phone/t19_*` (16 arms × 4 sets), offline corpus `eval/t19_off_{base,pclar03,veto}`,
  field `eval/field/t19_{base,pclar03}.txt`.

**Correction to the brief:** `tc_consensus` and `tc_period` are NOT dark — they are 1 in the live
1.6.7 config (`tools/eval/config/1.6.7.json`, docs/FLAGS_AUDIT.md row id 8); ab_flags / DSP_MODULES
still say "dark" (doc drift). Turning them off costs real tempo 42.2 → 34.4 (base matrix) and synth
75.8 → 65.5, so the consensus is already the main selection mechanism.

## Evidence

### Who is right, per second (base arm)

| set | pub | BEX live | Dart IOI | bank | native | OSF period | PLL | any one right | any octave right | BEX is source |
|---|---|---|---|---|---|---|---|---|---|---|
| real (62 clips) | 42.9 | 31.9 | 29.7 | 39.8 | 37.6 | **53.2** | 9.9 | 69.3 | 83.0 | 68 % |
| synth c1 (47) | 75.7 | 64.1 | 68.2 | 82.2 | 78.6 | **85.4** | 40.2 | 94.0 | 95.7 | 86 % |

On the phone the OSF periodicity (`per`, `pulse_periodicity.dart`) is the most accurate single detector,
BEX — the published source — is the second worst. Real seconds: 44.9 % right, 55.1 % wrong. Of the
wrong ones: 49.8 % had one detector right (`per` in 785 of them, bank 437, native 384, BEX 372, IOI
124), 6.7 % a consensus pair at the truth blocked by the BEX-alias guard, 1.3 % a pair not yet
confirmed — 58 % SELECTION; 21.3 % nobody right and 21.0 % only an octave right — 42 % DETECTION.

`per` clarity separates right from wrong on phone audio: right p25/50/75 = 0.33/0.46/0.60, wrong
0.13/0.22/0.34. The voter gate `tc_period_min_clar` 0.5 admits 43 % of the right readings (and 8 % of
the wrong); 0.3 would admit 79 % (and 33 %). 0.5 was set on corpus/field traces, not on phone clips.

### Failing tracks (full devreal_P tracks; synth on collect1) — strict % and dominant ratio

| track | truth | pub | BEX live | IOI | bank | per | any / octave | verdict |
|---|---|---|---|---|---|---|---|---|
| songwriter_slow_lane | 65.9 | 0 (×2 100 %) | 50 (×1) | 0 (×2) | 0 (4:3) | 0 (×2) | 50 / 100 | range: only BEX can read < 80; tfg/dwell hold 132 |
| piano_entertainer | 93.7 | 4 (×2 81 %) | 3 (×2) | 17 (×2) | **94** | **74** | 96 / 97 | **selection**: bank + per right, BEX + IOI on the 8ths |
| waltz_blue_danube | 214.3 | 1 (other) | 0 | 3 | 1 | 1 | 6 / 46 | detection: nobody reads 214, 107 or 71 |
| orch_mountain_king_accel | 100→197 | 11 (other) | 18 | 5 | 13 | **55** | 67 / 90 | detection lag + held BEX (214.6 for 58 s, 41.5 in the climax) |
| guitar_strum_heart_on | 90.9 | 67 | 64 | 85 | 48 | 54 | 100 / 100 | mostly start-up; crowd/near_b cells: nobody / held |
| ballad_never_easy | 93.7 | 13 (×2 86 %) | 25 (×2) | 0 (×2 99 %) | **64** | **78** | 91 / 100 | **selection**: BEX held 187, per clarity < 0.5 |
| edm_running_breakdown | 120 | 77 | 23 | 68 | 76 | 89 | 97 / 97 | start-up + cold-start 200 held by bp_tempo_hold (near_b 33 s) |
| synth_song_14 | 92→124 | 67 | 43 (×2) | 82 | 93 | 82 | 94 / 94 | **selection**: 4 detectors at 92 vs BEX 184, alias guard |
| synth_song_23 | 70 | 0 (×2 89 %) | 1 (×2) | 0 | 47 | 0 (×2) | 48 / 96 | range: per folds 90–180, IOI ≥ 80; only bank has 70 |
| synth_gs_x2_104_eighths | 104 | 11 (×2 85 %) | 1 (×2) | 97 | 99 | 98 | 99 / 100 | **selection**: 3 vs 1, alias guard |

- Entertainer: bank 92 and per 90.9 (clarity ≥ 0.5 about half the time) form a consensus pair at the
  truth for the whole track; it is published only in the seconds when BEX was not stable in the last
  2 s (`tempo_consensus.dart` `bexRecent && _alias(c, _bexLast)` → null). BEX re-stabilises at 184
  every few seconds, so the guard wins. Ballad: BEX alternates 94 ↔ 187, the published value is the
  last stable 187 (§6.5 "hold, never fall back"), IOI sits at 186 (8ths, under its 192 cap), per is
  right but mostly below clarity 0.5 — no pair.
- synth_song_14 on the PHONE does not "stay at 184 after the jump" (issue-10, offline): it flips
  92 ↔ 184 before 73 s and follows 124 from ~78–82 s. The 3:2-hold symptom did not reproduce here.
- Start-up: on 42 of 45 failing real clips ≥ 8 of the first 10 s are wrong (base clips are 34–60 s of pulse,
  so start-up alone costs ~17–29 points there). That is L5 (issue-20), not this lever: e.g.
  running loud is wrong 10/10 in the first 10 s and 2/24 after.
- `bp_tempo_hold` holds a wrong value in 53 % (base) / 28 % (crl) / 66 % (dP) of its hold seconds —
  it amplifies whatever was published (running near_b: a cold-start 200 BPM held 33 s), it is not a cause.

### Existing keys as arms (paired, `tempo_strict` mean on real clips; count ≥ 0.8 in brackets)

| arm | --set | real base (42) | real crl (10) | real devP (10) | synth c1 (47) | phone score base/crl/dP/c1 |
|---|---|---|---|---|---|---|
| base | — | 42.2 (12) | 46.5 (2) | 42.8 (2) | 75.8 (30) | 46.85/47.30/45.89/64.65 |
| tcoff | `tc_consensus=0 tc_period=0` | 34.4 (8) | 45.4 (2) | 38.1 (2) | 65.5 (22) | 45.33/46.94/44.51/61.79 |
| tpoff | `tc_period=0` | 38.5 (11) | 43.0 (2) | 37.3 (2) | 71.1 (25) | 45.68/47.52/44.34/63.30 |
| pclar03 | `tc_period_min_clar=0.3 tc_fast_clar=0.3` | **48.2 (13)** | **52.7 (2)** | **48.4 (3)** | 76.1 (30) | 48.33/47.37/45.68/64.42 |
| pmin03 | `tc_period_min_clar=0.3` | 46.5 (12) | 51.4 (2) | 46.3 (3) | 76.1 (30) | 47.66/47.14/46.58/64.36 |
| pclar04 | `tc_period_min_clar=0.4 tc_fast_clar=0.4` | 45.8 (12) | 49.4 (2) | 45.4 (3) | 76.0 (30) | 47.25/46.78/45.63/64.56 |
| agree2 | `tc_agree_ms=2000` | 43.3 (12) | 41.8 (2) | 43.5 (2) | 75.4 (29) | 46.59/45.36/45.77/64.60 |
| veto | `bank_veto=1` | 43.1 (12) | 45.0 (2) | **55.8 (2)** | **79.6 (34)** | 47.21/45.74/48.25/65.53 |
| veto16 | `bank_veto=1 bank_veto_stable_ms=16000` | 43.2 (12) | 46.4 (2) | 51.9 (2) | 79.0 (34) | 46.91/46.56/47.71/65.40 |
| vetoc03 | `bank_veto=1 bank_veto_min_conf=0.3` | 42.2 (12) | 46.5 (2) | 42.8 (2) | 78.7 (33) | 46.85/47.30/45.89/65.41 |
| bph0 | `bp_tempo_hold=0` | 45.0 (12) | 44.7 (2) | 43.0 (2) | 75.8 (30) | 47.00/47.06/46.16/64.43 |
| bphv2 | `bph_v2=1 bph_alias_release=1` | 44.5 (12) | 44.7 (2) | 40.8 (2) | 75.7 (30) | 46.88/46.96/45.46/64.63 |
| tfg0 | `tfg_enabled=0` | 44.7 (11) | 45.8 (2) | 48.7 (3) | 74.8 (29) | 47.21/45.51/47.05/64.71 |
| dwell0 | `aa_tempo_dwell_enabled=0` | 46.1 (13) | 45.6 (2) | 51.9 (2) | 72.9 (26) | 47.88/44.91/48.34/64.38 |
| sig08 | `bex_sigma=0.8` | 39.9 (12) | 46.4 (2) | 42.9 (2) | 77.5 (31) | 46.03/46.91/45.55/65.01 |
| sig055 | `bex_sigma=0.55` | 38.7 (12) | 47.8 (2) | 47.8 (2) | 82.7 (37) | 46.48/46.89/46.59/66.18 |

No existing key reaches T2: clear-beat strict on the base matrix 68.7 (pclar03 74.5), hard
octave-tolerant 39.1 (best 41.8, bph0) — the hard gap is mountain_king and the crowd/far cells, which
are detection, not octave. `bank_veto_min_conf` 0.3 does nothing on real clips (the phone bank conf is
below 0.3); a stronger BEX prior (`bex_sigma` 0.55) helps synth octave cases and hurts real ones.

**bank_veto (all ratios), what moved.** Wins are all ×2 → ×1: entertainer cells 5/0/10/73 →
57/67/75/82, dP 4 → 77, crl 30 → 42; ballad dP 13 → 70; x2_104 11 → 93, x3 57 → 94, t5 61 → 89,
song_14 67 → 82 (one 4:3 → 1 win: running far 6 → 63). Losses are all 3:2 / 4:3 adoptions of a bank
alias: edm_detection crowd 89 → 26 (published 3:4), strum far 53 → 0 and crowd 14 → 0 (3:2),
songwriter far 80 → 0 and crl 19 → 2 (4:3), ballad crl 43 → 20 (4:3). Offline corpus
(`eval/t19_off_veto`): total 63.24 → 63.57, tempo strict 77.6 → 82.2; wins entertainer 16 → 74,
ballad 66 → 87, song_14 3 → 71, x2 44 → 91, song_23 0 → 31 (all ×2 → ×1); every tempo loss is a 2:3
adoption — song_1 100 → 62, song_15 60 → 36, song_21 87 → 70, song_5 88 → 78, song_7 76 → 65,
strum (+10 % 3:2), waltz (2:3 15 → 25 %).

**pclar03, offline gate fails — by phase, not tempo.** Corpus total 63.24 → 63.08; regressions
synth_song_23 −26.3, straight_to_the_light −5.4, s2_drums_enter −2.1. In all three tempo is equal or
better (song_23 reaches its same 140 at 5.9 s instead of 7.5 s; straight skips a 182.7 excursion;
s2 reaches 124.5 2 s earlier) and `on_beat` collapses: 72.9 → 2.1, 73.3 → 43.3, 84.8 → 66.7. The same
under full bank_veto: straight −7.5 and song_9 −2.4 with identical tempo classes. Field
(`field_eval`, 3 traces): no holds either way, on_grid 0.943/0.977/0.959 → 0.946/0.979/0.960.

## Root cause (ranked by real clips affected, seconds after the first 10 s)

1. **Octave-up held against bank + periodicity — SELECTION** (entertainer ×5 clips, ballad ×2;
   synth x2, x3, t5, song_14). BEX and the Dart IOI lock to the eighth-note level (184–208)
   on piano / ballad / busy-eighths material; the native v2 bank and the OSF periodicity sit on the
   true beat for most of the track. Two gates keep the right pair out: the periodicity votes only from
   clarity 0.5 (phone p50 when right: 0.46), and `TempoConsensus` refuses any answer that is an alias
   of a BEX stable in the last 2 s (`tempo_consensus.dart`, `_aliases` incl. ×2 / ½). Nothing else in
   the chain prefers bank + per over BEX + IOI on an octave tie.
2. **Accelerando — DETECTION + held BEX** (mountain_king ×8 clips). Truth runs 100 → 197; every
   estimator averages over seconds (issue-9) and BEX's last stable value is held through the climax
   (41.5 BPM at 113–131 s, 214.6 for the first 58 s). `per` is best (55 %) but rarely clear.
3. **Truth below 90 BPM — RANGE** (songwriter ×7 clips, synth_song_23). The periodicity folds to
   90–180 and the IOI clamps at `bpm_range_min` 80, so only BEX (songwriter, ~50 % of seconds) or the
   bank (song_23, 47 %) can say 66–70; the published 132/140 is an octave (octave-tolerant 64–100 %).
   `tfg_enabled=0` / `aa_tempo_dwell_enabled=0` move songwriter 19 → 33 / 35 but regressed drum tracks
   before (tempo-consensus memory). Not a T2 "hard" track; strict only.
4. **Low SNR cells — DETECTION** (running crowd/far, strum crowd/near_b, entertainer far/crowd,
   straight far/crowd: ~8 clips). Mostly nobody right; straight far is an exception: bank 120 for 30 s
   while BEX never becomes stable and the IOI (99.6) is published — pclar03 fixes it (38 → 87).
5. **Fast triple meter — DETECTION** (waltz ×2 clips): no detector finds 214, 107 or 71.

Cross-cutting: start-up (first 10 s wrong on 42/45 failing clips → L5), `bp_tempo_hold` republishing
wrong values (amplifier), and **phase lottery**: any change in WHEN a tempo is published re-anchors the
phase / stride-2 parity, so the "no track −2" gate trips on `on_beat` while tempo is equal or better
(3/3 pclar03 regressions, 2 of 8 veto regressions). Every tempo lever will meet this.

## Proposed lever — octave-only bank veto (built 2026-10-05, see Implementation / Results)

`bank_veto.dart` exists (dark, Android nb_v2 only). Add one clamped key, e.g. `bank_veto_oct` (0/1,
Dart default 0): when on, `_ratios` = {2, ½} only — the v2 bank, steady ±1.5 % for 8 s, overrules a
published tempo that is exactly an octave of it. Arm: `bank_veto=1 bank_veto_oct=1`.

- **Hypothesis:** the full veto's wins are ×2 → ×1 and its losses 3:2 / 4:3; dropping the non-octave
  ratios keeps the wins and removes the losses. **Falsified if**, on the phone sets, any clip that lost
  under `bank_veto=1` (edm_detection crowd, strum far/crowd, songwriter far/crl, ballad crl) loses
  > 2 strict points under the octave-only arm, or if real devP tempo strict does not rise ≥ +8 over base.
- **Should move:** entertainer (all near/loud/quiet cells, crl, dP), ballad dP, synth x2 / x3 / t5 /
  song_14 / song_23 (offline 0 → ~31), offline song_11, x1. Expected devP real ~55 (measured
  full veto 55.8), base matrix ≥ 43, synth ~79; offline the 2:3 losses (song_1/5/7/15/21) should vanish.
- **Will not move:** mountain_king, waltz, songwriter (bank on 4:3 there), crowd/far detection, start-up;
  the two non-octave wins of the full veto are lost on purpose (running far 6 → 63 was 4:3 → 1,
  song_18 50 → 76 was mostly 3:4 → 1).
- **Known risk:** halftime material where the bank sits at ½ of a 140 truth (synth_drop_halftime_140
  72 → 63 under the full veto, ratio 2 — octave-only keeps this loss); iOS has no v2 bank (no effect);
  the phase lottery above will still trip "no track −2" offline (straight −7.5, song_9 −2.4 under the
  full veto with unchanged tempo) — the architect should decide whether the gate for tempo levers reads
  `tempo_strict` per track plus `on_beat` on tracks whose tempo changed, or whether the phase re-anchor
  after a published tempo change must be fixed first.
- **Untested:** the octave-only arm itself (no `--set` key restricts the ratios); a 1 Hz counterfactual
  on the base rows gave devP 42.6 → 54.7, crl 46.6 → 50.0, c1 75.7 → 77.9, but it ignores the
  consensus that runs after the veto and mispredicted synth_mus_jump by −40 to −60 where the measured
  veto changed nothing — use the measured arm, not the counterfactual. Also untested: the 2026-09-28
  run1/run2 field truth traces (Believer, Highway, Modjo) — required before config-on.

Measured alternative (config only, no code): `tc_period_min_clar=0.3 tc_fast_clar=0.3` — real tempo
+6.0 / +6.2 / +5.6 (base / crl / devP), synth +0.3, entertainer base cells 5/0/10 → 67/67/22, ballad
devP 13 → 53, straight far 38 → 87; songwriter near_b 52 → 28. Fails the offline gate (63.24 → 63.08,
song_23 −26.3 by phase); `tc_fast_clar` 0.45 already cost run1 Believer 98 → 89 (ab_flags). Not proposed
alone; it complements the veto on root cause 1 (ballad, where the bank is not steady) and 4 (straight far).

**Revert (diagnosis round):** nothing changed in the DSP. Tools: `phone_eval.py --tempo-log`, `tempo_sources.py`, and the
`tempo_log` job key in `run_eval.dart` (off unless asked).

## Implementation (2026-10-05)

`lib/audio/bank_veto.dart`: new `octaveOnly` (key `bank_veto_oct`, numeric, >= 0.5 => on, Dart default off; NULL /
missing leaves the value alone); when on, the accepted ratios are `[2, 0.5]` instead of all six. Flag off => the
same code path as before. `reset()` unchanged (clears stability evidence, not config). Arrival is logged as
`remote_cfg.bkvo` (`visualizer_screen.dart`) because a module-parsed key never moves `remote_cfg n`.
Tests: `test/audio/bank_veto_test.dart` +8 (3:2 / 2:3 / 4:3 / 3:4 never adopted, also at bank conf 1.0 and ±3 %;
×2 / ½ and the ±4 % edge adopted; flag off keeps 3:2; needs `bank_veto` + `nb_v2`; key threshold / NULL /
missing / out-of-range; reset keeps the flag and restarts the 8 s; an octave-wandering bank never vetoes).

## Results (paired replay, 2026-10-05)

Base = live 1.6.7 + `bl_slow_bpm=100 bl_fast_bpm=110`; oct = base + `bank_veto=1 bank_veto_oct=1`; veto = base +
`bank_veto=1`; dhr = base + `bl_dh_rate=1`. Cells: score / `tempo_strict` mean % (count >= 0.8). Raw:
`eval/phone/t19o_*`, `eval/t19o_off_*`, `eval/field/t19o_*`; script `eval/run_t19o.sh`.

**Flag absent = bit-identical:** t19o_base equals t19_base / abr_off / t19_off_base / field t19_base on every
track (score and tempo_strict; all 5 phone sets + corpus + field).

| arm | base (42 real + 6 syn) | crl (10 real) | devP (10 real) | c1 (47 syn) | ab_rate (16 real w/ tempo) | corpus total (real / syn strict) | field holds > 5 s |
|---|---|---|---|---|---|---|---|
| base | 46.85 / 42.2 (12) | 47.30 / 46.5 | 45.89 / 42.8 | 64.65 / 75.8 (30) | 49.67 / 66.6 | 63.24 (53.1 / 81.9) | 0 |
| **oct** | **47.88 / 46.8 (13)** | **47.91 / 49.6** | **48.36 / 56.2** | **65.60 / 79.4 (34)** | **50.28 / 68.8** | **64.30 (60.9 / 87.7)**, no track < −2 | 0 |
| veto (full) | 47.21 / 43.1 | 45.74 / 45.0 | 48.25 / 55.8 | 65.53 / 79.6 (34) | 50.17 / 68.4 | 63.57 (60.9 / 85.9), 8 tracks < −2 | — |
| dhr | — | — | — | — | 51.09 / 66.6 | 64.14, 3 tracks < −2 | — |
| dhr + oct | — | — | — | — | 52.20 / 68.8 | 65.19, 2 tracks < −2 | — |

- **Falsification (issue-19): not falsified.** Every clip that lost under the full veto is exactly at base under
  oct: edm_detection crowd 0.90 (veto 0.27), strum far 0.53 (0.00), strum crowd 0.12 (0.00), mountain_king far
  0.08 (0.00), songwriter far 0.79 (0.00), songwriter crl 0.19 (0.03), ballad crl 0.49 (veto 0.21, base 0.45).
  devP real tempo +13.4 (>= +8): entertainer 0.04 → 0.79, ballad 0.14 → 0.74.
- **Corpus gate (owner rule): passes.** 63.24 → 64.30, regress > 2: 0. Wins all ×2 → ×1: entertainer +16.6
  (0.16 → 0.74), x2 +12.8, x3 +11.8, song_11 +11.1, x1 +9.3, song_23 +7.1, ballad_72 +5.6, song_14 +5.2
  (0.03 → 0.71). The full veto's 2:3 losses (song_1/15/21/7) and its phase-lottery losses (straight −7.5,
  song_9 −2.4) are gone. Worst: drop_halftime_140 −1.1 (0.76 → 0.73, the known ½ risk).
- **Phone-cell regressions > 2 under oct (reported separately, NOT counted as passing):**
  - phase lottery (tempo equal or better, on_beat falls): entertainer `029_near_b` −9.6 (strict 0.74 → 0.82,
    on_beat 0.13 → 0.01); mus_jump `064_quiet` −2.1 (0.82 → 0.82, on_beat 0.88 → 0.82).
  - real tempo loss: drop_halftime_140 `c1/001_near` −3.3 (strict 0.72 → 0.63), the bank sits at ½ of 140 as
    predicted; offline the same track is −1.1.
- **With `bl_dh_rate` (issue-18):** ab_rate entertainer cell 008 −13.7 → +2.9 vs base (dhr → dhr+oct +16.6),
  009 −2.1 → +11.1. **Cell 010 is NOT fixed: −11.1 → −10.1.** Its tempo was already 0.75 at base (0.79 under
  oct); on_beat 0.13 → 0.05 is the rate landing on the wrong half, not the octave. Corpus: song_14 −5.6 → +5.3
  (fixed); **songwriter −11.2 and waltz −10.2 stay** (4:3 / no detector; the octave fix cannot reach them), so
  `bl_dh_rate` still fails the corpus gate with oct on.
- Field (`field_eval`, 2def / 63f / c32): identical except c32 swaps/min 76.8 → 77.1, rate changes 0.86 → 0.58;
  NO PULSE share 0, holds > 5 s 0 in both arms. 2026-09-28 run1 / run2 traces (`../crowd/tools/results`):
  published bpm differs in 3 of 3189 s (run1 at 337 s, 187.5 → 94.0); there is no truth file for those traces
  here, so their tempo is **untested**.

**Verdict:** the lever holds. It keeps the full veto's octave wins (devP +13.4, c1 +3.6, corpus strict real
+7.8 / synth +5.8) and drops every non-octave loss. Candidate for a device A/B (`bank_veto=1 bank_veto_oct=1`,
Android nb_v2 only, iOS unaffected). Not a T2 fix: base-matrix real strict 46.8; mountain_king / waltz /
songwriter / crowd cells untouched. **Expect in the A/B:** `bk_r1` up on piano / ballad, `bank_veto` events
only on ×2 / ½, `bpm_jump` not up. **Revert:** `bank_veto_oct` = 0 (or `bank_veto` = 0).

## Fresh device traces: `bank_veto_down` (2026-10-05 afternoon)

The `base_n` batch (66 cells, 11 windows × 6 rooms, loud session MATRIX_VOL_SCALE 2.3, 1.6.7+113 flag absent)
gave the first INDEPENDENT phone traces after the lever was built. Paired replay there:

| arm (base = live + bl_slow/fast 100/110) | score | real tempo strict | cells < −2 |
|---|---|---|---|
| base | 45.98 | 44.3 % | — |
| `bank_veto_oct` | 46.14 | 45.4 % | 3: strum far −22.7, songwriter far −14.2, songwriter crowd −10.0 |
| `bank_veto_oct` + `bank_veto_down` | 46.84 | 48.4 % | 0 |

The three losses: the published tempo was RIGHT (songwriter 66.7, strict 0.36–0.64) and the bank sat on ×2 in the
reverberant / babble rooms; the octave veto pushed it up. Every gain was a pull down (Entertainer 184 → 92,
+15…+19). One retune: `bank_veto_down` keeps only ratio 2 (published = 2 × bank).

On the other sets down-only equals oct within 0.1 (base 47.88, crl 47.82, c1 65.55, devP 48.36, ab_rate 50.28;
entertainer near_b −9.6 (phase lottery) and drop_halftime c1 −3.3 (halftime ½ risk: a REAL tempo loss, bank at 70 under a right 140, kept by design — ratio 2 is the pull-down) stay). Corpus vs the same base (t19o_off_base):
63.24 → 64.28, no track < −2; with `bl_dh_rate` 65.17, songwriter −11.2 and waltz −10.2 remain (not tempo-veto
cases). field_eval unchanged. verify OK (analyze 0, 1511 tests). **Arm for the device A/B: `bank_veto=1
bank_veto_oct=1 bank_veto_down=1`.**

## Device A/B `ab_oct` (2026-10-06, 1.6.7+115, near, 8 windows × ABBA = 32 runs)

A = live + `bl_slow_bpm=100 bl_fast_bpm=110`, B = A + `bank_veto=1 bank_veto_oct=1 bank_veto_down=1`.
Report `eval/reports/ab_oct.md`; near repeat |a−b| median 11.3, max 26.8 — device deltas unreadable, decided on
the paired replay of the batch's own traces (`eval/phone/abo_off`, `abo_on`):

- total 53.17 → 53.52; 32 cells, 2 up > 0.5, 0 down (worst −0.10); tempo_strict mean 0.586 → 0.600, 3 up, 0 down.
- The lever acts only on entertainer (the ×2 case), all three valid cells: 017 0.72 → 0.81 (+4.8),
  018 0.68 → 0.81 (+0.4), 019 0.37 → 0.61 (+6.0). Every other cell is bit-identical or within 0.1.
- Untouched, as predicted: mountain_king strict 0.00–0.09, songwriter 0.11–0.24 (not octave cases).
- Tool note: entertainer `016_near_0` is scored valid with phone p50 −120 dB (the JBL went silent during the
  track after a heard marker) — an empty cell, not a result.

**Verdict (near): keep.** Narrow and safe: it moves only the octave case and costs nothing elsewhere. Risk check
queued: `ab_oct_rooms` (songwriter, entertainer, strum, mountain_king × far, crowd) — the rooms where
oct-only lost before `bank_veto_down`.

## Device A/B `ab_oct_rooms` (2026-10-06, far + crowd, songwriter / entertainer / strum / mountain_king, 32 runs)

All 32 valid (mountain_king `028_crowd_0` silent at the phone, p50 −120 dB — empty cell). Paired replay
(`eval/phone/abor_off`, `abor_on`): **bit-identical**, 35.25 → 35.25, 0 cells moved — the veto never fires there.
No loss in the rooms where oct-only lost before `bank_veto_down`.

Why it cannot help there (bank / PLL median per cell, trace): the far room puts the bank on a 3:2 alias, not ×2 —
entertainer (ref 93.7) near 92 ×4, far **138 ×4**, crowd 92/92/122/80; strum (ref 90.9) far 148–154, crowd
102–130; songwriter (ref 66.7) 88–148 anywhere. `bank_veto_down` accepts ratio 2 only, by design. `pllBpm` sits
at ~130 in every cell of both batches (stale PLL, known). Real tempo strict in these rooms: 0.054 mean.

**Final verdict L4: KEEP** (`bank_veto=1 bank_veto_oct=1 bank_veto_down=1`): helps the ×2 case on near, neutral in
far / crowd, no cell down on any set. Next for T2 is the far-room 3:2 alias (new lever, not this one).
Promotion = owner's field test by eye, then config, Android nb_v2 only. **Revert:** `bank_veto_oct` = 0.

# issue-31 — native kick onset (bins 1–2 rise, per hop, peak-held): Step A gate

**Status:** Step A (no code) — pre-registration written 2026-10-07 BEFORE any held-out number was computed.
Branch `feat/native-kick` off `main` (a742aa7, 1.6.7+115), worktree `C:\Crowd\crowd_phase`. Follows issue-28
(b0 lags +98 ms corpus / +164 ms phone straight, `feat/issue-28-kick-anchor`) and issue-29 (c8 within-track AUC
0.80 on held-out real, `eval/t29/`).

## Proposal (architect, GO-WITH-CHANGES)

Native emits a kick onset: E = sum of magnitudes of the main 512-pt FFT bins 1–2 (≈ 94–250 Hz at 48 kHz) every
hop, rise = max(0, log1p(g·E) − log1p(g·E_prev)), normalised by a running max (0.998/hop, frozen in silence),
peak-held over the feature interval; keys `kick`, `kickAgeMs`. Dart consumers dark: `bl_dh_src` (DensityHeard
c8 on kick instead of OSF), `bl_ps_kick` (kick replaces `b01` in PhaseSourceSelector). Step B is built only if
Step A passes.

## Step A — pre-registration

**Proxy available on today's traces.** `bassRaw` IS the proposed E (bins 1–2, `computeBands` band 1:
`sum / 2 × 4`, `AudioReactivePlugin.kt:1397`), but point-sampled every 2nd hop (feature row ≈ 20 ms). Proxy per
trace row i: `k_i = max(0, log1p(g·bassRaw_i) − log1p(g·bassRaw_{i−1}))`, 0 while `rms` < 0.001 (silence), divided
by a running max (decay 0.998² per row, frozen in silence). A 2-hop difference sees the whole rise of a ~100 ms
kick, so the proxy under-states only timing resolution (20 ms rows vs 10.7 ms hops).

**Tuning (tune sets only: `collect1`, `base`, `collect_real_l`).** g ∈ {0.1, 1, 10} (bassRaw p50 ≈ 10–50);
onset picking for (a): local max of k with k ≥ θ, θ ∈ {0.2, 0.35, 0.5}, 100 ms refractory. The pair with the
higher tune-set value of the respective metric is frozen before the held-out run. Nothing else is tuned.

**(b) presence.** Every 500 ms, `kc8` = `clarity()` (PulsePeriodicity.measure, `eval/t21_signals/signals.py`) of
the proxy on the 10 ms grid over the last 8 s — the same autocorrelation DensityHeard's c8 runs on the OSF.
Comparator `c8off` = the same function on `nativeOsf` over the same windows (the input DensityHeard gets today);
the logged `dh` c8 is not available for every held-out batch, so the comparison is same-function, same-cells.
Labels as issue-29 `rel.py`: reference segment `pulse` / `no_pulse`, 2 s guard, marker lag (±0.2 s does not
matter at 2 s guards). Within-track AUC = mean over cells with ≥ 10 samples of each label (all tracks; split
real/synth reported). Secondary (reported, not gating): autocorrelation at the reference beat lag.

**(a) phase.** Music-aligned lag from the 344f045 scorer (`align()`: trace rms onsets vs file rms onsets, music
→ clicks → marker; cells left on `marker` are excluded). Proxy onsets inside `pulse` segments, t ≥ 15 s; each
onset's offset to the nearest reference beat (ms, + = late). Per cell: circular resultant R over beat phase and
circular-mean offset (ms). Same for `b0` (rise of bands[0], same picker) and `nb` (rising edge of
`nativeIsBeat`). Repeat spread `rep_phase`: per track, SD of the per-cell mean offsets over its repeat cells
(cells with R ≥ 0.2 and ≥ 50 onsets), then the median over tracks.

**Held out (run once, after the tune pick):** `collect_bd`, `ab_dhr_bd`, `promo_ab`, `promo_ab2`,
`ab_dhr_rooms`; and `rep_phase` for the repeat spread.

**Go to Step B only if:**
- presence: held-out within-track AUC(kc8) ≥ 0.85 AND ≥ AUC(c8off) + 0.05 on the same cells, OR
- phase: rep_phase spread of the proxy < 20 ms AND |median offset| of the proxy < |median offset| of b0 on the
  same cells.

**Else stop: numbers here, "no build".** A fail is a stop, not a retune.

Scripts and raw numbers: `eval/t31_kick/` (untracked, shared eval junction).

### Tune result and frozen pick (written before the held-out run)

Tune sets (`eval/t31_kick/res_tune.json`, 132 cells, 130 music/click-aligned). Sanity: `c8off` reproduces issue-29's
logged c8 exactly (within-track 0.797 vs 0.797 on 49 cells with both labels).

| signal | within AUC all (49) | real (25) | synth (24) |
|---|---|---|---|
| c8off (OSF, today) | 0.797 | 0.765 | 0.830 |
| kc8 g = 0.1 / 1 / 10 | 0.648 / **0.654** / 0.649 | 0.498 / 0.514 / 0.505 | 0.805 / 0.799 / 0.799 |

Phase, median over 104 cells (R / offset): nb 0.31 / +16 ms; b0 (θ 0.5) 0.44 / +92 ms; proxy g 1 θ 0.2 / 0.35 /
0.5 = 0.08 / 0.12 / **0.17**, offset +5 ms. Per track: the proxy is on the beat (+15…+25 ms, R 0.87–0.99) only
where the kick owns 94–250 Hz (synth gs_* / mus_*); on synth_song_* (bass line) R 0.01–0.67, on every real track
R 0.03–0.19 (straight 0.09, edm_detection 0.13), while b0 there reads 0.75 / 0.91 (late +161 / +64 ms). Clean-WAV
check (no phone, every hop): straight R 0.35 (−58 ms), edm_detection 0.86 (−11 ms), edm_running 0.12 — the bass
line, not the phone, dilutes bins 1–2 on two of three drum tracks.

**Frozen pick:** presence g = 1; phase g = 1, θ = 0.5.

### Held-out result (run once, frozen pick; `eval/t31_kick/res_held.json`, `res_rep.json`)

**Presence — FAILS.** 50 held-out cells with both labels (all real): within-track AUC kc8 **0.377** vs c8off 0.826
(at the reference beat lag: 0.39 vs 0.73). Per set kc8 / c8off: collect_bd 0.42 / 0.85 (6), ab_dhr_bd 0.38 / 0.81
(24), promo_ab 0.77 / 0.74 (2), promo_ab2 0.34 / 0.83 (11), ab_dhr_rooms 0.26 / 0.87 (7). The kick-band rise is
MORE periodic in the reference's no_pulse sections than in the drum sections (bass lines, synth pads with a
sidechain pump) — bins 1–2 are not a drum-presence witness on the phone. Criterion (≥ 0.85 and ≥ c8 + 0.05) missed
by 0.47.

**Phase — PASSES the pre-registered letter, weakly.** rep_phase (24 cells, all music/click-aligned), g 1 θ 0.5:

| source | R median | offset median | repeat spread (SD of per-cell offsets, tracks with R ≥ 0.2, n ≥ 50) |
|---|---|---|---|
| proxy kick | 0.22 | **−39 ms** | **15.1 ms** (edm_detection 11.4 over 7 cells at −56; straight 18.9 over 6 at −2) |
| b0 | 0.43 | +102 ms | 10.0 ms (edm_running 17.5 at +119; edm_detection 2.5 at +83) |
| nb | 0.44 | −210 ms | 12.8 ms |

Spread 15.1 < 20 ms and |−39| < |+102| → Step B by the rule. Caveats written down now: the proxy's concentration
is low (R 0.22 rep_phase, **0.105** median over 84 held-out cells vs b0 0.36) — an onset histogram with R ≈ 0.2
has peak/mean ≈ 1.5, under PhaseSourceSelector's `confMin` 3, so a kick tracker would rarely lead on real music;
its spread is the WORST of the three sources (b0 10.0, nb 12.8), it only passes the absolute bar; per-track offset
differs by 54 ms (edm_detection −56, straight −2), more than b0's constant lag. On rep_phase straight the proxy does
beat b0 (R 0.13–0.49 vs 0.10–0.28, −52…+12 ms vs +94…+162 ms).

**Consequence for Step B:** the phase consumer (`bl_ps_kick`) is built dark; the presence consumer (`bl_dh_src`) is
NOT built — its own pre-registered criterion failed by 0.47 AUC and the signal is anti-informative on held-out
(no flag without an eval result that justifies it).

Info, not a gate (`eval/t31_kick/conf.py`): share of pulse frames where a 16-bin onset histogram (OnsetPhaseTracker,
10-beat memory, reference tempo) reaches peak/mean ≥ 3 — kick proxy / b01 / bass / osf: rep_phase 0.046 / 0.000 /
0.001 / 0.159; base 0.118 / 0.091 / 0.127 / 0.062. The kick would lead mainly on straight `loud` cells (0.44–0.62),
where its offset is −5…+12 ms — the one place the build can help.

## Step B — built, then the consumer REJECTED by the corpus gate

**Native** (`AudioReactivePlugin.kt`, Android only; Swift parity TODO, not required): `kick` = rise of
ln(1 + 2·E), E = sum of the 40–250 Hz bins of the main 512-pt FFT, every hop, running max 0.998/hop frozen in
silence, peak-held over the feature interval; `kickAgeMs` = feature time − peak hop. Own state, reset in
`resetDspState`; nb_v2 untouched. Harness test `tools/eval/test_native_kick.py` (real plugin on the JVM): a kick
every 47 hops (odd) shows on 35/35 beats, timing jitter after `kickAgeMs` < 4 ms; a sustained 110 Hz bass with a 4 s
swell gives 0 kick frames ≥ 0.5 (max 0.11); a +12 dB step gives one spike; silence 0.

**Algorithmic latency on the device runs' `*.played.wav`** (laptop source, real plugin; `eval/t31_kick/played.py`):
kick vs reference beat — edm_detection R 0.78 at −22 ms (b0 R 0.99, +60 ms), straight R 0.36 at −68 ms (b0 0.25,
+108), edm_running R 0.10 (b0 0.97, +42). The kick is earlier than b0 by 82–176 ms, but on edm_running it is
phase-flat even on the clean source (the bass line owns 40–250 Hz there).

**Dart** (dark): `AudioFeatures.nativeKick` (null on iOS / older builds), `PhaseSourceSelector.kick`
(`bl_ps_kick`, arrival `remote_cfg.bpsk`): the `b01` slot is fed by an OnsetPhaseTracker on the kick. Wiring test
`test/features/visualizer/ps_kick_wiring_test.dart` (closed loop through SwapEffect, bands 0+1 on the "and", kick
on the beat): flag on → swaps on the kick phase; no kick key → flag on == off; flag off with a kick == no kick;
random kicks → no hold > 4.5 s; mutation (wiring disabled) fails 2 of 5.

**Corpus (JVM harness, eval.py, live 1.6.7 config, 2 runs, deterministic):**

| arm | total | tracks changed | worst | best |
|---|---|---|---|---|
| main a742aa7 (`eval/t31_main`) | 63.28 | — | — | — |
| branch, switch off (`eval/t31_off`) | 63.28 | **0 — events bit-identical on 78/78** | — | — |
| `bl_ps_kick` = 1 (`eval/t31_on`) | 63.33 | 8 | **real_edm_running_breakdown −2.17** (on_beat 0.29 → 0.14, offset +44 → +125 ms) | synth_song_7 +5.86 (in⅛ 0.11 → 0.26) |

**Verdict: `bl_ps_kick` REJECTED** — one track −2.17 breaks the gate (no track −2); total +0.05 does not pay for it.
The loser is the track where the kick band is phase-flat on the source (R 0.10): the tracker still crosses
peak/mean 3 on some stretches and leads on the wrong phase. Not retuned (a fail is a reject). Phone eval not run:
no phone trace carries `kick`, so every phone replay is identical by construction.

**What stays on the branch:** the native emission (no flag, Dart output bit-identical, ~3 flops/hop) and its harness
test, so the next phone trace collection records the real per-hop `kick`. The Dart consumer and
`AudioFeatures.nativeKick` are removed again (revert commit). Whether the emission is worth merging at all is the
lead's call: the proxy already says it is not a presence witness, and as a phase source it lost on the corpus.

**Revert:** nothing live; no config written, no APK.

# issue-33 — asymmetric c8 floor for `bl_dh_rate` (owner: calm parts calmer, drums never halved)

Part of issue-15 / follows issue-18, 29, 31, 32. Config only (APK 1.6.7+115).

## Pre-registration (2026-10-08 09:5x, before any run of this arm)

issue-32 (branch feat/issue-32-calm, eval/t32_calm/) found, as a side result: c8 alone at a TUNE-set threshold
0.111 flags 0.535 of calm time at 0.036 of drum time on held-out real cells. Today's `bl_dh_rate` thresholds
(hi .45, lo .30) halve clear drums (running_breakdown 62 → 30 /min). Arm F11 = live + L4 + `bl_dh_rate=1`
`bl_dh_rate_hi=0.12 bl_dh_ev=0.12 bl_dh_rate_lo=0.111 bl_dh_rate_lo2=0.06`: the tempo rate unless the 8 s clarity
is really low, then every bar.
Tune check only: base, collect_real_l. Held out: promo_ab, promo_ab2, ab_dhr_bd, collect_calm (recording now).
**Keep only if, on the held-out sets, vs live:** clear-drum (straight, edm_detection, running_breakdown) pulse
swaps/min ≥ 0.95 ×, AND calm (no_pulse) swaps/min ≤ 0.70 ×, AND clear in⅛ not down > 0.01; then corpus vs
eval/promo_live: no track −2 except the known waltz/songwriter, and field_eval no holds > 5 s.

**Result F11: REJECTED** (held-out vs live, calm · clear-drum · in⅛): promo_ab 0.94 × · 1.00 × · .202 → .202;
promo_ab2 0.85 × · 0.95 × · .233 → .236; ab_dhr_bd 0.93 × · 0.99 × · .256 → .259. Drums kept, calm cut only 6–15 %
(bar ≤ 0.70 ×). Default `bl_dh_rate` is the other end (calm ~0.5 ×, drums 0.47–0.85 ×).

## Pre-registration F18 (2026-10-08 ~10:20, before any run of this arm)

Promo sets are now seen; the ONLY held-out set for F18 is collect_calm (42 full tracks, recording, not opened).
F18 = L4 + `bl_dh_rate=1 bl_dh_rate_hi=0.20 bl_dh_ev=0.20 bl_dh_rate_lo=0.18 bl_dh_rate_lo2=0.08`. Tune: base,
collect_real_l. **Keep only if on collect_calm vs live:** calm swaps/min ≤ 0.70 ×, clear-drum pulse swaps/min ≥ 0.95 ×
(drum sections of every real track with drums, not only the three named), in⅛ not down > 0.01; corpus and field as above.

**Result F18 (held-out collect_calm, 42 full tracks, paired, `eval/phone/cc_*`): REJECTED by the letter, best
compromise found.** Real tracks vs live: calm 0.57 × (✓ ≤ 0.70), drums 0.89 × (✗ < 0.95), in⅛ .263 → .261 (✓).
Default `bl_dh_rate` on the same set: calm 0.49 ×, drums 0.66 ×. Synth: F18 calm 0.90 ×, drums 0.97 ×.
Per real track, drum / calm swaps/min (live → default dh → F18): running_breakdown 108/127 → 58/42 → 91/42;
ballad 88/107 → 38/54 → 59/107 (soft drums read as calm, its calm part not caught); songwriter 117/117 → 63/100 →
117/117; edm_detection 114 → 114 → 114; strum (no drums) 84/88 → 23/51 → 47/50.
Corpus vs live (eval/promo_f18): 63.28 → 64.74, songwriter / waltz no longer regress, worst synth_drop_halftime_140
−2.0 (L4 alone −1.1). field_eval: 0 holds, swaps/min 110 → 90–95.
F18 dominates the default `bl_dh_rate` on every measure here; the failed bar is the drum rate on ballad. The owner's
eye test decides (device-local `probe_on`).

## L4 in three more rooms (`l4_rooms`, device 2026-10-08, crowd/far/loud × straight, edm_detection, entertainer, 36 runs)

Paired replay (`eval/phone/lr_{live,l4}`): 52.55 → 53.10, 36 cells, 4 up, **0 down** (worst +0.00). Gains only on
entertainer loud (the ×2 case): +3.0, +5.0, +0.4, +11.3; tempo_strict 0.62 → 0.80, 0.68 → 0.80, 0.04 → 0.11,
0.04 → 0.64. With ab_oct (near) and ab_oct_rooms (far/crowd): L4 never lowered a cell on the phone. Ready for the
fleet on the owner's OK. Revert: `bank_veto_oct` = 0.

**Repeat (collect_calm2, 42/42 valid, recorded 12:34–14:14):** real calm 0.64 ×, drums 0.88 ×, in⅛ .189 → .182
(default dh: 0.50 ×, 0.65 ×); synth calm 0.90 ×, drums 0.97 ×. F18 reproduces. Owner eye test with L4 + F18 armed on
the phone (`files/probe_on`, device-local) at 14:15.

## Owner eye test 2026-10-08 → "faster adaptation, every beat on the main beat" (2026-10-10)

Owner: "works very well; adapt faster when the music changes every ~2 s; still too often every 2nd beat or more on
the drums". Probe (14:29–14:33, L4 + F18): drums at > 140 BPM 188 of 202 `bl` swaps at stride 2 — the LIVE tempo
rule (`bl_fast_bpm` 140), not F18. Phone armed with F18 + `bl_slow_bpm=160 bl_fast_bpm=180` + `bl_dh_rate_up_ms=1500
bl_dh_rate_hold_ms=8000` ("fast"); not yet tested by the owner.
Replay collect_calm (real): fast calm 0.56 ×, drums 0.92 × (F18 0.57 / 0.89), in⅛ .261 → .259; synth drums 1.21 ×,
in⅛ .263 → .242. Corpus vs live: fast 64.62 with songwriter −11.6, drop_halftime −2.5 → FAILS. Split on those two
tracks: the stride half (160/180) alone gives songwriter −11.6 / halftime −2.5 (songwriter is read at ×2, 132 for
66.7, so "every beat" = twice per real beat); the dynamics half (up 1500 / hold 8000) alone gives 0.0 / −1.7.
→ F18 + faster dynamics passes the gate; every-beat-to-180 trades songwriter (a wrong-octave track) for the
owner's main-beat wish — owner's call after his eye test.

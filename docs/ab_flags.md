# A/B Flags & Dark-Launch Register

Single list of remote-config flags. Activation is set per `app_version` in the
`dsp_version_config` table, and since 2026-08-14 also via `dsp_config.params` (v2, JSONB, no
migration — on conflict v2 wins).

**Reading rule:** `null` in the database = use the Dart default value. **About half of the flags
default to ON**, so `null` does NOT mean "off". Enable is numeric: `>= 0.5` ⇒ ON.

**House convention:** a new module in `lib/audio/` is dark-launched with `_enabled = false`. Flags in
`visualizer_effects.dart` are mostly historical and default to `true` — there the flag is a kill
switch, not an experiment.

**Snapshot: 2026-09-13.** Live rows in the field are **1.5.0** and **1.5.1**; `pubspec.yaml` is
**1.5.2+41**, whose row exists but has no sessions yet. The tables below headed "1.4.7" are a
2026-08-14 snapshot kept as history — **read the column, not this file**, and run the query at
the bottom for the current state.

**v2 row, 2026-09-22 — set up and then DEACTIVATED the same day, before any field session.**
`dsp_config` id **2**, `min_app_version` 1.6.3, schema 1, rollout 100 %, `active = false` —
`{"nat_salience_lock": 1, "nat_salience_min": 2.3, "cm_stride_two": 1}`. Re-arm with
`update dsp_config set active = true where id = 2;`. While active it wins over row 1
(min 1.4.7, `bpm_range_min` 80) for every 1.6.3+ device; `bpm_range_min` is unaffected because the
1.6.3 column row already carries 80. **Revert, one statement:**
`update dsp_config set active = false where id = 2;` — that restores row 1 for these devices and
puts all three keys back on their Dart defaults (0 / 2.3 / 0). To revert only one key, edit
`params` instead of deactivating the row.

**v2 row, 2026-09-23 — `cm_park_keep_parity`, armed but NOT active.** `dsp_config` id **7**,
`min_app_version` **1.6.7**, schema 1, rollout 100 %, `active = false` —
`{"cm_stride_two": 1, "cm_park_keep_parity": 1}`. Repeats `cm_stride_two` because
`selectParams` is winner-takes-all. Needs **build 74+**.

The flag constrains where a metronome swap may commit: a whole number of strides from the
**previous committed swap**, never one beat off it. Off-parity at the direct commit site parks
(`pp`); off-parity at a park release holds for the next edge that is on parity (`ph`), under the
unchanged 1.5-beat expiry. Motivation: `cm_stride_two` clamps the stride correctly, but the gap
histogram measures *commits*, and a park released one beat late turns 2,2,2 into 3,1 — 67.6 % of
locked commits are released parks, so the park sets the cadence, not the stride.

**Golden, `dsp_config` v2 path, base vs. parity:** c2_174 three-beat gaps **0.0 → 0.0 %**,
a3_128 **6.3 → 1.8 %**; `locked` unchanged (0.800 / 0.922), longest hole unchanged
(4075 / 4395 ms), swaps 112 → 111 and 137 → 137. The a3_128 residual is two `uc`→`uc` gaps in
`drifting`, where the metronome is inactive and the rule does not apply — **every `cmp` gap is
even**, parity never breaks while the clock is locked. **Watch in the field:** on c2_174 the flag
routes nearly all cm swaps through the park (`pg` 68 → 10, `pp` 113, `ph` 113, `cm` 60 → 5).
Neutral on golden, but it moves the commit path to `cmp` and may raise commit lag on a device.
*Primary:* `gap3` in `summary` collapses toward 0. *Guards:* `swap_count` and `locked` must not
fall, `blk` must not show `abs` rising. Enable with
`update dsp_config set active = true where id = 7;`, **revert:** `cm_park_keep_parity = 0`
(or `update dsp_config set active = false where id = 7;`).

**1.6.7 build 74 — `blk`, which gate withheld the swap.** Per 2 s window inside the existing
`beta_dsp_log.summary` jsonb as `tag:n;tag:n`, tags sorted, sparse. Tags are the `_logBlock` ones:
`pg` (phase guard), `gc` (grid commit), `up` (unified pulse), `rf`/`rfp` (refractory), `abs`
(absolute floor), `pp`/`ph` (the two parity sites). Until now these counts lived only in the
device-local `beat_sample` timeline event, so a field hole could not be attributed to a gate.
No migration, no flag — logging is unconditional.

**v2 row, 2026-09-22 — `cm_evidence_gate`, armed but NOT active.** `dsp_config` id **4**,
`min_app_version` 1.6.4, rollout 100 %, `active = false` —
`{"cm_stride_two": 1, "cm_evidence_gate": 1}`. It repeats `cm_stride_two` on purpose:
`selectParams` is winner-takes-all, so activating row 4 replaces row 3 outright and a key left out
here would silently revert to its Dart default. Needs **build 72+**.

The gate makes a pattern beat swap the colour only if that beat carried an onset; otherwise the
colour holds and the pattern re-phases onto the first beat that did. **Unbounded** — no beat count,
no `maxHoldMs` yield. A bounded version was written first and measured on three traces at stride 1:
even a single permitted skip produced 3-beat gaps (c1_140: 61 of 71 gaps), which is the cadence the
owner had just rejected, so the bound went. The colour watchdog outside ColorMetronome is the only
floor. **Caveat before enabling:** the evidence term is `gatedOsf >= adaptiveOnsetThreshold`, and
that threshold is a running median — offline only ~40 % of ticks confirm, while the device's clarity
EMA reads 0.85. If the field sits near 40 % the colour will hold far longer than intended. Enable:
`update dsp_config set active = true where id = 4;` **Revert:**
`update dsp_config set active = false where id = 4;` (row 3 takes over again, stride lever alone).

**v2 row, 2026-09-22 — armed but NOT active, one key.** `dsp_config` id **3**,
`min_app_version` 1.6.4, schema 1, rollout 100 %, `active = false` — `{"cm_stride_two": 1}`.
Deliberately carries nothing else: row 2 bundled the stride lever with the salience gate, and the
gate is what pinned the clock in `drifting`, so the stride lever has never been measured alone.
Offline replay of the captured c1_140 device trace with this single key: swap gaps become 1 beat
19×, 2 beats 91×, **0 % at 3 beats** (base config: 67× at stride 3). Enable with
`update dsp_config set active = true where id = 3;`, **revert:**
`update dsp_config set active = false where id = 3;`. `bpm_range_min` survives the takeover
because the column row already carries 80.

**1.6.4 build 71 — telemetry only, same version string.** `nativeSalience` is logged per 10 s
window as `sal_avg` / `sal_p10` / `sal_p50` inside the existing, until now unused
`beta_dsp_log.summary` jsonb — no migration, no new columns. p10 is the number that decides whether
a `nat_salience_min` threshold would have held; the mean alone is dragged by the peaks.
`nat_salience_lock` stays 0: this build observes the quantity, it does not act on it. The version
string stays 1.6.4 on purpose (two sessions only, not worth a config row), so **split these sessions
by `app_sessions.app_build`: 70 = no salience, 71 = salience logged.**

---

## Explicitly set on 1.4.7

All of the below are written in the database; without a record the Dart default in the "Dart" column would apply.

| Flag | Dart | 1.4.7 | Module | What it does |
|---|---|---|---|---|
| `noct_enabled` | OFF | **1** | `native_octave_guard.dart` | Marks the native PLL as octave-wrong when 30 consecutive frames report ~2× the Dart IOI tempo, and takes the grid away from it |
| `toa_enabled` | OFF | **1** | `tempo_octave_arbiter.dart` | Time-hysteresis choice of the tempo octave |
| `htg_enabled` | OFF | **1** | `half_tempo_guard.dart` | Halves the grid above `htg_min_bpm`=160 on a weak onset |
| `hb_fold_enabled` | OFF | **1** | `beat_detector.dart` | Half-beat folding for fast tracks; `hb_fold_min_frac`=0.2 |
| `tfg_enabled` | OFF | **1** | `tempo_floor_guard.dart` | Lower tempo bound safeguard |
| `nsb_enabled` | OFF | **1** | `audio_analyzer.dart:394` | Substitutes missing sub-bass with the spectral kick ratio, `nsb_blend`=0.7 |
| `rgm_hyst_enabled` | OFF | **1** | `regime_hysteresis.dart` | Time hysteresis on the chain↔textural path boundary |
| `dgi_enabled` | OFF | **1** | `degradation_index.dart` | The degradation index loosens thresholds in proportion to signal deterioration |
| `dtn_ext_enabled` | OFF | **1** | `device_threshold_normalizer.dart` | Extended per-device threshold normalization |
| `ant_enabled` | OFF | **1** | `beat_anticipator.dart` | Early firing, `ant_lead_ms`=75 |
| `afl_lag_enabled` | OFF | **1** | `adaptive_fire_lead.dart` | Adds the measured lag between decision and colour swap to the loop, clamp `afl_lag_max_ms`=60 |
| `afl_window_frac` | 0 | **0.25** | `adaptive_fire_lead.dart` | Rejects a `goff` sample farther from the grid than a quarter of a beat — otherwise the EMA averages across both humps and lands in the valley |
| `bc_bias_enabled` | OFF | **1** | `grid_phase_bias.dart` | The integral leg closes the systematic grid-early bias |
| `ugoff_enabled` | OFF | **1** | `grid_offset_probe.dart` | `goff` measurement in the chain |
| `swq_enabled` | OFF | **1** | `swap_quality_monitor.dart` | Measures swap timing and coverage; **the only metrologically clean source of swap phase** (`off_mean`) |
| `sat_enabled` | OFF | **1** | `audio_analyzer.dart:455` | Input saturation detection, `sat_gain_mult`=0.5 |
| `vcal_recal_enabled` | OFF | **1** | `venue_calibrator.dart` | Venue recalibration during silence |
| `gs_shared_lead_enabled` | OFF | **1** | `visualizer_effects.dart:423` | In a group, clients adopt the host's lead, ±30 ms |
| `se_ucm_pulse_only` | OFF | **1** | `visualizer_effects.dart:1211` | On a grid-forced trigger holds the colour, fires the pulse only |
| `native_whitening_enabled` | OFF | **1** | native | Adaptive per-bin whitening on the native OSF |
| `native_stale_enabled` | OFF | **1** | native | Staleness detector for the native tempo |
| `se_phase_guard_enabled` | ON | **1** (set 2026-09-05 and read back; was 0 until then — the 2026-08-17 restore never landed) | `visualizer_effects.dart` | Parks the colour when the phase sits mid-beat until the next grid edge. Killed 2026-07-30 (a half-tempo grid put the real beat at phase 0.5, so the guard blocked exactly the right beats); restored 2026-08-17 once NativeOctaveGuard fixed the octave and session 3dfdf2f2 showed the predicted mid-beat smear on a correct grid |
| `se_phase_guard_prox_late` | null (symmetric) | **null** | `visualizer_effects.dart` | Trailing half of the commit window, in beat fractions. The symmetric 0.25 window lets a swap commit up to 139 ms after the beat at 108 BPM — the late hump in `swap_quality` (16–18 % past +60 ms on 1.4.9). 0.05 ≈ 28 ms, under the ~40 ms at which a late colour is seen. Needs the 2026-09-05 APK |
| `cm_quiet_gain_knee` | 0 (off) | **null** (set 3.0 then withdrawn 2026-09-06, never field-tested — it is a room-level proxy for what `cm_weak_osf_knee` measures directly; re-enable only if quiet-room over-firing survives that one) | `color_metronome.dart` | Auto-gain factor above which the colour cadence drops to every other beat. Loudness never reaches the existing dampers: AutoGain normalises before `presence` is computed, so session a8440b2b held `avg_rms` at 0.240–0.297 while gain ran 1.94–8.00, and beat-weighted swaps/beat rose from 0.85 at gain 2.20 to 1.06 at gain 4.15 (`uc` 0.48→0.55, `cm` 0.37→0.48 — the knee reaches the `cm` half only). Phase was fine in that session: 74 % of swaps sat in the fire-lead buckets b6+b7, 4.6 % mid-beat. Expect gaps{2} to grow at the expense of gaps{1} in windows with `avg_gain` ≥ 3.0, loud windows untouched, and the sphase shape unchanged — if b2–b5 grows, the stride is firing off-grid and the knee is wrong. Needs the 2026-09-06 APK |
| `cm_weak_osf_knee` | 0 (off) | **0.5** (set 2026-09-06) | `color_metronome.dart` | Share of recent grid beats that must carry a corroborating onset (`gatedOnset >= onsetThreshold`, EMA over ~8 beats) before the cadence may run at full rate; below it the stride floor is 2. Session aa03a84c, bucketed by good/(good+bad): cadence was **fastest where the beat was least audible** — 1.03 swaps/beat at ratio 0.34 vs 0.64 at 0.85, the excess all on `cm` (0.67 vs 0.40). Mid-beat sphase share was 3–8 %, so this is a rate problem, not a phase one. `wd`+`tx` fired twice all session, so the watchdog is ruled out. **Verdict 2026-09-06 (session c77053b7): works on its own path** — cm/beat in the weakest bucket 0.68 → 0.31, pulses 6.9 → 13.1, r(good ratio, cm/beat) now +0.098. But total/beat did not move (1.04): `uc` absorbed the freed beats (0.36 → 0.71). Keep, and pair with `se_weak_stride` |
| `se_weak_stride` | 0 (off) | **1** (set 2026-09-06) | `visualizer_effects.dart` | Lets the evidence path (`uc`) share the same weak-evidence stride floor, reading `ColorMetronome.weakEvidence` — same EMA, same knee, no second lever. Requires `cm_weak_osf_knee` > 0. Session c77053b7 (quiet/jazz, 35 min, 3656 beats): r(good ratio, `uc`/beat) = **−0.285** — the evidence path fires *more* the less audible the beat is — while r(good ratio, `avg_thresh`) = +0.514, i.e. the detector's own threshold sinks on unclear material and manufactures the onsets it then fires on. The threshold floor is the other end of that lever and was rejected: `bd_adaptive_ceiling` = 0.46 has just cured the opposite failure and a floor would bring it back. Drifting is the sharpest case and has no guard at all today (phase guard is locked-only, metronome inactive below `cm_min_conf`): 1.72 swaps/beat over 65 beats at a 0.25 good ratio. The clarity EMA is fed on every due tick regardless of lock, so one flag covers both. Expect `uc`/beat in sub-0.5 windows 0.71 → ~0.4, total 1.04 → ~0.7, r(good ratio, uc/beat) toward 0, drifting toward ~1.0. Kill it if mid-beat sphase b2–b5 grows past 6.7 % or any `freeze` finding appears during music. Needs the next APK. **Verdict 2026-09-07 — keep, but it does not fix what the owner sees.** Three sessions on the new APK (4b67f4de / 95f63fe8 / bc205bac, 28 049 locked beats) against seven on the old one (24 903 beats): total swaps/beat 0.89 → **0.78**, swaps/s 1.54 → 1.23, weakest quintile 1.03 → 0.92. But the tilt is unchanged — r(good ratio, uc/beat) −0.187 → −0.194 — so the whole curve shifted down rather than flattening, and drifting did not move (1.39 → 1.43). Mid-beat 5.5 → 6.6 %, right at the kill line, watch it. Crucially **pulses/s rose 0.98 → 1.14**, so visual events/s only fell 2.52 → 2.37: every withheld swap becomes a full-strength `_vsm.trigger(1.0)` |
| `se_pulse_gain` | 0.30 (Dart) | **0** on 1.4.9 and 1.5.0 (set 2026-09-08; was 0.30, briefly 0.15 on 2026-09-07 and reverted the same day). **Read `gap_p05` with this in mind:** `gap_p*` measures swaps AND pulses, so a 20 ms gap at gain 0 is a swap next to an invisible pulse, not a double flash | `visualizer_effects.dart:564` | Depth of the per-beat brightness pulse; the paint lerps the base colour toward white by `pulse * gain`. **0 removes every flash on the already-installed build** — `pulseGainAt()` multiplies this, including the warm-up floor — which is the config-only answer to "brez utripanja da za moment pokaže" (2026-09-08). Revert: `set se_pulse_gain = 0.3`. The structural version is `se_hold_pulse` = 0, which stops the pulse being *fired* rather than painting it at zero depth. The 0.15 step was reverted because the owner ruled out softening ("brez pretiravanja da so premehke") — the fix belongs in the event *count*, see `se_beat_refractory`. Kept documented because the measurement stands: across the three 2026-09-07 sessions the screen produced **2.37 visual events per second** (1.23 swaps + 1.14 pulses) at a median 124 BPM — 1.15 events per beat, i.e. essentially every beat flashes, one every 0.42 s. `se_weak_stride` cut the colour rate by 20 % and the flash rate by 6 %, because `_commitUnifiedPulse` fires at full amplitude on exactly the beats the stride withholds. Halving the depth is the only rate-adjacent lever that exists today and needs no APK. Expect: no telemetry metric may move at all — swaps/beat, sphase, pulses count and `freeze_escapes` must be identical; the judgement is visual only. If the screen looks dead between colour changes, `se_pulse_saturate = 1` (keep the hue, raise brightness) is the next thing to try before restoring the depth |
| `se_beat_refractory` | 0 (off) | **0** (KILLED 2026-09-12; was 0.9 from 2026-09-07) | `visualizer_effects.dart` | Minimum gap between ANY two visual events — colour swap *or* brightness pulse — in beat intervals. This is the lever the previous row says does not exist. The evidence path (`uc`) and the metronome (`cm`) are independent controllers writing to one screen and may both commit inside the same beat, and every swap a stride withholds still fires `_vsm.trigger(1.0)`; measured result is 2.37 visual events/s = 1.15 per beat, one every 0.42 s. At 0.9 the second event inside a beat is dropped and logged (`blocks.rf` for a swap, `blocks.rfp` for a pulse). Locked grid only — a drifting beat interval is not trustworthy enough to withhold on. Exempt: the watchdog, the chain's anti-freeze max-hold (`forced`), the textural path and the post-silence restart, so the never-freeze mandate is untouched. Expect visual events/s 2.37 → ~1.4, swaps/beat roughly flat (the pulses absorb the cut, not the colour), `freeze_escapes` still 0. Kill it if any `freeze` finding appears or if `blocks.rf` dwarfs `blocks.rfp` — that would mean colour, not flash, is being eaten. Needs the next APK | **KILLED on its own criterion.** Session `da0dee20`: `blocks.rf` 862 vs `blocks.rfp` 82 — a 10.5x ratio, colour eaten not flash. The phase guard parks a mid-beat FIRE and fires the substitute pulse, which stamps `_lastVisualEventMs`; the parked colour commits at the next grid edge ~0.5 beat later, inside the window, and was dropped after `_pgPending` had already been cleared. 889 parked, 862 killed = 97 % loss, 0.33 swaps/beat. 1.5.0 carries the code fix (a parked commit no longer pays the refractory), so this is re-testable — try 0.5, not 0.9, and only in a round of its own. Revert: `se_beat_refractory = 0.9`
| `noct_high_ratio` | 0 (off) | **0.20** on 1.5.0 only (1.4.9 has no such code) | `native_octave_guard.dart` | Native tempo suspect while it stays FASTER than a credible Dart reference by this fraction for `noct_min_frames` frames. The mirror of the three existing tests, which are all one-sided native-LOW. Session `8509c4eb`: 16 of 119 locked windows disagreed by >15 %, 13 with `src_nat` > 0.5, **native HIGH 14, native LOW 0** — a direction nothing could see. `HalfTempoGuard` only looks above `htg_min_bpm` (160) and only folds x0.5; the measured case was x0.65 at 129 BPM. Worst episode: the grid pinned at exactly 128.7 for six windows while Dart read 82-84, i.e. the previous song's tempo carried across a track change. Being fractional it also covers an octave-high native, which overlaps HalfTempoGuard above 160 BPM — they point at the same slower tempo, so they agree rather than fight. Expect `src_nat` -> 0 and `avg_bpm` -> `dbpm` within ~1 window instead of 6 in those windows, and nothing at all to move in sessions without one. Kill it if `bpm_jump` rises or if `avg_bpm` starts following a railed Dart histogram. Revert: `noct_high_ratio = null` |
| `cm_target_ms` | 0 (off) | **950** (was 540 until 2026-09-12) | `color_metronome.dart` | Wanted wall-clock interval between colour swaps; the stride is `round(cm_target_ms / beatMs)` clamped 1-4 and nothing else touches the rate. 540 rounded to **1 across the whole 85-155 BPM band**, i.e. a colour every beat, which the owner read as "malo prevec menja". 950 gives stride 2 from 95 to 157 BPM and stride 1 below 95, where one beat is already ~700 ms: 0.7-0.95 s per colour at any tempo. Confirmed in `8509c4eb` (0.51 swaps/beat at 128.7, 1.07 at 90). **Two side effects to remember:** a parked metronome swap commits with `path: null` and logs as `uc`, so the `cm` count understates who owns the cadence; and both bar corrections in the module (`dropBreak`, the downbeat realign) are gated on `target <= 0`, so setting this disables the only bar alignment the cadence has. Revert: `cm_target_ms = 540` |
| `se_hold_pulse` | 1 (Dart, = the 1.4.9 behaviour) | **null** (needs the next APK) | `visualizer_effects.dart` | Whether a withheld colour still fires a full-amplitude brightness pulse. Set 0 and the colour is simply held. This is the structural form of `se_pulse_gain` = 0: the pulse is never triggered, so it cannot be resurrected by a gain change and `pulses` in `beat_sample` goes to ~0 instead of staying high with an invisible depth. Covers both substitution sites — the phase-guard deferral and the chain FIRE the metronome did not turn into a swap (the larger one: 1.14 pulses/s on 1.4.9). Expect `ev_s` to fall by roughly the pulse rate and `pulses` ≈ 0 while locked; swaps/beat must not move. Kill it if the screen looks dead between colour changes — but note the whole point of `cm_target_ms` is that it should not be, because the colour then changes about once a second on its own |
| `se_grid_commit` | 0 (off) | **null** (needs the next APK) | `visualizer_effects.dart` | While locked, a ColorMetronome swap is parked and committed on the next **grid edge** instead of on the chain's lead-shifted `due`. The metronome owns the rate; this makes the grid own the instant. Sessions 3dfdf2f2 / 7df10429 committed 97 % of colours on that path, where the mid-beat guard almost never fires (`blocks.pg` = 0) while 27 % of swaps sat in the middle half of the beat and 44 % landed more than 60 ms late. Reuses the parked phase-guard machinery, so the never-freeze expiry (`se_phase_guard_expiry_beats`) and the absolute min gap still apply. New telemetry: `blocks.gc` counts parked swaps, path `cg` counts the commits. Expect `off_p50` ≤ 40 ms and `grid_frac` ≥ 0.9; swap count roughly unchanged. Kill it if `blocks.gc` grows without a matching `cg`, i.e. parked swaps are expiring instead of committing |
| `cm_target_ms` | 0 (off) | **null** (needs the next APK) | `color_metronome.dart` | Wanted wall-clock interval between colour swaps. The stride becomes `round(target / beat)` clamped 1–4 and **replaces** four rules at once: the fast/slow tempo band (`cm_slow_ms`), the quiet-room floor (`cm_quiet_gain_knee`), the weak-evidence floor (`cm_weak_osf_knee`) and the acceleration burst (`cm_burst_ms`). A breakdown (`cm_break_stride`) and the watchdog clamp still apply — those are a musical event and a safety floor, not cadence opinions. The four rules were each defensible alone and together produced a rate nobody could predict. At 1000 ms: 90 BPM → every 2 beats (1.33 s), 124 BPM → every 2 (0.97 s), 150 BPM → every 3 (1.2 s). Expect `ev_s` ≈ 1.0, `ev_beat` to vary with tempo (that is the point), `gap_p50` ≈ 1000 ms and `grid_frac` ≥ 0.9. Kill it if the show feels indifferent to the music — the whole cadence is then tempo-derived only, with no evidence in it. **2026-09-08, owner restatement of the basic effect** ("barva 1 se na tempo zamenja v barvo 2, ne sme kar po svoje, razmiki vedno enaki"): with a target the two off-pattern swaps are switched off as well — the drop-edge swap (`cm_drop_break`) and the once-per-`cm_realign_ms` downbeat re-anchor, both of which insert a colour change *between* two pattern ticks and are the visible source of the uneven gap. A drop and a bar line are then events the cadence rides through. The target stride is also adopted on the first counted tick instead of waiting out `cm_stride_hold_ms`, so a session does not open with 5 s at every beat. Measured expectation: every gap in `gap_p50`/`gap_p05` equal, i.e. `gap_p05 ≈ gap_p50` |
| `cfg_refresh_min` | 0 (off) | **null** (needs the next APK) | `visualizer_screen.dart` | Minutes between mid-session re-fetches of the merged remote config, clamped 1–60. Until now the config was read once at startup, which is why every experiment cost a new evening: a lever moved during a session did nothing until the app was restarted. The re-fetch re-runs the same fan-out (every `applyRemoteConfig` is an assignment of clamped values), reschedules itself from the freshly-read value — so the refresh can also be switched off remotely — and re-emits `remote_cfg`, which is how you confirm it arrived. No migration: it rides in the free-form `dsp_config.params` jsonb. Expect one extra `remote_cfg` event per interval and nothing else to move while the values are unchanged. Kill it (set 0) if a refresh visibly disturbs the show — a mid-session change of `cm_target_ms` or a palette-level key is the only thing that should be visible |
| `bd_adaptive_ceiling` | 0.55 (Dart) | **0.46** (set 2026-09-06) | `beat_detector.dart:426` | Ceiling on the adaptive onset threshold (`median * 1.5 + 0.05`). In session a8440b2b 12 % of locked windows sat railed at 0.53–0.55 with identical BPM and a locked grid, where pulses fell 12.1 → 6.4 and `uc`/beat 0.62 → 0.27 while `cm` held — the colour thins out although nothing musical changed. Longest railed run 40 s. Independent of level (r(avg_gain, avg_thresh) = 0.095). Expect railed windows to vanish and `uc`/beat there to recover toward ~0.45; windows already under 0.46 must not move. Kill it if sphase b2–b5 grows past ~5 % or `bpm_jump` rises — that means noise is passing. Config-only, works on the shipped 1.4.9 build |
| `nat_pll_kick_phase` | golden run on the device, 1.6.3+69, 2026-09-22 | **Code deleted 2026-09-22.** Drove the native PLL phase (and its direct-onset beat emission) from the half-wave rectified rise of the bass band instead of the full-band OSF. Both arms captured natively on the phone and replayed through the real `AudioAnalyzer`, shared pipeline lag fitted on c1: b3_124_house **locked 97.8 -> 62.2 %** (the criterion allowed 5 points) with swaps 92 -> 143 and the cadence collapsing from a clean 2-beat stride to 102 one-beat gaps; b1 on the true beat **71.9 -> 58.5 %**. a3/c1/c2 unmoved. The offline replica (`tools/native_sim.dart`) had predicted the opposite (b1 15.0 -> 69.4 %) because it never reproduced the device's b3 grid - salience 4.13 there against the device's 19.9, i.e. it simulated a far weaker lock, and a weak lock is exactly what a different phase input helps. **Lesson for the harness: `native_sim.dart` decides which quantity to publish, it does not judge a lever.** |
| `bc_phase_from_native` | golden traces replayed through the real `AudioAnalyzer`, 2026-09-22 | **Code deleted 2026-09-22 - no measured effect on colour, so it was a dead flag kept alive.** It would have had `BeatClock` adopt the native PLL phase outright instead of steering toward it, skipping the onset phase correction and the integral grid bias. The phase that times a colour swap (`AnalyzedAudio.beatPhase` = `nativeBeatPhase ?? beatDetector.beatPhase`) was **already** the native one, so swaps/beat and swap counts were unchanged offline; the only case for it was c2, where the flywheel wandered (-0.058 b, R 0.22) while the native grid was right (-0.013 b, R 0.98). On a3/b3/c1 the two grids agreed within 0.02 b (neutral by construction) and on b1 both were near-uniform (R 0.11 / 0.19), so it was never a fix there either. If the flywheel/native disagreement resurfaces, measure it with `tools/phase_err.dart` before rebuilding. |
| `native_superflux_enabled` | ON | **0** | native | See "Retired" |
| `learn_score_v2` | 0 | **1** | `dsp_learner.dart` | The learner optimizes the consistency score instead of the old one |
| `learn_score_v3` | 0 | **1** | `dsp_learner.dart` | Adds swap phase dispersion (`goff_sd` / beat) to the score; requires `learn_score_v2` |
| `se_color_anchor_downbeat` | 0 | **1** | `swap_color_gate.dart` | Colour cadence is anchored to the first beat of the bar |
| `se_wd_respect_hold` | 0 | **1** | `visualizer_effects.dart:373` | A deliberate chain hold silences watchdog rescue |
| `aa_railed_ioi_guard` | 0 | **0** | `audio_analyzer.dart` | On a railed histogram hands the grid to the native source. Recorded as 0 = deliberately disabled |
| `se_pulse_saturate` | 0 | **0** | `visualizer_effects.dart:1287` | The pulse would consume HSV headroom instead of blending towards white. Tested, left disabled |
| `native_mic_src` | 0 | **0** | native | Capture source order. 1 = VOICE_RECOGNITION is a **killed arm** (Samsung AGC) |
| `native_mic_field_dim` | 0 | **0** | native | Android "mic zoom", −1 wide … 1 zoom. Next arm for distance |
| `se_pulse_warmup_floor` | 1.0 | **0.4** | `visualizer_effects.dart` | Brightness pulse at 40 % amplitude while the grid is untrusted, continuously back to 100 % at `bpmConfidence` 0.28. Rendering only — no metric may move |
| `se_color_anchor_fold_ms` | 0 | **380** | `visualizer_effects.dart` | The floor of the anchored stride drops from 2 to 1 as long as the beat is ≥ 380 ms (≤ 158 BPM). Always paired with `se_color_fold_min_ms` at the same value — otherwise the two limits multiply |
| `se_color_fold_min_ms` | 0 | **380** | `swap_color_gate.dart` | The colour interval never drops below 380 ms, regardless of the grid octave. Inactive on older builds (the hard floor of 2 beats it) |

Non-boolean values (`se_weak_grace_beats`, `se_lead_target_early_ms`, `bpm_range_min` …) are in
[DSP_CONFIG.md](DSP_CONFIG.md); that file also holds the full list of 94 keys for version 1.4.7.

## NULL in the database, but **default ON** — these run even though they are not in the table

The most common source of misreading the table. All of the below are `null` on 1.4.7 and **are working**.

| Flag | Where the default lives | What it does |
|---|---|---|
| `grid_sync_enabled` | `visualizer_screen.dart:314` | SP2 shared beat grid, the host drives the swaps. Inverted on purpose — the code must be reachable |
| `se_unified_chain_enabled` | `visualizer_effects.dart:329` | Unified FIRE/COAST/RESET chain; while it runs it is the **only** authority over swaps |
| `se_watchdog_enabled` | `visualizer_effects.dart:364` | NEVER-FREEZE safeguard, `se_watchdog_max_hold_ms`=4500 |
| `se_textural_novelty_enabled` | `visualizer_effects.dart:346` | Textural takeover in beat-less passages |
| `se_beatless_lowconf_enabled` | `visualizer_effects.dart:368` | The "drifting with low conf" regime reroutes to the textural path |
| `se_grid_quant_enabled` | `visualizer_effects.dart:1106` | Swap limiter tied to the beat (`se_grid_quant_min_ms`=600) — without it the cadence would be a flat 330 ms |
| `se_min_gap_enabled` | `visualizer_effects.dart` | Perceptual minimum gap (`se_min_gap_ms`=550) |
| `se_color_min_gap_enabled` | `visualizer_effects.dart:469` | Tempo-relative minimum colour gap (`se_color_min_gap_frac`=0.9) |
| `se_color_stride_enabled` | `visualizer_effects.dart:460` | "Every N beats" cadence |
| `se_stride_enabled` | `visualizer_effects.dart:826` | Colour offset pattern across beats |
| `se_groove_enabled` | `visualizer_effects.dart:770` | Flywheel swaps when the OSF is quiet |
| `se_energy_pulse_enabled` | `visualizer_effects.dart:571` | Energy-driven colour transitions in beat-less passages |
| `se_rms_gate_enabled` | `visualizer_effects.dart:501` | Adaptive silence gate instead of a fixed threshold |
| `se_v2_rescue_enabled` | `visualizer_effects.dart:860` | Rescue path at low BPM |
| `se_lead_auto_enabled` | `visualizer_effects.dart:401` | Closed loop for the lead (`AdaptiveFireLead`); without it a fixed 40 ms applies |
| `se_lat_cal_enabled` | `visualizer_effects.dart:409` | Loopback calibration of device latency |
| `clar_enabled` | `visualizer_effects.dart:39` | Clarity gating in `beatTrigger()`, `clar_dgi_relief`=0.30 |
| `dtn_enabled` | `visualizer_effects.dart:703` | Device-normalized thresholds instead of absolute constants |
| `aa_bpm_src_hyst_enabled` | `audio_analyzer.dart:513` | Schmitt hysteresis of the tempo source arbiter. **There is no remote key here for the 0.12/0.08 thresholds** — which is why a new build was needed for `NativeOctaveGuard` |
| `aa_tempo_dwell_enabled` | `audio_analyzer.dart:547` | A BPM change must persist before it propagates further |
| `aa_native_gate_enabled` | `audio_analyzer.dart:593` | Gate for the native onset in the analyzer |
| `aa_nf_adapt_enabled` | `audio_analyzer.dart:491` | Adaptive noise floor, learned from quiet passages |
| `native_band_norm_enabled` | `dsp_params.dart:768` | Per-band normalization on the native side |
| `native_octave_fix_enabled` | `dsp_params.dart:673` | Octave demotion on the native resonator (alternation-based) |
| `native_adaptive_osf_enabled` | `dsp_params.dart:712` | Adaptive onset threshold on the native side |
| `native_ts_comp_enabled` | `dsp_params.dart:698` | `AudioTimestamp` latency compensation |
| `brand_enabled` | `visualizer_screen.dart:143` | Brand overlay and metadata |
| `telemetry_heavy_enabled` | `beta_telemetry_service.dart:417` | Heavy telemetry (breakdowns, OSF details) |

## NULL in the database and **default OFF** — these do not run

| Flag | Where the default lives | Why it is not enabled yet |
|---|---|---|
| `brt_decay_enabled` | `brightness_breathing.dart` (`enabled`) | **Dynamic breathing hold-dimming & swap-lift model** (Issue 59). While holding a color, screen brightness gradually breathes downward (decay \u03c4 \u2248 2.5s) towards a dimmer floor; on each color swap edge, brightness jumps cleanly back up to the base target calculated from tempo & energy, masked by the palette swap. Keys `brt_decay_tau_ms` (2500), `brt_decay_depth` (0.35), `brt_decay_delay_ms` (250). |
| `calm_energy_thresh` | `visualizer_effects.dart` (`_calmEnergyThresh`) | **Acoustic / solo piano calm passage adaptation** (Issue 59). When active (>0, e.g. 0.35) and music energy is low with low bass, engages `_calmNow`, widening BarCadence stride to 4 (calmStride) and suppressing rapid keystroke flurries via `_calmBlocks`. Lowers jumpMinConf to 0.50 so rubato transitions can adapt. |
| `calm_enabled` | `pulse_state.dart` (`enabled`) | **PULSE / NO PULSE** from what is heard (work/issue-6.md). In NO PULSE: BarCadence stride 4, only grid swaps ≥ 3.75 beats apart, `wd`/`wk`/`fs`/`tx`/`txm`/`blh` held, brightness × `calm_dim` (0.8). Keys `calm_lo` 0.35, `calm_hi` 0.50, `calm_hold_ms` 500, `calm_window_ms` 3000, `calm_rise` 0.15, `calm_broad_bands` 3, `calm_fast_beats` 3, `calm_fast_tol` 0.08, `calm_fast_refractory_ms` 1500, `calm_fast_min_ms` 200, `calm_start` 1. Eval 27 tracks: 70.92 → 77.94. Events `calm_on`/`calm_off`, block reason `calm`. Also: the `bl_heard` hit swap is now tagged `blh` |
| `sl_dyn` | `section_level.dart` (`dynEnabled`) | **Dynamics: the colour rate follows the section** (work/issue-11.md). QUIET (raw rms AND bass well under the session's baseline for 3 bars) runs the calm path: stride 4 on the bar, forced paths held, dimmer; DROP (out of a ≥ 4-bar quiet part) every beat for 8 bars; NORMAL = the tempo rule. Songs: drop/breakdown 1.8 → 3.4; field: rate changes/min unchanged within noise, no holds. Events `dyn` {r}. Logged `sld` |
| `bl_op_warm` | `visualizer_effects.dart` (`_opWarm`) | **Phase trackers fed from the first frame** (work/issue-5.md), not only once BarCadence is in scope, and not reset on `searching`. Eval with calm: 78.19 → 78.31, FAIL 23 → 19/27, first stable swap ~6.6 → 4.7 s on most tracks. Against it: `x2_104_eighths` 67 → 60 (a kick on every eighth: the tracker locks the "and" as readily as the beat). Needs a device run. **Phone replay 2026-10-05 (work/issue-20.md, 131 first pulse segments, L4 base): first stable ≤ 5 s 15 → 15, collect1 65.60 → 64.94, ab_rate 50.28 → 49.66 — no start-up gain on phone audio, where the phase after warm-up is at chance** |
| `ng_floor_rms` | `analyzed_noise_gate.dart` (`noiseFloorFromConfig`, default 0.020) | **The screen noise-gate floor, remote.** Fixed at raw rms 0.020 since the first commit; below it `nativeOsf` is scaled by rms/floor and `nativeIsBeat` dropped under 0.6, so at a phone-measured rms of 0.009 (device-test 2026-09-30, speaker 8.5 dB quieter; the room reads 0.0001) BeatPresence never sees an edge and `bl_heard` blocks every BarCadence swap and the watchdog: one colour for 85 s of a steady beat. Offline, the whole corpus at −26 dB (rms ≈ 0.009): tracks with a colour hold > 5 s in `pulse` 17 → 5, total 76.32 → 77.45 at 0.003 (77.89 at 0.001); speech/piano stay 100 (calm). What is left (ballad, d1 build, drop_edm intro, d3 intro) is `bl_heard` in quiet passages with no OSF edges at all — not this gate. A/B: `pulse_max_hold_s` and swaps/min up at low `avg_gain`/distance, `wd` share down. Clamp [0.0005, 0.05]. Revert: remove the key |
| `show_fresh_analyzer` | `audio_reactive_controller.dart` (`beginShow`), `audio_analyzer.dart` (`freshPerShow`) | **A new analyzer per visualizer show** (work/issue-3.md, SPEC R7). One `AudioAnalyzer` lived for the whole process, so show 2 started on show 1's config (~320 "absent = keep" fields) and learned state (tempo dwell, BEX, native-source choice) until its own row arrived — and for the whole show when the fetch came back empty. Read on the outgoing analyzer at `VisualizerScreen.initState`, so it acts from the show AFTER the row that set it; never on resume/watchdog (they keep the show's config). Org dash excluded (v1-only config, its stop/start is a pause). Eval cannot see it (one analyzer per run): 51 tracks byte-identical off vs on; the proof is `test/audio/audio_reactive_controller_test.dart`. A/B: on a device, the second play of a file in one process gives the same show log as the first (`make device-test`, two passes, no app restart); `sfa`=1 from show 2 on. A show whose config fetch came back empty logs no `remote_cfg` at all, so a missing `sfa` means "no config", not 0. Revert: set 0 (acts from the next show) |
| `showlog_enabled` | `visualizer_screen.dart` (`_showLogEnabled`) | **Lossless show log** (`lib/core/show_log.dart`) kept and uploaded to Storage `show-logs` + index `show_logs`. Added 2026-09-30. Rows collect from the first frame either way; the flag decides per flush whether they are kept. `make device-test` turns it on per run through the probe marker. Logged as `slog` |
| `showlog_keep_local` | `visualizer_screen.dart` (`_showLogKeepLocal`) | **device-test only** (probe marker): show-log parts go to the app's external files dir and are renamed `*.uploaded` after the upload instead of deleted, so `adb pull` can read them from a release build. Never set in fleet config. Logged as `slkl` |
| `se_audio_clock` | `visualizer_screen.dart` (`_audioClock`) | **SwapEffect decides on the audio frame's timestamp** instead of `DateTime.now()` at delivery (SPEC R7, G10). Added 2026-09-30. No column: switch via `dsp_config` v2 `params`. Eval (`--clock wall` vs audio): determinism 0/6 → 6/6 tracks, total 67.24 → 67.25. Logged as `aclk` in `remote_cfg` |
| `ts2_enabled` | `time_sync.dart:45` | Two-way (NTP) clock sync in a group. Has not been measured since group mode was reworked |
| `clar_icon_enabled` | `visualizer_screen.dart` | Audio quality coaching icon. Read outside the registry, thresholds `clar_icon_good`=0.6 / `clar_icon_bad`=0.3 |
| `se_locked_free_run_enabled` | `visualizer_effects.dart` | Predictive free run in the locked state |
| `fl_enabled` | `flash_limiter.dart:47` | **Photosensitivity limiter, last step of the render chain.** Counts WCAG general flashes in a sliding 1 s window and holds the previous colour past 3. Companions: `fl_max_per_s` (clamp [1,3], default 3), `fl_delta_l` (clamp [0.02,0.50], default 0.10). Ships 2026-09-13 dark; turn on per version after the build lands. A/B: `swap_burst` with n ≥ 4 → 0, total swaps/beat moves < 2 %. Rejections land in `beat_sample.blocks.fl` |
| `grid_shadow` | `grid_shadow.dart` | **GridEngine running beside the live path, drawing nothing.** Records `shadow_*` metrics so one field session gives both the baseline of the old path and the grid's answer on the same audio. **ANDROID ONLY, enforced in the constructor** — on iOS the OSF is not whitened, the tempo has no octave guard, the timestamp is the emit instant and the capture latency is never sent (spec 15.26, 17.7), so its numbers would read as the grid failing. Column does not exist yet: migration written, not applied |
| `atk_enabled` | `attack_detector.dart` | **The owner of spec 4.3's attack rule**, which until now nothing owned. Four clauses; companions `atk_floor` (0.25, clamp 0..1), `atk_median_mult` (1.6, clamp 1..5), `atk_decay_frac` (0.5, clamp 0.1..1). The floor is calibrated on the ANDROID OSF. Feeds `grid_shadow` only — nothing else reads it yet |
| `se_startup_band` | `visualizer_effects.dart` (`_startupBandEnabled`) | **§4.2-b ported to the live path.** Before the lock nothing damps the colour — the phase guard, the colour fold and the downbeat anchor all test `== locked` — so the start-up runs at one colour per fired beat and three dampers engage at once the instant the clock locks. This raises the pre-lock stride into the same `se_stride_band_min_ms` = 560 ms band the settled state uses. Only ever RAISES, and does nothing at `bpm <= 0`, so the first frames are unchanged by construction; `if (!_startupBandEnabled \|\| locked) return current;` means it cannot execute while locked. Measured on the GridEngine golden trace (click 120 BPM, eight sub-frame offsets): ATTACK:grid rate 1.98–2.21× → **1.19–1.38×**, shortest start-up interval 0.334 → 0.490 s — **that is the sibling implementation, not this one; the live port has no field measurement.** Bites only above ~107 BPM, which was 20/28 drifting and 22/29 searching windows on 1.6.2+61. **Documented 2026-09-19; it had been an undocumented dark launch since it shipped.** Not the primary experiment: it is the same class of lever as `se_weak_stride`, which raised the stride in this exact regime and did not move drifting (1.39 → 1.43), and it thins a random phase distribution rather than replacing it — drifting `sphase` b3+b4 stays ~25 %. Revert: `se_startup_band = null` |
| `bc_confirm_window_frac` | `beat_clock.dart` (`_confirmWindowFrac`, 0 = off) | **Re-measured 2026-10-01 (eval, 27 tracks, with calm + `bl_op_warm`): 78.31 → 81.21 at 0.25 (0.12: 80.46); `d3_124_contrast` 60.9 → 82.3 (the clock sat in `searching` for 90 s: a native beat one frame before each crossing confirmed, the crossing itself missed, the leaky counter went +1/−1 forever), ballad +20, `x2_104_eighths` +10, `t5_128_break100` −2.2. Device (SM-G780G, 12 tracks, quiet speaker): `searching` share on ramps/breaks 50–63 % → 5–8 %.** **The confirmation window. Fixes the branch that the replay proved dead.** `beat_clock.dart` confirms a phase crossing with `nativeIsBeat \|\| onsetStrength > confirmThresh`, and both sides of that test are single frames: `phaseCrossed` is true for exactly one ~21 ms frame per beat, and `gatedOsf` is a near-binary impulse that exceeds 0.28 on only 3.5–7.3 % of frames. They have to coincide to the frame or the onset branch cannot fire at all. Measured offline by replaying four native golden traces through the real `AudioAnalyzer` (`tools/replay_clock.dart`): `b3_124_house` gives **`confirmsByOnset` = 0** against `confirmsByNative` = 162, and `b1_128_openhat` locks **0.0 %** of its frames. At `0.25` (a quarter beat, both sides of the crossing, with a late onset retroactively converting the miss the crossing just recorded): b1 **0.0 → 98.2 %** locked, b3 81.2 → 98.3 %, a3 78.6 → 95.9 %, c1 searching **84.8 → 2.9 %**. At `0.12` the same four give 88.1 / 97.9 / 95.9 % and c1 searching 2.9 %. This is the freeze in [Freezes are the lock gate]: `searching` removes `ColorMetronome` (97 % of swaps), grid commit, colour fold, the downbeat anchor, the stride floor and the chain's liveness floor, leaving only the textural path and the 7 s watchdog. **Not the same lever as `bc_kick_weight_prelock`** (L1), which was ported in and measured on the same four traces at 0 / 0.45 / 0.80 and gave byte-identical state shares — it moves which onset wins the phase, not whether the crossing gets confirmed. A/B: locked share up, `searching` share down, `sgap_ms_p50` away from `se_watchdog_max_hold_ms`, `swaps.uc` up against `swaps.wd`. Guard against a false lock: the counters stay leaky, so uncorrelated impulses at the same 4 % duty still lose to the misses (test in `beat_clock_test.dart`). Clamp [0.02, 0.35]. Revert: `bc_confirm_window_frac = 0` (or remove the key) **Still dark after the 2026-09-22 device run: it was not needed on the phone.** The offline numbers above came from replaying traces captured on an older build; on the 1.6.3+69 golden run the base arm already reads a3 98.2 %, b1 71.9 %, b3 100 %, c1 100 %, c2 98.8 % on the true beat with locked >= 95.6 % on every music signal, so `confirmsByOnset` = 0 is not costing the device a lock and there is nothing left for this window to recover. Keep it compiled in with its tests; re-measure before enabling, and only if a field session shows a real `searching` share. |
| `nat_salience_lock` | `beat_clock.dart` (`_salienceLock`, `_salienceMin`) + `AudioReactivePlugin.kt` (`nativeSalience`, published every frame) | **BeatClock may not enter `locked` on material with no beat in it.** The native tempo bank now publishes its winner against the MEAN of all 29 resonators; `nativeTempoConf` cannot express this because it normalises against the ACTIVE resonators only, so a bank in which every lag scores the same still reports a confident winner. BeatClock smooths the ratio (~1 s EMA) and requires `>= nat_salience_min` to promote drifting→locked, demoting at 0.4 below it. Absent key ⇒ gate never fires, so old builds are unaffected by construction. **Why:** replayed offline, 90 s of pink noise reaches **97.8 % locked and fires 146 colour swaps**, 144 of them ColorMetronome. Neither native confidence (0 % of frames above 0.45) nor onset confirmation stops it — pink noise produces onsets at every lag, so a grid of ANY tempo gets confirmed. Measured salience medians: pink **1.11**, speech **1.84**, open-hat loop **2.69**, house **4.13**, plain kick **10.2–21.2**. **Measured on the device** (golden run, 1.6.3+69, replayed offline): pink **97.8 → 0.0 % locked, 121 → 0** cm/cmp swaps; speech 96.7 → 34.4 %, 76 → 26; every music signal **byte-identical** — a3 95.6, b1 97.8, b3 97.8, c1 97.8, c2 96.7 locked, same swap counts, same 1/2/3/4-beat gap histogram. Device salience medians run higher than the replica predicted (house 19.9 vs 4.13, plain kick 16.4, pink 1.17), so the margin under music is wider than designed. **The criterion is not fully met and cannot be, with this quantity alone:** speech at 1.84 and an open-hat loop at 2.69 overlap. Raising to 2.8 gives speech 17.8 % but costs b1 78.9 %; at 3.2 speech reaches 5.6 % and b1 collapses to 36.7 %. 2.3 is the knee — it removes the pink-noise lock outright at zero cost to music and halves speech. A/B: `locked` share unchanged on music, `swaps.cm` during PA/crowd-noise passages down, watchdog share up in those same windows (expected — a held colour is the correct answer there). Tests in `beat_clock_test.dart`. Revert: `nat_salience_lock = 0` (or tune `nat_salience_min`, clamp [1.0, 6.0]) |
| `se_uc_locked_only` | `visualizer_effects.dart` (`_ucLockedOnly`) | **REVERTED TO 0 ON 2026-09-19 AFTER ONE FIELD SESSION — it works, it was aimed at the wrong half. Do not re-enable it thinking it was untested.** Session `d09df513` (1.6.3+66, 29 s, `venue_cal` profile *moderate*, noise 0.0535 against the 0.0143 *quiet* of the baseline sessions) **never locked**: `bpmConfidence` climbed 0.563 → 0.677 → 0.776 without crossing. With the flag on, the watchdog was then the ONLY colour producer for the whole session — `swaps` per 10 s window went `{wk 1, wd 2, tx 1}` then `{wd 2}` then `{wd 2}`, and `session_end.sgap_ms_p50` = **4500**, exactly `se_watchdog_max_hold_ms`. One colour every 4.5 s with nothing between it, because `se_pulse_gain` = 0 makes the substituted pulses invisible. Owner verdict: the screen stood still. **The diagnosis this flag was built on had the wrong half of the defect:** pre-lock RATE was never broken — 51.6/min against the locked 44.2/min — the PHASE was, 24.9 % mid-beat against 2.0 %. The flag removed the healthy half. It also assumed locks land at 3–13 s; when the lock never comes, it silences the entire session rather than a few seconds. Kept compiled-in with its tests as a dark lever; superseded by extending the mid-beat phase guard into drifting, which attacks the 24.9 % directly and leaves the rate alone. Original rationale and pre-registration follow, unchanged and still valid for what they measured. **The chain's COLOUR waits for the lock the metronome already waits for.** Two gates in one file answer different questions with one variable name: `UnifiedBeatChain.step` is handed `locked: state != searching`, which inside the chain means "not the textural path's frame" — a routing boundary, the same test `chainCanFire` uses — while `ColorMetronome.onTick` is handed `state == locked`, a question about trust. Drifting falls between them and the chain fires on every due beat there (`fireEveryBeatWhenLocked && locked`) with the metronome, the phase guard, the colour fold and the downbeat anchor all off. Measured on 1.6.2+61, four sessions of 2026-09-18 (`03f2af9a` / `1b81af0b` / `2a06c6ef` / `b88ff1eb`, 204 min locked): **most of the pre-lock window is drifting, not searching** — median 3.9 s against 1.3 s — and there `uc` is **79.3 % of commits at 51.6/min, ABOVE the locked 44.2/min**, with inter-swap cv **0.618 against 0.210** and **24.9 % of swaps in the middle half of the beat against 2.0 %**; searching's `sphase` is indistinguishable from uniform. So the start-up is not faster than the settled show, it is the same rate at a random phase. At 1, a FIRE whose clock is not locked falls into the withheld-colour branch that **already exists** — brightness pulses, palette holds — so no path and no producer is added. Not the same lever as `se_weak_stride`: that raised the stride, this removes the authority. **Pre-registered A/B — final form, fixed 2026-09-19 BEFORE the data exists.** Unit = a session start, ~8 on ordinary use, pooled; the verification session `1f19b6d4` does not count.

*Primary: `uc` + `ucm` commits **per session**, arm against the build-61 baseline.* The first wording — `swaps.uc`/min in `clock != locked` windows — was withdrawn on the verification session, which is the case it fails: `beat_sample` windows are 10 s and locks land at 3–13 s, so a session that locks in 5.3 s has **no window whose dominant `clock` is unlocked** and the denominator is undefined, not zero. Per-session totals have a denominator in every session whatever the lock time. Note it counts BOTH the start-up and the mid-track unlocked episodes (≈1 per 10.7 min on 1.6.2+61), which is correct — the flag silences `uc` in every unlocked state, not only at the start.

Build-61 baseline, `uc`+`ucm` per session — **median 55, range 14–107** (03f2af9a 56 / 67.7 min / lock 13.5 s; 1b81af0b 55 / 63.4 / 11.3; 2a06c6ef 14 / 38.7 / 3.2; 93eb49f7 22 / 11.0 / 6.0; b88ff1eb 107 / 34.1 / 10.1). Sessions with 0 locked windows excluded. Target on the arm: **0**. Verification session `1f19b6d4` (build 66, 1.7 min, lock 5.3 s) read **0**.

Report `lock_ms`, session duration AND lock regressions beside every session — a 3 s lock is not the same trial as a 13 s one, and the exposure is driven by those two covariates rather than by duration (2a06c6ef ran 38.7 min and read 14, because it locked in 3.2 s).

***The falsifier, fixed before the data.*** `uc`+`ucm` has a floor at 0 and the arm's target is 0, so a floor cannot be read as a win by its own value — a fast-locking session with no regressions would read near 0 unarmed too. Each armed session is therefore judged against what the build-61 baseline predicts **for its own lock time and regression count**:

| baseline session | lock | regressions | `uc`+`ucm` | of which in unlocked windows |
|---|---|---|---|---|
| 2a06c6ef | 3.2 s | 4 | 14 | 6 |
| 93eb49f7 | 6.0 s | 1 | 22 | 19 |
| b88ff1eb | 10.1 s | 4 | 107 | 94 |
| 1b81af0b | 11.3 s | 7 | 55 | 39 |
| 03f2af9a | 13.5 s | 4 | 56 | 47 |

| an armed session with | baseline predicts | a 0 therefore means |
|---|---|---|
| lock ≥ 10 s | ≥ 55 | **decisive** — the flag is doing the work |
| lock 6–10 s | ≥ 22 | informative |
| lock 3–6 s **and** ≥ 4 regressions | ≥ 14 | informative |
| lock < 6 s **and** ≤ 1 regression | **nothing — outside the baseline's support** | **uninformative; report as such, do not call it a win. The answer is more sessions, not a conclusion** |

Two limits of that table, stated now rather than discovered later. **No baseline session had 0 regressions**, so a 0-regression armed session has no comparator at all. And regressions run at ≈1 per 10.7 min on 1.6.2+61, so **a session under ~10 min will usually have none and will usually land in the bottom row** — if ordinary use produces only short sessions, ~8 starts yield ~8 uninformative zeros and the experiment has not run. The verification session `1f19b6d4` (lock 5.3 s, 0 regressions, read 0) is itself in the bottom row and is reported as uninformative, which is why it does not count.

*Descriptive only, decides nothing:* `wk`, `wd`, `tx` counts in the pre-lock period (`t <= lock_ms`), with the mixed-window caveat stated — at a 5 s lock that period is half of window 1.

*Guards — locked windows must not move.* Computed **twice**, with and without each session's window 1, and **both reported whatever they say**:

| guard | build-61 baseline (all windows) | same, window 1 excluded |
|---|---|---|
| cm+cmp share of locked commits | 98.31 – 99.56 % | 98.31 – 99.56 % |
| mid-beat `sphase` b3+b4 | 0.85 – 3.12 % | 0.85 – 3.12 % |
| `swap_interval_cv` | 0.178 – 0.237 | 0.176 – 0.237 |

The two columns are nearly identical because in **four of the five** baseline sessions window 1 is not a locked window at all, so excluding it removes nothing; in the fifth (2a06c6ef, lock 3.2 s) it moves cm+cmp 99.26 → 99.43. Those sessions ran 11–68 min, so their window 1 is diluted to nothing either way. On a short session it is not: `1f19b6d4` reads 96.63 % → **100.00 %** and mid-beat 3.37 % → **1.20 %**. **The exclusion is therefore a no-op on the baseline and a real correction on short arm sessions — it is the honest comparison, not a thumb on the scale.** Reading rule fixed now: if excluding window 1 brings both inside the build-61 range ⇒ start-up dilution, resolved. If either stays outside with window 1 excluded ⇒ **that is the headline whatever the primary did**, because it contradicts the byte-identity unit test. Do not choose between the two figures afterwards.

Kill it if any `freeze` finding appears during music, if `swaps.wd` in unlocked windows exceeds the 13.3/min ceiling (something other than the watchdog would be filling the gap), or if a guard stays out of range with window 1 excluded. Parses its own `se_` prefix so `remote_cfg.n` cannot show that it arrived — logged explicitly as `ucl`. Needs the next APK. Revert: `se_uc_locked_only = 0` or `null` |
| `se_pg_drifting` | `visualizer_effects.dart` (`_pgDriftingEnabled`, pure `pgGuardScope`) | **The mid-beat phase guard judges a DRIFTING grid too. The successor to `se_uc_locked_only`, aimed at the half that is actually broken.** Measured on 1.6.2+61 (2026-09-18, 204 min locked): the unlocked cadence runs at **51.6 commits/min against the locked 44.2** — the start-up is *not* faster than the settled show — while **24.9 % of drifting swaps land in the middle half of the beat against 2.0 % locked**. Every damper that would fix that is locked-only (this guard, `se_fold_locked_only`, the downbeat anchor), so before the lock there is nothing at all between a chain FIRE and a colour swap. At 1, a mid-beat FIRE while drifting parks its colour for the next grid edge instead of committing off-beat. **It moves the colour, it does not remove it** — the park always commits, at the edge or at the bounded expiry, and the brightness still pulses where it was parked. That is the structural difference from `se_uc_locked_only`, which took the colour away and left the screen standing still. **NEVER searching, at any setting**, enforced in `pgGuardScope` and asserted in tests: share landing in the on-grid buckets b6+b7, chance = 25 % — locked 65.5 %, drifting 49.4 % (clearly above chance), searching 29.3 % (indistinguishable from uniform, n = 75). Withholding on a searching phase is withholding on noise, which is how the previous flag went dead. **Expiry runs from the FIRST park, not the last** — a mid-beat run re-arms the branch on every FIRE and refreshing the clock each time would push the never-freeze expiry out for as long as the run lasted; locked keeps the legacy refresh so the flag cannot move it. Bounded either way: 1.5 beats over the live 80–192 BPM range is 469–1125 ms, far under the 4500 ms watchdog. **Pre-registered:** *primary* `sphase` b3+b4 in `clock != locked` windows, baseline 24.9 % drifting / 22.7 % searching, target toward the locked 2.0 %, and **searching must not move**; *secondary* swaps/min unlocked must **not** fall materially (51.6 drifting / 15.5 searching) — a fall means the colour was moved out again in a new disguise and is a failure whatever the phase did; *secondary* `sgap_ms[0]` (<250 ms) and `[1]` (250–350 ms), since this adds one entry path to the known boundary double-swap — build-61 baseline **b0 = 0 of 8963 locked gaps, 0 of 206 drifting, 0 of 84 searching**, b1 = 12 locked (0.13 %) / 31 drifting, so any b0 at all is new. **Not `gap_p05`:** that field is built from `_visualGapsMs` and counts brightness pulses, so 97.6 % of locked windows already read under the 334 ms colour floor and it cannot answer this. *Guard:* locked windows unchanged — cm+cmp 98.31–99.56 %, `swap_interval_cv` 0.178–0.237, b3+b4 0.85–3.12 %. **Sessions that never lock are first-class data and are reported separately every time** (d09df513, 29 s, conf 0.563 → 0.776 without crossing — the case the previous flag killed and the case this one must serve). Logged as `pgd`; `se_` parses its own prefix so `remote_cfg.n` cannot show it arrived. Needs the next APK. Revert: `se_pg_drifting = 0` or `null` |
| `cm_drifting` | `visualizer_effects.dart` (`_cmDrifting`, reuses `pgGuardScope`) | **The colour metronome owns the cadence while DRIFTING too — one start-up phase instead of two.** Owner report 2026-09-24: the start looks like two different phases that "check how it works" before the lock. Session e580b5e4 (1.6.6+73): searching 0–5.8 s (watchdog), drifting 5.8–14.9 s with the raw chain at every due beat (`uc` bursts of 3 swaps/s at 187 BPM, cv 1.02), then locked metronome at cv 0.04–0.18. At 1 the metronome runs from the first drifting tick, so the lock changes nothing visible. **Never searching** (same scope function as the phase guard). Unlike `se_uc_locked_only` it replaces the colour instead of removing it; the metronome's own `minConf` 0.5 still applies, so a never-locking session (d09df513, conf 0.56–0.78) gets the metronome instead of a dead screen. Not touched: time to first drifting (~6 s = `bpmConfidence` gate, see cold-start memo). **Expect:** drifting windows `uc` share → ~0, `swap_interval_cv` in drifting → locked level (~0.2), `swap_burst` events before lock → 0, first-swap time unchanged. **Guard:** never-lock sessions must still swap (sgap_ms_p50 ≪ 4500). Live on the **1.6.7 row** from 2026-09-24. Logged as `cmd`. Revert: `cm_drifting = 0` |
| `cm_bar_lock` (+ `bl_slow_bpm`, `bl_fast_bpm`, `bl_hold_ms`, `bl_phase_gain`, `bl_freq_gain`) | `bar_cadence.dart`, `visualizer_effects.dart` | **One rule for when the colour changes, replacing metronome tick + chain colour + phase-guard park.** Grid-phase flywheel, stride {1,2} by smoothed tempo (120/140 dead band, 8 s hold, snap on > 8 % tempo change), bar-aligned at (re)start only. Offline 32 music traces: one gap class ≥ 92.4 % everywhere, 3+-beat gaps 0 %. **Expect:** locked `sgap` one bucket ≥ 90 %, `swap_interval_cv` < 0.1, `sphase` b3+b4 ≤ 2 %, wd share not up. **Guard:** never-lock / noise sessions still swap. Live on the **1.6.7 row** from 2026-09-24 together with `cm_drifting`. Logged `bll`, path `bl`. Old paths stay compiled as the fallback; delete them once the field confirms. **Field +74 (cdcd0f32):** cadence met (one class 89 %, 3+ beats 0 %, cv 0.07) but swaps 0.1–0.3 beat late (b3+b4 17 %); fixed in +75 (frame-dated crossing + frequency term). **+76: `bl_kick_gain` 0.15** — phase from the heard kick when the kick phases have one clear peak, grid otherwise; offline grid-wrong traces 8–81 → 86–95 % on-beat, house unchanged. Revert `bl_kick_gain = 0`. Revert: `cm_bar_lock = 0` |
| `bl_coast_ms`, `bl_acq_beats` (+`bl_acq_phase_gain`, `bl_acq_tempo_alpha`), `bl_jump_pct` (+`bl_jump_beats`), `bl_stride_per_song` (+`bl_stride_split`) | `bar_cadence.dart` | **Transition handling for BarCadence, all dark (NULL on every row).** Coast through `searching`/gaps on the last tempo; fast gear after re-seed or two consistent >0.25-beat errors; >3 %/3-beat tempo jump re-seeds; stride fixed per song. Offline t1–t5 (`gen_signals` + `analyze_probe --truth`): t3 128→148 settle 10.7 → 2.1 s (split 132), t5 break→100 15.5 → 7.7 s, t4 same-grid break 1.6 → 5.3 s (coast holds the true phase, the grid then re-locks on the "and"). Regressions: a3.sal3/sim0 cv +0.05, b1 at split 128 −5 pts, n3_speech −12 pts. Grid itself ends ~0.5 beat off on t1/t4/t5 in both arms — the real limit. Logged `blc`/`bla`/`blj`/`blsp`. Revert: NULL |
| `bc_antiphase` (+`bc_antiphase_ratio`), `bc_same_tempo_prior`, `bl_jump_min_conf` | `antiphase_guard.dart`, `beat_clock.dart`, `bar_cadence.dart` | **Anti-phase test at BarCadence's input + same-tempo relock + jump gate, all dark.** The grid lands ~0.5 beat off after 3 of 5 golden transitions; onset (not level) of bands 0+1 at beat vs "and" over 8 beats, 6/8 agreeing, ratio 1.3, tie → coasted phase only after a real coast. t5 break→100: never → 17.6 s on the true beat. coast / +antiphase / +prior: zero change on all 45 golden traces incl. n3_speech and noise. Prior not reachable offline (no trace hits `searching`) — unit-tested. **Field 2def916a:** prior re-locked Watercolour (174) onto the previous song's 93.2 after a pause and held it 2.8 min → `bc_same_tempo_prior` NULL on 1.6.7 since 2026-09-26. Logged `bcap`/`bcsp`. Revert: NULL |
| `bl_src_consistency` (+`bl_src_tol`) | `bar_cadence.dart`, `visualizer_effects.dart` | **Ignore the PLL phase while its tempo disagrees with the arbiter (not an octave), dark.** Offline t1 never → 1.5 s, t2 settled 8.8 → 2.1 s, t4 6.9 → 1.9 s; regressions c2_174 −3 pts, b1 −1, n3_speech.dev0 −1 — does NOT meet "no regression". `src_mismatch` counted in the field regardless of the flag: enable only if that count shows the 3:2 lock is common. Logged `blsc`. Revert: NULL |
| `bl_onset_phase` (+`bl_onset_conf_min`, `bl_onset_mem_beats`) | `onset_phase_tracker.dart`, `visualizer_effects.dart` | **BarCadence phase from a bands-0+1 onset histogram at the arbiter tempo; PLL phase unused, dark.** The PLL runs at the bank's tempo (field nbpm/avg_bpm ≈ 1 in 4–16 % of windows), phase sd 0.25–0.29 beat at true beats when wrong. Offline: t1 never → 1.8 s, t4 6.9 → 1.8 s, t5 17.6 → 9.1 s (6.8 with bex 5000/5); a3.sal3/sim0 on-beat 7–18 → 97 %; house −5 pts, c2_174 cadence −3/−4; n2/n3/noise unchanged. **+78:** falls back to the +77 PLL path below the gate (hysteresis 4 / 3.5, 2 beats), gate default 4; offline on-target (−85 ± 60 ms) 72.1 → 99.2 % mean, worst 0 → 91.9 %; shadow `op_*` logged always. Logged `blop`. Revert: NULL |
| `bex_oct_release` (+`bex_oct_beats`), `pulse_cap` | `octave_release.dart`, `tempo_dwell.dart`, `audio_analyzer.dart`, `visualizer_effects.dart` | **Release a held octave-wrong tempo; no brightness pulses under BarCadence.** d5b04e8a: dwell held 205.7 for a minute, BEX proposed and held 2× for six. Offline x1/x2 back to the true tempo 24/26 → 7/9 s; x3 (BEX and IOI both 2×) unchanged. pulse_cap: events/beat mean 1.41 → 0.75, max 2.01 → 1.03. No change on 45 traces / n2 / n3 / t1–t5. Logged `bxor`, `plc`, event `bex_oct_release`. Revert: NULL |
| `pll_tempo_inject` | `AudioReactivePlugin.kt/.swift`, `audio_reactive_bridge.dart`, `visualizer_screen.dart` | **Native PLL period follows the Dart-published tempo, dark.** native_sim: PLL phase sd at true beats 0.17–0.34 → ≤ 0.045, but mean phase lands off-beat on b1/b2/b3/t1/t2/t4/x2 (+0.3…0.5 beat); on-target mean 36 → 61 %, worst still 0 %, x1 100 → 0 %. Fixes tempo, not phase — not to be enabled alone. Telemetry `pbpm`, `pll_sd` always. Logged `pti`. Revert: NULL |
| `sl_jump` (+`sl_hold_bars`) | `section_level.dart`, `visualizer_effects.dart`, `visualizer_screen.dart` (sync byte 99) | **Colour-jump size from section intensity — telemetry only since +86.** +82: only A and B, large = cut, small/medium = OKLab blend; field 63f72239: the blend looked "blocky" → every swap is a clean cut on every path, the flag no longer changes the picture. Timing untouched. Offline d1/d2/d3 follow the parts (drop → large ≤ 1 bar via bass return, calm → small ≤ 5 s); field_0926 1.1 size changes/min, 0 in stable stretches. Telemetry `sl_*` always. Logged `slj`. Revert: NULL |
| `sl_stride`, `sl_stride_l` | — (dead) | **RETIRED 2026-09-27 (+89).** The two-state target gap (`target_gap.dart`) is deleted; `evidence_gate` replaces it. The keys are parsed but wire to nothing — set both NULL. Why it was killed: it entered on 8 bars of a SMOOTHED presence plus a below-the-median intensity test, ~30 s to react on a 20 s breakdown, and 1.3–1.6 visible rate changes/min against a target of 0.5 |
| `fast_start` | `visualizer_effects.dart` (`_fastStartFrame`), `audio_analyzer.dart` (`dartBeatPhase`) | **One start: colour A until the Dart IOI tempo, then BarCadence on it, the same flywheel under the grid after lock, dark.** Offline music traces: first regular swap median 2.7 → 1.1 s, max 7.2 → 4.1 s; nothing on screen before it. **Expect:** `fs` path in the first seconds only, no `wd`/`wk` at start, `bl_regular` sooner; watch the first 10 s by eye. **Guard:** silence start still swaps at 5 s. Logged `fst`. Revert: NULL |
| `nb_v2` (+`nb_v2_kick_mix`) | `AudioReactivePlugin.kt` (Android only) | **Native resonator bank v2, dark.** 2-BPM candidates, fractional 1/2/3-period comb, 0.98 memory, winner hysteresis 1.25, kick band in the input. Offline golden: bank on the true tempo 48 → 100 %, 3:2/4:3 23 → 0 %; published tempo 91 → 98 %; PLL phase sd 0.17–0.34 → 0.02–0.06 but still ±0.3 off-beat on some → on-target 35 → 40 %. **Expect:** `bk_r1`+`bk_r2`+`bk_rh` up, `bk_r32` → ~0, `nbpm` ≈ `avg_bpm`. **Guard:** no confident tempo on speech/noise, `pll_sd` down. Logged `nb2`/`nbk`. Revert: NULL |
| `pll_kick_phase` | `AudioReactivePlugin.kt` (Android, needs `nb_v2`) | **Native PLL on the kick-mixed signal, dark.** Phase correction, post-break snap, onset beat and the adaptive threshold on the bank input. Offline golden full chain: on target 40 → 68 % (b2 0 → 100, b3 0 → 96, x3 0 → 67; x1/x2 −9/−17 pts). **Expect:** `sphase` concentrated, `pll_sd` down, `goff` closer to the lead. **Guard:** speech/noise unchanged, no `swap_drought`. Logged `pkp`. Revert: NULL |
| `bl_steady_gain` (+`bl_steady_phase_gain`) | `bar_cadence.dart` | **Heavier flywheel in a steady song, dark.** 8 bars ±1 % tempo → phase gain 0.15 → 0.04. Golden: sd vs true beat 48 → 45 ms, on target 69 → 74 %; x3 81 → 65 %. **Expect:** `sphase` narrower, owner's "early / late" less. Logged `bsg`. Revert: NULL |
| `brt_env` | `visualizer_screen.dart`, `brightness_env.dart`, `beat_presence.dart` | **Brightness = section intensity + beat presence, slow envelope, dark.** 0.65–1.0 of the ceiling, up 0.4 s, down 4 s. **Expect:** `brt_10`–`brt_90` spread up, dims in breakdowns (`bp_50` low). Logged `bre`. Revert: NULL |
| `bank_veto` (+`bank_veto_min_conf`, `bank_veto_stable_ms`) | `bank_veto.dart`, `audio_analyzer.dart` | **v2 bank overrules a harmonic-wrong published tempo, dark, needs nb_v2.** Bank steady ±1.5 % for 8 s and published/bank ∈ {2, ½, 3:2, 2:3, 4:3, 3:4}. 63f72239: bank 128 vs published 191.8 for 80 s. **Expect:** `bk_r1` up, `bk_r32`/`bk_r43` → ~0, fewer `bpm_jump`. **Guard:** `bank_veto` events rare in steady songs. Logged `bkv`. Revert: NULL |
| `bank_veto_oct` (needs `bank_veto` + `nb_v2`) | `bank_veto.dart` | **Octave-only bank veto (issue-19), dark.** Accepted ratios ×2 / ½ only. Paired replay vs live + bl_slow/fast 100/110: devP real tempo ±4 % 42.8 → 56.2, c1 75.8 → 79.4, crl 46.5 → 49.6; every full-veto loser back at base; corpus 63.24 → 64.30, no track < −2. Phone cells < −2: entertainer near_b −9.6 and mus_jump quiet −2.1 (phase lottery, tempo equal or better), drop_halftime c1 −3.3 (bank at ½ of 140). **Expect:** `bk_r1` up on piano / ballad, `bank_veto` events only on octaves (the event logs the bpm AFTER the veto — read the ratio from `bk_r2`/`bk_rh` vs `bk_r32`/`bk_r43` in `beat_sample` around it). Logged `bkvo`. Revert: 0 |
| `bank_veto_down` (needs `bank_veto` + `nb_v2`) | `bank_veto.dart` | **Down-only octave veto (issue-19), dark.** ×2 only: the bank may pull the published tempo down an octave, never up. base_n (66 fresh loud-room phone traces): `bank_veto_oct` lost strum far −22.7, songwriter far −14.2 / crowd −10.0 (bank on ×2 of a right tempo); down-only 0 cells < −2, real tempo 44.3 → 48.4 %; other five phone sets = oct; corpus 64.28, no track < −2. Independent of `bank_veto_oct` (never the full ratio set). **Expect:** as `bank_veto_oct`, no veto that raises the bpm. **Guard:** a veto on a halftime drop (published ≈ 140, bank ≈ 70) is a LOSS, not a pull-down win (drop_halftime c1 −3.3). Logged `bkvd`. Revert: 0 |
| `bp_tempo_hold` (+`bp_hold_low`, `bp_hold_bars`) | `bp_tempo_hold.dart`, `audio_analyzer.dart` | **No new tempo while the drums are out, dark.** Replay 2def916a 67 → 83 % right (OMT 79.9 → 123), 63f72239 71 → 68 %, t5 readapt +5 s. **Expect:** fewer `bpm_jump` in breakdowns. **Guard:** readapt after a break into a new song. Logged `bph`. Revert: NULL |
| `bl_heard` (+`bl_heard_beats` 2.0, `bl_heard_dim` 0.7) | `heard_gate.dart`, `visualizer_effects.dart` | **No heard onset, no swap — dark.** A BarCadence swap needs an onset within the last 2 beats; an onset after a gap swaps at once (any clock state) and snaps the grid; textural swaps only if heard lately; watchdog only on a heard onset (silent room: nothing). **Replay:** chord / silence traces: swaps deep in the silence → 0, 22/23 chords swapped (from 5–8/23); steady kick and a real-drums field excerpt unchanged. **Expect:** gap swaps 0, `blocks.hd` 1–3 % in bars with a beat. Logged `bhd`, `blocks.hd`, `hear.hit`. Revert: 0 |
| `tc_period` (+`tc_period_min_clar` 0.5, `tc_fast_ms` 1000, `tc_fast_clar` 0.5 — 0.6 first, lowered 2026-09-29: run 2 Modjo 13 → 10 s, run 2 Highway 15 → 13 s, field 63f 22 → 20 wrong windows, nothing lower; 0.45 cost run 1 Believer 98 → 89; needs `tc_consensus` = 1) | `pulse_periodicity.dart`, `tempo_consensus.dart`, `audio_analyzer.dart` | **The OSF pulse periodicity votes, and a clear one confirms in 1 s — dark.** Best autocorrelation lag of the native OSF over 4 s (folded 90–180 BPM) is a fourth voter from clarity 0.5; a pair it backs at clarity ≥ 0.6 is confirmed after 1 s, latched while the pair lasts. **Replay vs `tc_consensus` alone vs base (±4 % of truth):** run 2 Modjo 87 → 96 → 99, run 2 D.R.E. 86 → 87 → 89, t2 56 → 56 → 100, t5 98 → 98 → 100, s2 71 → 90 → 100, x1 39 → 45 → 54, nothing under base. **Time to the right tempo (then 5 s stable):** run 1 Modjo 26 → 10 → 6 s, run 2 Modjo 37 → 19 → 13 s, Fisher 5 / 9 → 4 / 5 s, s2 23 → 13 → 6 s, t4 / t5 8 → 6 s. Field local-mode wrong windows (no truth): 2def 11 → 10, 63f 17 → 22, c32 15 → 30. At clarity 0.3 run 1 Believer lost 1 point (bank + periodicity on ¾). **Expect:** faster re-entry after a track change. Revert: 0 |
| `tc_consensus` (+`tc_tol` 0.04, `tc_agree_ms` 4000) | `tempo_consensus.dart`, `audio_analyzer.dart` | **Two agreeing detectors outvote the published tempo — dark.** Voters: native bank, Dart IOI (not railed), BEX only while stable. Pair ±4 % for 4 s ≠ published ⇒ publish the pair (not on an alias of a BEX stable in the last 2 s). **Replay, published within ±4 % of the true BPM (1 s steps):** Modjo 78 → 99 / 87 → 96, D.R.E. 87 → 93 / 86 → 87, s2 71 → 90, x1 39 → 45; every other test-day track and golden unchanged. Field (no truth): 63f Levels at 120 s 192 → 129 (bank said 128); local-mode wrong windows 63f 17 → 24, c32 15 → 27 (flips 88 ↔ 146 where bank and IOI move together; 8 s window: 22 / 20 but Modjo 96 / 94). Run A (469b656d) not replayed yet — no trace. **Expect:** `avg_bpm` within 4 % of bank + IOI when they agree; fewer 3:2 / ×1.5 holds. Revert: 0 |
| `bl_dh_rate` (+`bl_dh_rate_hi` 0.45, `_lo` 0.30, `_lo2` 0.15, `_hold_ms` 24000, `_up_ms` 4000, `_cap_ms` 3500, `bl_dh_ev` 0.30, `bl_dh_ev3` 0.45, `bl_dh_ev2` 0.60, `bl_dh_release_ms` 8000) | `density_heard.dart`, `bar_cadence.dart`, `visualizer_effects.dart` | **Calmer colour where no beat is heard — dark (v3, work/issue-18.md; replaces `bl_density_heard`).** A rate level tempo / half / bar / twoBars from pulse clarity enters BarCadence via `sectionStrideOverride` (precedence evidence_gate ?? sl_dyn DROP ?? density); gap capped at 4 s at the anchor tempo, never a hold. PulseState calm stands aside while on. **Phone replay, 13 + 13 full real tracks, off → on:** no_pulse swaps/min 70 → 44 and 76 → 48, pattern changes 12 → 7/min, EDM unchanged, no new hold. Corpus gate: pending; no device A/B yet. **Expect:** swaps/min down in drumless / quiet parts, unchanged on clear drum music; `dh` levels spread over 1/2/4/8 on calm material, mostly 1 on drums. **Guard:** no freeze (wd/txm stay), pulse swaps/min ≥ ~0.77 × off on drumless-heavy sets is by design. Logged `bdhr`, `dh`, `clar_10/50/90`. Revert: `bl_dh_rate` = 0 |
| `bl_snap_hold_freq` | `bar_cadence.dart` | **A snap moves the phase, not the period — dark (work/issue-16.md).** On `snapNextObservation()` (selector entry, `bl_heard` hit, calm exit, evidence gate) the observation is taken at gain 1 but `_periodAdjMs` is not updated; before, the update was scaled ×(1/0.15)² ≈ 44 while the steady gain was in. Also skips the plain `freqGain·e` update at steady weight 0 (≈ 1 ms per 200 ms snap). Eval replay (78 traces, live 1.6.7): edm_detection period adjust 6.27 → 23.66 ms on one snap; 89 snaps moved the period ≥ 1 % on 33 tracks. Prototype: total 63.28 → 63.65, no track −2 (worst x2 −1.70), band_drums_inout +9.8, edm_detection +4.0; closed loop (+1 % period, +200 ms snap) worst error 142 → 13 ms. Loop gains unchanged. **Expect:** fewer long phase slides after a source change, `sphase` narrower. Logged `bshf`. Revert: 0 |
| `net_wifi_locks_enabled` | `network_lock_service.dart`, `MainActivity.kt` | **Wi-Fi locks during a group show — dark, PENDING A/B arm (work/issue-23.md).** LOW_LATENCY + HIGH_PERF locks for a show only (not Home), dropped while paused; before, WAKE_LOCK was missing so no lock was ever held. **Expect:** the phone-to-phone click spread (`tools/sync_clicks.py` p50/p95/max) drops if DTIM buffering delays ticks, on UDP mostly; NAN message paths may not move. Cost: higher radio draw while a show runs, not yet measured. Not field-tested. Revert: 0 |
| `sync_tel_enabled`, `sync_click_enabled` | `sync_telemetry.dart`, `beat_click_service.dart` | **Measurement flags, not arms (work/issue-23.md).** They change no visuals; they produce `sync_ctx` / `sync_sum` / `grid_diag` fields and a debug tone on every grid beat (audible). Switch on for the click test only. Revert: 0 |
| `bl_pr` (+`bl_pr_ratio` 1.3, `bl_pr_hold_beats` 4) | `phase_resolver.dart`, `visualizer_effects.dart`, `bar_cadence.dart` | **Which side of the beat an nb / osf leader sits on — dark (work/issue-17.md).** On phone audio `nb` / `osf` lead and put their beat on the "and" 50 % (device matrix) / 68 % (devreal_P) of tempo-correct frames. A whitened sum of rises in bands 1–4 (sub band and hats left out) folded at the published tempo is within ±⅛ beat of the reference on 80 % / 85 % (−7 / −2 ms). It picks k ∈ {0, ½} for the leader: flip after `bl_pr_hold_beats` with histogram ratio ≥ `bl_pr_ratio`, peak/mean ≥ 1.4 and ≥ 5 of the last 8 beats voting; a new leader or tempo > 3 % off resets k; `bass` / `b01` untouched. A flip snaps phase-only (`snapNextObservation(phaseOnly: true)`), never the period integral, independent of `bl_snap_hold_freq`. **Prototype (with `bl_snap_hold_freq`=1):** offline 63.65 → 63.78, no track −2; phone in⅛ 0.260 → 0.277 (matrix), 0.306 → 0.399 (devreal_P); collect1 synth unchanged (bass leads); random onsets 0 flips. **Expect:** `swap_in_eighth_share` up where nb / osf lead; no change where bass leads. No T1 move on the device = revert, not retune. Logged `bpr`. Revert: `bl_pr` = 0 |
| `bl_phase_live` (+`bl_pl_conf_min` 3, `bl_pl_pll_conf` 0.3, `bl_pl_pll_tol` 0.03, `bl_pl_bias_bass_ms` 13, `bl_pl_bias_b01_ms` / `_osf_ms` / `_nb_ms` 0) | `phase_source_selector.dart`, `visualizer_effects.dart` | **BarCadence stops following a frozen PLL — dark.** +94 field: native conf ≈ 0.10 all session, the PLL blends at 0.002 toward a stale tempo, and it drove 99.7 % of swaps. With the flag the first confident onset tracker leads (bass > b01 > osf > nb; `nb` only while native conf ≤ 0.45, above it native isBeat carries PLL-wrap beats), else the PLL only while live, else a free flywheel. **Replay:** PLL share 99–100 % → 0–8 %; truth ±60 ms t1 34→100, t3 70→95, t4 97→99, t5 81→90, d2 57→100, d3 78→97, x2 77→98, x3 71→100, t2 41→53, d1 49→59, x1 57→60; field `hoffr50` → +2…+9 ms; swaps/beat unchanged; a3 unchanged. **Known risk:** `nb` peaks on the "and" on d1 / t4 when it leads (+196…+219 ms); on field material there is no truth to rule that out. **Expect:** `bl_ps` pll → ~0, `hoffr` narrower. Logged `bpl`, `bl_ps`, `hoffr*`. Revert: `bl_phase_live` = 0 |
| `bph_alias_release` | `bp_tempo_hold.dart` | **Drop a hold on a metrical alias of bank + IOI — dark, and NOT for the field.** d85b01ad held 89.8 against bank + IOI at ~132 (2:3). Release after 2 bars of bank + IOI agreeing ±5 % on 2 / ½ / 3:2 / 2:3 of the held tempo; forgets the value. **Replay:** field_63f wrong-tempo windows 12 → 18 (longest 30 → 70 s), c32 21 → 20, others unchanged; re-holding on the bank + IOI mean instead was worse (63f 30). Logged `bpha`, `bp_hold.alias`, `bph_release.ali`. Revert: 0 |
| `bl_stride_cap` (0/1, + `bl_stride_cap_bpm` 170) | `bar_cadence.dart` | **Every beat up to the cap, every second above — dark.** Replaces the 120 / 140 rule and its dead-band first pick (`band0`: 130–140 BPM on every second beat with the tempo right, 2b6e9cd5). Back to every beat only under cap − 8. **Floor:** at 178 BPM 15–35 % of flywheel gaps fall under the 334 ms safety floor (10–23 ms frames), which then drops those swaps; 0 % up to 172. **Replay at 178:** t3 0.79 → 0.99 swaps/beat, field ≥0.85 windows 67/52/66 → 90/64/80 %, but swaps in no-beat bars +11…+25 %. Logged `bscap`, `bl_sw` cap1 / cap2 / capband. Revert: 0 |
| `bph_v2` (+`bph_max_bars` 32, `bph_miss_bars` 4, `bph_stable_bars` 4; needs `bp_tempo_hold` = 1) | `bp_tempo_hold.dart`, `beat_presence.dart`, `audio_analyzer.dart` | **The hold must earn the tempo it protects, and cannot protect it forever — dark.** v1 takes the published tempo off the first bar whose presence clears 0.5 and republishes it for as long as the presence stays down; a9d89c8a / c0136f4a held **160, 174, 103, 171 and 188** (~15 % of the session, and c0136f4a holds 188 from t=1767 s to the end against music at ~125 — 3:2). v2 adds: **entry** needs the published tempo stable ±2 % for 4 closed bars AND ≥2 of {native bank, Dart IOI, BEX} on a ratio of 1 / 2 / ½ — **3:2 and 2:3 are excluded on purpose, they are the error being caught**; **ceiling** `bph_max_bars` 32 closed bars (~1 min at 128) and it releases whatever the presence says; **disagreement** `bph_miss_bars` 4 bars in a row where `BeatPresence.periodMs` is not a 1 / 2 / ½ harmonic of the held tempo, counted only on bars with ≥2 regular onsets (no evidence ⇒ hold). **Confidence is not a condition anywhere** — field `bankConf` is 0.10–0.15, so any gate on it would never open. A v2 release also FORGETS the value, so the analyzer's post-hold harmonic keeper falls through to the measured tempo; the ordinary presence-returns release keeps it, so the breakdown behaviour the goldens cover is untouched. **Expect:** held-wrong-tempo windows gone from `bpm_jump` / `avg_bpm` disagreement; `bph_release` events with `miss` > 0 in exactly the sessions above. **Guard:** the 2def916a One More Time breakdown must still hold 123 (a vocal break has <2 regular onsets per bar, so it cannot be a miss), and `t5_128_break100` / `d1_128_builddrop` return times must not grow. Logged `bph2`, events `bph_release` {cap, miss}. Revert: `bph_v2` = 0 |
| `evidence_gate` (+`eg_window_ms`, `eg_confirm_min`, `eg_fill_beats`, `eg_quiet_beats`, `eg_stride`, `eg_dim`, `eg_silence_ms`, `eg_cold_beats`, `eg_quiet_i`, `eg_return_onsets`, `eg_chain_tol`) | `evidence_gate.dart`, `beat_presence.dart`, `visualizer_effects.dart`, `visualizer_screen.dart` | **LISTENING decides the cadence, prediction only assists — dark.** Per predicted beat: was a REGULAR onset heard within ±70 ms? A hears (2 in the bar or 2 in a row) / B filling (≤8 beats) / C no beat (stride 8 bar-aligned, brightness ×0.7, tempo held) / D quiet — silence, or >32 beats AND the room under `eg_quiet_i` 0.4, so a LOUD beat-less build-up stays in C and keeps brightening (+91: `d1_128_builddrop` hole 18.5 → 3.8 s). Out of C/D on `eg_return_onsets` 3 onset gaps agreeing to 12 %, measured in the module off `BeatPresence.onsetEdge` so a NEW tempo never waits for the old grid (+91: `t5_128_break100` return 17 → 2.8 s), then a phase snap and one bar of grace. **A raw OSF edge does NOT work and this is why:** the edge rate is 81–224/min with or without drums, so 0.62–0.91 of beats "confirm" in every minute of 2def916a. `BeatPresence.regularEdge` is 0.58–0.66 with drums and 0.06–0.16 without — that is the signal used. **Replay (+91):** c32d49a6 swaps 3197 → 2242 (−30 %), A 0.39 / B 0.22 / C 0.38 / D 0.02, 59 C/D entries, into C +5.1 / +5.4 / +1.7 s; 2def916a −28 %, C 0.34; 245093c0 −40 %, C 0.48. **Replay (+89, for history):** swaps 2896 → 1941 (−33 %); A 0.43 / B 0.17 / C 0.33 / D 0.08; Still D.R.E. A 0.79 with 0 C/D entries, Watercolour drop minute A 0.94; C entered +7.7 s (Levels breakdown), +5.6 s (One More Time vocal), +3.4 s (Bohemian). Goldens: every steady-beat trace 0 % change; n3_speech C 0.83, n2_pink C 0.76. **Expect:** `eg_c`+`eg_d` ≈ 0.4 per set, swaps per window bimodal by state. **Guard:** `bl_regular` must not grow; a long hole is only a failure where `eg_a` is high; d1_128_builddrop holds 18.5 s by design. Needs `bp_tempo_hold` = 1. Logged `eg`, per-window `eg_a`/`eg_b`/`eg_c`/`eg_d`/`eg_cf`/`eg_n`, events `eg_state`. Delivered via `dsp_config.params` v2 — no migration. Revert: NULL |
| **G1 — lead floor: UNRESOLVED, and the evidence now argues for leaving it alone** | `afl_min_lead_ms` | **Do not read the floor as a solved part of G1.** Two named sessions want opposite signs and a single number only picks which one is broken. **`b9cb988c`** (1.6.3+65, 175 s, 115.8 BPM): `avg_thresh` **0.446 — the maximum of the entire 15-session fleet**, pinned near `bd_adaptive_ceiling` = 0.46; `goff` **−85.5**, also the fleet extreme; lead 38.1; phase 23.4 % before / 67.7 % after, the worst in the dataset. **`ce25d0f3`** (purged, reasoned from the `minLeadMs` doc): `goff` pinned at **−160 ms**, which is twice anything the live fleet reaches and far beyond what the threshold can explain — a genuine slow / soft-attack grid anchoring before the perceived beat, not an artefact. **Fleet measurement 2026-09-19, 15 sessions ≥15 locked windows:** r(`avg_thresh`, `goff`) = **−0.735** (the memorised −0.707 reproduces), `avg_thresh` spans 0.356–0.446 and `goff` spans −45.2 to −85.5, slope ≈ **−448 ms per unit threshold**. r(`goff`, lead) = 0.907 is **circular by construction** — `lead = target + emaGoff + lag` — and only confirms the loop tracks its input. **What G1 does to each.** With the window containing the lead, the fire commits unparked at `lead` ms before the grid beat, so the perceived error is `Δ − lag`, where Δ is the part of `goff` that is threshold artefact rather than real offset. b9cb988c's excess over the fleet goff mean (−55.3) is **≈30 ms**, and the threshold ceiling bounds the worst attainable excess at **≈35 ms**: so **G1 makes b9cb988c self-consistently late by ~20–35 ms — the same sign the owner complains about, but under the ~45 ms detection threshold, with ~15 ms of headroom.** `bd_adaptive_ceiling` = 0.46, not the lead floor, is what bounds this failure mode. For ce25d0f3 the loop asks for a lead of ≈−60 ms (firing *after* the grid beat) and G1 lands it ≈10 ms early — **correct, and only because the floor is negative**. **A floor at +20 would buy ~30 ms in b9cb988c and cost ~90 ms of earliness in ce25d0f3.** On this evidence the floor should stay at −80 and the b9cb988c class should be addressed at the detector threshold instead. Recorded as unresolved because the slope comes from 15 sessions and ce25d0f3 could only be reasoned, not replayed |
| **G1 package** — `se_pg_window_lead`, `se_pg_window_margin_ms`, `se_pg_lag_skip_parked`, `afl_min_lead_ms` | `visualizer_effects.dart` (pure `pgWindowProx`), `adaptive_fire_lead.dart` | **The commit window follows the LEAD instead of a fixed fraction of the beat — the root-cause fix for the bimodal phase.** The window is a *fraction*, the lead is *milliseconds*, so `window_ms = prox × 60000 / BPM` shrinks with tempo while the lead stays flat at 77.7–90.7 ms: **they coincide at exactly one tempo, `60000 × prox / lead` ≈ 106 BPM, and diverge everywhere else.** Locked median is 132.6, so **≈90 % of locked time runs with the lead aimed where the window will not accept it** — at 144 BPM the lead aims at phase 0.784 and the window opens at 0.850, **27.5 ms outside**. Every such FIRE is parked by construction (**75.3 % of locked commits are parked**) and released by whichever comes first: phase crossing 0.85 → **early, b6**, or the `isBeat` edge at phase ≈ 0 → **late, b0**. Two release triggers, two peaks 52–104 ms apart (build 67 locked: 34.5 % b6, 32.2 % b0+b1). That is "sometimes late, sometimes early" — two mechanisms disagreeing, not instability. **The other direction was costed and rejected:** a fractional lead gives 62.5 ms at 192 BPM while mic-to-photon is ~70–100 ms and does not scale, putting the show genuinely late — and late is detected ~3× sooner than early (BT.1359 ~45 ms vs ~125 ms). The quantity that must stay constant is physical and in ms; the quantity that must adapt is the tolerance. **The window tracks the EFFECTIVE lead, not the target** — the lead is adaptive, and a window pinned to the target loses contact the moment the loop moves; `se_pg_window_margin_ms` (default 10, clamp 0–60) is the named, configurable distance by which the window must exceed it. The 0.05–0.45 fractional clamp stays as a net and **never binds in the live range** (90+10 ms gives 0.133–0.320 over 80–192 BPM; it would first bind at 284 BPM). `se_pg_lag_skip_parked` excludes a parked commit from the lag sample, because the park is the guard's own deferral and feeding it back is circular — park raises lag, lag raises lead, higher lead aims further outside, which makes more parks (measured lag 43–49 ms against `afl_lag_max_ms` = 25, so half was already being returned); **it must never be set without `se_pg_window_lead`**, alone it removes ~25 ms of lead that is crudely offsetting a real delay. `afl_min_lead_ms` is a positive floor under the adaptive lead, **default unchanged at −80 so the build is inert**, and it is a **trade, not a free guard**: b9cb988c ran a lead of 6.3–41.5 ms for its whole length and gave the worst phase in the dataset (23.4 % before / 67.7 % after, fleet ≈60/25 — 1 session in 15, the complaint in its purest form) which argues for ~20 ms = the measured `cap_lat` compensated nowhere (`se_lat_cal_enabled` = 0); but ce25d0f3 is *why* the floor is negative — goff pinned at −160 ms and a `[0..]` clamp left every fire ~160 ms early. **Known dependency:** the window now follows the lead, and the lead follows `emaGoff`, which tracks `avg_thresh` at **r = −0.707** — partly a detector artefact. Lead and window now move *together* under a threshold excursion instead of apart: better than the divergence it replaces, but no longer an independent control; `afl_min_lead_ms` is the protection. **Known regression, stated before rather than after:** at 80 BPM a 100 ms window is *narrower* than today's 112.5 ms, so slow material gets slightly more parking — that population is **11.7 % of locked windows** (mean 88.1 BPM). **Pre-registered, split by tempo** — bands **<106 BPM (11.7 %)**, **106–140 (45.7 %)**, **>140 (42.6 %)**, because a pooled result would hide exactly the failure mode being fixed: *primary* `sphase` b0+b1 must fall (67: 32.2 %, 61: 20.6 %), b6+b7 must rise toward 65.5 %, and **all eight buckets reported** since the claim is that two peaks become one; *secondary* parked share must fall materially from 75.3 % — if it does not, G1 did not reach the mechanism; *secondary* lag must fall from 43–49 ms toward ~10 ms with the lead not falling further than the floor allows; *guard* unlocked behaviour must not move (both other flags at 0, assert anyway); *guard* `blocks.abs` must not rise (baseline locked 0.014/window). Logged as `pgw` / `pgm` / `pgl2` / `aml`. Needs the next APK. Revert: `se_pg_window_lead = 0` — the others are inert without it |
| `basic_show_enabled` / `basic_group_enabled` | `basic_show.dart:35`, `basic_show_link.dart:27` | **Neither column exists** — verified 2026-09-13, no `basic%` column in `dsp_version_config`, so BasicShow has never run in production. Turning either on brings back a **known §18.6-a violation**: `visualizer_effects.dart:2141` paints `Color.lerp(a, b, frame.mix)`, a continuous crossfade between the two palette colours, where the rule is a binary alternation. The path is structurally exclusive with the grid (`_gridActive` requires `!basicLink.active`), so the branch is expected to be deleted when the grid takes over the group path in stage D-13 rather than patched now |

## Open — `bph_v2` is written, replayed, and NOT switched on (2026-09-28)

`bph_v2` stays out of `dsp_config` row 8 until the replay regression below is fixed. The row is
`{"bpm_range_min": 80, "evidence_gate": 1}` and nothing else; `evidence_gate` is live at 100 %
rollout, `bph_v2` has never been on in the field.

**How it was measured.** `tools/replay_show.dart` on 1.6.7+92 (`70e4c8f`), two arms via
`EXTRA=bph_v2=0` / `EXTRA=bph_v2=1`, `live_cfg` pulled from prod (183 keys, so `bp_tempo_hold`
is 1 and `evidence_gate` is 1 in both arms). A window is 10 s; its tempo is the median of the
window's `st` events, searching excluded. A window is WRONG when the published tempo is not a
1 / 2 / ½ harmonic (3 % tolerance) of the local mode — the median over ±60 s. That is the shape
of the c0136f4a failure: 188 held against music at ~125, which is 3:2.

**Synthetic: no regression.** Every golden identical between the arms, except `a1_128_accent`
variants, which improve 2/9 → 1/9. `t5_128_break100` 1/9 → 1/9, `d1_128_builddrop` 0/9 → 0/9,
`t4_128_break`, `b3_124_house`, `c1_140_plain`, `c2_174_plain`, `x2_104_eighths` unchanged.

**Field: mixed, and two clear regressions.**

| trace | v1 wrong | v1 longest run | v2 wrong | v2 longest run |
|---|---|---|---|---|
| field_0926 | 21/133 | 90 s | **18/133** | **30 s** |
| field_2450 | 5/131 | 40 s | 5/131 | **20 s** |
| field_2def | 9/178 | 20 s | **17/178** | **70 s** |
| field_2defsil | 9/178 | 20 s | **17/178** | **70 s** |
| field_63f | 10/263 | 20 s | **36/263** | **80 s** |
| field_c32 | 17/190 | 40 s | **12/190** | 50 s |
| field_c480 | 10/23 | 80 s | **13/23** | 80 s |
| field_db56 | 19/165 | 100 s | 19/165 | **80 s** |

**What the numbers do NOT say.** `bph_release` is 0 in every replay, and that is an artefact:
the event is written by `visualizer_screen` through `SessionEventLogger`, which the replay
harness does not run. So the ceiling and the miss release were never observed here at all — the
difference between the arms comes from the **entry corroboration** alone, which refuses holds v1
takes. Whoever picks this up should log the release reasons inside the module before drawing a
conclusion about which of the three rules earns its place.

**Also unverified:** `c0136f4a` and `a9d89c8a`, the two sessions the whole design is aimed at,
have no trace in `tools/results` — the field traces there are `field_0926`, `field_2450`,
`field_2def`, `field_2defsil`, `field_63f`, `field_c32`, `field_c480`, `field_db56`. The
strongest claim in this row is therefore still untested against its own evidence.

**Before turning it on:** `field_63f` and `field_2def` must stop getting worse. Improving
`field_0926` and `field_c32` is not enough — the owner's bar is no regression.

## Dependencies — the flag exists, the thing it reads does not answer

| Flag | What it needs | Measured |
|---|---|---|
| `cm_accent` | **AccentProfile has to produce a cycle verdict.** With `cm_accent` = 1 the colour RATE is handed to AccentProfile — stride becomes the measured accent group and the swap fires on the accented beat (`color_metronome.dart`, the `useAccent` block, which returns before the target and before the drop/downbeat rules). That is the only lever in the system that ties cadence to the MUSIC rather than to the tempo | **AccentProfile answered in 1 window of 59** in session `ea389196` (1.6.3+67, 2026-09-19, ~144 BPM): `acon` present in 15 windows, `acyc` in **one**, nothing in 43. `ap_enabled` = 1 on the live row, so it is running and not producing. **This is a DEPENDENCY, not a disabled feature** — any future design that wants the cadence tied to musical accent has a prerequisite that does not currently work, and turning `cm_accent` on would be inert 98 % of the time rather than wrong. Fix AccentProfile's answer rate first; the flag is downstream of it |

## G1 first field result — the early side worked, the late side was my bug

**Four build-68 sessions, 2026-09-19, 606 locked windows, `se_pg_window_lead` = 1.** All four verified: `sha` 1929ddb, `pgw` 1 / `pgm` 10 / `pgl2` 1, `pgd` 0, `ucl` 0.

**The early side did its job in every band.** `sphase` b7 collapsed 26.0 → **5.6 %** in the main band and 25.9 → **4.3 %** in the fast one, and the early cluster consolidated into a single peak. The bucket it consolidates *into* differs by band — b6 at 106–140, b7 below 106, b5 above 140 — because the same ~82 ms lead is a different beat fraction at each tempo. That is [[project_sphase_not_cross_tempo]] and not a contradiction.

**The late peak rose instead of falling, and the cause is an implementation defect, not the design.** `commitWindowHit(phase, prox, proxLate)` falls back to `proxLate ?? prox`, and `se_phase_guard_prox_late` is NULL — so deriving `prox` from the lead widened **both** sides symmetrically. The rise is monotonic in how much the derived width grew, which is mechanism rather than correlation:

| band | `prox` today → derived | b0+b1 |
|---|---|---|
| < 106 BPM (80.7) | 0.150 → **0.124** (narrower) | 36.1 → 37.4 — flat |
| 106–140 (127.9) | 0.150 → **0.196** | 18.3 → **24.8** (+6.5) |
| > 140 (174.0) | 0.150 → **0.267** | 19.4 → **36.5** (+17.1) |

The same widening explains `b5` in the fast band jumping 6.9 → 25.8 %: at 174 BPM the window now opens at phase 0.733, inside b5, so it **admits fires that are further off-schedule** — which is what the window existed to reject.

**Fixed in code, not in the row** (`_effPhaseGuardProxLate`): when the window follows the lead, the late half-width pins to the fixed fraction (`se_phase_guard_prox`, or an explicit `se_phase_guard_prox_late`) and never inherits the derived value. A config-only stopgap (`se_phase_guard_prox_late` = 0.15) would have worked identically but leaves a NULL column able to silently reintroduce it. With G1 off the behaviour is unchanged either way.

**The pre-registered arm restarts at 0 of ~8** — the window changed, so the four collected sessions measure the symmetric widening rather than the design. They are kept as the evidence that pinned it.

**Still open, and not explained by the symmetric defect:** the slow band (<106 BPM) got worse on both axes — parks per commit 0.329 → **0.524**, `swap_interval_cv` 0.192 → **0.237** — while its derived `prox` *shrank* (0.150 → 0.124). That is the predicted narrow-window regression at long beats, larger than estimated. Re-measure after the late-side fix; if it persists, `se_pg_window_margin_ms` is too small at long beats and needs its own treatment. Guards held: `blocks.abs` 0.0084 → 0.0115 (main) and 0.0207 → 0.0233 (fast), within noise at these n; `cv` improved in both faster bands (0.224 → 0.172, 0.197 → 0.184).

## Traps and measurement gaps — read before designing around the phase guard

**`proxLate` NULL does not mean "no late window". It means "late window equals early window".**
`commitWindowHit(phase, prox, proxLate) => phase >= 1.0 - prox || phase <= (proxLate ?? prox)`.
With `se_phase_guard_prox_late` NULL the guard **accepts up to `prox` AFTER the beat** — 0.15 of a
beat = **70 ms late at 128 BPM**, covering all of `sphase` b0 and ~20 % of b1. This has now produced
the defect of the day **twice**: it symmetrically widened G1's window (fixed in `8ebe55a`), and it
is the reason the late peak did not move when G1 cut parks by 25 % — **G1 changed which commits
park, not where the late edge sits, and a boundary that did not move cannot move.** It is written
nowhere else.

**The chain's due window is the largest arrival-spread term, and it is not remotely tunable.**
`beatWindowMs` is called with no overrides, so `wideFrac` 0.18 / `narrowFrac` 0.06 / `settleMs` 4000
are hard constants and appear nowhere else in `lib/`. At 128 BPM that is **±84 ms for 4 s after
every lock acquisition**, narrowing to **±28 ms** settled. `_lockSinceMs` resets on every
`locked && !_wasLocked` transition, so with ~19 lock regressions per 3.4 h plus track changes the
chain spends real time in the wide window — and ±0.18 around an aim point of phase 0.82 reaches past
1.0 into b0. **Hypothesis, not a conclusion: this is the late peak.** A lead shifts the centre of a
distribution; it cannot narrow its width, so no lead change addresses it.

**It would also place a complaint that was never placed:** the owner has said the show is
*occasionally odd mid-music*, which has always read as random. Under this hypothesis it is not
random — **it is every re-lock**, and a re-lock happens ~19 times per 3.4 h plus once per track
change. That prediction is the cheapest test of the hypothesis and costs no new field time.

**Queued against the stored sessions, ordered by what would change the picture most** (the connector
is down; this is the order when it returns):
1. **regressions per session vs b0+b1 per session** — the coarse correlation.
2. **b0+b1 in the FIRST window after each lock / re-lock against all later windows of the same
   session** — same session, so material and room are controlled. If the settle window is the cause,
   the first-window share should be markedly higher. **This may not be answerable:** the effect is
   4 s and the windows are 10 s, and `bpm_state_change` is debounced to 2 s and demonstrably lossy
   (session `2a06c6ef` has no logged first lock). If windows cannot be aligned to lock events that
   closely, that is the answer and it gets stated rather than attempted.
3. then the producer-tag, tempo-split and correlation parts of the late-peak investigation,
4. then the three loud-room questions, which read from the same sessions.

Promote to memory only if the data supports it. An unconfirmed hypothesis in the index is a claim
the next session will read as fact.

**Gap 1 — where `isBeat` falls relative to `beatPhase` after BeatClock's correction.** `sphase`
records the COMMIT phase, not the `isBeat` phase, and `phaseGuardDefers` has `!isBeat`, so every
`isBeat` frame commits immediately at whatever phase it carries. Without this, the `isBeat` route
into b0 cannot be sized — and it is what decides whether narrowing `se_phase_guard_prox_late` would
achieve anything. Traced: a FIRE at phase 0.10 with `proxLate` = 0.05 parks only if `isBeat` is
false, and then releases at phase 0.85 (352 ms later, into b6) because that beats the next `isBeat`
at 422 ms and the 703 ms expiry. On `isBeat` frames the narrowing does nothing at all. **Closing
field: the grid phase at the instant `isBeat` is true, logged per window as a histogram alongside
`sphase`.**

**The narrowing is NOT neutral — do not try it from the histogram alone.** Traced above: with
`se_phase_guard_prox_late` = 0.05, a FIRE at phase 0.10 parks (only when `isBeat` is false) and then
releases at phase **0.85, 352 ms later**, because 352 ms beats the next `isBeat` at 422 ms and the
703 ms expiry. **The `sphase` histogram improves — b0 becomes b6 — while the colour lands a full
beat away from where it was decided.** A histogram that looks better and a show that is a beat late
are the same change. Anyone reading only the buckets will propose this; the 352 ms is why they
should not.

**Open question, not a proposed flag: `settleMs` 4000 / `wideFrac` 0.18 / `narrowFrac` 0.06 are hard
constants.** If the settle-window hypothesis survives the data, the first question will be whether
they should be remotely reachable — and the answer is not automatically yes. **A constant that has
never been varied has also never been wrong in production.** Making it tunable adds a lever and a
way to be wrong; leaving it fixed keeps a known quantity. Decide that after the measurement, not
before, and not as part of whatever fixes the late peak.

**Gap 2 — `sphase` is a window aggregate and cannot be split by producer tag.** A late peak made of
`wd` commits is a completely different problem from one made of `cmp` commits, and the data cannot
tell them apart. The only available proxy is correlating a window's `wd` share against its b0+b1
share, which is weak and is stated as weak **before** running it. **Closing field: per-tag phase
buckets, or a phase histogram keyed by path.**

## Audio at the extremes — two source findings, neither observed in the field

Found 2026-09-19 from source only; the Supabase connector was down, so **no telemetry supports either**, and every stored session is from a quiet room. **Do not act on these from a quiet-room dataset.** What settles them is whether any stored session shows `raw_rms` troughs above 0.05 or an `_rmsGate` closure while music was playing. If the answer is no across every session, both are real in source and absent in practice, and they wait for a loud room.

**A — the AutoGain lag inverts confidence rather than reducing it.** `ag_max_change` = **0.04 gain units per frame** is the binding constraint, not the alphas (0.65 attack / 0.94 release ⇒ 89 ms / 620 ms to 90 % at 60 Hz). A drop needing gain 4.0 → 2.0 takes 50 frames = **833 ms**; the full 0.5–8.0 range 2.9 s. During that window the gain is still HIGH from the quieter passage, so `normalizedOnset = (onset × gain).clamp(0,1)` **saturates at 1.0** and `gatedOnset ≈ gatingMask` — the onset path is **over**-confident, not under. A breakdown is the mirror: gain still low, onsets read weak, `weakEvidence` arms, stride floor → 2. **It reaches exactly one path.** `snr = features.rms / (nf + 0.001)` uses the **raw** rms, so `gatingMask` is immune; the adaptive onset threshold is a running median of `nativeOsf × gatingMask`, also raw, so **`bpmConfidence` is immune**. All four normalized values scale by the same gain, so ratios survive — only absolute-threshold comparisons break, and those are in `gatedOnset`: `onsetConfirmedFor` (⇒ `weakEvidence` ⇒ stride floor), `onsetEdge` (⇒ goff sampling, `OnsetDensityCadence`), the chain's `liveOnset` under `se_live_onset_real` = 1, and the beatless energy pulse. **This is a named mechanism for the owner's repeated report that right after a drop the app "does whatever"**, and the test is whether the error is *over*-firing in the ~0.8 s after a level jump.

**B — `NoiseFloorGate.floorMax` = 0.05 turns a relative test into an absolute one, and sits inside the observed range.** Two instances, only one can close. **`_nfTracker`** (analyzer) **cannot**: its `update()` return is discarded and only `.floor` is used, through `nf = min(baseNf, max(floor × 1.5, absMin))` — the `min()` means the adaptive floor can only ever *lower* `nf`. **`_rmsGate`** (effects) **can and is live** (`_rmsGateEnabled` Dart default true, `se_rms_gate_enabled` NULL). Its closure is the early `return` in `onAnalyzedAudio`, so chain, metronome, textural and the phase guard all stop; it sits **after** the watchdog by design, so the watchdog keeps firing — **the visible result is one colour every ~4.5 s and nothing between**, the same shape `d09df513` produced from a different cause, so that shape is not proof of this. **The defect is the ceiling's size, not the rise time.** The floor tracks troughs — fall 0.5/frame (33–50 ms to converge) against a 10 s rise — so dance music, with a trough every beat, never lets it climb; the 9 s trough-free climb needs crowd noise, PA hum, wind or applause. What bites is that once troughs exceed 0.05 the floor pins and the test becomes absolute at 0.11, in exactly the loud rooms where a relative test is wanted. Reachable with music only when the input is loud **and compressed** (PA limiter, or mic saturation — `saturation_start` already logs that). Observed `raw_rms` window means reach **0.0957**, so the clamp lies inside the real range; a ceiling meant to stop runaway belongs above what the fleet reaches. The clamp is defensible, its value is not.

## Open prediction — se_pg_drifting, set 2026-09-19 when the flag was turned off

`se_pg_drifting` was set to 0 on the owner's report that the colour landed late. The flag is
**exonerated three ways** and turned off anyway, because the arm is not worth the argument: the only
path by which it can reach a locked frame is a park placed while drifting and released while locked,
which commits with the chain's tag — build 67 locked `uc`+`ucm` was **13 of 1432 commits (0.91 %)**
against build 61's 0.54 %, so even if all 13 landed in b0 that is **+0.9 pp against an observed
+7.0 pp**; the parked share of locked commits was **75.3 % on both builds, identical**; and matched
by tempo band the build-67 value sits inside the pre-flag fleet range (build 60 fast 50.7 % before
the beat, build 67 fast 49.9 %, while build 61 fast 61.9 % is the *top* of the observed range, and
build 65 — which predates both flags — read 25.7 %).

**Prediction, to be judged on the next locked session at similar tempo.** Turning the flag off will
**not** restore build-61 phase. If the next session still reads ≈50 % before-beat, the flag was
innocent and the cause is material and tempo. If it jumps back to 62–68 %, the prediction is wrong
and the flag did something not visible in the code. Either outcome is informative; record which.

## Spread around the lead — the headline finding, 2026-09-19

**Locked swap phase is BIMODAL and always has been.** Build 67 locked (n = 1432): **34.5 % at b6**
(52–104 ms *early* at 144 BPM) and **32.2 % at b0+b1** (0–104 ms *late*). Build 61 (n = 9081):
38.3 % / 20.6 %. A third lands on target, a third early, a third late — which is why the report is
"sometimes late, sometimes early": both are true at once. Every change made so far — the `uc` gate,
the drifting phase guard, the cadence scope — is about WHEN a swap happens. None is about how
tightly it lands.

**Contributors, with magnitude at 144 BPM (beat 416.7 ms, one `sphase` bucket = 52.1 ms):**

| # | contributor | source | magnitude |
|---|---|---|---|
| 1 | native DSP hop | 512 pt @ 48 kHz = 10.7 ms | ±5.3 ms |
| 2 | feature frame to Dart | `QualityProfile.featureHz` = 60 (high/balanced), 30 (safe) | ±8.3 ms (±16.7 on `safe`) |
| 3 | capture latency | measured `cap_lat` 19–20 ms; `se_lat_cal_enabled` = **0**, so the unreported part is never compensated | ~20 ms **constant bias**, not spread |
| 4 | adaptive fire lead | `lead` 77.7–90.7 ms across sessions, target `se_lead_target_early_ms` = 90, `afl_slow_alpha` = 0.005 | ±7 ms within the converged set; one session read 40.0 (loop not converged) = a 50 ms outlier |
| 5 | **commit lag** | measured `lag` **43.4–49.5 ms** — scheduled instant vs actual commit (`_sampleCommitLag`) | **~48 ms, the largest measured term** |
| 6 | **phase-guard commit window** | `se_phase_guard_prox` 0.15, `prox_late` NULL ⇒ symmetric | **±62.5 ms**, spans exactly mid-b6 → mid-b1 |
| 7 | park expiry | `se_phase_guard_expiry` NULL ⇒ 1.5 beats = 625 ms, releases at an arbitrary phase | the only term that can put mass in b2–b5 (observed 13.7 %) |
| 8 | render ticker | 120 Hz device, `frame_p95_ms` 8.4, `frame_drop_pct` 0 | ±4.2 ms |
| 9 | commit → photons | **not measured** | unknown, 1–2 frames typical |

**Which one accounts for the b0+b1 mass: prox, but only in collision with the lead.** The guard
parks any FIRE whose phase is in (0.15, 0.85) and releases it at the first frame that satisfies
`isBeat || commitWindowHit`. The adaptive lead aims **90 ms early = phase 0.784**. The commit window
opens at **phase 0.85 = 62.5 ms early**. *The lead aims 27.5 ms earlier than the window will
accept*, so a lead-shifted fire is parked by construction — 75.3 % of locked commits are parked —
and then released by whichever arrives first: phase crossing 0.85 (lands in **b6**) or the `isBeat`
edge at phase ≈ 0 (lands in **b0**). Two release triggers, two lobes, 52–104 ms apart. Neither the
lead nor the window is wrong alone; they are aimed at different places.

**Crossover tempo:** the lead target is inside the window when `0.15 × beatMs ≥ 90`, i.e.
`beatMs ≥ 600 ms` ⇒ **BPM ≤ 100**. Locked median is **132.6 BPM** and p10 is 100.9, so **≈90 % of
locked time runs with the lead aimed outside the window it must pass through.**

**Measurement gap — it decides where the fix belongs.** `sphase` logs `a.beatPhase` at the commit
instant (`_logPhase`), so it is the DECISION phase. `cap_lat` covers audio-in, `lag` covers
schedule→commit. **Nothing measures commit→pixel** — `dl_*` is delta-L luminance for the
photosensitivity guard, not draw latency. On this device the render term is small (120 Hz, 0 %
drops, p95 8.4 ms), and the two lobes are 52–104 ms apart, which **no 8 ms render term can
produce**. Both lobes are visible in telemetry measured before any rendering, so **the spread is in
the decision, not the render**. The gap still matters on 60 Hz devices and is unmeasured there.

## Scoped, not built — waiting on a running arm

**Option D — let a musical event break the metronomic interval.** Scoped 2026-09-19, **not written**; `se_pg_drifting` reports first, because a second lever now makes both unreadable.

*The finding.* `cm_target_ms` = 1100 makes the colour cadence a pure function of tempo — `stride = round(1100 / beatMs)` clamped 1–4, with nothing from the music in it — **and the same setting silences the two rules that did listen**: drop-break and downbeat realign are both gated on `target <= 0` (`color_metronome.dart`), so with 1100 neither has ever run. The code states the trade deliberately: *"with a target the interval IS the effect, so a drop and a downbeat are events the cadence rides through rather than reacts to."* Measured from both ends — 336 drop edges with no colour response, downbeat share 25.11 % (chance for 4/4); and on session `ea389196` (428 gaps, 144.3 BPM) the delivered cadence is 3 beats 29.9 % / 4 beats 33.6 % against 2 beats 19.4 %, i.e. **72 % of gaps are three beats or longer**, with 37.6 % over 1500 ms against the configured 1100 ms target.

*Scope.* The two `target <= 0` conditions become a flag, default off. The flag permits drop-break and downbeat realign to fire WITH a target set; it changes nothing else about the interval. **Requirement, not a detail: drop and realign must share ONE clock, and the drop wins inside the floor width.** They cannot collide within a single `onTick` — each `return`s, so at most one fires per tick — but across two consecutive ticks they can, and nothing upstream prevents it. `cm_min_gap_frac` = 0.75 yields **312 ms at 144 BPM, below the 334 ms floor**, so the gap is open wherever `0.75 × beatMs < 334`, i.e. **above ~135 BPM — the fleet's fast half** (526 of 1233 build-61 locked windows). The floor at `_commitUnifiedSwap` then does NOT produce a double swap: it **discards the second event and logs `blocks.abs`**. So without the shared clock, D would convert some drops into discarded events, which is worse than the silence it replaces — a drop is precisely the event that must not be eaten.

*Pre-registered before it is built.* Primary: **drop edges with a colour response**, baseline **0 of 336**. Secondary: **downbeat share**, baseline **25.11 % = chance**. Guard: inter-swap **cv must not rise materially** — evenness is what the target bought and D may bend it, not lose it (build-61 locked baseline 0.178–0.237). Guard: **`blocks.abs` must NOT rise**, baseline recorded 2026-09-19 **before D exists** — build 61 locked **0.014 per window** (17 events over 1233 windows, 1.1 % of windows carry any, max 2), drifting 0.036/window, searching 0.000. A rise means musical events were converted into discarded ones.

*Rejected, with the reason.* `cm_target_ms = 900` — more even and more deaf, the wrong direction. `cm_accent = 1` — inert, see the dependency table above.

**Option E — `cm_stride_two`. BUILT 2026-09-19, NOT ENABLED** — G1 (`se_pg_window_lead`) is collecting its pooled report and one lever at a time goes on the device. Threshold **130 BPM** ⇒ `cm_slow_ms` = **461.5**: engage stride 2 at beat ≤ 424.6 ms (**BPM ≥ 141.2**), release to stride 1 at beat ≥ 498.4 ms (**BPM ≤ 120.3**). Both existing hysteresis levers do the work the target was bypassing — the `1.08/0.92` dead band and `cm_stride_hold_ms` (Dart default 5000). **The target is removed, not clamped**: `round(1100 / beatMs) = 1` needs a beat longer than 733 ms (below 82 BPM), so a clamped target would be stride 2 for everything above 82 BPM — the *other* thing the owner does not want. Removing it also revives `dropBreak` and the downbeat realign, so **option D arrives for free and its requirement applies: drop and realign share one clock, drop wins inside the floor width, and `blocks.abs` must not rise.** **Hard ceiling carried forward: any threshold must sit at or below 180 BPM** — above it stride 1 gives a beat under the 334 ms floor and the second event is *discarded* as `blocks.abs`, not delayed; at 130 the fast side is stride 2 there anyway (192 BPM × 2 = 625 ms). **Expectations stated before it runs** (1643 locked windows, builds 61/67/68, median **129.1 BPM**): **90 BPM → stride 1**, every beat, 667 ms; **128 BPM → inside the dead band, PATH DEPENDENT** — `_stride` initialises to 1 and `reset()` returns it to 1, so a session that *starts* here runs every beat at **469 ms, about half today's 938 ms**, while one arriving from a fast section holds stride 2; **160 BPM → stride 2**, 750 ms. Population split: **32.1 % forced to stride 1** (<120.3), **30.7 % in the dead band** (120.3–141.2), **37.2 % forced to stride 2** (>141.2). **The fleet median sits inside the dead band** — for nearly a third of locked time the stride depends on how the track was entered. That is a design consequence, not a corner case, and it is the thing to watch first. **Pre-registered against the measured build-68 main band** (106–140 BPM, G1 on): 1 beat **2.1 %**, 2 beats **57.3 %**, 3+ **40.6 %**. *Primary:* 3+ must collapse toward ~0 — only the breakdown and watchdog paths can still reach it. *Guard:* the **1-beat share must not become dominant** in 106–140; that is the failure mode, because "first beat, no waiting" was about the START, not a licence to swap every beat at 128 BPM. *Guard:* `blocks.abs` must not rise (0.014/window). *Secondary:* `swap_interval_cv` must not rise materially (0.178–0.237) — the target bought evenness and E may bend it, not lose it. Tempo-split three ways. Logged as `cs2` / `cms`. Revert: `cm_stride_two = 0`.

**Option E — the owner's cadence rule as a number.** Scoped 2026-09-19, superseded by the built entry above; the reasoning below is kept because it is why the design is a threshold and not a clamp.

*The rule, in his words:* "first beat, no waiting; if too fast, every second; never third or fourth." *What it does today:* on session `ea389196`, 428 gaps at 144.3 BPM — 1 beat 8.4 %, 2 beats 19.4 %, **3 beats 29.9 %, 4 beats 33.6 %**, 5+ 8.6 %. **72 % of gaps are three beats or longer.** The configuration systematically does the thing he says is wrong.

*Clamping to {1,2} is not enough — the target has to go.* With `cm_target_ms` = 1100, `round(1100 / beatMs) = 1` needs `beatMs > 733 ms` ⇒ **below 82 BPM**. Clamped to {1,2} the result would be stride 2 for everything above 82 BPM, i.e. *always* every second beat — the other thing he does not want. So `cm_target_ms = 0`, `cm_slow_ms` set to the 1↔2 threshold, plus **both hysteresis levers that already exist and are off**: the `slowMs × 1.08 / 0.92` dead band and `cm_stride_hold_ms` (Dart default 5000, live NULL).

*The two designs are not the same failure.* 2026-09-12 flapped because a **rounding boundary** sat inside the material under a drifting anchor (950 put it at 94.8 BPM). A **threshold with a dead band and a commitment timer** is a different mechanism; it is not a repeat of that test.

*Threshold: 130 BPM.* Locked-window BPM over builds 61+67 (n = 1439): p10 100.9, p25 116.5, **p50 132.6**, p75 155.5, p90 193.2 (the top decile is railed against `bpm_range_max` = 192 — do not build on p90). Share of locked time below the candidate boundary: **120 BPM → 34.0 %**, **130 BPM → 49.0 %**, **140 BPM → 57.0 %**. 130 splits it near 50/50.

*Hard ceiling on any future threshold: **180 BPM**.* At stride 1, `beatMs < 334 ms` ⇒ **BPM > 180** collides with the absolute floor, and **14.9 % of locked windows run at ≥ 180 BPM**. Above that point stride 1 produces `blocks.abs` — discarded events, the exact failure the D guard forbids. At stride 2 the floor is never reached: 192 BPM (the live max) gives 2 × 312.5 = **625 ms**, well clear of 334. All three candidate thresholds clear this with room.

*Guards:* the `blocks.abs` baseline and the inter-swap cv band recorded for D apply here unchanged.

## Observation build 1.6.6+73 (2026-09-22) — two questions, no behaviour change

Nothing in this build is a flag. Both additions are logging, shipped because the
two open questions cannot be answered from what the device currently sends.

**Swap gaps in beats — `summary.gap1…gap5p`.** `swap_count` cannot distinguish an
even 2-beat cadence from an alternating 1/3, and only the second is the cadence the
owner rejects. Counted per 2 s window against the grid live at the swap, so the bins
are musical, not wall-clock; sum any five consecutive windows for a 10 s view.
This is the measurement the `cm_stride_two` pre-registration above asks for, which
until now was only available by hand from `beta_beat_events`.

**NativeOctaveGuard — `summary.noct_sus`, `summary.noct_ev`, `summary.jump_ev`.**
Session `bdc246db` (1.6.4) ran the highest native confidence of the evening
(`conf_raw` 0.249) at the *lowest* native usage on record (`src_nat` 0.025). Of the
BPM-source arbiter's four exits, three (`weak`, `limbo`, stale) all read confidence
and none of them can fire on that combination; the guard's latch is the only one
that ignores confidence entirely — and it has never been logged, so the hypothesis
was untestable. `noct_sus` is the per-window share of frames latched. `noct_ev`
records each *rising edge* as `t_s|reason:nativeBpm:dartBpm` with reason in
`jit` / `x2` / `x15` / `any` / `high`, the test that latched rather than whichever
keeps firing afterwards. `jump_ev` records each Dart tempo step over 15 % as
`t_s|from>to:suspect:nativeBpm` — the join that says whether the 67-per-46-min
tempo excursions and the guard are the same event or two.

Both event lists are sparse (only windows that produced one appear) and capped at
8 per window; a window past that is a pathology `noct_sus` already reports. All of
it lands in the existing `summary` jsonb, so there is no migration and no column.

`dsp_version_config` 1.6.6 is a byte-for-byte clone of 1.6.4, and the `dsp_config`
v2 rows keep `min_app_version` 1.6.4, so 1.6.6 inherits them unchanged — any
telemetry difference against 1.6.4 is the music, not the configuration.

## Retired (tested, failed, we do not repeat it)

| Flag | Where tested | Why it failed |
|---|---|---|
| `native_superflux_enabled` | 1.2.3 (parked), 1.4.1 (2026-07-29), **1.4.9–1.5.2 (2026-09-12)** | At the same loudness it halves the normalized OSF distribution (p95 0.42 → 0.22) with no gain in sharpness; `goff_sd` locked 100.7 → 161.6 ms, BPM jumps 0.38 → 0.67/min, `good_ratio` 0.43 → 0.335. Same signature in **three** independent tests — it was live again on the 1.4.9+ rows and the 2026-09-12 window reproduced it exactly (`good_ratio` 0.40 → 0.26, bpm jumps 0.25 → 0.59/min, `osf_avg` 0.31–0.39 → 0.10–0.20). Set back to 0 on 1.4.9/1.5.0/1.5.1/1.5.2 on 2026-09-13. **Check this row before enabling it a fourth time.** Android-only key; iOS never read it |
| `native_mic_src=1` (VOICE_RECOGNITION) | 1.4.5, 2026-08-06 | Samsung AGC: input −7.7 dBFS and compressed, AutoGain and threshold railed, ~5 min of dead visuals. The adapters are trained on raw input, so source arms need separate learned state |
| `afl_lag_max_ms` raise | 1.4.5 | Rejected, stayed at 60 |
| `se_ucm_pulse_only=0` | 1.4.1, 2026-07-30 | Revert; on 1.4.7 it is 1 again |
| `TempoSettle` (never built) | simulated 2026-07-31 | Proposed holding the palette until the Dart IOI estimator and the grid *agreed* for N seconds, on the theory that "locked" is not "settled". Simulated against six real sessions from `beta_dsp_log` **before a line was written** and rejected: on two of them the gate "agreed" at 6.0 s only because `dart_bpm` was sitting on its 192.0 clamp — agreement with a railed estimator, not with the music. Adding a reject-when-railed term pushed every session to the 14 s safety valve, i.e. the gate never fired usefully. Do not rebuild it; the cold-start window is a `bpmConfidence` gate on the P0 path, not a slow lock |
| `bl_pl_antiphase` (removed from the code 2026-10-03, issue-17) | offline golden + field traces 2026-09-28, device matrix replay 2026-10-03 | Rolling AntiphaseGuard on the nb / osf phase, testing the b0+b1 rise at 0 vs ½. On phone audio that band peaks on the "and" (off-beat bass louder than the kick's sub through a small speaker), so the test either never fired (no trace changed offline or on the 34 device clips) or would have flipped toward the wrong side. Replaced by `bl_pr` (PhaseResolver), which reads the whitened bands 1–4 instead |
| `bc_antiphase_rolling` (removed from the code 2026-10-03, issue-17) | golden traces 2026-09-26 | Zero change on 45 golden traces; its only consumer was `bl_pl_antiphase`. The one-shot `bc_antiphase` on the PLL path stays |
| `bl_density_heard` v2 (+`bl_dh_fresh`, `bl_dh_hold`, `bl_dh_hold_bp`) | 2026-09-29 replay; field 2026-10-03/04 | Every beat / every bar / HOLD from pulse clarity AND BeatPresence. The HOLD (no watchdog, no `bl_heard` hit) froze field music for 19–45 s; the key now wires to nothing and BarCadence `densityStride` / `_hold` are deleted. Successor: `bl_dh_rate` (never a hold) |

## Dead keys — the column exists, the reader does not

| Key | value | State |
|---|---|---|
| `se_warmup_hold_color` | 0 | Code removed 2026-08-14 ("retire warm-up hold and settle window"). The database record now has no effect |
| `se_warmup_settle_ms` | 0 | Same |

Check: `grep -rn "se_warmup_hold_color" lib` returns nothing.

---

## Fresh state from the database

Prod is `imnamasuyayjhpnujrdj`; beta (`opgnspbhyatctxbtwpkx`) is paused and not used.

All non-NULL flags of the selected version:

```sql
select e.key, e.value::text
from public.dsp_version_config t, jsonb_each(to_jsonb(t)) e
where t.app_version = '1.5.2'
  and e.value <> 'null'::jsonb
  and e.key like '%enabled%'
order by e.key;
```

Difference between the A and B arms:

```sql
with x as (
  select t.app_version, e.key, e.value::text as v
  from public.dsp_version_config t, jsonb_each(to_jsonb(t)) e
  where t.app_version in ('1.4.6','1.4.7')
    and e.key not in ('app_version','first_seen_at','notes')
)
select key,
  max(v) filter (where app_version='1.4.6') as a,
  max(v) filter (where app_version='1.4.7') as b
from x group by key
having max(v) filter (where app_version='1.4.6')
   is distinct from max(v) filter (where app_version='1.4.7')
order by key;
```

Active v2 rows:

```sql
select id, min_app_version, rollout_pct, params, note
from public.dsp_config where active order by id desc;
```

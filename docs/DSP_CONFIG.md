# DSP configuration — state

A living record of **what is actually configured in production**, not what could be.
Update it every time you change a row in `dsp_version_config`.

The change history is in [CHANGELOG.md](CHANGELOG.md). The list of all A/B flags is in
[ab_flags.md](ab_flags.md).

---

## One config table (2026-09-30)

Two rows are live since 2026-12-23 (issue-178): `min_app_version = '1.0.0.190'` for build 190 and later
(new engine on, `bml_*` names), and row 53 (`1.0.0`) for builds up to 189 and as the way back. Write a
build with a dot, never a plus: older builds would take a row marked `1.0.0+190`. `cfg_write.sh`
and `pull_config.py` take version and build from `pubspec.yaml`, so run them from a checkout of the build you mean.

`dsp_config` (v2) is the single source of truth. On 2026-09-30 that was row **id 10**, min_app_version
1.6.7: the complete config (187 keys) + `cfg_source_v2_only` = 1. Builds that know the
switch read only this row; older builds merge the frozen `dsp_version_config` row under it
and get the same map. Read it: `python tools/eval/pull_config.py 1.6.7` (writes
`tools/eval/config/1.6.7.json`, reports `old_build_drift`). Write it:
`tools/cfg_write.sh set key=value`. Everything below about per-version rows is history.

## Measurements that do not mean what their name says

Not configuration, but the same failure mode: a value read without knowing what
it measures.

| Name | What it actually is | Use |
|---|---|---|
| `avgDspMs` (native event) | **Android:** the timestamp is taken BEFORE the blocking `AudioRecord.read`, so it is the ~10.67 ms hop wait plus DSP. **iOS:** measured inside an `installTap` callback, so it really is DSP. Same name, two quantities (§15.26). | Reporting only. Nothing decides on it, and nothing may. Never compare the two platforms on it. |
| `dsp_frame_ms` | The replacement: the timestamp taken AFTER the read, the same way on both platforms. **Not implemented yet** — it needs a native change, which must not land before the A2 extraction has been verified on a device. | — |

A `hasPerformanceIssues` getter tested `avgDspMs > 5.0`. Nothing called it, and
had anything called it, every Android device would have reported trouble
permanently. Deleted rather than re-thresholded (§15.27, §17.8).

---

## How a value comes about in the first place

Five layers, each one overrides the previous, and all of them **are clamped on read**:

1. **Dart default** — compiled into the APK (`lib/core/dsp_params.dart`, or a field in the module).
2. **Fleet remote config v1** — a row in `dsp_version_config`, key = column name, selected by `app_version`.
3. **Fleet remote config v2** — a row in `dsp_config`, keys in a single `params` JSONB. No migration
   for a new key, with a semver gate (`min_app_version`), gradual rollout (`rollout_pct` +
   deterministic device hash) and an LKG cache. **On conflict v2 wins**
   (`visualizer_screen.dart:839`). Revert = `active = false` on the row.
4. **Learned per-device override** — from telemetry, per-device.
5. **Runtime session** — whatever adapts during the session.

Important rules:

- `applyMap()` only uses values that arrive as `num`. **A NULL column = as if it were not there** →
  the Dart default applies. That is why adding a NULL column always has no effect.
- `fetchDspVersionConfig` deliberately reads `.select()` (all columns). An explicit column list
  once caused error 42703, which silently killed **all** remote configuration for 18 days. Do not bring it back.
- Enable flags are numeric: `>= 0.5` means on.
- **A key without a column in `dsp_version_config` is in practice hard-locked** to the Dart default —
  it cannot be changed in the field. Since v2 exists, this no longer holds: a key without a column goes through
  `dsp_config.params`, if the module reads it from the raw cfg map.

### Trap: the app writes to `dsp_version_config`

`SupabaseService.upsertDspVersionConfig` writes the **compile-time constants** on the first session of a new version
(`thresh_*`, `bpm_range_*`, `bpm_smoothing`, `bpm_decay_default`, `bpm_max_missed`,
`phase_snap_win`, `phase_correction`). Until 2026-08-14 this was an updating upsert, so on
**every** launch it overrode the fleet setting — `bpm_range_min` on 1.4.7 thus fell from 80 back to
the compile-time 40. It is now `ignoreDuplicates: true` = insert only.

The two consequences that remain:
- An old build in the field still overrides these columns. A value that must hold on an already released
  APK should be published through **v2** — the upsert does not reach that.
- When you bump the version, create the row **manually** (`%ROWTYPE` copy of the previous one), do not leave that
  to the app; otherwise the new version starts on compile-time defaults.

## Databases

| | project | role |
|---|---|---|
| prod | `imnamasuyayjhpnujrdj` | live; Supabase MCP is hooked up here |
| beta | `opgnspbhyatctxbtwpkx` | test; **paused, startup blocked by plan restrictions** |

The mobile app picks the database via `dart_defines` (`prod.json` / `dev.json`).
The webapp has a runtime toggle in `lib/supabase.ts`.

---

## What is configured in production

State as of **2026-09-05**, read back from the column, not from `notes`. All other columns are
NULL = the Dart default applies.

> **Version state 2026-09-13.** `pubspec.yaml` is **1.5.2+41**. Field sessions exist for
> **1.5.0** (1) and **1.5.1** (3); 1.5.2 has a config row but no sessions yet. The 1.4.x table
> below is history — the row a device reads is picked by the version the APK reports, so check
> `app_sessions.app_version` before attributing any behaviour to a row.

> **Correction 2026-09-05.** The 2026-08-17 entry below used to claim the 1.4.9 row carried
> `se_phase_guard_enabled` 1 and `se_lead_target_early_ms` 65. A `select` against prod says
> **`se_phase_guard_enabled = 0` and `se_lead_target_early_ms = 90`** — that UPDATE never landed.
> Every 1.4.7–1.4.9 field session therefore ran with **no phase guard at all**, which is why
> `blocks.pg` is 0 in all of them. Read the column before trusting any statement in this file.

| version | `first_seen_at` | non-NULL keys | role |
|---|---|---|---|
| 1.4.9 | 2026-08-16 | 97 | **live** — the build in the field reports 1.4.9, so this is the row it reads. Clone of 1.4.8 + `cm_min_gap_frac` 0.75. `se_phase_guard_enabled` **0**, `se_lead_target_early_ms` **90**, `se_density_cadence` **1** |
| 1.4.8 | 2026-08-16 | 95 | history — the reference session `66ebfcf9` ran here; tuning done on this row after the 1.4.9 build shipped never reached the device |
| 1.4.7 | 2026-08-14 | 94 | history — the first with `NativeOctaveGuard` |
| 1.4.6 | 2026-08-13 | 93 | A-arm (`noct_enabled` NULL = off) |
| 1.4.5 | 2026-08-05 | 93 | history |
| 1.4.0–1.4.4 | 2026-07-27 → 08-01 | 70 → 88 | history |
| 1.3.0–1.3.2 | 2026-07-17 → 07-26 | 17 → 26 | history, no longer in the field |

### Differences 1.4.5 → 1.4.6 → 1.4.7

Everything else is identical; each new row was a `%ROWTYPE` copy of the previous one.

| key | 1.4.5 | 1.4.6 | 1.4.7 | why |
|---|---|---|---|---|
| `bpm_range_min` | 40.0 | **80.0** | **80.0** | the grid must not lock an octave below the music |
| `noct_enabled` | — | — | **1** | `NativeOctaveGuard`; 1.4.6 is the A-arm |
| `se_weak_grace_beats` | 3 | 3 | **6** | 3 = 1.4 s at 127 BPM, too short; stops skipping |
| `se_lead_target_early_ms` | 90 | 90 | 90 | 65 reverted the same day — at cadence 380/380 the light was late (`sphase` 69 % behind the beat) |

The last three are under measurement. Details, expectations and revert lines are in
[CHANGELOG.md](CHANGELOG.md).

### `dsp_config` v2 — active rows

| id | `min_app_version` | `rollout_pct` | `params` | why v2 and not a column |
|---|---|---|---|---|
| 1 | 1.4.7 | 100 | `{"bpm_range_min": 80}` | the column was overridden by 1.4.7+36 on session start; v2 is merged after the columns and the upsert does not reach it |

Armed but `active = false`: id **3** `{"cm_stride_two": 1}` (1.6.4), id **4**
`{"cm_stride_two": 1, "cm_evidence_gate": 1}` (1.6.4), id **7**
`{"cm_stride_two": 1, "cm_park_keep_parity": 1}` (1.6.7). `selectParams` is
winner-takes-all, so each row repeats every key it wants to keep. Expectations and
revert lines in [ab_flags.md](ab_flags.md).

**`cm_park_keep_parity`** (0/1, Dart default 0, `visualizer_effects.dart`) — a metronome
swap may commit only a whole number of strides from the previous committed swap. Not in
the `DspParams` registry: it is parsed by the effect, so it does not move `remote_cfg n`
and arrival has to be read from the `blk` tags `pp` / `ph`.

**`cm_drifting`** (0/1, column, Dart default 0, `visualizer_effects.dart`) — the colour
metronome also runs while the clock is DRIFTING (never searching), so start-up shows one
cadence instead of `uc` bursts followed by the metronome. 1 on the 1.6.7 row since
2026-09-24. Parsed by the effect, not `DspParams`; arrival = `remote_cfg.cmd`.
Row 3 (`cm_stride_two`) was deactivated 2026-09-24 — see CHANGELOG.

**`cm_bar_lock`** (0/1, column, Dart default 0) + `bl_slow_bpm` (120, 60–200),
`bl_fast_bpm` (140, 60–220), `bl_hold_ms` (8000, 0–60000), `bl_phase_gain` (0.15, 0–1),
`bl_freq_gain` (0.006, 0–0.05), `bl_kick_gain` (0 = off; 0.15 on 1.6.7), `bl_grid_gain_kick` (0),
`bl_kick_window` (0.1, 0.05–0.25), `bl_kick_thresh` (0.10, 0.02–1), and the dark transition keys
`bl_coast_ms` (0, 0–30000), `bl_acq_beats` (0, 0–16), `bl_acq_phase_gain` (0.5), `bl_acq_tempo_alpha` (0.25),
`bl_jump_pct` (0, 0–20), `bl_jump_beats` (3, 1–8), `bl_stride_per_song` (0/1), `bl_stride_split` (128, 60–220),
`bl_jump_min_conf` (0.8, 0–1), `bc_antiphase` (0/1, `antiphase_guard.dart`), `bc_antiphase_ratio` (1.3, 1.05–3), `bl_pr` (0/1, `phase_resolver.dart`, issue-17: side of an nb / osf leader from the whitened bands 1–4 attack; arrival = `remote_cfg.bpr`), `bl_pr_ratio` (1.3, 1.1–3), `bl_pr_hold_beats` (4, 1–32), `bl_src_consistency` (0/1), `bl_src_tol` (0.03, 0.01–0.2), `bl_onset_phase` (0/1), `bl_onset_conf_min` (4, 1.2–10), `bl_onset_mem_beats` (10, 4–16), `bl_onset_band` (0, 0–3), `bex_oct_release` (0/1), `bex_oct_beats` (8, 4–32), `pulse_cap` (0/1), `pll_tempo_inject` (0/1, native), `sl_jump` (0/1, `section_level.dart`), `sl_hold_bars` (16, 2–32), `sl_stride` (0/1, RETIRED — wires to nothing since +89), `sl_stride_l` (0/1, RETIRED), `evidence_gate` (0/1, `evidence_gate.dart`), `eg_window_ms` (70, 30–150), `eg_confirm_min` (2, 1–4), `eg_fill_beats` (8, 2–32, **central registry** — `DspParams.egFillBeats`, so `remote_cfg n` counts it), `eg_quiet_beats` (32, 8–128), `eg_stride` (8, 2–16), `eg_dim` (0.7, 0.3–1), `eg_quiet_i` (0.4, 0–0.9 — intensity under which D is allowed; loud+beatless stays C), `eg_return_onsets` (3, 1–6 — agreeing onset gaps that end a C/D stretch), `eg_chain_tol` (0.12, 0.02–0.3), `eg_silence_ms` (1500, 200–10000), `eg_cold_beats` (12, 0–32), `bl_steady_gain` (0/1), `bl_steady_phase_gain` (0.04, 0.01–0.15), `bl_snap_hold_freq` (0/1 — a phase snap moves the phase only, no period-integral update on that observation, work/issue-16.md; parsed in the module, arrival = `remote_cfg.bshf`), `brt_env` (0/1, screen brightness), `bank_veto` (0/1, needs nb_v2), `bank_veto_min_conf` (0, 0–1), `bank_veto_stable_ms` (8000, 2000–30000), `bank_veto_oct` (0/1, Dart default 0 — ratios ×2 / ½ only, issue-19; parsed in the module, arrival = `remote_cfg.bkvo`), `bank_veto_down` (0/1, Dart default 0 — ×2 only, with or without `bank_veto_oct`, the bank may pull the tempo down an octave, never up, issue-19; arrival = `remote_cfg.bkvd`), `bank_veto_cooldown_ms` (0, 0–60000 ms, Dart default 0 — conflict-triggered backoff when `TempoConsensus` overrides within 200 ms, issue-71; parsed in the module, arrival = `remote_cfg.bkvcd`), `bank_veto_override_ms` (200, 200–20000 ms — issue-124: how long after a veto a `TempoConsensus` override of the vetoed tempo still starts the cooldown; 200 = legacy; arrival = `remote_cfg.bkvow`), `bp_tempo_hold` (0/1), `bp_hold_low` (0.25, 0.05–0.6), `bp_hold_bars` (2, 1–8), `bph_v2` (0/1 — entry corroboration + hold ceiling + release on disagreement; parsed in the module, arrival = `remote_cfg.bph2`), `bph_max_bars` (32, 4–128, **central registry** — `DspParams.bphMaxBars`), `bph_miss_bars` (4, 1–16, **central registry** — `DspParams.bphMissBars`), `bph_stable_bars` (4, 1–16), `bph_alias_release` (0/1 — drop a hold that is 2 / ½ / 3:2 / 2:3 of bank + IOI while those two agree ±5 % for 2 bars; arrival = `remote_cfg.bpha`), `bph_no_stale_jump` (0/1, Dart default 0 — drop dead-zone stale `_goodBpm` after 2 divergent non-harmonic mid-presence bars + wire `reset()`/`adopt()`, issue-71; parsed in the module, arrival = `remote_cfg.bphnsj`), `bl_phase_live` (0/1, `phase_source_selector.dart` — onset trackers lead, the PLL only while live, else a free flywheel; arrival = `remote_cfg.bpl`), `bl_pl_conf_min` (3, 1.5–8), `bl_pl_pll_conf` (0.3, 0–1), `bl_pl_pll_tol` (0.03, 0.01–0.2), `bl_pl_bias_bass_ms` (13, measured on the truth goldens) / `bl_pl_bias_b01_ms` / `bl_pl_bias_osf_ms` / `bl_pl_bias_nb_ms` (0 — too few swaps to measure), all −150–150, + = later, `bl_stride_cap` (0/1 — every beat up to `bl_stride_cap_bpm`, every 2nd above, back only under cap − 8; arrival = `remote_cfg.bscap`), `bl_heard` (0/1, `heard_gate.dart`; arrival `remote_cfg.bhd`), `bl_heard_beats` (2.0, 0.5–4), `bl_heard_dim` (0.7, 0.3–1), `bl_pl_antiphase` (0/1; arrival `remote_cfg.bplap`), `tc_consensus` (0/1, `tempo_consensus.dart` — two agreeing detectors of {native bank, Dart IOI, BEX while stable} outvote the published tempo after `tc_agree_ms`; not on an alias of a BEX stable in the last 2 s; parsed in the module, arrival not visible in `remote_cfg n`), `tc_tol` (0.04, 0.01–0.1), `tc_agree_ms` (4000, 1000–20000), `tc_period` (0/1 — the OSF pulse periodicity (4 s, best lag folded to 90–180 BPM) votes; parsed in the module), `tc_period_min_clar` (0.5, 0–1), `tc_fast_ms` (1000, 250–20000 — confirmation when the periodicity backs the pair), `tc_fast_clar` (0.5, 0–2), `bl_density_heard` (RETIRED 2026-10-04 — wires to nothing; v2 hold froze field music 19–45 s), `bl_dh_fresh` / `bl_dh_hold` / `bl_dh_hold_bp` (RETIRED, dead), `bl_dh_rate` (0/1, Dart default 0, `density_heard.dart` — issue-18: a rate LEVEL tempo / half / bar / twoBars from pulse clarity, enters BarCadence only via `SwapEffect.sectionStrideOverride`; parsed in the module, arrival = `remote_cfg.bdhr`, not counted in `remote_cfg n`; corpus gate: pending), `bl_dh_rate_hi` (0.45, 0.1–1 — 8 s clarity of a strong pulse = tempo rate), `bl_dh_ev` (0.30, 0.1–1; was 0.26 in v2), `bl_dh_ev3` (0.45, 0.1–2; was 0.40), `bl_dh_ev2` (0.60, 0.1–2; was 0.50), `bl_dh_release_ms` (8000, 1000–30000; was 6000), `bl_dh_rate_lo` (0.30, 0–0.8 — under it: bar), `bl_dh_rate_lo2` (0.15, 0–0.8 — used as min(lo2, lo); under it: two bars), `bl_dh_rate_hold_ms` (24000, 4000–60000 — least time since the last level change before a step down), `bl_dh_rate_up_ms` (4000, 0–20000 — a faster answer must last this long), `bl_dh_rate_cap_ms` (3500, 2000–4400 — becomes `BarCadence.overrideCapMs`: an override stride is halved while its gap at the anchor tempo exceeds it), `bl_stride_cap_bpm` (170, 100–220 — 170 not the owner's 180: at 178 the 334 ms floor drops 15–35 % of swaps, up to 172 none), `fast_start` (0/1), `nb_v2` (0/1, native Android), `nb_v2_kick_mix` (0.7, 0–1), `pll_kick_phase` (0/1, native, needs nb_v2),
`bc_same_tempo_prior` (0/1, BeatClock) —
[`bar_cadence.dart`](../lib/audio/bar_cadence.dart) owns the colour instant. 1 on the 1.6.7
row since 2026-09-24. Parsed by the effect, not `DspParams`; arrival = `remote_cfg.bll`.

### All 94 keys of 1.4.7

The base, inherited from 1.3.x and unchanged since:

- **adaptive threshold** — `thresh_base=0.45`, `thresh_min=0.3`, `thresh_max=0.55`, `thresh_nudge=0.03`,
  `thresh_window_n=20`, `thresh_bad_min_pct=0.08`, `thresh_bad_max_pct=0.45`
- **BeatDetector** — `bpm_range_min=80.0`, `bpm_range_max=192.0`, `bpm_smoothing=0.8`,
  `bpm_decay_default=0.94`, `bpm_max_missed=6`
- **BeatClock** — `phase_correction=0.5`, `phase_snap_win=0.15`, `bc_bias_enabled=1`,
  `bc_warmup_music_anchored=1`
- **AudioAnalyzer** — `aa_ng_knee=0.6`, `aa_railed_ioi_guard=0`

Native (Kotlin/Swift), pushed during the session via `pushNativeConfig`:

- `native_silence_rms=0.002`, `native_osf_beat_thresh=0.55`, `native_adaptive_osf_floor=0.28`,
  `native_adaptive_osf_ios=1`, `native_whitening_enabled=1`, `native_stale_enabled=1`,
  `native_reblend_conf=0.3`, `native_superflux_enabled=0`, `native_mic_src=0`,
  `native_mic_field_dim=0`
- `native_mic_src=0` is the consequence of the killed VOICE_RECOGNITION arm (Samsung AGC), see memory.

Tempo arbiter and octave:

- `noct_enabled=1` (NativeOctaveGuard), `toa_enabled=1` (TempoOctaveArbiter),
  `htg_enabled=1` with `htg_min_bpm=160`, `htg_hold_ms=6000`, `htg_strong=0.65`, `htg_weak=0.3`,
  `htg_onset_min=0.45`
- `hb_fold_enabled=1`, `hb_fold_min_frac=0.2`, `tfg_enabled=1`, `nsb_enabled=1`, `nsb_blend=0.7`,
  `rgm_hyst_enabled=1`, `rgm_hyst_delta=0.05`, `rgm_hyst_ms=1500`

Colour swap (SwapEffect / UnifiedBeatChain):

- `se_weak_grace_beats=6`, `se_lead_target_early_ms=90`, `se_grid_quant_min_ms=600`,
  `se_min_gap_ms=550`, `se_color_min_gap_frac=0.9`, `se_color_fold_min_ms=700`,
  `se_color_anchor_downbeat=1`, `se_color_anchor_fold_ms=380`, `se_sustained_grace=3`,
  `se_ucm_pulse_only=1`, `ugoff_enabled=1`, `se_rms_gate_hold_ms=1000` (500–5000 ms)
- `se_phase_guard_enabled=0`, `se_phase_guard_prox=0.15`
- `se_watchdog_max_hold_ms=4500`, `se_wd_respect_hold=1` (after 192 also: the count stands still
  while the beat model hears no beat, see `sst_quiet_enabled` in work/issue-177.md)
- `se_pulse_gain=0.3`, `se_pulse_saturate=0`, `se_pulse_warmup_floor=0.4`,
  `se_warmup_hold_color=0`, `se_warmup_settle_ms=0`
- `ant_enabled=1`, `ant_lead_ms=75`, `ant_min_gap_ms=120`, `ant_echo_margin_ms=45`
- `afl_lag_enabled=1`, `afl_lag_max_ms=60`, `afl_window_frac=0.25`
- `sat_enabled=1`, `sat_gain_mult=0.5`, `sat_max_hold_ms=4000`

Low SNR, device normalization, learning:

- `dgi_enabled=1` with `dgi_w_clar=1`, `dgi_w_sharp=1`, `dgi_w_snr=1`, `dgi_max_step_per_s=0.25`,
  `dgi_fire_relief=0.3`, `dgi_native_relief=0.3`, `dgi_onset_relief=0.12`, `clar_dgi_relief=0.3`
- `dtn_ext_enabled=1`, `dtn_min_samples=300`, `dtn_nf_percentile=0.1`, `dtn_clar_percentile=0.85`,
  `dtn_clar_floor=0.25`, `dtn_conf_percentile=0.85`, `dtn_conf_floor=0.08`
- `learn_score_v2=1`, `learn_score_v3=1`, `vcal_recal_enabled=1`, `vcal_recal_max_step=0.005`,
  `vcal_recal_min_silence_ms=2000`
- `swq_enabled=1` (SwapQualityMonitor — source of `off_mean`, the only measurement-clean swap phase)

Group mode:

- `gs_shared_lead_enabled=1`, `gs_shared_lead_max_dev_ms=30`
- `gs_state_sync` — **Dart default ON** (bug fix, 2026-09-21). Host writes `beatClockState`
  into bits 2..3 of the sync-payload flags byte (74). Without it a client's `AnalyzedAudio`
  fell back to `searching`, so Flash ran its 1500 ms keep-alive, Flow never locked its bar
  grid and Pulse never accented a downbeat — on every guest, whatever the host was doing.
  Wire 0 = "not carried" = `searching`, so an old host and `gs_state_sync=0` are bit-exact
  with the pre-1.6.4 behaviour. Set `0` to revert without an APK; NULL leaves it ON.

### Report metrics (2026-09-13)

- `sr_osf_gate_rel_k` — **1.0 on 1.5.2**, null elsewhere (Dart default 0.0 = off). Good-beat gate as
  `k x osf_gate_eff_p50` instead of the absolute `sr_osf_gate_lo/mid/hi`. Report score only, never
  visuals. Exists because the native OSF is divided by a running max: it measures contrast, so any
  change to the onset function rescales it. `native_superflux_enabled` on 2026-09-12 halved `osf_avg`
  and dropped `good_ratio` 0.40 → 0.25 while the detector's onset contrast improved. The relative gate
  reads 0.594 / 0.598 / 0.573 / 0.607 across 09-06/07/08/12. `report.beat.good_gate` records which gate
  was used. Fallback to absolute when the build reports no adaptive threshold (iOS).

- `blk` (1.6.7+74) — withheld colour swaps per 2 s window inside `beta_dsp_log.summary`, as
  `t_s|tag:n;tag:n` with the tags sorted and windows that withheld nothing omitted. Tags are
  `_logBlock`'s: `pg`, `gc`, `up`, `rf`, `rfp`, `abs`, `pp`, `ph`. The `gap1…gap5p` histogram
  shows the hole; this says which gate dug it. Unconditional, no flag.

Not config, same window: `app_sessions.app_build` (the pubspec build number — six 09-12 sessions
reported `app_version` 1.4.9 while running the 1.5.x pipeline) and `remote_cfg` `k` / `h` (key count
and FNV-1a fingerprint of the delivered config, so "did the flag arrive" no longer depends on the
hand-maintained flag list — see the `applyMap` gotcha in CLAUDE.md).

Reverting an entire version: `delete from dsp_version_config where app_version = '1.4.7';`
Devices without a row fall back to the Dart defaults — do not leave that state in production.

---

## Schema state

Prod `dsp_version_config` has **423 columns** (counted 2026-09-13; 360 on 2026-08-14, 304 on
2026-07-27 — in between came `swq_*`, `hb_fold_*`, `afl_lag_*`, `afl_window_frac`,
`learn_score_v3`, `sat_*`, `vcal_*`, `noct_*`, then `fl_*`, `grid_*` and `atk_*`).

`fl_*`, `grid_*` and `atk_*` are **applied** — the flash-limiter migration was run and its
three columns are present and set to 0 on every version. Rows exist for every app version up
to and including **1.6.1**.

**Pending, not yet applied:** `supabase/dsp_config_2026_09_13_brightness_steps_migration.sql`
adds the seven `brt_*` keys (+7 → 430). `crowd_agent` is not the table owner
(`must be owner of table dsp_version_config`) and the Supabase MCP server is not connected, so
it has to be run by hand. Until it is, `BrightnessSteps` runs on its Dart defaults — which are
the same numbers the migration writes, so nothing behaves differently; only the A/B lever is
missing (§12.6).

### `se_audio_clock` — the colour decision on audio time (2026-09-30)

Dark, default 0, read by `visualizer_screen.dart` (`cfgBool`), logged as `aclk`. On: the
screen hands `SwapEffect.onAnalyzedAudio` the frame's `raw.timestamp` (epoch ms at capture on
both platforms) instead of `DateTime.now()`. No column — set it in `dsp_config.params` until
Phase 3 settles on one config table.

### Dark keys of 2026-09-30 / 10-01 — `calm_*`, `bl_op_warm`, `bc_confirm_window_frac`, `ng_floor_rms`

All self-parsed, no column: set them in `dsp_config.params`. Logged in `remote_cfg` as
`calm`, `cfm`, `blow`, `bccw`, `ngf`, `ssa`, `sld` (none of them moves `n`). `ng_floor_rms` and
`se_silent_adaptive` go together: the effect's adaptive gate sees the rms after the screen gate.

| key | default | proposed B arm | what |
|---|---|---|---|
| `calm_enabled` (+ `calm_*`, `calm_dim`) | 0 | **0** — failed on real music (issue-6) | PULSE / NO PULSE from band-rise periodicity (`pulse_state.dart`, work/issue-6.md) |
| `calm_fast_min_ms` | 200 | — | shortest even attack spacing for the fast return to PULSE |
| `bl_op_warm` | 0 | 1 | onset phase trackers fed from the first frame (work/issue-5.md) |
| `bc_confirm_window_frac` | 0 | 0.25 | beat-clock confirmation window (ab_flags.md) |
| `ng_floor_rms` | 0.020 | 0.003 | screen noise-gate floor, raw rms; clamp [0.0005, 0.05] (work/issue-7.md) |
| `sl_dyn` (+ `sl_dyn_lvl` 0.5, `sl_dyn_bass` 0.4, `sl_dyn_gap` 0.2, `sl_dyn_in_bars` 3, `sl_dyn_out_bars` 2, `sl_dyn_max_bars` 32, `sl_dyn_drop_bars` 8) | 0 | 1 | section rate level QUIET / NORMAL / DROP (work/issue-11.md) |
| `bl_slow_bpm` / `bl_fast_bpm` (existing keys) | 120 / 140 | 100 / 110 | every 2nd beat from 110 BPM (owner 2026-10-01: every beat at 128 too fast; work/issue-10.md) |
| `se_silent_adaptive` | 0 | 1 | SwapEffect "silent" = the adaptive rms gate shut instead of raw rms < 0.004 (work/issue-7.md) |
| `show_fresh_analyzer` | 0 | 1 | each visualizer show starts on a new `AudioAnalyzer`; read on the OUTGOING analyzer, so it acts from the show after the row that set it. Logged `sfa` (this show fresh) and `sfa_cfg` (work/issue-3.md) |

### `net_wifi_locks_enabled`, `sync_tel_enabled`, `sync_click_enabled` — group sync measurement (issue-23, M0)

Self-parsed, no column, in row 10 as 0. Numeric, >= 0.5 = on, no other range. Not in the registry,
so `remote_cfg n` does not show them; the visualizer logs their values when the config is applied.

| key | default | owner | what / telemetry |
|---|---|---|---|
| `net_wifi_locks_enabled` | 0 | `lib/platform/network_lock_service.dart` (+ `MainActivity.kt`) | LOW_LATENCY (API 29+) + HIGH_PERF Wi-Fi locks during a group show only (`acquire(show: true)`); Home/discovery gets the multicast lock only; dropped while paused. Lock state goes into `sync_ctx` |
| `net_fast_discovery_enabled` | 1 | `lib/core/app_health_diagnostics.dart`, `lib/features/home/home_screen.dart` | Adaptive fast discovery rescan (4 s burst for 32 s, then 12 s; full NAN resubscribe every 16 s; tap-to-refresh on `searching`/`noNetwork`; kill switch `0` restores 20 s interval). Arrival = `remote_cfg.nfd` (issue-72) |
| `net_android_hotspot_join_enabled` | 0 | `lib/core/app_health_diagnostics.dart`, `lib/features/group_mode/group_repository.dart`, `BlePlugin.kt` | Enables Android 10+ (API 29+) `ConnectivityManager.requestNetwork` (`WifiNetworkSpecifier`) solely on explicit user hotspot join (QR or tapped cached BLE room); never triggers OS pickers during passive Home BLE scanning; unbound on leave/exit via `leaveNetwork()` (issue-90) |
| `net_qr_hotspot_enabled` | 0 | `lib/core/app_health_diagnostics.dart`, `lib/features/group_mode/join_code.dart`, `setup_screen.dart`, `qr_scanner_screen.dart`, `event_info_screen.dart` | Embeds offline `LocalOnlyHotspot` credentials inside the `Invite QR` URL fragment (`#s=<ssid>&p=<pass>`); stripped by HTTP clients, omitted from `SharePlus` text links & external deep links, skips 3 s discovery wait in `QRScannerScreen`, and pre-connects before join in `EventInfoScreen` (issue-90) |
| `net_lan_direct_enabled` | 0 | `lib/core/app_health_diagnostics.dart`, `lib/features/group_mode/group_repository.dart`, `WifiAwarePlugin.kt`, `WifiAwareStub.swift` | (An iPhone ignores 0: it has no other way in or out.) Free-Apple-ID iPhone LAN path: Bonjour/NSD bridge started without Wi-Fi Aware (`startMdnsHost` / `startMdnsBrowse`), host LAN IPv4 in the TXT record (`ip`, private IPv4 only), guest→host heartbeats/pings/rejoins and code joins also by unicast. Telemetry: `room.mdns` (host), `room.seen = mdns` (guest) (issue-110) |
| `app_conn_guidance_enabled` | 0 | `lib/core/app_health_diagnostics.dart`, `connection_prompts.dart`, `setup_screen.dart`, `home_screen.dart`, `event_info_screen.dart` | Plain-words connection guidance from `ConnectionPlan`: one-tap Wi-Fi switch dialog (Android, radio off), "same network" dialog, Home "can't see other phones" card on an iPhone without a LAN, one-time Do Not Disturb prompt before the first show (issue-110) |
| `sync_tel_enabled` | 0 | `lib/core/sync_telemetry.dart` | `sync_ctx` event (on change; issue-100 adds `room`: host `pub`/`nan`/`ble`/`up_ms`, guest `seen`/`seen_ms`/`rooms` — see `room_status.dart`), `grid_diag` + `src`/`err`/`bconf`, `sync_sum` at session end (per-beat host times, unsynced ms by reason, first-copy ticks per channel, `join_sync_ms`; guest `rx.<channel>` arrival gap/age/loss of every tick copy, host `tx` ticks sent per channel — issue-24) |
| `sync_click_enabled` | 0 | `lib/platform/beat_click_service.dart`, `BeatClickPlayer.kt` | 25 ms tone 300 ms after each shared-grid beat, tone per phone; audible, debug only; analysed with `tools/sync_clicks.py`. Only on devices in `sync_click_devices` |
| `sync_click_devices` | `[]` | `lib/core/sync_telemetry.dart` | Device ids (`app_sessions.device_id`) that may click: JSON list or comma string, case-insensitive, an entry of 8+ characters matches as a prefix. Empty / missing / other type = no device clicks (issue-24) |

### `fl_*` — photosensitivity limiter (`flash_limiter.dart`)

Parsed by the module's own `applyRemoteConfig`, **not** through the `DspParams` registry — so
`remote_cfg n` never moves for these keys. `visualizer_screen` logs the effective values on
every config apply (`AppLogger.i('Visualizer', 'flash_limiter enabled=…')`); read the log, not
the key count.

| Key | Dart default | Clamp | What it does |
|---|---|---|---|
| `fl_enabled` | **`true`** | `>= 0.5` = on | **Inverted 2026-09-13 (§12.6).** A photosensitivity guard whose compile-time default is `false` is absent in exactly the build that reads no config at all (§15.31) — which is the build nobody is watching. The column is `0` on every version, so the field behaviour is unchanged; what is gone is the case where the guard is silently missing. Off = `admit()` is a pass-through |
| `fl_max_per_s` | 3 | [1, 3] | WCAG general flashes admitted per sliding 1 s window. Cannot be raised above 3 — remote may only make the system stricter |
| `fl_delta_l` | 0.10 | [0.02, 0.50] | Minimum WCAG relative-luminance step counted as a flash. Palettes for scale: Mono 1.000, Volt 0.630, Glam 0.413, Rush 0.395, Surf 0.093, Barça 0.008 |

`kAbsMinIntervalMs` (334 ms) and the saturated-red ratio (0.8) are deliberately **not** keys.
They are `const` in Dart — the `se_beat_refractory = 0` incident is the reason.

### Effect looks — `fe_tempo_*`, `pe_sharp`, `grp_invert_enabled` (issue-104)

Parsed by the effects' own `applyRemoteConfig` (not the `DspParams` registry, so `remote_cfg n`
does not move). All dark; see `work/issue-104.md`.

| Key | Dart default | Clamp | What it does |
|---|---|---|---|
| `fe_tempo_stride` | 0 | `>= 0.5` = on | Flash: ON/OFF changes on the beat and is held for the fewest of 1, 2, 4 beats lasting `fe_tempo_min_hold_ms` (every beat < 75 BPM, every 2nd 75–150, a bar > 150); ON from the downbeat; a drop restarts ON. Silence / no pulse unchanged (legacy). A/B: Flash `swap_count`/min steadier across tempos |
| `fe_tempo_min_hold_ms` | 800 | [700, 1500] | Shortest held state |
| `pe_sharp` | 0 | `>= 0.5` = on | Pulse: hard-edged rings, max 2, >= 400 ms apart, no bloom |
| `fe_no_pulse_grace_ms` | 0 | [0, 20000] | issue-114: Flash with `fe_no_pulse_off`: NO PULSE within this long after the last trusted beat runs the slow keep-alive instead of going dark; silence unchanged |
| `ui_native_bars` | 1 | `>= 0.5` = on | issue-105: hide system bars natively on Android 16 (API 36 ignores immersiveSticky) |
| `call_exit_enabled` | 0 | `>= 0.5` = on | issue-160: an accepted phone call ends the show (ringing changes nothing) |
| `brt_os_floor` | 0 | [0, 1.0] | issue-105 / issue-142: panel brightness floor (fraction of the cap); the rest of the dim is painted via `ContentDim`. When `>= 0.85`, skips redundant OS brightness IPC writes (`bof` in telemetry) |
| `grp_invert_enabled` | 0 | `>= 0.5` = on | Shows "Half opposite" on the setup screen (cached config) and arms it in the show (`settingsSync` byte 16) |
| `alag_enabled` | 0 | `>= 0.5` = on | issue-106: group guests open the mic (permission asked then) and measure their acoustic lag behind the host; telemetry only (`alag` event) |
| `alag_window` | 64 | [16, 256] | Onset samples in the median window |
| `alag_edge_k` | 2.5 | [1, 6] | Onset edge threshold, deviations above the running mean |
| `fe_fade` | 0 | `>= 0.5` = on | issue-119: Flash on a dimmable torch (iOS, Android 13+): flash on every main beat (every 2nd above ~133 BPM), quadratic fade over `fe_fade_beats`; host sends a 350 ms torch bit per attack, followers fade locally (the inverted half fades 350 ms after the host, not opposite; all group phones should share the flag). No dimming = legacy |
| `fe_fade_beats` | 1.5 | [0.75, 3] | Fade length in beats |
| `fe_fade_min_ms` / `fe_fade_max_ms` | 450 / 1600 | [300, 1000] / [800, 3000] | Fade length clamp |
| `fe_fade_gap_ms` | 400 | [334, 1000] | Shortest gap between attacks (≤ 2.5/s); deliberately below `fe_min_toggle_gap_ms` (a fade attack is not an on/off toggle), the seam's 334 ms floor still applies |
| `fe_punch` | 0 | `>= 0.5` = on | issue-128: Flash concert blinder / punch envelope with dual-band 4-beat accent selection (`AccentSelector`: picks standout low/high positions on bar boundary; falls back to section stride when flat) + precomputed ≤ 6 step schedule; tempo-scaled hold/fade/ON-OFF; 360 ms hard floor, 2-bar burst → half-time, NO PULSE grace-to-OFF without blind keep-alive, whole-bar group inversion + 4-bit accent mask in `syncTick` byte 75 bits 4..7; logged as `fep` |
| `fe_accent_thresh` | 1.30 | [1.05, 2.50] | issue-128: standout ratio vs mean of other 3 bar positions (with 0.88× exit hysteresis, bar-boundary commit) |
| `fe_hold_frac` / `fe_hold_min_ms` / `fe_hold_max_ms` | 0.10 / 60 / 150 | [0.04, 0.25] / [30, 120] / [80, 250] | issue-128: tempo-scaled hold `clamp(fe_hold_frac * gap_ms, min, max)`, equal for every hit since issue-130 (`fe_hold_accent_max_ms` no longer read) |
| `fe_punch_tick_ms` | 33 | [25, 80] | issue-130: update interval of the smooth torch fade (torch with ≥ 16 levels only; a call is made only when the level changes). Every hit starts at level 1.0; < 16 levels = clean ON/OFF |
| `fe_fade_frac` / `fe_punch_fade_min_ms` / `fe_punch_fade_max_ms` | 0.45 / 250 / 900 | [0.15, 0.85] / [100, 600] / [400, 2000] | issue-128: `fade_ms = clamp(fe_fade_frac * gap_ms, fe_punch_fade_min_ms, fe_punch_fade_max_ms)`; since issue-130 the curve is perceptual `(1 − x)^2.2` (torch ≥ 16 levels, OFF as soon as it rounds to 0); fewer levels: ON = `clamp(hold + 0.3 * fade, 150, 300)` then OFF |
| `fe_kick_anchor` | 0 | `>= 0.5` = on | issue-132: Flash tempo-stride ON edge on the kick slot learned by the shared `AccentSelector` (parity for 1/2-beat holds, position for 4-beat holds) instead of the guessed downbeat; legacy path when unknown or bar-locked; logged as `feka` |
| `fe_kick_margin` | 0.12 | [0.03, 0.60] | issue-132: kick-score margin a parity/position must win by (2 bars in a row) before it becomes the anchor |
| `alt_per_session` | 0 | `>= 0.5` = on | issue-133: when on with `alt_b`, assigns the whole session to A or B via `AbSplit.n` (`A, B, B, A`) with zero mid-session switching; logged as `aps` |
| `fe_punch_gap_ms` | 360 | [360, 1000] | Hard minimum gap between leading edges (ms, ITU-R BT.1702) |
| `fe_punch_no_pulse_grace_ms` | 1500 | [0, 3000] | Grace (ms) on NO PULSE without blind keep-alive before turning OFF |
| `fe_torch_lead_ms` | 0 | [0, 150] | Optional dedicated Flash torch lead (ms); 0 = fallback to screen `leadMs` |
| `pe_adapt` | 0 | `>= 0.5` = on | issue-131 (needs `pe_sharp`): one ring per beat (every 2nd > 150 BPM); rings on screen N = slow…fast by tempo 80→140 BPM ± 0.5 by section, [2, 3.8], chosen on the bar line; travel = N × spacing (900–4200 ms); thickness ∝ 1/N × local loudness; ease 1.0–1.5 by section; ≤ 4 rings |
| `pe_adapt_rings_slow` / `pe_adapt_rings_fast` | 2.0 / 3.2 | [2, 3] / [2, 3.8] | Rings on screen at ≤ 80 / ≥ 140 BPM (normal section) |
| `pe_v2` | 0 | `>= 0.5` = on | issue-129, redesigned issue-130: opaque colour-B rings on colour A, born from nothing on the beat grid, leaving past the screen corner (ease-out p 1.5), width 0.06/0.10/0.15 S by section (accent ×1.3) thinning to 0.6×, travel `L = clamp(k·I, 900, 3200)` with `L ≥ 1.6·I` (k 2.5 slow → 1.6 fast), stride 1 ≤ 110 BPM (drop ≤ 150) else 2, ≤ 3 rings, ≥ 400 ms (≥ 500 ms saturated red B), 1 slow ring / 4 s in NO PULSE, / 8 s in silence, clock-pure geometry; `pe_sharp`/`pe_adapt` untouched when 0; logged as `pev2` |
| `pe_v2_bg` | 0 | `>= 0.5` = on | issue-129: was a subtle A→B background pulse; **no effect since issue-130** (owner: only colours A and B, no mix). Still parsed and logged as `pev2bg` |
| `efx_tel_enabled` | 0 | `>= 0.5` = on | issue-112: Pulse rings (`pu`) and Flash changes (`fx`, keep-alive `fxk` counted only) go through the swap telemetry (`sgap`, `swap_interval_cv`, `sphase`, `swq`) and `effect_event_probe` (`hoffr*`), so the webapp's beat / rhythm / speed checks measure them; telemetry only |
| `egb_enabled` | 0 | `>= 0.5` = on | issue-117: with `mc_enabled`, Pulse / Flash beat edges come from `EffectBeatGrid` (a private BarCadence flywheel, `bl_*` config, phased by the last heard native tick) instead of `a.isBeat`; off = bit-exact |
| `shc_lead_auto` | 0 | `>= 0.5` = on | issue-123 step 4: with `shc_enabled`, the standalone ShowClock (Pulse / Flash on screen) feeds the shared `AdaptiveFireLead` and fires with Basic's full closed-loop lead instead of the static part (`se_fire_lead_ms` + soft attack + calibration) |
| `shc_enabled` | 0 | `>= 0.5` = on | issue-123: with `mc_enabled`, Pulse / Flash beat edges come from the screen's `ShowClock` — Basic's own chain (phase trackers, anti-phase test, PhaseResolver), fired a lead before the beat; precedence over `egb_enabled`. Basic unchanged either way |

### `brt_*` — screen brightness in steps (`brightness_steps.dart`)

Spec §18.1-a. Parsed by the module, not through the registry — `remote_cfg n` never moves for
these. Every Dart default equals the migration value on purpose (§12.6): the row **moves** the
value for an A/B, it does not make it correct.

| Key | Dart default | Clamp | What it does |
|---|---|---|---|
| `brt_stepped` | `false` | `>= 0.5` = on | Dark launch. Off = the continuous 10 Hz tracker keeps the screen, exactly as before |
| `brt_levels` | 4 | [2, 8] | Discrete levels the floor→ceiling range is cut into |
| `brt_level_low` | 0.35 | [0.05, 0.95] | Where the lowest level sits in that range. N=4, low=0.35 → 0.35 / 0.567 / 0.783 / 1.0 |
| `brt_hysteresis` | 0.08 | [0, 0.30] | Dead band around each edge, in `level01` units. Up and down do not share a boundary |
| `brt_dwell_ms` | 12000 | [0, 60000] | Minimum time on a level before another move is allowed |
| `brt_ramp_ms` | 3000 | [0, 10000] | Duration of a move between adjacent levels |
| `brt_write_eps` | 0.005 | [0, 0.10] | `setApplicationScreenBrightness` is skipped below this `\|delta\|` **from the last value actually written** |

**`brt_write_eps` is cumulative, and that is the whole design.** It compares against the last
WRITE, not the last tick, so skipped ticks accumulate and the cost of any move is
`travel / eps` — independent of sampling rate and of `brt_ramp_ms`. Measured: the 0.027 → 0.180
approach costs **24 writes** instead of 600. It therefore runs in **both** modes, so
`brt_writes_min` has an A arm before the stepped mode is ever switched on.

Telemetry: `brt_writes_n` (raw count, always right), `brt_writes_min` (rate, needs `winS >= 1`),
`brt_dhist` (4 buckets of `|delta|`: `<0.01 / 0.01–0.05 / 0.05–0.15 / >0.15`). The histogram is
the measurement the rule is judged on — a *mean* stays small even while the app makes 600
micro-moves a minute, which is the case §18.1-a forbids (§15.29).

### `remote_cfg.miss` — proof of what did *not* arrive

`remote_cfg.n` counts only keys the `DspParams` registry knows, so a module parsing its own
prefix never moves it, and `k`/`h` prove only that *something* arrived. Since 2026-09-13 each
such module declares a `configKeys` list and `missingConfigKeys()` (in `dsp_params.dart`)
reports the ones the server did not send, as `miss` on the `remote_cfg` event. Emitted only
when non-empty, so its presence alone is the signal, and also logged at warning level.

A null column counts as **missing**; a delivered `0` does not. That distinction is the whole
point: `basic_show_enabled` was absent (no column) and read as off forever, while
`se_beat_refractory` was present and set to 0. Both silently disabled a feature and neither
was visible in telemetry.

Add every new module's keys to the list in `visualizer_screen._applyRemoteConfig` — one line
per module. Right now the list is `FlashLimiter.configKeys` and `grid_*` joins it in phase 3.

> Verified on 1.6.1 (session `2240e19d`, 2026-09-13): `remote_cfg` carried `k: 423, n: 22` and
> **no `miss` field at all** — every declared key existed. That is the first end-to-end proof
> the mechanism reports the truth rather than silence.
>
> **Expect `miss: [brt_dwell_ms, brt_hysteresis, brt_level_low, brt_levels, brt_ramp_ms,
> brt_stepped, brt_write_eps]` on the next build**, until the brightness-steps migration is
> applied. That is the mechanism working, not a fault.

The keys are of **two kinds** and both must be checked:

1. **The `DspParams` registry** — all 136 keys have their own column (verified 2026-07-26).
   Verification: compare `information_schema.columns` with the keys from `lib/core/dsp_params.dart`.
2. **Module keys, read bypassing the registry** — the module takes them straight from the raw cfg map in
   its own `applyRemoteConfig()`. A generator that walks the registry **does not see** them. There were
   83 such keys without a column, i.e. hard-locked; added 2026-07-26 (`toa_*`, `tg_*`, `bdm_*`,
   `bc_bias_*` gains, `se_color_min_gap_*`, `se_stride_*`, `se_rms_gate_*`, `se_watchdog_*` …).
   Verification: `grep -rhoE "cfg\['[a-z0-9_]+'\]" lib` minus the existing columns.

**Prod (`imnamasuyayjhpnujrdj`) is fully synchronized** (verified 2026-07-27, columns
recounted 2026-08-14): `beta_dsp_log.clarity` exists, `clar_icon_*` exist, the trigger
`beta_dsp_log_append_arrays()` covers all 58 fields (0 missing). Nothing is needed for testing.

Since 2026-08-14 the `dsp_config` table (v2, JSONB) also exists. A new key there does **not** need a
migration — but add a column in v1 anyway if you want the webapp to see it.

**Beta (`opgnspbhyatctxbtwpkx`) is paused and currently cannot be started** — the organization is
under free-plan restrictions (`"This organization is currently under service restrictions"`).
That is why the five migrations from 2026-07-26 have not been run there and cannot be. This is not a blocker: all testing
runs on prod (`dart_defines/prod.json`). When/if beta thaws, the order is:
`clarity_column` → `append_trigger_all_columns` → `clar_icon_columns` →
`unlock_remaining_registry` → `unlock_module_cfg_keys`.

**Migrations do not have to be pasted manually.** Supabase MCP reaches prod; for any project in the organization
the SQL goes through the Management API with a personal token (`sbp_…` in `~/.claude.json`):
`POST https://api.supabase.com/v1/projects/{ref}/database/query` with `{"query": "…"}`.
Note for this environment: `curl` fails here with error 43 if you use the `-w` flag.

---

## Special cases

### A new array column in `beta_dsp_log` must go into the trigger

Telemetry is written out in chunks during the session. The trigger `beta_dsp_log_append_arrays()` **appends** the chunk to
the existing array; a column the trigger does not list is **overwritten** by a plain UPDATE. The result is an
array that contains only the last chunk and is offset relative to `bpm`/`rms`/`swap_count`.

That is how 27 columns silently logged wrong data until 2026-07-26. When you add a column, add it also
to the trigger — in `bootstrap.sql` and in the migration. Helpers: `float_arr_take`, `int_arr_take`,
`text_arr_take`, `jsonb_take`. Narrow types (`real[]`, `smallint[]`) pass through with a cast.

### `clar_icon_*` is not in the registry

`clar_icon_enabled`, `clar_icon_good`, `clar_icon_bad` are read **directly from the raw cfg
map** in `visualizer_screen._applyQualityIconConfig()`, not via the `DspParams` registry. That is why the
generated migration for the registry did not cover them and the sound-quality icon was never switchable.
The columns have been in production since 2026-07-26 (all NULL).

If you add a similar key that is read bypassing the registry, add it **manually** to `bootstrap.sql` —
the generator will not see it.

### `drop_band_combo`, `bl_symmetry_guard` — drop recovery and color symmetry (Issue 45)

Configured in `dsp_config.params`. Clamped numeric flags (`>= 0.5` = on, range 0.0..1.0). Registered in `DspParams`.

| key | default | proposed B arm | what / telemetry |
|---|---|---|---|
| `drop_band_combo` | 0.0 | 1.0 | Fuses band 0 (20–60 Hz) and band 1 (60–250 Hz kick fundamental) in `AudioAnalyzer` for `MusicalSectionDetector` and `DropRecoveryController`. Overcomes severe mobile microphone low-frequency attenuation (< 80 Hz) so post-breakdown drop impacts fire reliably. |
| `bl_symmetry_guard` | 0.0 | 1.0 | In `BarCadence`, pushes `_nextMs` forward by $\ge 0.85 \times \text{period} - \text{lead}$ and resets stride counter on any external swap (`blh`, `wk`, `wd`). Eliminates rapid sub-beat bounce back to Color 1 and guarantees 50/50 display symmetry. |

### `fe_stride_bar_lock`, `pe_stride_bar_lock` — bar-locked effect stride (Issue 126, 1.0.0+160)

Configured in `dsp_config.params` (parsed directly by `FlashStride` and `PulseEffectV2`, logged as `fesl` / `pesl` in `remote_cfg`).

| key | default | clamp | proposed B arm | what / telemetry |
|---|---|---|---|---|
| `fe_stride_bar_lock` | 0.0 (OFF) | >= 0.5 | 1.0 | Locks Flash stride switches to bar downbeats after a stable hold (`fe_stride_hold_ms`) with ±4 % BPM hysteresis around stride thresholds (1↔2, 2↔4). Eliminates mid-bar 3-beat and 5+-beat stride hops (`s3`, `s5plus`). |
| `fe_stride_hold_ms` | 4000 | 0..20000 | 4000 | Minimum ms a new Flash target stride must hold continuously before switching at the next downbeat. |
| `pe_stride_bar_lock` | 0.0 (OFF) | >= 0.5 | 1.0 | Locks Pulse sharp-mode stride (1↔2 around 140 BPM) to bar downbeats after `pe_stride_hold_ms` with ±4 % BPM hysteresis (`134.4..145.6`). Eliminates uneven rhythm on 138–142 BPM wobble. |
| `pe_stride_hold_ms` | 4000 | 0..20000 | 4000 | Minimum ms a new Pulse target stride must hold continuously before switching at the next downbeat. |

### `bl_pr_pll`, `shc_nat_phase_bias_ms` — PLL anti-phase & native phase bias (Issue 127, 1.0.0+161)

Configured in `dsp_config.params` (parsed by `PhaseResolver` and `ShowClock`, logged as `bprp` / `shnp` in `remote_cfg`).

| key | default | clamp | proposed B arm | what / telemetry |
|---|---|---|---|---|
| `bl_pr_pll` | 0.0 (OFF) | >= 0.5 | 1.0 | Extends `PhaseResolver` (`bl_pr`) to take sole ownership of 180° anti-phase when `liveSrc == 'pll'` in `ShowClock` (bypasses `bc_antiphase` on `'pll'`, `phaseOnly: true` snap). Targets the remaining 31.6 % anti-phase on `src_nat >= 0.5` windows. |
| `shc_nat_phase_bias_ms` | 0.0 (OFF) | -60..60 | 25.0 | Additive grid-phase advance (ms) applied in `ShowClock._run()` only when `a.bpmSourceIsNative` is true. Positive bias moves `grid_beat` earlier and shifts `hoffr50` (`t_onset - grid_beat`) positive from `-24..-40 ms` toward `0 ms` across all 3 effects. |

### `smc_*` — one clock for all effects (issue-175, `single_master_clock.dart`, 1 from build 190)

`smc_enabled` (0) also turns on what belongs to it: the tracker's 4 s wait before it leaves a held
tempo, the held start, 360 ms between flashes of any kind, Pulse's slow ring without a beat.

| Key | Default | Range | Meaning |
|---|---|---|---|
| `smc_slew` | 0.25 | 0.02–0.5 | How fast the shown beat moves to the filtered one |
| `smc_r_phase` | 0.001 | 1e-5–0.1 | Doubt in a reading's beat position |
| `smc_r_tempo` | 0.012 | 1e-5–1 | Doubt in a reading's tempo |
| `smc_sigma_w` | in code | 0.005–0.15 | How much the tempo may drift |
| `smc_kicks`, `smc_r_kick` | 1, 0.0035 | | Kicks correct the beat between readings |
| `smc_screen_lead_ms` | in code | 15–110 | Screen lead |
| `smc_torch_hal_ms` | in code | 20–180 | Torch switch-on time until it is measured |

`bml_hold_dwell_ms` (0) is at least 4000 while `smc_enabled` is on.

### `scg_enabled`, `ube_enabled` — calm without a beat, wide brightness (issue-177, 1 from build 190)

Both need the shared state (`sst_enabled`). Levels and times are in code, on purpose.

| Key | Default | Meaning |
|---|---|---|
| `scg_enabled` | 0 | `SpeechCalmGate`: no beat = no colour or torch change, brightness breathes; doubtful beat = a change every four beats; no forced change (watchdog and the like) without a beat |
| `ube_enabled` | 0 | Painted brightness on three levels (about 8, 25 and 55 % of the panel's light) and a short peak at 100 %, led by the shared state. Runs for a solo screen or a host that opened the show without guests; while guests are in, it paints the same light as their panel number. Host alone: a sudden hit (`ShowState.punch`) glides the screen to full and back (not in Comfort mode; needs `smc_enabled`) |

`ums_enabled`, `stc_enabled`, `hmt_enabled`, `hcg_enabled` no longer lead anything while the shared state is on.

### Microphone meter calibration

The thresholds in `_SignalMeter` and the defaults in `soundQuality()` are calibrated on the **measured**
starvation knee (54 302 telemetry windows, 2026-07-26), not on manually chosen values:

| rms | share of dead windows |
|---|---|
| 0.0057 | 50 % |
| 0.0090 | 35 % |
| 0.0141 | 7 % |
| 0.0178 | 4 % |
| 0.0563 | 0.7 % |

Above ~0.018 the swap density is flat (2.4 → 3.1 per 2 s), which is why we saturate there.
Current thresholds: `_floor 0.009 / _mid 0.0127 / _strong 0.018`; `soundQuality` 0.009 / 0.018.

---

`native_audio_fast_restart` (issue-176, iOS, default 0, not in the live row): restart the
microphone after 1 s without frames instead of after the 4 s watchdog; never during a call.

## Procedure for changing the configuration

1. Check that the column exists in the target database at all. If not → write a migration in `supabase/`.
2. If the value must hold on an already released APK, or if the column is among those written by
   `upsertDspVersionConfig`, publish it through **v2** (`dsp_config.params`).
3. **One lever at a time.** Write down the revert line in advance.
4. Write an entry in [CHANGELOG.md](CHANGELOG.md): what, why, which metric must move and in which direction.
5. After the measurement: keep or revert — and write that down again. Refresh the tables in this document.

The revert line is always of the form:

```sql
update dsp_version_config set <key> = null where app_version = '<version>';
-- or, for v2:
update dsp_config set active = false where id = <id>;
```

A query that prints the current state of any version:

```sql
select e.key, e.value::text
from public.dsp_version_config t, jsonb_each(to_jsonb(t)) e
where t.app_version = '1.4.7'
  and e.value <> 'null'::jsonb
  and e.key not in ('app_version','first_seen_at','notes')
order by e.key;
```

## Start and no-beat gate (audit 190, all off by default)

| key | default | range | what |
|---|---|---|---|
| `smc_no_model_hold_ms` | 2500 | 2500..5000 | how long the start waits for the model's first word |
| `smc_start_fold_bpm` | 0 (off) | 140..200 | the show does not start above this; half is taken. On also: the start waits (10 s at most) for steady hits (`TempoSureness` >= 0.6) |
| `scg_first_hold_ms` | 300 | 300..20000 | how long before the first sure beat the gate waits to hold |
| `scg_open_conf` | 0 (off) | 0.5..0.99 | the model alone this sure for 1 s ends a hold |
| `fe_torch_follow` | 0 (off) | 0/1 | Flash: torch strength follows the music: 12.5 % quiet, 25 % usual, 50 % loud, 100 % peak; while lit, a sudden hit (1.5x the last seconds, 1.2x the music, 1.15x the loudest of the last 4 s, at most 1/s) raises it to 100 % until off |
| `fe_fast_double` | 0 (off) | 0/1 | every beat also when the model names twice the shown tempo, loud and long (needs `fe_fast_pace`) |

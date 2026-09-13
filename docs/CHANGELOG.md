# Changelog

What we changed, when and why. **Every behaviour change gets an entry — even if it is only
a value change in `dsp_version_config`.** The current configuration state is in
[DSP_CONFIG.md](DSP_CONFIG.md).

Entry format:

```
### YYYY-MM-DD — short title
**What:** …
**Why:** …
**Flag / key:** …
**A/B expectation:** which metric, in which direction
**Revert:** command or commit
**Outcome:** (fill in after the measurement) kept / reverted / still measuring
```

---

## Commit state

> **Resolved 2026-07-28/29.** The backlog described below is committed: `561ffe7` (release 1.4.0,
> 101 files) and then the branch `fix/1-4-0-field-followup` with `540df00`, `fd34c97`, `7f623c3`,
> `3485aa3`, `89b32ee`, `ff4a623`. No PR is open — `gh` is not logged in and the GitHub MCP returns
> `Bad credentials`; the branch is pushed and waiting for a click.
>
> *Previous state (historical):* the last commit was `d1260fc` (1.3.0, 2026-07-16),
> and everything else was sitting in the working tree. **That was the reason nothing was
> written down anywhere about what had changed.** The entries for that period are backfilled from
> migration names and the git state; where the "why" is missing, it was lost.
>
> Deliberately **not** committed: `.swarm/`, `ruvector.db`, `docs/*.docx` (personal),
> `prod.bat`.

### 2026-09-13 — baseline telemetry for the metronome rework: `swap_interval_cv`

**What:** New pure helper `swapRegularity()` in `session_event_logger.dart` and three
fields in every `beat_sample`: `swap_interval_cv` (σ/μ over swap-to-swap gaps in the
window), `grid_jitter_p95` (nearest-rank p95 of |gap − median|, ms), `grid_drought`
(gaps past 1.25 × median, emitted only when non-zero), plus `swap_gap_n`. Absent below
5 gaps in the window. Measurement only — no behaviour change, no flag, no migration:
`_swapGapsMs` already collected the gaps and only fed the `sgap` histogram.

**Why:** `swap_interval_cv < 3 %` is the headline target for phase 4, and it could not
be computed from any existing field data. `gap_p05`/`gap_p50` are built from
`_visualGapsMs`, which counts brightness pulses as well as swaps. If the metric shipped
in the same build as `GridEngine` there would be no A arm at all — every field evening
run without it is a lost baseline sample, which is why this goes out first.

**Nominal is the window median, not a configured interval** — there is no epoch to
compare against yet, and the definition keeps working unchanged once there is. Two
readings to know: a bimodal window (half the gaps one beat, half two) reports a high
`cv` and **zero** drought, and a uniformly-wrong-but-even cadence reports `cv` 0
(rate is `ev_s`/`sgap`'s job; this measures evenness).

**Flag / key:** none — telemetry only.

**A/B expectation:** on the current code, well above 3 %. Baseline query and the
reading rules are in `docs/lighting/QUERIES.md` Q10; segment by battery state (Q9,
gap floors scale ×1.5/×2.5 under damping — gap G-17).

**Revert:** commit only.

**Outcome:** still measuring — needs one field build to produce the A arm.

### 2026-09-13 — phase-3 prerequisites: missing-key reporting, metric caveats, golden generator

**What:** Five small pieces, all measurement or tooling, no visual behaviour change.

1. **`cfg_missing_keys`** — new pure `missingConfigKeys()` in `dsp_params.dart`; each
   module declares a `configKeys` list (`FlashLimiter.configKeys` first) and
   `remote_cfg.miss` names any the server did not deliver. A null column counts as
   missing, a delivered `0` does not.
2. **`grid_jitter_max`** alongside `grid_jitter_p95`. Nearest-rank p95 *is* the maximum
   below n ≈ 20, so a single "< 25 ms" target silently means two different things
   depending on window size. Both are published so the reader can see which is which;
   the target applies to windows with `swap_gap_n >= 20`.
3. **`cad_chg`** — windows containing a colour-stride change are marked. Such a window is
   bimodal by construction and reports a large `swap_interval_cv` for a correct reason.
   Marked, never dropped: filtering is the reader's decision. Becomes an epoch change
   under `GridEngine`.
4. **`fol_stale`** — longest stretch in the window that a group client sat in follower
   mode with no fresh host packet. Measurement for Q-4 only.
5. **`tool/generate_golden_audio.dart`** — ten deterministic synthetic sources for the
   golden corpus. WAVs are gitignored (36 MB) and regenerated on demand.

**Why:** `basic_*` never ran in the field because the columns were never created and
nothing said so; `fl_*` is in exactly that state right now. Item 1 makes that visible
before `GridEngine` adds eight more keys. Items 2 and 3 are corrections to the baseline
metric found before the baseline was captured, which is the only time they are free.

**Q-4 deliberately NOT fixed.** Under `GridEngine` the correct behaviour for a client
past the 30 s coast is "carry the epoch on, then fall back to a local `GridEngine`", not
"switch to the reactive path we are deleting". Fixing it now would implement a transition
onto a doomed path behind a flag we would then remove. Measure first: if `fol_stale`
never approaches 30 s in the field, waiting costs nothing.

**Known limit of the golden corpus:** synthetic material has no room, no recording chain
and effectively infinite SNR, so the SNR gate, AutoGain and the noise-floor estimator are
never exercised. Pink noise is explicitly **not** an applause substitute — applause has a
high-variance flux envelope full of transients, stationary noise does not, so a clarity
estimator calibrated against the latter would accept the former. `crowd_noise_30s.wav`
adds a Poisson clap train to get closer, and is still only a "loud, broadband, no beat"
negative control. Real recordings remain required for §16.9.

**Flag / key:** none — telemetry and tooling only.

**A/B expectation:** `remote_cfg.miss` should list `fl_delta_l`, `fl_enabled`,
`fl_max_per_s` until the migration runs, and be absent afterwards. That is the
mechanism's own first test.

**Revert:** commit only.

**Outcome:** still measuring.

### 2026-09-13 — photosensitivity: WCAG floor raised to 334 ms, `FlashLimiter` dark-launched

**What:** Four changes, all from the lighting audit (`docs/lighting/ANALIZA.md` §4, §8.1–§8.3):

1. **The 250 ms anti-strobe floor became 334 ms** in five places —
   `visualizer_effects.dart` `_absoluteMinSwapGapMs` (now
   `VisualStateMachine.kPhotosensitivityFloorMs`, `static const`, no longer claiming to be
   remote-tunable), `swap_color_gate.dart`, `unified_beat_chain.dart` (default + doc) and
   `textural_novelty.dart`. The comment asserting that a colour swap carries "no luminance
   change" is replaced by the measured ΔL table.
2. **A code floor under `se_beat_refractory`** — new pure `absoluteFloorBlocks()`, called from
   `_commitUnifiedSwap`, `_commitTexturalSwap` and `_commitWatchdogSwap`. Rejections log
   `blocks.abs`. The first swap of a session (`_lastColorSwapMs <= 0`) stays exempt so
   power-on still lights the show.
3. **`FlashLimiter`** (`lib/features/visualizer/flash_limiter.dart`, new) — sliding 1 s window
   over WCAG general flashes, wired as the last step of the render chain in
   `visualizer_painter.dart`. Dark launch, `fl_enabled = 0`. Rejections log `blocks.fl`.
   The custom colour picker now also refuses `R/(R+G+B) >= 0.8` at pick time
   (`settings_screen.dart` `_setActiveColor`).
4. **`paint()` gets the real inter-paint delta.** The painter was handed `_frameTimeMs`, the
   ticker delta (~16.67 ms), which is stamped above the idle-throttle `return` — so animation
   state advanced 16.67 ms per *paint*, not per vsync, and ran ~15× slow at the basic-style
   4 fps idle floor. Now measured from `_lastRepaintUs`, clamped to 1000 ms.

**Why:** There was no global flash limiter — seven independent per-branch thresholds, none
counting across a window, two inert on the live config. Field telemetry measured the
consequence: **4 colour swaps in 879 ms** on the Rush palette (ΔL 0.395, full screen) on
1.4.9, 8 separate occurrences, and 3 in 659 ms on 1.5.1. WCAG 2.3.1 allows 3 per second.
The 250 ms floor was priced on a claim that is false for four of six shipping palettes:
Mono ΔL 1.000, Volt 0.630, Glam 0.413, Rush 0.395 (Surf 0.093, Barça 0.008).

**Flag / key:** `fl_enabled` (0 = dark), `fl_max_per_s` (clamp [1,3]), `fl_delta_l`
(clamp [0.02,0.50]) — `supabase/dsp_config_2026_09_13_flash_limiter_migration.sql`.
Changes 1, 2 and 4 are not behind a flag: 1 and 2 are the code-level safety floor the
`se_beat_refractory = 0` incident showed cannot live in the database, and 4 is a time-base
correctness fix that is invisible in production (`se_pulse_gain = 0` on every shipped
version, so the only consumer never runs).

**A/B expectation:** `swap_burst` with n ≥ 4 → 0. Total swaps/beat moves < 2 % (bursts are
rare: 23 across 3 sessions on 1.5.1). `blocks.abs` should be ≈ 0 in normal operation — if it
is not, there is a swap path we have not found. `blocks.fl` should be 0 once the grid engine
lands; a correct grid never asks for a swap inside 334 ms.

**Known consequence:** at 180 BPM the beat is 333 ms, so colour-per-beat is now refused at
that tempo. The stride logic already runs stride ≥ 2 above ~115 BPM
(`_strideBandMinMs = 560`), so the visible cadence does not change — what changes is that no
path can talk its way past 3 Hz.

**Deliberate exception to "nothing ships without a flag" (rule 5), recorded on purpose
rather than left as a silent breach.** Three of the changes above are unflagged:

* items 1 and 2 (the 334 ms floor and the code floor under `se_beat_refractory`) are the
  code-level safety limit whose entire point is that a config row cannot remove it — a
  flag would reintroduce the failure it exists to prevent;
* the saturated-red rejection in the **custom colour picker** is live behaviour with no
  flag. Approved knowingly by the owner: it is a safety guard that fails closed, it sits
  in the settings UI rather than in the light engine, and WCAG 2.3.1 prohibits flashing
  `R/(R+G+B) >= 0.8` outright — no rate limit makes it safe, so there is nothing for an
  A/B arm to compare. The user-visible effect is that a deep-red custom colour stops at
  the same silent haptic wall the existing too-similar guard already uses;
* item 4 (the paint delta) is unflagged because it is unobservable in production —
  `se_pulse_gain = 0` on every shipped version.

`FlashLimiter` itself, the one change that alters what the light engine draws, **is**
behind `fl_enabled` and ships dark.

**Revert:** `update public.dsp_version_config set fl_enabled = 0 where app_version = '<v>';`
for the limiter. Items 1, 2, 4 and the picker guard revert only by commit.

**Outcome:** still measuring — ships dark, awaiting the next field build.

### 2026-09-13 — a retired arm was live again: `native_superflux_enabled` back to 0

**What:** `native_superflux_enabled` set to **0** on the 1.4.9, 1.5.0, 1.5.1 and 1.5.2 rows.
Config only, no build.

**Why:** The flag is in `docs/ab_flags.md` under *Retired (tested, failed, we do not repeat
it)* — killed on 1.2.3 and again on 1.4.1 (2026-07-29). It was live again on the 1.4.9+
rows and arrived in the field on 2026-09-12, where it reproduced the retired signature a
third time (same phone, same source, sessions > 2 min, 09-06 / 09-07 / 09-08 → 09-12):

| | 09-06 | 09-07 | 09-08 | 09-12 |
|---|---|---|---|---|
| `good_ratio` | 0.403 | 0.412 | 0.397 | **0.262** |
| bpm_jump / min | 0.20 | 0.29 | 0.25 | **0.59** |
| `avg_bpm_conf` | 0.818 | 0.829 | 0.813 | 0.792 |
| `osf_avg` | 0.33–0.41 | 0.31–0.39 | 0.24–0.30 | **0.10–0.20** |

The 1.4.1 kill measured 0.43 → 0.335 and 0.38 → 0.67 jumps/min for the same two metrics.
The apparent onset-contrast gain (p90/p50 1.53 → 2.43) is the artifact, not the benefit:
the OSF is divided by a running max, so p90 sits at 0.99 in all 20 sessions and halving the
median raises the ratio without anything getting sharper.

**Flag / key:** `native_superflux_enabled = 0` on 1.4.9 / 1.5.0 / 1.5.1 / 1.5.2. Android
only — iOS never read the key. In
`supabase/dsp_config_2026_09_13_report_metrics_migration.sql`.

**A/B expectation:** the next session returns to `osf_avg` 0.25–0.40, bpm_jump ≤ 0.3/min and
`good_ratio` ≈ 0.40 on the absolute gate. If `good_ratio` does not recover, the arm was not
the cause and the relative gate (same day, below) says so independently.

**Revert:** `update dsp_version_config set native_superflux_enabled = 1 where app_version =
'1.5.2';` — only with a reason the three kills did not cover.

**Outcome:** still measuring.

### 2026-09-13 — the report was measuring the ruler, not the room

**What:** Four telemetry corrections. No DSP or visual behaviour changed.

1. **`swap_count` now counts every visible colour flip.** It used to be incremented only
   inside the three reactive `_commit*` paths in `SwapEffect`. A group host runs with
   `followerMode = _gridActiveHost`, which returns out of `onAnalyzedAudio` before any of
   them, so the host grid, the follower path, the basic show and the legacy `onAudio` path
   all flipped the colour without reporting. Counting moved to the single assignment site
   (`SwapEffect._showing`), which every path goes through; a write that changes nothing
   (two grid boundaries in one frame, the basic show rewriting the same value every frame)
   is not counted.
2. **`good_ratio` can be anchored to the session's own OSF scale** (`sr_osf_gate_rel_k`,
   dark launch, 0 = off). The native OSF is divided by a running max, so it measures
   contrast and has no fixed scale.
3. **The `freeze` finding is gone.** `freeze_pct` is `bpm_conf < 0.28 && energy > 0.25 &&
   clock != locked` — the `lock_lost` condition sliced differently, and it says nothing
   about the screen. The field stays in the report; only the finding is removed.
4. **`app_sessions.app_build` + `remote_cfg` `k`/`h`.** The build number separates builds
   that report the same `app_version`; `k` is the number of keys the server sent and `h` an
   FNV-1a fingerprint of all key=value pairs, so two sessions that ran the same config are
   identifiable without enumerating flags by hand.

**Why:** The 2026-09-06…09-12 window (20 sessions, SM-G780G) produced three findings that
were all measurement artifacts. `swap_drought` reported 2830 s of "no visual swap while
music playing" in two group sessions that logged 2695 and 859 `grid_swap` events —
the single highest-severity issue in the window, against a working show. `good_ratio` fell
0.40 → 0.25 on 09-12 when `native_superflux_enabled` arrived: SuperFlux diffs against the
max-filtered previous frame, so the energy between onsets dies and the whole max-normalised
scale shifts — `osf_avg` 0.31–0.39 → 0.10–0.20, beat-OSF p50 0.59 → 0.41 with p90 unchanged
at ≈0.99. Onset contrast (p90/p50) went 1.53 → 1.79 → 2.43; the detector improved and the
metric reported a regression. `freeze` fired 33 times over 10 sessions against a render
pipeline that was clean throughout (frame p95 16.7 ms, jank 0). And six of the 09-12
sessions reported `app_version` 1.4.9 while running the 1.5.x pipeline, which put a new
build's numbers into the old build's baseline and cost the first two hours of the analysis.

**Flag / key:** `sr_osf_gate_rel_k` (new column, 0–3, Dart default 0.0 = off; set to **1.0**
on 1.5.2). New column `app_sessions.app_build`. Migration
`supabase/dsp_config_2026_09_13_report_metrics_migration.sql`.

**A/B expectation:** `report.beat.good_ratio` on 1.5.2 lands at **0.57–0.61** instead of
0.21–0.35, and stops moving when an onset-function flag moves — measured over 09-06/07/08/12
the k = 1.0 metric reads 0.594 / 0.598 / 0.573 / 0.607 while the absolute one reads
0.407 / 0.404 / 0.389 / 0.251. Group and client sessions report `swap_count > 0` and their
`swap_drought` findings drop to zero. `findings` no longer contains `freeze`.
`report.beat.good_gate` says which gate produced the number.

**Revert:** `update dsp_version_config set sr_osf_gate_rel_k = 0 where app_version = '1.5.2';`
restores the absolute gate. The counting, the finding removal and the two identity fields
are code — revert the commit.

**Outcome:** still measuring.

### 2026-09-12 — 1.5.0: the refractory was eating the colour, the native tempo was running fast

**What:** Version 1.4.9+38 → **1.5.0+39**, four changes.

1. `se_beat_refractory` 0.9 → **0** on the live 1.4.9 row (config only, no build).
2. `cm_target_ms` 540 → **950** on the same row.
3. `NativeOctaveGuard` gains a native-HIGH test, `noct_high_ratio` (dark, 0).
4. A parked phase-guard swap no longer pays the beat refractory twice, and the
   downbeat attribution in `_logPhase` is corrected.

**Why:**

*(1)* The owner reported the visual standing still for minutes on very clear
music. Detection was fine — the clock was locked at conf 0.85 for most of
session `da0dee20`. The flag met its own documented kill condition from
[ab_flags.md](ab_flags.md): `blocks.rf` 862 against `blocks.rfp` 82, a 10.5×
ratio, i.e. colour was being eaten rather than flash. The phase guard parks a
mid-beat FIRE and fires the substitute brightness pulse, which stamps
`_lastVisualEventMs`; the parked colour then commits at the next grid edge
~0.5 beat later — inside the 0.9-beat window — and `_commitUnifiedSwap`
returned early *after* `_pgPending` had already been cleared, destroying the
intent instead of deferring it. 889 parked, 862 killed = 97 % loss. Surviving
swaps 437 of 1311 beats = 0.33/beat, and with `se_pulse_gain` = 0 the 920
pulses painted nothing, so the screen changed about once every three beats.

*(2)* With the colour flowing again the owner asked for one change per two
tempo beats with equal gaps. `targetStride` is `round(cm_target_ms / beatMs)`,
so 540 rounded to 1 across the whole 85–155 BPM band. Note for future reading:
`blocks.pg` ≈ beats means nearly every metronome swap is parked and then
commits with `path: null`, which logs as `uc` — the `cm` count in telemetry
badly understates who owns the cadence.

*(3)* Session `8509c4eb`, 119 locked windows: 16 disagreed by more than 15 %
between `dbpm` and `avg_bpm`, 13 of them with `src_nat` > 0.5, and the
direction was **native HIGH 14, native LOW 0**. Nothing could see it — the
guard's three tests are one-sided native-LOW, `HalfTempoGuard` only looks above
`htg_min_bpm` (160) and only folds ×0.5 against a measured ×0.65 at 129 BPM,
and the arbiter's exits need native weak or stale while it was confident (0.85)
and live. Worst episode: from t = 880 s the Dart histogram sat at 82–84 BPM for
six consecutive windows while the grid stayed pinned at exactly 128.7 — the
native PLL carried the previous song's tempo across a track change for a minute.

*(4)* `sdb` was an artifact. Swaps commit with a fire lead, so 2451 of 2677
(91.6 %) land in grid phase 0.75–1.0, where `BeatClock.beatInBar` still carries
the PREVIOUS beat's label; a swap landing exactly on the downbeat was therefore
filed as beat 3 of the bar before it. A stride-2 cadence in 4/4 can only score
0 % or 50 %, so the measured 2.9 % was never a musical fact — and the same
artifact sits under the older "0.6 % of swaps hit a downbeat" reading.

**Flag / key:** `se_beat_refractory` = 0, `cm_target_ms` = 950 (both live on
1.4.9 and carried to 1.5.0); `noct_high_ratio` = 0.20 on the **1.5.0** row only
— 1.4.9 does not carry the code. `swapOnDownbeat` and the parked-swap bypass
have no flag: the first is telemetry-only and the second restores the phase
guard's documented intent, with `se_phase_guard_enabled` = 0 and
`se_beat_refractory` = 0 as the two existing kill switches.

**A/B expectation:** `blocks.rf` → 0 and swaps/beat 0.33 → ~1.0 *(confirmed in
`b37f57c5`)*; then swaps/beat → ~0.5 with `gap_p50` ~900 ms *(confirmed in
`8509c4eb`: 0.51/beat at 128.7 BPM, 1.07 at 90 BPM)*. For `noct_high_ratio`:
in windows with `dbpm/avg_bpm` < 0.8, `src_nat` falls toward 0 and `avg_bpm`
converges on `dbpm` within about one window instead of six; sessions without
such a window must be unchanged in `bpm_jump`, swaps/beat and `sphase`. `sdb`
and `sob` are **not comparable across this version boundary**.

**Revert:** `se_beat_refractory = 0.9`, `cm_target_ms = 540`,
`noct_high_ratio = null`.

**Outcome:** (1) and (2) kept — confirmed in the field the same day. (3) and (4)
still measuring, they need the 1.5.0 APK.

---

### 2026-09-05 — the phase guard is actually turned on this time

**What:** `update public.dsp_version_config set se_phase_guard_enabled = 1 where app_version = '1.4.9';`
applied to prod and verified by reading the column back. Config only — no code, no APK. This is the
change the 2026-08-17 entry claimed to have made and did not.

**Why:** a `select` on 2026-09-05 returned `se_phase_guard_enabled = 0` on 1.4.7, 1.4.8 and 1.4.9,
so every field session since 2026-08-14 ran with no guard. `blocks.pg` is 0 in all 33 of them,
which had been read as evidence about the code rather than evidence the flag was off.

**Flag / key:** `se_phase_guard_enabled = 1`. `se_phase_guard_prox` left at **0.15**,
`se_lead_target_early_ms` left at **90** — one lever at a time, and the lead is a dead lever
(r = 0.049 against the late share over 33 sessions).

**A/B expectation:** `blocks.pg` becomes non-zero for the first time. The commit window at prox
0.15 is ±83 ms at 108 BPM, so roughly a third of swaps — the ones currently in bins 0 and 6 — defer
to the next grid edge instead of committing where they land. Expect swaps/beat to fall from ~1.08
toward every-other-beat and the `swap_quality` histogram to pull in toward the centre bins.
`freeze_escapes` must stay 0; if `wd`/`tx` rise, 0.15 is too tight and the first move is
`se_phase_guard_prox = 0.25` (the Dart default), not switching the guard back off.

**Watch for the 2026-07-30 failure mode:** back then the guard blocked the *right* beats because a
half-tempo grid put the real beat at phase 0.5. `noct_enabled = 1` since 1.4.7 is what fixed that,
so the precondition is gone — but if the visual goes wooden, this is the thing to suspect.

**Revert:** `update public.dsp_version_config set se_phase_guard_enabled = 0 where app_version = '1.4.9';`

**Outcome:** still measuring — needs one field session.

### 2026-09-05 — the swap-commit window becomes asymmetric

**What:** `commitWindowHit(phase, prox, proxLate)` in `visualizer_effects.dart` splits the phase
guard's commit window into a leading half (`se_phase_guard_prox`, unchanged) and a trailing half
(`se_phase_guard_prox_late`, new). `phaseGuardDefers` and `phaseGuardCommitDue` take the trailing
half as an optional argument; null keeps the symmetric window and is byte-identical to 1.4.9.
Code only — the key is unset, so nothing changes until it is written on a row.

**Why:** owner report on the 2026-08-18 field session, "dela super, samo čisto malo zamuja".
`swap_quality` on 1.4.9 shows 1–2 % of swaps within ±15 ms of the beat and **16–18 % later than
+60 ms**, `off_mean` −30.6 / −45.2 ms. The distribution is bimodal, so this is not a shifted lead:
most swaps are designed early (lead ≈ 74 ms), and a second hump sits well past the beat. The
symmetric window is what admits it — a swap that misses the leading edge may still commit a
quarter beat late, 139 ms at 108 BPM, against the ~40 ms at which a late colour becomes visible.
Early is not seen, late is; the two halves should not be equal.

**Flag / key:** `se_phase_guard_prox_late`, clamped [0.0, 0.45], Dart default null. B arm **0.12**
(67 ms at 108 BPM). Migration `supabase/dsp_config_2026_09_05_phase_guard_prox_late_migration.sql`.

**Value chosen from the distribution, 33 field sessions:** the late share is material-dependent,
not constant — bin 6 runs 7–38 % and correlates with input level (`avg_thresh` r = +0.56,
`clarity` r = +0.44), so the loud clean sessions are the late ones. 0.05 would have deferred up to
a third of all colour changes in the worst session. 0.12 × 555 ms = 67 ms lands on the bin-6 edge:
it clips exactly the population already measured as too late and leaves +15…60 ms alone.

**Not paired with a lead change:** over the same 33 sessions the effective lead swings 30–121 ms
while its correlation with the late share is **r = 0.049**. `se_lead_target_early_ms` does not move
this outcome and was left at 65.

**A/B expectation:** `swap_quality` bin 6 falls toward single digits; `blocks.pg` is non-zero for
the first time (0 in every session so far — 97 % of swaps commit on the ColorMetronome path, which
did not reach the guard before this change); swaps/beat may drop from ~1.08 toward every-other-beat,
which rule 6 allows. `freeze_escapes` must stay 0 and `wd`/`tx` must not rise — if they do, the
trailing half is too tight.

**Revert:** `update public.dsp_version_config set se_phase_guard_prox_late = null where app_version = '1.4.9';`

**Outcome:** still measuring — needs an APK with this change plus one field session.

### 2026-08-17 — the mid-beat phase guard goes back on (the 2026-07-30 risk came true)

> **NEVER LANDED — verified against prod 2026-09-05.** `select` on `dsp_version_config` returns
> `se_phase_guard_enabled = 0` and `se_lead_target_early_ms = 90` for 1.4.7, 1.4.8 and 1.4.9. The
> UPDATE described below was not applied. All field data since is a **no-guard** baseline, and the
> 2026-08-17 experiment is still pending. Nothing below this line was measured.


**What:** on the **1.4.9** row `se_phase_guard_enabled` **0 → 1** and `se_lead_target_early_ms`
**90 → 65** (back to the value the field actually ran on). Config only — no code change, no APK.

**Why:** "it is not consistent, it lags and it rushes, and it does not hit every beat" is not a mean
offset, it is a *spread*. Session `3dfdf2f2` (2 h, SM-G780G, 1.4.9, lead 65, `cm_min_gap_frac` 0.75)
measured at the swap commit, over 687 locked 10 s windows:

| measurement | value |
|---|---|
| `sphase` mass in bin 7 (just before the beat, where the lead puts it) | 46 % |
| `sphase` mass in bins 1–5 (mid-beat) | 33 % |
| `swap_quality` inside ±15 ms of the grid beat | 2.3 % |
| `swap_quality` earlier than −60 ms / later than +60 ms | 30 % / 26 % |
| swaps from the `cm` path (vs `uc` 311, `wd` 27, `tx` 16, `ucm` 0) | 8577 of ~8930 |

So the rescue paths are innocent and this is not over-firing at the edges. The mid-beat mass is also
not random jitter: thresholding windows at >60 % mid-beat gives **61 episodes, mean 4 windows (~40 s),
max 9 (~90 s)** — the visual sits off the beat for tens of seconds at a time and then comes back.
And it happens where the grid is **right**: those windows have `dbpm`/`avg_bpm` = 1.006 (no octave
error), `src_nat` 0.07, `goff_sd` 83 ms against 110 ms in the on-phase windows.

That is verbatim the risk written down when the guard was killed on 2026-07-30: *"without the guard,
a mid-beat FIRE on a correct grid will now swap the colour instead of holding it… we have to watch
`goff` / `sphase` spread on sessions where the grid is right. If it smears there, the guard goes back
up."* It smeared. The reason for the kill — a half-tempo grid putting the real beat at phase 0.5 —
was a **grid** bug and has since been fixed by NativeOctaveGuard (1.4.7, 2026-08-14); this session
logged one native octave demotion in two hours.

**What the guard does:** a chain FIRE whose grid phase sits further than `se_phase_guard_prox` (0.15)
from a beat edge keeps its brightness pulse but parks the colour swap; the swap commits on the next
grid edge, or unconditionally after `se_phase_guard_expiry` (1.5) beats. Nothing is dropped and
nothing can freeze — a parked colour is at most ~0.7 s late at 106 BPM.

**Flag / key:** `se_phase_guard_enabled = 1`, `se_phase_guard_prox = 0.15` (unchanged),
`se_phase_guard_expiry` unset → 1.5.

**A/B expectation:** `sphase` bins 1–5 fall from 33 % towards ~10 %, bin 7 rises; `swap_quality`
`hist` bin 3 (±15 ms) rises from 2.3 %, bins 0 and 6 shrink. `blocks.pg` becomes non-zero (~a third
of fires) — that is the guard working, not a fault. **Watch:** `wd` must stay near its current 27
and swaps per beat must not fall below ~0.9; if the palette starts standing still, the expiry is too
long, not the guard wrong.

**Why nothing was changed in the code:** the suspected mechanism (the chain schedule getting stuck
more than half a beat from BeatClock, where the resync range test blocks the pull) was simulated and
**does not reproduce** — on a steady grid the legacy resync recovers from every seeded offset, so no
lever was added for it.

**Revert:** `update public.dsp_version_config set se_phase_guard_enabled = 0 where app_version = '1.4.9';`

**Outcome:** still measuring

### 2026-08-17 — the field build is 1.4.9: the live row moves back, the tuning comes with it

**What:** `pubspec` back to **1.4.9+38**, and `se_lead_target_early_ms` 65 → 90 written into the
**1.4.9** row. The 1.4.9 row keeps `cm_min_gap_frac` 0.75. Nothing else moved; the two rows are
now identical apart from that key.

**Why:** the APK on the phone reports 1.4.9 (`app_sessions`: `f56175d7`, `10bd094a`, and today's
`3dfdf2f2` are all 1.4.9), so `fetchDspVersionConfig` reads the **1.4.9** row. The evening tuning
on 2026-08-16 was written into 1.4.8 and therefore never reached the device — the phone kept
running lead 65. `pubspec` claiming 1.4.8+37 while the field build is 1.4.9 was the source of the
confusion; the source now matches the build again.

**Evidence for keeping `cm_min_gap_frac` = 0.75** — 1.4.9 session `f56175d7` (97 min, SM-G780G)
against the 1.4.8 reference `66ebfcf9` (56 min, same device, same material class):

| metric | 1.4.8 ref | 1.4.9 + gap guard |
|---|---|---|
| swaps per beat (uc+cm / beats) | 1.121 | **1.005** |
| mean per-window ticks/beat (locked) | 1.308 | **1.123** |
| windows above 1.05 ticks/beat | 178/316 | 268/567 (56 % → 47 %) |
| `wd` / `tx` rescues | 3 / 3 | 10 / 30 |
| `locked_pct` | 0.946 | 0.975 |

The guard does what it was written for and the rescue paths stay negligible, so it stays on.

**Evidence for the lead:** `swap_quality` on `f56175d7` (this ran at lead 65): `off_mean` **+14.0 ms**,
late 4599 vs early 3734, `hist` mass split between bins 0–1 (late) and bins 5–6 (early). Human AV
perception is asymmetric — late is seen, early is not — so the setpoint moves to 90.

**Flag / key:** `se_lead_target_early_ms` = 90 on 1.4.9. `cm_min_gap_frac` = 0.75 unchanged.

**A/B expectation:** `off_mean` from +14 ms towards 0 or slightly negative, the `hist` mass moves
into bins 5–6. Swaps per beat, the gap histogram and `goff` must **not** move — the lever changes
only where inside the beat the swap commits.

**Revert:** `update public.dsp_version_config set se_lead_target_early_ms = 65 where app_version = '1.4.9';`

**Outcome:** the `cm_min_gap_frac` half is **kept**. The lead half was **reverted the same day**
before it ever ran — see the entry above: the session that closed that evening was still on 65 and
showed a mid-beat *spread*, which a wholesale lead shift cannot fix and would only re-centre.

### 2026-08-16 — `se_lead_target_early_ms` 65 → 90 (1.4.8): the light was slightly late

**What:** fire-lead target to 90 ms on the 1.4.8 reference state. Configuration only.

**Why:** owner in the field: "dela super, samo čisto malo zamuja" [works great, just a touch late].
This is not a new experiment — the 2026-08-14 entry already made and measured the same decision
(at 65, 69 % of the `sphase` mass is in bin 1, which is 45–95 ms **after** the beat; at 90, 56 % is
in bins 6–7, before the beat), but it was never written into the column. The loop holds the firing
distance ahead of the onset: `lead = target + emaGoff + lag`.

**Flag / key:** `se_lead_target_early_ms` 65 → 90, 1.4.8 only. Everything else untouched.

**A/B expectation:** the `sphase` mass moves into bins 6–7. Swaps per beat, the gap histogram
and `goff` must **not** move — the lever only moves the phase within the beat.

**Revert:** `update public.dsp_version_config set se_lead_target_early_ms = 65 where app_version = '1.4.8';`

**Outcome:** never measured — the field build reads the 1.4.9 row, so this change did not reach the
device. Carried over to 1.4.9 on 2026-08-17 (entry above).

### 2026-08-16 — `cm_min_gap_frac` (1.4.9): the metronome rejects half-beat surplus ticks

**What:** a new key in `ColorMetronome`. The shortest gap between two accepted ticks as a fraction
of the anchor beat; a tick inside the gap is discarded and does **not** move the bar phase. Dart
default 0 (off), otherwise clamped to [0.50, 0.95]. Row 1.4.9 is a clone of 1.4.8 with the value 0.75.
Requires a new APK — the key only exists in this code.

**Why:** owner report "prevec utripa .. se pravi da na drugo barvo prestavi samo za
moment" [flickers too much .. meaning it switches to the other colour only for a moment]. The
metronome counts ticks, not time, so it inherits the `due` refractory from `UnifiedBeatChain`
(half a beat): when the grid shifts back in phase, two ticks arrive 0.5 beat apart. Measured in session
`66ebfcf9` (1.4.8, 56 min, SM-G780G): **53 of 318 locked windows have more ticks than beats**, up to
1.65x, worst at ~90 BPM with poor onset quality. The dropping mechanism cannot exceed 1.0,
so these are surplus ticks.

**Flag / key:** `cm_min_gap_frac = 0.75` on 1.4.9. At 128 BPM = 352 ms: the real next
beat (469 ms) always gets through, the half-beat re-phase jump (234 ms) never does.

**A/B expectation:** windows with ticks/beat > 1.0 fall from 53/318 to ~0; `swap_burst` to 0;
swaps/beat compresses to 1.0; freeze % and `wd`/`tx` stay at zero. If `wd` rises, the gap is
too large and is eating real beats.

**Revert:** `update public.dsp_version_config set cm_min_gap_frac = 0 where app_version = '1.4.9';`

**Outcome:** KEPT. The "deferral" was on paper only — the build in the field is 1.4.9, so the row
was live the whole time. Measured on `f56175d7`: swaps/beat 1.121 → 1.005, mean per-window
ticks/beat 1.308 → 1.123, `wd` 3 → 10 and `tx` 3 → 30 (both negligible against ~9000 swaps),
`locked_pct` 0.946 → 0.975. Reference state 1.4.8: `cm_enabled 1`, `cm_break_stride 1`, all other `cm_*`
empty (so `cm_slow_ms` = the default 400 ms, knee at 163 BPM, stride 1 everywhere).

### 2026-08-14 — `se_color_fold_min_ms` 380 → 700 (1.4.7): the colour was swapping on every beat

**What:** the colour-swap gap target from 380 to 700 ms. Configuration only, no
new build. `se_color_anchor_fold_ms` stays at 380.

**Why:** the owner reports "prevečkrat menja, na vsak drugi beat; naj na vsakega večjega, ne
te polbete" [it swaps too often, on every other beat; let it be on every bigger one, not these
half-beats]. Measurement on both sessions of the current build:

| session | tempo | swaps/beat | average gap |
|---|---|---|---|
| 054ead9d | 121 BPM | 1.00 | 508 ms |
| ca2d85d9 | 124 BPM | 1.36 | 654 ms |

The rescue paths are not to blame: `wd` 5/8, `tx` 2/1, `ucm` 0 against ~1000–1700 `uc`.

The fold is a millisecond target, step = `ceil(foldMinMs / beatMs)`. At 380 ms and a beat of
490 ms the step is 1, so the limiter allowed a swap on **every** beat from 158 BPM
downwards. The value 380 was chosen on 2026-08-05 to raise the rate from 0.49/beat, which
read as skipping — it overshot in the other direction.

700 ms puts the step at 2 across the whole band this material runs in: 121 BPM → 992 ms,
138 → 870 ms, 170 → 706 ms, 190 → 947 ms. The gap therefore stays within [700, 700 + one
beat) at every tempo and across the octave — a doubled grid cannot halve it. Because
`se_color_anchor_downbeat` = 1, the cadence is anchored to the first beat of the bar, so step 2
lands on beats 1 and 3: the accented beats, which is exactly "on every bigger one".

`se_color_anchor_fold_ms` stays at 380: its clamp is 600 ms, and at these tempos the
fold already returns a larger step — raising it would change nothing and would move two levers
at once.

**Flag / key:** `se_color_fold_min_ms` = 700 (1.4.7).

**A/B expectation:** swaps/beat 1.00–1.36 → ~0.5, average gap 508–654 →
700–1000 ms. `avg_bpm`, `goff`, `goff_sd` and the shape of `sphase` must **not** move —
this lever changes how often the colour falls, not where within the beat.

**Kill signal:** the owner reports that the colour stands still / skips, or `swap_drought` rises.

**Revert:** `update public.dsp_version_config set se_color_fold_min_ms = 380 where app_version = '1.4.7';`

**Outcome:** still measuring.

---

### 2026-08-14 — `learn_score_v3`: the learner finally sees the swap phase

**What:** the score the learner optimises gains a fourth term — the spread of `goff` within
the window, normalised to the beat length. Weights from 0.40/0.35/0.25 (v2) to 0.30/0.28/0.20/0.22
(base/tempo stability/beat yield/**phase**). Dark launch: default 0, on 1.4.7 = 1.
Telemetry gains two new keys in the window (`goff_sd_ms`, `goff_n`). Requires a new build.

**Why:** the owner wants a system that corrects itself "da deluje skoz bolje, ne skoz
slabše" [so that it works better over time, not worse]. The regret brake already does this —
a setting after which the score drops twice in a row is reverted — but it can only protect what
the score measures. `learn_score_v2` measures whether the tempo holds and whether one event
arrives per beat. Neither of those two notices **where within the beat** the colour actually
falls. In sessions 49316a46 / 653d8e0c the spread of `goff` within the window is 108–122 ms
(peaks 190–210 at bpm ≈ 90), while the spread of the averages between windows is
only 27–32 ms — the dominant phase bin in one session travelled from "before the beat" to the
middle of the beat and back. Under v2 such a session gets the same score as a session that held
the phase; a setting that makes the phase worse was therefore never reverted.

Deliberately **no** new tuning rule was added. The learner's allow-list is detection
parameters, and two existing rules already pull `native_osf_beat_thresh` in opposite directions —
a third puller would fight with them. v3 changes what the brake **sees**, not what it touches.

The spread is used, not the average: the average `goff` follows `avg_thresh`
(r = −0.707), so it moves when the detector opens, not when the grid moves.
Normalising to the beat means a grid at half tempo cannot look better just because
it has longer beats. A spread ≥ 0.25 beat gives the term zero points — that is the boundary where
the pattern is closer to the middle than to the beat.

**Flag / key:** `learn_score_v3` (0/1, requires `learn_score_v2` = 1), 1.4.7 = 1.

**A/B expectation:** an internal change in the learner — in the session where it turns on, **nothing**
in the DSP moves. Watch `DeviceParamStore` across sessions: `learn_score_ver` jumps to 3,
`phase_spread_frac` appears, and a setting that widens the phase spread gets reverted after two
sessions instead of surviving. A session without usable `goff` windows is written as v2 —
the brake never compares two scales.

**Revert:** `update public.dsp_version_config set learn_score_v3 = 0 where app_version = '1.4.7';`

**Outcome:** still measuring.

---

### 2026-08-14 — `afl_window_frac`: the sample-acceptance window for the fire lead

**What:** `AdaptiveFireLead.addSample` gains a second filter — a `goff` sample that is further
from the grid than `afl_window_frac` of a beat is discarded. The fixed ±400 ms filter stays. Dark
launch: the Dart default is `0.0` (bit-identical old path), the configuration on 1.4.7 is
`0.25` (a quarter of a beat). Requires a new build.

**Why:** the owner reports "ni konsistentna, nekaj časa zadeva, potem pa meša" [it is not
consistent, for a while it hits, then it muddles]. Measurement
(sessions 49316a46, 111 windows; 653d8e0c, 47 windows):

- `goff_sd` **within** a single 10 s window averages 108–122 ms, peaks 190–210 ms,
  while the spread of the averages **between** windows is only 27–32 ms. The offset is therefore
  scattered, not mis-estimated — a bias lever does not fix this.
- The dominant `sphase` bin **travels**: 6/7 (before the beat) at t=70–130 s, 0/1 (after the beat)
  at t=260–270 and 320–340, bin 5 (middle of the beat) at t=390–400, completely scattered
  at t=430.
- The emitted lead swings 47 → 120 (clamp) → 49 ms within one minute; `goff` per window
  −119 to +35 ms.
- The rescue paths are not to blame: `uc` 640 of 644 swaps, `wd` 1, `tx` 3, `ucm` 0.
- The worst windows (`goff_sd` 190–210 ms) are at bpm ≈ 90 — half tempo, beat 645 ms.

Cause: the old ±400 ms window is wider than a quarter of a beat at every tempo of this material and
wider than half a beat below 75 BPM. When the grid settles an octave lower, onsets arrive in **two
humps** (one on the beat, one half a beat away); the EMA across both settles in the **valley** between
them — that is, at a lead that is wrong for every onset. That is exactly "for a while it hits,
then it muddles".

**Flag / key:** `afl_window_frac` (0.0–0.5, 0 = inactive), 1.4.7 = `0.25`.

**A/B expectation:** `goff_sd` falls (that is the target metric), the dominant `sphase`
bin stops travelling, the emitted lead stops hitting the 120 ms clamp. `avg_bpm`,
swaps/beat and the beat-gap histogram must **not** move — this lever only filters
what the loop learns from.

**Revert:** `update public.dsp_version_config set afl_window_frac = 0 where app_version = '1.4.7';`

**Outcome:** still measuring.

---

### 2026-08-14 — `se_lead_target_early_ms` 65 → 90 (1.4.7): reverted, the light was late

**What:** the fire-lead target back to 90 ms. Configuration only, no new build.

**Why:** the kill signal recorded the same day by the "90 → 65" entry fired —
the owner reports that the light arrives **after** the drum. The measurement confirms it. `sphase` is a
histogram of the swap phase in 8 bins across the beat (bin 0 = on the beat, 1–3 = after the beat,
4 = past the beat, 5–7 = before the beat):

| session | target | bins 6+7 (before the beat) | bins 0+1 (after the beat) |
|---|---|---|---|
| `6e2dcc01` | 90 | 56 % | 16 % |
| `db5027fb` | 90 | 56 % | 16 % |
| `49316a46` | **65** | 21 % | **69 %** (bin 1 alone = 48.5 %) |

Bin 1 at 155 BPM means 45–95 ms **after** the beat. The rest of the chain isolates this: `a2v_lat_avg_ms`
is 19–20 ms in all three sessions (the render did not move), `goff` is −53 ms against −47/−48 in the morning
(the grid is equally early). So this is the firing phase, not display latency. Net in front of
the eyes: a swap ~17 ms after the musical hit plus ~20 ms of pipeline = ~37 ms late, against ~130 ms
early at 90.

**Why 65 measured "better" at all:** human perception of AV alignment is markedly
asymmetric — a picture that **lags** the sound is noticed already at around 40 ms, a picture that
leads it much less so. An `off_mean` closer to zero is therefore not the same as "looks better".

**Why it only showed up now:** `se_color_fold_min_ms` / `se_color_anchor_fold_ms` = 380
raised the colour rate from 0.49 to 0.70–1.05 swaps per beat. A constant delay that repeats on
every beat is far more visible than one that repeats on every other. The A/B for 65 ran
at a cadence twice as sparse.

**Flag / key:** `se_lead_target_early_ms` 65 → 90, 1.4.7 only. The cadence fold
(380/380) stays — one lever at a time.

**A/B expectation:** the `sphase` mass returns to bins 6–7. Swaps per beat, the gap
histogram and `goff` must **not** move — this lever only moves where within the beat
the swap is confirmed.

**Revert:** `update public.dsp_version_config set se_lead_target_early_ms = 65 where app_version = '1.4.7';`

**Outcome:** still measuring.

---

### 2026-08-14 — the colour cadence gets a target in milliseconds instead of in beats (1.4.7)

**What:** `se_color_fold_min_ms` = 380 (was 0 = off) **and**
`se_color_anchor_fold_ms` = 380. One rule, one threshold: beat ≥ 380 ms → colour on every
fired beat; beat < 380 ms → on every other. Replaces the entry a few lines below, where
`se_color_anchor_fold_ms` = 320 stood alone (reverted the same day).

**Why:** Field report: "kdaj prevečkrat in kdaj premalokrat spreminja, ni nekaj
umestnega." [sometimes it changes too often and sometimes too rarely, there is nothing settled
about it]. This is **spread**, not rate — and the measurement tells us the source. From 18 588 windows of all
1.4.x sessions over 300 s: 18.9 % of windows report BPM ≥ 185 against the detector's hard ceiling of 192
(`BeatDetector.kMaxBpm`, a compiled constant), 33 % of them are in the 150–200 band, and 31.9 % below
110. In this material the high band is predominantly a **doubled grid**, not fast music. Because the
cadence was counted in **beats** while the beat length jumped by an octave, the visible rate swung
by exactly a factor of 2:

- grid 96 BPM + floor 2 → colour every **1250 ms** ("too rarely")
- grid 192 BPM + floor 2 → colour every **625 ms** (correct)

Same music, same setting, half the rate. A target in milliseconds is octave-insensitive:
`colorFoldStride` folds to `ceil(380 / beat_length)` fires, and the anchor floor releases
at the **same** beat length so that the two clamps do not multiply. Result: an interval of 380–730 ms at
every tempo instead of 625–1250 ms depending on the octave.

**Why 380 and not a round number:** 380 ms = 158 BPM, which lies in the emptiest part of
the measured tempo histogram (150–165 BPM is 2.2 % of windows). `colorFoldStride` has no
hysteresis, so the 1↔2 boundary is placed where the fewest windows can swing across it.

**Ruled out by measurement, not by argument:** grid-forced fires demoted to a pulse
(`ucm` = 339 of 279 945 fires); the pulse at full fire rate (0.34 pulses per
fire); blocks (`blocked_share` 0.9–8.6 %).

**Flag / key:** `se_color_fold_min_ms` = 380 **and** `se_color_anchor_fold_ms` =
380 on 1.4.7. The first key is **inactive** on older builds — the hard floor of 2 beats it everywhere —
so it only works on a build that contains `anchorMinStrideFor()`.

**A/B expectation:** the spread of the colour interval collapses. `swaps_per_fire` rises
towards ~0.9 in sessions below 158 BPM and stays at ~0.5 above it, i.e. it stops following the octave.
`goff`, `sphase` and `off_mean` must **not** move.

**Revert:** `update public.dsp_version_config set se_color_fold_min_ms = 0,
se_color_anchor_fold_ms = 0 where app_version = '1.4.7';`

**Outcome:** still measuring — a new build is required.

---

### 2026-08-14 — `se_color_anchor_fold_ms` = 320 (1.4.7): the colour swaps on every beat again

**What:** A new key. The `se_color_anchor_downbeat` threshold has until now had a **hard floor of 2** —
the colour swapped on every other beat at *every* tempo. Now the floor depends on the
tempo: it stays at 2 while the beat is shorter than `se_color_anchor_fold_ms`, otherwise it drops to 1
(colour on every fired beat). 320 ms = 187.5 BPM. Dart default 0.0 = inactive,
enabled only via configuration on 1.4.7. The same floor applies in `strideForBpm` too, so that
the shared grid in group mode does not diverge from the solo cadence.

**Why:** Field report: "dosti preskoči, sprememba pride na vsakih nekaj dob in
je zelo čudno — moralo bi biti na vsako dobo tempa, razen če je res tako hitro, da
nima smisla." [it skips a lot, the change comes every few beats and it is very odd — it should be
on every beat of the tempo, unless it really is so fast that it makes no sense]. Telemetry confirms it:
the measured `swaps_per_beat` is **0.45–0.54 in absolutely every session** of 1.4.4–1.4.7,
while `blocked_share` is only 0.9–8.6 % — so it is not blocks (phase gate, `pg`/`up`) holding the
colour back, but exactly this floor. The floor was the right fix for
its own problem (random 1-or-2 beat gaps, `cov_reg` 0.49, session 295ada5b), but its
correctness comes from riding a bar-anchored subdivision — and stride 1 is still a bar-anchored
subdivision. Every fired beat is also a swap beat, the cadence stays
even, and the rate doubles.

**Why 320 ms specifically:** the BPM distribution of the windows of the last 10 days: <150 BPM 79.8 %, 150–165
2.2 %, 165–176 10.8 %, 176–188 2.1 %, 188–200 5.2 %, ≥200 0 %. So ~95 % of windows switch
to colour-on-every-beat, while the 188–200 band (largely session 8f6edc9b, which sat for 14 min
exactly at 192.0 = an octave lock, not genuinely fast music) still folds to
the true musical beat. Genuinely fast DJ material above 187 BPM also folds — that is the
intent: at that rate colour on every beat is not watchable.

**What does not change:** the rejection of half-beats stays — `se_color_min_gap_frac`
(0.9 across the fleet) still rejects any swap closer than 90 % of a beat, so distracting
off-beat changes cannot come back. Consecutive fired beats are a whole beat apart,
so 0.9 lets them through. Evidence-first stays untouched — only fired beats reach
the gate.

**Flag / key:** `se_color_anchor_fold_ms` = 320 on 1.4.7 (1.4.6 = NULL).
Clamped to [0, 600].

**A/B expectation:** `swaps_per_beat` rises from ~0.50 to ~0.9 in sessions where the BPM
stays below 187, and stays at ~0.5 in octave-locked/fast sessions. The cadence mode
moves from 2 beats to 1 beat, the average gap towards ~1.1. `goff`, `sphase` and
`off_mean` must **not** move — nothing changes about *when* something
fires, only whether a fired beat may carry a colour.

**Revert:** `update public.dsp_version_config set se_color_anchor_fold_ms = 0 where
app_version = '1.4.7';`

**Outcome:** **reverted the same day, without a release.** Further analysis of 18 588 windows of 1.4.x
showed that the grid runs at ≥185 BPM 18.9 % of the time (the detector ceiling is 192) and 33 % of the time
in the 150–200 band — in that band this is predominantly **double tempo**, not fast music. The floor of 2
was quietly correcting for that: with a doubled grid, every other beat is exactly the right musical
beat. Stride 1 would swap the colour on **half-beats** there — exactly the complaint "it swaps on every loud
boom and is not on the beat". The value is back at 0; the code and the key stay until the
tempo itself is fixed. The real fault is upstream (double tempo), not in the colour cadence.

---

### 2026-08-14 — `se_pulse_warmup_floor` = 0.4 (1.4.7): the brightness pulse is softer at the start

**What:** A new key. The amplitude of the brightness pulse (`se_pulse_gain`, 0.30) now scales
linearly with grid confidence: at `bpmConfidence` 0 it is 0.4 × 0.30 = 0.12, at 0.28
(the warm-up threshold) the full 0.30 again. Continuous in between. Dart default 1.0 = inactive;
enabled only via configuration on 1.4.7. **Only the amplitude of the tint
towards white in `paint()`** changes — when anything fires stays untouched.

**Why:** Field report: "na začetku prehudo spreminja svetlost in zgleda, kot da
utripajo različni odtenki." [at the start it changes brightness too harshly and it looks like
different hues are flickering]. The only brightness modulation in `SwapEffect` is the VSM pulse in
`paint()`. `VisualStateMachine.trigger()` puts the intensity at its peak within a single
frame — the pulse has no ramp, each one is a step. At 0.30 of blending towards white a
saturated palette colour loses roughly half its chroma, which the eye reads as
a change of hue, not as a flash. It is worse at the start, because below the confidence threshold
(0.28) the chain fires on PLL edges and freeze escapes at uneven
intervals, while `updateBpmHold` drops to 700 ms of flat hold: isolated full-amplitude
steps at random moments = flicker. Once the grid locks, the same
steps land on the beat and act as an intended flash.

**Deliberately not a colour hold or a settle window.** Both were built for exactly this
complaint and retired on 2026-07-31 (`dsp_config_2026_07_31_warmup_retire_migration.sql`),
because neither had a correct release signal. A continuous ramp on confidence does not
need one — no timer, no dead delay, nothing blocked.

**Flag / key:** `se_pulse_warmup_floor` = 0.4 on 1.4.7 (1.4.6 = NULL).
Clamped to [0.2, 1.0], so the pulse cannot be switched off with this key.

**A/B expectation:** **no metric may move.** Swaps, `goff`,
`sphase`, escape and watchdog counters must be identical — the change is only in
the rendering. It is judged by eye: the first ~10 s must no longer act as harsh flicker, while the locked
part of the show must look the same as before.

**Revert:** `update public.dsp_version_config set se_pulse_warmup_floor = 1.0 where app_version = '1.4.7';`

**Outcome:** still measuring.

---

### 2026-08-14 — `upsertDspVersionConfig` is insert-only now: the app was overwriting its own configuration

**What:** `SupabaseService.upsertDspVersionConfig` (`supabase_service.dart:237`) wrote compile-time
constants into `dsp_version_config` at every session start. Now it is `ignoreDuplicates:
true` — the row is written only if it does not already exist.

**Why:** that write also includes `'bpm_range_min': BeatDetector.kMinBpm`. Since
2026-07-30 that column is no longer just a record of state, but a **live tunable key** (`beat_detector.dart:693`).
An updating upsert therefore quietly reverted the fleet setting to the compile-time
default at every launch. Measured: the 1.4.7 row was created at 08:32 as a `%ROWTYPE` copy of
1.4.6 and verified at 80.0; session `6e2dcc01` started at 08:44; the column then showed
40.0 — which is exactly `BeatDetector.kMinBpm`. Because `fetchDspVersionConfig` and the upsert are both
fired without `await`, there is no way to know whether `6e2dcc01` itself read 80 or 40; every
subsequent session would certainly have read 40.

**Flag / key:** no flag — a bug fix. All the columns from that
write were affected (`thresh_*`, `bpm_range_*`, `bpm_smoothing`, `bpm_decay_default`, `bpm_max_missed`,
`phase_snap_win`, `phase_correction`), but only `bpm_range_min` and `bpm_range_max` are also
remotely tunable today.

**Workaround for the existing APK:** the fix requires a new build, so it does not protect 1.4.7+36, which is already
on the phone. That is why `bpm_range_min = 80` is also published through `dsp_config` v2 (JSONB, the first
row at all) — this is merged **after** the columns (`visualizer_screen.dart:839`) and the upsert
cannot overwrite it.

**A/B expectation:** none — the DSP behaviour does not change. The check is that `bpm_range_min`
for 1.4.7 still shows 80.0 after the next session.

**Revert:** `update public.dsp_config set active = false where params ? 'bpm_range_min';`
and removal of `ignoreDuplicates: true`.

**Outcome:** still measuring.

---

### 2026-08-14 — `se_lead_target_early_ms` 90 → 65 (1.4.7): swaps stop leading by 25 ms

**What:** the fire-lead target 90 → 65 ms. Configuration only, no new build.

**Why:** session `6e2dcc01`, `swap_quality` across 1984 counted colour swaps: `off_mean` **−25.1 ms**,
too early 1356 / in window 155 / too late 473, histogram `[798, 495, 132, 81, 5, 52, 421]`. Buckets
6+0+1 hold 86 % — a single wrapped peak, so **a systematic offset and not spread**. The field
agrees: the light arrives a moment before the drum.

**Why this number is credible while `goff` is not:** `SwapQualityMonitor` derives `off_mean`
exclusively from the **grid phase** at swap confirmation (`swap_quality_monitor.dart:88-91`). It measures
the swap against the grid and does not touch the onset detector at all, so there is no threshold in it. `goff`,
by contrast, is measured at the rising edge of the gated onset and in this session correlates **−0.742** with
`avg_thresh` — the strongest threshold artefact measured so far. Therefore: tune by the swap↔grid
distance, never by `goff`. That is also why the lever is the lead target and not `bc_bias`.

**The arithmetic:** `AdaptiveFireLead` emits `lead = clamp(targetTotalEarlyMs + emaGoff + lag, −80,
120)` (`adaptive_fire_lead.dart:142`). The session's average lead was 54.0 ms at a target of 90. The expression
is affine in the target and nothing else in it depends on the target, so lowering it by 25 lowers the emitted
lead by 25 and moves the confirmation 25 ms **later**, i.e. `off_mean` from −25.1 towards 0. No
other part of the chain reads this key.

**Why not lower still:** the target pays for the mic→pixel path (~70–100 ms). `off_mean` is sampled at
confirmation in Dart, so before the render and the display — a small remaining lead is correct.
65 removes the measured excess and nothing more. The key's clamp is 40–140 (`visualizer_effects.dart:1323`).

**Flag / key:** `se_lead_target_early_ms` 90 → 65, 1.4.7 only.

**A/B expectation:** `off_mean` −25.1 → roughly −5…0; the "in window" share upwards from 8 %; the
"too early" share downwards from 68 %. The bar-gap histogram must **not** move (that is the metric
of another lever), and the single-peak shape at `off_mean` must not spread.

**Independence from the same-day `se_weak_grace_beats` 3 → 6:** that lever moves the gap
histogram, this one moves `off_mean`. Disjoint metrics, so the next session still attributes
cleanly.

**Revert:** `update public.dsp_version_config set se_lead_target_early_ms = 90 where app_version = '1.4.7';`
Kill signal: the owner reports that the light now arrives **after** the drum, or `off_mean` becomes positive.

**Outcome:** **reverted the same day** — the kill signal fired. `sphase` of session `49316a46`:
69 % of swaps in bins 0+1 (after the beat) against 56 % in bins 6+7 (before the beat) at a target of 90.
See the "65 → 90" entry at the top.

---

### 2026-08-14 — `se_weak_grace_beats` 3 → 6 (1.4.7): it stops skipping once the grid is proven right

**What:** `UnifiedBeatChain` stops both grid-forced firing paths when strong live
evidence has been missing for `se_weak_grace_beats` consecutive bars (`unified_beat_chain.dart:329`).
At 3 bars / 127 BPM that is 1.4 s — less than an ordinary quiet bar. Raised to 6 (the module's
default value) = 2.8 s.

**Why:** session `6e2dcc01` (1.4.7, 36 min, the first build with `NativeOctaveGuard`). The octave
error is gone: grid 127.0 == dbpm 127.0, 0 windows with the grid below 80 BPM, 0 windows with a ratio
≈ 2, `src_nat` 0.020, `freeze_pct` 0.0, watchdog **0.06**/min (previously 1.90), textural takeover
never, `high_conf` 99.7 %, one `bpm_jump` in 36 min. What remained is exactly what the
owner reports — "veliko preskoči" [it skips a lot]. `swap_quality` across 1984 swaps, gaps in bars:

```
1 → 640   2 → 676   3 → 337   4 → 189   5 → 117   6 → 20   7+ → 4
```

66 % is at 1–2 bars, but **33 % is at 3 or more**, 330 at 4+. At 127 BPM a 4-bar
hole is 1.9 s of frozen colour in the middle of a track. `good_ratio` is 0.407, so 59 % of bars have no
strong onset support and the drought latch fires all the time — the 3/4/5-bar holes are its fingerprint.
It was lowered to 3 on 1.3.0 because of strobing through a trumpet solo, back when the grid could not
be trusted. Now it can.

**Flag / key:** `se_weak_grace_beats` 3 → 6 (Dart default 6, clamp 0–32), 1.4.7 only.

**A/B expectation:** gaps ≥3 bars from 33 % towards ~10 %; `cov_mode` stays 2;
swap/beat from 0.49 towards 0.6.

**Revert:** `update public.dsp_version_config set se_weak_grace_beats = 3 where app_version = '1.4.7';`
Kill signal: strobing in beat-less passages — `swap_burst` above 37 per 36 min.

**Outcome:** still measuring.

**Amended the same day:** `off_mean` −25.1 ms was initially left alone, then addressed in a separate
entry with `se_lead_target_early_ms` 90 → 65. The metrics of the two levers are disjoint —
this one moves the gap histogram, that one `off_mean` — so the next session still attributes cleanly.

---

### 2026-08-14 — NativeOctaveGuard + release 1.4.7+36: the native PLL must not drive a halved grid

**What:** a new module `lib/audio/native_octave_guard.dart` and a third exit from the tempo-source arbiter
in `audio_analyzer.dart`. When the Dart IOI is a credible reference (not on the clamp, `conf ≥ 0.25`)
and 30 consecutive frames report ~2x the native tempo, native is marked octave-wrong: while
that holds, the arbiter must not enter native and must leave it. The latch releases after the same
number of non-halved frames, so a genuine double-time section is not trapped forever.
Deliberately one-sided — native an octave too high remains the job of `HalfTempoGuard`.
The version is bumped 1.4.6+35 → 1.4.7+36, because this is a code change.

**Why:** session `d3c08138` (1.4.6, exactly 4 h, 1439 windows). Split by tempo source:

| source | windows | dbpm | grid_bpm | grid<80 | swap/beat | wd/min |
|---|---|---|---|---|---|---|
| Dart (`src_nat<0.2`) | 349 | 122.9 | 122.8 | 6 | 0.612 | 0.67 |
| native (`src_nat>0.8`) | 949 | 121.1 | **84.6** | **458** | 0.419 | **1.90** |

The Dart detector was right all night (121–123 BPM), it was the **grid** that was halved:
`avg_bpm < 80` in 500/1439 windows (35 %) against `dbpm < 80` in only 123 (8.5 %). 375 windows have
`dbpm/avg_bpm` between 1.7 and 2.3, their average `src_nat` is 0.992. The existing arbiter could not
solve this: entry requires EMA > 0.12, exit < 0.08, and limbo additionally requires native to be *stale* —
a halved native is none of those (nconf 0.25–0.29 all night), so `src_nat` grew monotonically
0.021 → 0.967. Those two thresholds are hardcoded, there was no config-only fix.
Excluded: the phase guard (`pg` = 0 for the whole session) and Kotlin octave demotion (`oct` = 1 in 4 hours).

**Flag / key:** `noct_enabled` (Dart default 0 = off), `noct_ratio_tol` 0.15
(0.05–0.35), `noct_min_frames` 30 (5–300), `noct_min_dart_conf` 0.25 (0.05–0.80).
Enabled only on 1.4.7; 1.4.6 remains the A arm with it off.

**A/B expectation:** `src_nat` falls in windows with `dbpm/avg_bpm ≈ 2`; the share of windows with
`avg_bpm < 80` from 35 % towards 1.7 %; `wd`/min from 1.90 towards 0.67; swap/beat from 0.419 towards 0.612.
NEVER-FREEZE check: no `swap_drought` in the first 20 s.

**Revert:** `update public.dsp_version_config set noct_enabled = 0 where app_version = '1.4.7';`
Kill signal: `src_nat` pinned at ~0 for whole sessions **and** a rise in `bpm_jump` = the latch is catching
a 3:2 alias, not the octave.

**Outcome:** still measuring (14 new tests green, `flutter analyze` clean, 504 tests in `test/audio`).

---

### 2026-08-14 — `bpm_range_min` 40 → 80 (1.4.6): the grid must not lock an octave below the music

**What:** `bpm_range_min` 40.0 → 80.0 for 1.4.6. Configuration only, no new build.

**Why:** session `7b1e9adb` (1.4.6, 47 min, 284 windows) ran 43 windows (15 %) below 80 BPM,
of which ~6 minutes continuously at 71.2 BPM. That this is a halving and not a slow
track is proven by the jump at t = 2126.9 s: **from 64.9 to 129.7 — exactly x2.00**. 71.2 is likewise
half of ~142, and the last 12 minutes tracked 129.7–131.4 nicely on the same music.

At 71 BPM the grid beat is 845 ms, so the effect lands at most every 1.7 s, while strong hits
in between stay empty. That is exactly what you reported from the field — it does not move on the
bigger beats, it is too timid. Telemetry agrees: rescue triggers per minute
**wd 0.74 / tx 0.36** (`7b1e9adb`) against **wd 0.28 / tx 0.07** (`ff552ea6`, same levers) —
2.6x more watchdog and 5x more textural takeover. The grid was therefore being carried by the
NEVER-FREEZE safety net, not by the beat chain. In the same session, three `swap_drought` events with gaps of 9.8 / 10.7 /
11.5 s.

The same cause explains the cadence too. The limiter computes `n = ceil(se_grid_quant_min_ms /
beatMs)`, so n = 2 only above ~101 BPM; at 71–88 BPM n drops to 1 and the even cadence
established on 2026-08-13 quietly switches off. `swap_quality` for this session: the dominant gap is again
1 beat at 34 %, and 41 % of all gaps are 3 beats or more.

**Flag / key:** `bpm_range_min` (Dart clamp 30–100, `beat_detector.dart:694`). Since
the 2026-08-13 fix this bound **zeroes out-of-range histogram bins before the peak search**,
not merely clamps the output — so a peak at 71 or 65 BPM can no longer be selected at all.

**Why 80 and not more:** the 80–95 BPM band still has 24 windows in this session, and 88 BPM is a defensible
true tempo (its double, 176, does not appear in this material). We leave that band alone.

**A/B expectation:** windows with `dbpm` < 80 towards 0; `wd` and `tx` per minute back towards
0.28 / 0.07; the dominant swap gap back to 2 beats, the share of gaps ≥ 3 beats below 41 %.
The swap phase must **not** move — it is already a single peak, buckets 5+6+0 hold 81 % of
1747 swaps, `off_mean` +12.2 ms.

**Kill signal:** if `dbpm` now sits at a doubled value on genuinely slow
material (grid ~2x the music, swaps obviously too fast), revert.

**Revert:** `update public.dsp_version_config set bpm_range_min = 40.0 where app_version = '1.4.6';`

**Outcome:** still measuring.

---

### 2026-08-13 — Version bump 1.4.5+34 → 1.4.6+35 (a clean telemetry line)

**What:** `pubspec.yaml` `version: 1.4.5+34` → `1.4.6+35`. A new row `1.4.6` in
`public.dsp_version_config`, a full `%ROWTYPE` copy of 1.4.5 at the bump — no value
changes.

**Why:** `app_sessions` records only `app_version`, without the build number. Under the label
"1.4.5" there are 11 sessions from 2026-08-05 to 2026-08-13 that ran on substantially different code and
configuration: the out-of-range bin fix, `hb_fold_min_frac`, enabling `afl_lag`,
the rejected `afl_lag_max_ms` attempt and today's two cadence levers — all under the same
label. Every average computed across "1.4.5" is therefore polluted; two sessions 17 minutes apart
show 0.62 s and 7.80 s to tempo purely because they ran on different code. I ran into this
myself several times during analysis.

**What is in 1.4.6 that the previous 1.4.5 APK does not have:** BeatDetector removes out-of-range
bins before the peak search (the grid can no longer slam into the 192 BPM clamp — measured 0 of 407
windows at the limit in `dbe92709` against 84 of 84 in `8f6edc9b`); `se_grid_quant_min_ms` = 600
(n = 2 for 101–200 BPM, even cadence); `se_min_gap_ms` = 550 (the same for the pre-lock branch, which
has not yet been measured in the field).

**Flag / key:** no flag — a version bump by itself does not change behaviour.
Row `1.4.6` is dead until the APK is built (no session uses it).

**A/B expectation:** the first `beat_sample` window (t ≈ 10 s, clock still `searching`): swaps should
fall from ~9 per 11 beats towards ~5, and the CV of the swap rate in the first minute should fall. If a
`wd` or `swap_drought` appears in the first 20 s, 550 is too high — put `se_min_gap_ms` back to 330 for 1.4.6.
`dbpm` must not sit at 192.0; `sphase` should stay single-humped (buckets 6+7 dominant, ~58 %
in `ff552ea6`).

**Revert:** `delete from public.dsp_version_config where app_version = '1.4.6';` +
`pubspec.yaml` back to `1.4.5+34`.

**Outcome:** still measuring — needs a build of APK 1.4.6+35.

---

### 2026-08-13 — Swap cadence: `se_grid_quant_min_ms` 380 → 600, `se_min_gap_ms` 330 → 550 (1.4.5)

**What:** Two remote settings, no code change.

**Why:** The swap-rate limiter derives the gap from the grid:
`n = ceil(se_grid_quant_min_ms / beatMs)`, gap `= (n − se_grid_quant_margin) × beatMs`.
The value of `n` therefore depends on the **detected** tempo, and that shifted with today's
out-of-range bin fix:

- `8f6edc9b`, pinned at 192 BPM: beat 313 ms → `n = 2` → gap 500 ms
- `dbe92709`, a correct 130 BPM: beat 464 ms → `n = 1` → gap 278 ms

At `n = 2` the limiter forced a swap on every other beat. At `n = 1` the gap drops
to 0.6 of a beat, a swap is allowed on **every** beat and nothing ties the cadence to
an even number any more. Measured: the coefficient of variation of the swap rate grew from 0.330
to 0.555. The wrong octave was holding the even cadence **by accident**; the octave fix
took that side effect away, and this change restores it deliberately.

The second key covers the same fault in a branch the first one does not reach: the quantised
limiter only runs when the grid is not in the `searching` state. Before the lock the
flat `se_min_gap_ms` applies, and 330 ms is shorter than one beat for everything below 180 BPM.
In `ff552ea6` the first window, clock still `searching`, recorded 9 swaps per 11 beats.

**Why 600:** `n = 2` for everything between 101 and 200 BPM, `n = 1` below 100 BPM — fast
music every other beat, slow music every beat. 500 rejected: at exactly 120 BPM the beat is
500 ms, which sits on the `n = 1/2` boundary and would skip. Dart clamp 200–800.

**Why 550:** during the search there is no tempo to quantise against, only the flat value remains.
550 ms limits to ~1.8 swaps/s — under one per beat for everything below 109 BPM, while
the pre-lock picture stays alive. The NEVER-FREEZE mandate applies here too.

**Outcome of the first key (measured):** `dbe92709` (before) against `ff552ea6` (after) —
swap-rate CV **0.555 → 0.347**, the dominant gap between swaps **1 beat →
2 beats**, swaps/beat 0.497 → 0.479, watchdog 4 and texture 1 in 14 minutes.
`sphase` went from a double-humped shape with a dip in the middle to a single peak: buckets
6+7 together 42.6 % → **58.3 %**, while bucket 1 went 27.7 % → 20.2 %.

**Outcome of the second key:** unmeasured — waiting for the next session.

**A/B expectation:** swaps in the **first** `beat_sample` window should fall from ~9 per
11 beats towards ~5. Watch `wd` and `swap_drought` in the first 20 s — if they
appear, 550 is too high.

**Revert:** `se_grid_quant_min_ms = 380`, `se_min_gap_ms = 330`.

### 2026-08-13 — REJECTED: raising `afl_lag_max_ms` 60 → 90 (applied and reverted the same day)

**What:** `afl_lag_max_ms` was raised for 1.4.5 from 60 to 90, then reverted to 60 within a few
minutes. It was never tested in the field. Recorded so that the
same faulty chain of reasoning is not derived a second time.

**The reasoning that led to the raise:** in session `dbe92709` the commit-lag leg is
saturated — across 467 `beat_sample` windows `lag` averages 47.1 ms, maximum
131.6 ms, and 162 windows (35 %) sit exactly on the ceiling of 60, while `lead` never reaches
its own clamp (0 of 467). Because `lead = targetTotalEarlyMs + emaGoff +
lag` and `emaGoff` sits at −48…−80 ms for a whole hour, the conclusion was that `lead` is
too low and that the lag ceiling is preventing it from correcting.

**Why that is wrong:** the `sphase` distribution refutes it. The swaps are not uniformly
offset, they are **double-humped**: bucket 1 (~+87 ms after the beat) 27.7 % and bucket 6
(~−87 ms before the beat) 23.7 %, together 51.4 %, against buckets 7 and 0 right on the beat
which together are only 31.9 %. There is a dip in the middle. The average offset is therefore near zero
(the dashboard measures +7.9 ms) and only 5 % of 7183 swaps fall inside tolerance.

That is **spread, not offset**. Raising the lead moves the whole distribution and
cannot close a double-humped shape — it would only make bucket 6 worse. The diagnostics in the webapp
said so directly: *"Mean is fine but spread is wide: this is jitter,
not offset. Lead will not fix it."*

**Lesson:** `lag` on the ceiling is not by itself evidence that `lead` is too low. Before
moving anything in `AdaptiveFireLead`, look at the `sphase` distribution —
single-humped means offset (lead helps), double-humped means spread (lead does not help).

**Still open:** the cause of the spread. A candidate is an irregular cadence — only 38 %
of the gaps between swaps share the dominant gap of one beat.

### 2026-08-13 — BeatDetector: out-of-range bins are removed instead of clamped

**What:** In `_detectBpmFromIOI` the IOI histogram bins whose period falls outside
`[bpm_range_min, bpm_range_max]` are reset to 0 before the peak search. Previously they competed for the peak
and were then clamped, which reported nothing but the bound as a measurement. At the same time `_applyHighBandFold` now
receives the **unclamped** bin value. Alongside this, `hb_fold_min_frac` 0.35 → **0.20** for 1.4.5
(`supabase/dsp_config_2026_08_13_hb_fold_min_frac_migration.sql`).

**Why:** Session `8f6edc9b` (1.4.5, 13.9 min) reported `dbpm` of exactly **192.0** — the value of
`bpm_range_max` — in 84 of 84 windows, at `dconf` 0.31–0.39 and `clusters` 0–2. `2e67bcdc` likewise
hung at 184.5. `_resolveHistogramPeak` picks the bin closest to the current `_bpm` (native conf was
0.10, below the 0.12 threshold), so the wrong octave from the bootstrap defends itself for the whole session. Both correction
paths were unreachable: `htg` parity has no signal on this material (`htg_hi` 0.69 against
`htg_lo` 0.51, they move together, the trigger needs a gap of 0.35), while `hb_fold` computed its candidate
period from the already-clamped BPM — so it was looking for support at a period the music does not have.
The ceiling disabled its own emergency exit.

**Flag / key:** Removing the bins is a bug fix, no flag.
The lever is `hb_fold_min_frac` (already existing, clamp 0.15–0.90).

**Rejected during the work:** `bd_fast_penalty` (a penalty for fast bins, a mirror of the existing penalty below
70 BPM). Measurement on synthetic material: the doubled and the genuinely fast case flip at
the same value (0.70 → 0.65), so a score-based penalty does not distinguish one from the other. A clean 180 BPM
click folded to 90. The lever was not added.

**A/B expectation:** `dbpm` must no longer sit at 192.0 / 184.5 for whole sessions; on the
same material `avg_bpm` should land near half those values. `goff_sd` should not increase, the
`swaps/beats` ratio should not fall.

**Revert:** `hb_fold_min_frac = 0.35` for 1.4.5; removing the bins = git revert (small diff).

**Outcome:** still measuring — a new APK release is required.

### 2026-08-13 — HalfTempoGuard: raising `htg_onset_min` + guard telemetry

**What:** `htg_onset_min` 0.25 → **0.45** for 1.4.4 and 1.4.5
(`supabase/dsp_config_2026_08_13_htg_onset_min_migration.sql`). In addition, code:
`HalfTempoGuard` now exports the measured parities (`parityHi` / `parityLo` / `hasParity`),
and `beat_sample` carries the new keys `htg` (activations in the window), `htg_pct` (share of frames in
the fold), `htg_hi`, `htg_lo`.

**Why:** two of today's three sessions ran the whole set on a doubled grid, and the guard
never spoke up: `63399eef` grid 191.5 BPM against 87.9 onsets/min (ratio 0.46, glued
to the 192 ceiling in 127 of 130 windows, `cov_mode` 3, `ontime` 1.8 %), `ee033843` 168.2 against
110.7 (0.68). TOA cannot fix this — it challenges the fold AGAINST the committed tempo, so it
defends the wrong octave. The guard judges by the parity of the support: a doubled grid must have an onset
on every other beat and silence in between. It is exactly that silence that the value 0.25 destroyed — eighth-note
hi-hats between the real beats are above that bound, both parities look supported, `lo` never
falls below `htg_weak` (0.30) and the trigger never gets a word in. Until now we were
completely blind on this module — without `htg_hi`/`htg_lo` it was impossible to distinguish "no evidence" from
"evidence collected, but below the threshold". Covered by a regression test (weak off-parity onsets
0.35: at 0.25 it must NOT fold, at 0.45 it MUST).

**Flag / key:** `htg_onset_min` (clamp 0.2–0.8; Dart default 0.5).
`htg_win_frac` is deliberately NOT changed (stays null = Dart 0.40) — the regression test of session
`3a18bfd3` shows that narrowing to 0.30 would bring back the old fault, because the grid shift (goff ≈
−90 ms = 0.28 of a beat at 189) pushes the real onsets to the edge of the window.

**A/B expectation:** on doubled material `htg` and `htg_pct` appear in `beat_sample`
(they were not there before), `avg_bpm` halves on those stretches, `cov_mode` from 3 to
1–2. A fold may only happen when `htg_lo` ≤ 0.30 alongside `htg_hi` ≥ 0.65. Watch out: on
genuinely fast music `htg_lo` must stay high and there must be no fold.

**Revert:** `update public.dsp_version_config set htg_onset_min = 0.25 where
app_version in ('1.4.4','1.4.5');`

**Outcome:** still measuring.

### 2026-08-13 — AdaptiveFireLead: enabling the commit-lag leg (1.4.5)

**What:** `afl_lag_enabled` 0 → **1** for 1.4.5 only
(`supabase/dsp_config_2026_08_13_afl_lag_enable_migration.sql`). `afl_lag_max_ms` stays at
60. No rebuild — the code is already in the build from 2026-08-13 11:50.

**Why:** the loop is honest about the GRID, but the colour still lands later than
planned. Session `bfde5630` (39 min, loud): `goff` −51.9 ms, so `AdaptiveFireLead`
asks for ~33 ms of lead, yet `swap_quality off_mean` is −8.4 ms. The expected offset is
(−lead + commitLag); an `off_mean` near zero is therefore not "perfect timing", it means that
the whole requested lead is eaten by the delay between the chain's decision and the commit
(frame quantisation plus the work in between). Visually this is exactly the complaint "the colour comes a little
after the beat".

**Flag / key:** `afl_lag_enabled` = 1 (1.4.5). 1.4.4 does not have this code and ignores the key.

**A/B expectation:** `swap_quality off_mean` from ~−8 ms towards −30…−40 ms. `ontime`
(|off| ≤ 25 ms) will probably FALL as a result — that is expected and is not a regression, because it is
measured against the grid while the target is deliberately early due to the mic→pixel latency. The metric
that must improve is the late tail: `hist[5] + hist[6]` (offsets above +30 ms) must drop.
Watch out: `hist[0]` (< −60 ms) above ~65 % means overshoot, and `swap_burst` / `swap_drought`
must not rise.

**Revert:** `update public.dsp_version_config set afl_lag_enabled = 0 where
app_version = '1.4.5';`

**Outcome:** still measuring.

### 2026-08-13 — AdaptiveFireLead: commit-lag leg (dark launch) + restoring `se_pulse_gain`

**What:** two interventions in the morning. (1) New columns `afl_lag_enabled` / `afl_lag_max_ms`
(`supabase/dsp_config_2026_08_13_afl_commit_lag_migration.sql`), defaults 0 / 60 —
`_commitUnifiedSwap` now samples `swapOffsetMs + leadUsedMs` into a second EMA, `effectiveLead`
adds it back, clamp [0, `afl_lag_max_ms`]. The correction is feed-forward, not a second
feedback loop. (2) `se_pulse_gain` 0 → **0.30** for 1.4.4 and 1.4.5
(`supabase/dsp_config_2026_08_13_restore_pulse_gain_migration.sql`).

**Why:** (1) `AdaptiveFireLead` closes the loop on `goff` — it measures where the GRID is, not where the
SWAP is; the gap between them has been measurable ever since `swq` started sending `swap_quality` blobs. (2) Field
report "vizual se zelo malo spreminja" [the visual changes very little]: session `bfde5630` had 3711 beats, 1578
colour swaps and 1647 brightness pulses that drew NOTHING — every FIRE that does not
clear the colour stride falls into `_commitUnifiedPulse`, whose only visual is the VSM flash,
scaled by `se_pulse_gain`, and that had been at 0 since 1.4.4 with no recorded reason.

**Flag / key:** `afl_lag_enabled` (dark, 0), `se_pulse_gain` = 0.30.

**A/B expectation:** `se_pulse_gain` is a pure rendering change — all counters
(`swaps`, `goff`, `sphase`) must stay the same, only the perceived activity doubles
(~40 swaps/min + ~42 pulses/min on the beats in between).

**Revert:** `se_pulse_gain = 0`, `afl_lag_enabled = 0`.

**Outcome:** `se_pulse_gain` kept (the visual is noticeably livelier); `afl_lag` enabled the same day.

### 2026-08-06 — VOICE_RECOGNITION arm killed (revert to UNPROCESSED)

**What:** `native_mic_src` → NULL for 1.4.4 and 1.4.5
(`supabase/dsp_config_2026_08_06_mic_src_revert_migration.sql`). Takes effect at the next
app launch (the plugin default is UNPROCESSED).

**Why:** the arm lost on the visuals AND on telemetry (~40 min of testing). Samsung's
VOICE_RECOGNITION has its own AGC: avg RMS **−7.7 dBFS** (unprocessed: −21…−35), AutoGain
railed at the minimum of 0.5 in 56 % of windows, the adaptive threshold crept 0.19 → 0.55 (max, railed)
over ~220 s, venue_cal `unreliable:true`, 12 bpm jumps in the first 5 min (~140/h), used-BPM
80↔135.6 (4:3/4:5 — outside the TOA families), while the native dbpm stands at ~101. Owner:
~5 min almost dead, then "približno ok" [roughly ok] — with the mic RIGHT NEXT to the speaker. `good_ratio` 0.42,
clarity 0.45 — the loudness is compression, not quality.

**Lesson:** all the slow adapters (AutoGain, threshold, venue cal, learned overrides, DTN) are
trained on the raw input; an AGC-processed source invalidates that state AND runs into the clamp bounds,
so the pipeline never settles. A far-field fix must raise the gain in the RAW domain:
the next candidate is `native_mic_field_dim` on UNPROCESSED, then float/24-bit capture.

**Outcome:** reverted 2026-08-06.

### 2026-08-05 — 1.4.5: a separate version for the mic far-field A/B

**What:** Version `1.4.4+33` → **`1.4.5+34`**, a new config row (a copy of 1.4.4 with all
of today's enables: `toa_enabled=1`, `se_color_anchor_downbeat=1`, `native_mic_src=1`).
Migration: `supabase/dsp_config_2026_08_05_v145_row_migration.sql`. No code changes —
the code went into APK 1.4.4+33 on the same day (see the two entries below).

**Why:** telemetry only distinguishes sessions by `app_version` (the build number is not recorded), so
1.4.4 is now a mixture of the old APK, the new APK without flags and the new APK with flags.
1.4.5 = a clean line: all 1.4.5 sessions are the new APK + toa + anchor + VOICE_RECOGNITION mic.

**A/B expectation** (1.4.5 vs the 1.4.4 baseline before 2026-08-05): `avg_rms_db` ↑,
`snr_est` ↑, silence + swap_drought ↓ at the same listening distance; bpm_jump ~2/h and
the half-time cadence hold. Kill for the mic arm: `goff_sd` ↑ or a visibly worse beat →
`native_mic_src = NULL` for 1.4.5.

**Outcome:** still measuring.

### 2026-08-05 — toa + colour anchor enabled; mic far-field keys; grid stride parity

**What:** (1) `toa_enabled=1` + `se_color_anchor_downbeat=1` for 1.4.4
(`supabase/dsp_config_2026_08_05_toa_color_anchor_on_migration.sql`). (2) Three dark mic
keys `native_mic_src` / `native_mic_field_dim` / `native_input_gain`
(`…mic_farfield_migration.sql`), Android source selection + API 29 field-dimension + iOS input
gain; `audio_config.source` now records the actual source. (3) `strideForBpm` gains a floor
`_colorAnchorMinStride` when the anchor is on — the group grid carries the same cadence as solo
(tests in `grid_stride_anchor_test.dart`). (4) In the evening `native_mic_src=1`
(`…mic_src_voice_recognition_migration.sql`).

**Why:** analysis of 16 sessions of 1.4.4 (~17 h): 268 bpm jumps (ratios 3:2/5:3 — TOA was dark the
whole time!), the cadence class changed in 45 % of locked windows; input −21…−55 dBFS, because
UNPROCESSED is raw but quiet.

**Outcome (measured the same day, ~6 h of the new APK):** bpm_jump 15.6 → **2.3/h (−85 %)**;
family jumps 31 % → ~4 %; colour swaps 0.87 → 0.52/beat, pulses 0.25 → 0.54/beat;
over-fire windows 17 % → ~2 %; half-time class 26 % → 70–83 %. Lock/score/lock_lost
unchanged. The `sdb` share stays at ~1 % → the anchor runs in the fires fallback (the position in the bar is
mostly unknown) — visually OK. **Kept.** The mic arm is still measuring.

### 2026-08-03 — downbeat-anchored swap cadence (dark launch)

**What:** A new key `se_color_anchor_downbeat` (dark, default 0). New pure functions
`anchoredStrideAllows` + `barDivisorAtMost` in `swap_color_gate.dart`, wired into the unified-chain
FIRE block in `visualizer_effects.dart`. Migration:
`supabase/dsp_config_2026_08_03_color_anchor_downbeat_migration.sql` (column added, 1.4.4 = 0).
Needs a new APK — new Dart code reads the key.

**Why:** the swap-timing measurement on the 2026-08-03 sessions separated two problems. The offset is solved
(`off_mean` −7 ms), but **the cadence is inconsistent**: session `295ada5b` (1.4.4, basic, 107 BPM)
gave `cov_reg` 0.49, gaps 1845 one-beat / 1788 two-beat. The active unified-chain path counts stride
by **FIRE** (`_beatsSinceColorSwap`), not by bar; at 107 BPM (effStride 1) the colour swaps
on every FIRE, and evidence-first skips ~37 % of beats unpredictably → random 1↔2 gaps.
A downbeat-anchored stride existed in the code (`_strideAnchorDownbeat`, the grid-drives path), but was
**unreachable** under the default values (the unified chain `return`s earlier; the anchor only lives at
`_minGapEnabled=false`).

**How:** when it is enabled AND the grid is `locked`, the colour swaps on a downbeat-anchored grid with
a minimum stride of 2 (every other beat), pinned to a bar divisor (`beatInBar % stride == 0`
is a regular subset). Evidence-first stays — only beats that FIREd swap; we pick a regular
subset. Liveness rescue (2x stride) + a 7 s watchdog hold NEVER-FREEZE. Unlocked /
unknown position in the bar → fall back to counting FIREs, so an unreliable bar never drives
the cadence. Consistent with rule 6 ("every other beat is acceptable").

**A/B expectation** (basic, locked stretches): `cov_reg` up towards ~0.9 (regular gaps),
swaps/min **down ~⅓** at medium tempo; `off_mean`/`sphase`/lock must NOT move
(this selects WHICH beats swap, not the timing). If swaps/min falls too low or freezes rise, the
bar is unreliable on this material and the anchor lands in the wrong place — kill it.

**Verified:** `flutter analyze` clean, tests green (13 new in `swap_color_gate_test.dart`).

**Revert:** `se_color_anchor_downbeat = 0` for 1.4.4.

**Outcome:** still measuring — needs a new APK.

### 2026-07-31 — 1.4.4: defaults aligned with the fleet

**What:** Version `1.4.3+32` → **`1.4.4+33`**, a new config row (a copy of 1.4.3).
`native_osf_beat_thresh` 0.70 → **0.55** and `native_adaptive_osf_floor` 0.35 → **0.28**
in Dart, Kotlin and Swift. Migration: `supabase/dsp_config_2026_07_31_v144_row_migration.sql`.

**Why:** a question from the field — "preveri, da stvar deluje dobro **brez** audio learninga;
učenje je namenjeno le temu, da malce izboljša glede na napravo" [check that the thing works well
**without** audio learning; learning is only there to improve things a little per device]. A correct request, and
it revealed a mismatch: `dsp_version_config` has been sending 0.55/0.28 for months, while the compiled
defaults stayed at 0.70/0.35.

Measured (session `880ea8ab`, 43 min): normalised OSF at detected beats p50 **0.59**,
p90 **0.88**. A threshold of 0.70 lets ~25 % of beats through, 0.55 lets ~63 % through. The old default was
therefore simply too strict.

The compiled value only shows up at the **first launch without network** — the only case that
cached configuration does not cover — but there the device ran with noticeably worse
detection than in every other session on the same device. That is exactly the hidden
divergence that made the half-tempo faults so hard to find.
Learning may improve the behaviour, but must not be a precondition for it working at all.

**A test fixed alongside:** the inner-band check had `0.70` written into it and failed
on a legitimate tuning change. It now derives the expectation from `p.defaultValue`, so it
checks the rule and not a specific number.

**Verified:** `flutter analyze` clean, 725 tests green.

**Revert:** `native_osf_beat_thresh = 0.70`, `native_adaptive_osf_floor = 0.35`.

### 2026-07-31 — both start-up fixes withdrawn; learning accelerated on a cold device

**What:** `se_warmup_hold_color` and `se_warmup_settle_ms` /
`se_warmup_stride` removed from the code; set to 0/null in the config. New: `learned_state` and `oct` telemetry,
`DspLearner.stepScaleForSessions`. Migration:
`supabase/dsp_config_2026_07_31_warmup_retire_migration.sql`.
Commits: `5a0334e`, `b4b9af3`, `cb69283`.

**Report:** "na začetku potrebuje skoraj pol minute, stoji pri miru, potem se spreminja
vsakih par sekund niti ne na beat; verjetno ima veze, ker sem resetiral audio learning"
[at the start it needs almost half a minute, it stands still, then it changes every couple of seconds
and not even on the beat; it probably has to do with me having reset audio learning].

**Both of my start-up fixes were wrong and are going out.**

`se_warmup_settle_ms=20000` + `stride=4` meant ~1.9 s between colours at 130 BPM —
exactly the reported "every couple of seconds". It worked exactly as designed; the design was wrong.
`se_warmup_hold_color`, meanwhile, released on the clock's first lock, and that lands ~2 s into the session,
when the tempo is still wrong (session `73fa85dd`: lock at 183.7 at ~2 s, the correct 129.7 only at 9.5 s).
It was neither too long nor too short — it was watching the wrong signal.

**A replacement was simulated and rejected before I would have written it.** The candidate: hold
until both tempo estimators agree. Simulation on six field sessions
(`bpm` / `dart_bpm` from `beta_dsp_log`):

| session | agreement | + reject at the ceiling |
|---|---|---|
| 73fa85dd | 14.0 s valve | 14.0 s valve |
| e02aa44e | **6.0 s "they agree" at 192.0** | 14.0 s valve |
| 5ab6f403 | **6.0 s at 192.0** | 14.0 s valve |
| bbe6a74b | 14.0 s valve | 14.0 s valve |
| ec89809d | **6.0 s at 192.0** | 14.0 s valve |
| 51db82d0 | 14.0 s valve | 14.0 s valve |

Without the guard they "agree" at 192.0 — which is a **clamp, not a tempo**. Agreement on a wrong
number is not evidence; the same trap as on 07-30 ("a value equal to the bound is not an estimate"), in a new disguise.
With the guard, true agreement never arrives within the window and all sessions fall to the safety
valve — the module would be an elaborate `if (12 s have passed)`, and a dead screen is explicitly rejected.

**Conclusion:** a start-up hold has no correct release signal in the data we
have. Instead of a weaker variant, both go out; start-up returns to its pre-07-30 state.
The first ~10 s may still chase the tempo — that is accepted ("ker na začetku nimamo dovolj
podatkov, bo verjetno malo čudno, ampak naj deluje kar se da dobro" [since we do not have enough
data at the start, it will probably be a bit odd, but let it work as well as it can]).

**Two blind spots closed (telemetry):**
- `learned_state` — nothing recorded whether a device has learned parameters. A reset device
  was indistinguishable from a broken one, which sent this session down the wrong path.
- `oct` — Kotlin has always counted deliberate octave halvings, but Dart never read them. First
  measurement: 1 halving in 43 min, which cleared that path as a cause of half tempo.

**Learning on a cold device:** `stepScaleForSessions` — 3x for the first two sessions, 2x for the next two,
then 1x. Convergence in ~3 sessions instead of ~10. The safety is structural, not optimistic:
`nudgeGuarded` clips every result to the inner band (±20 % of the range), so a larger step
reaches the edge of the band sooner but cannot leave it; the regret brake still undoes a bad move.

**Verified:** `flutter analyze` clean, 725 tests green (11 new).

**Revert:** `se_warmup_hold_color = 1` is meaningless — the code that read it has been deleted.

### 2026-07-31 — "locked" is not "settled": a settle window at start-up

**What:** Two new keys `se_warmup_settle_ms` (20000) and `se_warmup_stride` (4) for 1.4.3.
Migration: `dsp_config_warmup_settle`.

**Report:** "na začetku deluje precej slabo, premika preveč in skače sem in tja" [at the start it
works quite badly, it moves too much and jumps back and forth].

**Measured** (session `5ab6f403`, 1.4.3, 60 min — the first with the colour hold in the build):

```
 1.2 s  drifting, bpm 185
 3.2 s  venue_cal: profile 'loud'
 4.4 s  → LOCKED at 185           ← the colour hold releases here (wu = 7 blocks)
 6.5 s  swap_burst, then every ~2.5 s
10–50 s dbpm = 192.0 (clamp), src_nat = 1.0   ← the tempo is still wrong
60   s  dbpm = 182.5, src_nat = 0.07          ← only here does it settle
```

**The finding the previous fix did not capture:** the clock locks within 4.4 s, which releases
the hold — but the tempo it locked onto is still a clamp artefact. The IOI
histogram has not yet seen enough onsets, and adaptive whitening needs time before its
running per-bin maxima mean anything at all. **So "locked" is not the same as "settled".**

**Why I am not extending the hard hold:** a dead screen for a minute is worse than a wrong
colour, and NEVER-FREEZE forbids it anyway. Instead, within the settle window the
cadence is merely **slowed** — a colour every 4 fires instead of every fire. The show runs from the first beat,
it just does not thrash while the estimate is still moving. The stride can only be raised, never lowered,
so it cannot speed anything up.

**What is already good in this session:**

| | value |
|---|---|
| `off_mean` (swap offset) | **+2.6 ms** across 5285 swaps — the best so far |
| `locked_pct` | 0.962 |
| `wu` blocks | 7 — the start-up hold works |

**What remains:** `ontime` is 249 of 5285 (4.7 %), the histogram is bimodal — 1850 swaps > 60 ms
early, 1779 > 60 ms late, the middle sparse. The average is right, the individual swap is not.
This is spread, not offset, and lead will not fix it — which the Diagnosis panel now
also states explicitly.

**Revert:** `se_warmup_settle_ms = 0`.

### 2026-07-30 — the lead landed; colour hold at start-up; sustained tone

**The lead has landed.** Session `ec89809d` (DJ set, 12 min, `se_lead_target_early_ms=90`):

| lead | `off_mean` |
|---|---|
| 75 | +45.8 ms (late) |
| 110 | −43.1 ms (early) |
| **90** | **−5.4 ms**, early 655 / late 643 — balanced |

The systematic offset is gone. **The spread remains:** `ontime` is 7 of 1305 (0.5 %),
the histogram is bimodal — 536 swaps > 60 ms early, 388 > 60 ms late, the middle empty.
The average is right, the individual swap is not. This is the user's "ni konsistenten" [it is not consistent].

**Session start-up — new code, `se_warmup_hold_color` (dark, set to 1 for 1.4.3).**
Field report: "na začetku kar menja neke odtenke, naj takoj začne delati kot je" [at the start it just
swaps through some hues, let it start working properly right away].
In `ec89809d` this is visible exactly:

```
0.7 s  bpm_state_change → drifting, bpm 192.0, conf 1.0   ← 192 is the clamp, conf is an artefact
2.5 s  first colour swap
3.3 s  venue_cal: unreliable = true
5.8 s  → locked, bpm 183.2                                 ← only here is the tempo correct
```

Six seconds of swaps at a tempo that was a clamp artefact. The fix: until the clock has locked
**once**, a fire pulses the brightness and **holds the palette** (`_logBlock('wu')`). The latch is
latched — a later fall back into drifting does NOT re-arm it, otherwise every break mid-set
would freeze the colour. NEVER-FREEZE is respected: the pulse goes on every beat, the watchdog is untouched.

**Sustained tone:** `se_sustained_grace` 4 → **3**. Report: "za daljše tone inštrumentov deluje
bolje, ni pa še čisto ok" [for longer instrument tones it works better, but it is not quite ok yet]. At 4 beats and 157 BPM it takes ~1.5 s before loudness stops counting as
evidence — so the first second and a half of a sustained tone still swaps. At 3 that is ~1.15 s.
Moderate, because `se_wd_respect_hold=1` means the watchdog does not rescue during a hold.

**Files:** `visualizer_effects.dart` (+ two getters for the test), migration
`dsp_config_warmup_hold_color` (new column `se_warmup_hold_color`).
`flutter analyze` clean, 727 tests green (5 new).

**Revert:** `se_warmup_hold_color = 0`, `se_sustained_grace = 4`.

### 2026-07-30 — adaptive whitening peeled the histogram off the ceiling (keep it)

**Result.** Session `bbe6a74b` (1.4.3, 17 min, `native_whitening_enabled=1`) against all
the previous ones:

| | before | with whitening |
|---|---|---|
| `dart_bpm` | pinned to the ceiling (192, then 210) in 100 % of windows | **134.5 — a real value** |
| tempo source | native, sliding 166→65 | Dart, `src_nat` = **0.0** |
| `cov_reg` (gap consistency) | 0.73–0.83 | **0.90** |
| `lock` | 0.96–0.99 | 0.969 |

**This was the cause of most of the day's symptoms.** With a better OSF the histogram got
beats instead of note density for the first time and stopped running to the ceiling; that also removed the need for the
native source, which was sliding downwards. Whitening stays on — after a day of moving thresholds
this is the first change that addressed the quality of the signal instead of the bounds above it.
An irony for the record: it was parked on 2026-07-06 as an accomplice of SuperFlux, which has since fallen
on its own. For four weeks we were building tuning on top of a signal that this single flag fixed.

**What remains, both measured via `swq`:**

```
early 1295 (74 %) | late 434 (25 %) | ontime 21 (1.2 %) | off_mean −43.1 ms
hist[<−60 ms] = 1105    gaps: 1 beat 1573 (90 %), 2 beats 142
```

1. **The lead has overshot.** At `se_lead_target_early_ms` = 75 `off_mean` was
   **+45.8 ms** (late), at 110 it is **−43.1 ms** (early). Zero lies in between → **90**.
2. **Clustering.** 90 % of swaps are exactly one beat apart, the other 10 % arrive too soon:
   at 134 BPM the beat is 447 ms, while the absolute bound in `colorSwapAllowed` is 250 ms, so a
   sub-beat swap squeezes through. `se_color_min_gap_frac` 0.7 → **0.9** (0.9 × 447 = 402 ms).

**Two flags:** `se_lead_target_early_ms` = 90, `se_color_min_gap_frac` = 0.9.
Orthogonal — `swq` measures `off_mean` and `cov_*` separately, so it is safe to move both at once.

**Expectation:** `off_mean` towards 0 and `ontime` substantially above 1.2 %; `swap_burst` down,
`cov_reg` stays ≥ 0.9.

**Revert:** `se_lead_target_early_ms = 110`, `se_color_min_gap_frac = 0.7`.

### 2026-07-30 — raising the ceiling refuted; both estimators are broken

**What:** `bpm_range_max` 210 → **192** (revert), `native_whitening_enabled` → **1**.
`tfg_enabled` stays at 1.

**What refuted the raised ceiling.** Session `9b0c2d45` (1.4.3, 27 min, `bpm_range_max=210`):

```
dart_bpm = 210.0 in ALL windows, the whole session
grid:   166 → 147 → 107 → 82 → 65 → 68 → 83   (gradual downward slide)
src_nat = 1.00, goff_sd 104 → 265 ms
```

210 is exactly the new ceiling. Before, Dart was pinned to 192, now to 210 — **it does not run at 190
because the music is 190, it pins itself to whatever ceiling it is given.** The previous diagnosis
("the music is 190, the 192 ceiling is too tight") was wrong; the correct one is that on this
material the IOI histogram systematically escapes upwards because 8th/16th-note onsets dominate — which is the same
mechanism the comment at `hb_fold` already describes for v1.2.7.

So **neither of the two estimators is usable for this music**: Dart is pinned to the ceiling,
native slides downwards. That is also why no further intervention in the thresholds or the arbiter can help —
both sources are bad, and choosing between them is not a solution.

**`tfg` was on and did not help — and now I know why.** The slide goes in small steps:
147/166 = 0.88, 107/147 = 0.73, 98/107 = 0.92, 82/98 = 0.84, 65/87 = 0.75. The guard catches drops
below `drop_ratio` = 0.80, so it catches only some of them and does not see the cumulative drift. **A safeguard with
a relative threshold on a single step does not stop a cumulative slide.** It stays on (it does no harm),
but it is not the solution.

**Hence `native_whitening_enabled = 1`.** This is the only existing knob that addresses the **quality
of the OSF** instead of the thresholds above it. Per the literature (Stowell & Plumbley, adaptive whitening) it normalises
each bin by its recent maximum and raises the F-measure of onset detection by >10 percentage
points; it is causal and cheap. Here it was parked on 2026-07-06 **together with SuperFlux**, so it was
never measured on its own — SuperFlux has since received its verdict (retired 07-30), whitening has not.

**Expectation:** a cleaner OSF ⇒ the IOI histogram gets beats instead of note density ⇒ `dart_bpm`
peels off the ceiling (192) and starts showing varying values. That is the only real test: if
`dart_bpm` stays pinned at 192, whitening is not enough and the next step is a percussive-only OSF
(NINOS² or HPSS) from the research.

**Revert:** `native_whitening_enabled = 0`, `bpm_range_max` is already back at 192.

### 2026-07-30 — `tfg_enabled=1`: tempo collapse after a break

**Report:** "deluje veliko bolje, samo po nekem času izgubi konsistentnost, zamuja, zamenja
ravno vmes med beati" [it works much better, only after a while it loses consistency, it is late, it
swaps right in between the beats].

**Found in the `beat_sample` time series** (session `f41ee452`, 1.4.3, 27 min):

```
 0–14.3 min   grid 192 BPM    goff −15..−58 ms   goff_sd 71–110   ← good
15.2 min      break           goff_sd 252        avg_thresh 0.09  ← soft section
16.8–27 min   grid 73.3 BPM   goff −92..−200 ms  goff_sd 160–250  ← stuck
```

After the soft section the tempo collapsed from 192 to 73.3 and stayed there for **12 minutes**. `sphase` moved from
being scattered around the middle into the extreme bin ([…,0,8] / […,0,9]) — this is the user's
"it swaps right in between the beats". The first 14 minutes were good; the degradation is event-driven,
not gradual.

**Why `tfg` and not `toa`.** `TempoFloorGuard` is written for exactly this mechanism: during breaks
the IOI histogram loses its clean peak, energy spreads over long intervals and the peak lands in
the lowest bin. Its motivation states that 31 of 91 measured drops land at ≤ 72 BPM
— our 73.3 is in that window. It is safe by design: it never forces a new tempo, the worst it
does is hold the current one (`_maxHoldMs` 20 s).

`TempoOctaveArbiter` would be **wrong** here: per the comment in `beat_detector.dart:47` it folds
challengers onto the *current* tempo, so it would entrench a wrong lock rather than fix it. It stays off.

**Flag:** `tfg_enabled = 1` for 1.4.3 (default thresholds: `drop_ratio` 0.80,
`min_hold` 1.5 s, `release_frac` 0.92, `max_hold` 20 s).

**Expectation:** after a soft section the grid stays at the committed tempo instead of dropping towards 70;
`goff_sd` does not jump above ~150 ms; no more 10-minute stretches on the wrong octave. If the collapse
happens anyway, the break is longer than 20 s and `tfg_max_hold_ms` is the next knob.

**Revert:** `tfg_enabled = 0`.

**A note on the yardstick:** `swap_burst` (threshold 3 swaps in 1 s) is **useless** on fast music —
at 189 BPM a swap on every beat is 3.15/s, so it fires by definition. That is why I
wrongly restored the fold in the morning; it is back at 0. The threshold should be relative to the tempo.

### 2026-07-30 — 1.4.3: cadence back up, ceiling raised

**What:** Version **1.4.3+32**. A new config row (a copy of 1.4.2) with `bpm_range_max = 210`.
On both rows: `se_color_fold_min_ms` 400 → **0**, `se_lead_target_early_ms` 75 → **110**.
Migration: `supabase/dsp_config_2026_07_30_v143_lead_fold_ceiling_migration.sql`.

**Why the fold goes:** it was added when the grid was swinging 70↔190 and the colour was flickering. With the
octave fixed (grid 190 in 96 % of windows) that cause is gone, and the fold now only takes cadence away:
the chain fires on ~64 % of beats, and the fold counts **fires**, not beats, so two fires span three
beats. Without the fold the colour lands on every fire ≈ 500 ms at 188 BPM (~2/s), which stays below
the burst threshold (3/s). The absolute bound of 250 ms in `colorSwapAllowed` remains as strobe protection.

**Why a ceiling of 210:** the `BeatDetector` bounds are remotely tunable for the first time in this build. 192 was the
ceiling that ~190 BPM material was permanently pinned against — that is exactly what triggered `isRailed`
and handed the grid to the native estimate stuck at 70. It only takes effect with the 1.4.3 build.

**Revert:** `se_color_fold_min_ms = 400`, `se_lead_target_early_ms = 75`, `bpm_range_max = 192`.
If `swap_burst` rises again, it is an unstable grid and not the fold.

**CORRECTED the same day — turning the fold off was a misjudgement.** The first 1.4.3 session (`e7b0ea17`,
9 min, grid stable at 189 BPM) gave **`swap_burst` = 169** against 2–3 with the fold. The assumption
that the fold was only needed because of the octave swings was wrong: at 189 BPM a fire on
every beat is already ~1.9/s by itself and in clusters exceeds the 3/s threshold. The fold is back at **400** on
both rows. What remains open is that `colorFoldStride` counts **fires** and not beats —
at a ~64 % FIRE share a stride of 2 therefore means ~3 beats. That is code, not configuration, and it awaits
the lead assessment from the first completed 1.4.3 session.

**What the raised ceiling gave** (`e7b0ea17`, `bpm_range_max` not yet active, but guard=0 is):
grid 189 BPM, `goff_sd` **48.1 ms** — the best measured so far (was 100–160), `lock` 0.992,
`good_ratio` 0.465 — also the best. `oct` = 0.

### 2026-07-30 (late) — the octave solved, `swq` measured for the first time where we are

**Confirmation of the fix.** Session `51db82d0` (1.4.2, 10 min, `aa_railed_ioi_guard=0`) against
`880ea8ab` (same build, guard=1):

| | guard ON | guard OFF |
|---|---|---|
| grid | 70 BPM in 65 % of windows | **190 BPM in 96 %** |
| `src_nat` | 1.0 | **0.013** |
| dart/grid ratio | 2.7 | **1.00** |
| `goff_sd` | 100–160 ms | **58.5 ms** |
| `swap_burst` | 296 → 2 | **3** |
| `good_ratio` | 0.422 | **0.459** (the best so far) |

The octave problem, which was the cause of all three field symptoms, is fixed with a single
configuration line.

**The first `swap_quality` blob** (n=581) — the module enabled in the morning emitted its first data:

```
late 413 (71 %) | early 132 (23 %) | ontime 36 (6 %)   off_mean +31,8 ms
hist [<-60: 73, -60..-30: 51, -30..-15: 19, ±15: 18, +15..+30: 16, +30..+60: 189, >+60: 215]
cov_mode 3  cov_reg 0,73
```

Two things we have not been able to see until now:

1. **71 % of swaps are too late, only 6 % are on time** (±25 ms). 215 of them are more than 60 ms late.
   Because `goff` is −52.6 ms (the grid leads the music) and the swap lags the grid by 32 ms, the
   swap lands ~20 ms before the sound — while the `se_lead_target_early_ms` target is 75 ms. **~55 ms are missing.**
   The cause is structural: `AdaptiveFireLead` closes the loop on `goff`, so it measures where the
   **grid** is, not where the **swap** is. The loop cannot see the delay between FIRE and the colour actually changing.
2. **The gap between swaps is 3 beats** (73 % consistent), not 2 as a fold of 400 would give.
   The explanation: the chain fires on ~64 % of beats (1233 FIREs across ~1924 beats), and the fold counts FIREs,
   not beats — so 2 FIREs span 3 beats. At 188 BPM that means a colour every ~1.05 s,
   which is the user's "it does not swap where the beat is clear".

**What I changed:** `se_lead_target_early_ms` 75 → **110** (one knob, existing, clamp
40–140). It addresses point 1 — expectation: `off_mean` towards 0, the `late` share down, `ontime` up.
I did not touch point 2: it requires a decision between more swaps and the risk of the flicker
returning, and that is not my decision to make.

**Revert:** `se_lead_target_early_ms = 75`.

**Outcome:** still measuring.

### 2026-07-30 (evening) — the tempo ceiling was a trap, not a safeguard

**What:** `aa_railed_ioi_guard = 0` for 1.4.2 (immediately, no APK). Code: `bpm_range_min` /
`bpm_range_max` are finally wired into `BeatDetector` — the column existed from the start and
was not connected to anything, so the 192 ceiling was effectively hardcoded.

**Report:** the webapp shows that everything is fine, but in reality the effect often does not swap on a clear
beat, it is not consistent, and — most tellingly — *"menja na vsako drugo, potem vmes prestavi
in je za dve premaknjen, potem spet vsako drugo"* [it swaps on every other one, then in between it shifts
and is offset by two, then every other one again].

**What the data showed** (session `880ea8ab`, 1.4.2, 43 min):

| | value |
|---|---|
| Dart estimator | **190 BPM in 100 % of windows**, consistent |
| grid | **70 BPM in 65 % of windows**, 190 in 24 % |
| `src_nat` | 1.0 — native the whole time |
| OSF at beats | p50 0.592 against a mean of 0.373 — **healthy** |
| `oct` | **1** — Kotlin's halving path fired once |

**The causal chain, finally complete.** The music runs at ~190 BPM. `BeatDetector._maxBpm` is 192, so
the material sits one unit below the ceiling — the IOI histogram is permanently at its clamp, `isRailed`
reads true, and `aa_railed_ioi_guard` (added 2026-07-29 with the justification "a histogram at the ceiling
is not evidence") hands the grid to the native estimator. And that one is stuck at 70 BPM. So the guard
correctly determined that Dart was not to be trusted, and handed the controls to something worse.
**A ceiling that real material reaches is not a safeguard — it is an error generator.**

**Why "it shifts by two":** `colorFoldStride` computes from the current grid tempo. At 190
(316 ms) the fold is 2, at 70 (857 ms) it is 1. The grid swings between them, so the fold swings too —
the "every other one" pattern shifts at every switch. The fold is not to blame; it only makes the swing visible.

**Why the webapp shows healthy:** `locked_pct` = 0.998. The grid IS perfectly stable — on the wrong
octave. Any metric that measures stability rather than correctness will rate such a recording as
excellent. The same pattern as 2026-07-26 (see `project_halftempo_visual_static`).

**`oct = 1` closes one branch:** Kotlin's octave degradation fired once in 43 minutes,
so it **is not to blame** and `native_alt_bass_ratio` is not the target. The native resonator locks low on its own.
That is precisely why it was right not to guess at this last time.

**Flag / key:** `aa_railed_ioi_guard = 0` (immediately). New wiring: `bpm_range_max`
(clamp 150–260) and `bpm_range_min` (30–100), default values unchanged, so the
absence of the column is bit-identical to before. Needs a new APK.

**Expectation:** `src_nat` falls towards 0 (Dart 190 instead of native 70), the grid settles
around 190, the fold stays firmly at 2 and the "shifting by two" disappears. After the next APK,
raise `bpm_range_max` to ~210 so the material is no longer anywhere near the ceiling.

**Revert:** `aa_railed_ioi_guard = 1`; `bpm_range_max` back to 192 (or remove it).

**Outcome:** still measuring.

### 2026-07-30 (afternoon) — the measurement corrects the morning's fix

**The first session after the morning changes** (`b5007525`, 1.4.1, 23 min, 809 windows) measured
what each of the two changes did. One was right, one was wrong:

| | 22:42 (before) | b5007525 (after) |
|---|---|---|
| `pg` + `up` blocks | 501 | **0** |
| watchdog rescues | 3 / 12 | **2** |
| swaps/s | 1.31 | 2.04 |
| **`swap_burst`** | 70 | **296** |

**What this means.** The parking and freezing of the colour are fixed — that held.
But the flicker the user reported immediately afterwards is **a consequence of that same change**:
there are 4x as many bursts. The report was not describing the previous state, but the new one.

**Why `se_color_fold_min_ms = 320` would not solve it.** The grid tempo distribution in this session:
p50 155.9 / p75 172.4 / p90 181.8 / max 191.9. A fold at 320 ms only catches grids above ~187 BPM
= **6.3 % of windows**. The value was derived from the previous session, where the grid swung up to 192, and
does not apply to this distribution.

**The fix (1.4.2):**
- `se_color_fold_min_ms` 320 → **400** — catches everything above ~150 BPM, i.e. ~55 % of windows. At p50
  156 BPM (385 ms) a stride of 2 ⇒ a colour every ~770 ms, which is rhythm and not strobe. The brightness still
  pulses on every held fire, so the previous "it freezes" does not come back.
- `se_ucm_pulse_only` 0 → **1** — a revert of the morning's revert. The data proves it right: 193
  `ucm` (grid-forced, weak evidence) fires were now going through as full colour swaps and
  contributing to the clustering. As pulses they were handled correctly.
- `se_phase_guard_enabled` **stays 0** — this half of the morning change is demonstrably good
  (`pg` 379 → 0, `wd` 12 → 2, no downside in `goff`).

**Expectation:** `swap_burst` back towards ~70 or lower, `pg`/`up` stay 0, `wd` stays ≤ 2.
If the burst stays high, the clustering is in the grid's own swinging and not in the colour cadence — in that case the
next step is layer 1 (the octave), with `oct` telemetry as the evidence.

**Revert:** `se_color_fold_min_ms = 320`, `se_ucm_pulse_only = 0` for `1.4.2`.

**Note (security, separate from the DSP):** the anon key from `dart_defines/prod.json` has **write
permissions** on `dsp_version_config` — a PATCH via REST succeeds. That key is in every APK, so
anyone with a decompiled APK can change the DSP configuration of the entire fleet. Convenient for tuning,
not for production. RLS should allow anon `select`, not `update`.

### 2026-07-30 — 1.4.2: flickering between two colours = the same unstable octave, other side

**What:** Version `1.4.1+30` → **`1.4.2+31`**. New key `se_color_fold_min_ms = 320` and
carrying the entire configuration row over to 1.4.2.
Migration: `supabase/dsp_config_2026_07_30_v142_row_and_colour_fold_migration.sql`.

**Report:** "barva ena se na beat spremeni na barvo dve in potem nazaj na barvo eno"
[colour one changes on the beat to colour two and then back to colour one] —
it reads as flickering between two colours, not as rhythm.

**What is NOT a bug:** Basic by design alternates **exactly two** palette colours (`_showingA` toggle;
every palette in `models.dart` has two colours). A→B→A on its own is correct.

**What IS a bug — the rate.** On a 192 BPM grid the colour swaps every ~312 ms; three switches
per second stop reading as a beat and start reading as a strobe. This is the **same cause as the previous
report, seen from the other side**: the grid does not sit at half tempo, it **oscillates** between half and full
(`src_nat` 0.50–0.62, ratio 1.17–1.71, 20 BPM jumps in 11 min):

| grid | colour every | how it reads |
|---|---|---|
| ~95 | ~630 ms, half of them parked by the guards | "does not swap on every beat", "freezes" |
| ~192 | ~312 ms | "swaps back and forth", flickering |

One unstable octave, two opposite symptoms. (70 `swap_burst` events in 660 s — the burst threshold
is **3** swaps per second, not 5; the comment above the constant is stale.)

**Why the existing guards do not catch this:** `colorSwapAllowed` has an absolute floor of 250 ms
(hardcoded default argument, no remote lever) and a tempo-relative 0.7 × `beatMs`. **Both are
computed from the current grid tempo** — when the grid doubles, both halve
(0.7 × 312 = 218 ms, below the absolute floor). A guard calibrated on a quantity that is wrong cannot
catch that error.

**Fix:** `colorFoldStride` is built for exactly this. At 320 ms:
grid 192 → stride 2 → colour ~625 ms (the flicker disappears); grid 95 → stride 1 → **unchanged**
(the slow half of the oscillation does not get worse); grid ≤158 → untouched. Brightness still pulses
on every held fire.

**Why it was 0 until now:** the Dart comment ties it to the EVERY-BEAT mandate of 2026-07-06. The owner
replaced that on 2026-07-29 with the "evidence first" rule, which explicitly says that firing on every
other beat is acceptable and that half-time folding is allowed. The zero is a leftover of a revoked
rule, not a live decision.

**Carrying the row over to 1.4.2 — mandatory before the build.** `fetchDspVersionConfig()` looks up by
`AppInfo.version`. A 1.4.2 build without a 1.4.2 row reads nothing and everything falls back to the Dart
defaults: `swq_enabled`, `clar_dgi_relief`, `native_superflux_enabled` (back **ON** —
a retired arm!), `se_ucm_pulse_only` and `se_phase_guard_enabled` (back to parking the colour),
htg/dgi/hb_fold. That is exactly how the 1.3.0 → 1.3.1 carry-over was lost (`bc_bias`, `ugoff`). The migration
therefore copies the **whole row**, it does not enumerate keys.

**A/B expectation:** `swap_burst` → near 0; swaps/min down **only** in the windows where the
grid is above ~187 BPM; `sphase`/`goff` unchanged. If swaps/min also drop at normal
tempo, the fold is catching legitimate fast tracks and 320 is too low.

**Revert:** `se_color_fold_min_ms = 0` for `1.4.2`.

**Outcome:** still measuring.

### 2026-07-30 — the colour was parked, not lost (field report)

**Report:** two 1.4.1 sessions (`1bf89275` 22:11, `f1f796d0` 22:42, both basic, SM-G780G) —
the colour does not swap on every beat, visibly stalls and then wakes up, does not move
in sync with the music, sometimes just stops.

**The trap in the numbers:** `swaps_total` says 82–99 % of beats. That does NOT mean a colour swap —
it counts chain fires, not actual palette changes.

**Measured cause, two layers.**

*Layer 1 — the grid is an octave too low.* The Dart IOI tempo and the grid tempo differ by
almost exactly 2×, and precisely when the arbiter is using the native source:

| `src_nat` | dart/grid ratio |
|---|---|
| ~1.00 | 1.87–2.20 (95.5 against 192.0) |
| ~0.00 | 1.00–1.04 |
| 0.35–0.84 (switching) | 1.17–1.71, 20 BPM jumps in 11 min |

**Not a 1.4.1 regression:** 1.4.0 shows the same (18:06 ratio 1.97; 09:53 2.20). Therefore
`hb_fold_enabled=1` — the only 1.4.1 novelty in this area — is **acquitted** and stays.

*Layer 2 — and this is what you actually see.* With the grid at half tempo every real musical
beat falls **mid**-grid-beat, and that is exactly where two guards hold the colour back:

| session | beats | `pg` | `up` | held |
|---|---|---|---|---|
| 22:42 (660 s) | 992 | 379 | 122 | **501 (~50 %)** |
| 22:11 (1754 s) | 2185 | 113 | 80 | 193 (~9 %) |

`pg` = mid-beat phase guard (pulse yes, colour parked until the next edge).
`up` = ucm→pulse degradation. So the chain fires on the beat, but the palette is told to wait.
Then `wd` kicks in (12 and 3 watchdog rescues) — the palette stands still until the 7-second
liveness limit forces it. **"Freezes and wakes up" is exactly this** — measured, not guessed.

**Why lowering `se_phase_guard_prox` does NOT help:** the guard blocks while
|phase − 0.5| < prox. With the grid at half tempo the real musical beat sits **at 0.5** — in
the dead centre of the blocked window. Any prox above the lower bound 0.05 therefore blocks precisely
those swaps that are musically correct. The window has to be removed, not narrowed.

**What I changed (layer 2 only, both reverts to the Dart default — no new lever):**
`se_ucm_pulse_only` 1 → **0** (A/B from 2026-07-20, never confirmed, carried over from the 1.3.0 row)
and `se_phase_guard_enabled` → **0** (documented kill switch from 2026-07-18).
Migration: `supabase/dsp_config_2026_07_30_unpark_colour_migration.sql`. **Takes effect immediately,
no new APK needed.**

**Expectation:** colour swaps/min up by roughly the held share (~50 % in 22:42),
`wd` → ~0, `pg`/`up` → 0. The visual should stop stalling. What remains is **one colour per one musical
beat with the grid at half tempo** — which is what the user wants — but not a correct grid.

**Risk, discovered:** without the guard, a mid-beat FIRE on a *correct* grid will now swap
the colour instead of holding it — that is the off-beat look the guard was preventing. We have to watch
`goff` / `sphase` spread on sessions where the grid is right (`src_nat` ~0, ratio ~1.0).
If it smears there, the guard goes back up and the fix has to move to layer 1.

**Why I did not tackle layer 1:** Kotlin has an octave-degradation path
(`octaveFixEnabled` — halves when the in-between beats are weak), whose bass guard is now
`native_alt_bass_ratio = 1.0`. At 1.0 the test `bassWeak < bassStrong × 1.0` passes on
**every** smallest difference, so the guard is practically inactive and is a justified suspect.
**But:** the halving counter (`octaveHalvesCount`) existed in Kotlin and Dart never
read it, so there is no evidence whether that path fires at all or whether the resonator
locks onto a sub-harmonic by itself. Those are two different bugs with two different fixes —
guessing here is exactly the mistake this project keeps paying for.

**New measurement (code, ships with the next APK):** `dspOctaveHalves` is routed into
`beat_sample` as `oct` (delta per window). Present ⇒ the Kotlin halving path
fired; absent ⇒ the resonator locked lower on its own. The next session decides this.
Files: `performance_metrics.dart`, `audio_reactive_controller.dart`,
`session_event_logger.dart`, `visualizer_screen.dart`.

**Revert:** `se_ucm_pulse_only = 1`, `se_phase_guard_enabled = 1` for `1.4.1`.

**Outcome:** still measuring.

### 2026-07-30 — Pulse and Flash got degradation relief (and found an older hole)

**What:** `beatTrigger()` in `visualizer_effects.dart` relieves both low-tier thresholds
proportionally to degradation: `threshold × (1 − clar_dgi_relief × degradationIndex)`. New key
`clar_dgi_relief`, set to **0.30** for 1.4.1 (same as `dgi_fire_relief`).
Migration: `supabase/dsp_config_2026_07_30_clar_dgi_relief_migration.sql`.

**Why:** Degradation has been continuous since 1.4.0 (`dgi_enabled=1`) and three consumers relieve
thresholds — the adaptive onset threshold in the detector, the native gate, and fire-clarity in
`UnifiedBeatChain`. The first two are shared, the third is **Basic only**: the chain is driven by
`SwapEffect` and nobody else. Pulse and Flash fire through `beatTrigger()`, whose low
tier holds everything back until `clarity ≥ 0.5` OR `gridTrust ≥ 0.5` — and those are exactly the two signals
that distance tramples. At the far end of the hall Basic was therefore firing on a relieved threshold
while Pulse and Flash went silent on a fixed one. Same music, two different verdicts, the difference was
only which path the effect runs through. 1.4.0 gave them a timing margin (`ant_enabled`),
but not the threshold relief — they were left half converted.

**What I found along the way — an older and quieter fault:** the `clar_*` keys were wired
**only** into `SwapEffect.applyRemoteConfig`. `visualizer_screen` configures only the effect
it builds, so a session started directly in Pulse or Flash **never used** `clar_*`
and ran on the Dart defaults. The new key would therefore have had no effect for exactly the two
effects it exists for. The wiring is now in `applyBeatTriggerRemoteConfig()`, called
independently of the selected style. Retroactive consequence: every previous field reading of
`clar_high_clarity` / `clar_grid_trust_min` applied to **Basic sessions only**.

**Scope:** Pulse and Flash. Basic does not call `beatTrigger` — unchanged. Flow (`BarsEffect`)
has its own gate on the bar grid (`bpmConfidence ≥ 0.25`), not on clarity, so it is deliberately
untouched. Flash's `fe_trust_gate` (conf ≥ 0.28) is **not** relieved — it exists to
prevent "vtripa preveč" [flickers too much], and loosening it is a separate experiment with the opposite risk.

**Flag / key:** `clar_dgi_relief` (Dart default 0.0 = no effect; clamped to 0.6,
so the threshold cannot drop below 0.2 — a dead signal is still held back, which the test covers).

**A/B expectation** (Pulse/Flash sessions at distance): activity/min **up**, `good_ratio`
up or equal, `goff` / phase spread **must not widen** (that is where it would show if
the relief lets off-beat heuristic pulses through), freeze/boredom down or equal.
Basic sessions must be bit-identical — any movement there means the wiring leaked.

**Revert:** `clar_dgi_relief = 0` for `1.4.1`.

**Outcome:** still measuring — needs a new APK (the code is not in the current build).

### 2026-07-30 — SuperFlux retired; swap quality monitor enabled

**What:** For 1.4.1: `native_superflux_enabled = 0` (was 1 since 2026-07-29) and
`swq_enabled = 1`. Configuration only, no code changes.
Migration: `supabase/dsp_config_2026_07_30_superflux_retired_swq_on_migration.sql`.

**Why — the scale first, because all thresholds hang off it.** The telemetry `osf` is
normalised (`osf / osfRunningMax`, `AudioReactivePlugin.kt:1050`), so a shift of the
scale shifts every OSF threshold at once. Raw averages would mix the scale with
loudness, so OSF is split by `rms_db` (same phone, same day; B = one session
`1bf89275` with `remote_cfg n=14`, A = four sessions of the same morning with `n=13` + all of 1.4.0):

| rms_db | A mean → B | A p95 → B p95 |
|--------|-----------------|---------------|
| −40..−35 | 0.230 → 0.102 | 0.418 → 0.184 |
| −35..−30 | 0.232 → 0.120 | 0.434 → 0.225 |
| −30..−25 | 0.262 → 0.147 | 0.431 → 0.215 |
| −25..−20 | 0.286 → 0.155 | 0.411 → 0.224 |

At equal loudness the whole distribution therefore drops to ~45–55 % of the previous one. The sharpness
(p95/p50) that was supposed to rise did not: 1.66 in B against 1.44–1.80 in the baseline — within noise.
The max filter compressed the signal but did not separate peaks from the floor any better.

**Do those four thresholds need recalibrating?** No. The adaptive path already followed the threshold
down on its own (`avg_thresh` 0.348 → 0.136 while locked, `osf_gate` 0.522 → 0.429). The threshold was not
sitting in the wrong place — the signal/floor ratio got worse. Recalibrating
`native_osf_beat_thresh` / `native_adaptive_osf_floor` / `htg_onset_min` / `sr_osf_gate_*`
would therefore not have saved this arm; with SuperFlux off the scale returns to the old one and those four
numbers stay valid, unchanged.

**SuperFlux outcome: reverted.** All three "must not" lines from the 2026-07-29 migration failed,
in the same direction as the parked v1.2.3 test:

| Metric | A → B | Requirement |
|---------|-------|---------|
| `goff_sd`, locked | 100.7 → 161.6 ms (p50 91.6 → 158.1) | must not widen |
| BPM jumps/min | 0.38 → 0.67 | must not rise |
| `locked_pct` | 0.93–0.99 → 0.907 | ≥ 0.93 |
| `good_ratio` (per beat) | 0.386–0.46 → 0.335 | should rise |

Two independent tests (v1.2.3 on different hardware and different music, now 1.4.1) show
the same signature, so the retirement clause from the 07-29 migration applies: we do not repeat this arm.
Fair caveats: B is one session, the upload was partial, the material was more chaotic
(part of the session `clock=drifting`). The verdict rests on the loudness-levelled scale shift and the repeat
of the v1.2.3 signature, not on the individual differences of this one session.

**swq_enabled — why now.** `SwapQualityMonitor` has been in the code since 1.3.0 but never ran:
the flag was turned on in the 1.3.0 row before the code was in the APK, and it was not carried
forward. In the 1.4.1 build the code IS there, wired in `visualizer_screen.dart:3207` (swap →
`recordSwap`) and emitted at session end (`:1796`). It measures the swap offset in signed
milliseconds (sign as in `goff`: + = late) and a histogram of gaps in beats, only in the
locked state. Enabling it in the same migration as the SuperFlux switch-off is deliberate: we want to read the
monitor over a known-good baseline.

**Flag / key:** `native_superflux_enabled=0`, `swq_enabled=1`.
`swq_tol_ms` (25) and `swq_min_conf` (0.5) left at the Dart defaults — one lever at a time.

**A/B expectation:** a `swap_quality` event with `n > 0` appears in `app_sessions.events`,
`off_mean` in ms, `cov_mode` ≈ 2 and `cov_reg` as a correctness share. Nothing else may
move — if any DSP metric moves, the monitor is not as passive as it is designed to be,
and the flag goes straight back to 0. Since the baseline `goff` runs around −60 ms with sd ~100,
at a 25 ms tolerance most swaps will be classified as "early", not "on time" — that is an honest
measurement, not a badly set tolerance; the detail is carried by the histogram (±15/30/60 ms).

**Revert:** `native_superflux_enabled = 1` (brings SuperFlux back) or `swq_enabled = 0`
(turns the monitor off) for `1.4.1`.

**Outcome:** still measuring — waiting for the next evening test.

### 2026-07-29 — a sustained tone swapped the colour mid-tone ("trumpet")

**What:** Two new keys `se_sustained_grace=4` and `se_wd_respect_hold=1` for 1.4.0.
Code: `unified_beat_chain.dart` — loudness no longer counts as beat evidence when there has been
no onset for 4 beats in a row; `visualizer_effects.dart` — a deliberate chain hold is exempt
from the watchdog.

**Why:** The chain already had a `sustained-weak suspension` protection, explicitly named
"trumpet solo" in the comment — and it **never engaged**. The live-evidence clock was
refreshed by `clarity >= fireClarity`, and `clarity` is *loudness × tempo confidence*.
A sustained tone is loud, the flywheel keeps running, so clarity stays high every frame and
the drought never triggers. The 2026-07-07 redesign had already found the same fault in `gridTrust` and
removed it from that clock — it fixed one hole and left the identical one in `clarity`.
The other half: even during a correct hold the watchdog forced a swap after 4500 ms, which
*was* that mid-tone swap.

**Flag / key:** `se_sustained_grace` (Dart default 0 = off), `se_wd_respect_hold`.

**A/B expectation:** swaps during sustained instrumental/vocal passages → 0;
swaps on the right beat during normal music unchanged. Quiet but real music must not
suffer — the test drives clarity 0.1 with onsets and still gets a fire on every beat.

**Revert:** `se_sustained_grace = 0`, `se_wd_respect_hold = 0`. Commit `ff4a623`.

**Outcome:** still measuring — waiting for the morning test.

---

### 2026-07-29 — the learner was learning by a score that never moves

**What:** `learn_score_v2=1` for 1.4.0. `DspLearner` gets a new objective function.

**Why:** `DspLearner` is wired in (`main.dart:137`) and adapts 7 detection parameters to the
device, with an internal deadband and a regret brake. But it was optimising
`100*(1 - 0.6*searching - 0.4*freeze)`, and in the field `searching` is 0–3 % and `freeze` ~0
⇒ score **97–100 in every session**. A session whose grid sat at 190 BPM the whole time got
the same score as a correct one. The brake was comparing two immovable numbers — the learner could not
know whether its correction had helped. **It was adapting blind on every device.**

**Flag / key:** `learn_score_v2` (Dart default 0).

**A/B expectation:** the learned overrides start moving in correlation with
tempo stability instead of randomly. Measured resolution: the old score separates a perfect
session from a measured failure by < 1.5 points, the new one by > 45.

**Revert:** `learn_score_v2 = 0`. Commit `89b32ee`.

**Outcome:** still measuring.

---

### 2026-07-29 — the EVERY-BEAT rule replaced by EVIDENCE-FIRST; double-tempo folding enabled

**What:** `CLAUDE.md` rule 6 rewritten following the owner's decision. `htg_enabled=1`,
`htg_onset_min=0.25`, `htg_min_bpm=160`, `htg_hold_ms=6000`, `htg_weak=0.30` for 1.4.0.

**Why:** Owner: *"zanašamo se na oprijemljive podatke, da je tempo pravilen … zelo
hiter ritem verjetno ni pogost … ni nič narobe, če zamenjamo na vsako drugo."* [we rely on tangible
evidence that the tempo is right … a very fast rhythm is probably not common … there is nothing wrong with
swapping on every other one.] The old
rule explicitly forbade folding. The grid sits at 186–190 BPM for entire sessions (96 % of
windows in `fe951790`, 93 % in `6cf34d0b`) with `lock: EXCELLENT`.
Why folding failed last time: `htg_onset_min` was **0.5**, while the measured
`osf_avg` of this fleet is **0.18–0.33** — the support threshold stood *above* the average onset,
so the real in-between hits were never counted and every fast grid looked
doubled. 0.25 is just below the measured average.

**Flag / key:** `htg_enabled`.

**A/B expectation:** sessions at 180–190 BPM drop to ~90–95; `bpm_jump` rarer;
swaps on the right beat towards 1.0.

**Revert:** `htg_enabled = 0`. Commit `3485aa3`.

**Outcome:** still measuring. **Warning:** session `07-29 00:44` was at 190.1 BPM again — it is not
confirmed whether the guard was already active for that session.

---

### 2026-07-29 — beat anticipation for Pulse and Flash

**What:** New `lib/audio/beat_anticipator.dart`. `ant_enabled=1`, `ant_lead_ms=75` for 1.4.0.

**Why:** Only `SwapEffect` ran through `UnifiedBeatChain`, which fires `fireLeadMs`
**before** the predicted beat and thus makes up the ~70–100 ms mic→pixel path. Pulse and
Flash called `beatTrigger()`, which fires **reactively** on `isBeat` — i.e. the entire
latency too late, every beat, the whole session. That is why Basic sat on the beat and the other two behind
it. **Only the timing edge** is shared; every effect keeps its own instance, its own gates and its own
look. Flow is deliberately not wired in — its picture flows freely along the bar grid.

**Flag / key:** `ant_enabled` (Dart default 0 ⇒ the reactive edge passes through unchanged).

**A/B expectation:** Pulse and Flash visually sit on the beat like Basic; swaps on the beat
unchanged.

**Revert:** `ant_enabled = 0`. Commit `fd34c97`.

**Outcome:** still measuring — needs a new build.

---

### 2026-07-29 — tempo source telemetry (`src_nat`, `dart_bpm`)

**What:** Two new columns in `beta_dsp_log` + an **extended trigger**
`beta_dsp_log_append_arrays()`. `AnalyzedAudio` gets `bpmSourceIsNative` and `dartBpm`.

**Why:** The grid sits at the ~190 BPM boundary for entire sessions, and the octave can be botched by **either of the two**
estimators (native resonator or Dart IOI histogram) and in the uploaded telemetry there was
no way to tell them apart. Guessing already cost us one `HalfTempoGuard` enablement once.
Reading: if `dart_bpm` matches `bpm` at ~190, the histogram is botching the octave; if
`dart_bpm` shows ~95 while `bpm` is 190, native is botching it, and `src_nat` tells you how much of the session it
owned.

**Flag / key:** none — purely observational, no part of the DSP reads them.

**Important:** both columns were added to the trigger as well. Any field missing from it gets
**overwritten** instead of appended on every 2-minute flush and becomes misaligned relative to
`bpm`/`t_s` — the fault the 2026-07-26 migration fixed for 27 columns.

**Revert:** not needed. Commit `7f623c3`.

**Outcome:** waiting for the first data.

---

### 2026-07-29 — faster start-up: `bc_warmup_music_anchored=1`

**What:** Enabled for 1.4.0 (the code already exists, it was dark).

**Why:** The fast warm-up started when the app was opened. If the music arrived a few
seconds later, the window had been burned on silence and the first bars were chased. Now the clock starts
on the first non-silent frame.

**A/B expectation:** time to lock below 10.3 s (the 1.4.0 average); worst case below 24 s.

**Revert:** `bc_warmup_music_anchored = 0`.

**Outcome:** still measuring.

---

### 2026-07-28 — watchdog 7000 → 4500 ms

**What:** `se_watchdog_max_hold_ms = 4500` for 1.4.0 (column added the same day).

**Why:** A measured 6 s freeze (`freeze_pct 0.947`, severity HIGH) right after 16 s of silence
and 12 s of lock loss, with `freeze_escapes = 0` — the 7-second threshold missed it by a hair.

**A/B expectation:** `freeze` events/hour → 0.

**Outcome:** session `07-28 20:06` (46 min, the longest) had **0 freezes and 0
swap_drought** — the first such sample. n=1. **Side effect:** it contributed to swaps mid
sustained tone; mitigated by `se_wd_respect_hold` on 2026-07-29.

---

### 2026-07-28 — three bug fixes from 1.4.0 (device parity, saturation, native decay)

**What:** `device_threshold_normalizer.dart` — the invariant "parity may only relieve a gate"
moved to one place (`clarityFloor`/`nativeConfFloor`/`nfAbsMin`); at `nf_abs_min`
it was missing and could **raise** the threshold. `audio_analyzer.dart` — the saturation countermeasure
is time-bounded (`sat_max_hold_ms`, default 4000). Kotlin+Swift — the `nativeTempoConf`
decay removed.

**Why:** (1) A loud session has all percentiles high; the raw trigger would raise the noise threshold
and close the SNR gate. (2) `isSaturating` is **chronic** with a speaker next to the phone, not a
transient state — the phase correction was permanently halved and the grid had nothing to
correct with. (3) The decay was arithmetically powerless: the EMA returns `conf` with weight 0.1 on every
call, ~100× faster than 0.98/s, the equilibrium moves ~0.4 %. Amplifying it would have pushed conf
below the native thresholds 0.45 and 0.30 and the native beats would have gone out.

**Outcome:** Telemetry later showed that (1) and (2) are **mostly inactive** in the
field — `agc_gain` ran 2.0–6.9 (never near the 0.5 threshold), and the trigger nf clamps
to ≤ 0.005 against a measured nf of 0.005–0.064. The fixes are correct nonetheless and the
tests nail the invariants. Commit `540df00`.

---

### 2026-07-28 — 1.4.0 rollback WRITTEN AND NEVER RUN

**What:** `dsp_config_2026_07_28_140_rollback_to_baseline_migration.sql` marked SUPERSEDED.

**Why:** After a field report ("zamuja ali prihiteva" [it lags or it rushes], "ne menja efekta" [it does not
change the effect]) I prepared
a return of all eight levers to 0. Telemetry then showed this would have been a **regression**.
At **equal tempo** (both ~123 BPM; the raw comparison was misleading because faster music was playing
in 1.4.0):

| | 1.3.2 | 1.4.0 |
|---|---|---|
| events on the right beat | 0.937 | **1.013** |
| locked | 0.874 | **0.957** |
| gate_pass | 0.902 | **0.953** |
| swaps per beat | 0.601 | **0.756** |

There is likewise **no within-session decay** — the yield through the session slightly *rises* in both versions.

**Outcome:** the revert dropped, the file kept with the analysis in its header.

---

### 2026-07-27 — 1.4.0: eight phases for degraded conditions, all switched on at once

**What:** A new `dsp_version_config` row for 1.4.0, built by copying 1.3.2 (all
previous settings inherited), plus all eight new flags at 1: `rgm_hyst_enabled`,
`sat_enabled`, `dgi_enabled`, `nsb_enabled`, `vcal_recal_enabled`, `dtn_ext_enabled`,
`native_stale_enabled`, `gs_shared_lead_enabled`. New modules: `degradation_index.dart`,
`regime_hysteresis.dart`, `no_sub_bass.dart`, extensions to `BeatClock`/`BeatDetector`/
`DeviceThresholdNormalizer`/`VenueCalibrator`/`UnifiedBeatChain`/`GridDescriptor`/
`AdaptiveFireLead`, native staleness bit. Wire format 97 → 99 bytes.

**Why:** The 1.3.0 fleet: only 51.6 % of beats clear all gates, OSF single-gate failure 46.6 %,
`ucm` swaps 20–55 % of sessions.

**Why all at once:** the owner explicitly demanded the best setting; each phase is
scoped to a regime the others do not touch. **In retrospect this was a mistake** — when
the complaint came, blame could not be assigned to any individual lever.
Deliberately **not** changed: `native_reblend_conf` stays at 0.30.

**Revert:** every phase has its own switch; the combined row is in the SUPERSEDED migration.

**Outcome:** better than 1.3.2 at equal tempo (table above); the tempo octave is **not** solved.

---

### 2026-07-27 — `se_color_min_gap_frac` 0.85 REVERTED (it made the rhythm worse, not better)

**What:** `se_color_min_gap_frac` for 1.3.2 set back to `null` ⇒ the Dart default of
0.7 applies (`visualizer_effects.dart:387`).

**Why:** The lever was enabled to make the colour swaps more even. Measurement over 7 sessions
shows the opposite. Since room SNR explains ~84 % of the rhythm variance, I compare the **residual** =
measured cadence cv − the cv predicted by room SNR (lower is better):

| version | sessions | SNR | cv measured | cv expected | **residual** | swaps/beat |
|---|---|---|---|---|---|---|
| 1.3.0 | 26 | 10.43 | 0.393 | 0.311 | **+0.082** | 0.647 |
| 1.3.1 | 11 | 5.91 | 0.546 | 0.444 | **+0.102** | 0.548 |
| 1.3.2 | 7 | 6.25 | 0.602 | 0.431 | **+0.172** | 0.503 |

In comparable rooms (SNR ≥ 5.5) the median residual is 1.3.1 ≈ +0.036, 1.3.2 ≈ +0.137;
6 of 7 sessions on 1.3.2 have a positive residual, and the worst are precisely the longest and quietest
(5aba5d44 107 min, +0.179; 1ab74295 +0.190).

**Mechanism:** the `colorSwapAllowed` gate does not **reschedule** a swap, it **discards** it
(FIRE degrades to a brightness pulse). At 0.85 beats the gap sequence opens up into
1–2–1–3 beats instead of an even one, so the variance is larger, not smaller. The lever does exactly
the opposite of its intent.

**Flag / key:** `dsp_version_config.se_color_min_gap_frac` = `null` (1.3.2).

**A/B expectation:** the cadence cv residual falls back towards +0.10 or lower; swaps/beat
returns towards 0.55.

**Revert:** `update dsp_version_config set se_color_min_gap_frac = 0.85 where app_version = '1.3.2';`

**Outcome:** reverted (lever killed).

### 2026-07-27 — version comparison also shows the environment (otherwise we compare rooms, not versions)

**What:** Everywhere the webapp compares versions it now also shows the average room SNR:
a new **SNR (room)** column in the Version telemetry table (both layouts — the Overview rows and the
transposed Versions table), a new **SNR (room)** tile in `VersionCompareHero`, and
a yellow warning above the tiles when the environments of two versions differ enough that the room alone
shifts the expected `cadence cv` by ≥ 0.05. SNR is deliberately **not** coloured green/red — it is not
a score, it is a circumstance.

**Why:** measured on the 1.3.x cohorts (finished sessions, prod):

| version | sessions with SNR | avg. SNR | expected cadence cv |
|---|---|---|---|
| 1.3.0 | 25 | 10.62 | 0.31 |
| 1.3.1 | 11 | 5.91 | 0.44 |
| 1.3.2 | 3 | 4.51 | 0.51 |

1.3.2 was tested in substantially harder rooms than 1.3.0. Since SNR explains ~84 % of the variance
in colour cadence regularity (`CADENCE_SNR_MODEL`), every "1.3.2 is worse than
1.3.0" difference was mostly a measurement of the room, not of the builds. Without this column that was
nowhere to be seen.

**Flag / key:** none — display only. The datum is read via the JSON path
`snr_est:report->audio_input->snr_est` directly in the existing `app_sessions` queries
(the whole `report` is not transferred). The average is **per session**, not per DSP row, so that long sessions do not
dominate.

**A/B expectation:** no A/B — from now on every A/B is readable. When you compare two versions,
look at the SNR first; if the warning lights up, do not trust the deltas on the right as causal.

**Revert:** remove the `"SNR (room)"` column from `VERSION_METRIC_HEADERS` and the
`environmentConfounded` call from `VersionCompareHero.tsx`. The aggregates (`avgSnrEst`) may stay —
they are harmless.

**Outcome:** kept.

### 2026-07-27 — the score is measured relative to the environment, not absolutely

**What:** `webapp/lib/analysis.ts` has a new model `CADENCE_SNR_MODEL` +
`expectedCadenceCv(snr)`. The "Swap cadence regularity" item is now scored by the **difference**
between the measured cv and the one that is achievable at all at the given SNR, not by an absolute threshold.
**Why:** Measurement over 39 finished 1.3.x sessions (27 July): `cv ≈ 0.859 − 0.234·ln(snr_est)`,
**R² = 0.84**. The environment explains 84 % of the spread in picture quality. The score in the on-device report
explains only 28 % (R² 0.28) — a session at SNR 1.4 got 75, a session at SNR 20 got 80.
An absolute threshold therefore mostly measures which room the phone stood in, not how the app works.
The earlier consequence: a quiet room = everything looks broken, and the effect of a configuration change
could not be seen.
**Flag / key:** none — webapp only, no effect on the app.
**A/B expectation:** a configuration change shows up as a shift of the difference (residual),
independently of the venue. Sessions in a quiet room are no longer automatically "bad".
**Revert:** in the cadence item use only the `expected == null` branch (absolute thresholds).
**Outcome:** still measuring. Refit the model when the fleet is larger or when the swap logic
changes substantially: `regr_slope`/`regr_intercept`/`regr_r2` of cv on `ln(snr_est)`.

### 2026-07-26 — the webapp score kept "sticking" at 8.00 (stepped ceiling)

**What:** In `webapp/lib/analysis.ts` the ceiling for a slow first lock was a hard 8.0.
It is now continuous: 30 s → 9.5; 60 s → 8.0; 120 s → 7.0; 240 s → 6.0.
**Why:** The user noticed the score showing exactly 8.00 even though the sum of the items is larger.
It was not a summation bug — the items added up to e.g. 9.6 and then the ceiling cut them
to 8.0. Two problems: (1) at 30.0 s there is no ceiling, at 30.1 s it drops by 1.6 points; (2) a session with 116 s
and a session with 31 s got the same score. That is why it looked "stuck".
Session `1e832de3` (26 July at 23:11, 1.3.2) only locked after **116 s** — that is a real
problem, not a measurement error, and it matches the complaint "problem je največkrat na začetku, ko je
veliko šumov" [the problem is usually at the start, when there is a lot of noise]. After the fix that session scores ~7.1 instead of 8.00.
**Flag / key:** none — webapp only, no effect on the app.
**A/B expectation:** the scores spread out; a slow start shows up as a number, not as a plateau.
**Revert:** put `limit: 8.0` back in `CAP_RULES` and remove `slowLockCeiling`.
**Outcome:** kept.

### 2026-07-26 — colour min-gap 0.7 → 0.85 (the colours do not hold, flickering)
**What:** `se_color_min_gap_frac = 0.85` on 1.3.2. The colour may only swap once at least 0.85 beats
have passed since the last swap. Anything closer degrades into a brightness pulse — the effect still
fires on every beat (the EVERY-BEAT mandate stands).
**Why:** field report — "barva se zamenja in takoj nazaj, ena barva samo za moment" [the colour changes
and immediately goes back, one colour only for a moment].
SwapEffect is a **two-state toggle** (`_showingA ? a : b`), so every redundant swap jumps
straight back to the previous colour. `colorSwapAllowed` has an absolute floor of 250 ms; at 0.7 the
tempo-relative bound at 177 BPM was only 237 ms, i.e. **lower than the absolute one — it did not work at all**.
At 0.85 it is 288 ms, while the real next beat is 339 ms → legitimate swaps pass with 51 ms
of margin, spurious sub-beat ones do not.
**Flag / key:** `se_color_min_gap_frac` (it had no column until today — see the entry below).
**A/B expectation:** `cv` (coefficient of variation of swaps-per-beat) must drop from ~0.53 towards
~0.35; the mean swaps-per-beat may drop slightly; `swaps_total` marginally lower. If the colours
start holding too long or the picture stalls, revert.
**Revert:** `update dsp_version_config set se_color_min_gap_frac = null where app_version = '1.3.2';`
**Outcome:** still measuring — set before the 2026-07-27 test.

### 2026-07-26 — 83 module keys unlocked (including all of `toa_*`)
**What:** `dsp_config_2026_07_26_unlock_module_cfg_keys_migration.sql`. `dsp_version_config` now has
**304 columns** (previously 222); `bootstrap.sql` fixed the same way.
**Why:** the previous unlock covered the 136 keys of the `DspParams` registry. **It did not cover
the keys that modules read directly from the raw cfg map** in their own `applyRemoteConfig()` —
the generator that walks the registry does not see them (the same trap as `clar_icon_*`). There were 83 of those and
all of them were hard-locked: all of `toa_*` (tempo-octave arbiter), `tg_*` (transient guard),
`bdm_*` (drift monitor), all the `bc_bias_*` gains (only `bc_bias_enabled` existed),
`se_unified_chain_enabled`, `se_watchdog_*` and `se_color_min_gap_*`.
**Flag / key:** none. All new columns are NULL → **nothing changes in behaviour.**
**Source of truth:** `grep -rhoE "cfg\['[a-z0-9_]+'\]" lib` minus the existing columns. Repeat that
before you claim again that something is unlocked.
**Note on types:** `telemetry_heavy_enabled` / `telemetry_pause_flush` are read as
`?.toString() != 'false'`, while `telemetry_sample_pct` goes through `int.tryParse` — hence they are
`boolean` / `integer`, not `double precision`. A double column would print as "0" and would never
match the comparison.
**Revert:** `alter table dsp_version_config drop column if exists <name>;`
**Outcome:** applied on production. **Beta still pending.**

### 2026-07-26 — webapp score: "Swap cadence regularity" added
**What:** `webapp/lib/analysis.ts` — the "Visual delivery" budget split: swap rate 1.2 → 0.7,
a new 0.5 for swap **evenness**. The total stays 10.
**Why:** all the recent sessions were showing 9.5–9.65, which says nothing. The reason: every dimension is
a wide plateau — swap rate gets full points anywhere between 20 and 150/min, freeze 0 %,
boredom 0, latency "solo" → full. **No metric was measuring what the user actually sees.**
The new metric measures the `cv` of swaps-per-beat over windows with a locked grid.
**Calibrated on the fleet** (2026-07-26, n=36 1.3.x sessions, ≥30 locked windows): loud sessions
(≥ −30 dBFS) sit at `cv` 0.30–0.31 **in all versions**, quiet ones at 0.53–0.64. The old score did not separate those two
groups. Thresholds: cv ≤0.30 → 0.5 pt; 0.45 → 0.3; 0.65 → 0.1; ≥0.90 → 0.
**Side finding:** the 1.3.0 versus 1.3.1 difference in this metric was **illusory** — 23 of 24
1.3.0 sessions were loud, 7 of 11 1.3.1 sessions quiet. The culprit is **a quiet sound field, not the version.**
**Revert:** git revert the change in `webapp/lib/analysis.ts`.
**Outcome:** `npx tsc --noEmit` clean.

### 2026-07-26 — the planned `aa_native_gate_clarity` 0.45 → 0.30 lever dropped
**What:** the next planned lever **will not** be pulled.
**Why:** measured on session `7e4afe9b` — per-window `clarity` runs 0.80–0.85 throughout the session
(only the first two windows at 0.35 and 0.54), i.e. far above the 0.45 threshold. Lowering the threshold would do
nothing. The lever was proposed on an assumption, not on a measurement.
**Outcome:** dropped. This could only be checked since `clarity` is logged per window.

### 2026-07-26 — the last 76 registry parameters unlocked
**What:** `dsp_config_2026_07_26_unlock_remaining_registry_migration.sql` run on production.
`dsp_version_config` now has 222 columns (previously 146) and matches `bootstrap.sql`.
**Why:** a registry key without a column is **hard-locked** in the field to the Dart default —
you can only change it with a new app release. There were 76 of those, including the whole `native_*` group,
`pd_*` (pulse detection), `ag_*` (auto gain) and `ps_*` (phase predictor). Verified:
**all 136 registry keys now have a column, nothing is hard-locked any more.**
**Flag / key:** none. All columns are NULL, and `applyMap()` only honours numeric values,
so a NULL column is the same as a non-existent one — **nothing changes in behaviour.**
**Revert:** the columns are empty; to restore the schema `alter table ... drop column`, but there is no reason.
**Outcome:** applied. The column comments from the migration were not carried over (documentation only —
the content is in the migration file). **Beta still pending.**

### 2026-07-26 — `beta_dsp_log_append_arrays` trigger fixed (27 fields were being overwritten)
**What:** the trigger handled only 31 of the 58 fields of the `beta_dsp_log` table. The remaining 27 were
**overwritten** by a plain UPDATE with the last 2-minute chunk instead of appended. After the first flush they
contained only the tail of the session and were misaligned relative to `bpm`/`rms`/`swap_count`.
**Why:** every time-series analysis of the `unnest(bpm, gate_pass_pct)` kind across a session with several flushes was
silently wrong — including the previously quoted "a2v 19 ms" value. When you add a new array column, you
must write it into the trigger too, otherwise it is not appended.
**Missing were:** `a2v_lat_avg_ms`, `a2v_lat_max_ms`, `a2v_lat_samples`, `bass_ratio_avg`,
`battery_pct`, `beat_state`, `clarity`, `effect_rec`, `fade_pct`, `force_swaps`, `frame_drop_pct`,
`frame_p95_ms`, `gate_knee_margin_avg`, `gate_mask_avg`, `gate_nf_avg`, `gate_pass_pct`,
`gate_snr_avg`, `hpr`, `latency_ms`, `music_conf`, `novelty`, `onset_density`, `presence_avg`,
`rms_range`, `tg_rejects`, `thermal`, `transitions`.
**Flag / key:** none — a schema fix, the app does not change.
**Revert:** `supabase/dsp_telemetry_2026_07_26_append_trigger_all_columns.sql` (the previous
definition is in git history).
**Outcome:** applied on production, verified with a test insert (three consecutive flushes — float8,
text, smallint and integer arrays are appended correctly). Also verified that no field is
missing now. **Old rows stay truncated — that data cannot be recovered.**
Mirrored into `supabase/bootstrap.sql`. **The beta database is still pending.**

### 2026-07-26 — logging `clarity` per window
**What:** a new column `beta_dsp_log.clarity` (`double precision[]`, added to production) and
the `ClarityEstimator` average per 2-second window in `beta_telemetry_service.dart` +
`supabase_service.dart`. `rms_db` was added to the same flush too.
**Why:** `clarity` (loud × tempo-reliable, 0..1) is the input to the native PLL beat gate: below
`aa_native_gate_clarity` (Dart floor 0.45) the pipeline HOLDS instead of swapping. That gate is **on** by
default in Dart (`_nativeGateEnabled = true`) and no configuration column turns it
off — so it is live. Without `clarity` in the log we cannot separate two cases: a genuinely
beatless passage, and a gate that is choking swaps on quiet but perfectly danceable music. Both read
as "the visual is stalling".
**Flag / key:** none — just an extra field, no behaviour change. Older app versions
simply do not write it.
**Revert:** `alter table public.beta_dsp_log drop column if exists clarity;`
**Outcome:** `flutter analyze --no-pub` no issues, `flutter test test/audio` 339/339 green.
A new build is needed for the devices to start writing the field. **This is a prerequisite for the next lever:**
if the visual is still static after turning `htg` off, we lower `aa_native_gate_clarity` 0.45 → 0.30.

### 2026-07-26 — `half_tempo_guard` turned off (the cause of "the visual stalls" found)
**What:** `htg_enabled = 0` for 1.3.1 and 1.3.2 in production. In the code
`half_tempo_guard.dart` default `_enabled` `true` → `false`.
**Why:** the comment on lines 40–42 explicitly said *"A/B TEST 2026-07-18: ON for on-device
testing. BEFORE STORE SHIP either revert to false OR set htg_enabled=0.0"* — and that never
happened. The `htg_enabled` column was NULL, so the Dart default `true` applied, and therefore
the module **was running in production**. It halves the tempo of every grid above 160 BPM whenever the onset support
looks asymmetric. With quieter or more distant sound the weak off-beat onsets fall below
`htg_onset_min = 0.5`, the parity becomes falsely asymmetric and the module halves a **correct** grid.
With loud sound the off-beat onsets survive, so the fault does not show — exactly what the user
described.
**Evidence:** session `88adf487` — 414 of 561 windows (74 %) at 77–91 BPM with `locked` 0.80–1.00, which is
a halved 154–182 BPM; `findings` shows oscillation 79.8 ↔ 130–180 throughout the session. Swap density
there 1.26–1.81 per 2 s against 2.89 at 179.7 BPM. The telemetry looked healthy because the grid *was*
stable — just on the wrong octave.
**Flag / key:** `htg_enabled`.
**A/B expectation:** the share of windows below 100 BPM should fall sharply; swap density per 2 s should, at
equal loudness, approach the values from the windows at 180 BPM (~2.9); `good_ratio` should rise from 0.428.
Control metric that must NOT get worse: the `locked` share (currently ~0.95) and the number of watchdog
fires.
**Revert:** `update dsp_version_config set htg_enabled = null where app_version in ('1.3.1','1.3.2');`
(returns to the Dart default, which is now `false`) — for an actual return of the old behaviour
`set htg_enabled = 1`.
**Outcome:** `half_tempo_guard_test.dart` tests 11/11 green (the tests switch the module on themselves, so
the default change does not affect them). The configuration applies immediately to devices on 1.3.1 as well —
**no new build is needed to check it.**

### 2026-07-26 — 1.3.2 as the new baseline
**What:** `pubspec.yaml` 1.3.1+27 → 1.3.2+28. A `dsp_version_config` row created in production
for 1.3.2 = all 20 keys from 1.3.1 **plus** six restored from 1.3.0 (`bc_bias_enabled=1`,
`ugoff_enabled=1`, `se_ucm_pulse_only=1`, `se_weak_grace_beats=3`, `se_lead_target_early_ms=75`,
`se_color_fold_min_ms=0`). 26 keys in total.
**Why:** the 1.3.1 row was created empty and lost six tuned values from 1.3.0 —
including all the `se_*` that drive the effect swaps. Instead of patching the live 1.3.1 (which is running as the
A arm of the low-SNR measurement) we start clean on 1.3.2.
**Flag / key:** the row itself; nothing new is enabled — no `*_enabled` flag
except the two that were already live in 1.3.0.
**Expectation:** the effect swaps should return to the 1.3.0 behaviour. Metric: swap density per
2 s at comparable loudness, and the visual impression (it must no longer "stall").
**Revert:** `delete from dsp_version_config where app_version = '1.3.2';` — but then the devices
fall back to the Dart defaults, so prefer setting individual keys to NULL.
**Outcome:** row created and verified. Waiting for the 1.3.2 build.

### 2026-07-26 — microphone meter calibration
**What:** `_SignalMeter` thresholds `_floor 0.020 / _strong 0.05` → `_floor 0.009 / _mid 0.0127 /
_strong 0.018`, with a until-now unreachable 2-bar level added. `soundQuality()` defaults
`rmsLow/rmsHigh` 0.04/0.09 → 0.009/0.018.
**Why:** the old thresholds mirrored a noise gate that no longer exists (the native silence threshold in 1.3.1 is
0.002, i.e. 10× lower). Measured over 54 302 windows: **11.6 % of all windows drew zero colour
bars while the grid was locked 86.5 % of the time**. The user reported that tapping the screen showed
no colour bar at all.
**Flag / key:** none — a change of Dart defaults.
**Expectation:** the meter should agree with the telemetry; a session with a mean rms of 0.0139 (lock 95 %) must
no longer read "bad".
**Revert:** git revert the files `sound_quality.dart` + `visualizer_screen.dart`.
**Outcome:** `flutter analyze` clean, tests 12/12 green. Not yet verified on a device.

### 2026-07-26 — sound quality icon unlocked
**What:** columns `clar_icon_enabled`, `clar_icon_good`, `clar_icon_bad` added (all NULL).
**Why:** the keys are read outside the `DspParams` registry, so the generated migration did not cover them and
the icon could not be enabled — hard-locked.
**Flag / key:** `clar_icon_enabled` (`>= 0.5` = on).
**Expectation:** no behaviour change — an unlock only.
**Revert:** `update dsp_version_config set clar_icon_enabled = null where app_version = '<v>';`
**Outcome:** run on **prod**. **Beta still pending.**

### 2026-07-26 — unlock of the rest of the registry (76 columns)
**What:** `dsp_config_2026_07_26_unlock_remaining_registry_migration.sql`.
**Why:** all registry keys without a column were hard-locked in the field to the Dart default.
**Outcome:** **not run on prod or beta yet.** Prod has 146 columns, `bootstrap.sql` ~222.

### 2026-07-25 — loudness adaptivity
**What:** `dsp_config_2026_07_25_loudness_adaptivity_migration.sql`.
**Outcome:** the columns exist, the values are not set.

### 2026-07-24 — low SNR / distance, B arm for 1.3.1
**What:** migrations `dsp_config_2026_07_24_adaptive_osf_floor_distance` and
`dsp_config_2026_07_24_lowsnr_distance_barm`. Set in production for 1.3.1:
`native_osf_beat_thresh=0.55`, `native_adaptive_osf_floor=0.28`, `native_adaptive_osf_ios=1`,
`aa_ng_knee=0.6`, `native_silence_rms=0.002`.
**Why:** the app works with the microphone up close, but falls over on a cold start at ~2 m.
**Outcome:** live, still measuring.

### 2026-07-24 — the 1.3.1 row created WITHOUT the inherited settings from 1.3.0
**What:** a new `dsp_version_config` row for 1.3.1. Six values that were live and tuned
in 1.3.0 were not carried over: `bc_bias_enabled=1`, `ugoff_enabled=1`, `se_ucm_pulse_only=1`,
`se_weak_grace_beats=3`, `se_lead_target_early_ms=75`, `se_color_fold_min_ms=0`.
**Why:** unintentional — the row was created empty.
**Expectation:** the `se_*` are effect-swap parameters, `bc_bias`/`ugoff` grid alignment ones. This is
the most likely explanation for the report "v neki verziji je delalo dobro, zdaj je pomešano"
[in some version it worked well, now it is scrambled].
**Revert:** copy all six values from the 1.3.0 row into the 1.3.1 row.
**Outcome:** **open regression, not yet resolved.**

### 2026-07-20 — ambiguous switch, B arm
**What:** `dsp_config_2026_07_20_ambiguous_switch_barm_migration.sql`.
**Outcome:** the columns exist, not set.

### 2026-07-18 — beat fidelity
**What:** `dsp_config_2026_07_18_beat_fidelity_migration.sql`.
**Outcome:** the columns exist, not set.

### undated — migrations with no record
`dsp_config_bc_bias_enable_130`, `dsp_config_ugoff_enable`,
`dsp_config_superflux_isolation_barm`, `dsp_config_unclear_beat_calm`,
`dsp_config_weak_grace_beats`. The files exist, the motivation was never written down anywhere.
The first two were run (visible as `bc_bias_enabled=1` / `ugoff_enabled=1` on 1.3.0).

---

## Open findings

### Half tempo — the visual "stalls"
Session `88adf487-3efd-417b-a1c4-240091b1a734` (−37.1 dB, 19 min): **414 of 561 windows (74 %) sit at
77–91 BPM with `locked` 0.80–1.00** — the system is *confidently* locked to half tempo. Swap
density there is 1.26–1.81 per 2 s, versus 2.89 at 179.7 BPM. A halved effect cadence reads to the eye as
"static".

Why the telemetry lied: lock ~95 %, no freezes, no forced swaps, a2v 19 ms,
`swaps_total/total_beats` ≈ 1. Every headline metric is healthy because the grid **is** stable — just on the
wrong octave.

Killed hypotheses (do not repeat): `break_pct` on a quiet input (break *rises* with loudness);
long dead passages (the longest run without a swap is 6 s).

Warning: `HalfTempoGuard` exists, but it folds the tempo **downwards** (`_minBpm = 160`) — that is the opposite
direction from this fault. Ground truth about the track's actual tempo is needed before intervening.

### 14 paths to a colour swap
`onColorSwap()` is called from **14 different places** in `visualizer_effects.dart` (SwapEffect commit
paths, PulseEffect on a wave, FlowEffect on a beat, FlashEffect on a toggle). `swap_count` is therefore
a counter of "visual delivery events", **not** a guaranteed colour change.

---

## 1.3.0 — 2026-07-16 (`d1260fc`)
time-sync, swap-quality, tempo-floor-guard, config-v2, sound-quality.

## 1.2.6+23 — 2026-07-11 (`679ac55`)
Groove rework, telemetry pipeline, repository cleanup.

## 1.1.4+14 — 2026-06-01 (`6de3d2e`)
Baseline snapshot before the groove rework.

## 1.1.3+13 — 2026-05-31 (`edca4b7`)
Off-beat swap discipline.

## 1.1.1+11 — 2026-05-25 (`8832281`)
Effect swap discipline rework.

## 1.0.9 — 2026-05-22 (`95772b0`)
Low-confidence floor for ambient / jazz / acoustic conditions.

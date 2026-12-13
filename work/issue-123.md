# issue-123 — ShowClock: one beat for Basic, Pulse and Flash (phase 1B, steps 1-3)

Status: steps 1-3 in main (1.0.0+158), `shc_enabled` in A/B on row 27. Step 4 (telemetry tags,
shared fire lead, group SyncTick) on `claude/project-thread-t1jyef`, not built. Step 5 (delete
EffectBeatGrid) waits until the owner confirms `shc_enabled` on the phone.

## Symptom (field, build 156, iPhone 12, in-session A/B of issue-117)
The private flywheel copy (`EffectBeatGrid`, `egb_enabled`) fixed Pulse/Flash's uneven rhythm —
Pulse bad windows 91 % -> 27 %, Flash uneven 90 % -> 8 % — but off-the-beat rose: Pulse 3.5 % ->
12.7 % (c850bb1e), Flash 30 % -> 79 % (acdf315c). In acdf315c's B arm (134 BPM, half beat 224 ms)
Flash `hoffr50` is spread flat from -221 to +248 ms: the copy has the period but not the phase.

## Root cause (code)
`EffectBeatGrid` (lib/audio/effect_beat_grid.dart) phases its BarCadence from the last native
tick or the published grid phase. Basic's chain has more: four onset phase trackers, the
PhaseSourceSelector, the anti-phase test and PhaseResolver (which side of the beat), kick
steering, and a fire lead (`_appliedFireLeadMs`, ~70-90 ms). The copy has none of that and fires
with lead 0, so the hearing probe sees its events ~lead late on top of the phase spread.

## Design (technical-architect, followed)
One `ShowClock` (lib/audio/show_clock.dart, pure Dart, injected `nowMs`) owns Basic's chain:
BarCadence (symmetry guard on), AntiphaseGuard, the four OnsetPhaseTrackers, PhaseSourceSelector,
PhaseResolver, KickEdge and the in-scope / coast / searching bookkeeping.

1. **Step 1 (no flag):** the chain moves into ShowClock verbatim; SwapEffect delegates
   (`tickBasic` at the same call site with the same inputs; colour snaps, stride setters and
   telemetry stay in SwapEffect). Proof: `test/features/visualizer/swap_log_golden_test.dart`
   hashes every swap / pulse / block / BarCadence beat / bar event on the 10 native goldens and a
   scripted clock walk (3 configs) — recorded before the move (commit bb8b12b), identical after;
   a 1e-9 phase perturbation fails it. `make eval-compare` total identical.
2. **Step 2:** one instance in `visualizer_screen.dart`, injected as `SwapEffect(clock:)`;
   default is a private instance (eval/replay unchanged). Flag `shc_enabled`.
3. **Step 3:** with `shc_enabled` (and `mc_enabled`) the conductor reads ShowClock (precedence
   over `egb_enabled`). While the effect on screen is not Basic the conductor ticks it standalone
   (`tickStandalone`: Basic's in-scope rule, no colour snaps, silence from the conductor's noise
   gate). Pulse / Flash fire on its edge, which is already `leadMs` before the beat, and report
   that lead to the hearing probe (`emitVisualEvent(path, frame.leadMs)`).

## Evidence
**Step 1 — bit-identical.** `swap_log_golden_test`: 34 logs (10 native goldens x 3 configs +
scripted walk x 4) hash-equal to the pre-move recording; a 1e-9 phase perturbation fails it.
`eval-compare` 26d6ea8 vs origin/main (3369bda): total 65.35 -> 65.35, 0 track deltas, and all
156 `events.run*.jsonl` (78 tracks x 2 runs) byte-identical.

**Step 2.** Shared clock with `shc_enabled` 0 and 1 gives the same scripted-walk log as a private
clock (swap_log_golden_test).

**Step 3 — offline replay** (six Android phone field traces in `eval/field/traces`, ~3.3 h, row
24 config + `egb_enabled` 1; analyzer -> noise gate -> conductor -> effect -> EffectEventProbe;
per 10 s window: off-beat = |median regular-onset offset| > 70 ms (>= 3 measured), uneven = gap
cv > 0.2 (>= 4 events)). Scratch harness, not committed.

| | off-beat windows | uneven windows | hoffr50 p50 (per trace) |
|---|---|---|---|
| Basic (reference) | 31.3 % | 11.4 % | -7 … +22 ms |
| Pulse egb -> shc | 40.3 % -> 30.2 % | 5.1 % -> 6.1 % | 0 … +20 -> -9 … +10 ms |
| Flash egb -> shc | 39.0 % -> 28.4 % | 8.2 % -> 9.7 % | 0 … +20 -> -10 … +10 ms |

Off-beat drops on every trace (Pulse 6/6, Flash 6/6) to Basic's level; uneven rises 1-1.5 points
and stays under Basic's. Event counts 21673 -> 21600 Pulse (replay of commit 1f42ba0, before the
fallback below). iPhone traces: none, UNVERIFIED there. The
replay's off-beat rule approximates the webapp's; compare arms, not absolute levels.

Unit tests: test/audio/show_clock_test.dart (double tick, clock jump back, Basic -> standalone ->
Basic same beat instants, onsets on the "and": ShowClock median 30 ms or less from the kick where
EffectBeatGrid is > 200 ms off, lead timing, static lead clamps, Basic's scope, NaN / negative,
missing keys, re-anchor after a gap, fast start publishes); musical_conductor_test (flag
precedence, Basic on screen never ticks it, beats keep coming outside the clock scope with the
flag on and off, egb on and off, drop waits for the clock beat); swap_log_golden_test (SwapEffect
recreated on a used clock reports no stale coast_end / antiphase_flip / pr_flip);
effect_visual_event_test (frame.leadMs reported by Pulse, Pulse sharp / adapt, Flash, stride, fade).

## Deviations from the design (each with its reason)
- The standalone tick runs inside `MusicalConductor.update(tickClock: true)` instead of just
  before it: silence comes from the conductor's noise gate, which is updated inside update().
  The screen passes `tickClock: _currentEffect is! SwapEffect`.
- Same-`nowMs` idempotence: `tickStandalone` is a no-op after any tick at that `nowMs`;
  `tickBasic` keeps its legacy behaviour for a repeated timestamp (bit-identity; Basic is the only
  driver while it is on screen). A clock jump back > 1 s resets in both.
- ShowClock is preferred, never worse than before: it gives the edges only while it leads (in
  scope or coasting). Between the conductor's 0.30 and Basic's `cm_min_conf` 0.5 it gives none,
  so the previous source carries on (EffectBeatGrid with `egb_enabled`, else the native tick),
  and CONFIDENT PULSE is the conductor's own gate as before. (Commit 1f42ba0 read such frames as
  NO PULSE instead, which with live `fe_no_pulse_off` = 1 turned Flash off where egb still
  flashes; QA follow-up.) EffectBeatGrid is fed every frame it is on, so it is warm.
- Basic's fast start ticks the clock through `tickFastStart` (published like any tick), so a
  switch to Pulse mid fast start sees no stale beat; Basic's log unchanged (cold-start arm of
  swap_log_golden_test recorded on 1f42ba0, identical after).
- A SwapEffect recreated on the shared clock (memory-pressure eviction) seeds its telemetry
  counters from the clock.
- `bl_symmetry_guard` / `bl_stride_cap` keep SwapEffect's "missing = ON" rule (bit-identity), not
  "missing keeps state".
- Coast telemetry events stay in SwapEffect; the clock reports `coastStarted` / `coastedMs` /
  `coastExpiredMs` for them.
- Standalone lead = static parts only (`ponytail: ASSUMED` in `ShowClock.staticLeadMs`; upgrade:
  move AdaptiveFireLead into ShowClock).

## Risks
- Bar position anchors on the published phase (EffectBeatGrid's rule): with the PLL on the "and"
  the downbeat accent may land one beat off. Pulse / Flash stride only.
- Source switch: when the clock stops leading, EffectBeatGrid takes over on its own phase (0 ms
  lead vs the clock's ~70); a beat edge can come ~70 ms after the clock's last one once at the
  hand-over. Fed every frame, so no cold start.
- Standalone lead lacks the closed loop: on a phone whose adaptive lead runs ~85-90 ms the
  standalone edge sits ~15-20 ms later than Basic's (`se_fire_lead_ms` 70 live).

## Keys
| key | default | range | meaning |
|---|---|---|---|
| `shc_enabled` | 0 | `>= 0.5` on | Pulse / Flash beat from ShowClock (needs `mc_enabled`) |

ShowClock also reads, with the same clamps as their owners, `bl_*` (BarCadence), `bc_antiphase*`,
`bl_pr*`, `bl_phase_live*`, `bl_onset_*`, `bl_op_warm`, `bl_kick_*`, and for the standalone scope
and lead `cm_drifting`, `cm_min_conf`, `se_fire_lead_ms`, `bl_soft_attack_lead_ms`,
`se_lat_cal_enabled`, `se_lat_cal_max_ms`, `afl_min_lead_ms`. No migration (dsp_config JSONB).
Live config NOT written.

## A/B expectation (shc_enabled B arm vs egb_enabled A arm, Pulse / Flash sessions)
- Off the beat (`|hoffr50| > 70 ms` windows) back toward Basic's level (Pulse 12.7 % -> ~4 %,
  Flash 79 % -> well under 30 %).
- Uneven rhythm stays low (Pulse ~27 %, Flash ~8 %) — same flywheel period.
- NO PULSE share unchanged (the conductor's own gate); in the 0.30-0.5 confidence band the
  edges come from EffectBeatGrid as in A.
- Basic unchanged (swap logs identical with the flag 0 and 1 while Basic is on screen).

## Revert
`shc_enabled` = 0 (config). Code: `git revert` of the issue-123 commits.

## Step 4 (owner plan phase 1B, 2026-12-13)
- **Telemetry:** `remote_cfg` carries `egb` (`egb_enabled`), `shc` (`shc_enabled`), `shcl`
  (`shc_lead_auto`). The modules parse their own keys, so `n` could not show them.
- **Shared fire lead:** `AdaptiveFireLead` lives in ShowClock (`adaptiveLead`); SwapEffect feeds
  and reads that object exactly as its own (swap_log_golden_test unchanged). The clock applies the
  loop's keys with SwapEffect's clamps. Dark `shc_lead_auto`: the standalone tick samples goff
  (Basic's rule: gated-onset edge or OnsetPeakGoff) into the same loop and fires with
  `standaloneLeadMs` = adaptive lead (`se_lead_auto_enabled`) + soft attack + calibration, bounded
  [`afl_min_lead_ms`, 120]. Not in it: Basic's quiet boost (`afl_quiet_boost`, 0 live) and the
  group shared lead. A SwapEffect created on the clock resets the loop unless `shc_lead_auto`
  (legacy: a new SwapEffect, e.g. after a memory eviction, started from `se_fire_lead_ms`).
  Session reset clears it (screen). Tests: show_clock_test group "shared closed-loop lead".
- **Group SyncTick (technical-architect design, followed):** host with `shc_enabled`,
  `mc_enabled`, a non-Basic effect and a fresh clock tick sends the clock's beat: beatPhase /
  flywheelPhase = 1 - msToNext/beat, msToNextBeat to the next HEARD beat (`ShowClock.syncFields`,
  audio-to-wall base by the tick's delta), isBeat = the clock's edge, downbeat = its count, flags
  bit 0x10 (`kShowClockBeatFlag`, written by the pure `writeShowClockBeat`); a clock beat forces
  that frame's send. bpm stays the
  analyzer's (it steers the shared swap grid). A client with `shc_enabled` and the bit set fires
  on the host's isBeat (`MusicalConductor.update(hostBeats: true)`, lead 0, own clock idle); a
  drop waits for the host's next beat, as on the host.
  Without the bit (old host, Basic host, shc off, clock not leading) everything is as before.
  Tests: musical_conductor_test (hostBeats, syncFields edge/bases/stale, closed loop host ->
  client with 0 % and 10 % loss: client edges = delivered host edges, none extra),
  grid_descriptor_test (bit collides with nothing). Not tested: the screen payload builder itself
  (no widget harness); Basic hosts are excluded by the gate.
- **Basic parity:** swap_log_golden_test's 34 decision-log hashes are identical on this branch
  and origin/main. The stored hashes were recorded on Windows; on Linux (CI, cloud) libm gives
  other last bits on click120_ph0-5 (same line counts), so the test failed on main there too. Linux
  now has its own recording (`swap_log_golden.expected.linux.json`), made with origin/main
  f7ef39f's lib/ and passing on this branch. Corpus `make eval` not run: required before
  `shc_lead_auto` is enabled.
- **Known risk for the group test (QA):** a client's frame bpm is the analyzer's (byte 44), the
  host's is the clock's, and Flash counts beats locally for its stride, so a lost beat packet can
  shift the client's every-2nd-beat parity until the next downbeat. Check in the 2-phone test.
- **Unverified:** no phone has run any of step 4. Group test is the owner's phase 3.
  A client is one packet flight behind the host (no lead compensation). `_acousticLag`
  (issue-106, off) would see the clock's beat as its reference.


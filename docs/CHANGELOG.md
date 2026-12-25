# Changelog

What we changed, when and why. **Every behaviour change gets an entry — even if it is only
a value change in `dsp_version_config`.** The current configuration state is in
[DSP_CONFIG.md](DSP_CONFIG.md).

Entry format:

```
### 2026-12-25 — a slow song heard at double tempo no longer changes on every beat
**What:** when the beat model surely names half of the shown tempo (60-100 BPM), the fast pace does not begin, or its request ends at once, for a minute; a pace already running keeps its hold (`fe_steady_hold_bars`).
**Why:** synth_song_23 (70 BPM, shown as 140 for the whole song) changed twice per real beat from 37 s on, also in the break: 66.4 on main, 41.7 on 192.
**Flag / key:** none of its own (owner: no new keys); part of `fe_fast_pace`.
**A/B expectation:** corpus 75.26 → 75.55, synth_song_23 41.7 → 64.7, no other track moves by more than 0.2; 19 phone shows: 2 % fewer changes, stops of 4 s and more 72 → 73 (498 → 500 s), still at most 3 a second.
**Revert:** revert the commit; `fe_fast_pace=0` turns the whole fast pace off.
**Outcome:** computer only; in no build yet (192 is without it).

### 2026-12-25 — brightness always follows the music; a Flash guest is told that its host is gone
**What:** the setting "Brightness follows the music" is gone, also for a phone where it was saved as off; a Flash guest without its host sees the same words as in the other effects ("Host disconnected", Reconnect, Exit), slowly faded in on pure black, gone when the host is back.
**Why:** owner, 2026-12-25: one setting less; the guest's black screen gave no hint why the light stopped.
**Flag / key:** none, on the owner's word.
**A/B expectation:** n/a.
**Revert:** revert the commit.
**Outcome:** in 1.0.0+192 (f033caf, second build of that number, see work/issue-177.md); no phone proof yet.

### 2026-12-25 — `dsp_config` row 59: songs of 150-165 BPM start at full tempo
**What:** live row 59 = row 58 with `smc_start_fold_bpm` 165 (was 150), builds 191 and later; the bundled config follows it.
**Why:** a show never starts above this tempo, half is taken; right fast songs start at 158-162 BPM, wrong doubles at 171-200 (12 phone shows of 191).
**Flag / key:** `smc_start_fold_bpm`, on the owner's yes (2026-12-25).
**A/B expectation:** corpus 74.31 → 74.33 on 191/192, 75.23 → 75.26 on tonight's code, one track moves (synth_song_2 +1.7); one phone show of 14 has the right tempo in its first two minutes, the others stay.
**Revert:** `active=false` on row 59, row 58 (still active) takes over; not `cfg_write.sh rollback`.
**Outcome:** live since 2026-12-25 04:52Z, no phone proof yet.

### 2026-12-25 — a Flash guest without its host goes dark
**What:** the light of a guest goes off 5 s after the last word of the host, and at once when the host pauses or ends the show; a host that is leaving sends no more beats after "paused".
**Why:** the guest's light changes only on the host's packets, so it stayed on until the host came back or the guest left.
**Flag / key:** none, on the owner's word. The black screen of Flash is unchanged (its words came later the same day).
**A/B expectation:** n/a, tests only.
**Revert:** revert the commit.
**Outcome:** computer only; in 1.0.0+192 (f033caf).

### 2026-12-25 — no standstill in quiet music, calm watchdog, better first tempo (issue-177)
**What:** (1) a noise under a second no longer starts the 120 s of quiet that end a show again; (2) unbroken sound with the music's own low end, well above the room, is not "music over"; (3) where the beat model hears no beat the light breathes and the colour watchdog waits (Flash keeps it); (4) a start on weak readings takes over the first sure tempo at once; (5) show log: `dl`, `held:lost`, `tw`, `tx` for Flash.
**Why:** on 12 phone shows of build 191 the lights stood for 31 s in an outro, two shows ended 90 and 162 s late, and four corpus tracks were worse than 188.
**Flag / key:** none new, on the owner's word. (2) and (3) are under `sst_quiet_enabled`, the watchdog part of (3) under `se_wd_respect_hold`; (1) and (4) have no way back but the code. `se_wd_respect_hold=0` also gives up the older guard for held notes.
**A/B expectation:** corpus 74.31 → 75.23, no track down; 14 phone shows: neither colour nor light moving for 4 s and more 40 → 3 times (before: measured after (2)), changes without a reason 82 → 22.
**Revert:** revert 0422aee4 (1), 8b548d99 (2), db45df2c (3), 26661818 (4, 5) and the review fixes after them, newest first.
**Outcome:** computer only; in 1.0.0+192 (f033caf).

### 2026-12-23 — 1.0.0+190: the new engine is on, for this build and later (issue-178)
**What:** `smc_enabled`, `scg_enabled` and `ube_enabled` are 1 in the bundled config and in a new `dsp_config` row with `min_app_version = '1.0.0.190'`; the app now compares its build number too; settings saved by another build are not used at the start; the iOS workflow checks that the beat model and the bundled config are in the `.ipa`. The iPhone microphone fix (issue-176) is in the build, its flag stays 0.
**Why:** the owner wants the new engine on a phone; builds up to 189 have other code behind two of the switches and must not get them.
**Flag / key:** `smc_enabled` 0 → 1, `scg_enabled` 0 → 1, `ube_enabled` 0 → 1, build 190+ only.
**A/B expectation:** as measured in issue-175 and issue-177; the eval rule "no track more than 2 points down" is not met, the owner decided to try it on the phone.
**Revert:** `update dsp_config set active=false where min_app_version='1.0.0.190';` (190 then runs on row 53, the engine of 188).
**Outcome:** waits for the first show on the phone.

### 2026-12-23 — one director: calm without a beat, wide brightness (issue-177)
**What:** with the flags on, colours and torch stand while no beat is heard and only the brightness breathes; a doubtful beat changes every four beats; no forced change without a beat; painted brightness on six fixed steps from 0.24 to 1.00, no step over 0.08 in 100 ms. `UnifiedMusicalState` leads nothing while the shared state is on.
**Why:** in speech the show changed about 58 times a minute; on 188 the watchdog fired in quiet parts and the drop light jumped.
**Flag / key:** `scg_enabled` (0), `ube_enabled` (0).
**A/B expectation:** changes in recorded speech 58 → 6 a minute; brightness jumps on four phone shows → 0; hits on the beat unchanged.
**Revert:** `scg_enabled=0`, `ube_enabled=0`.
**Outcome:** computer only; waits for the owner's review.

### 2026-12-23 — beat model renamed to BeatML (issue-174)
**What:** `BeatThisLive` / `btl_*` are `BeatML` / `bml_*` in code, config and telemetry; old config names still work.
**Why:** one name of our own for the model.
**Flag / key:** none new.
**A/B expectation:** none, no behaviour change (bench and eval output identical before and after).
**Revert:** revert the commit.
**Outcome:** n/a.

### 2026-12-23 — one clock for all four effects, held start (issue-175)
**What:** with the flag on, Basic, Pulse, Flow and Flash count the beats of `SingleMasterClock`; what it may believe is decided in `MasterClockFeed`. The first colour breathes until two beats agree; the settings saved on the phone apply before the network answers. At least 360 ms between flashes. A held tempo is left only after 4 s, also after doubt; Pulse makes a slow ring where there is sound but no beat.
**Why:** two clocks ran side by side and the start was uneven for 3.5 s; on 188 the tempo flapped 3:2, 4:3 and 2:1 and Pulse stood still for 8 s in a fade-out.
**Flag / key:** `smc_enabled` (0); tuning `smc_slew`, `smc_r_phase`, `smc_r_tempo`, `smc_kicks`, `smc_r_kick`.
**A/B expectation:** changes within 50 ms of the beat 70-74 → 91-92 % on 78 recordings; no worse on phones without the model.
**Revert:** `smc_enabled=0`.
**Outcome:** computer only; waits for the owner's review.

### 2026-12-23 — bundled config back to the live row (issue-174)
**What:** `assets/dsp_config_default.json` is `dsp_config` row 53; the beat model's MIT licence is shown in the app.
**Why:** 189 was stopped, so its three switches are not live; the licence was missing.
**Flag / key:** `fe_start_calm_s`, `fe_gap_keep_tempo`, `btl_hold_dwell_ms` no longer bundled (default off).
**A/B expectation:** n/a.
**Revert:** revert the commit.
**Outcome:** n/a.

### 2026-12-23 — 189: calm start, tempo kept over a dropout, long-held tempo held
**What:** merged issue-170..173; the bundled config is `dsp_config` row 53 plus `fe_start_calm_s=8`, `fe_gap_keep_tempo=1`, `btl_hold_dwell_ms=4000`; build number 189.
**Why:** the first seconds of a show were chaotic on 188; each switch has the critic's approval for a phone try.
**Flag / key:** the three above; `fe_steady_tempo_guard` stays off.
**A/B expectation:** not measured on a phone yet.
**Revert:** revert the commit; set the three keys to 0 live.
**Outcome:** pending the first 189 show.

### 2026-12-23 — 188: bundled config follows row 51, model preload on
**What:** `assets/dsp_config_default.json` follows `dsp_config` row 52 (five faster-pace keys, `shc_lead_auto=0`) plus `native_btl_preload`; build number 188.
**Why:** the bundled copy must be the combination that was checked; the preload is the fix for the chaotic first seconds (issue-164).
**Flag / key:** `fe_fast_*`, `fe_steady_hold_bars`, `native_btl_preload`.
**A/B expectation:** shorter model wait at the start of a show; not measured on a phone yet.
**Revert:** revert the commit; set `native_btl_preload=0` live.
**Outcome:** pending the first 188 show.

### 2026-12-23 — bundled config carries the live engine switches
**What:** `assets/dsp_config_default.json` now holds all of `dsp_config` row 50 except logging and A/B keys; `tools/cfg_write.sh check` now lists where the file and the live row differ.
**Why:** 187 audit: a fresh install without internet ran the old behaviour.
**Flag / key:** 51 keys that were missing, e.g. `sst_*`, `tempo_sure_enabled`, `shc_lead_auto`, `tjh_*`.
**A/B expectation:** n/a (offline first install only).
**Revert:** revert the commit.
**Outcome:** not yet seen on a phone.

### 2026-12-22 — the shared engine stops waiting while music plays (issue-157)
**What:** no 8 s bar on an unsure tempo while music clearly plays (loud, low end, sure within 30 s); the wait for the beat ends after `sst_wait_ms` (8 s), or after 4 s on a loud clear beat. Show log `tick` rows gain `sm` and `su`.
**Why:** on the owner's build-185 shows the engine's own holds were 80–97 % of Basic's extra waiting.
**Flag / key:** `sst_flow_enabled` (off), `sst_wait_ms`
**A/B expectation:** waiting seconds per minute of music down; speech changes slightly more often than with the bar.
**Revert:** `tools/cfg_write.sh set sst_flow_enabled=0`
**Outcome:** (not on a phone yet)

### YYYY-MM-DD — short title
**What:** …
**Why:** …
**Flag / key:** …
**A/B expectation:** which metric, in which direction
**Revert:** command or commit
**Outcome:** (fill in after the measurement) kept / reverted / still measuring
```

---

### 2026-12-23 — softer music keeps going; fewer brightness changes (issue-161)
**What:** `sst_quiet_enabled`: a part whose 3 s loudness is under 60 % of the music's is neither a wait nor calm; calm is for silence and a room far below the music; with sound, changes are spaced 2 s plus one beat at most. A loud riser with no low end is waited for as before. `sst_steady_level_enabled`: loudness moves the brightness only after 8 s of a clearly softer part (under 50 %), and the drop light needs a break of 4 s or more before it.
**Why:** on the owner's first build-186 show nearly every gap over 4 s was a quiet passage judged against the loud part before it, and the brightness moved about 100 times in 39 minutes.
**Flag / key:** `sst_quiet_enabled`, `sst_steady_level_enabled` (both off; need `sst_flow_enabled`, except the steady one)
**A/B expectation:** gaps over 4 s per 10 min down to about 173's; fewer level changes; no change in odd steps or on-beat.
**Revert:** set either key to 0
**Outcome:** (computer only, not on a phone). The show log's `tick` rows also gain `lo` and `sr` (no flag; only with `showlog_enabled`).

### 2026-12-22 — ordinary phones can upload less (issue-148)
**What:** `telemetry_upload_level` 1 drops beat events, DSP log and show log; 2 also drops the event log. Phones in `telemetry_full_devices` send everything.
**Why:** full telemetry does not fit the free database with many users.
**Flag / key:** `remote_config.telemetry_upload_level` (default 0), `telemetry_full_devices`.
**A/B expectation:** level 1 halves stored bytes, webapp rating unchanged; level 2 has no webapp rating.
**Revert:** set the level to 0.
**Outcome:** off; not yet tried on a phone.

### 2026-12-22 — nothing of the show stays over the page that comes in (issue-151)
**What:** the effect painter clips to the screen, so rings and glows leave together with the show's page.
**Why:** owner on build 185: the Pulse ring stayed over Your Show during the swipe back.
**Flag / key:** none.
**A/B expectation:** n/a.
**Revert:** revert the commit.
**Outcome:** not yet seen on a phone.

### 2026-12-22 — comfort mode keeps Flash, with a slow light (issue-151)
**What:** comfort mode no longer swaps Flash for Basic (alone, host or guest). The screen stays black; the flashlight changes on the effect's beat edges at most once per 2 s, plain on/off. The comfort switch text and the line under the effect picker say so.
**Why:** owner: when everyone plays Flash, one phone must not blink with colours.
**Flag / key:** none (only phones with comfort mode on).
**A/B expectation:** n/a.
**Revert:** revert the commit.
**Outcome:** not yet seen on a phone.

### 2026-12-22 — Flash light stops only at critical heat; status says why it is off (issue-151)
**What:** the rear torch keeps flashing on a warm phone and stops only at thermal critical (was serious). If iOS itself withholds the torch, the app no longer tries to force it. The two-tap status shows a crossed-out light and one line (too warm, or no flashlight).
**Why:** owner's own fix; with a black screen a dark torch looked like a broken app.
**Flag / key:** none (owner's choice).
**A/B expectation:** none; fewer Flash shows going dark.
**Revert:** `allowRearTorch` back to L0/L1 only.
**Outcome:** not yet seen on a phone.

### 2026-12-22 — Flash screen always pure black (issue-151)
**What:** Flash paints only black, in every state. The white screen flash on a warm phone (thermal L2+) is gone, and no banner, hint, badge or hidden mark is drawn over it; the two-tap status still opens. The panel stays at minimum, also after returning to the app.
**Why:** owner: the screen must not change while Flash runs.
**Flag / key:** none (owner asked for it always); `fe_screen_black` is no longer read.
**A/B expectation:** n/a.
**Revert:** revert the commit.
**Outcome:** not yet checked on a phone.

### 2026-12-22 — one engine for all effects (build 185, not switched on yet)
**What:** shared show state; Flash is Basic with a light; three brightness steps; one steady pace.
**Why:** owner: Flash inconsistent, brightness moved all the time, pace must not jump.
**Flag / key:** `sst_enabled`, `tempo_sure_enabled`, `fe_steady_pace`, `btl_half_fix`, `btl_bridge`
**A/B expectation:** Flash odd steps down, brightness changes down.
**Revert:** deactivate the row in `supabase/dsp_config_2026_12_22_sst_migration.sql`
**Outcome:** still measuring

### 2026-12-22 — one shared show state for all effects (issue-150, not merged)
**What:** `ShowStateEngine` gives one mode (normal / quiet before a drop / drop / calm), how sure it is, and one brightness level (usual music 70 %). All screen effects use that brightness; Basic and Flash hold before a drop and slow down when calm; Pulse ring width follows it and rings keep a fixed minimum gap. An unsure tempo (`TempoSureness`) raises the bar for a change. While the beat is gone the effects wait; the first hit lands on the primary colour and light.
**Why:** owner: one engine that feeds every effect, and no flashing through talk.
**Flag / key:** `sst_enabled`, `tempo_sure_enabled` (both off).
**A/B expectation:** no colour changes and lower light in talk / song end; brightness visibly lower before a drop and higher at it.
**Revert:** both keys 0.
**Outcome:** bench only, not measured on a phone.

### 2026-12-22 — show status on two taps, exit from inside it (issue-147)
**What:** 2 taps (or Back) open a status overlay: mic bars, connected phones and link (host) or link (guest), shown as one row of icons on top, and "Tap 3× to exit" in the screen centre. One more tap (or Back again) leaves; a group row only when phones are connected (owner, after phone test). Replaces the Continue / Exit card and the corner badges.
**Why:** owner: accidental exits, and one calm status instead of small badges.
**Flag / key:** none (UI).
**A/B expectation:** n/a.
**Revert:** `git revert <commit>`.
**Outcome:** ready for the next test build

### 2026-12-22 — force update can be revoked; wrong-type config values (issue-147)
**What:** the update sheet re-reads `remote_config` and closes when the server lifts it; config values that are not numbers are converted or dropped.
**Why:** a mistaken `force_update` locked phones for good; one text value aborted the whole config fan-out.
**Flag / key:** none (repairs the config path itself).
**A/B expectation:** none; identical behaviour for a valid row.
**Revert:** revert the commit.

### 2026-12-22 — Microphone: stays off in the background, comes back after a refusal (issue-149)
**What:** Leaving the app now cancels the audio watchdog, and nothing opens the mic while backgrounded. A show on demo frames asks for the real mic again: on Retry, on return to the app, and every 15 s. Overlapping starts no longer leave two frame listeners.
**Why:** The watchdog restarted the mic 4 s after leaving the app; Retry did nothing because `start()` returned early on demo frames.
**Flag / key:** none (bug fix).
**A/B expectation:** fewer sessions stuck on `source=fallback`; no `audio_watchdog` restarts while paused.
**Revert:** `git revert` of the fix commit.
**Outcome:** not yet checked on a phone.

### 2026-12-20 — 1.0.0+171: Color architecture, WCAG 2.2 red-flash safety, PWM floor lock & OKLCH custom picker (issue-142)
**What:** Added shared pure-Dart `CrowdColorMath` (IEC sRGB↔linear, WCAG 2.2 linear saturated-red + CIE 1976 UCS `Δu'v'`, OKLab/OKLCH, APCA-W3 `0.0.98G`, Machado 2009 CVD matrices) and 5-stage `CustomPaletteGuardrails`. Upgraded `FlashLimiter` + `VisualSafetySeam` to enforce `<= 3/s` on both general luminance flashes AND WCAG 2.2 linear-RGB saturated-red flashes (`R_lin/(R+G+B) >= 0.80`, `Δu'v' > 0.20`) with chromaticity latching (anti-bypass) and no runtime pinking of calibrated reds. Mapped 7 locked concert palettes (`Ember & Champagne` default, `Sunset Arena`, `Neon Club`, `Festival Pulse`, `Acid Rave`, `Crimson Voltage`, `Aurora Bloom`) + matte UI preview twins onto wire-compatible `ColorPalette` slots; upgraded `HomePalette` with APCA `|Lc| >= 60` dynamic ink selection and added 400 ms `goLiveRoute` stage transition. Rebuilt `CustomColorPickerSheet` in OKLCH (24 curated swatches + white zone, lightness slider, live ~115 BPM effect preview, Auto-contrast partner, soft CVD warning across 9 locales). Raised `brt_os_floor` clamp to `1.0` (dark `0.0`) with OS IPC deduplication when `>= 0.85` (logged `bof`). Added iOS `UIWhitePointAdaptivityStylePhoto` (`Info.plist`) and migrated `DeviceStatePlugin.swift` from `UIScreen.main` to `UIWindowScene.screen`.
**Why:** Research-backed cross-device color consistency (OLED vs LCD, Samsung Vivid, Apple True Tone), camera PWM banding & Bayer/4:2:0 protection, and WCAG 2.2 / ISO 9241-391 photosensitivity compliance.
**Flag / key:** `brt_os_floor` (0.0, dark-launched; set `0.85` or `1.0` for PWM A/B). `FlashLimiter` WCAG 2.2 safety is locally un-bypassable.
**A/B expectation:** `brt_os_floor=0.85` removes dark rolling-shutter PWM bands on OLED concert videos with negligible OLED battery change (watch IPS LCD battery in quiet passages).
**Revert:** `git revert <commit>` (or `tools/cfg_write.sh set brt_os_floor=0` for PWM lock only).
**Outcome:** ready for build 171

### 2026-12-15 — 1.0.0+165: Whole-session A/B (`alt_per_session`) + combined Flash/Pulse visual fixes (issue-130, 131, 132, 133)
**What:** Added `alt_per_session` (dark, default 0, logged `aps`) in `AltSplit.apply`: when `>= 0.5`, selects arm once per session via `AbSplit.n` (`A, B, B, A`) with zero mid-session switching (`nextMs == null`), for any numeric keys in `alt_b`. Combined with PR #23 (`issue-130` Pulse v2 & Flash punch redesign), PR #24 (`issue-131` `pe_adapt` rings follow music), and PR #25 (`issue-132` `fe_kick_anchor` Flash ON on kick) into `1.0.0+165`.
**Why:** Owner wants whole-session A/B without 5-minute mid-session switches while testing Flash & Pulse improvements across multi-hour runs.
**Flag / key:** `alt_per_session` (0), `alt_b`.
**A/B expectation:** Clean whole-session A/B/B/A splits in `app_sessions` / webapp without mid-session visual glitches.
**Revert:** `alt_per_session=0`.
**Outcome:** still measuring

### 2026-12-15 — 1.0.0+164: Flash ON edge on the kick, not the clap (issue-132, dark)
**What:** The shared `AccentSelector` now also learns a kick anchor from its per-position low/high EMAs: `kickScores()` = bass/bar-mean − clap/bar-mean per position; parity (0 & 2 vs 1 & 3) for 1/2-beat holds, single position for 4-beat holds; margin `fe_kick_margin` (0.12, clamped 0.03–0.60), adopted after 2 bars in a row, cleared on `reset()`. `MusicalFrame` carries `kickParity` / `kickPos` (-1 for host frames). `FlashStride` with `fe_kick_anchor` = 1 sets the state from `ShowClock` `beatIdx − anchor` instead of the guessed downbeat, so every ON lands on a kick slot; unknown anchor or `fe_stride_bar_lock` = legacy path unchanged. Logged as `feka`.
**Why:** Owner 2026-12-15: Flash switches "on the wrong thing", worst on fast EDM — the 2-on/2-off hold starts on the guessed downbeat, which can sit on the clap (2 & 4).
**Flag / key:** `fe_kick_anchor` (0), `fe_kick_margin` (0.12).
**A/B expectation:** Offline replay, 6 field traces, live row 39: mean kick-ness at ON edges −0.013 → +0.051 (bass-flux minus clap-flux, bar-normalised; 3 traces clearly better, 3 within ±0.02). Field: Flash ON edges sit on bass onsets more often; swaps/beat and hold lengths unchanged (≥ 700 ms floor holds).
**Revert:** `fe_kick_anchor=0`.
**Outcome:** still measuring

### 2026-12-15 — Pulse rings follow the music: count, travel time, thickness (issue-131, dark `pe_adapt`)
**What:** `PulseRingPlanner` (`pe_adapt`, needs `pe_sharp`) redefined: one ring per ShowClock beat (every 2nd > 150 BPM); rings on screen N = 2.0 (≤ 80 BPM) … 3.2 (≥ 140 BPM) ± 0.5 by section (quiet/drop), clamped [2, 3.8], chosen on the bar line; travel time = N × ring spacing (900–4200 ms); thickness ∝ 1/N × 0.8–1.2 by stretched loudness; ease 1.0 (quiet) … 1.5 (drop); ≤ 4 rings. Timing uses only tempo + section (host-shared) so group phones match. Keys `pe_adapt_quiet_gap_ms` / `pe_adapt_loud_gap_ms` replaced by `pe_adapt_rings_slow` / `pe_adapt_rings_fast`.
**Why:** Owner 2026-12-15: Pulse is too fast and does not feel like the music; live sharp ring = one beat capped 800 ms (128 BPM: 470 ms, one ring visible; 70 BPM: empty screen). Nothing fixed — count, thickness, travel follow the music; the previous ring must still be visible when a new one is born.
**Flag / key:** `pe_adapt` (0), `pe_adapt_rings_slow` (2.0), `pe_adapt_rings_fast` (3.2).
**A/B expectation:** Owner judges by eye; webapp Pulse score ≥ sharp baseline, show log `pu` = one per beat (≤ 150 BPM), no "too fast". Flag off = sharp Pulse unchanged (test).
**Revert:** `pe_adapt=0`.
**Outcome:** still measuring

### 2026-12-14 — Pulse v2 and Flash punch visual redesign (issue-130, behind dark `pe_v2` / `fe_punch`)
**What:** (1) Pulse v2 (`PulseV2Engine`, `PulseEffectV2._paintV2`): core, pop, anticipation, alpha and background mix removed. Opaque colour-B rings on solid colour A, born from nothing (growing disc → ring), leaving past the screen corner with ease-out p = 1.5 that keeps moving at the edge; width 0.06 / 0.10 / 0.15 S by section, accent × 1.3, thinning to 0.6×; stride 1 at ≤ 110 BPM (drop ≤ 150) else 2; `L = clamp(k·I, 900, 3200)`, `L ≥ 1.6·I`, k 2.5 → 1.6 with tempo; slowed (≤ 2.6·I) then thickened so the 30 fps edge jump ≤ max(2 % S, ½ width); fill ring if a missed beat would empty the screen; at the 3-ring cap a birth is skipped rather than cutting a visible ring; NO PULSE 1 ring / 4 s, silence 1 ring / 8 s. Geometry is a pure function of `now − t_birth`, rendered at session clock + slewed audio offset (no deltaTime sums). (2) Flash punch (`FlashPunch.attack`): every hit at level 1.0 (no energy/downbeat peak, no accent hold boost); torch with ≥ 16 levels: hold then perceptual `(1 − x)^2.2` fade, one point per `fe_punch_tick_ms` (33) only when the level changes; < 16 levels: clean ON `clamp(hold + 0.3·fade, 150, 300)` then OFF.
**Why:** Owner 2026-12-14: Pulse v2 looked like "a sun with rays"; Flash faded in visible stairs. Goal simple, smooth, modern — close up, at 5 m and as 100 phones.
**Flag / key:** existing `pe_v2`, `fe_punch` (both 0); new `fe_punch_tick_ms` (33, 25–80); `pe_v2_bg` and `fe_hold_accent_max_ms` no longer used. Telemetry note: Pulse v2 `pu` ring strength (`lastRingStrength`) now means birth width / 0.20 S (was alpha0) — not comparable with 1.0.0+162 sessions.
**A/B expectation:** visual, judged on the phone (close up and 5 m); webapp rating for Pulse/Flash sessions should not drop (beat timing unchanged).
**Revert:** `pe_v2=0` / `fe_punch=0` or revert the commit.
**Outcome:** waiting for the phone review.
### 2026-12-14 — 1.0.0+162: Pulse v2 hybrid core + phase-clocked rings, shared dual-band AccentSelector & 102-byte ShowClock syncTick (issue-129, dark)
**What:** (1) `PulseV2Engine` (`lib/audio/pulse_v2_engine.dart`, dark `pe_v2=0`, `pe_v2_bg=0`): always-visible core (anticipation in last 15 % + 90 ms Broca–Sulzer pop) + phase-clocked rings frozen at spawn, landing at `R_max = 0.47·S` with smoothstep fade, lifetime in beats (`1.5/2/3 × I`, 700–2800 ms, capped ≤ 2.95·I ⇒ ≤ 3 rings), `SectionLevel` (`rawDynRate`) stride & ring count, ≥ 400 ms hard floor (≥ 500 ms saturated red B), WCAG background pulse `|ΔL| < 0.08` behind `pe_v2_bg`, 2-bar coast → 4 s breathing on NO PULSE, 8 s core + resting ring in silence, zero `pu` telemetry in NO PULSE/silence. `pe_sharp`/`pe_adapt` untouched when `pe_v2=0`. (2) Single shared dual-band `AccentSelector` (`lib/audio/accent_selector.dart`) owned by `MusicalConductor` drives `MusicalFrame.accentMask` & `isAccentBeat` for BOTH Flash (`fe_punch`) and Pulse v2 (`pe_v2`), so both accent the exact same musical beat (e.g. clap in *We Will Rock You*); `AccentProfile` remains BeatClock's. (3) Single shared `SectionLevel` owned by `VisualizerScreen` (injected into `SwapEffect` & `MusicalConductor`), `ShowClock.beatPhaseAt()` fire-aligned to `nextFireMs`, and backward-compatible 102-byte `syncTick` (`[74]` bit 5 accent, `[99]` bits 4..5 `rawDynRate`, `[100..102)` u16 LE `ShowClock.pos`) aligning both Pulse v2 and Flash `fe_punch` mask/bar-split across dropped packets. (4) Version bump `1.0.0+161` → `1.0.0+162`; `remote_cfg` logs `pev2`, `pev2bg`.
**Why:** Sharp Pulse (`pe_sharp`) had 300–800 ms ring life and fixed ease 2.0, leaving empty screens at < 80 BPM, twitching > 140 BPM, and peaking luminance late when viewed from 5–20 m; Flash and Pulse needed one shared musical accent source and dropped-packet Group Mode parity.
**Flag / key:** `pe_v2` (0), `pe_v2_bg` (0).
**A/B expectation:** Visual A/B `pe_v2=0` (`pe_sharp`) vs `pe_v2=1`: zero empty frames across 70–170 BPM, luminance peak on the beat from 5–20 m, Flash + Pulse aligned on standout beats, host/client parity in Group Mode; Basic & eval score unchanged.
**Revert:** `pe_v2=0`, `pe_v2_bg=0` (or revert commit).
**Outcome:** still measuring

### 2026-12-14 — Flash punch envelope, step scheduler & torch latency telemetry (issue-128, dark)
**What:** (1) `FlashPunch` + `FlashAccentSelector` (`fe_punch`, default 0): dual-band (low kick + mid-high clap/snare) 4-beat accent selector (bar-boundary hysteresis, `fe_accent_thresh` 1.30; host broadcasts 4-bit mask in `syncTick` byte 75 bits 4..7 so clients share identical accent positions; flat four-on-the-floor falls back to section stride) + tempo-scaled Attack–Hold–ExpDecay (`hold_ms = clamp(fe_hold_frac * gap_ms, 60, 150)`, accent/drop × 1.5 max 180; `fade_ms = clamp(fe_fade_frac * gap_ms, 250, 900)`, `τ = fade_ms / 2.3`) precomputed into ≤ 6 timestamped steps on dimmable torches and `clamp(hold + 0.3 * fade, 150, 300)` ms ON pulse on ON/OFF torches, executed from the render ticker only on step changes (avoids iOS 18.1+ stuck-torch rapid toggling and HAL floods). (2) Safety & group sync: 360 ms hard gap, 2-bar every-beat burst → half-time step-down, 1.5 s NO PULSE grace without blind keep-alive → OFF, whole-bar group inversion (crowd union never doubles rate). (3) Always-on passive torch telemetry (`torch_sum` session summary: `t_calls`, `t_cpm`, `t_lat_p50`, `t_lat_p95`, `t_stuck`, `t_steps`) via Android `CameraManager.TorchCallback.onTorchModeChanged` and iOS `AVCaptureDevice` timing — zero behaviour change. (4) Refreshed `tools/eval/config/1.0.0.json` to match live `dsp_config` row 36 (`shc_enabled=1`, `shc_lead_auto=1`).
**Why:** Current `fe_tempo_stride` holds ON/OFF for 0.8–1.6 s like a switch; Flash should punch on musical accents (e.g. clap in We Will Rock You, snare 2&4 in rock, section stride in house) with tempo-scaled hold/fade; hardware torch lead was unmeasured.
**Flag / key:** `fe_punch` (0), `fe_accent_thresh` (1.30), `fe_hold_frac` (0.10), `fe_hold_min_ms` (60), `fe_hold_max_ms` (150), `fe_fade_frac` (0.45), `fe_fade_min_ms` (250), `fe_fade_max_ms` (900), `fe_punch_gap_ms` (360), `fe_punch_no_pulse_grace_ms` (1500), `fe_torch_lead_ms` (0).
**A/B expectation:** Same-session A (`fe_punch=0`, row 36 baseline) vs B (`fe_punch=1`): cleaner concert-punch feel, zero blind NO PULSE toggling, low `t_cpm` (~4–6 calls/hit), `t_stuck = 0`, and measured `t_lat_p50`/`t_lat_p95` for torch lead.
**Revert:** `fe_punch=0` (or revert commit).
**Outcome:** still measuring

### 2026-12-14 — 1.0.0+161: PLL anti-phase resolver (`bl_pr_pll`) & native-source phase bias (`shc_nat_phase_bias_ms`) (issue-127, dark)
**What:** (1) `PhaseResolver` (`bl_pr_pll`, default 0): when `bl_pr=1` and `bl_pr_pll=1`, takes sole ownership of 180° anti-phase resolution when `liveSrc == 'pll'` in `ShowClock` (bypassing `bc_antiphase` on `'pll'` to prevent double-flipping, snapping `phaseOnly: true`, never touching `bass`/`b01`). (2) `ShowClock` (`shc_nat_phase_bias_ms`, default `0.0`, clamp `-60..60`): additive grid-phase advance (ms) applied in `_run()` when `a.bpmSourceIsNative` is true (shared across Basic, Pulse, Flash). (3) `remote_cfg` logs `bprp` and `shnp`. (4) Live `dsp_config` row 35 promoted `bl_pr=1` after `e13a829f` (Pulse 101 min, 9.0/10, failed windows 32.2 % → 21.0 %).
**Why:** Remaining `-0.8 pts` on `1.0.0+160` is `On the beat` (73 %), concentrated in `src_nat >= 0.5` windows (64 % vs 44 %): 31.6 % anti-phase (`|hoffr50| > 140 ms`) plus a `-24..-40 ms` `hoffr50` lag across all 3 effects.
**Flag / key:** `bl_pr_pll` (0), `shc_nat_phase_bias_ms` (0.0).
**A/B expectation:** `bl_pr_pll=1` cuts anti-phase on native-driven windows and lifts `On the beat` toward ≥ 85 %; `shc_nat_phase_bias_ms=25` shifts `hoffr50` median on `src_nat >= 0.5` from `-30 ms` toward `0 ms`.
**Revert:** `bl_pr_pll=0`, `shc_nat_phase_bias_ms=0` in `dsp_config`.
**Outcome:** still measuring

### 2026-12-13 — 1.0.0+160: bar-locked stride for Flash/Pulse + Flash brightness guard (issue-126, dark)
**What:** (1) `FlashStride` (`fe_stride_bar_lock`, default 0) + `fe_stride_hold_ms` (default 4000): ±4 % BPM hysteresis + hold + downbeat-only stride switches so mid-bar tempo jumps never create 3- or 5-beat gaps. (2) `PulseEffectV2` (`pe_stride_bar_lock`, default 0) + `pe_stride_hold_ms` (default 4000): ±4 % hysteresis around 140 BPM + hold + downbeat-only switch. (3) `VisualizerScreen`: post-`await` `EffectStyle.flash` guard in `_setupBrightness` / `_startBrightnessRecheck`; `remote_cfg` logs `fesl`, `pesl`. (4) Live `dsp_config` row 30: `shc_lead_auto=1`, `alt_period_min=0`, `alt_b={}`.
**Why:** `1.0.0+159` (`cff819d7`, `6c0a7602`) cut `off_beat` in half via `shc_lead_auto=1`, leaving mid-bar stride flips (`s3`, `s5plus`) as the remaining `Uneven rhythm` source in Flash and Pulse.
**Flag / key:** `fe_stride_bar_lock` (0), `fe_stride_hold_ms` (4000), `pe_stride_bar_lock` (0), `pe_stride_hold_ms` (4000).
**A/B expectation:** `s3` and `s5plus` drop toward 0 in Flash and Pulse; `Uneven rhythm` drops; `Basic` unchanged.
**Revert:** `fe_stride_bar_lock=0`, `pe_stride_bar_lock=0` (or revert commit).
**Outcome:** still measuring.

---

### 2026-12-13 — 1.0.0+159 = PR #20 only; live row 28 locks shc_enabled=1
**What:** Version bump to 1.0.0+159 (contains PR #20: ShowClock shared closed-loop lead `shc_lead_auto`, group SyncTick ShowClock beat, `bank_veto_override_ms`; all dark). Live `dsp_config` row 28 = row 27 + `shc_enabled=1`, `alt_period_min=0`, `alt_b={}` (row 27 A/B winner locked, no A/B running).
**Why:** Owner plan 2026-12-13: one version = one A/B + one build. eval-compare PR #20 vs main on 78 corpus traces: 65.35 = 65.35, events byte-identical (also with shc_enabled=1, shc_lead_auto=1).
**Flag / key:** `shc_enabled` (1 live), `shc_lead_auto` (0; planned 159 A/B alt_b {"shc_lead_auto":1}, 5-min blocks).
**A/B expectation:** Pulse/Flash off-beat share down (25 % → ≤ 10 %), webapp score up; Basic unchanged.
**Revert:** reactivate row 27 (row 28 inactive).
**Outcome:** still measuring (unverified on phone).

---

### 2026-12-13 — ShowClock step 4 + bank_veto late override (issue-123, issue-124; not built)
**What:** (1) `remote_cfg` carries `egb`, `shc`, `shcl`, `bkvow`. (2) `AdaptiveFireLead` moved
into `ShowClock` (one loop for the show; SwapEffect uses it unchanged); dark `shc_lead_auto`:
the standalone tick feeds it and fires with Basic's full lead. (3) Group SyncTick: with
`shc_enabled` and Pulse / Flash on screen the host sends the ShowClock's beat (flags bit 0x10,
a send on each beat); a client with `shc_enabled` fires on it. (4) `bank_veto_override_ms`.
**Why:** Pulse / Flash fired ~10–20 ms behind Basic (static lead); group phones ran separate
clocks; the bank-veto cooldown could not see a TempoConsensus override that came > 200 ms late.
**Flag / key:** `shc_lead_auto` 0, `bank_veto_override_ms` 200 (legacy); SyncTick rides
`shc_enabled`.
**A/B expectation:** `shc_lead_auto` B: Pulse / Flash hearing offset (hoffr50) toward Basic's;
`bank_veto_override_ms` 8000 B: iPhone `bpm_jump`/min down. Android replay neutral; iPhone
UNVERIFIED.
**Revert:** keys to 0 / 200; code: revert the branch commits.
**Outcome:** not built yet.

### 2026-12-13 — 1.0.0+158; in-session A/B `shc_enabled` (dsp_config row 27)
**What:** build 158 = ShowClock (issue-123). Row 27: `shc_enabled` 0 (A), `alt_period_min` 5,
`alt_b` `{shc_enabled: 1}`; `egb_enabled` stays 1 in both arms.
**Why:** egb made Pulse/Flash even but off the beat (Flash 30 % → 79 % windows); ShowClock gives
them Basic's phase-anchored, lead-compensated beat. Replay: off-beat Pulse 40 % → 30 %, Flash
39 % → 28 %; Basic eval 65.35 identical.
**Flag / key:** `shc_enabled` (B arm every other 5 min, Pulse/Flash only).
**A/B expectation:** off-beat down in B, uneven stays low, NO PULSE share not higher.
**Revert:** `tools/cfg_write.sh rollback` (reactivates row 26).
**Outcome:** still measuring.

### 2026-12-13 — ShowClock: Basic's beat chain as one object (issue-123, step 1)
**What:** BarCadence, the four onset phase trackers, PhaseSourceSelector, PhaseResolver, the
anti-phase test, KickEdge and the in-scope / coast / searching bookkeeping moved out of
`SwapEffect` into `lib/audio/show_clock.dart`; SwapEffect drives it at the same call site
(`tickBasic`). New: a clock jump back > 1 s resets the chain (was: the schedule sat in the future).
**Why:** phase 1B — Pulse and Flash must read the SAME phase-anchored, lead-compensated beat as
Basic; the issue-117 copy drifts in phase (Flash off-beat 30 % -> 79 %, acdf315c).
**Flag / key:** none (pure move).
**A/B expectation:** none — swap log on the goldens bit-identical (swap_log_golden_test).
**Revert:** `git revert` of the step-1 commit.
**Step 2:** the screen owns the one instance and injects it (`SwapEffect(clock:)`); key
`shc_enabled` (dark, 0) parsed into it. Swap log identical with the flag 0 and 1 and with a
private clock while Basic is on screen (swap_log_golden_test).
**Step 3:** with `shc_enabled` (and `mc_enabled`) the conductor's beat edges come from the
ShowClock (precedence over `egb_enabled`); while Basic is not on screen the conductor ticks it
standalone. Edges are the clock's lead early and Pulse / Flash report that lead
(`MusicalFrame.leadMs`). Replay, six Android field traces: off-beat windows Pulse 40.3 -> 30.2 %,
Flash 39.0 -> 28.4 % (Basic 31.3 %); uneven 5.1 -> 6.1 % / 8.2 -> 9.7 % (Basic 11.4 %).
**Flag / key:** `shc_enabled` (dark, 0). Live config not written.
**A/B expectation (shc B vs egb A, Pulse / Flash sessions):** off-the-beat share down toward
Basic's (field: Pulse 12.7 %, Flash 79 % in A); uneven rhythm stays low; NO PULSE share unchanged.
Basic unchanged.
**QA follow-up:** where the clock does not lead (confidence 0.30-0.5) the previous source
(EffectBeatGrid, else the native tick) keeps the edges instead of NO PULSE, so Flash never goes
darker than with egb (`fe_no_pulse_off` = 1 live); a SwapEffect recreated after eviction seeds
its coast/flip counters from the clock; Basic's fast start ticks through `ShowClock.tickFastStart`
(published, Basic's log identical).
**Revert:** `shc_enabled` = 0.
**Outcome:** —

### 2026-12-13 — Phase 1A: in-session A/B `egb_enabled` (dsp_config row 25)
**What:** row 25 via `cfg_write.sh set`: `egb_enabled` 0 (new key, base arm A), `alt_period_min`
0 → 5, `alt_b` `{}` → `{egb_enabled: 1}`. Everything else identical to row 24.
**Why:** first phone data for issue-117 (Pulse/Flash beat edges from a private BarCadence
flywheel) before the shared ShowClock (phase 1B).
**Flag / key:** `egb_enabled` (B arm every other 5 min). Only Pulse and Flash read it.
**A/B expectation:** Pulse/Flash "uneven rhythm" share from 88–92 % toward < 25 % in B; "off the
beat" may rise in B (no lead compensation, replay 0.14 → 0.24). Basic unchanged.
**Revert:** `tools/cfg_write.sh rollback` (reactivates row 24).
**Outcome:** B kept (2026-12-13). Pulse c850bb1e: non-integer ring gaps 48 % → 4 %, uneven
consecutive gaps 73 % → 7 %; Flash acdf315c: 59 % → 6 %, 73 % → 2 % (show log, locked only).
Off-the-beat not measured. Row 26: `egb_enabled` 1 for everyone, A/B off, until ShowClock
(phase 1B). Revert: `tools/cfg_write.sh rollback` (reactivates row 25).

### 2026-12-13 — iPhone: no Bluetooth alert on every open (issue-122)
**What:** iOS BLE managers created with ShowPowerAlert = false. pubspec 1.0.0+157.
**Why:** with Bluetooth off for new connections, iOS asked on every app open (home starts
discovery, which creates the BLE central manager).
**Flag / key:** none.
**A/B expectation:** none; no show behaviour change.
**Revert:** revert the issue-122 commit.
**Outcome:** waiting for the next IPA.

### 2026-12-13 — iPhone field traces: Documents shared, folder marker (issue-121)
**What:** `Info.plist` `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`; `FieldTrace`
arms on a `trace_on` file or folder. Ships in 1.0.0+156.
**Why:** the offline replay had only Samsung traces while every show runs on the iPhone 12.
**Flag / key:** none — armed by the `trace_on` marker in the app's Documents (debug tool).
**A/B expectation:** none; no behaviour change without the marker.
**Revert:** revert the issue-121 commit.
**Outcome:** waiting for the first iPhone trace.

### 2026-12-13 — 1.0.0+156; in-session A/B off (dsp_config row 24)
**What:** pubspec 1.0.0+156 (first build with PR #19). New live row 24 via `cfg_write.sh set`:
`alt_b` `{tsg_enabled: 1}` → `{}`, `alt_period_min` 5 → 0; the other 260 keys are identical to row 23.
**Why:** clean baseline for the next field tests. Three 155 shows with both arms showed no visible
effect of `tsg` on the share of bad windows (~39 % vs ~41 %). Row 23 had been edited in place, so its
history was lost; from now on every config change is a new row.
**Flag / key:** `alt_b`, `alt_period_min` (`tsg_enabled` stays 0 in A).
**A/B expectation:** none — no B arm until the next test.
**Revert:** `tools/cfg_write.sh rollback` (reactivates row 23).
**Outcome:** baseline.

### 2026-12-13 — Show log for Pulse/Flash; Flash fade; adaptive Pulse rings (issue-118/119/120)
**What:** Pulse rings (`swap:pu` + `life`, `s`) and Flash torch changes (`swap:fx`/`fxk`, `torch`)
in the show log (issue-118). Flash beat flash + slow fade on a dimmable torch (issue-119, native
`torchLevelSteps`/`setTorchLevel`). Sharp Pulse rings spaced, timed and eased by tempo + energy,
density chosen on the bar line (issue-120).
**Why:** the webapp's show-log panel was empty for Pulse/Flash; owner: Flash hold "odd", Pulse
"wooden"; first scores Pulse 7,3–7,6/10, Flash 7,7/10.
**Flag / key:** issue-118 under `efx_tel_enabled` + `showlog_enabled`; `fe_fade` (+`fe_fade_beats`,
`fe_fade_min_ms`, `fe_fade_max_ms`, `fe_fade_gap_ms`); `pe_adapt` (+`pe_adapt_quiet_gap_ms`,
`pe_adapt_loud_gap_ms`). All new flags default 0.
**A/B expectation:** owner judges by eye; webapp panel: Flash one `fx` per beat ≤ 150 BPM,
Pulse stride changes only at bar lines; "too fast" 0 for both.
**Revert:** `fe_fade` = 0, `pe_adapt` = 0.
**Outcome:** still measuring

### 2026-12-13 — Pulse / Flash on one steady beat (issue-117, dark)
**What:** new `lib/audio/effect_beat_grid.dart` (a private BarCadence that reports every flywheel
beat, phase from the last heard native tick); `MusicalConductor` with `egb_enabled` takes
`beatEdge` / `downbeatEdge` / `dropEdge` / `bpm` from it instead of `a.isBeat`.
**Why:** iPhone, 2026-12-12/13: Pulse 7.3–7.6/10 and Flash 7.7/10 vs Basic 8.1–8.3, "Uneven rhythm"
in 88–93 % of Pulse windows — they fired on the native PLL tick, whose tempo is often not the
published one and which the trust gate thins out. Replay on six phone goldens: Pulse irregular
0.92 -> 0.22, off the beat 0.07 -> 0.24, either 0.93 -> 0.41 (Basic 0.34). work/issue-117.md.
**Flag / key:** `egb_enabled` (default 0) + the existing `bl_*` keys.
**A/B expectation:** Pulse / Flash `swap_interval_cv` fail share ~90 % -> ~25 %; Basic unchanged.
**Revert:** `egb_enabled` = 0.
**Outcome:** still measuring.

### 2026-12-13 — Flash: silence ends the no-pulse grace; keep-alives out of swap gaps; 1.0.0+155 (issue-116)
**What:** `FlashEffect` clears the `fe_no_pulse_grace_ms` grace after 1.5 s of silence;
`SessionEventLogger.logSwap(timed: false)` for Flash `fxk` (counted, not a gap); build 155.
**Why:** after a song, a short pause then speech still got the slow keep-alive for up to 8 s;
keep-alive toggles at arbitrary phase lowered Flash's swap-regularity score.
**Flag / key:** none new; grace kill switch stays `fe_no_pulse_grace_ms`=0.
**A/B expectation:** Flash sessions: fewer slow blinks after songs end; `swap_interval_cv` lower.
Two external tempo findings were verified but not shipped (offline worse) — see work/issue-116.md.
**Revert:** revert the commit.
**Outcome:** still measuring.

### 2026-12-12 — A lone detector may not move the published tempo (issue-115, dark)
**What:** new `lib/audio/tempo_support_gate.dart`, applied in `AudioAnalyzer` after `tjh_*`, before
`trf`: a change > `tsg_jump` (12 %) to a tempo at most one detector reports (native tempo, bank,
IOI, BEX, periodicity) is held while the published tempo has more detectors behind it and earned
two once; the held value follows its backers; adopted after `tsg_grace_ms` (2.5 s) without that
backing or at `tsg_max_hold_ms` (30 s per excursion). Event `tsg` {k s/a, from, to, ms, ns, na}
at most every 2 s; `tsg` in `remote_cfg`.
**Why:** iPhone 1.0.0+154, 13 sessions: 60 % of 594 `bpm_jump`s went to a value one voter reported
(160 to the Dart IOI alone) — the "85 <-> 170" trips to 2/3 / 4/3 of the true tempo.
**Flag / key:** `tsg_enabled` (default 0 in Dart, absent in the live row).
**A/B expectation:** B arm: `bpm_jump`/min down ~35 % (offline 1.34 -> 0.85 on six phone traces);
lock and swap cadence unchanged. Offline corpus 65.35 -> 65.50, no track below -2.
**Revert:** `tsg_enabled` = 0 (or remove the key).
**Outcome:** still measuring.

### 2026-12-12 — Flash: black screen, torch only (issue-113, dark)
**What:** `fe_screen_black` makes FlashEffect paint only black; the torch alone carries the light.
**Why:** Owner 2026-12-12: in Flash the screen must be off, fully black and unchanging.
**Flag / key:** `fe_screen_black` (default 0).
**A/B expectation:** visual only; torch cadence and swap_count unchanged.
**Revert:** `fe_screen_black=0` in the live dsp_config row.
**Outcome:** still measuring

### 2026-12-12 — Flash keeps breathing through brief tempo uncertainty (issue-114, dark)
**What:** `FlashEffect` `fe_no_pulse_grace_ms`: with `fe_no_pulse_off` on, NO PULSE within the
grace after the last trusted beat runs the slow keep-alive instead of turning the torch off.
**Why:** Flash session ed76d48e: 19 dark/still stretches of 6-22 s during loud music.
**Flag / key:** `fe_no_pulse_grace_ms` (default 0, clamp 0-20000; suggested 8000).
**A/B expectation:** fewer Flash `swap_drought` findings in music; silence unchanged.
**Revert:** `fe_no_pulse_grace_ms` = 0.
**Outcome:** still measuring.

### 2026-12-12 — Pulse / Flash events measured like Basic swaps (issue-112, dark)
**What:** `VisualizerEffect.onVisualEvent`: Pulse rings (`pu`) and Flash changes (`fx`, keep-alive
`fxk`) go through `logSwap` / `logSwapPhase` / SwapQualityMonitor and a new
`lib/audio/effect_event_probe.dart` (heard-onset `hoffr*`). `BeatAnticipator.lastFireAnticipated`.
Webapp (crowd-webapp, rules 15) judges these per effect and gives no rating when the light was
not measured.
**Why:** Pulse session 82805145 read 10/10 with On the beat / Even rhythm / Right speed
measured in 0 %.
**Flag / key:** `efx_tel_enabled` (default 0 in Dart, absent in the live row).
**A/B expectation:** telemetry only; Pulse/Flash beat_sample gains sgap, swap_interval_cv,
sphase, hoffr50. Visual unchanged.
**Revert:** `efx_tel_enabled` = 0.
**Outcome:** still measuring.

### 2026-12-12 — Published tempo folded back inside the tempo rails (issue-111, dark)
**What:** new `lib/audio/tempo_range_fold.dart`, applied in `AudioAnalyzer` right after
`tjh_*`: a published tempo above `bpm_range_max` is halved, below `bpm_range_min` doubled,
until it is inside (nearer rail if the band is narrower than an octave); 3 % hysteresis keeps
the octave while the tempo hugs the rail it crossed; skipped while htg is folded. Event `trf`
{n, bpm} at most every 10 s while folding; `trf` in the `remote_cfg` summary.
**Why:** iPhone session 25996a56 (1.0.0+154) published 44 BPM for ~3 min (25:13-28:00) and
211 BPM once while the rails are 80-192; the rails only bound the IOI detector.
**Flag / key:** `trf_enabled` (default 0 in Dart, absent in the live row).
**A/B expectation:** B arm: no `bpm_jump` row with `to` outside 80-192; fewer cadence-drop
findings in the windows where the tempo left the rails; `trf` events count how often it fires.
Off arm bit-exact.
**Revert:** `trf_enabled` = 0 (or remove the key).
**Outcome:** still measuring.

### 2026-12-12 — iPhone group join without a paid account + plain connection guidance (issue-110)
**What:** Bonjour/NSD bridge independent of Wi-Fi Aware, host IPv4 in the TXT record, guest→host unicast
(`net_lan_direct_enabled`); pure-Dart `ConnectionPlan` drives the setup tier and one plain step; one-tap
Wi-Fi switch, "same network" and one-time Do Not Disturb dialogs, Home "can't see other phones" on an iPhone
without a LAN (`app_conn_guidance_enabled`); connection sheet copy rewritten without Wi-Fi/internet jargon in
9 locales; iOS Bonjour instance name no longer the >63-byte room JSON.
**Why:** a free-Apple-ID iPhone cannot broadcast (no multicast entitlement), so it never found or joined a room
even on a shared Wi-Fi; an iPhone with Wi-Fi on but no network showed no option at all (owner, 2026-12-12).
**Flag / key:** `net_lan_direct_enabled`, `app_conn_guidance_enabled` (both default 0).
**A/B expectation:** with `net_lan_direct_enabled=1`, iPhone guest sessions show `room.seen = mdns` and reach
JOIN_ACK on a shared network (before: never); Android sessions unchanged.
**Revert:** set both keys to 0 (`tools/cfg_write.sh set net_lan_direct_enabled=0 app_conn_guidance_enabled=0`).
**Outcome:** —

### 2026-12-11 — Clean clone builds on a Mac, free Apple ID (issue-108)
**What:** `dart_defines/prod.json` is tracked (client keys only); `scripts/ios_mac_install.sh`
builds and installs on a USB iPhone signed with a free Apple ID (empty entitlements, team-unique
bundle id via gitignored `ios/Flutter/Signing.xcconfig`); `BUILD_MAC.md`. Default iOS build
settings unchanged.
**Why:** owner hands the repo to Claude on his Mac; no separate keys or setup.
**Flag / key:** none (build plumbing).
**A/B expectation:** none.
**Revert:** revert the commit (and re-ignore `dart_defines/prod.json`).
**Outcome:** —

### 2026-12-11 — Guest acoustic-lag measurement (issue-106)
**What:** with `alag_enabled`, a group guest asks for the mic, listens without touching its
analyzer, and measures how much later it hears the beat than the host (`AcousticLag`). Session
end writes an `alag` event: `alag_med_ms`, `alag_iqr_ms`, `alag_n`, `alag_edges`, `alag_drop`,
`alag_clk`, `alag_rtt`, `cap_lat`. Nothing visible changes.
**Why:** groundwork for "Prostor" (light wave from the stage) and per-guest sound-delay
compensation; first prove the number is precise enough (owner, 2026-12-11: guests use the mic
only when the host picks Prostor).
**Flag / key:** `alag_enabled` (default 0), `alag_window` (64), `alag_edge_k` (2.5).
**A/B expectation:** field test, 2 guests at ~2 m and ~20 m from the speaker: `alag_med_ms`
differs by ~50 ms, IQR well under that. Per-model input latency (10–40 ms) is removed in the
webapp, not in the app.
**Revert:** `alag_enabled=0`.
**Outcome:** still measuring


### 2026-12-11 — Android 16 full screen, panel-brightness floor (issue-105)
**What:** `setShowBarsHidden` (DeviceStatePlugin, API >= 36) hides the system bars during the
show; `brt_os_floor` keeps the panel at or above a floor and paints the rest of the dim.
**Why:** Android 16 ignores `immersiveSticky` for API-36 apps; low panel brightness = PWM bands
on crowd videos.
**Flag / key:** `ui_native_bars` (default 1, kill 0), `brt_os_floor` (default 0).
**A/B expectation:** bands on a 1/250 s video down with `brt_os_floor=0.5`; effective brightness
unchanged.
**Revert:** keys to 0.
**Outcome:** still measuring


### 2026-12-11 — Effects: Flash tempo-adaptive hold, sharp Pulse, Half opposite (issue-104)
**What:** Three dark modes (Val removed after owner review, a Basic look-alike; its replacement is issue-106): `fe_tempo_stride` (Flash changes ON/OFF on the beat and holds it: every beat
< 75 BPM, every 2nd beat 75–150, one bar ON / one bar OFF > 150; ON from the downbeat. Replaces
the short-blink and short-dip versions the owner rejected the same day: no momentary flashes), `pe_sharp` (Pulse: hard-edged rings, max 2, no blur), `grp_invert_enabled` ("Half opposite" group switch,
`settingsSync` byte 16). Details: work/issue-104.md.
**Why:** Owner 2026-12-11: Flash read as a flashlight, Pulse as blur, Flow as wobble; a phone in
a crowd is one pixel, so whole-screen change is what reads.
**Flag / key:** `fe_tempo_stride`, `fe_tempo_min_hold_ms`, `pe_sharp`,
`grp_invert_enabled` — all default 0.
**A/B expectation:** Flash swap_count/min steadier across tempos with `fe_tempo_stride=1`; the rest is a visual judgement.
**Revert:** set the keys to 0.
**Outcome:** still measuring


### 2026-12-11 — UI fits every screen: no cut-off labels, no mid-word breaks (issue-107)
**What:** Home tile labels/subtitles get two lines; `WordSafeText` (page headers, Settings
labels) never breaks inside a word; Setup effect names scale down instead of "…"; the beta
card title gets three lines; unselected palette swatches keep a hairline in dark mode.
`test/ui_shots`: opt-in screenshot sweep (devices x text scale x locale x theme).
**Why:** screenshot sweep found "…" on Home tiles in 8 of 9 locales at 1.3x on 320 dp,
"Pertunjukanm / u" and "Bahas / a" (id), and the black palette half invisible in dark mode.
**Flag / key:** none (layout only).
**A/B expectation:** none.
**Revert:** `git revert <merge sha>`
**Outcome:** —

### 2026-12-11 — 1.0.0+153: octave hold + iPhone build without a Mac (issue-102)
**What:** TempoJumpHold gives octave candidates (scope >= 1) their own stability and hold
(`tjh_oct_stable_ms`, `tjh_oct_hold_ms`; inherit by default), one 2 x hold ceiling per excursion;
`remote_cfg.tjho` / `tjhs`. `.github/workflows/ios-ipa.yml`: unsigned .ipa on a GitHub macOS
runner for a Sideloadly install with a free Apple ID.
**Why:** iPhone 96533e53: 88 <-> 174 BPM every 5-10 s, out of reach of the live tjh row (stable
20 s). Phone traces: octave jumps 43 -> 16 (8 s / 3 s); corpus: busy8 -3.6 … -6.7 in every arm.
**Flag / key:** `tjh_oct_hold_ms` (0 = inherit), `tjh_oct_stable_ms` (-1 = inherit); needs
`tjh_enabled=1`, `tjh_scope>=1`.
**A/B expectation:** in-session `alt_b={"tjh_oct_hold_ms":6000,"tjh_oct_stable_ms":8000}`: octave
`bpm_jump`/h down, `tjh` k=s up; wrong-tempo time must not rise.
**Revert:** `tools/cfg_write.sh set tjh_oct_hold_ms=0 tjh_oct_stable_ms=-1`
**Outcome:** still measuring (not installed yet)

### 2026-12-10 — Release blockers: org_* tables locked, dead onboarding strings (issue-101)
**What:** `supabase/20261210_lock_org_tables.sql` drops the open `using (true)` policies on the
five `org_*` tables and revokes anon/authenticated access; nine unused `onboarding*` strings
removed from all locales. Sentry stays off on purpose (no `SENTRY_DSN`, owner's choice).
**Why:** anyone with the APK's anon key could read/write/delete `org_*`; the strings were left
from the removed first-launch screens.
**Flag / key:** none (backend privileges, l10n).
**A/B expectation:** none — no runtime behaviour change (org feature is disabled, tables empty).
**Revert:** rollback block at the end of the migration; `git revert` of the commit.
**Outcome:** applied to production 2026-12-10 together with
`20260928_anon_dsp_version_config_readonly.sql` (anon can no longer write `dsp_version_config`).

### 2026-12-09 — 1.0.0+152: dark levers for config-only tuning on one iPhone (issue-92)
**What:** TempoJumpHold (`tjh_*`) after tc_consensus; `brt_max_step` cap on auto-brightness
writes; in-session A/B (`alt_period_min` + `alt_b`); `bpm_jump` voters + `tc`, `tjh` events,
`brt_lim`, `remote_cfg` re-logged on every apply; event-cap fix (issue-94, merged).
**Why:** 1.0.0+151 field: 49 % of tempo jumps return within ~6 s (3:2 / 4:3 flicker); 225
brightness steps > 0.08 per session from the brt_env drop boost; one phone, no rebuilds.
**Flag / key:** `tjh_enabled`, `tjh_hold_ms`, `tjh_stable_ms`, `tjh_scope`, `brt_max_step`,
`alt_period_min`, `alt_b` — all off.
**A/B expectation:** see work/issue-92.md "Predictions".
**Revert:** `tools/cfg_write.sh set tjh_enabled=0 brt_max_step=0 alt_period_min=0`.
**Outcome:** still measuring.

## About the gap before 2026-07-28

Entries dated before 2026-07-28 are **backfilled** from migration names and the git state,
because everything between `d1260fc` (1.3.0, 2026-07-16) and the 1.4.0 release sat
uncommitted in the working tree. Where the "why" is missing for those, it was lost. Entries
from 2026-07-28 onwards were written as the work happened.

Never committed, by choice: `.swarm/`, `ruvector.db`, `docs/*.docx` (personal), `prod.bat`,
`test/assets/*.wav` (36 MB, regenerated by `tool/generate_golden_audio.dart`).

### 2026-12-09 — 1.0.0+151: Telemetry gaps — event cap, upload thinning, `bex_first_ms`, `frame_p95_ms`, show-log fields (Issue 92)
**What:** (1) `SessionEventLogger` keeps `beat_sample` (1500 past the cap) and the state-change rows (500 each per type) past `_maxEvents`; high-rate rows stay capped. (2) `capEvents` keeps the same set from the middle of an upload and writes `kept: {type: [kept, total]}` into `events_downsampled`. (3) `bex_first_ms` is measured on the logger's session clock (the analyzer's start mark was the first frame of the process). (4) `frame_p95_ms` / `frame_drop_pct` come from `FrameTiming.totalSpan` (vsync start → raster finish) instead of the ticker interval, on both platforms. (5) Show log, schema still 1: `lconf` (raw `liveConf`) and `np` (R1 NO PULSE 1 / PULSE 0) on `tick` rows, `held:<reason>` rows (throttled 250/100 ms) and `onset` rows (regular onsets); same rows in `tools/eval/run_eval.dart`.
**Why:** 1.0.0+151 field sessions (iPhone 12, 16–116 min): beat_sample stopped at ~3000 s (46–76 % window coverage); 23–37 % of swaps/blocks survived the upload with no scale factor and state changes were dropped; `bex_first_ms` read ~14 h; `frame_p95_ms` read 16.7 while 89 ms frames happened; show-log `conf` sat at 0.85 because `bpmConfidence` is floored at 0.85 while locked.
**Flag / key:** none — telemetry rows only, no show decision changes.
**A/B expectation:** long sessions: `beat_sample` coverage → ~100 %; iOS `frame_p95_ms` no longer constant 16.7 (it now includes build+raster, so values rise on every device); `frame_drop_pct` semantics change from "ticker interval > 33.3 ms" to "frame span > 33.3 ms". A 4 h `events` upload is ~4.4 MB (2.75 KB per `beat_sample`); the largest that has landed so far is 1.9 MB — untested beyond that.
**Revert:** `git revert <sha>` (work/issue-95.md)
**Outcome:** still measuring


### 2026-12-06 — 1.0.0+151: Eval-Compare Gate, GDPR Caller-Role Guard, iOS Native DSP v2 Parity & Control Center Logout (Issue 88)
**What:**
- **Official `make eval-compare` gate (`feat/release-readiness@40856c2` vs `main@b751e7f`):** `Total 64.77 → 64.77 (+0.00) · PASS`, `78/78` tracks `+0.00`, `regressed_tracks: []`, `branch_deterministic: true`, `new_failed_tracks: []`.
- **GDPR `delete_device_data` ownership guard & Storage purge queue (`supabase/20261206_fix_gdpr_storage_delete.sql`, `20261204_all_pending_release_migrations.sql`, `20261128_stage4_rls_and_gdpr.sql`, `bootstrap.sql`, `tools/purge_gdpr_storage.py`, `test/core/privacy_consent_and_gdpr_test.dart`):** Enforced caller role resolution (`v_caller_role` via `request.jwt.claim.role` / `request.jwt.claims` / `current_setting('role', true)`) under `SECURITY DEFINER`, requiring `coalesce(public.crowd_request_device_id(), '') = v_clean` for `anon`/`authenticated` callers; replaced direct `DELETE FROM storage.objects` (blocked by hosted Storage `42501` trigger) with `gdpr_storage_purge_queue` drained via the official Storage HTTP API (`tools/purge_gdpr_storage.py` and `webapp` `POST /api/gdpr-purge`). Also fixed `C:\Crowd\landing\scripts\experience.js` waitlist target from paused `prmnbyscjcwztpurkgda` (`526`) to live `imnamasuyayjhpnujrdj`.
- **Stage 6 iOS native DSP v2 parity & Swift safety (`ios/Runner/AudioReactivePlugin.swift`, `BlePlugin.swift`, `DeviceStatePlugin.swift`, `lib/platform/channels/device_state_channel.dart`):** Added `nb_v2` (71 candidates `60..200` BPM step 2, 400-slot `nbRing`, fractional `nbDelayed`, 3-period comb, `1.25×` winner hysteresis, `nbV2KickMix`, `pllKickPhase`, `nativeSalience`, `bankBpm`, `bankConf`, `nbStableHops >= 188`), spectral whitening (`whiteningPeaks` `0.997` decay, `1e-4` floor), SuperFlux (radius-2 max filter), exact sample-hop `frameMs`, `octaveFixEnabled`/`octaveStickyFrames`, peak-held `onsetVal`, `NSNumber` config parsing, clean `onCancel` teardown, `BlePlugin` serial `peripheralQueue` + stale-peripheral guards, `DeviceStatePlugin` `[String: Any?]` equality fix, and `MissingPluginException` handling in `DeviceStateChannel`.
- **Control Center (`C:\Crowd\webapp`) Logout UX & Production Build (`components/AnalyticsSidebar.tsx`, `app/api/auth/logout/route.ts`):** Added sidebar Sign out button with `signingOut` disabled state and `secure: process.env.NODE_ENV === "production"` cookie clear; verified `npm test` (`22` files / `135` tests), `npx tsc --noEmit` (`0`), and `npm run build` (`26/26` routes, `Middleware 32.5 kB`, exit `0`).
**Why:** Close all remaining non-Play-Store security, DSP eval, iOS native parity, and web ops items before release.
**Flag / key:** No new flags added; iOS capture mirrors existing `native_whitening_enabled`, `native_superflux_enabled`, `nb_v2*`, and `native_octave_*` keys already present in live `dsp_config` row `11`.
**A/B expectation:** iOS captures gain v2 resonator stability, spectral whitening/SuperFlux parity, and thread-safe BLE host advertising; GDPR RPC rejects cross-device anonymous erasure.
**Revert:** `git revert <commit>` (and re-apply prior `delete_device_data` definition if needed).
**Outcome:** `eval-compare` PASS (`64.77 → 64.77`), `verify.py --full` PASS (`flutter analyze` 0 issues, `+2677 ~2` tests green), `webapp` `vitest=0 tsc=0 build=0`, QA re-audit PASS; iOS Swift compilation requires macOS/Xcode (unverified on Windows).

### 2026-12-04 — 1.0.0+151: Release Readiness, Live `1.0.0` Config Floor, Bundled Offline Fallback & Cross-Platform Hardening (Issue 87)
**What:**
- **Eval & live `dsp_config` (`1.0.0`, row `11`):** Evaluated `MS07_CORE` (`mc_enabled=1`, `se_audio_clock=1`, `show_fresh_analyzer=1`, `fe_torch_sync=1`, `fe_no_pulse_off=1`) vs `MS07_DH` (`+ bl_dh_rate=1`) on the 78-track corpus (`eval.py`) and phone traces (`field_eval.py`). `MS07_CORE` matched baseline `64.77` (`0.00` worst delta, `deterministic=True`, `0` freezes / `0.988–0.996` `on_grid` on field traces), whereas `MS07_DH` regressed 3 tracks > 2.0 pts (up to `-9.29`). Inserted live `dsp_config` row `11` (`min_app_version='1.0.0'`, `240` keys), deactivated row `10`, and pulled `tools/eval/config/1.0.0.json` (`240 keys (v2 only)`).
- **Bundled offline fallback (`assets/dsp_config_default.json`, `lib/core/dsp_config_v2.dart`, `lib/core/supabase_service.dart`, `pubspec.yaml`, `test/core/dsp_config_v2_test.dart`):** Added `DspConfigV2.parseParamsJson` and `resolveOfflineFallback` plus `_readOfflineDspConfigFallback()` so first-time offline installs receive all 240 tuned keys while preserving HTTP-200 server rollback (`_dspConfigRollbackKey`).
- **Android & privacy hardening (`android/app/src/main/kotlin/com/crowd/lightshow/DeviceStatePlugin.kt`, `android/app/src/main/AndroidManifest.xml`, `assets/privacy_policy.html`, `pubspec.yaml`):** Wrapped `muteForVisualizer`/`unmuteForVisualizer` stream volume & DND calls against `SecurityException`, marked camera/flash `required="false"`, capped legacy `BLUETOOTH`/`BLUETOOTH_ADMIN` at `maxSdkVersion="30"`, removed unused `image_picker`, and updated `assets/privacy_policy.html` to Warm Signal styling and accurate v1.0.0/GDPR disclosures.
- **iOS native parity & compile fixes (`ios/Runner/BlePlugin.swift`, `DeviceStatePlugin.swift`, `AudioReactivePlugin.swift`, `Info.plist`, `Runner.entitlements`, `lib/platform/channels/device_state_channel.dart`):** Fixed stray closing brace in `BlePlugin.swift:114`, handled `muteForVisualizer`/`unmuteForVisualizer`/`isBatteryOptimized`/`requestBatteryExemption`/`hasDndPermission`/`requestDndAccess` in `DeviceStatePlugin.swift`, removed mid-show `restartAudio()` from `setConfig`, added 512-sample `pcmHopBuf` chunking, peak-held OSF emit, `pendingBeatCount = 0` reset, raw RMS parity (removed `* 2.5`), iPad orientations, and multicast/HotspotConfiguration entitlements.
- **Consolidated SQL (`supabase/20261204_all_pending_release_migrations.sql`) + `C:\Crowd\landing` `/join/[code]` + `C:\Crowd\webapp` Stage 5 hardening:** Combined pending Supabase DDL migrations, added `/join/index.html` + `.well-known/*` on `landing`, stripped fake Mesh fallbacks (`lib/meshMetrics.ts`), added fail-closed HMAC auth + `/api/db` service-role proxy, and wired `group_session_id` into `webapp`.
**Why:** Complete all non-Play-Store technical blockers across mobile, remote config, web, and diagnostics before beta/store distribution.
**Flag / key:** `mc_enabled=1`, `se_audio_clock=1`, `show_fresh_analyzer=1`, `fe_torch_sync=1`, `fe_no_pulse_off=1` in live `dsp_config` row `11` (`min_app_version='1.0.0'`).
**A/B expectation:** `Pulse`/`Flow`/`Flash` share `MusicalConductor` silence/pulse composure and `brt_env`, `Flash` stays off in `NO PULSE` and syncs torch in group mode, deterministic audio-clock timelines (`se_audio_clock=1`), fresh `AudioAnalyzer` per show (`show_fresh_analyzer=1`), and zero cold-default fallback on offline `1.0.0` installs.
**Revert:** `tools/cfg_write.sh rollback` (reactivates row `10`) and `git revert <commit>`.
**Outcome:** `verify.py --full` PASS (`flutter analyze` 0 issues, `+2677 ~2` Dart/Flutter tests green); `webapp` `vitest` (`22` files / `135` tests) + `tsc` (`0` errors) PASS; iOS Swift compiles unverified on Windows (structurally audited).

### 2026-11-25 — 1.7.3+150: Fast Multi-Transport Group Discovery, Host Radio Warnings & `BlePlugin.kt` Hardening (Issue 72)
**What:**
- Adaptive Home discovery (`lib/features/home/home_nearby_controller.dart`, `lib/features/home/home_screen.dart`): added `DiscoveryRescanSchedule` (`4 s` bursts for `32 s`, `12 s` steady, `16 s` NAN resubscribe cadence) + tap-to-refresh when in `searching` / `noNetwork`, respecting `RadioCircuitBreaker` and behind kill switch `net_fast_discovery_enabled` (default ON `1`, logged `remote_cfg.nfd` via `AppHealthDiagnostics`).
- Faster host announce & non-destructive refresh (`lib/features/group_mode/group_repository.dart`, `group_controller.dart`): shortened `_announceInterval` (`2 s -> 1 s`) and added `refreshDiscovery({resubscribeNan})` so UDP/BLE/NAN stay alive across rescans without tearing down the room stream.
- Host radio warnings (`lib/features/settings/setup_screen.dart`): subscribed to `GroupRepository.networkWarnings` so `eventErrNanWifiOff` / `eventErrHotspotUnavailable` surface visibly in the show card footer instead of silently showing a dead QR code.
- Android native BLE/Hotspot guards (`android/app/src/main/kotlin/com/crowd/lightshow/BlePlugin.kt`, Android-only; compiles during APK build): serialized `startLocalOnlyHotspot` (`hotspotRequestInFlight`), replaced unbounded `scannedDevices` set with `scannedDevicesAtMs` (`10 s` retry cooldown), and cleared scanner state in `onScanFailed`.
**Why:** Z Fold (`RFCT81MLD2L`) logcat showed slow `20 s` discovery retries, missing host radio warnings on Setup, and `LocalOnlyHotspot IllegalStateException: Caller already has an active LocalOnlyHotspot request` on repeated tries.
**Flag / key:** `net_fast_discovery_enabled=1` (kill switch `0` restores `20 s` rescan interval; parsed in `AppHealthDiagnostics`, arrival = `remote_cfg.nfd`).
**A/B expectation:** Faster peer room discovery on LAN/NAN/BLE and clear host warning when Wi-Fi/Hotspot fails, with zero UI stalls on broken-radio devices.
**Revert:** `git revert <commit>` (or `net_fast_discovery_enabled=0`).
**Outcome:** Pure-Dart & widget tests green via `verify.py`; `BlePlugin.kt` compiles only on APK build (UNVERIFIED until build).

### 2026-11-25 — 1.7.3+149: Dark-Launch `BankVeto` Conflict Backoff, `BpTempoHold` Dead-Zone Guard & Split-Window Octave Coalescing (Issue 71)
**What:**
- `BankVeto` (`lib/audio/bank_veto.dart`, `lib/audio/audio_analyzer.dart`): added conflict-triggered backoff (`bank_veto_cooldown_ms`, clamped `0..60000`, Dart default `0.0`). Records `_lastVetoMs`; when `TempoConsensus` overrides back within `200 ms`, `notifyOverridden(nowMs)` backs `_bankVeto` off for `cooldownMs` and resets `_sinceMs`, stopping 25 Hz `BankVeto <-> TempoConsensus` ping-pong without blocking uncontested octave pull-downs.
- `BpTempoHold` (`lib/audio/bp_tempo_hold.dart`, `lib/audio/audio_analyzer.dart`): added `bph_no_stale_jump` (`>= 0.5`, Dart default `0`), forgetting stale `_goodBpm` after 2 mid-presence (`[bp_hold_low, 0.50)`) bars whose non-harmonic (`!_isHarmonic`) published BPM diverges `> 10%` from `_goodBpm`, plus wired `_bpHold.reset()` on `trackGapFlush` and `_bpHold.adopt()` on `octRel`/`veto`/`tc_consensus` (gated on `noStaleJump`).
- `SessionReport._scanFindings` (`lib/core/session_report.dart`): coalesces monotonic split-2s-window `2×`/`0.5×` midpoint transitions (`[90, 135, 180]`, `[180, 135, 90]`) into one `'low'` octave finding (`dur_s: 4.0`). Always on (telemetry diagnostic only).
**Why:** Field sessions `400428de` (25 Hz `80 <-> 159` ping-pong), `8296450f` (stale remembered BPMs teleporting back whenever presence dipped below `0.25`), and telemetry findings bloated by split-window 2× octave double-counting.
**Flag / key:** `bank_veto_cooldown_ms=0`, `bph_no_stale_jump=0` (dark-launched; parsed by module, not counted in `remote_cfg n`).
**A/B expectation:** Combined `bph_no_stale_jump=1` + `bank_veto_cooldown_ms=10000` eliminates 25 Hz `bank_veto <-> tc_consensus` BPM ping-pongs and stale post-song BPM teleports, lowering `bpm_jump` ping-pong rate; corpus `eval.py`: `67.19 -> 67.54 (+0.35)`, `synth_mus_halftime_140` `+23.76`, `synth_song_23` `-3.79` (note: base was ping-ponging `139.5 <-> 70.0` at 10 Hz; fix holds steady octave with latency `10.35s -> 1.76s`).
**Revert:** `git revert <commit>` (or keep `bank_veto_cooldown_ms=0`, `bph_no_stale_jump=0`).
**Outcome:** Verified offline (`verify.py` + `eval.py` + `field_eval.py`); awaiting owner OK for commit / live A/B.

### 2026-11-24 — 1.7.2+148: Non-Blocking Radio HAL & Full App Health Diagnostics (Issue 70)
**What:**
- Android native offload & HAL guards: moved `WifiManager` lock/status calls (`MainActivity.kt` `CrowdWifiLock`), `WifiAwareManager` queries/attach/close (`WifiAwarePlugin.kt` `CrowdWifiAware`), and `BluetoothAdapter`/`BluetoothLeScanner` calls (`BlePlugin.kt` `CrowdBle`) off the Android UI main thread with `Throwable` protection and main-thread `MethodChannel.Result` posting.
- Pure-Dart `RadioCircuitBreaker` & `AppHealthDiagnostics` (`lib/core/app_health_diagnostics.dart`) + unit tests (`test/core/app_health_diagnostics_test.dart`): tracks `cold_start_ms`, `bootstrap_ms`, `first_frame_ms`, non-visualizer Home/UI `ui_p95_ms`/`ui_jank_pct`, and per-probe latencies/errors/timeouts/stalls/breaker trips for `wifi_lock`, `nan`, and `ble`.
- Wired timeouts + circuit breaker into `NetworkLockService`, `WifiAwareChannel`, `BleChannel`, `HomeScreen._autoRescan`, `HeroBackground` (auto-pauses gradient animation when `uiDegraded`), `main.dart`, `VisualizerScreen`, and `SessionReport.compute` (`app_sessions.report.app_health` + `system` check upgrade).
- Surfaced App Health (`app_health`) in `C:\Crowd\webapp` (`lib/types.ts`, `lib/plainDiagnostics.ts`, `PlainDiagnosisBanner.tsx` panel 5) alongside Korak 1 scale RPCs (`webapp_scale_show_quality_migration.sql`) and `show_logs` timeline viewer.
**Why:** Devices with damaged/wedged Wi-Fi or Bluetooth hardware (e.g. Samsung Z Fold4) stalled the main thread on startup and every 20 s Home discovery rescan, while Home UI jank, slow cold starts, and native HAL failures were invisible in telemetry.
**Flag / key:** `app_radio_breaker_enabled=1` (default ON), `app_home_anim_jank_guard=1` (default ON), `app_radio_stall_ms=400`, `app_radio_breaker_cooldown_ms=60000` (all kill-switchable via remote config).
**A/B expectation:** Eliminates UI main-thread freezes on dead-radio devices; `app_sessions.report.app_health` exposes `cold_start_ms`, `ui_p95_ms`, `ui_jank_pct`, and `probes.{wifi_lock,nan,ble}` across every device in the fleet.
**Revert:** `git revert HEAD` (and/or `app_radio_breaker_enabled=0`, `app_home_anim_jank_guard=0`).
**Outcome:** Pending APK build & device verification (non-AudioReactivePlugin `.kt` edits compile only during APK build).

### 2026-11-23 — 1.7.2+148: Raise `aa_dwell_bypass_conf` to `0.88` (Tempo Glitch Suppression)
**What:**
- Raised `aa_dwell_bypass_conf` from `0.78` to `0.88` in live `dsp_config` row 10 and synced `tools/eval/config/1.7.2.json`.
**Why:** In 56-min quiet-room session `400428de` (`avg_bpm_conf = 0.83`), transient 2-second BPM glitches (`144 -> 80 -> 142`, `136 -> 92 -> 139`) bypassed `TempoDwell` (`kPlainDwellMs = 2500 ms`) because `0.83 >= 0.78`, producing 59 `bpm_jump` findings (`tempo: fail`). Raising the bypass threshold to `0.88` (still safely below the `0.90` `detectConfigConflicts` ceiling) requires 2.5 s confirmation before non-alias tempo changes take effect.
**Flag / key:** `aa_dwell_bypass_conf=0.88` in live `dsp_config` row 10.
**A/B expectation:** `bpm_jump` findings drop sharply in long steady sessions while real track transitions still settle within `<= 4 s`.
**Revert:** `tools/cfg_write.sh set aa_dwell_bypass_conf=0.78` and `git revert HEAD`.
**Outcome:** Pending field verification.

### 2026-11-21 — 1.7.2+148: Offline/No-Wi-Fi Device Testing Support (Tethering Group Mode & USB Supabase Sync) (Issue 69)
**What:**
- Updated `ConnectivityChecker` (`lib/core/connectivity_checker.dart`): recognized Bluetooth PAN (`bt-pan`, `bnep*`) and USB tethering (`rndis*`, `usb*`) private IPv4 interfaces in `hasWifiNetwork()`, while strictly excluding cellular (`rmnet*`, `ccmni*`, `pdp*`), and added `/24` directed subnet broadcast helpers (`localSubnetBroadcasts()`).
- Updated `GroupRepository` (`lib/features/group_mode/group_repository.dart`): refreshes active `/24` subnet broadcast addresses and transmits UDP broadcasts to both `255.255.255.255` and active local `/24` subnet broadcast addresses (`x.y.z.255`).
- Updated `SupabaseOutbox` (`lib/core/supabase_outbox.dart`), `SupabaseService` (`lib/core/supabase_service.dart`), and `VisualizerScreen`: added test-only `outbox_keep_local` flag (armed from `probe_on` at `SupabaseService.init()`, `_dir()`, and remote config apply) to place the outbox in Android external app files for ADB access, and queued failed `upsertShowLog()` calls in `SupabaseOutbox`.
- Added `tools/device/usb_sync.py` (`push-config`, `pull-upload [--dry-run]`) and unit tests (`test/core/connectivity_checker_test.dart`, `test/core/supabase_outbox_test.dart`, `test/features/group_mode/group_repository_test.dart`, `tools/device/test_usb_sync.py`).
**Why:** Enable solo and group testing on test devices with failed Wi-Fi/NAN hardware (e.g. Samsung Galaxy Z Fold4 over Bluetooth PAN / USB RNDIS tethering and ADB USB upload) with zero impact on production users.
**Flag / key:** `outbox_keep_local=1` in device-only `probe_on` (off by default; production devices never create `probe_on`).
**A/B expectation:** Tethered devices without Wi-Fi can toggle Public show and exchange UDP broadcasts across `/24` tethering subnets; offline sessions queue `app_sessions`, `beta_dsp_log`, `beta_beat_events`, and `show_logs` into external storage and upload cleanly via `usb_sync.py pull-upload`.
**Revert:** `git revert HEAD`
**Outcome:** Pending device verification.

### 2026-11-21 — 1.7.2+148: Charcoal UI Unification, No-Swipe Visualizer & Config Sync (Issue 68)
**What:**
- Unified dark theme tokens (`lib/common/app_colors.dart`, `lib/common/crowd_tokens.dart`) from navy to warm charcoal (`#161513` / `#1D1B18` / `#2B2824`), aligned `cardFill => optionCard`, and simplified `AudioPage` containers (`lib/features/home/widgets/home_pages.dart`).
- Simplified `EffectCard` (`lib/features/settings/setup_cards.dart`) to static preview snapshots (`_stillT`) and cleaned up the invite QR modal (`lib/features/settings/setup_screen.dart`).
- Removed horizontal swipe effect cycling from `VisualizerScreen` and `VisualizerIntroOverlay` (`lib/features/visualizer/visualizer_screen.dart`, `lib/features/visualizer/visualizer_intro_overlay.dart`).
- Enabled `net_wifi_locks_enabled=1` in live `dsp_config` row 10 and synced `tools/eval/config/1.7.2.json` (`235` keys, `v2_only=true`).
**Why:** Prevent accidental effect switches while holding phones during live shows, unify the dark/light UI palette, activate Android low-latency + high-perf Wi-Fi locks (`NetworkLockService`) for group sync testing, and eliminate config drift between `1.7.2.json` and live `dsp_config` row 10.
**Flag / key:** `net_wifi_locks_enabled=1` (group show Wi-Fi locks); `tools/eval/config/1.7.2.json` synced to live row 10.
**A/B expectation:** Zero accidental effect switches during shows; lower/more consistent group sync latency (`sync_off_ms`, `sync_stale_pct`) on Android devices in Wi-Fi/NAN group shows.
**Revert:** `git revert HEAD` and `tools/cfg_write.sh set net_wifi_locks_enabled=0`.
**Outcome:** Pending field verification.

### 2026-11-17 — 1.7.2+148: Quiet-Room Calm/Stride Stability & Accurate Diagnostics (Issue 67)
**What:**
- Fixed `SwapEffect` (`lib/features/visualizer/visualizer_effects.dart`):
  - `_calmEnergyThresh` entry/exit hysteresis: requires 45 frames when `BeatConfidence.locked` (`bpmConfidence >= 0.72`), decays `-4` on locked bass-backed beats, holds calm for at least `2500 ms` (`_calmEnergyEnteredMs`) unless drop or sharp energy spike (`+0.22`) arrives, and emits `calm_on`/`calm_off` telemetry transitions (`src: 'energy'`).
  - `liveNbEdge` adaptive OSF floor: replaces hardcoded `0.30` with `(onsetThreshold * 0.85).clamp(0.18, 0.30)` or `gatedOnset >= 0.45` so quiet-room beats are not blocked by `hd`.
- Fixed `SessionReport` (`lib/core/session_report.dart`):
  - Excluded pulse-only refractories (`swp_rf`, `rfp`) from `top_block_reason` so `rhythm` always reports the real colour blocker (`b_gap`, `calm`, `hd`).
  - Scaled `consistency` (`chgPerMin`, `calmPerMin`) and `tempo` (`warnJumps`, `failJumps`) thresholds by `activeMin` and corrected the `>= 80%` dominant-stride wording.
- Fixed `webapp` (`plainDiagnostics.ts`, `findings.ts`, `PlainDiagnosisBanner.tsx`, `AnalysisTab.tsx`):
  - Fixed off-by-one `sgap` indexing (`extractSgap4` mapping `[1..5+]` for 6-element histograms).
  - Excluded `swp_rf`/`rfp` from colour blockers across cards, `findings.ts`, and `VisualCadenceCard`.
  - Fixed `VisualCadenceCard` `ev_s`/`ev_beat` keys, percentage-based `dropped_beats`, rate-based `bpm_jumps`, and 5-column desktop grid in `PlainDiagnosisBanner.tsx`.
- Updated live `dsp_config` row 10: `calm_energy_thresh=0.14`, `bl_prefer_stride_2_min_bpm=55.0`.
**Why:** Quiet multi-hour field tests (`7a6f43e8`, `815f8898`, `60b13b3c`, `rms=0.025..0.042`) revealed `_isCalmEnergy` flapping `2 <-> 4` every ~2s (134 transitions in 2h, unlogged as `calm_toggles`), `hd` blocking quiet beats, `swp_rf` misreported as top colour blocker, and off-by-one `sgap` rendering in the webapp.
**Flag / key:** `calm_energy_thresh=0.14`, `bl_prefer_stride_2_min_bpm=55.0`, `bl_prefer_stride_2=1.0`, `calm_enabled=0.0`.
**A/B expectation:** `stride_changes` drops from `~1.1–1.4/min` to `<0.2/min` in quiet rooms (`rms 0.025–0.04`); `dropped_beats_pct` drops from `12–14%` to `<5%`; webapp displays true stride-2 % (~90–95%) and real colour blockers.
**Revert:** `git revert HEAD`
**Outcome:** Pending field verification.

### 2026-11-15 — 1.7.2+147: Consistent Stride-2 Cadence & Piano-Over-Beat Stability (Issue 66)
**What:**
- Fixed `BarCadence._onBeat` (`lib/audio/bar_cadence.dart`): when exiting `calm` (`_wasCalm && !calm`), restore `strideOverride` when `sectionStride && strideOverride != null` instead of resetting `_stride` to `_tempoStride` (`1`), which had caused 14-swap bursts of 1-beat (`480 ms`) flipping after every `calm_off`.
- Fixed `SwapEffect` (`lib/features/visualizer/visualizer_effects.dart`):
  - `sectionStrideOverride` respects `_barCadence.preferStride2` so `sl_dyn` DROP never forces a mid-song drop to stride 1.
  - `_commitUnifiedSwap` uses `effBpm = a.bpm > 0 ? a.bpm : a.dartBpm` and enforces `strideMult = 1.35` whenever `_barCadence.preferStride2 && effBpm >= preferStride2MinBpm` (including during `fast_start` `fs`), eliminating startup `A -> B -> A` 1-beat flip-backs.
  - `_calmEnergyThresh` resets on bass/kick hits (`bassSum >= 0.45`) and decays inter-beat troughs (`_calmEnergyFrames -= 2`) so piano melodies over a locked drum beat never accumulate false calm frames.
- Added **Stride Consistency (`consistency`)** check (`stride_changes`, `calm_toggles`, `dominant_stride`, `dominant_stride_pct`) to `SessionReport` (`lib/core/session_report.dart`) and `webapp` (`lib/plainDiagnostics.ts`).
- Updated live `dsp_config` row 10 (`bl_prefer_stride_2=1.0`, `se_density_cadence=0.0`, `sl_dyn=0.0`, `calm_enabled=0.0`, `calm_energy_thresh=0.22`, `se_fire_lead_ms=70.0`, `se_color_anchor_fold_ms=600`, `vocal_filter_enabled=1.0`, `bex_hold_max_ms=5000.0`).
**Why:** Field session `e776b9a1-8743-4e43-954c-e053473b4c74` (`1.7.2+146` on `SM_G780G`, 125 BPM piano+beat track) swapped on every single beat (`460 ms`) during startup (`t = 4..13s`) before switching to stride 2 (`t = 14..33s`), and then toggled `calm_on`/`calm_off` 23 times (`PulseState` clarity dipping to `0.25..0.33` on piano chords) with 15 `sl_stride_chg` flips (`sgap = [0, 49, 43, 7, 17, 72]`).
**Flag / key:** `bl_prefer_stride_2=1.0`, `calm_enabled=0.0`, `calm_energy_thresh=0.22`, `se_density_cadence=0.0`, `sl_dyn=0.0`.
**A/B expectation:** `stride_changes` drops from 15 to 0–1 per song; `calm_toggles` drops from 23 to 0 on drum-backed piano songs; `dominant_stride_pct` rises from 23 % to ≥85 % (stride 2 held from the very first beat).
**Revert:** `git revert HEAD`
**Outcome:** Verified with `verify.py` and `vitest` (131/131).

### 2026-11-15 — 1.7.2+146: Commercial Cadence, Calm/Brightness Alignment & Self-Diagnosing SessionReport (Issue 65)
**What:**
- Restored SPEC-compliant cadence and calm behaviour in `dsp_config` row 10 and `tools/eval/config/1.7.2.json` (`bl_prefer_stride_2=0`, `bl_accent_cadence=0`, `calm_enabled=1`, `brt_decay_enabled=0`, `vsg_enabled=0`, `se_rms_gate_enabled=1`, `bl_symmetry_guard=1`, `aa_tempo_dwell_enabled=1`, `aa_dwell_bypass_conf=0.78`, `bex_hold_max_ms=4000`, `tc_agree_ms=4000`).
- Fixed `SwapEffect` (`visualizer_effects.dart`): `_calmBlocks` `pulseHolds` now includes `_isCalmEnergy` so colour holds during mid-loudness drumless breaks; `_commitUnifiedSwap` gates `b_gap` behind `_barLock && _barCadence.symmetryGuard` with `strideMult = 0.70` on stride 1.
- Fixed `VisualizerScreen` (`visualizer_screen.dart`): moved `BetaTelemetryService.onVisualBrightness(value)` to `_writeBrightness` (pure screen brightness without colour luminance mixing); wired `eff.calmBrightnessScale` into `_updateAutoBrightness`; read `deviceGrade` before first `await` in `_closeSession`; passed `sessionEvents` and `remoteConfig` to `SessionReport.compute`.
- Fixed `BetaTelemetryService` (`sync_degraded` from `_snapshots` + unflushed `sync_stale`), `SessionEventLogger` (`logSwapBlocked` 100 ms throttle across alternating reasons), and `SupabaseService` (`'beat_sample'` added to `_protectedEvents`).
- Added self-diagnosing `checks` (4 plain-language Slovenian traffic-light checks) and `detectConfigConflicts` (`config_warnings`) to `SessionReport`, mirrored in `webapp` (`PlainDiagnosisBanner.tsx`, `plainDiagnostics.ts`, `sessionEvents.ts`, `findings.ts`).
**Why:** Live `dsp_config` overrides from 1.7.0+140..144 had degraded the 7-track golden eval corpus to `70.17` (`FAIL 7/7`), while `SessionReport` in production lacked `sessionEvents`/`remoteConfig` and the webapp did not parse 1.7.x swap tags (`bl`, `blh`, `cm`, `wk`, `fs`), block codes (`b_gap`, `calm`, `hd`, `sil`), or `sgap` stride histograms.
**Flag / key:** `dsp_config` row 10 verified for `1.7.2+146`.
**A/B expectation:** Golden corpus score `91.17 / 100` (`FAIL 0/7, deterministic=True`); stride-1 cadence on songs 75–142 BPM, smooth brightness breathing in NO PULSE, fast song-transition adaptation (≤5 s), and self-diagnosing traffic-light checks in every session report.
**Revert:** `git revert HEAD`
**Outcome:** Verified with `verify.py` (0 analyze issues, 778 tests green), `eval.py` (`91.17, FAIL 0/7`), and `adversarial-reviewer` PASS.

### 2026-11-14 — Commercial-Grade Telemetry: Anomaly Triggers, Visual/Sync Channels & Score Alignment (Issue 64)
**What:**
- Expanded `BetaTelemetryService.decideTier` / `_anomalyReasons` to trigger `tier 1` heavy uploads on `bpm_jumps` (≥3 consecutive 2-s jumps or ≥5 findings), `cadence_drop` (`dropped_beats_pct >= 0.25`), and `sync_degraded`.
- Added 2-s visual luminance (`brt_min`, `brt_avg`, `brt_max` via `onVisualBrightness` in `swap.drawGate`) and group sync (`sync_off_ms`, `sync_stale_pct` via `onSyncSample` in 4 Hz client ticker) into `beta_dsp_log.summary` JSONB (zero SQL migration).
- Updated `SessionReport._qualityScore` to penalize `dropped_beats_pct > 5%` (up to -15 pts when `sgap_total >= 5`) and non-octave `bpm_jump` findings ≥3 (up to -10 pts).
- Updated `webapp/lib/scoring/dspPoints.ts` (`DspPoint`) to parse `brtMin`, `brtAvg`, `brtMax`, `syncOffMs`, `syncStalePct`.
**Why:** Commercial-scale sampling would otherwise drop `beta_dsp_log` for sessions with broken cadence, tempo jumps, or group drift, while `_qualityScore` could still report 90+ and the webapp lacked 2-s brightness and sync offset series.
**Flag / key:** Read-only telemetry & scoring alignment (zero runtime DSP/visual behaviour change).
**A/B expectation:** Automatic `tier 1` capture on `cadence_drop`, `bpm_jumps`, and `sync_degraded`; accurate session scores and 2-s brightness/sync curves in webapp.
**Revert:** `git revert HEAD`
**Outcome:** Verified with `flutter analyze --no-pub` (0 issues), 40/40 Dart telemetry tests green, and `webapp` `tsc --noEmit` + 131/131 Vitest tests green.

### 2026-11-12 — Visual Cadence Telemetry: Dropped Beat Accounting & Block Reason Aggregation (Issue 63)
**What:**
- Aggregated `sgap` histogram across all `beat_sample` windows in `SessionReport._computeVisual`, exposing `sgap_total`, `dropped_beats` (gaps ≥3 beats), `dropped_beats_pct`, and `stride2_pct`.
- Aggregated session-wide block reasons map `blocks` (`{'hd': n, 'pg': n, 'rf': n, ...}`) and identified `top_block_reason`.
- Added `cadence_drop` finding scanner in `SessionReport._scanFindings` for windows with ≥2 dropped swaps and ≥25% cadence drop, attaching block diagnostics.
- Harmonized webapp telemetry (`webapp/lib/types.ts` and `webapp/components/analytics/FindingsTab.tsx`) with `cadence_drop` label and typing.
- Added deterministic unit tests in `test/core/session_report_test.dart`.
**Why:** Rock and dense acoustic passages can cause missed visual swaps due to guitar distortion suppressing percussive onsets or phase guards. Previously, `SessionReport` only reported averaged medians and `swap_drought` only fired after 6+ seconds of total silence, leaving dropped beats invisible in session-level telemetry.
**Flag / key:** Telemetry aggregation in `SessionReport` (read-only diagnostics, zero runtime audio DSP change).
**A/B expectation:** Instant visibility into dropped beats and block reasons in webapp reports across all fleet devices.
**Revert:** `git revert HEAD`
**Outcome:** Verified with `dart analyze lib/` (0 issues) and full `session_report_test.dart` (31/31 passed).

### 2026-11-12 — 1.7.1+145: Wi-Fi Aware Alignments (iOS WiFiAwareServices Dictionary, Apple Entitlements & Android 14+ Aware Pairing Detection) (Issue 62)
**What:**
- Corrected iOS `WiFiAwareServices` in `Info.plist` from a flat array to Apple's official dictionary schema mapping `_crowd-sync._udp` with `Publishable` and `Subscribable` sub-dictionaries.
- Created `ios/Runner/Runner.entitlements` with `com.apple.developer.wifi-aware` entitlement (`Publish`, `Subscribe`) and wired into `project.pbxproj` build configurations (Debug, Profile, Release).
- Added `isAwarePairingSupported()` check in `WifiAwarePlugin.kt` for Android 14+ (API 34+) to detect whether the underlying chipset supports NAN 4.0 pairing, exposed through `buildStateMap()` and Dart `WifiAwareState.isAwarePairingSupported`.
- Bumped app version to 1.7.1+145 in `pubspec.yaml`.
**Why:** Apple recently published official developer documentation for the Wi-Fi Aware framework (`developer.apple.com/documentation/wifiaware`), requiring a structured dictionary in `Info.plist` and explicit capability entitlements. Concurrently on Android, exposing `isAwarePairingSupported` provides visibility into OEM Wi-Fi driver capabilities for NAN 4.0 pairing.
**Flag / key:** `dsp_config` row 10 verified for 1.7.1.
**A/B expectation:** Clean entitlement and service registration on iOS; zero regressions in group mode connection or state reporting.
**Revert:** `git revert HEAD`
**Outcome:** Clean `flutter analyze --no-pub` (0 issues), all unit tests green, `cfg_write.sh check` complete.

### 2026-11-11 — 1.7.0+144: Freeze Proven Cadence, Vocal/Melody Rejection & Tempo Dwell Stability (Issue 61)
**What:**
- Freeze stable stride-2 rhythmic baseline (`bl_prefer_stride_2 = 1.0`, `se_color_anchor_fold_ms = 600`, `se_fire_lead_ms = 70.0 ms`).
- Prevent artificial tempo collapses to 60–88 BPM during fast/dance songs: raised `htg_min_bpm = 185.0`, `htg_hold_ms = 8000.0`, and `bex_hold_max_ms = 20000.0`.
- Enable broadband percussive filtering: `vocal_filter_enabled = 1.0` heavily suppresses (by 90%) narrow-band melody, keyboard, and vocal transients (< 2 bands) from corrupting the beat detector.
- Enforce intra-song tempo stability: enabled `tdw_alias_require_dwell = 1` and `aa_tempo_dwell_enabled = 1.0` so tempo holds steady through drumless breaks and acoustic passages.
**Why:** Across 10 device sessions (>7.4 hours on Galaxy S20 FE), `HalfTempoGuard` was repeatedly cutting fast tempos in half mid-song, causing 2-second visual freezes on clear beats followed by sudden bursts. Concurrently, piano/keyboard solos triggered erratic swaps due to unsuppressed narrow-band onsets. These changes stabilize tempo hold, reject melody onsets, and achieved score 90–92 across 46-minute field tests.
**Flag / key:** `htg_min_bpm=185.0`, `htg_hold_ms=8000.0`, `bex_hold_max_ms=20000.0`, `vocal_filter_enabled=1.0`, `tdw_alias_require_dwell=1`, `aa_tempo_dwell_enabled=1.0` in `dsp_config` row 10.
**A/B expectation:** Effective lock >= 98.5%, swaps/min steady at 55–65, 0 freeze escapes, zero dropouts on keyboard passages.
**Revert:** `tools/cfg_write.sh set htg_min_bpm=140.0 htg_hold_ms=3000.0 vocal_filter_enabled=0.0 tdw_alias_require_dwell=0`
**Outcome:** Kept. Shipped as 1.7.0+144 frozen release.

### 2026-11-11 — 1.7.0+143: Proven Build 140 Baseline Restoration & Clean Telemetry (Issue 61)
**What:**
- Restored pure, proven `1.7.0+140` audio and tempo architecture in `AudioAnalyzer` and `TempoDwell`:
  - Removed artificial `_bexLastStableBpm` harmonic keeper from `AudioAnalyzer` that trapped tracks in 85 <-> 170 / 127 BPM alias ping-pong loops.
  - Restored clean BEX decision persistence (no artificial forcing to `stable: false` on intermediate ticks).
  - Restored clean, unhindered `TempoDwell` bypass logic without premature lock-in.
- Retained proven 140 timing and phase snap: `se_fire_lead_ms = 70.0`, `se_lead_target_early_ms = 90`, and full `BarCadence` phase snap (`g = 1.0`).
- Retained silence-aware telemetry reporting in `SessionReport` (`locked_pct` filters out silent pauses, post-silence grace).
**Why:** Field telemetry across 6.5 hours of testing on `1.7.0+142` showed that while session `#636ef6df` achieved a stellar Score of 93 with 0 jumps, session `#cc28b491` suffered from 81 ping-pong jumps caused by the `_bexLastStableBpm` harmonic keeper fighting genuine detector transitions. Restoring the clean 140 DSP pipeline eliminates harmonic trapping while keeping clean 70 ms responsiveness.
**Flag / key:** `se_fire_lead_ms=70.0`, `se_lead_target_early_ms=90`, `tdw_alias_require_dwell=0` in `dsp_config` row 10.
**A/B expectation:** Elimination of alias ping-pong loops, rock-solid lock and crisp 70 ms visual timing.
**Revert:** `git revert HEAD`.
**Outcome:** Verified with `flutter analyze --no-pub` (0 issues) and full test suite pass.

### 2026-11-10 — 1.7.0+142: Crisp Rhythm Alignment, Immediate Tempo Responsiveness & Robust 6% Alias Blocking (Issue 60)
**What:**
- Restored punchy visual fire lead to `70.0 ms` (`se_fire_lead_ms: 70.0`, `se_lead_target_early_ms: 90`) in live `dsp_config` row 10, perfectly compensating for Android display pipeline and OLED frame presentation latency so flashes hit synchronously with acoustic speaker beats.
- Restored agile tempo adaptation by disabling `tdw_alias_require_dwell: 0`, eliminating the sluggish 6.0 s freeze when changing tracks or adapting to rhythm changes.
- Restored full-strength phase snap alignment (`1.0`) in `BarCadence.dart` during calm passages, stopping phase error drift and ensuring swaps land crisply on the beat (`off_p50` target < 100 ms).
- Added `tc_alias_tol = 0.06` (6%) in `TempoConsensus` (`lib/audio/tempo_consensus.dart`), permanently preventing `3:2` (e.g. `88 <-> 133` BPM) estimator wobble from triggering alias consensus overrides, while keeping unison detector agreement tight (`tc_tol = 0.04`).
**Why:** Field telemetry across 4.7 hours of testing on `1.7.0+141` (`SM-G780G`) showed that reducing fire lead to 45 ms delayed flashes by 25 ms behind speaker kicks, `tdw_alias_require_dwell=1` caused 6-second sluggish lag on track transitions, and damped phase snap increased swap-to-beat error (`off_p50`) to 115.4 ms.
**Flag / key:** `se_fire_lead_ms=70.0`, `se_lead_target_early_ms=90`, `tdw_alias_require_dwell=0`, `tc_alias_tol=0.06` in `dsp_config` row 10.
**A/B expectation:** Instant visual synchronization with acoustic beat kicks, nimble tempo adaptation on song transitions, and elimination of 3:2 alias ping-pong.
**Revert:** `tools/cfg_write.sh set se_fire_lead_ms=45.0 se_lead_target_early_ms=55 tdw_alias_require_dwell=1 tc_alias_tol=0.04` and `git revert HEAD`.
**Outcome:** Verified with `flutter analyze --no-pub` (0 issues) and 100% of unit tests green.

### 2026-11-10 — 1.7.0+141: Metrical Alias Elimination, Timing Lead Calibration & Silence-Aware Diagnostics (Issue 60)
**What:**
- Eliminated rapid `3:2` / `2:3` / `2:1` / `1:2` metrical-alias `bpm_jump` ping-ponging across `BeatExplanation`, `AudioAnalyzer`, `TempoDwell`, `TempoConsensus`, and `BpTempoHold`:
  - `BeatExplanation.best(nowUs)`: evicts stale attacks older than `_windowUs` when the attack stream pauses (`nowUs - _events.last > _windowUs ~/ 2`).
  - `AudioAnalyzer`: updates `_bexHeldBpm` only on fresh 250 ms BEX decisions so intermediate 20 ms frames do not overwrite downstream overrides; folds out-of-range BEX candidates (`< minBpm * 0.90` or `> maxBpm * 1.03`) by whole octaves into `[minBpm, maxBpm]`; preserves `_bexLastStableBpm` across `bex_hold_max_ms` expiry so fallback readings on `2x, 0.5x, 3:2, 2:3` harmonics fold back to the song tempo; updates `_bpHold.adopt(...)` on downstream overrides.
  - `TempoDwell`: promotes `_committedEarned = true` after 2.5 s of steady tracking within `±8%` so steady songs earn full 6.0 s alias protection; requires `conf >= bypassConf` on the challenger itself and enables `tdw_alias_require_dwell = 1` in live config.
- Calibrated visual fire lead in live `dsp_config` row 10 (`se_fire_lead_ms: 70.0 -> 45.0`, `se_lead_target_early_ms: 90 -> 55`) to eliminate the `-54.9 ms` early `goff` bias measured across 40,646 beats in `1.7.0+140`.
- Damped `BarCadence` phase snap gain (`0.5` instead of `1.0`) during `calm` passages to prevent harsh phase twitches on quiet/acoustic music.
- Updated `SessionReport._computeLockQuality` to exclude silent windows (`silent_pct > 0.50` or `rms_db < -35 dBFS`), matching the webapp's active-window filter, and added a 1-window post-silence warmup grace on `bpm_jump`.
**Why:** Field telemetry from `1.7.0+140` (10 sessions, 12.9 hours, 40,646 beats on `SM-G780G`) showed `[CRITICAL] BPM jump` in 8/10 sessions caused by 2–12 s metrical alias flapping (`100 <-> 150`, `100 <-> 66`, `138 <-> 211`), a `-54.9 ms` early `goff` timing bias from 70 ms lead over-compensation, and a false `Low lock stability` warning on session `#dcab47fa` due to silent windows being averaged into `effective_lock_pct`.
**Flag / key:** `se_fire_lead_ms=45.0`, `se_lead_target_early_ms=55`, `tdw_alias_require_dwell=1` in `dsp_config` row 10.
**A/B expectation:** `bpm_jump` rate drops from 3–19/min to near 0 (only genuine non-harmonic track changes); mean `goff` shifts from `-55 ms` into the `0..-25 ms` target band; silent idle time no longer triggers false lock-stability warnings.
**Revert:** `tools/cfg_write.sh set se_fire_lead_ms=70.0 se_lead_target_early_ms=90 tdw_alias_require_dwell=0` and `git revert HEAD`.
**Outcome:** Verified with `flutter analyze --no-pub` (0 issues) and unit tests green.

### 2026-11-08 — 1.7.0+140: Dynamic Breathing Hold-Dimming, Swap-Lift Brightness & Calm Tempo Adaptation (Issue 59)
**What:**
- Introduced dynamic breathing hold-dimming and swap-lift model (`lib/features/visualizer/brightness_breathing.dart`, `BrightnessBreathing`):
  - While holding a color, screen brightness gradually and imperceptibly decays downward towards a darker floor (exponential decay with `tauMs ≈ 2500 ms`), simulating organic musical breathing ("kot da diha in spotoma").
  - On each color swap edge, brightness jumps cleanly back up to the base target calculated from tempo & energy, completely masked by the eye's chromatic and saccadic transition ("najvecji razmik v svetlobi se lahko zgodi ko se zamenjajo barve ker se ne opazi").
  - Fast tempos (short holds) naturally maintain high brightness (>90%), while slow tempos and quiet passages dim deeper, producing dramatic dynamic contrast on the next beat hit.
  - Fully dark-launched behind remote config `brt_decay_enabled` (default 0.0, clamped `brt_decay_tau_ms` 800..8000, `brt_decay_depth` 0.05..0.60).
- Added quiet acoustic passage calm stride adaptation in `SwapEffect` (`lib/features/visualizer/visualizer_effects.dart`):
  - When `calm_energy_thresh > 0` (remote config, default 0.0, clamped 0.0..0.80) and music energy is low with low bass (e.g. solo acoustic piano / Peter Bence), engages `_calmNow`.
  - Widens `BarCadence` stride to 4 (calmStride) and suppresses rapid keystroke flurries via `_calmBlocks`.
  - When energy returns above threshold (+ 0.12) or on drop edge, exits calm back to stride 2.
  - Lowers `jumpAllowed` confidence threshold during calm mode (to 0.50) so the clock can adapt to slower rubato tempos.
**Why:** User tested build +139 with solo piano music (Peter Bence) and observed that during quiet/calm sections, the visualizer kept swapping on every keystroke transient instead of following the slower tempo, and screen brightness jerked with different lightness levels making colors look like unintended different shades.
**Flag / key:** `brt_decay_enabled`, `brt_decay_tau_ms`, `brt_decay_depth`, `calm_energy_thresh`.
**A/B expectation:** Smooth organic breathing brightness during color holds with zero visible shade twitching; dramatic dynamic contrast on beats/drops; relaxed 4-beat cadence during quiet/piano sections without keystroke over-triggering.
**Revert:** `tools/cfg_write.sh set brt_decay_enabled=0.0 calm_energy_thresh=0.0`
**Outcome:** Verified with `flutter analyze --no-pub` (0 issues), 100% of unit tests green.

### 2026-11-07 — 1.7.0+139: Rhythmic Pillar Cadence (Stride 2) & Telemetry Octave Loop Elimination (Issue 58)
**What:**
- Set `bank_veto: 0.0` in live Supabase `dsp_config` row 10 and `tools/eval/config/1.7.0.json`, permanently stopping the catastrophic 50 Hz frame-by-frame octave fight between `BankVeto` (80.0 BPM) and the primary tempo estimator (157.5 BPM).
- Set `bl_prefer_stride_2: 1.0` in live Supabase row 10, enforcing a deliberate stride-2 cadence (swapping every 2nd beat, on beats 1 and 3) for all standard dance, pop and EDM tracks (≥ 75 BPM). Stops the visualizer from swapping into "empty air" on unaccented in-between beats (beats 2 and 4).
- Added 2-second rate-limiting on `bank_veto` and `bpm_jump` logging in `visualizer_screen.dart`, ensuring anomalous tracks can never flood the event logger and trigger the 5000 event cap.
**Why:** User reported that the visualizer was still sometimes swapping into "empty air" on weak in-between beats, and the webapp showed "Event cap (5000) reached at 15:43 — events after this point were dropped". Inspection of session `82263b88` revealed `BankVeto` and `BPM` were oscillating at 50 Hz, logging hundreds of `bank_veto` and `bpm_jump` events per second and destabilizing the grid flywheel.
**Flag / key:** `dsp_config` row 10 (`bank_veto=0.0`, `bl_prefer_stride_2=1.0`), `visualizer_screen.dart` `_lastBankVetoLogMs` and `_lastBpmJumpLogMs` 2s throttle.
**A/B expectation:** Clean, musical swaps locked to the rhythmic pillars (beats 1 and 3); zero swapping in empty air; total session events drop from >5000 down to ~500–800, never hitting the event cap.
**Revert:** `git revert HEAD`
**Outcome:** Verified with `flutter analyze --no-pub` (0 issues), all unit tests passing.

### 2026-11-07 — 1.7.0+138: Smooth Brightness Dynamics, Drop Headroom Burst & Pure 2-Color Solid Swaps (Issue 57)
**What:**
- Set `se_pulse_gain: 0.0` in live Supabase `dsp_config` row 10 and `tools/eval/config/1.7.0.json`, permanently eliminating the frame-by-frame brightness pulse in `SwapEffect.paint` that washed out colors into pastel/whitish shades on beat hits ("trzne z drugo svetlostjo in izgleda kot da so drugi odtenki").
- Connected musical drop dynamics and breakdown dimming directly into `_updateAutoBrightness` under `_brtEnv`:
  - When musical intensity/beat presence falls (breakdowns, builds before drops), screen brightness smoothly dims closer to the floor (`0.35 + 0.65 * envFactor`), creating rich atmospheric contrast ("pridropu da se spusti na temnejso").
  - On musical drop hits (`audio.isDropEdge`), arms a +18% ceiling boost (`effCeiling = min(ceiling + boost, 0.95 * _maxBrightness)`) and rapidly bursts brightness up to full drop ceiling (`target = effCeiling * 1.0`, 3x faster attack) before gracefully decaying over 3.5s ("potem butne a ne vedno").
- Maintained clean, non-stepped brightness transitions without jerky frame-rate fluctuations or color tint distortion.
**Why:** User field testing on build 137 praised the restored rhythm and timing ("veliko bolje na izgled"), but reported that brightness was jerking on each beat with different lightness levels making colors look like unintended different shades ("trzne z drugo svetlostjo in izgleda kot da so drugi odtenki"), and requested that brightness not behave erratically per-frame ("ne deluje na fps posvoje") but follow loudness/tempo smoothly, dimming down during breakdowns and bursting on drops.
**Flag / key:** `dsp_config` row 10 (`se_pulse_gain=0.0`), `visualizer_screen.dart` `_updateAutoBrightness` drop burst + breakdown dimming.
**A/B expectation:** 100% pure, deep, rich solid color swaps without pastel flash artifacts on beats; dramatic, cinematic contrast between dark pre-drop breakdowns and explosive drop hits.
**Revert:** `git revert HEAD`
**Outcome:** Verified with `flutter analyze --no-pub` (0 issues), 359 visualizer tests green, 1305 audio tests green.

### 2026-11-07 — 1.7.0+137: Ground-Truth Recovery to Proven +130 Baseline (Issue 56)
**What:**
- Restored live Supabase `dsp_config` row 10 to the proven, high-performing +130 configuration baseline (215 parameters): restored `bl_heard=1.0`, `se_min_gap_ms=500.0`, `bl_accent_cadence=1.0`, `se_density_cadence=1.0`, `se_weak_stride=1.0`, `tc_agree_ms=6000.0`, `bex_hold_max_ms=12000.0`, `bl_kick_gain=0.0`.
- Deactivated disruptive experimental overrides: `calm_enabled=0.0`, `sl_dyn=0.0` (eliminating the 5.5s calm entry freeze and piano restart delays).
- Calibrated beat anticipation to eliminate visual latency on percussion: `se_fire_lead_ms=70.0` (compensates 65–85ms Android AudioRecord + display pipeline latency).
- Added music-active immunity in `visualizer_effects.dart` (`isMusicActive = a.bpm > 0 && a.raw.rms >= 0.005`) to prevent `NoiseFloorGate` from locking the screen into a permanent swap drought after 8–10 minutes of continuous playback.
- Restored never-freeze watchdog rescues in `SwapEffect._calmBlocks` so screen never stalls during playback.
**Why:** User confirmed that around build 130 the app performed significantly better, whereas builds 133–136 suffered from regression stacking (visual latency on beats, guitar over-triggering, sluggish calm state transitions, and a 10-minute freeze due to noise floor saturation).
**Flag / key:** `dsp_config` row 10, `visualizer_effects.dart` `isMusicActive` guard and `_calmBlocks` watchdog restores.
**A/B expectation:** Immediate return to the stable, fluid, musical +130 behavior: zero 10-minute stalls, crisp on-beat swaps, smooth rhythm pacing without double-flips.
**Revert:** `git revert HEAD`
**Outcome:** Built and verified for device testing.

### 2026-11-07 — 1.7.0+136: Elimination of Immediate Sub-Beat Swap-Back (Issue 55)
**What:**
- Made the beat-relative color refractory guard in `SwapEffect._commitUnifiedSwap` unconditional for all musical swaps (`bpm > 0`), enforcing a strict minimum color hold window of `0.75 * beatPeriodMs` (stride 1) and `1.35 * beatPeriodMs` (stride >= 2).
- Removed the gating on `_barCadence.symmetryGuard` (which was false in production config), preventing secondary hits, grid adjustments, or rapid triggers from immediately flipping the color back on a single drum hit.
- Set `bl_symmetry_guard=1.0` in live Supabase `dsp_config` row 10.
**Why:** User field testing on build 135 showed that on a single drum hit, the screen swapped color (A -> B) and immediately swapped back (B -> A) without waiting for the next beat, because the refractory period was gated behind `symmetryGuard` and allowed secondary triggers at ~340 ms.
**Flag / key:** `_commitUnifiedSwap` refractory guard in `visualizer_effects.dart`, `dsp_config` row 10 (`bl_symmetry_guard=1.0`).
**A/B expectation:** Clean, consistent color alternations strictly on true beats: one color change per drum hit, zero stuttering double-swaps.
**Revert:** `git revert HEAD`
**Outcome:** Verified with `flutter analyze` (No issues found) and unit tests in `swap_stride_cap_test.dart`.

### 2026-11-07 — 1.7.0+135: Smooth 60/120 FPS Swap Delivery & Beat-Responsive Cadence (Issue 54)
**What:**
- Exposed `isPulseAnimating` on `SwapEffect` and wired it into `_VisualizerScreenState._renderTicker` to bypass the `_idleRepaintIntervalUs` (4 fps / 250 ms) throttle during brightness pulse decay, rendering active color swaps and brightness blooms at full display vsync (60/120 Hz) instead of stuttering.
- Calibrated live Supabase `dsp_config` row 10 and `tools/eval/config/1.7.0.json`: disabled mid-beat flash pulse (`se_hold_pulse=0.0`) so brightness bloom occurs exclusively on true color swaps, set `bl_prefer_stride_2=0.0` and `se_min_gap_ms=340.0 ms` so the visualizer reacts to every distinct beat, and tuned `se_pulse_gain=0.12` with `se_pulse_saturate=1` for smooth, organic color glow without white washout.
**Why:** Field testing on build 134 revealed a "wooden" / stepped feel during swaps caused by the legacy 4 fps basic idle repaint clamp, and missed beat swaps caused by forced stride-2 gating and conservative cooldowns.
**Flag / key:** `isPulseAnimating` in `visualizer_screen.dart`, `dsp_config` row 10 (`se_hold_pulse=0`, `bl_prefer_stride_2=0`, `se_min_gap_ms=340`, `se_pulse_gain=0.12`).
**A/B expectation:** Zero 4 fps stutter during visual swaps, smooth 60/120 Hz pulse decay, and consistent 1-to-1 visual response on clear beats.
**Revert:** `git revert HEAD`
**Outcome:** Verified with `flutter analyze` (No issues found) and unit tests.

### 2026-11-07 — 1.7.0+134: Commercial-Grade Performance Recovery — Visual Swap Delivery, Beat Phase Alignment, and Telemetry Calibration (Issue 53)
**What:**
- Exempted scheduled grid swaps (`path == 'bl' || path == 'fs'`) in `SwapEffect._commitUnifiedSwap` from the single-frame `_silentFrame` (`a.raw.rms < 0.004`) check while keeping sustained silence (`_evidence.isSilent`) active, preventing pre-beat `BarCadence` edges from being dropped during inter-beat troughs.
- Restored `a.dartBpm` / `a.dartBeatPhase` priority and `pllTrusted` in `_fastStartFrame`, scoped `_calmBlocks` so `wd`/`txm` are held only during `PulseState` `NO PULSE`, and scoped `_densityCadence.onOnset()` to `onsetEdge`.
- Removed the `else if (bexHeldBpm > 0)` reset of `_bexStableMs` in `TempoConsensus` to prevent held BEX from delaying post-breakdown re-lock.
- Refined `PulseState` 2-band attack check so `broadBands == 2` requires both sub-bass and bass bands (`bands[0]` and `bands[1]`) to rise together (`kick2Band`), keeping mid-register piano notes (`bands[1]` + `bands[2]`) in `NO PULSE`.
- Updated live Supabase `dsp_config` row 10 and `tools/eval/config/1.7.0.json` (`calm_enabled=1`, `calm_start=1`, `calm_hi=0.6`, `bl_op_warm=1`, `bc_confirm_window_frac=0.25`, `bc_confirm_drifting=1`, `vocal_filter_enabled=1`, `bl_very_slow_bpm=85`, `se_fire_lead_ms=40.0`, `afl_min_lead_ms=-80.0`, `afl_quiet_boost=0`, `vsg_enabled=0`, `bl_accent_cadence=0`, `tc_agree_ms=4000`, `tc_fast_clar=0.5`, `bex_hold_max_ms=4000`, `se_pulse_gain=0.0`).
**Why:** Field testing on 1.7.0+133 showed missed beats, early/late visual swaps, and sluggish startup despite 9.5/10 dashboard scores; corpus eval on 1.7.0+133 scored 70.17 with 7/7 tracks failing.
**Flag / key:** `dsp_config` row 10 update + `SwapEffect` / `TempoConsensus` / `PulseState` fixes.
**A/B expectation:** Corpus eval jumps from `70.17 (FAIL 7/7)` to `91.17 (PASS 7/7)`; on-beat visual swap share rises from ~20% to >90% on clean percussion, startup latency drops below 2s, and piano/guitar passages stay calm without false triggers.
**Revert:** `git revert HEAD`
**Outcome:** Verified with `make eval` (`91.17 PASS 7/7`) and `verify.py`.

### 2026-11-06 — 1.7.0+133: Silence Auto-Close Threshold & Stability Rollback (Issue 52)
**What:**
- Raised `_silenceAutoCloseAfter` and `_idleAutoCloseMs` in `VisualizerScreen` from 30 s to 120 s (2 minutes).
- Refined `isQuiet` condition in `VisualizerScreen` so that only `analyzed.beatClockState == BeatConfidence.searching` with `(analyzer.isSilent || raw.rms < 0.003)` triggers silence auto-exit, protecting acoustic/piano passages where the clock is `drifting`.
- Reset conflicting live config flags (`tdw_alias_require_dwell = 0`, `tfg_hold_all_jumps = 0`, `bl_soft_attack_lead_ms = 0`, `sl_dyn_decrescendo = 0`, `se_pulse_gain = 0.0`) in Supabase row 10 to restore fluid tempo tracking and eliminate beat flashing.
**Why:** User field testing on build 132 revealed sessions prematurely auto-closing during quiet piano pieces (due to 30s silence auto-close), and degraded tracking fluidity due to excessive dwell delays and jump holds.
**Flag / key:** `_silenceAutoCloseAfter`, `_idleAutoCloseMs`, row 10 remote config rollback.
**A/B expectation:** Zero premature auto-closes on quiet piano music, restored tempo agility, clean and smooth visualizer sessions.
**Revert:** `git revert HEAD`
**Outcome:** Built and verified for device testing.

### 2026-11-06 — 1.7.0+132: Multidimensional Music Coupling — Decrescendo Dynamics, Tempo Stability, and Soft-Attack Alignment (Issue 51)
**What:**
- Added `dynDecrescendoEnabled` (`sl_dyn_decrescendo`, default 0, dark launch), `dynDecrescendoLvl` (default 0.70, clamped 0.3..0.95), and `isDecrescendo` getter to `SectionLevel`. Evaluated at bar boundaries in `_stepDyn` to detect volume drops and gradual decrescendos.
- Wired `_sectionLevel.isDecrescendo` into `SwapEffect.sectionStrideOverride` (requests stride 2 during decrescendo) and `sectionStrideEnabled`.
- Added `aliasRequireDwell` (`tdw_alias_require_dwell`, default 0, dark launch) to `TempoDwell`: when enabled, candidate tempos matching harmonic/octave ratios (0.5, 2/3, 0.75, 4/3, 1.5, 2.0) are barred from bypassing the dwell on high `_confEma`, preventing sudden piano arpeggio jumps.
- Added `holdAllJumps` (`tfg_hold_all_jumps`, default 0, dark launch) to `TempoFloorGuard`: holds both downward collapses and upward octave jumps at `committedBpm` during soft passages (`softPassage`).
- Added `_softAttackLeadMs` (`bl_soft_attack_lead_ms`, default 0.0, clamped 0.0..50.0 ms) in `SwapEffect.sharedFireLeadMs`, applied when `_phaseSel.source != 'bass' && _phaseSel.source != 'b01'` to align visual swaps with softer piano/acoustic attack envelopes.
**Why:** Field telemetry on 1.7.0+131 showed 86% of sessions experiencing `BPM jump` on piano/mixed music due to metrical aliases bypassing dwell, lack of stride relaxation during decrescendo, and soft-attack timing lag on non-percussive music.
**Flag / key:** `sl_dyn_decrescendo`, `tdw_alias_require_dwell`, `tfg_hold_all_jumps`, `bl_soft_attack_lead_ms`.
**A/B expectation:** >75% reduction in uncontrolled BPM jumps on piano/mixed tracks, natural widening of swap stride to 2 on volume drop/decrescendo, and eliminated phase lag on soft attacks.
**Revert:** `git revert HEAD`
**Outcome:** Verified with green test suites; dark-launched pending field testing.

### 2026-11-05 — 1.7.0+131: Weak-Percussion Cadence Stabilization & Telemetry Audit Fixes (Issue 50)
**What:**
- Wired `OnsetDensityCadence` (`se_density_cadence`) into `SwapEffect.sectionStrideEnabled` and `SwapEffect.sectionStrideOverride` with `_barCadence.tempoStride` floor, widening visual stride to 2 or 4 beats during dense guitar/piano passages and solo vocals.
- Guarded `BarCadence` mid-stream accent cadence reset (`_count = 0`) to prevent stutter swaps during strumming.
- In `_fastStartFrame`, prioritized consensus `a.bpm`/`a.beatPhase` over raw IOI phase during `BeatConfidence.searching`, and held `pllTrusted = false` once the flywheel is running.
- Guarded `bl_heard` and `_calmBlocks` so off-grid vocal/guitar onsets cannot interrupt a leading `BarCadence` grid.
- Guarded `PhaseSourceSelector` tracker switch snaps to bass-backed sources only, holding steady flywheel gliding during non-kick passages.
- In `SessionReport._scanFindings`, ignored `bpm_jump` when `bpm_conf < 0.40` and classified short 2–4s `lock_lost` windows as low severity.
- In webapp (`C:\Crowd\webapp`), filtered pure-idle no-music sessions, evaluated effective lock (`locked + 0.5 * drifting`), and classified brief lock loss and octave jumps as normal.
**Why:** User field test report on 1.7.0+130 revealed jittery off-beat color swaps during drumless guitar/piano/vocal sections, and false-positive critical alarms in webapp telemetry audit.
**Flag / key:** `se_density_cadence`, `bl_accent_cadence`, `bl_symmetry_guard`.
**A/B expectation:** Smooth 2- or 4-beat cadence on acoustic guitar and solo vocals without mid-bar stutters, >80% reduction in false lock_lost/bpm_jump critical findings.
**Revert:** `git revert HEAD`
**Outcome:** Released as 1.7.0+131 for device field testing.

### 2026-11-04 — 1.7.0+130: Commercial Readiness Milestone & Fleet Calibration Deployed
**What:**
- Promoted Crowd to `1.7.0+130` for production field testing and commercial stabilization.
- Deployed production remote config tuning to live `dsp_config` row 10 (210 total parameters): `bc_confirm_window_frac = 0.15`, `aa_silence_flush_ms = 4000`, `bex_hold_max_ms = 12000`, `bank_veto = 1`, `bank_veto_down = 1`, `tdw_alias_tol = 0.055`, `tc_agree_ms = 6000`, `tc_fast_clar = 0.65`, `bl_accent_cadence = 1`, `vsg_enabled = 1`, `drop_band_combo = 1`, `drop_rec_enabled = 1`, `mmc_enabled = 1`, `acr_enabled = 1`.
- Consolidated Issues 48 & 49: fleet lock telemetry calibration, verse metrical alias rejection, fast guitar start, pulse refractory collision avoidance, Hold-to-Exit operational wiring, host camera permission isolation, outbox concurrency mutex, and 100% complete Slovenian & Croatian ARB translations.
**Why:** Commercial readiness milestone before public store release.
**Flag / key:** `dsp_config` row 10 updated whole.
**A/B expectation:** Effective lock score >85%, zero false lock_lost alarms during pauses, >80% reduction in verse tempo jumps, fast guitar start <2s, clean long-press exit, 0 camera permission prompts for hosts.
**Revert:** Revert `pubspec.yaml` or rollback row 10 params.
**Outcome:** Ready for field testing and APK release.

### 2026-11-04 — 1.6.10+129: UX, Performance & Privacy Hardening (Issue 49)
**What:**
- Hold-to-Exit indicator & timers: Wired `_holdStartTimer` (200 ms grace) and `_holdProgressTimer` (16 ms periodic, 1000 ms duration) in `VisualizerScreen._onPointerDown` when `ui_hold_exit` is enabled, smoothly animating `_holdProgress` and exiting cleanly via `_exitVisualizer()`.
- Privacy & Camera Permission Isolation: In `SetupScreen._startHosting()`, replaced `ensureGroup()` with `ensureNanBle()`, removing the premature camera permission prompt when starting to host. Camera access is strictly isolated to `JoinScreen` QR scanning.
- SupabaseOutbox Concurrency Mutex: Added static `_flushing` mutex in `SupabaseOutbox.flush()` with `try ... finally` release, ensuring serial mutually-exclusive flush execution and preventing duplicate network writes and file deletion race conditions.
**Why:** Commercial readiness audit identified broken long-press exit when enabled, intrusive camera permission prompt on host launch, and potential concurrency race conditions in offline telemetry outbox replay.
**Flag / key:** `ui_hold_exit`.
**A/B expectation:** Seamless long-press exit, 0 unnecessary camera permission requests for hosts, 0 duplicate telemetry records from outbox flushes.
**Revert:** `git revert HEAD`
**Outcome:** Verified passing 717 tests and adversarial audit on `feat/issue-49-ux-perf-privacy`.

### 2026-11-04 — 1.6.10+129: Fleet Telemetry Lock Calibration, Metrical Alias Rejection & Guitar Strum Recovery (Issue 48)
**What:**
- Fleet `lock_lost` calibration: `SessionReport._scanFindings` guards the `lock_lost` predicate with active audio check (`silent_pct <= 0.50 && rms_db >= -35.0`), eliminating false lock loss findings during inter-track silence and acoustic pauses.
- Verse metrical alias protection: `TempoConsensus.onFrame` accepts `bexHeldBpm` and preserves alias rejection across acoustic gaps and verses (>2s), preventing agreeing detectors on $3:2$ or $2\times$ aliases from hijacking held tempos.
- Half-tempo guard fold consensus integration: `AudioAnalyzer.analyze` applies `htgFold` to agreed consensus (`agreed * htgFold`), passes `unfoldedPublished` to `TempoConsensus.onFrame()`, and assigns unfolded `agreed` to `_bexHeldBpm` and `rawSourceBpmForHtg`, preventing quarter-tempo collapses and spurious consensus overrides.
- Fast-start acoustic strum recovery: `SwapEffect._fastStartFrame` falls back to `a.bpm` and `a.beatPhase` when `a.dartBpm <= 0`, cutting acoustic guitar startup latency from 8.21s to <2s.
- Pulse/swap collision guard: `SwapEffect._commitUnifiedPulse` blocks breathing pulses within 45% of the beat period following a colour swap (`nowMs - _lastColorSwapMs < 0.45 * beatPeriodMs`), eliminating double-trigger visual artifacts.
**Why:** Fleet diagnostic audit across 5 sessions (3.5 hours playtime on SM-G780G) revealed 26 false lock-loss alarms during silence, 112 metrical alias jumps during verses, and slow startup on acoustic tracks.
**Flag / key:** `fast_start`, `tc_consensus`, `htg_enabled`, `cm_bar_lock`, `se_pulse_saturate`.
**A/B expectation:** Zero false lock_lost alarms during pauses, >80% reduction in verse bpm_jumps, acoustic strum startup < 2.0s, clean pulse cadence without swap collisions.
**Revert:** `git revert HEAD`
**Outcome:** Verified passing 1999 tests and adversarial audit on `feat/issue-48-fleet-dsp-stability`.

### 2026-11-03 — 1.6.10+128: Meter-Adaptive Cadence, Mid-Beat Breathing Pulse & Telemetry Alignment (Issue 47)
**What:**
- Meter-adaptive cadence: `BarCadence` dynamically adapts to `AccentProfile` meter ($N \in \{2, 3, 4, 6\}$), aligning color swaps with the musical downbeat (beat 0) while intermediate beats breathe naturally.
- Active mid-beat visual pulse: Enabled `se_pulse_gain = 0.20`, `se_pulse_saturate = 1`, and `pulse_cap = 0`, allowing intermediate beats to breathe with chroma-preserving saturation via `ColorSafety.brightenPreservingSaturation` without blinding white flashes.
- Bass retention & tracker snap: Tuned `bl_pl_bass_demote_beats = 6.0` and `bl_pl_tracker_snap = 1`, preventing rapid ping-ponging between bass and snare trackers during verse pauses (e.g. Eminem - Not Afraid).
- Half-tempo guard fold: Lowered `htg_min_bpm = 140.0` and `htg_hold_ms = 3000.0` with `htg_allow_drifting = 1`, folding doubled 180 BPM tempo back to 90 BPM base tempo in drifting state. Gated native ticks near phase ~0.5 to prevent lock starvation.
- Silence auto-close: Reduced auto-close timeout to 30s for both solo and host modes (`VisualizerRole != client`), cleanly terminating sessions after music stops.
- Telemetry alignment: `cad_frac` now evaluates colour swap gaps (`_swapGapsMs`), preventing sub-beat breathing pulses from artificially lowering the reported cadence score. `effectiveLock` formula balances drifting and locked states.
**Why:** Field testing on SM-G780G (Galaxy S20 FE) over 5+ hours confirmed excellent visual reaction and zero freeze escapes, but revealed locked-state scoring artifacts, double-tempo octave jumps on hip-hop tracks, and suppressed intermediate pulses.
**Flag / key:** `se_pulse_gain`, `se_pulse_saturate`, `pulse_cap`, `htg_allow_drifting`, `htg_min_bpm`, `htg_hold_ms`, `bc_confirm_drifting`, `bl_pl_tracker_snap`, `bl_pl_bass_demote_beats`, `noct_high_ratio`, `bpm_conf_min`.
**A/B expectation:** Effective lock score $\ge 80\%$, zero freeze escapes, active mid-beat breathing pulses, stable 2-beat/3-beat/4-beat cadence without metric aliasing jumps.
**Revert:** `git revert HEAD` or set flags back in Supabase `dsp_config` row 10.
**Outcome:** Active and verified in production fleet telemetry (v1.6.10+128).

### 2026-10-27 — 1.6.9+119: Drop Impact Recovery, Color Symmetry Guard & Seamless Octave Stride (Issue 45)
**What:**
- Bumped app version to `1.6.9+119` for field A/B telemetry tracking.
- `drop_band_combo`: fuses band 0 (20–60 Hz) and band 1 (60–250 Hz kick fundamental) in `AudioAnalyzer` for `MusicalSectionDetector` and `DropRecoveryController`, passing `max(features.rms, agResult.normalizedEnv)`. Mobile microphones heavily attenuate < 80 Hz, rendering drop detection blind without kick fundamental fusion.
- Drop & post-calm recovery bridge: `DropRecoveryController.triggered` is wired into `AnalyzedAudio.isDropEdge`; `HeardGate.gapBeforeMs` and drumless breakdown kick-gap tracking (`_lastKickOnsetMs`, `isDrumlessBreakHit`) trigger immediate 0 ms `blh` swap and phase snap after silence or breakdowns; `liveNbEdge` filters out free-running native PLL phase wraps during silence.
- Host/follower silence deadlock fix: `SwapEffect.onAnalyzedAudio` updates `_rmsGate` and `_evidence.update` before early follower/RMS returns; `_gridSyncEnabled` defaults to `false` in `VisualizerScreen` so solo/host sessions run `BarCadence` unless `grid_sync_enabled >= 0.5`.
- `bl_symmetry_guard`: `BarCadence.noteExternalSwap` pushes `_nextMs` forward by $\ge 0.85 \times \text{period} - \text{lead}$, anchors main-beat alignment (`_externalAnchor`) for `stride = 2`, transitions `1x <-> 2x` octaves seamlessly on the main swap beat without a reseed hitch, and counts `_offBeats` during `drifting` (`conf < jumpMinConf`) so tempo changes never stay trapped in the previous song's stride.
**Why:** Field tests (`wonder_probe`, `wonder2`, `wonder3`, `wonder4`) showed host-mode silence deadlock, 3–4s post-breakdown swap delay, asymmetric Color 1/2 display time, trapped `stride = 2` at 120 BPM, and 1.5-beat hitches on 1x/2x detector octave flips.
**Flag / key:** `drop_band_combo`, `bl_symmetry_guard` (dark-launched, default 0.0 in Dart).
**A/B expectation:** 0 ms post-silence/drop startup latency, 50/50 Color A/B symmetry, zero `stride = 4`, stable `stride = 1` (< 140 BPM) and `stride = 2` (> 155 BPM) with seamless octave transitions.
**Revert:** `tools/cfg_write.sh set bl_symmetry_guard=0 drop_band_combo=0` or `git revert HEAD`
**Outcome:** measuring in `1.6.9+119`

### 2026-10-20 — Sector 3: Festival Audio DSP Robustness Pipeline (issue-34)
**What:** Pure Dart modules in `lib/audio/`:
- `AcousticClippingReconstructor` (`acr_*`): reconstructs synthetic onset dynamics and harmonic envelope during 110dB+ SPL microphone saturation.
- `MuffledMicCompensator` (`mmc_*`): detects pocket/palm mic occlusion via centroid/tilt collapse and dynamically boosts sub-bass feature weighting.
- `VocalScreamGate` (`vsg_*`): isolates crowd screaming and vocal formants (300-2000 Hz) during breakdowns to prevent false onsets from corrupting tempo and phase.
- `DropRecoveryController` (`drop_rec_*`): detects breakdown-to-drop transition and forces instantaneous grid phase alignment (`snapToPhase(0.0)`) and beat firing on the drop impact.
**Why:** Live concert conditions violate standard acoustic assumptions (extreme SPL clipping, pocketed phones, loud crowd cheering, and phase lag after breakdowns).
**Flag / key:** `acr_enabled`, `mmc_enabled`, `vsg_enabled`, `drop_rec_enabled` (all dark-launched, default 0.0 in Dart).
**A/B expectation:** lower phase error (`goff`) on drop impacts, reduced `bpm_jump` events during breakdowns, and reliable beat tracking while device is in pocket.
**Revert:** `git checkout HEAD -- lib/audio/ lib/core/dsp_params.dart`

### 2026-10-20 — Sector 2: Wi-Fi Aware & P2P Group Mode Upgrade (issue-33)
**What:** Binary Protocol v2 (`binary_protocol.dart`) with auto-version negotiation (0x43520002 magic) and `ScheduledCueEngine` (`scheduled_cue_engine.dart`) for synchronized visual effects, strobe flashes, and color overrides scheduled at absolute master timestamps.
**Why:** Ultra-precise group sync across thousands of devices in dense RF environments with up to 50% UDP packet loss.
**Flag / key:** `p2p_v2_enabled`, `cue_engine_enabled` (dark-launched, default 0.0).
**A/B expectation:** sub-5ms visual sync across group devices, zero desync under burst packet drop.
**Revert:** `git checkout HEAD -- lib/features/group_mode/ lib/core/binary_protocol.dart lib/audio/scheduled_cue_engine.dart`

### 2026-10-20 — Sector 1: Concert Guard & Visualizer UX Polish (issue-32)
**What:**
- Hold-to-exit gesture (`hold_to_exit_indicator.dart`) with circular progress UI, preventing accidental show dismissals during jumping/dancing.
- Concert Edge/Palm Guard absorbing accidental touchscreen touches along display borders.
- Zero-allocation geometry reuse in `PulseEffectV2` preventing garbage collection hitches on 120Hz displays.
- Borderless QR invite modal with centered circular logo, localized copy button, and persistent invite button on `SetupScreen`.
**Why:** Eliminate accidental exits, palm touches, and GC stutter in festival environments.
**Flag / key:** `ui_hold_exit`, `ui_edge_guard` (dark-launched, default 0.0).
**A/B expectation:** zero unintended exits, smoother 120Hz frame pacing.
**Revert:** `git checkout HEAD -- lib/features/visualizer/ lib/features/settings/setup_screen.dart`

### 2026-10-20 — Settings, About & Audio Subpages Visual Polish (issue-30)
**What:** Minimalist soft cards (`CrowdTokens.r12`), `Crowd.` wordmark styling with terracotta accent dot, Rise & Fade page transitions, balanced slack on expanded home sheet, unified secondary option card palette.
**Why:** Harmonize subpage aesthetic with the core minimalist identity of Crowd.
**Flag / key:** UI visual polish (no remote config flag required).
**A/B expectation:** none (visual layout and navigation polish).
**Revert:** `git checkout HEAD -- lib/features/home/ lib/common/app_router.dart lib/common/crowd_tokens.dart`

### 2026-10-06 — show picks survive a restart; guest swipe fixed; "No audio" banner localised (issue-26)
**What:** Palette, effect and custom colours are stored (`settings_show`) and restored at launch;
a guest's synced or swiped picks are never stored. A guest whose host does not allow guest
effects can no longer swipe the effect (it snapped back on the next 5 s resync), and the hint
pill no longer offers the swipe to them. `AudioStatusBanner` copy is in all 9 locales and its
tap hint names what the tap does (try again / allow microphone / open Settings / hide). Host
count badge: localised "phones". Guest phase screens: secondary grey #8C8C8C (was #555/#666/#777,
2.7–4.5:1 on #060606).
**Why:** UI review 2026-10-06: every launch reset the user's picks; the banner was English only
and said "tap to hide" where a tap asks for a permission or opens Settings.
**Flag / key:** none — stored UI preference, copy and contrast; the guest swipe was a bug.
**A/B expectation:** none (no DSP or show-cadence path touched).
**Revert:** `git revert` the issue-26 commits on `fix/ui-banner-l10n-persist`.
**Outcome:** untested on a phone.

### 2026-10-05 — down-only octave veto (`bank_veto_down`, dark, issue-19)
**What:** `bank_veto_down` >= 0.5 (on its own or with `bank_veto_oct`; never the full ratio set) lets the bank pull the published tempo DOWN an
octave only (published = 2 × bank); it never pushes a published tempo up. Flag off => bit-identical.
**Why:** the first fresh device traces (base_n, 66 loud-room cells) showed `bank_veto_oct` losing where the bank
sat on ×2 of a RIGHT published tempo in far / crowd cells: strum far −22.7, songwriter far −14.2, songwriter crowd
−10.0 (66.7 → 133). Every gain was a pull down (Entertainer 184 → 92). Paired replay, down vs oct: base_n real
tempo 44.3 → 48.4 % (oct 45.4), 0 cells < −2 (oct 3); base / crl / c1 / devP / ab_rate within 0.1 of oct;
corpus 63.24 → 64.28, no track < −2; field unchanged.
**Flag / key:** `bank_veto_down` (0/1, Dart default 0), arm = `bank_veto=1 bank_veto_oct=1 bank_veto_down=1`;
`dsp_config.params`, no migration. Arrival = `remote_cfg.bkvd`.
**A/B expectation:** as `bank_veto_oct`, and no `bank_veto` event that raises the bpm. Guard: a veto on a halftime drop (published ≈ 140, bank ≈ 70) is a loss (drop_halftime c1 −3.3, kept by design).
**Revert:** `bank_veto_down` = 0.
**Outcome:** device A/B pending (ab_oct, arm B with `bank_veto_down`).

### 2026-10-05 — slow songs at ×2: diagnosed, no lever (issue-25)
**What:** diagnosis only. `AudioAnalyzer.periodLagMs` (read-only getter), `perl` in the eval `tempo_log` row,
`tools/eval/slow_octave.py`. No DSP behaviour change; replay totals identical on all five phone sets.
**Why:** songwriter (66.7) / song_23 (70) published at ×2. A fold change costs the periodicity 30–60 points
overall; a periodicity + BEX slow-octave witness fires right 64 s vs WRONG 166 s (halftime 140, synth songs
122–174). Not built.
**Flag / key:** none.
**A/B expectation:** none.
**Revert:** not needed.
**Outcome:** stopped; needs a kick/bass-band witness measured first (work/issue-25.md).

### 2026-10-05 — 1.6.7+113: octave-only bank veto (`bank_veto_oct`, dark, issue-19)
**What:** `BankVeto` accepts only ×2 / ½ when `bank_veto_oct` >= 0.5 (instead of 2, ½, 3:2, 2:3, 4:3, 3:4).
Flag off => bit-identical (all phone sets, corpus and field replays equal to the base runs).
**Why:** the full veto's wins on real phone clips were all ×2 → ×1 (Entertainer, ballad: BEX on the eighths), its
losses all 3:2 / 4:3 adoptions. Paired replay: devP real tempo 42.8 → 56.2, c1 75.8 → 79.4, every full-veto loser
back at base; corpus 63.24 → 64.30, no track < −2. work/issue-19.md.
**Flag / key:** `bank_veto_oct` (0/1, Dart default 0), arm = `bank_veto=1 bank_veto_oct=1`, needs `nb_v2` (Android).
`dsp_config.params`, no migration. Arrival = `remote_cfg.bkvo`.
**A/B expectation:** `bk_r1` up on piano / ballad material, `bank_veto` events only on octaves (the event logs the bpm AFTER the veto — read the ratio from `bk_r2`/`bk_rh` vs `bk_r32`/`bk_r43` in `beat_sample` around it), `bpm_jump` not up.
**Revert:** `bank_veto_oct` = 0.
**Outcome:** device A/B pending.

### 2026-10-04 — `bl_dh_rate`: colour rate follows how much pulse is heard (DensityHeard v3, dark); v2 `bl_density_heard` retired
**What:** DensityHeard sets a rate level tempo / half / bar / twoBars from pulse clarity (8 / 3 / 2 s); it
reaches BarCadence only via `SwapEffect.sectionStrideOverride` (half = stride 2, bar / twoBars = 4; twoBars is
telemetry only), capped by `overrideCapMs` (gap at the anchor tempo ≤ 3.5 s). While on: PulseState calm stands
aside, off-grid paths held below the tempo level (wd/txm stay), grid edges count as heard, `blh` only ≥ 4 beats
after the last colour change. Deleted: v2 hold, `densityStride`, `bl_density_heard`, `bl_dh_fresh`,
`bl_dh_hold`, `bl_dh_hold_bp` (keys wire to nothing). `dh` telemetry now carries the level 1/2/4/8.
**Why:** v2's hold froze real music for 19–45 s (field). Phone replay, off → on: no_pulse swaps/min 70 → 44
(13 tracks) and 76 → 48 (13 tracks), pattern changes 12 → 7/min, EDM unchanged, no hold. Corpus gate: pending.
work/issue-18.md.
**Flag / key:** `bl_dh_rate` (0/1, Dart default 0), `bl_dh_rate_hi` 0.45, `_lo` 0.30, `_lo2` 0.15, `_hold_ms` 24000,
`_up_ms` 4000, `_cap_ms` 3500 (4000 left 5.2 s holds in drumless pulse on the phone replay); `bl_dh_ev` 0.30, `bl_dh_ev3` 0.45, `bl_dh_ev2` 0.60, `bl_dh_release_ms` 8000.
`dsp_config.params`, no migration. Arrival = `remote_cfg.bdhr`.
**A/B expectation:** swaps per minute down in drumless / quiet parts, unchanged on clear drum music; `dh` levels.
**Revert:** `bl_dh_rate` = 0.
**Outcome:** not yet measured on a device; corpus eval pending.

### 2026-10-05 — 1.6.7+114 (first build with it): offline host↔guest sync simulation, one-phone click check (issue-24)
**What:** `test/features/group_mode/sync_loopback_test.dart` runs a host and a guest `GroupRepository`
on a simulated NAN link (join, ACK, 5 Hz thinning, jitter, loss, ~524 ms bursts, guest clock
offset) through the guest's real receive statistics. For it: `GroupRepository` takes an
injectable clock (default wall clock, now also used by the NAN-message thinning), the syncTick
descriptor offset lives in `GridDescriptor.syncTickOffset` (writer and parser), and the
visualizer's receive hook is `SyncTelemetry.noteSyncTick`. `tools/sync_clicks.py --phones 1`
checks one phone: every beat clicked, no extra clicks, interval scatter p95 ≤ 20 ms.
**Why:** owner 2026-10-05: test what one phone and the laptop can test while the second phone
is not available. Found: at 30 Hz ticks NAN messages go every 231 ms (every 7th tick), not 200.
**Flag / key:** none. No live behaviour change (byte-identical payload, same default clock).
**A/B expectation:** none. **Revert:** `git revert <commit>`. **Outcome:** —

### 2026-10-05 — 1.6.7+114 (first build with it): release builds log warnings and errors again
**What:** `AppLogger` gets `ProductionFilter`. The logger package's default `DevelopmentFilter`
dropped every record outside debug mode, so release APKs logged nothing — not even warnings —
although `level` was set to warning. Now release logs warning and above (logcat tag `flutter`),
debug builds keep debug and above. The two sync-click lines go back from `debugPrint` to
`AppLogger.w`.
**Why:** found in the issue-24 review; CLAUDE.md always said "Production = warning".
**Flag / key:** none (bug fix, owner 2026-10-05). **A/B expectation:** none.
**Revert:** `git revert <commit>`. **Outcome:** —

### 2026-10-05 — 1.6.7+114 (first build with it): sync reception statistics + click device list, M1 prep (issue-24)
**What:** with `sync_tel_enabled`, a guest's `sync_sum.rx.<nm|nd|udp>` reports every copy of every
host sync tick: arrival gap p50/p95/max + histogram + burst share, age at arrival (host send time
in the tick vs the host-clock estimate), loss by sequence number; the host's `sync_sum.tx` counts
ticks sent per channel (NAN messages carry ~1 in 6, so their loss is rx/tx). `sync_click_enabled`
now clicks only on the device ids in the new key `sync_click_devices`. `tools/sync_clicks.py
--json/--table` pools the M1 runs. Runbook: work/issue-24.md.
**Why:** owner 2026-10-05: M1 must show whether NAN messages arrive in ~524 ms bursts, and a
debug tone must never reach every phone through one config value.
**Flag / key:** `sync_tel_enabled` (existing), `sync_click_devices` (new, row 10 = []).
**A/B expectation:** none — measurement only.
**Revert:** `sync_tel_enabled=0`; `git revert <merge>`.
**Outcome:** — (no field data)

### 2026-10-05 — 1.6.7+114 (first build with it): group sync measurement tools, spec step M0 (issue-23)
**What:** WAKE_LOCK added to the manifest (the APK had none, so `WifiLock.acquire()` threw and no Wi-Fi
lock was ever held). Three dark flags: Wi-Fi locks (LOW_LATENCY + HIGH_PERF) for a group show only,
sync telemetry (`sync_ctx`, `sync_sum`, `grid_diag` + `src`/`err`/`bconf`), and a debug click on every
grid beat (native `BeatClickPlayer`, tone per phone) with `tools/sync_clicks.py`, which finds the
clicks in a laptop recording and prints phone-to-phone differences per beat. Locks: native
`MainActivity` drops the Wi-Fi locks in onPause, retakes them in onResume, releases all in onDestroy;
the visualizer no longer calls `release()` for solo (a refcount bug that dropped Home's reference).
**Why:** work/issue-23.md, work/crowd-sync-kakovost-spec.md (owner). Not measured on a phone yet.
Offline only: `test/core/sync_telemetry_test.dart`, `sync_clicks.py --selftest` (onset p95 1.5 ms,
max 3 ms, offsets recovered within 1 ms), `test/platform/network_lock_service_test.dart`.
**Flag / key:** `net_wifi_locks_enabled`, `sync_tel_enabled`, `sync_click_enabled` — numeric
(>= 0.5 = on), all 0 in row 10. With all three at 0 no sync behaviour changes. Not flagged (owner's
OK): the solo `release()` fix and the `onDestroy` lock release — resource fixes, revert by hunk.
**A/B expectation:** `net_wifi_locks_enabled` 0 -> 1: click-test spread drops if DTIM buffering delays
the ticks (UDP mostly; NAN message paths may not move); battery: higher radio draw, not yet measured.
The other two are measurement tools, not arms; `sync_click_enabled` makes sound.
**Revert:** `tools/cfg_write.sh set net_wifi_locks_enabled=0 sync_tel_enabled=0 sync_click_enabled=0`; `git revert <commit>`.
**Outcome:** — (no field data)

### 2026-10-03 — 1.6.7+107: one version — redesigned UI + latest DSP in main
**What:** main now carries the redesigned Home / Your show / onboarding (issue-13/14), the group-connect
guards (issue-12) and the +106 DSP/test work (bl_snap_hold_freq dark). +106 was built from main
without the UI branch; +107 replaces it.
**Why:** owner 2026-10-03: one main version; the test version differs only by config.
**Flag / key:** none new. **A/B expectation:** none (no behaviour change vs the two halves).
**Revert:** reinstall +105. **Outcome:** —

### 2026-10-03 — 1.6.7+106: a phase snap no longer winds the period up (`bl_snap_hold_freq`, dark); test campaign tooling
**What:** BarCadence: on a phase snap the period integral is not updated (it was scaled ×44 and
slid the grid ~20 ms/beat for tens of seconds). Plus the device/phone test bench (issue-15):
conditions matrix, `phone_eval` on recorded phone traces, sync marker after the track, corrected
real-track references, `bench.sh`.
**Why:** work/issue-16.md (edm_detection slide +177 → −54 ms with the right tempo).
**Flag / key:** `bl_snap_hold_freq` (default off, numeric ≥ 0.5 = on), logged `bshf`.
**A/B expectation:** `swap_in_eighth_share` up where the phase source changes; offline 63.28 → 63.65,
phone-trace replay 46.22 → 46.66, no track −2.
**Revert:** `bl_snap_hold_freq` = 0.
**Outcome:** still measuring (device A/B `ab_shf` queued).
### 2026-10-02 — "Your show" page: Lagoon palette, custom-colour sheet, audience preview, one-switch guests card (issue-14)
**What:**
- Palette `lagoon` (emerald + pink) appended to the enum. It fills the empty seventh cell in the
  Setup grid and is added to the org dashboard's preset list, where it replaces the retired
  Aurora.
- The custom tile shows the matte hues until colours are set.
- The custom-colour sheet:
  - one two-half preview whose halves are the colour slots, with a swap button between them;
  - a visible hue handle;
  - the accent Apply button.
- The selected effect preview shows a crowd of raised phones (`AudienceScenePainter`). The
  Flash still now shows an iPhone Pro camera bump.
- The Flash note now sits on the dimmed palette grid, so the page no longer reflows.
- The guests card holds only the Public switch. Brightness-follows-music stays on Home's
  settings page. Guest effects are off, and the session sends `allowGuestEffects=false`.
- In light mode the filled show card uses `surface` with a hairline border.

- The guests card no longer shows "Starting…".
- The signal glyph is a Wi-Fi-bars icon with a tier dot at the card's right edge. It breathes
  while the link is probed or the room is coming up.
- **Link tiers.** The host probes `hasWifiNetwork`, Wi-Fi Aware `isAvailable` and
  `nan_data_path_enabled` and picks a `LinkTier`:

  | tier | colour | condition | guest cap |
  |---|---|---|---|
  | excellent | green | on Wi-Fi | 20 |
  | good | yellow | no Wi-Fi, NAN on, data path flag on | 12 |
  | poor | orange | no Wi-Fi, NAN messages only | 8 |
  | offline | red | no Wi-Fi, no NAN | 8 |

  The Celebration egg still gives 50. The cap goes into the session's `maxGuests`, which
  `GroupRepository` enforces per join (reject 0x03). The card shows "joined/cap" using the
  enforced number. If the tier changes while hosting, Start re-hosts at the new cap.
- In the offline tier (no Wi-Fi network, no Wi-Fi Aware) the Public switch cannot be turned on.
  Tapping it opens the Connection sheet. A running room is not stopped.
- The "Connection" sheet shows the tier, its cap, one sentence and short "make it better"
  tips.
- This brings back a per-link cap, which was deleted on 2026-09-28 (`ConnectionTier`) when the
  cap became a flat 20.

**Why:** owner review of the page, 2026-10-02 (tiers, colours and the "1/10" count were the
owner's spec).
**Flag / key:** `link_tier_caps` in the cached remote config. Default ON when absent; `0` puts
every tier back on 20 while the display keeps the tier. No other runtime change.
**A/B expectation:** on Android hosts without Wi-Fi, guests 9+ (poor) or 13+ (good) get "full".
The 8 and 12 are reasoned, not measured: re-measure on a field test with 8+ phones.
**Revert:** caps only: `update public.remote_config set value='0'::jsonb where key='link_tier_caps'`
(table `remote_config`, not `dsp_config`; migration `supabase/remote_config_link_tier_caps_migration.sql`
applied 2026-10-02). Otherwise by hunk (see `work/issue-14.md`). `lagoon` stays in the enum once shipped.
**Outcome:** awaiting the owner's look on the phone.

### 2026-10-01 — 1.6.7+103: current UI on the latest audio/colour pipeline

**What:** Merged the completed Home, Your show, Settings, About, onboarding and
startup redesign onto the latest audio-reactive pipeline after build 102. The
release also includes the post-102 dark-launch DSP and measurement work already
present on `infra/eval-system`. Added working dark-mode, music-brightness and
torch settings; the About page; the Coral palette; and the revised splash.
**Why:** The device build with the newest beat analysis and colour timing still
used the older interface, while the completed interface lived on an older
functional branch.
**Flag / key:** UI changes are direct. New DSP behaviour remains governed by its
existing dark-launch keys and therefore does not activate merely because of the
build-number bump.
**A/B expectation:** No default audio cadence change from the UI merge; the same
config row produces the same audio/colour decisions. UI navigation and settings
use the redesigned paths.
**Revert:** revert the +103 integration merge.
**Outcome:** integrated; 178 focused UI, settings, startup, audio-state and
show-log tests pass. Static analysis has no application errors.

### 2026-09-30 — Loading screen: continues the splash; Android 12 splash no longer clipped
**What:** `StartupScreen` draws the splash mark itself (`CrowdMarkPainter`, geometry fitted to
`crowd_mark_1024.png` within a pixel) at the native splash's size and place, still, so the
hand-off from the native splash is invisible. No animation and no minimum time: the screen
lasts exactly as long as the startup work (a grow + hop animation with a 1.1 s hold was tried
the same day and removed on owner request). Always the light canvas, so the in-app dark switch
no longer flashes sand → black on the first frame. Android 12+: new
`crowd_mark_android12_1024.png` (mark at 69 %, inside the 2/3 circle mask) and no icon
background colour (icon box 288 dp instead of 240). The mark is recoloured to Home's current
accents (Start #C4472F, Join #4C875A, QR #C06F1E); it still carried the pre-2026-09-29 tones.
The Startup and onboarding wordmark now reads "Crowd." like Home's. Beta prompt: Skip and
Yes are equal halves (at 1:2 the Spanish/Slovenian skip label wrapped into a clipped
"Omitir por ah…").
**Why:** Owner request — a branding pass over the first-run screens. The Android 12 mask cut
off the mark's sides and bottom corners (mark reached 480 px from centre, mask radius 341 px).
**Flag / key:** none — UI only, no runtime DSP behaviour.
**A/B expectation:** n/a. Launch time unchanged.
**Revert:** `git checkout -- lib/features/startup lib/features/home/home_screen.dart pubspec.yaml
assets/icons/crowd_mark_1024.png android/app/src/main/res ios/Runner/Assets.xcassets` and delete
`assets/icons/crowd_mark_android12_1024.png`, `test/features/startup/crowd_mark_painter_test.dart`.
**Outcome:** untested on device.

### 2026-09-30 — Home cards: one opening motion, a nearby card that needs no tap
**What:** Every page now opens with one route (`appRoute`): it grows out of the card that was
tapped (clip from the card's rect and corner to full screen, fade-in, 350/300 ms) and folds
back into it on Back; with no card it opens from 90 % of the screen. Replaces the Start zoom
(`appRouteZoom`, removed), the fade + 3 % rise and the slide from the left on the option
cards. Nearby card: Home requests NAN/BLE by itself once on open; nothing found / no network
⇒ the card is not tappable (no dimming); one settled show ⇒ joins; two or more ⇒ a
`NearbyPage` sub-page (was a bottom sheet). Home no longer routes to `GroupModeScreen`.
QR card: a permanently denied camera opens the app's system settings instead of doing
nothing.
**Why:** Owner request — the card should search on its own and every card should open the
same smooth way. The zoom grew from screen centre while the Start card sits in the lower
half, and scaled Home behind it.
**Flag / key:** none — UI only, no runtime DSP behaviour.
**A/B expectation:** n/a.
**Revert:** `git checkout -- lib/common/app_router.dart lib/features/home` (+ restore
`nearby_sheet.dart`).
**Outcome:** untested on device.

### 2026-09-30 — First-run popups on the new tokens, and four of them fixed
**What:** Onboarding, the force-update gate, the first-launch beta ask, the battery
prompt and the first-show intro overlay are redrawn in `CrowdTokens` (sand/near-black
canvas, Geist, terracotta primary, dark-mode aware); the beta ask uses the plain-words
copy of the Settings switch. Fixes: onboarding can no longer be left by Android back
(skipped the photosensitivity ack) and `onboarding_done` is written only after the last
slide; the update gate cannot be dismissed into an empty screen and re-fetches remote
config before re-checking (the cache was only refreshed after Home, so a switched-off
`force_update` never cleared); the battery sheet counts any close as "shown" (a swipe
brought it back every show), waits for the first-show intro instead of stacking on it,
and is localised; the mic "go to settings" snackbar is localised.
**Why:** Owner: every popup at start should be in the new branding and actually work.
**Flag / key:** none — UI only.
**A/B expectation:** n/a.
**Revert:** revert `onboarding_sheet.dart`, `startup_screen.dart`, `home_screen.dart`,
`battery_optimization_prompt.dart`, `visualizer_intro_overlay.dart`,
`permissions_service.dart` and the two hunks in `visualizer_screen.dart`.
**Outcome:** untested on device.

### 2026-09-30 — "Your show" iteration 5: Coral, effect scenes, one Public switch
**What:** Aurora (near-black + mint) left the palette grid; new palette Coral
(`#2E3A8C` indigo + `#F0806A` coral, dL 0.295) appended to `ColorPalette` and put in
its place. Custom is one cell now, far right on the second row (the cell before it is
empty). Effect cards: unselected ones show a still frozen mid-action; the selected one
plays a scene — three phones held up in a dark room running the effect in sync at
120 BPM (Flash drawn from the back, torch firing). The show card's "Let others join" +
"Visible nearby" switches are folded into one **Public show** switch at the bottom
(QR-only mode is gone: public = found nearby and joinable, off = only this phone). Two
new rows above it: **Brightness follows the music** (same provider/key as Home's
settings) and **Guest effects** (`GroupSession.allowGuestEffects`, already carried in
join ack + settings sync byte 14).
**Why:** Owner review of the page: the black-green pair read as a dead screen, the two
sharing switches read as the same switch twice, and a still swatch did not tell a host
what the room would look like.
**Flag / key:** none — UI only, no runtime DSP change.
**A/B expectation:** n/a.
**Revert:** revert the diff to `setup_screen.dart`, `setup_cards.dart`, `models.dart`
(keep the `coral` enum value if any build with it shipped — the wire sends the index).
**Outcome:** untested on device.
### 2026-10-01 — A new analyzer per show: `show_fresh_analyzer` (dark); `bpm_range_*` per detector (issue-3)
**What:** (1) `BeatDetector`'s `bpm_range_*` bounds are per instance (were static; `kMinBpm`/`kMaxBpm` → `minBpm`/`maxBpm`, the analyzer reads `isRailed`). (2) `AudioReactiveController.beginShow()`, called in `VisualizerScreen.initState`, replaces the process-wide `AudioAnalyzer` with a new one when the outgoing analyzer has `show_fresh_analyzer` ≥ 0.5. Not called on resume, watchdog restart, permission retry, rejoin, or by the org dash. (3) `remote_cfg` logs `sfa` (this show started fresh) and `sfa_cfg`.
**Why:** SPEC R7. The controller lives for the process, so its analyzer carried show 1's config (~320 keys parsed "absent = keep") and learned state (`_dwell`, `_bex*`, `_useNativeBpm`, …) into show 2 until show 2's row arrived, and for the whole show if the fetch was empty; the static range survived even a new analyzer. The issue's proposal (reset the range in `reset()`/constructor) was rejected: `reset()` runs mid-show on resume and the watchdog, which do not re-fetch the row, so the show would fall back to 40/192 after backgrounding. Eval (51 tracks): 65.97 → 65.97, run-1 event logs byte-identical base / flag off / flag on (one truncated base run-2 log, infrastructure) — eval builds one analyzer per run and cannot see this; the proof is the new controller test (fails with the range static, fails without the swap).
**Flag / key:** `show_fresh_analyzer` (default 0; B arm 1). The range change has no flag: in the app there is one `BeatDetector` per analyzer, so static and per-instance are identical while the analyzer is not replaced.
**A/B expectation:** device: second play of a file in one process = first play (show log), `sfa` = 1 from show 2 on; fleet: no change in per-show metrics except the first seconds of non-first shows.
**Revert:** `show_fresh_analyzer` = 0 (acts from the next show); the range change: revert the commit.
**Outcome:** still measuring.

### 2026-10-01 — Quiet rooms freeze the colour: `ng_floor_rms`; confirm window re-measured; startup trackers (all dark)
**What:** (1) `ng_floor_rms` makes the screen noise-gate floor (raw rms 0.020, fixed since the first commit) a remote key. (2) `bl_op_warm` feeds the onset phase trackers from the first frame. (3) `calm_fast_min_ms` (200) for the calm fast return. (4) The device show log now carries `gbeat` rows and `calm_on/off` markers. (5) eval reports `pulse_max_hold_s`, the longest colour hold in `pulse` (not scored or gated — SPEC G12).
**Why:** a device-test with the speaker 8.5 dB quieter (phone rms 0.009) held one colour for 20–85 s on 8 of 12 tracks: the 0.020 floor scales the native OSF under BeatPresence's 0.55 edge, `bl_heard` hears nothing and blocks BarCadence and the watchdog. Reproduced offline at −26 dB (2 swaps vs 179). Separately, the beat clock stayed in `searching` all 90 s on `d3_124_contrast` because the native beat lands one frame before the phase crossing (`bc_confirm_window_frac`, dark since 2026-09-22, fixes it).
**Flag / key:** `ng_floor_rms` (0.003 proposed), `bc_confirm_window_frac` (0.25), `bl_op_warm` (1), `calm_fast_min_ms` (200).
**A/B expectation:** at low `avg_gain`/distance: swaps/min up, `wd` share down, no hold > 5 s in music; `searching` share down; first stable swap earlier.
**Revert:** remove the keys (Dart defaults are the old behaviour).

### 2026-09-30 — Calm when the beat is gone: `pulse_state` (dark)

**What:** `lib/audio/pulse_state.dart`: PULSE / NO PULSE from the periodicity of broadband
attacks (bands rising together; a single-band note does not count), with a fast return on
four even attacks. In NO PULSE BarCadence swaps every 4th beat on its grid, every forced path
is held, the brightness dims. The `bl_heard` hit swap is tagged `blh`. Corpus 6 → 27 tracks
(drops, build-ups, ramps, breaks, vocals, ballad). `display_latency_ms` 85 → 38, measured on
SM-G780G by device-test. Show log gains `gbeat` (BarCadence's grid) rows.
**Why:** owner: errors show when the beat goes and only singing / piano / guitar is left.
**Flag / key:** `calm_enabled` (default 0) + `calm_*`.
**A/B expectation:** eval 70.92 → 77.94; no_pulse violations → 0 on 9 of 10 tracks; steady
beats ±1. Device: `calm_on`/`calm_off` events, fewer swaps in speech/vocal parts.
**Revert:** `calm_enabled` = 0.
**Outcome:** eval kept; device A/B running.

### 2026-09-30 — One config table, the show log (dark), device-test, replay page

**What:** (1) **One config table.** `dsp_config` row **10** (min_app_version 1.6.7) holds
the complete live config — the 1.6.7 `dsp_version_config` row merged with v2 row 8, 187
keys — plus `cfg_source_v2_only` = 1. New builds read only that row; older builds merge the
frozen `dsp_version_config` row underneath and get the identical map (verified: 0 keys
differ). `tools/cfg_write.sh` now writes only v2 (`set k=v`), refuses `version`, and
`check` requires a complete row. (2) **Show log** (`lib/core/show_log.dart`): every visual
event of a session, lossless, in the eval's schema — the eval runner uses the same class.
Gzipped parts in Storage `show-logs` (anon may insert, never read or overwrite), index table
`show_logs` (`supabase/20260930_show_logs.sql`, applied, mirrored in bootstrap.sql). Parts
wait on disk until an upload succeeds. (3) `make device-test`: sync marker + track from the
laptop speaker, show log fetched from Supabase, aligned by the marker's click pattern
(within 11 ms on a simulated log), scored with the eval's metrics. (4) `tools/eval/replay.html`
replays a show log (eval or phone). (5) Crash reports: all 300 (one debug session on
SM-G780G, 2026-09-28 13:17-13:29) are the setup-bar layout family fixed in `ce7e987`; none
since.
**Why:** Phase 3 of the eval system (owner, 2026-09-30).
**Flag / key:** `showlog_enabled` (default 0; no column — v2 params), `cfg_source_v2_only`
(v2 row 10 = 1).
**A/B expectation:** no visual change. With `showlog_enabled` = 1, `show_logs` gains one
row per session and parts of roughly 400 KB/h gzipped (estimate, unmeasured).
**Revert:** single table — `update dsp_config set active=false where id=10;` (row 8 and the
per-version row apply again). Show log — `showlog_enabled` = 0.
**Outcome:** config verified identical; show log needs an APK.

### 2026-09-30 — Offline eval system (`make eval`) and `se_audio_clock` (dark)

**What:** `make eval` runs every `corpus/` track through the real pipeline and scores it
against `docs/SPEC.md` (eval/score.json, eval/report.html). The native DSP runs unchanged on
the JVM (`tools/jvm-harness`: `AudioReactivePlugin.kt` compiled from the app sources against
`android.jar`, seven runtime shims); AudioAnalyzer, the screen's noise gate and SwapEffect run
unchanged in `tools/eval/run_eval.dart`. References come from beat_this + HPSS
(`tools/corpus/make_reference.py`), overridable per track. Six synthetic seed tracks.
`make eval-compare BRANCH=x` diffs two branches. New dark flag `se_audio_clock`: SwapEffect
gets the audio frame's timestamp instead of `DateTime.now()`.
**Why:** Stop tuning by feel (owner, 2026-09-30). The first eval run was not deterministic:
`BeatDetector`'s `bpm_range_*` bounds are static, so a second show in the same process starts
on the previous row's range until its own row lands (eval puts the compiled range back
through the config path before each run; the app is unchanged there). With simulated delivery jitter
(`--clock wall`) all six tracks lose determinism at an unchanged score (67.24 vs 67.25);
with the audio clock all six are byte-identical run to run.
**Flag / key:** `se_audio_clock` (default 0, no column — switch via `dsp_config` v2 params).
**A/B expectation:** no swap-rate or cadence change; on a device show log (Phase 3) two plays
of the same file give the same swap times. Eval: total unchanged, deterministic = true.
**Revert:** `se_audio_clock` = 0 (or absent). The eval tooling touches no runtime path.
**Outcome:** still measuring (needs an APK with the flag).

### 2026-09-29 — Home as a 3-wide grid, a Settings page, the beta in plain words

**What:** Home's lower half is one 3-wide grid: Follow us and Website on the left, the
carousel as a 2x2 block on the right, then Audio, Feedback and Settings as squares. Card gap
6 dp (`homeGap`); the seam under the primary row takes whatever the window has left, so the
sheet ends one reserve above the navigation bar. The lower cards are faded steps of the
primary palette at one lightness (owner palette): Follow us faded terracotta `#D8B3A3`,
Website cool stone `#BFC3C8`, Audio greige `#D6CDBB`, Feedback faded ochre `#E3C9A0`,
Settings olive `#BFC4AC`. The carousel shows three show photos
(`assets/images/carousel/`, `BoxFit.cover` — cropped, never squeezed — under a matte
colour filter: saturation 55 %, contrast 80 %, warm lifted blacks), no effect label, no
"selected" tick. All lower-card icons are 24 dp outlined in one fixed slot; the Instagram
mark keeps Material's 2-in-24 inset; Start's play glyph is a 56 dp disc. Wordmark reads
"Crowd.".
Improve and Privacy left Home for a new Settings page (`HomePage.settings`): language, dark
mode, notifications, permissions; privacy, terms, licences — and at the foot one beta card
(what it is, what is sent, what never is, the opt-in, an inline "Delete my data") with the
build stamp under it, all on one 360x800 screen. Dark mode and notifications are stored only
(`settings_*` prefs). Language works: a sheet with "phone language" and the nine locales,
applied app-wide at once via `appLocaleProvider` → `MaterialApp.locale`, kept under the
`app_locale` pref (none = follow the phone, as before). Privacy and terms open
crowdapp.live/privacy and /terms in the browser (the in-app privacy page and its strings are
gone); licences is an app-styled page (one compact row per package, small type, sorted), and the
bundled OFL fonts (Geist, Oswald, Roboto) are registered via `LicenseRegistry.addLicense`
from `assets/licenses/OFL.txt`. Delete-my-data opens the feedback form, since there is no
server-side delete. The Instagram/Website label and the effect label on Home are now
localised.
**Why:** Owner design pass: one grid instead of mixed widths, colour that says what is
primary, and one place for everything that configures rather than starts a show.
**Flag / key:** none — UI only, no runtime DSP behaviour.
**A/B expectation:** n/a.
**Revert:** `git checkout 515c52d -- lib/features/home lib/l10n lib/app lib/main.dart pubspec.yaml test/features/home test/app assets/images assets/licenses`
**Outcome:** checked on the emulator and on SM-G780G (debug build).

### 2026-09-29 — `tc_fast_clar` 0.6 → 0.5; the "early hold release" is already in the consensus
**What:** the default clarity for the 1 s confirmation drops from 0.6 to 0.5, which is also the
voting threshold, so every periodicity vote hurries its pair.
**Why:**
- The owner asked that consensus + periodicity (clarity ≥ 0.6) agreeing for ≥ 3 s release the
  floor-guard / dwell hold early, instead of `tdw_release_ms` 20 s.
- That already happens, and sooner. When the consensus overrides, `_dwell.adopt()` commits its
  value. Once the floor guard sees a candidate that is no longer a drop from the committed value,
  it releases on its next frame.
- What still delayed run 2 Modjo (13 s) was confirmation. BEX settles on 126 at 8 s, and the
  periodicity sits at clarity 0.48–0.59 until 13 s, so the pair waited the 4 s window.

**Measured (±4 % of truth, time to the right tempo then 5 s stable):**
- 0.5: run 2 Modjo 13 → 10 s, run 2 Highway 15 → 13 s, Fisher 4 / 4 s. Accuracy run 2 Modjo
  99 → 100, run 2 Highway 96 → 97, run 2 D.R.E. 89 → 90, nothing under base. Field 63f wrong
  windows 22 → 20.
- 0.45 (vote and hurry): run 1 Believer 98 → 89. Rejected.

**Not reachable:**
- ≤ 5 s on run 2 Modjo: no two detectors agree before 9 s (IOI 175, bank 84, BEX unstable).
- Tracks with a drum-less intro (D.R.E., Highway, WMU) measured from the track start. Counted
  from the drums, Highway is 0 s, Fisher 0–1 s, WMU 11–16 s (drum entry uncertain).

**Flag / key:** `tc_fast_clar` (default 0.5).
**Revert:** `tc_fast_clar` = 0.6.

### 2026-09-29 — Periodicity voter + fast confirmation in the tempo consensus (`tc_period`, dark)
**What:**
- `pulse_periodicity.dart` is split out of `density_heard` (no behaviour change: shadow clarity
  and swaps byte-identical on 6 traces). It holds the OSF autocorrelation (10 ms ring, best lag
  300–1000 ms, side-lag baseline).
- With `tc_period` the analyzer measures it over 4 s every 500 ms, folds the lag into 90–180 BPM,
  and `tempo_consensus` counts it as a fourth voter from clarity 0.5.
- A pair it backs at clarity ≥ 0.6 is confirmed after 1 s instead of 4, and stays confirmed while
  the pair lasts, whoever makes it up.

**Why:** owner, after run A: the tempo must adapt within ~2 s, at most 5.
- The measured cause of the slow start is not the detectors. `tfg` (floor guard) holds the first
  value through the "soft" intro, and the dwell releases it only after `tdw_release_ms` 20 s:
  run 1 Modjo sat on 188 until 26 s while BEX, bank and periodicity said 125 from 5–6 s.
- `tfg_enabled` = 0 fixes the start (26 → 7 s) but costs run 2 Modjo 87 → 62 and Believer
  98 → 65, so the consensus now outvotes it instead.

**Measured (±4 % of truth, 1 s steps):**

| Trace | base → `tc_consensus` → + `tc_period` |
|---|---|
| run 2 Modjo | 87 → 96 → 99 |
| run 2 D.R.E. | 86 → 87 → 89 |
| t2 | 56 → 56 → 100 |
| t5 | 98 → 98 → 100 |
| s2 | 71 → 90 → 100 |
| x1 | 39 → 45 → 54 |

Every other truth track is equal or better.

**Time to the right tempo (then 5 s stable):**

| Trace | base → `tc_consensus` → + `tc_period` |
|---|---|
| run 1 Modjo | 26 → 10 → 6 s |
| run 2 Modjo | 37 → 19 → 13 s |
| Fisher | 5 / 9 → 4 / 5 s |
| s2 after the drums | 23 → 13 → 6 s |
| t4 / t5 | 8 → 6 s |

Counted from the drums: Highway 0 s, Fisher 0–1 s, WMU 11–16 s (drum entry uncertain).

Field wrong windows against the local mode (no truth): 2def 11 → 10, 63f 17 → 22, c32 15 → 30.

**Measured and NOT done:**
- A BEX below its score floor no longer published after 3 s: every fallback regressed a truth
  track.
  - Fall back to the periodicity: run 1 Believer 98 → 93.
  - Fall back to the last consensus (20 s): Believer 93, field 63f 17 → 57.
  - Fall back to the arbiter: Highway 98 → 77, WMU 73 → 46.
  - On these traces the held BEX is usually right. The consensus already replaces it when two
    detectors disagree with it.
- A no-swap gate until the tempo is confirmed: confirmation is still 6–13 s on Modjo, over the
  owner's 5 s limit.
- Periodicity vote from clarity 0.3: run 1 Believer 98 → 97 (bank + a 0.35 periodicity on ¾).

**Flags off:** byte-identical (6 traces, shadow clarity included); suite 2015 green.
**Flag / key:** `tc_period`, `tc_period_min_clar` (0.5), `tc_fast_ms` (1000), `tc_fast_clar` (0.6);
needs `tc_consensus`. Arrival is logged as `tcp`.
**Revert:** flag to 0.

### 2026-09-29 — Tempo consensus: two agreeing detectors outvote the published tempo (`tc_consensus`, dark)
**What:** `tempo_consensus.dart` has the last word on the tempo in `AudioAnalyzer`, after
`bp_tempo_hold`.
- Voters are the native bank, the Dart IOI (not while railed), and BEX only while it is stable.
- When two voters agree within ±4 % for 4 s and the published tempo does not, the pair's mean is
  published. BEX's held value and the dwell adopt it.
- Exception: a pair that is a metrical alias (2, ½, 3:2, 2:3, 4:3, 3:4) of a BEX that was stable in
  the last 2 s does not override.
- `tools/replay_show.dart` now logs every detector once a second (`e:"tmp"`).

**Why:** the owner put tempo accuracy first after run A (469b656d, +101).
- The published tempo is BEX's 100 % of the time on the test-day replays, and BEX keeps its last
  stable value until it is stable again.
- Nothing let two other detectors that agree with each other overrule it.
- Run A telemetry: BEX measured the piano intro's chord intervals (141, then 94–104), the tempo
  jumped to 100.5 at 34 s, and `bp_tempo_hold` v1 republished it until 300 s. BeatPresence was
  0.00–0.36 the whole track while the IOI said 124.4 (`bp_hold` events). Track 2 then held 159.6.

**Measured (published within ±4 % of the true BPM, 1 s steps):**

| Trace | Before → after |
|---|---|
| Modjo | 78 → 99 / 87 → 96 |
| D.R.E. | 87 → 93 / 86 → 87 |
| s2 (speech → drums) | 71 → 90 |
| x1 | 39 → 45 |
| every other test-day track and golden | unchanged |

- Field traces, where there is no truth:
  - field_63f at 120 s (Levels, bank 128): 192 → 129.
  - Wrong windows against the local mode: 63f 17 → 24, c32 15 → 27. On c32 1590–1710 s the
    consensus flips between 88 and 146 where bank and IOI move together.
  - An 8 s window gives 22 / 20 wrong windows but Modjo only 96 / 94, so the default stays 4 s.

**Rejected on the way:**
- BEX voting while unstable: run 2 Highway 96 → 92.
- A 3 s window: same loss.
- No alias guard: run 2 Believer 98 → 93, where bank + IOI agreed on 94 = ¾ of 125.

**Not done (measured, did not pass "no regression"):**
- A hold independent of BeatPresence (publish a new tempo only when corroborated): WMU run 2 80 → 98,
  D.R.E. +4, x2 44 → 100, but t4 / t5 100 → 92, b1 100 → 94, run 2 Highway 96 → 80.
- `bp_tempo_hold` = 0: Believer 98 → 83, Highway 98 → 87 / 96 → 80.
- A no-swap gate until two detectors agree: first confirmation takes 3–17 s at 1 s agreement,
  ~50 s on WMU / x1 / x2, and at track changes it can confirm the previous song's alias (4:3 / 3:4).

**Flags off:** replay byte-identical on 10 traces; full suite 2005 green.
**Flag / key:** `tc_consensus`, `tc_tol` (0.04), `tc_agree_ms` (4000); `dsp_config.params`, no
migration.
**A/B expectation:** published tempo follows bank + IOI when they agree; fewer 3:2 / ×1.5 holds.
**Revert:** flag to 0.
**Outcome:** run A trace still to be replayed.

### 2026-09-29 — `bl_density_heard` v2: hearing decides only when to stop (dark)
**What:** v1 (below) mapped clarity to a stride. v2 keeps the every-beat stride of the beat engine
as the default. The flag only thins the colour when there is evidence that no beat is playing.
- **Evidence of a beat** is a clear pulse in one of three clarity windows:
  - 8 s clarity ≥ 0.26, counted only while the 3 s clarity is still ≥ 0.15. This keeps the end of
    the previous song from counting as evidence.
  - 3 s clarity ≥ 0.40.
  - 2 s clarity ≥ 0.50. This is the fast way back in.
- **Every beat** while evidence was seen within the last 6 s.
- **After 6 s without evidence:**
  - the colour holds only if two witnesses agree: 8 s clarity < 0.20 AND BeatPresence < 0.10;
  - otherwise the colour swaps once a bar.
- **In hold** nothing changes the colour: no watchdog, and no `bl_heard` hit after a pause (in v1 a
  piano note after a pause swapped the colour 42 times in 200 s of Adele).
- New keys: `bl_dh_ev`, `bl_dh_fresh`, `bl_dh_ev3`, `bl_dh_ev2`, `bl_dh_release_ms`, `bl_dh_hold_bp`.
  `bl_dh_beat`, `bl_dh_hyst` and `bl_dh_window_ms` are gone; v1 was never enabled.

**Why:** the owner rejected v1 because rock and pop got too sparse (Believer 0.44–0.63 swaps per beat,
Highway to Hell 0.30–0.43, D.R.E. 0.58), and because every beat came back only 6–12 s after the
drums. The beat engine alone is right about 90 % of the time on drum music, and the density must
not take that away.

**Why these partners.** Measured on test-day runs 1 + 2, the goldens and the field traces:
- A clear pulse is rare in calm material. 8 s ≥ 0.26 appears in 2.0 % of calm samples, 3 s ≥ 0.40
  in 1.3 %, 2 s ≥ 0.50 in 0–1.4 %.
- BeatPresence is NOT evidence of a beat. On pink noise bp ≥ 0.5 appears in 13 % of samples,
  bp ≥ 0.25 in 46 %, and regular-onset counts are similar.
- It is a good second witness for "no beat": its calm p90 is ≤ 0.19.
- Every 2nd as the in-between level put calm material above 0.3, so it is every bar.
- Requiring two evidence steps in a row lowered noise but cost drums more (Highway 0.62 → 0.56,
  re-entry 2.5 → 26 s).

**Replay, swaps per tempo beat.** Arms: flags off → A (`bl_phase_live`) + `bl_heard` → + v2.

| Track | Run 1 | Run 2 |
|---|---|---|
| Fisher (drop) | 0.99 → 0.99 → 0.99 | 1.00 → 1.01 → 1.01 |
| D.R.E. | 0.91 → 0.91 → 0.87 | 0.98 → 0.99 → 0.95 |
| Believer | 1.01 → 0.92 → 0.81 | 1.01 → 0.94 → 0.92 |
| Highway to Hell, drums in | 1.01 → 0.99 → 0.88 | 0.96 → 0.93 → 0.66 |
| Modjo | 0.94 → 0.91 → 0.83 | 0.90 → 0.89 → 0.81 |
| Wake Me Up, drums in | 1.01 → 0.93 → 0.76 | 0.98 → 0.94 → 0.84 |
| Adele | 1.00 → 0.85 → 0.21 | — |
| TEDx speech | 0.53 → 0.48 → 0.39 | — |
| Wake Me Up verse | 0.99 → 0.88 → 0.47 | 0.99 → 0.88 → 0.36 |
| silence (swaps) | 15 → 0 → 0 | — |

Other traces:
- Drum goldens: identical to A + `bl_heard`.
- Pink noise: 0.73 → 0.26. Speech golden: 0.50 → 0.11.
- Field bars with bp ≥ 0.5: 0.89–0.93 → 0.88–0.90. Bars with bp < 0.1: 0.74–0.82 → 0.31–0.35.

**Back to every beat after the drums:** t4 / t5 0.8 s, spliced s2 2.3 s, Highway and Fisher already
there. Run 2 Highway (from hold): 22 s. Wake Me Up: 3.4 s in run 2, 11 s in run 1 (drum entry
uncertain).

**Targets not met:**
- Drums ≥ 0.85: missed by Modjo (0.81–0.83), Believer run 1 (0.81), Highway run 2 (0.66) and
  Wake Me Up run 1 (0.76).
- Calm ≤ 0.3: missed by the speech (0.39) and the Wake Me Up verse (0.36–0.47). About 10 s at the
  start of a calm track carry the previous song plus the release.

The rest is the input: guitars and a dense room mix flatten the OSF pulse to ballad level for
stretches.
**Flags off:** replay byte-identical on 26 traces.
**Flag / key:** as above, `dsp_config.params`, no migration.
**A/B expectation:** `dh.1` ≈ windows with `bp_50` ≥ 0.5; `dh.0` in calm / speech windows; swaps per
beat unchanged in drum windows.
**Revert:** flag to 0.
**Outcome:** field test.

### 2026-09-29 — Swap density from the heard pulse (`bl_density_heard`, dark) — v1, superseded by v2 above
**What:** `density_heard.dart` measures pulse clarity. It takes the continuous native OSF,
resampled to 10 ms over an 8 s window, and finds the autocorrelation peak at the best lag in
300–1000 ms. Its score is that peak minus the mean autocorrelation at 0.6/0.7/0.8/1.2/1.3/1.4 × the
lag. A new score comes every 0.5 s. With the flag on, the score sets the BarCadence stride:
- under 0.20: hold, no swap; the flywheel keeps counting and the brightness keeps following energy;
- 0.20–0.30: every bar;
- 0.30–0.40: every 2nd beat;
- above 0.40: every beat.

Each boundary has ±0.03 hysteresis. A stride change lands where a bar opens, except a rise to
every beat, which is immediate. The 170 BPM cap stays a ceiling. The watchdog does not fire in
hold. Before the first full window the tempo rule applies. The clarity is measured in every arm
(telemetry `clar_10/50/90`, and `dh` = the stride it asked for). `BarCadence.beats` / `lastBeatMs`
and the effect's `onBarBeat` / `onHeardOnset` / `onDensity` callbacks are telemetry only.
**Why:** the owner wants swap density to follow how much rhythm is heard right now, not the tempo.
The first proposal was the share of beats with a heard onset near them (hitRate). Measured on
test-day run 1 and the goldens, it sits at chance for 20–35 % of the beats of drum tracks
recorded in the room: at Modjo's correct 126 BPM, 0.4–2 edges arrive per beat in random phase.
Pink noise read 0.53. A grid that returns from a break 0.4 beat off reads as "no rhythm". It was
dropped for pulse clarity.
**Thresholds** come from runs 1 + 2, the goldens and field_2def / 63f / c32, using 0.5 s values:
- hold 0.20 / 0.25 / 0.30 puts drums in hold 18 / 25 / 32 % of the time (field bp ≥ 0.5:
  2 / 4 / 6 %; Highway to Hell 43 / 59 / 70 %), and leaves calm material out of hold
  6 / 4 / 2 % of the time;
- beat 0.40 / 0.45 / 0.50 gives drums every beat 47 / 37 / 27 % of the time (field 81 / 67 / 52 %),
  and calm material 1 / 1 / 0 %.

**Replay, swaps per tempo beat.** Arms: flags off → A (`bl_phase_live`) + `bl_heard` → + `bl_density_heard`.

| Track | Run 1 | Run 2 |
|---|---|---|
| Adele | 1.00 → 0.85 → 0.15 | — |
| TEDx speech | 0.53 → 0.48 → 0.17 | — |
| Wake Me Up verse | 0.99 → 0.88 → 0.26 | 0.24 |
| Fisher | 0.99 → 0.99 → 0.99 | — |
| Modjo | 0.94 → 0.91 → 0.79 | 0.79 |
| D.R.E. | 0.91 → 0.91 → 0.58 | 0.76 |
| Believer | 1.01 → 0.92 → 0.44 | 0.63 |
| Highway to Hell, drums in | 1.01 → 0.99 → 0.43 | 0.30 |
| Wake Me Up, drums in | 1.01 → 0.93 → 0.52 | 0.57 |

Rock and pop through the phone microphone sit at clarity 0.19–0.40, because sustained guitars
flatten the OSF pulse. The lowest band (`bands[0]`) lifts Highway to 0.28–0.36, but it also lifts
an acoustic verse to 0.29–0.31. It was measured, not used.
**Flags off:** replay byte-identical on 26 traces.
**Flag / key:** `bl_density_heard`, `bl_dh_hold` (0.20), `bl_dh_beat` (0.40), `bl_dh_hyst` (0.03),
`bl_dh_window_ms` (8000); `dsp_config.params`, no migration. Arrival is logged as `bdh`.
**A/B expectation:** `dh` mostly `0` in calm / speech windows, and swaps per beat down there. In
rock and pop, swaps per beat drop to 0.3–0.6 — the owner judges by eye whether that is too sparse.
**Noted for later:** Modjo 170–200 s: the grid held 112 BPM while the clarity lag said 125.
**Revert:** flag to 0.
**Outcome:** field test.

### 2026-09-28 — Fix: nb_v2 octave demotion crashed the app (ArrayIndexOutOfBounds)
**What:** the native octave demotion (`updateTempoTracking`) now moves the lock on the bank that
produced the winner — `nbCands` / `nbRes` with `nb_v2` on, `tempoCandidates` / `resonators` off —
via `demoteToHalf` (`OctaveDemotion.kt`). With nb_v2 it also moves the sticky winner (`nbWinner`)
and restarts the stability count on the half. The v1 path is unchanged bit for bit (unit test).
**Why:** with `nb_v2` = 1 (live on 1.6.7) the winner index came from the 71-candidate v2 bank but
indexed the 29-entry v1 arrays: a winner >= 118 BPM threw on the audio thread and killed the app
(9034868e +87 at 11:42, 47579b2d +97 at 23:33 — run 2 of the test day: a memory re-lock set the
native tempo to 175.3 with conf 0.55, winner 154 BPM = index 47). A winner under 118 BPM moved mass
in the unused v1 bank and set the native tempo to a v1 candidate, which the v2 bank then pulled
back; no session with nb_v2 on logged a demotion (`beat_sample.oct` = 0 in all 15), so none ran
that path.
**Behaviour change:** with nb_v2 a demotion now sticks on the v2 bank (before: crash, or a
demotion the bank undid). Native only — Dart replays of recorded traces cannot show it; 16 traces
with flags off byte-identical, as expected.
**Flag / key:** none (bug fix). `native_octave_fix_enabled` still switches the demotion off.
**Revert:** `git revert` of this commit.

### 2026-09-28 — Phase 2 step 2: no heard onset, no swap (`bl_heard`) + anti-phase on nb / osf (dark)
**What:**
- `bl_heard` (`heard_gate.dart`): a BarCadence swap (grid, free flywheel, coast) needs an onset
  — native OSF edge or native isBeat edge — within the last 2 beats (`bl_heard_beats`; the
  approved window [beat − 1.5 beats, beat + 80 ms] counted back from the commit, which happens
  one lead before the beat). An onset after such a gap swaps AT ONCE in every clock state and
  snaps the grid; the textural (beat-less) path fires only if something was heard lately; the
  watchdog fires only on a frame with a heard onset. Brightness × `bl_heard_dim` (0.7) once
  nothing was heard for 2 beats, smoothed by the brightness layer. Blocks `blocks.hd`; hit
  swaps are `hear.hit`.
- `bl_pl_antiphase`: while `bl_phase_live` lets nb or osf lead, a rolling AntiphaseGuard tests
  their phase against the kick rise and flips it by half a beat on 2 × 8-beat evidence.
- Test material: `tools/splice_trace.py` builds spliced traces from real goldens (chords +
  silence / room tone, speech intro → drums, vocal only, steady kick, a real-drums field
  excerpt) and WAVs whose native fields come from `tools/native_sim.dart` (EMIT=1 TAG=.sim);
  `tools/step2_eval.py` scores them. Test day: `scripts/test_day.js`, `docs/test_day.md`.
**Why:** Highway to Hell intro swapped in the silence on the predicted tempo. A per-beat ±W rule
is at chance on field material (±60 ms: 52–53 % vs 35–53 % chance) and would halve pop swaps.
**Replay (flags off):** swaps byte-identical on 16 traces.
**Replay step-2 traces (off → `bl_heard`):** chords + room tone: swaps > 2 beats into the
silence 18 → 0, chords with a swap 5/23 → 22/23; chords + digital silence: 10 → 0, 8/23 → 22/23;
speech → drums: first swap after the drums 0.12 → 0.38–0.76 s; steady kick 0.98 swaps/beat
unchanged; field drums excerpt 0.93 unchanged; vocal only 84 → 82 swaps/min (step 2 does not
address vocals — step 3).
**Flag / key:** `bl_heard`, `bl_heard_beats` (2.0), `bl_heard_dim` (0.7), `bl_pl_antiphase`;
`dsp_config.params`, no migration. Logged `bhd`, `bplap`.
**A/B expectation:** swaps in silence gaps → 0; pop / four-on-floor swaps per beat unchanged;
`blocks.hd` 1–3 % of swaps in bars with a beat.
**Revert:** flag to 0.
**Outcome:** test day.

### 2026-09-28 — Field-trace AUDIO recorder out of release builds
**What:** `AudioTrace` (the 16 kHz microphone PCM recorder armed by `trace_on`) moved to
`android/app/src/audioTrace/`, compiled by the debug and profile source sets only; release
compiles `src/audioTraceOff/AudioTrace.kt`, a stub whose `open` returns null. The feature trace
(`trace_<n>.jsonl`) is unchanged and stays in release behind `trace_on`.
**Why:** owner, 2026-09-28 — a release APK must hold no code path that records audio, whatever
marker file exists.
**Flag / key:** none (build type).
**Revert:** `git revert` of this commit.

### 2026-09-28 — Phase 2 step 1: live phase source, alias release, stride cap (all dark)
**What:** three independent flags, all Dart default 0.
- `bl_phase_live` (`phase_source_selector.dart`): BarCadence's phase comes from an onset tracker
  when one is confident (≥ `bl_pl_conf_min` 3), in the order bass > b01 > osf > nb (kick energy
  first; `nb` only while native conf ≤ 0.45); else from the native PLL only while it is live
  (native conf ≥ 0.3 and PLL tempo within 3 % of the published one); else nobody — the flywheel
  runs on the published tempo and ignores every grid crossing. Per-source bias
  `bl_pl_bias_<src>_ms` (bass +13 measured, others 0). `bl_ps` gains nb / b01 / osf / bass / free.
- `bph_alias_release` (`bp_tempo_hold.dart`): a hold that is 2 / ½ / 3:2 / 2:3 of bank + IOI
  while those agree ±5 % for 2 bars is dropped and forgotten. `bp_hold` gains `alias`; `oct` is
  now its 2 / ½ case; `bph_release` gains `ali`.
- `bl_stride_cap` + `bl_stride_cap_bpm` (170) (`bar_cadence.dart`): every beat up to the cap,
  every second above, back only under cap − 8; `band0` gone while on. Default cap 170, not the
  owner's 180: at 178 the 334 ms floor drops 15–35 % of swaps, up to 172 none. `bl_sw` gains cap1 / cap2 / capband.
- Telemetry: `hoffr10/50/90`, `hoffr_n` — the swap-to-beat offset against the nearest REGULAR
  onset. Replay tool: `opx` (tracker confidences), `roff`, `lead` on `blsw`.
**Why:** d85b01ad / af825476 (+94): `pll_frz` 1.0, `bl_ps` = pll on 99.7 % of swaps, `pll_r50`
1.16–1.78. Offline, bare-onset `hoff` and kick edges are at chance on field material, so the
phase is judged on the truth goldens and by `hoffr`.
**Replay (flags off):** swaps byte-identical to +94 on all 16 traces.
**Replay `bl_phase_live` = 1 vs off (16 traces):** PLL-driven share 99–100 % → 0–8 %. Synthetic
truth, swaps within ±60 ms of their median offset: t1 34 → 100, t3 70 → 95, t4 97 → 99,
t5 81 → 90, d2 57 → 100, d3 78 → 97, x2 77 → 98, x3 71 → 100, and under 85 % but better:
t2 41 → 53, d1 49 → 59, x1 57 → 60. Field `hoffr50` −48 / −26 / −11 → +3 / +9 / +2 ms;
`hoffr` p10–p90 2def −180..+152 → −77..+125, c32 −156..+145 → −97..+163, 63f unchanged.
Swaps per beat and ≥0.85 share unchanged everywhere; no-beat swaps/min 105 / 99 / 104 →
105 / 98 / 101; a3_128_plain 188 swaps, 0.99 per beat, `hoffr` +1..+44 → −19..+11.
**Replay `bl_stride_cap` = 178:** t3 (148 BPM) 0.79 → 0.99 swaps/beat; field ≥0.85 windows
67 / 52 / 66 → 90 / 64 / 80 % — but no-beat swaps/min +25 / +11 / +20 %. At 178 BPM 15–35 %
of flywheel gaps fall under the 334 ms floor (10–23 ms frames), 0 % up to 172.
**Replay `bph_alias_release` = 1:** field_63f wrong-tempo windows 12 → 18 (longest 30 → 70 s),
c32 21 → 20, rest unchanged. Not for the field.
**Flag / key:** `bl_phase_live`, `bph_alias_release`, `bl_stride_cap` (+ `bl_pl_*`); delivered via
`dsp_config.params`, no migration.
**A/B expectation:** `bl_ps` pll → ~0 with `pll_frz` ≈ 1; `hoffr50` within ±30 ms and a narrower
`hoffr10`–`hoffr90`; `hear_miss` share down on windows with a beat; swaps/beat unchanged.
**Revert:** set the flag to 0 (or remove it from params).
**Outcome:** still measuring.

### 2026-09-28 — Heard-onset telemetry: was each swap heard, and what drove it (logging only)
**What:** Phase 1 of the heard-onset redesign. No behaviour change, no new key.
`SwapHearingProbe` resolves every BarCadence swap against the onsets around its beat.
New `beat_sample` fields:
- `hear` {path: [n, onset, regular]} with path `in` (grid steering), `fw` (flywheel alone:
  grid distrusted or no crossing for 1.5 beats), `co` (coast); `hear_miss` = swaps with no
  onset within ±80 ms of their beat; `hoff10/50/90`, `hoff_n` = signed onset-to-beat offset
  (ms, + = onset after the beat) of the nearest onset within ±250 ms.
- `bl_ps` {op, pll, clk, fly}: the phase source behind each `bl` swap. `bl_sw` {slow, fast,
  band, band0, song, ovr}: which rule set the stride (`band0` = the dead-band first pick that
  puts 130–140 BPM on every second beat).
- `pll_frz`: share of frames with native tempo conf < 0.3 (the PLL then blends at 0.002 toward
  a stale memorised tempo); `pll_r50`: median PLL tempo / published tempo.
- `eg_nm`, `eg_nm_off`, `eg_nm_abs`: evidence-gate beats missed by placement (a regular onset
  within 4× the window) and their offsets; `eg_why`: reason codes per resolved beat (only
  while `evidence_gate` = 1).
`bp_hold` events gain `bank`, `ioi` (Dart detector tempo) and `oct` = 1 when the held tempo
is 2× / ½× both while they agree within 6 %.
**Why:** Phase 0 (2b6e9cd5, 858272d3, 1657f4d2): `bl` makes 99.6 % of the swaps and swaps at
the same rate with and without a regular beat (0.75 vs 0.78 per tempo beat); `pbpm` is
constant per session (158.9 / 154 / 186.9) and is what `src_mismatch` r ≈ 1.47 measures;
`bp_tempo_hold` held 208.3 in 48 of 136 holds. None of that was attributable per swap.
**Flag / key:** none — telemetry only.
**A/B expectation:** none; baseline for Phase 2. Pass criterion to come: `hear_miss` → 0.
**Revert:** `git revert` of this commit.
**Outcome:** still measuring.

### 2026-09-28 — "Your show" iteration 4: Aurora, one show card, an inline name

**What:** Palette grid is six presets plus a double-wide Custom tile (pencil + "Custom"),
laid out by hand because one tile spans two cells. Watermelon and Sunset left the grid;
Aurora (`#14201A | #6FBF98`) took their place, and a host somehow still on a retired
palette is moved to Fire & Ice. `PaletteCard` no longer sorts its pair by luminance — it
draws the table's order, which is what puts Barça's blue on the left (the two are 0.0004
apart, so the sort was deciding it on rounding). Sharing keeps its "Guests" heading and gained a card that is always on the
page, in place of the old "Let others join" row. Off it says "Only your phone"; on it grows into a 48 dp avatar, the name
with a pencil beside it, a Wi-Fi glyph over a people glyph and the head count. The network glyph is back in the header's top-right corner and opens the
network sheet. Under the hairline are three setting rows, each with its name on the left,
its current state under it and the control on the right: "Let others join", "Visible to
people nearby" (only once the room is up), and the network row, whose subtitle carries the
beacon's error or "Starting…" when there is one. The pencil opens a sheet that edits the name and the show's icon: the icon sits
left of the field and a tap on it rolls a new one (`DeviceAvatar.randomSeed`), with no
gallery to choose from. The icon is this phone's avatar seed, so a new one changes the
beacon and the guests' list with it (`DeviceAvatar.choose`, persisted, overrides the
UUID-derived seed). The invite tile is never unmounted any more, only clipped to zero
width — its Tooltip being deactivated mid-animation is the likeliest source of the
`'_dependents.isEmpty': is not true` assertion the owner hit on device. The invite tile now
opens out of the left edge of the bottom bar instead of cross-fading the whole bar.
Android gained a `currentSsid` platform call for that status line; iOS returns nothing and
the line falls back to "On Wi-Fi".

**Why:** Owner spec, iteration 4. The heading named "Guests" sat over a card about this
phone, and the rename dialog covered the page for a field the card could hold itself.

**Flag / key:** none — UI only, no remote config and no DSP path touched.

**A/B expectation:** none. The one measurable is `Analytics.paletteChanged`: `aurora`
should appear and `energy`/`sunset` should stop appearing from the phone app.

**Revert:** `git checkout -- lib/features/settings lib/common lib/core/connectivity_checker.dart lib/core/device/device_avatar.dart lib/l10n android/app/src/main/kotlin/com/crowd/lightshow/MainActivity.kt test/features/settings test/common/crowd_avatar_test.dart`

**Outcome:** untested on a device — no field build run.

**Not built, and why:** the status line does not say "All in sync" or "<k> lagging". The
host tracks `memberCount` and nothing else; there is no per-guest timing on the host side,
so both lines would be invented.

### 2026-09-28 — Start opens with a zoom, not a slide
**What:** `appRouteZoom` in `lib/common/app_router.dart` — the platform's own
`ZoomPageTransitionsBuilder` (400 ms in, 320 ms back), used by `_onStart` alone. Nothing
moves sideways: the page scales up out of the middle while Home falls away behind it.
`HomeScreen._push` takes the route builder as an optional second argument; every other
destination keeps `appRoute` (fade + 3 % upward slide). The three Home sub-pages were
already entering from the left (`openHomePage`, `Offset(-1, 0)`) and are unchanged.
**Why:** A side-entering page reads as one more screen in a stack — right for the sub-pages,
wrong for the one tap the whole app is for. The zoom has no direction to read as a stack and
is the only transition on Home that also moves the screen you came from.
**Flag / key:** none — presentation only.
**A/B expectation:** none.
**Revert:** `git checkout -- lib/common/app_router.dart lib/features/home/home_screen.dart`
**Outcome:** untested on device — `flutter analyze` clean, 1846 tests green.

### 2026-09-28 — Home scroll: one card resizes, and it no longer lags the finger
**What:** Three changes, all on Home's hand-off:
1. `CrowdTile` sets its height with a `SizedBox` instead of on the `AnimatedContainer`.
   Home drives that height off the scroll offset, so the implicit animation was handed a
   new target on every frame and restarted its 300 ms tween every frame. The card lagged
   the finger on the way up, and on the way back down it was still at its expanded height
   while the scroll had already come to rest — which is what pushed the primary row
   (nearby + QR) over the navigation bar. The `AnimatedContainer` stays for the fill, which
   is the one thing the tile actually wants cross-faded.
2. `homeMetrics.expanded` no longer divides the sheet 3:1:1. All the slack the hero gives
   up goes to the primary card; the primary row, the secondary row and the beta card keep
   their resting heights the whole way up. Four cards resizing at once read as the layout
   reflowing under the finger, and the two square cards visibly changed proportion doing
   it. `expanded.unit` / `expanded.fallback` are gone; `expanded.fills` says whether the
   window had anything left to give (it does not on a short or large-text phone, and the
   sheet scrolls instead).
3. The corner radius, the wordmark band and the secondary block's fade are one squared ramp
   each (`p * p`, `sheetHeaderHeight * p`) instead of three thresholds at 0.45 / 0.6 / 0.4.
   The band now opens exactly in step with the sheet rising, so the primary card travels one
   straight line from its resting place to the top — the old staged ramp overshot the
   wordmark row and was pushed back down, which read as a bounce.
**Why:** The scroll felt rubbery, cards changed shape on the way up, and closing the sheet
dropped the nearby and QR cards onto the navigation buttons. All three are the same root
cause plus the staged ramps; symptom 3 was the animation lag, not the layout arithmetic.
**Flag / key:** none — presentation only, no remote config, no DSP path touched.
**A/B expectation:** none. No telemetry metric moves.
**Revert:** `git checkout -- lib/features/home docs/CHANGELOG.md test/features/home`
**Outcome:** untested on device — `flutter analyze` clean, 1846 tests green.

### 2026-09-28 — "Your show" and the invite sheet: new palettes, a folding guest block
**What:** Setup (`setup_screen.dart`, `setup_cards.dart`) and the invite sheet:
1. Preset palettes replaced (`paletteColors` in `models.dart`, previews in `color_palettes.dart`):
   teal+orange #10C0E0/#F26838 (the new default for a fresh install), blue+yellow
   #3A72FF/#FFC21A, red+gold #FF3B4E/#FFC02E; purple+lime and pink+mint unchanged; mono
   last in the grid and never the default. The brief's #0F95B0 sits at HSV value 0.69 and
   the brief's navy lower still — both are under §11.3's 0.85 floor, so the shipped teal
   and blue are the lightest members of those hues that clear it. Every pair was measured
   against dL ≤ 0.45, V ≥ 0.85 and R/(R+G+B) < 0.8 before it was written down; test 27
   still passes unchanged.
2. Flash's preview is a painted cream burst on the hero's near-black (`_FlashBurstPainter`),
   not the flashlight glyph. Unselected effect labels are the page ink at 60 %.
3. The custom tile shows its own colours once they exist, with the pencil moved to the
   corner.
4. "Host a group" → "Let others join"; the section is "Guests"; "Private event" → "Private
   show"; "Event name" → "Show name".
5. Everything under the toggle folds away with it (`AnimatedSize` + `AnimatedOpacity`,
   `CrowdTokens.medium`). Status is "Starting…"/"Live" with a dot that goes green when
   guests can reach the room — and that dot is where the sixteen-tap Celebration egg now
   lives, since the colour dot in front of the name field is gone.
6. The show name is the Join screen's rounded field with a pencil on the right.
7. Capacity has one source: the join-code line says "<n>/<max> joined", the stepper says
   "Up to 20 on Wi-Fi". Wi-Fi's cap is 20 for everyone (beta no longer raises it); the
   "Up to 20 guests · Wi-Fi connected" row is gone, and the network explainer it opened
   survives only on the NAN and offline tiers, where it has something to say.
8. Private and PIN are switch rows like the main toggle, with the PIN field revealed under
   them. Join codes drop 0/O, 1/I and L (`joinCodeAlphabet`); a tap on the code copies it
   with a "Code copied" snackbar.
9. Start Light Show is terracotta #AC5045 with cream copy (`SubpageButton.onFillColor`);
   section headings on this page carry no rule (`SubpageSection(rule: false)`).
10. Invite sheet: a visible Share button, the code in full ink, and no logo in the QR's
    centre.
**Why:** Owner's UI pass on the host setup screen.
**Flag / key:** none — presentation and copy, except the two behaviour changes worth
naming: the Wi-Fi guest cap (15/20 → 20) and the join-code alphabet. Codes already handed
out stay valid; the alphabet only constrains new ones.
**A/B expectation:** none. No telemetry metric moves.
**Revert:** `git checkout -- lib/common lib/features/settings lib/features/home/widgets/home_pages.dart lib/l10n test`
**Outcome:** untested on device — `flutter analyze` clean, 1846 tests green.

### 2026-09-28 — The avatar draws its unlit cells too
**What:** `CrowdAvatar` paints all 25 dots, not only the lit ones: the unlit half is drawn
in the card fill (`emptyColor`, defaulting to `optionCard`), and the grid is centred in its
container on both axes at 72 % of the shorter side.
**Why:** A handful of dots floating on an empty square read as a few dots; a full 5×5 grid
with some of them lit reads as a made object. Owner's call.
**Flag / key:** none.
**A/B expectation:** none.
**Revert:** `git checkout -- lib/common/crowd_avatar.dart`
**Outcome:** untested on device, but re-rendered and checked as a picture —
`flutter test test/common/crowd_avatar_test.dart` writes `build/avatar_samples.png`.
Analyze clean, 1853 tests green.

### 2026-09-28 — The show card holds its own settings; a signal glyph replaces "Live"
**What:**
- The visibility control moved inside the show card, under a hairline: the block above it
  is the show, the block below is what the host can change about it. One card with a
  header, not a card with a second card beneath it. Anything added later joins it there.
- "Live"/"Starting…" is gone from the corner. In its place is one glyph for what the room
  can carry: `wifi` green on a real LAN, `wifi_tethering` amber on a direct Wi-Fi Aware
  link, `wifi_off` red with neither, muted while the probe runs — and muted whatever the
  signal is until hosting has actually come up, which is what "Starting…" used to say. The
  label survives as its tooltip and semantics (`netWifiConnected` / `netNoRouterP2p` /
  `netNoNetworkDetected`), and the Celebration egg moved onto it with the dot it replaced.
- `ConnectivityChecker.hasWifiNetwork()` is read again on open and on resume — never
  mid-edit, so the badge cannot change under a finger doing something else.
**Why:** Owner: the settings belonged to the event card, and a host standing in a bad room
needs to know that before they start, not after.
**Flag / key:** none — presentation only. The guest cap stays the constant it became.
**A/B expectation:** none.
**Revert:** `git checkout -- lib/features/settings/setup_screen.dart`
**Outcome:** untested on device. Analyze clean, 1853 tests green.

### 2026-09-28 — Previews that look like their effects; the Guests block is the join card
**What:**
- Effect previews rewritten and slowed to a 4.2 s loop. Basic is a flat fill that CUTS
  between the two palette colours with no wipe and no blend — `SwapEffect` never blends, so
  the preview must not either. Pulse is what `PulseEffectV2` draws: the frame is colour A
  and each beat sends a soft band of colour B out from the centre with a bloom at the
  source (the three static discs were a target, not a pulse). Flash is the top-left corner
  of a phone, blown up until the camera bump and the lamp are the picture, with the lamp as
  the only thing that moves.
- Guests block: the switch row is tight (48 dp, 4 dp padding), the fold and cross-fade are
  gone — the card is there or it is not — and when sharing is on the host sees the same
  filled card a guest taps in the join list, minus the chevron, with a "Live"/"Starting…"
  badge and the status dot on its top-right. Settings sit under it in their own quiet
  sub-card, starting with the Visible nearby / QR only control, which is where anything
  added later goes.
- `ShowCard` grew `filled` and `trailing` for this; the avatar keeps the page background so
  it reads against the card fill.
**Why:** Owner's review of the previews and of the Guests section.
**Flag / key:** none — presentation only.
**A/B expectation:** none.
**Revert:** `git checkout -- lib/common/show_card.dart lib/features/settings test/features/settings`
**Outcome:** untested on device. Analyze clean, 1853 tests green.
`test/features/settings/effect_preview_render_test.dart` writes the four previews at two
points in their loop to `build/effect_on_beat.png` and `build/effect_between.png`; both were
checked as pictures, not as claims.

### 2026-09-28 — Device avatars, a shared show card, an eighth palette
**What:**
1. `ColorPalette.sunset` — amber #E7A72C against plum #602238, dL 0.412, inside the ceiling
   with no new exemption. Appended to the enum (settings serialize by name, but anything
   that ever stored an index would shift under an insert); reading order is the Setup
   screen's own list. The palette grid is 2×4 again at aspect 1.35 — taller tiles than the
   1.55 it had before the one-row detour.
2. `DeviceAvatar` (`lib/core/device/device_avatar.dart`): a random v4 UUID made on first
   launch and kept in preferences — never ANDROID_ID, the advertising ID or the MAC. Only
   `seedFrom` leaves the phone: six hex characters of FNV-1a, 24 bits of a 122-bit value.
   Preloaded in `main()` so a beacon can read it without awaiting.
3. `CrowdAvatar`: a 5×5 mirrored identicon drawn as dots in one `CustomPainter`, inks from
   the palette table, cream rounded-square container, no package. A missing seed draws a
   phone glyph — a host on an older build still belongs in the list.
4. The seed rides in the NAN `serviceInfo` and the UDP `roomAnnounce` as `avatar`, and is
   parsed into `DiscoveredRoom.txtData['avatar']` at all three sites. Additive: an older
   guest ignores the key, and a beacon without it renders the fallback.
5. `ShowCard` + `CrowdSegmented` (`lib/common/show_card.dart`): one card for the nearby
   sheet, the host's own Setup block and the guest's detail screen. On Setup it carries the
   rename pencil, the status line with the green dot, and a "Visible nearby | QR only"
   segmented control — the separate Private toggle is gone, because "QR only" is not the
   absence of "visible nearby". The browse screen's `_RoomTile` keeps its own filled tile
   (it shows lock and capacity facts the card has no room for) and gained the avatar only.
6. Bottom bar: the Invite button is icon-only at a fifth of the row, 32 dp glyph, with the
   word kept as its semantics and tooltip label; Start takes the rest.
**Why:** Owner's iteration 2 on the host screen.
**Flag / key:** none. The wire change is additive in both directions.
**Scope note:** the no-scroll promise now reads "360×780 and up" — the 2×4 grid the owner
asked for is 8 dp more than a 360×640 window can hold, and there the page scrolls.
`setup_fits_test.dart` checks 360×780, 412×915 and 430×932.
**A/B expectation:** none.
**Revert:** `git checkout -- lib/common lib/core/device lib/features lib/l10n lib/main.dart test`
**Outcome:** untested on device. Analyze clean, 1852 tests green.
`test/common/crowd_avatar_test.dart` writes eight sample avatars to
`build/avatar_samples.png` for review — the picture, not a claim about it.

### 2026-09-28 — "Your show" fits one screen: no stepper, no PIN, no code block
**What:** `setup_screen.dart` is rebuilt around a one-screen budget.
- Palette is a single 40 dp row of seven tiles (six presets + custom), above a row of four
  square effect previews sized off the page width rather than a fixed 104 dp.
- Sharing is one switch. Off, its subtitle is "Only your phone"; on, it is
  "<show name> · Live" (or "Starting…") with the green dot, and tapping the subtitle opens
  a rename dialog — the name text field is gone. One more switch appears under it when
  sharing is on: "Private", "Hidden from nearby · join by QR only", default off.
- Removed from the screen: the max-guests stepper, the "Up to 20 guests · Wi-Fi connected"
  row and its network explainer, the whole PIN flow, and the join-code block with its QR
  icon.
- The bottom bar cross-fades: full-width "Start Light Show" alone, or an "Invite · <n>"
  tile at a third beside it at two thirds. Invite opens the existing QR sheet.
- Section headings carry no rule and the gaps between sections are 16 dp.
**Why:** The page scrolled on a 360×780 phone, which put the switch that shares the show
below the fold.
**Flag / key:** none, but three behaviour notes:
- `hostMaxGuests = 20` is now a constant, not a setting: `ConnectionTier`,
  `effectiveMaxGuests` and `normalMaxGuests` are deleted. `GroupRepository` already
  rejected joins past the cap with `eventErrFull`, so guests see "full" unchanged. The
  Celebration egg survives on the status dot and raises the cap to
  `celebrationMaxGuests = 50` — the one thing it still changes.
- Hosting never sets a PIN again: `isLocked` is false and `lockPin` null on every session
  this build creates. The fields stay on the wire and the guest-side handling stays, so a
  guest on an older build still parses this build's beacons. A session saved by an older
  build is read back for its name, code and public flag only — a stored PIN or guest cap
  is ignored rather than migrated, which is what keeps those users off controls that no
  longer exist.
- Private shows were already kept out of the nearby list (`DiscoveredRoom.isListable`);
  nothing there changed.
**A/B expectation:** none.
**Revert:** `git checkout -- lib/features/settings lib/l10n test/features/settings`
**Outcome:** untested on device. Analyze clean, 1845 tests green, and
`test/features/settings/setup_fits_test.dart` measures the column at 360×780, 360×640 and
412×915 against the pinned action plus a three-button inset — it fits.

### 2026-09-28 — Matte palettes, one colour table, redrawn effect previews
**What:**
1. `paletteColors` is the matte, brand-derived set (owner): Fire & Ice #0F95B0/#F26838
   (default), Barça #3A5BA8/#A8324F, Electric #6B4FA8/#F4D864, Berry #C04E8A/#A9C44A,
   Watermelon #6FBF98/#D13631, Mono #1C1B19/#F6F4E7, custom last.
2. `lib/common/color_palettes.dart` is deleted. The swatch grid and the org dashboard read
   `paletteColors` directly, so a swatch is the output colour bit for bit — the second,
   calmer preview table existed to be drifted from and was.
3. Effect previews: Basic is the screen cutting from one palette colour to the other (the
   stage-and-bloom picture described a different effect); Flash is the phone firing its
   lamp into the dark. The selected card runs one slow 2.4 s loop — two beats per loop,
   fast attack, slow decay — and only the selected one; `disableAnimations` holds every
   card on its still. Palette now comes before effect on the page, because the previews
   are drawn in the palette.
**Why:** Owner's colour direction, and the previews had to be honest about what each
effect does.
**Fixed same day:** both new animated widgets (`EffectCard`, `HeroBackground`) read
`MediaQuery.disableAnimations` from `build`/`didUpdateWidget` and started or stopped their
controller there. Registering an inherited-widget dependency outside `build`'s own frame —
and mutating a ticker inside it — tripped `InheritedElement.notifyClients`'s "check that it
really is our descendant" assertion on hot reload. Both now read the flag and drive the
controller in `didChangeDependencies`, and `build` has no side effect.
**Flag / key:** none — but two viewer-safety rules changed shape and must be read before
anyone touches the table again:
 - §11.3's HSV-value floor of 0.85 is **gone**. Every matte colour sits under it. It was a
   taste rule (it stopped washed-out palettes), and the owner made the opposite call.
 - The luminance-gap ceiling of 0.45 stands, now with **two** named exemptions: Mono
   (dL 0.907, exempt since 2026-09-14) and Electric (dL 0.575). Test 27b pins that list so
   it cannot grow quietly.
 - Untouched, and not negotiable: the 334 ms swap floor (WCAG 2.3.1's three-per-second
   boundary), §11.4's reduced-flashing mode, and the saturated-red ratio — the two reds in
   the new set measure 0.57 and 0.67 against the 0.8 limit.
**Migration:** nothing to migrate. No preset was removed — the six enum slots were
recoloured — and the app stores no palette in preferences; org presets persist the enum
name, which did not change. Custom palettes are untouched.
**A/B expectation:** none.
**Revert:** `git checkout -- lib/common lib/features/settings lib/features/group_mode/org_dash_screen.dart test`
**Outcome:** untested on device — analyze clean, 1846 tests green.

### 2026-09-28 — The expanded sheet's slack moves to the seam; no card resizes
**What:** `homeMetrics` no longer hands the hero's slack to the primary card. Every card
keeps its resting height in both states and the slack becomes `expanded.sectionGap` — the
seam between the two primary cards and the three secondary ones, which is under the fold
at rest.
**Why:** With the card growing, its top rose at the speed of the finger while its bottom
edge and everything below it rose at about half that — measured on a 390×844 window: the
band takes 99 px and the card's growth 179 px out of a 556 px hero, so the row under it
travelled 0.42 px up per pixel dragged. Nothing ever moved downward on screen (a probe
over p = 0…1 on three windows found no descending step at all), but a block that lags the
gesture by half reads as one sliding down. Putting the slack above the card instead was
tried the same day and rejected: it leaves a hole under the wordmark.
**Flag / key:** none — layout only.
**A/B expectation:** none.
**Revert:** `git checkout -- lib/features/home/home_screen.dart test/features/home`
**Outcome:** untested on device — analyze clean, 1847 tests green.

### 2026-09-28 — Home polish: mesh-gradient hero, two-state nearby card, no card resizes on scroll
**What:** Nine changes to Home, all UI:
1. `HeroBackground` (`lib/features/home/widgets/hero_background.dart`) — three blurred
   colour blobs (#334B89 55 %, #602238 50 %, #0F95B0 30 %) over #1C1B19, drifting on one
   28 s controller, with a linear fade back to the base between 50 % and 80 % of the hero's
   height. `disableAnimations` freezes it at phase 0. It goes into `HomeHero`'s existing
   `background` slot, which is the slot the looping video takes later.
2. `NearbyTile` has two states: idle is the sage #B7BFA8 with #1C1B19 copy, found is
   #658761, both with cream copy. The fill crosses over in `CrowdTile`'s
   `AnimatedContainer` (`CrowdTokens.medium`, 300 ms) and the copy in the tile's existing
   `AnimatedSwitcher`. Found reads `<name> · <n> phones` / `Tap to join`; idle reads
   `Searching…` and never asks for a tap — discovery runs the whole time Home is on screen
   and restarts itself every 20 s while nothing has been found (`_autoRescan`).
   `homeNearbyNoneMeta` ("Tap to search again") is now unused.
3. The QR glyph stays cream and is scaled to fill its card: `SizedBox.expand` + `FittedBox`,
   because a FittedBox under loose constraints only shrinks its child, so the glyph had been
   sitting at its declared 40 dp.
4. (A 36×4 drag handle on the panel's top edge was added and removed the same day — the
   owner read it as a stray grey line over the Start card.)
5. Option-card labels drop to `CrowdTokens.optionLabel` (15/20) and the icons sit in a
   fixed 22 dp box, so "Feedback" stops ellipsing and the three labels share a baseline.
6. The hero headline auto-fits: it is re-laid at 2 pt steps down to 34 pt until it holds
   two lines on the width it was given (`_FitHeadline`), instead of wrapping to three.
**Why:** Field feedback on the redesigned Home — a flat black hero, a nearby card that
looked like a live offer while it had found nothing, a QR glyph that disappeared into its
tile, a primary card that grew under the finger during the scroll, and a truncated
"Feedback". The expanded sheet's 3:1:1 division is unchanged: keeping the primary card at
its resting height up top was tried and reverted the same day — it left a band of empty
canvas over the card, which reads worse than the card growing.
**Flag / key:** none — presentation only, no remote config, no DSP path touched. The beta
opt-in default was checked, not changed: `analytics_opt_in` already defaults to false in
`main.dart` and `di.dart`, and a saved choice is read back on every launch.
**A/B expectation:** none. No telemetry metric moves.
**Revert:** `git checkout -- lib/common/crowd_tokens.dart lib/features/home lib/l10n test/features/home && rm lib/features/home/widgets/hero_background.dart test/features/home/home_hero_test.dart`
**Outcome:** untested on device — `flutter analyze` clean, 1846 tests green.

### 2026-09-28 — Setup and Group Setup are one page, on the Home tokens
**What:** `SettingsScreen` + `GroupSettingsScreen` (3349 lines) are replaced by
`SetupScreen` (`lib/features/settings/setup_screen.dart`) plus its pickers in
`setup_cards.dart`. The page is a `CrowdSubpage`: effect row, palette grid, then one
`SubpageGroup` holding the host toggle and — only while it is on — the event name, the join
code with the live guest count, capacity with the max-guests stepper, the private-event and
PIN toggles and the PIN field. `Start Light Show` is the page's single pinned
`SubpageButton`; the "Configure name and guest settings" row and the second Done button are
gone. The Celebration easter egg moved from the event icon to the event colour dot (still 16
deliberate taps, double-tap to leave, confetti ported). The QR invite and the connection-info
sheets are token-styled. Cards: `EffectCard` previews now draw in the palette the show will
actually use (Flash stays monochrome — it drives the torch), `PaletteCard` and the custom
picker keep their colour-distance and saturated-red guards. `CrowdSubpage` adds the keyboard
inset to its scroll padding so a field near the foot of a page can rise above the keyboard;
the PIN field calls `ensureVisible` on focus. `home_tiles`' private `_Toggle` is now public
`CrowdToggle`, shared by the beta card and the setup rows.
**Why:** two screens meant two session objects: Configure's Done wrote
`GroupSettingsScreen.pendingSession` while Setup handed the visualizer the older
`pendingGroupSessionProvider` value, so an edited name, PIN or guest cap could be dropped on
the way into the show. One page builds one `GroupSession` from the live fields at the moment
Start is pressed, and re-hosts once (`_configDirty`) instead of per keystroke. Also the last
two screens still on `AppColors` + `context.sp/dp`.
**Flag / key:** none — UI only, no remote config, no DSP behaviour.
**A/B expectation:** none. Watch `setup_completed` still fires with the host role, and that
`app_sessions` group sessions carry the host's chosen `max_guests`/lock state.
**Revert:** `git revert <this commit>` — the deleted screens come back with it.
**Outcome:** untested on device; analyze clean, `test/features/settings` green.

### 2026-09-28 — Join flow rebuilt on Home's own division: short dark slab, wide sheet
**What:** new `JoinScaffold` (`lib/features/group_mode/join_shell.dart`) — Home's hero/sheet
split, inverted: the dark slab keeps only the back arrow, the title, one line of state and
(on the browser) the QR glyph, and the pale rounded sheet takes the rest of the screen. All
three join screens are built from it. Join Group: rooms are `CrowdTile`s in the join accent
(name + "{n} phones", a lock glyph when a code will be asked for), the code field is always
visible instead of hidden behind a "…" toggle, and the skeleton shimmer, the section label,
the Wi-Fi banner, the per-room accent rotation and the fade-in animation are gone. Event
Info: title, phones, the host's own description, PIN when required, errors, the flash
warning — the connection row, the whole connection sheet, the guests/access rows, the code
pill, the status pills and the separate "organized" layout were deleted (1213 → 249 lines).
Buttons are `JoinButton` in the join accent; no black button appears anywhere in the flow.
34 ARB keys the deletions orphaned removed in all 9 locales.
**Why:** the flow was styled like the rest of the app, not like Home, and it spent its first
screen on facts about the transport instead of on the rooms a guest can tap.
**Flag / key:** none — UI only. The demo row still rides on `crowd_demo_room`.
**A/B expectation:** not an A/B.
**Revert:** `git revert <commit>`
**Outcome:** n/a — analyze clean, 1835 tests green; not yet seen on a device.

### 2026-09-27 — Demo room, and the rest of the join flow on the Home tokens
**What:** `kDemoRoom` (default `kDebugMode`, forced on a release build with
`--dart-define=crowd_demo_room=true`) puts one fake room — `demoRoom()`, port 0, loopback
host — at the top of the Join Group list, so the whole join flow can be walked and restyled
with no second phone. It is built in `build()`, never pushed into `_rooms`, so the TTL prune
cannot drop it; the skeleton is suppressed while it is on. Then the three screens behind it:
`EventInfoScreen` is now a `CrowdSubpage` (title = event name, code and room kind as one
meta line, details as a `SubpageGroup` of `SubpageRow`s, Connect pinned as a `SubpageButton`)
— the separate "organized" layout, the hero icon, the LIVE/PRIVATE/ORGANIZED pills and the
tinted warning/error panels are gone, ~430 lines lighter. `_PinField` and `_ConnectionSheet`
follow the same inks. `InvalidQrScreen` is a `CrowdSubpage` with one paragraph and one
pinned way out (112 → 34 lines). `QRScannerScreen` keeps its black camera surface but takes
the token type and the `onHero` ink.
**Why:** a guest sees Join Group → Event Info → (QR) before the show, and only Join Group had
been reskinned; the demo room is what makes the rest of that path reviewable without a host.
**Flag / key:** `crowd_demo_room` dart-define — build-time, not remote config, because it
changes what a debug build shows and must be impossible to turn on in the field by accident.
**A/B expectation:** not an A/B.
**Revert:** `git revert <commit>`
**Outcome:** n/a — analyze clean, 1824 tests green; not yet seen on a device.

### 2026-09-27 — Join Group reskinned onto the Home design tokens
**What:** `GroupModeScreen` now reads every colour, size, radius and duration from
`CrowdTokens` instead of `AppColors`. The header is the shared `CrowdPageHeader` (extracted
from `CrowdSubpage`, same back arrow and `pageTitle` on one line), the "Live events" label is
`SubpageSection` with its hairline, the room list is one `SubpageGroup` of `_RoomRow`s — the
same row the Home nearby sheet draws — and the search field matches the Report page's boxes.
The QR button carries `accentQr`. Skeleton, empty state and both snackbars moved to the token
inks. `group_card.dart` (white card, drop shadow, rotating 3-colour accent, LIVE/PRIVATE
pills) deleted: it had no other caller, and per-room accents read as three kinds of event
rather than three rooms.
**Why:** the join flow was the one screen a guest sees before the show and it still used the
pre-redesign cream/white card look, so Home and its sub-pages and Join Group were visibly two
different apps.
**Flag / key:** none — UI only.
**A/B expectation:** not an A/B.
**Revert:** `git revert <commit>`
**Outcome:** n/a — analyze clean, 1820 tests green; not yet seen on a device.

### 2026-09-27 — Audio page: one facts table, every button explained in words
**What:** the two side-by-side tiles and the repeated "measured delay: N ms" line became
one label/value table (`_AudioFacts`): correction, accuracy (click agreement, previously
debug-only), when it was last measured (new `LatencyCalibrationStore.loadSummary()` +
`LatencyCalSummary.ageDays`), learning status, number of tuned settings. Missing facts say
"Never" / "Not measured" / "—" instead of vanishing, so the page keeps its shape before
the first measurement. Under "Advanced" the old one-liner was replaced by a plain-words
explanation of BOTH buttons (`audioWhatMeasure`, `audioWhatReset`). 23 dead ARB keys from
the pre-redesign page deleted in all 9 locales; `audioAdvanced` translated in the 7 locales
that were falling back to English.
**Why:** the millisecond figure was on the page twice, the numbers that say whether to trust
it were invisible in release, and nothing on the page said what either button does.
**Flag / key:** none — UI only.
**A/B expectation:** not an A/B.
**Revert:** `git revert <commit>`
**Outcome:** n/a

### 2026-09-27 — Speaker timing: preflight before the measurement, one sentence per failure
**What:** `calibrateLatency` now refuses BEFORE it plays its 6 s click train when the phone
cannot produce a usable run: output routed to a headset or Bluetooth speaker (`route_*`),
music playing on this phone (`music_playing`), media volume that cannot be raised
(`volume_locked`), or a room louder than −24 dBFS measured during the existing mic warmup
(`room_loud`). Media volume is raised to max for the run and restored afterwards. Every
refusal code maps through the pure `latencyCalFailureOf` to its own localized sentence
naming the one thing to fix — the old UI showed a single generic "measurement failed" for
all of them, and only in debug builds any detail. The measurement's state now sits on the
page instead of inside "Advanced"; "Advanced" keeps the explanation and the developer sweep.
**Why:** a failed measurement was indistinguishable from nothing happening, and three of the
four common causes (headset route, playing music, volume at 2/15) are things the phone can
check or fix by itself in under a second.
**Flag / key:** none — no DSP behaviour, no remote key. Native gate `maxNoiseDbfs` = −24.0,
reported back as `noiseDbfs` on every run.
**A/B expectation:** not an A/B. Field check: a run with headphones plugged in must refuse
with the headset sentence and never produce a number.
**Revert:** `git revert <commit>`
**Outcome:** still measuring — the room-noise threshold is a first guess and `noiseDbfs`
comes back on every run so it can be set from field values.

### 2026-09-27 — Options sub-pages: one shared layout
**What:** `CrowdPage` became `CrowdSubpage` and now carries the whole shell for
Report, Audio and Privacy: back arrow (48×48, 24 px glyph) and title 28/32 w600
on **one** row, an optional muted intro line, 16 px gutters, and a single
optional primary action pinned to the bottom edge above the keyboard. The header
scrolls with the content. `PageSection`/`PageButton` were replaced by
`SubpageSection` (uppercase 17/22 group heading in the body ink over a hairline
4 px under it — the largest type in the body of a page, a step above the item
titles it covers),
`SubpageGroup` (the rows of one section on a single `surface` fill — the only
surface on these pages; text never gets one), `SubpageItem` (17/22 w600 item
title over a 15/22 muted paragraph), `SubpageRow` (min 56, label left, value
right in body ink w600), `SubpageDivider` (1 px `text` at 10 %),
`SubpageExpandable` and `SubpageButton` (filled 52, outlined 48, radius 12).
Audio is now two labelled groups of rows plus a "How it works" row that unfolds
the four explanatory texts; its reset moved from an inline two-step to a confirm dialog, and a
measured result offers Save / Clear. Report is two fields with no card (radius
12, `surface` fill, no border, 1.5 px `text` focus ring) and a pinned Send;
success replaces the form with a confirmation and Done. Privacy gained an intro
line, a 48 px tap target on the website link and a "Last updated" line.
`FeedbackForm` is the Report screen now rather than an embeddable form — the
pinned Send has to live outside the scroll view.
**Why:** the three pages had drifted apart in type, spacing and what a block
looked like. Owner request: one layout, no cards around text. Two follow-up
corrections from the same review: the stacked arrow-over-title header left a
~90 px hole above the first real content, and the all-flat first pass read as
one undifferentiated column — hence the section rule, the body-ink headings and
the row groups.
**Flag / key:** none — UI only, no runtime behaviour and no config.
**A/B expectation:** none. New ARB keys in all 9 locales: `reportIntro`,
`reportSentBody`, `reportDone`, `audioIntro`, `audioStatus`, `audioStatusNone`,
`audioStatusLearned`, `audioTimingNone`, `audioTimingMs`, `audioHowItWorks`,
`audioClear`, `privacyLastUpdated` (the revision month alone, no label). Privacy has no
intro line and `privacyIntro` was dropped again. Report's title, Send,
"Measure timing" and "Reset audio learning" reuse the existing keys.
**Revert:** `git checkout <this commit>^ -- lib/features/home lib/common/crowd_tokens.dart lib/l10n test/features/home`
**Outcome:** still measuring (visual check on device).

### 2026-09-27 — Home sub-pages: no cards, no scroll, one header
**What:** Report, Audio and Privacy were rebuilt on a flat shell. `PageCard`
(a `surface` fill per block) is gone, replaced by `PageSection` — heading, copy
and action straight on the canvas, separated by a hairline. The pages carry
three inks only (`text`, `textMuted`, and `error` on the reset); the privacy
links dropped `accentStart` for underlined body ink. `CrowdPage` now lays every
page out as a viewport-filling scroll view, so a page that fits stands still and
only Privacy actually scrolls. The back arrow sits directly over the page title
on the content's own gutter instead of reading as an app bar. Audio lost the
"what it is" / "how it works" cards (new one-liner `audioIntroShort`), got a
shorter `latencyCalShort`, a `latencyCalRedo` label once a correction is stored,
and the reset pinned to the bottom edge behind its existing two-step confirm;
"Clear measurement" was dropped — measuring again overwrites. Report is the form
alone, an eight-line box with no card around it.
**Why:** all three pages scrolled, and every block sat in its own tinted card,
so a page of plain text read as a pile of tiles in colours Home had already
spent. Owner request.
**Flag / key:** none — UI only, no runtime behaviour and no config.
**A/B expectation:** none. New ARB keys `audioIntroShort`, `latencyCalShort`,
`latencyCalRedo`, `audioResetShort` in all 9 locales; removed the six
`audioLearningWhat/How/When*` keys, `latencyCalBody`, `latencyCalClear` and
`privacyFeedbackButton`.
**Revert:** `git checkout <this commit>^ -- lib/features/home lib/l10n`
**Outcome:** still measuring (visual check on device).
### 2026-09-28 (night) — 1.6.7+92: `bph_v2` — the hold must earn the tempo, and cannot keep it forever

**What:** `bp_tempo_hold` gets three conditions behind `bph_v2` (dark, 0). Nothing changes with
the flag off — v1 stays byte-identical on the same bars.

1. **Entry needs corroboration.** v1 remembers the published tempo off the first bar whose beat
   presence clears 0.5, with no opinion about whether that tempo is right. v2 requires the
   published value to have stood still (±2 %) for `bph_stable_bars` 4 closed bars AND at least
   two of the three independent sources — native bank, Dart IOI, BEX — to sit on a ratio of
   **1, 2 or ½**. 3:2 and 2:3 are deliberately excluded: those are the errors being caught, not
   evidence for the tempo.
2. **A hold has a ceiling.** `bph_max_bars` 32 closed bars (~1 min at 128 BPM) and it releases,
   whatever the presence says.
3. **Disagreement releases it.** `BeatPresence` measures an onset period with no grid and no
   tempo — the one witness that cannot be talked into the held value. If for `bph_miss_bars` 4
   bars in a row that period is not a 1 / 2 / ½ harmonic of the held tempo, the hold goes. Only
   bars with ≥2 regular onsets count as evidence; a bar with nothing to measure is a hold, not
   a miss (CLAUDE.md rule 6, and it is what keeps the 2def916a vocal breakdown working).

A v2 release also **forgets** the value, so the analyzer's post-hold harmonic keeper
(`held > 0`) falls through and the measured tempo stands at once. The ordinary
presence-returns release keeps it, so the goldens' breakdown behaviour is untouched.

`bankConf` is a condition nowhere in v2: it runs 0.10–0.15 in the field, so a gate on it would
never open.

**Why:** a9d89c8a and c0136f4a (both 1.6.7+87) held **160, 174, 103, 171 and 188 BPM** for
~15 % of the session. c0136f4a holds 188 from t=1767 s to the end against music at ~125 — 3:2,
remembered on one bar and then protected by a rule with no way out but the presence returning.
The presence does not return through material with strong but irregular onsets, so the hold
outlived the breakdown it was written for.

**Flag / key:** `bph_v2` (0/1, dark, parsed in the module — arrival is `remote_cfg.bph2`, not
`n`), `bph_max_bars` 32 (4–128) and `bph_miss_bars` 4 (1–16) in the **central registry**
(`DspParams.bphMaxBars` / `bphMissBars`, so they do move `n`), `bph_stable_bars` 4 (1–16).
New telemetry: `bph_release` bar event with `{cap, miss}`.

**A/B expectation:** the held-wrong-tempo windows above disappear; `bph_release` events carry
`miss` > 0 in exactly those sessions, `cap` > 0 wherever a breakdown runs past a minute.
`bpm_jump` in breakdowns must not rise.
**Guard:** 2def916a One More Time must still hold 123 through the vocal break; the
`t5_128_break100` and `d1_128_builddrop` return times must not grow.

**Revert:** `bph_v2` = 0 (or NULL) in `dsp_version_config` for 1.6.7.

**Outcome (updated 2026-09-28): replayed, and NOT switched on.** The unit tests now run
(`flutter test test/audio`, 1027 green) and the two arms were replayed offline. Synthetic
traces show no regression; two field traces get clearly worse — `field_63f` 10 → 36 wrong
windows with the longest wrong run 20 → 80 s, `field_2def` 9 → 17 and 20 → 70 s — while
`field_0926` and `field_c32` improve. The owner's bar is no regression, so `bph_v2` stays out
of `dsp_config` row 8, which remains `{"bpm_range_min": 80, "evidence_gate": 1}`. The replay
cannot see `bph_release` (the event is written by `visualizer_screen`, which the harness does
not run), so the difference is the entry corroboration alone, and c0136f4a / a9d89c8a have no
local trace to replay at all. Full table and what to fix first: `ab_flags.md` → "Open —
`bph_v2` is written, replayed, and NOT switched on".
The shell was unavailable for the whole of this session, so `flutter test`, `flutter analyze`,
`tools/replay_show.dart`, `git commit` and the APK install could none of them be run.

### 2026-09-27 (night) — 1.6.7+91: `evidence_gate` after the field test — D needs quiet, the way home is grid-free

**What:** three changes to `evidence_gate`, all from the owner's +89/+90 field test.

1. **D is only for a rest, never for a loud passage.** D used to need nothing but
   "[quietBeats] beats unconfirmed"; it now also needs the room QUIET — the section intensity
   under `eg_quiet_i` (0.4; `SectionLevel.intensity` is normalised with 0.5 = as usual). A
   build-up or a riser has no kick to confirm but is the opposite of a rest, so it stays in C,
   where the colour still moves every two bars **and the brightness is free to follow the
   intensity up** (`brightnessScale` dims in D and in a quiet C only).
   `d1_128_builddrop`: longest hole **18.5 → 3.8 s**, D share 0.09 → 0.00.
2. **The way out of C/D no longer goes through the old grid.** A confirmation needs a predicted
   beat, and after a break the prediction belongs to the previous song. The gate now measures
   its own chain: `eg_return_onsets` (3) successive onset gaps agreeing to `eg_chain_tol`
   (12 %), read off `BeatPresence.onsetEdge` — four onsets, about three beats, at ANY tempo.
   On the return the old accounting is voided and one bar of grace is written in, then phase is
   snapped (`takeSnap`) and the heard period is exposed (`heardPeriodMs`).
   `t5_128_break100`: return after the break **17 → 2.8 s** (measured from where the trace's
   100-BPM section actually resumes at 52.0 s).
3. **`eg_fill_beats` moved into the central registry** (`DspParams.egFillBeats`, 8, clamp 2–32)
   so `remote_cfg n` counts it and the entry into C can be shortened between two sets without a
   build. The module no longer parses that key; the effect assigns it.

**Why `eg_quiet_i` is an absolute bar and not "under the median of the last ~60 s" as the brief
asked:** a rolling median follows whatever is happening. In the unit sim it moved from 0.5 to
0.15 within 40 beats of a 0.15 breakdown and D became unreachable, and "below the median" is
true half the time by construction — the same trap that killed `sl_stride`. The intensity is
already normalised against a 30 s baseline, so an absolute bar on it IS the comparison the
median was reaching for.

**Two guards the first cut needed.** `returnOnsets` = 2 hit the 3 s budget (t5 +2.2 s) but
churned, because an a cappella has quasi-regular onsets too — c32d49a6 went to **80** C/D
entries and only −21 % swaps. At 3 the return is still inside budget (+2.8 s) and the churn
halves (59 entries, −30 %). And the return had to void the previous song's accounting: without
that the very next frame fell straight back through the C test and the state flapped C→A→C at
~20 Hz (t5 at 28.6 s). `eg_state` now logs only transitions that change behaviour — A↔B is
invisible to the show and `t4_128_break` alone produced 40 of them in 90 s.

**Replay c32d49a6 (the +87 set, 31.7 min):**

| song | min | A | B | C | D | ch/min A+B | in C+D | baseline | C/D in |
|---|---|---|---|---|---|---|---|---|---|
| Levels | 3.0 | 0.61 | 0.20 | 0.19 | 0.00 | 117.4 | 41.7 | 111.6 | 4 |
| Animals | 3.4 | 0.47 | 0.39 | 0.14 | 0.00 | 117.2 | 64.9 | 120.2 | 10 |
| One More Time | 5.3 | 0.27 | 0.20 | 0.52 | 0.01 | 120.0 | 22.8 | 102.6 | 7 |
| DYWC | 5.4 | 0.14 | 0.20 | 0.66 | 0.00 | 105.4 | 26.5 | 128.3 | 13 |
| Still D.R.E. | 4.0 | **0.82** | 0.12 | 0.06 | 0.00 | 94.3 | 35.7 | 94.0 | **1** |
| premor (5 s) | 0.1 | — | — | — | — | 2 changes | — | 2 | — |
| Watercolour | 3.4 | 0.63 | 0.18 | 0.19 | 0.00 | 80.7 | 40.3 | 88.0 | 4 |
| Bohemian | 5.3 | 0.12 | 0.28 | 0.59 | 0.02 | 71.2 | 29.8 | 80.9 | 14 |

Whole session A 0.39 / B 0.22 / C 0.38 / D 0.02; swaps 3197 → 2242 (−30 %); 59 C/D entries.
Into C: Levels breakdown **+5.1 s**, One More Time vocal **+5.4 s**, Bohemian start **+1.7 s**.

**Replay 2def916a (29.6 min):** A 0.44 / B 0.20 / C 0.34 / D 0.02; swaps 2896 → 2096 (−28 %);
39 C/D entries; Still D.R.E. A 0.79 with **0** entries; Bohemian C 0.68 at 18.6 changes/min
against 65.3 in the baseline; into C +7.7 / +5.6 / +3.4 s. **245093c0 (21.9 min):** swaps
2527 → 1510 (−40 %), C 0.48, D 0.01.

**Goldens (both arms, 0.25 window):** every steady-beat trace unchanged — a1, a3, b1, b2, b3,
c1, c2, d2, d3, t1, t2, t3 all **0 %** swaps and the same longest hole. Calmed as intended:
n3_speech C 0.90, −67 %, hole 2.9 s; n2_pink C 0.76, −58 %; d1_128_builddrop −26 % with a
3.8 s hole; t5_128_break100 −24 %; t4_128_break −21 %; x2 −14 %; x3 −10 %.
field_0926 −37 %, field_63f −41 %, field_db56 −43 %.

**The two longest holes are both real silence, not a freeze in music.** field_c32 29.0 s at
31:06 is Bohemian's fade-out (rms 0.0034 → 0.0001, no OSF at all) and the gate leaves 3.2 s
after the sound returns; field_2450 28.8 s at 4:43 is a 28 s gap at rms 0.0001–0.0009 where the
baseline fired `wd`/`tx`/`wk` into a silent room. `n1_silence` is still untouched (19 swaps,
first at 5.0 s): D on silence needs sound first, so a cold start is never frozen.

**Flag / key:** `evidence_gate` (unchanged) + new `eg_quiet_i` (0.4, 0–0.9),
`eg_return_onsets` (3, 1–6), `eg_chain_tol` (0.12, 0.02–0.3); `eg_fill_beats` now
`DspParams.egFillBeats`. All through `dsp_config.params` (v2 JSONB) — no migration.

**A/B expectation:** against the +89/+90 arm, `eg_d` should fall to ≈0.02 and `eg_c` rise; the
`eg_state` event count per session should roughly halve; `brt_90` should stop falling in loud
beat-less passages while `brt_10` still falls in quiet ones. **Guard:** `eg_a` must not fall —
if it does, the chain is returning too rarely and `eg_return_onsets` = 2 is the lever.

**Revert:** `evidence_gate` = NULL. To keep the gate but undo only this round:
`eg_quiet_i` = 0.9 (D as before), `eg_return_onsets` = 6 (chain effectively off). Code:
`git revert` the +91 commit.

**Outcome:** still measuring — needs the +91 APK in the field.

### 2026-09-27 (night) — 1.6.7+89: `evidence_gate`, listening decides

**What:** `lib/audio/evidence_gate.dart` — on every PREDICTED beat, was a beat actually heard
within ±70 ms? Four states, decided per beat with no smoothing: **A hears** (2 confirmations in
the last bar, or two in a row), **B filling** (up to 8 beats unconfirmed — carry on, it is a fill),
**C no beat** (more than that: stride 8 beats / two bars, bar-aligned, brightness ×0.7, tempo
frozen by `bp_tempo_hold`), **D quiet** (more than 32 beats, or 1.5 s under the silence floor
after sound: the colour STANDS STILL, watchdog included). Back to A on two confirmations in a
row, and the grid phase is then snapped to the heard beats (`BarCadence.snapNextObservation`)
instead of carrying the flywheel's guess across the hole. Replaces the two-state `sl_stride`
(`target_gap.dart`, deleted) — that entered on 8 smoothed bars and took ~30 s.

**Why:** owner on +87 (c32d49a6, 245093c0, c480f155): the app "does not tell the difference".
~48 % of the session had `bp_50` < 0.2 while the clock read `locked` and the colour changed
15.9–18.2 per 10 s with no beat against 17.5–19.5 with one. Flywheel, coast, `bl_steady_gain`
and the tempo holds had given prediction all the authority.

**The brief's evidence test does not work, and this is the measurement:** a raw OSF rising edge
in the window is at CHANCE level. On the 2def916a replay the OSF edge rate is 81–224 per minute
whether the drums are there or not (Levels minutes 0–3: 105–196; the One More Time vocal,
minutes 9–15: 96–179), so with a 140 ms window on a ~470 ms beat **0.62–0.91 of every minute's
beats count as "confirmed", including every minute the owner complained about.** What separates,
on the same trace, is REGULARITY: `BeatPresence.regularEdge` (an onset 1–2 of its own periods
after the last regular one, the one before regular too) runs 0.58–0.66 per bar with drums and
0.06–0.16 without. The gate is therefore fed the REGULAR onset, and `beat_presence.dart` now
exposes it per frame.

**Three guards the first build needed, each from a golden that broke:** (1) `silent` is
SUSTAINED, not per frame — `c1_140_plain` is a bare kick with nothing between the hits, and a
single quiet frame flickered A→D→A on every beat and cost the trace all 103 of its BarCadence
swaps; (2) a bounded cold start (`eg_cold_beats` = 12) — BeatPresence needs ~6 onsets for a
period and two regular in a row before it calls anything regular, so `a1_128_accent` went to C
at 2.8 s and lost 80 % of its swaps; bounded so speech still leaves A; (3) once it has stopped
hearing, ONE confirmation does not undo it — the One More Time vocal (confirmation rate 0.05)
spent half its beats back in B, each lucky hit handing out another two bars of "carry on".

**Replay c32d49a6 — the owner's own +87 session, 31.7 min (trace pulled 2026-09-27, split out
of `trace_34…43` by session window; also archived: 245093c0, c480f155 and the session WAV):**

| song | min | A | B | C | D | ch/min in A+B | in C+D | baseline | C/D in | out |
|---|---|---|---|---|---|---|---|---|---|---|
| Levels | 3.0 | 0.61 | 0.20 | 0.19 | 0.00 | 117.4 | 41.7 | 111.6 | 4 | 4 |
| Animals | 3.4 | 0.45 | 0.37 | 0.17 | 0.00 | 114.1 | 63.4 | 120.2 | 8 | 8 |
| One More Time | 5.3 | 0.27 | 0.20 | 0.38 | 0.16 | 126.1 | 24.5 | 102.6 | 7 | 7 |
| DYWC | 5.4 | 0.12 | 0.13 | 0.71 | 0.03 | 105.2 | 23.6 | 128.3 | 9 | 10 |
| Still D.R.E. | 4.0 | **0.82** | 0.12 | 0.06 | 0.00 | 92.4 | 26.8 | 94.0 | **1** | 2 |
| pause (5 s) | 0.1 | — | — | — | — | 2 changes | — | 2 | — | — |
| Watercolour | 3.4 | 0.63 | 0.18 | 0.19 | 0.00 | 80.9 | 41.3 | 88.0 | 4 | 4 |
| Bohemian | 5.3 | 0.10 | 0.24 | 0.55 | 0.11 | 68.4 | 25.0 | 80.9 | 11 | 11 |

Whole session A 0.38 / B 0.20 / C 0.36 / D 0.07; swaps 3197 → 2149 (−33 %). The Watercolour
DROP minute reads A 0.88 with 88 changes. **Latency into C**, against the bar where `bp` first
stays under 0.2 for two bars: Levels breakdown **+5.1 s**, One More Time vocal **+5.4 s**,
Bohemian start **+1.7 s**. Song boundaries agree with the owner's own timestamps (breakdown
~1:20, vocal 9:00–11:00, Bohemian 26:00–31:00). **245093c0** (21.9 min): A 0.26 / B 0.22 /
C 0.49 / D 0.04, swaps 2527 → 1429 (−43 %), 41 C/D entries, 109.9 changes/min in A+B against
24.1 in C+D (baseline 115.2 flat) — **the flatness the owner measured is gone: the two regimes
now differ by 4.6×.**

**Replay 2def916a (per song, share of resolved beats / colour changes per minute):**

| song | min | A | B | C | D | ch/min in A+B | in C+D | baseline | C/D entries |
|---|---|---|---|---|---|---|---|---|---|
| Levels | 4.3 | 0.69 | 0.23 | 0.08 | 0.00 | 118.1 | 56.1 | 121.6 | 5 |
| Animals | 2.1 | 0.74 | 0.18 | 0.08 | 0.00 | 125.1 | 66.0 | 132.2 | 3 |
| One More Time | 5.3 | 0.22 | 0.19 | 0.51 | 0.08 | 89.9 | 25.5 | 100.6 | 7 |
| DYWC | 3.7 | 0.05 | 0.16 | 0.67 | 0.11 | 112.1 | 20.3 | 110.9 | 4 |
| Still D.R.E. | 2.2 | **0.79** | 0.13 | 0.08 | 0.00 | 94.1 | 28.0 | 93.2 | **0** |
| pause | 0.3 | — | — | — | — | 7.4 | 0.0 | 55.6 | 1 |
| Watercolour | 6.3 | 0.58 | 0.16 | 0.17 | 0.09 | 88.9 | 24.1 | 89.4 | 5 |
| Bohemian | 5.2 | 0.04 | 0.08 | 0.66 | 0.22 | 66.5 | 14.3 | 65.3 | 2 |

Whole session A 0.43 / B 0.17 / C 0.33 / D 0.08; 30 C/D entries, 29 exits; swaps 2896 → 1941
(−33 %). The Watercolour drop minute is A 0.94. **Latency into C** measured against the bar
where `bp` first stays under 0.2 for two bars: Levels breakdown **+7.7 s**, One More Time vocal
**+5.6 s**, Bohemian start **+3.4 s**.

**Goldens, both arms, 0.25 window:** every steady-beat trace unchanged — a1, a3, b1, b2, b3,
c1, c2, d2, t1, t2, t3 all 0 % swaps and the same longest hole. Calmed, as intended: n3_speech
C 0.83 + D 0.07, swaps −67 %; n2_pink C 0.76, −58 %; t5_128_break100 −65 % (hole 4.5 → 17.0 s);
d1_128_builddrop −39 % (hole 1.4 → **18.5 s** — the filtered build-up has no kick, so the gate
sits in C/D through it); t4_128_break −21 %; x2_104_eighths −49 %; x3_96_rolls −10 %.
field_0926 −43 %, field_63f −48 %, field_db56 −47 %.

**One deliberate deviation from the brief:** D on silence needs sound FIRST. `n1_silence` is
therefore unchanged (19 swaps, first at 5.0 s) — a phone that has never heard anything is at a
cold start, not in a break, and never-freeze still owns that case. Silence that ARRIVES (the
18 s pause in the set) does reach D: 0 colour changes against 55.6 per minute in the baseline.

**Flag / key:** `evidence_gate` (0/1, dark) + `eg_window_ms` 70 (30–150), `eg_confirm_min` 2
(1–4), `eg_fill_beats` 8 (2–32), `eg_quiet_beats` 32 (8–128), `eg_stride` 8 (2–16), `eg_dim`
0.7 (0.3–1), `eg_silence_ms` 1500 (200–10000), `eg_cold_beats` 12 (0–32). Delivered through
`dsp_config.params` (v2 JSONB) — no migration. Enable together with `bp_tempo_hold` = 1.
`sl_stride` / `sl_stride_l` are now inert and should read NULL.

**A/B expectation:** `eg_c` + `eg_d` ≈ 0.4 of a set's beats and `eg_a` ≈ 0.45; `swaps` per
window clearly BIMODAL by state where the baseline was flat (15.9–18.2 vs 17.5–19.5 per 10 s);
`brt_10` down without `brt_90` moving; fewer `bpm_jump` in breakdowns (that is `bp_tempo_hold`).
**Guard:** `bl_regular` must not grow — the snap on the way back is new; the longest swap hole
per window will rise by design, so `swap_drought` is not a failure here unless it lands in a
song WITH a beat (`eg_a` high).

**Revert:** `evidence_gate` = NULL (or the whole v2 row `active = false`) — the module is inert
with the flag off, including the shadow telemetry, which keeps logging. Code: `git revert` the
+89 commit.

**Outcome:** still measuring — needs the +89 APK in the field.

### 2026-09-27 (night) — 1.6.7+88: `sl_stride` two states; `bp_tempo_hold` rule study

**`bp_tempo_hold` release rules — tried, not shipped.** The D.R.E. loss (95 → 81 %) is not
the 3:2 rule alone: at the release the measured tempo is still DYWC's 130 (the dwell had not
moved), and the ≈1 branch seeded it back. Variants on the 2def916a replay (per song: Levels /
Animals / One More Time / DYWC / D.R.E. / Watercolour, total; 63f72239):
+87 rule 90/97/91/98/81/55 = 83 %, 68 %; owner's rule (2×/½ only, short hold, break ⇒ new song)
90/97/43/94/81/55 = 72 %, 67 %; + release only at presence ≥ 0.5 90/97/44/99/89/55 = 74 %, 66 %;
+ release after 3 drum bars 90/100/87/0/85/55 = 68 %, 61 % (DYWC's presence never reaches 0.5,
so the hold kept One More Time's tempo through all of DYWC). No variant reaches D.R.E. ≥ 95 %,
One More Time ≥ 90 % and DYWC ≥ 90 % together: One More Time's drums come back for 3 bars
at 9.8 min and BEX measures 79.9 on them, and DYWC's presence is unreliable (see +87). The
+87 rule stays; the flag stays NULL.

**`sl_stride` — two states (still NULL, not ready):** WITH BEAT = BarCadence's tempo rule;
NO BEAT = smoothed beat presence < 0.25 AND intensity 0.05 under its 60-s median for 4
bars → the stride nearest a ~2 s gap (2/4/8 beats); out at once on presence ≥ 0.35 or an
intensity 0.2 over the median. Replay 2def916a: Levels / breakdown / Animals / One More Time
0–4 % NO BEAT, One More Time's breakdown 28 %, DYWC 42 %, D.R.E. 17 %, Watercolour 9 %,
Bohemian 60 %; visible rate changes 0.64 / 0.86 / 1.08 per min on 2def916a / field_0926 /
63f72239 (three classes: 1.3–1.6). **Misses:** the beat presence is inverted exactly where
it matters — Levels' breakdown reads 0.37, DYWC 0.06 — so no rule on it can put the Levels
and One More Time breakdowns in NO BEAT and keep DYWC out.

### 2026-09-27 — 1.6.7+87: `bp_tempo_hold`, `sl_stride` by target gap

**`bp_tempo_hold` (NULL):** while the beat presence is below 0.25 for 2 bars, the published
tempo is the last one measured with drums (presence ≥ 0.5); dwell / BEX / IOI keep measuring
underneath. At the release a 1 / 2× / ½ / 3:2 / 2:3 of the held tempo keeps it (same song
mis-measured on the breakdown), anything else is a new song and stands at once (4:3 left
out: D.R.E. 93 after DYWC 129 is 0.72 and read as "3:4"). Replay 2def916a: published tempo
right 67 → 83 % (One More Time 37 → 91 %, 79.9 → 123; DYWC 64 → 98 %; D.R.E. 95 → 81 %);
63f72239 71 → 68 % (vs an audio-derived reference); t5 break→100 readapt 4.2 → 9.2 s; other
goldens, noise, speech unchanged. Event `bp_hold`, `remote_cfg.bph`.
**DYWC beat presence 0.06 — diagnosis, no fix:** its OSF edges on the phone recording are
spread over the whole beat (28 % within ±40 ms of the 129 grid, chance 17 %; 4.5 edges/s
from vocal and synth), so the kick is not separable in the OSF. An adaptive threshold, a
harmonic period estimate and a sub-bass phase fold were tried: none moved DYWC without
raising speech (fold: speech 0.78) or noise.
**`sl_stride` redefined — by TARGET GAP (still NULL, does not meet its criteria yet):**
`lib/audio/target_gap.dart`. No regular beat (smoothed presence < 0.25) → ~2 s, normal → ~0.9 s,
loud with drums (intensity ≥ 0.68, presence ≥ 0.5) → ~0.45 s; stride ∈ {1, 2, 4, 8} closest to
the gap at the current tempo (an octave flip keeps the gap), ≤ 3 changes/s; BarCadence
switches only where both patterns fire (stride 8 on two-bar boundaries — every gap stays
1/2/4/8, mutation-tested). Replay 2def916a with the flag on: Levels 99 changes/min (0.48 s),
Animals 87 (0.47 s), D.R.E. 81 (0.64 s), Watercolour 75 (0.67 s), Bohemian 43 (1.67 s),
One More Time 64 (0.78 s), DYWC 41 (0.96 s). **Misses:** visible rate changes 1.3 / 1.3 /
1.6 per min on 2def916a / field_0926 / 63f72239 (target ≤ 0.5) — the per-bar beat presence
flaps even smoothed — and the drum-less parts of One More Time / DYWC stay near 0.8–1 s.
`sl_stride_l` and the old level→stride mapping are no longer used by the effect.

### 2026-09-27 — 1.6.7+86: clean cut only; `bl_steady_gain`, `brt_env`, beat presence

**Field 63f72239 (+85, nb_v2 + pll_kick_phase):** owner — rhythm even but swaps sometimes
early / late, the soft blend looks "blocky", the app does not know when the drums stop.
pll_sd median ~0.22 (cfbc0eb9 without pkp 0.185); published 192 at 0:03–2:43 (3:2 of 128)
while the Dart IOI read ~96; field bank_conf 0.10–0.16, bank_bpm wandering 108–137.
**Config (immediately):** `sl_jump = NULL`, `pll_kick_phase = NULL`; `nb_v2` stays 1.
**Colours:** every swap is a clean cut on every path — the OKLab blend of `sl_jump` and the
group BasicShow `Color.lerp` are gone (`lib/common/oklab.dart` deleted). `sl_jump` keeps
its telemetry only. Other styles (flow's colour wave) are not swaps and are unchanged.
**`bl_steady_gain` (NULL):** once the published tempo held ±1 % for 8 bars, the BarCadence
phase gain glides over 4 bars from 0.15 to `bl_steady_phase_gain` (0.04), frequency gain
∝ gain²; a tempo change or a > 0.25-beat error 3× in a row → back at once. Offline golden:
swap sd vs the true beat 48 → 45 ms, on target 69 → 74 % (b1 18 → 8 ms and 71 → 100 %,
b3.sal3/sim0 18 → 86 %); worse: x3 on target 81 → 65 % (readapt 2.4 → 5.5 s), c1/c2 sd
+4–6 ms; t1–t5 readapt otherwise identical, noise/speech unchanged. Swap phase vs the grid
barely moves (0.159 → 0.162 beat: the heavier wheel follows the grid's wobble less).
**Beat presence (telemetry, always):** `lib/audio/beat_presence.dart` — per bar, how much
of a REGULAR beat is there, tempo- and grid-free (native OSF edges, period = most common
gap, an onset counts when it is 1–2 periods after the last regular one and the one before
was regular too). The bands 0+1 kick does not survive a phone microphone (2def916a Levels
0.14 with it). 2def916a: Levels 0.78 (breakdown at 2.0 min → 0.11), Animals 0.53, One More
Time from 8.5 min ~0 (the stretch the tempo sat on 79.9), DYWC 0.06 (reads low), D.R.E.
0.86, pause 0.04, Watercolour 0.56 (breakdowns 20.5 / 22.5–24.5 min), Bohemian 0.04.
Goldens 0.86–0.93, speech 0.03, pink noise 0.20. `bp_10/50/90` per window.
**`brt_env` (NULL):** screen brightness from the section intensity (60 %) and the beat
presence (40 %), 0.65–1.0 of the ceiling, never below the floor; up τ 0.4 s, down τ 4 s, no
beat modulation (`brightness_env.dart`). Replaces the 4 s LPF of `energyLevel`, which is
post-AutoGain and flat. Telemetry `brt_10/50/90` always.
**3:2 diagnosis (63f72239, telemetry only — the trace is still on the phone):** 0:03–2:43
published 191.8 while the v2 bank and the PLL held 128.0 from ~60 s (`bk_r32` = 1.0 in every
window 80–160 s): the native side was RIGHT. 191.8 is BEX's held answer (`bex_hold` 1.0,
`src_bex` 1) = 2 × the Dart IOI's ~96, and 96 = 3/4 of 128. The Dart IOI takes the native
tempo as a hint only among histogram candidates above 42 % of its top peak and only at
native confidence > 0.12 — the v2 bank's field confidence is 0.10–0.16 even when it is right,
so the hint mostly does not apply and nothing pulls the IOI off 96. Which onsets make the
625 ms (4/3-beat) IOI peak needs the trace.
**`bank_veto` (NULL, needs `nb_v2`):** when the bank has held one tempo (±1.5 %) for 8 s,
its confidence ≥ `bank_veto_min_conf` (0 until the field says otherwise) and published /
bank is 2, ½, 3:2, 2:3, 4:3 or 3:4, the published tempo takes the bank's. Stability is the
gate because the confidence did not separate the right bank (0.10–0.16) from the wandering
one (0.10–0.16). Event `bank_veto`, `remote_cfg.bkv`.
**`nb_v2` on field audio (63f72239 microphone recording, `native_sim WAV=`):** the sim on
the recording matches the phone — v2 winner on the audio-derived tempo 43 % (phone 43 %),
confidence median 0.10 (phone 0.10), so it is not 16 kHz, AutoGain or the device. The output
sat on 128.0 for 25 min: its confidence passes the 0.30 re-blend gate only in a
four-on-the-floor stretch, and the memory re-lock snapped it back to the first memorised
tempo on every matching onset (v1 the same: output on tempo 10 %). **Change (v2 only):**
memory 0.98 → 0.99; the output also follows a winner stable ±2 BPM for 2 s; memory re-lock
only after a real break. Field output 46 % (frozen) → 48 % and following; goldens 100 %,
noise/speech 0 % confident. `nb_v2_kick_mix` 0.4 gives 63 % on the field recording but
breaks x3_96_rolls (4:3) — left at 0.7, tunable remotely. The `bank_veto` gate reads the
raw winner, which wanders on the field, so it will rarely fire until the bank is better.

### 2026-09-26 — (next build): no start-up swap before the config; nb_v2 + pll_kick_phase on

**Field +85 (cfbc0eb9, 53 min):** 5018 `bl`, 4 `wd`, nothing else; gaps < 0.75 beat
0.21/min (+82: 3.7); regular again 1.5–2.3 s after a break. One watchdog swap at the start:
the effect swapped at t = 0 on the default config, before the row (applied ~0.7 s later)
could say `fast_start` / `cm_bar_lock`. Replays with the config applied late reproduce it
on every trace (first swap `wd`, `wk` or `uc` at t = 0).
**What:** no colour change before the remote config is in (2 s fallback offline); no
start-up watchdog swap while BarCadence already leads; `barCadenceLeads` is true as soon as
BarCadence is in scope (before its first beat). Replays, config at 665 ms: with
`fast_start` the first swap is a BarCadence tick on 47/47 music traces, first regular swap
median 1.5 s (max 4.8); without it the old start swap moves from t = 0 to ~0.7 s.
`CHECK_SRC=1`: 0 violations. **Config:** `nb_v2 = 1`, `pll_kick_phase = 1` on the 1.6.7 row
for the next session (running on +85).

### 2026-09-26 — 1.6.7+85: only the BarCadence tick changes the colour; fast_start hand-over fix

**Field +82 (db56b7f2, `sl_jump` + `fast_start` on):** owner saw mostly on-beat swaps with
occasional extra ones (half-beat, or on a loud instrument / vocal). Telemetry: all 1824
swaps on path `fs` — the fast start never handed over to the grid in 22 min, so BarCadence
ran on the Dart IOI tempo (100–105 while the published tempo was ~127): 3.7 gaps < 0.75
beat/min, 16.5 mid-beat swaps/min. `fast_start` set NULL the same evening. The hand-over
waited for the chain's beat-less debounce (`_chainCouldFire`) and the fast-start scope test
read `_evidence.isSilent`, which a fast-start frame never updates. Offline replays (incl. a
silent start and late config) always handed over, so the device cause is not reproduced;
both suspects are removed.
**What:** (1) the fast start hands over as soon as BarCadence is in scope; (2) owner rule:
while BarCadence leads (in scope, coasting, or fast start running) no other source swaps —
the wake swap, the beat-less / textural path and a swap parked by the old path stand aside;
the watchdog stays as the never-freeze net (fires only after 4.5 s without any swap).
`SwapEffect.barCadenceLeads`. `CHECK_SRC=1 flutter test tools/replay_show.dart`: 0 violations
on every golden and field trace, fast_start off and on (late config). Extra swaps (gap
< 0.75 beat or a non-BarCadence swap < 4 s after a tick) on the same golden set: 0.00/min
before and after (golden never had the fast-start stall); field_2def 0.20/min, field_0926
0.05/min unchanged (bl→bl at octave flips of the published tempo).

### 2026-09-26 — 1.6.7+84: `pll_kick_phase` (dark)

**Why:** with `nb_v2` the tempo is right but the PLL phase settles on the open hat / the
"and": golden b1/b2/t2/x2 mean phase +0.41…+0.49 beat, d1/d2/t4/x3 ±0.28–0.30.
**What (Android, needs `nb_v2`):** the PLL — phase correction, post-break snap and the
onset beat trigger — hears the kick-mixed bank input; the adaptive beat threshold learns
on the same signal. **Offline** (native_sim, all golden WAVs, full chain, `fast_start` on),
nb_v2 → nb_v2 + pll_kick_phase: swaps on target (−145…−25 ms) mean 40 → 68 %; b2 0 → 100,
b3 0 → 96, x3 0 → 67, t3 37 → 87, t4 0 → 42, a1/a3 71 → 100; worse: x1 66 → 57, x2 75 → 58,
d1/d3 stay 0. PLL phase mean on b1/b2/t2/x2 → +0.01 beat; b3/t1/t4 +0.14, d1 +0.23. Noise /
speech identical. Phase-only (beat trigger still on the OSF) was tried: same PLL phase,
but only 44 % on target — the Dart side reads `nativeIsBeat`. No field audio yet
(+83/+84 record it).
**Revert:** `pll_kick_phase = NULL`.

**`sl_stride_l` (variant, NULL):** why is LOUD nearly the whole song? The fast intensity
rises 0.8/bar and falls 0.5/bar, so it sits ~0.6 in any steady loud song (slow intensity
median 0.54–0.61 per part of 2def916a), LOUD is only left below 0.60 for 8 bars, and the
drop detector fires often in real music (2def916a 33 in 30 min, Animals 9, Watercolour 10).
Level track on 2def916a: LOUD 89 % Levels, 100 % Animals, 75 % Bohemian. Variant 1: LOUD
only for a drop + 12 bars or a peak (above the p90 of the last ~60 s and ≥ 0.55, 4 bars),
else MEDIUM: LOUD 55 / 54 / 40 %. **The stride barely moves:** at 120–140 BPM MEDIUM (the
tempo rule, dead band) already gives every beat, so Levels / Animals / One More Time stay
95–100 % every beat in both; the variant changes DYWC (every 2nd 8 → 18 %) and Bohemian
(25 → 48 %). Visible rate changes/min: 2def916a 0.34 → 0.37, field_0926 0.32 → 0.27.

### 2026-09-26 — 1.6.7+83: `nb_v2` native bank v2 (dark), field-trace audio

**Why:** 2def916a, Animals → One More Time: the 5-BPM resonator bank sat on 85 for 8 min.
85 = 2/3 of 128 and the nearest candidate to 2/3 of 123; 128 is not a candidate (125/130
are each one hop off its period) while 85's single 66-hop lag is 1.5 beats of 128 almost
exactly. The Dart IOI follows the bank: `_resolveHistogramPeak` picks the candidate closest
to the native tempo whenever native confidence > 0.12 (it was 0.13–0.54 all session). BEX
then held 79.9 and `bex_oct_release` cannot release a 3:2.
**What (Android, `nb_v2`, NULL = shipped bank):** candidates every 2 BPM (71), lag read
between ring slots, comb over 1/2/3 periods (1, 0.7, 0.5), memory 0.98, winner kept
unless beaten by 25 %, and the 40–250 Hz kick rise mixed into the bank input
(`nb_v2_kick_mix` 0.7). First cut without the kick mix broke x3_96_rolls (77 → 50 %): the
full-band OSF is hi-hat dominated and 16th hats make 3 sixteenths (4:3, 128 for 96) the
strongest periodicity (1.00 vs 0.75). iOS has an older bank (prior 90–145, other
confidence, frameMs from the clock) and is not changed.
**Offline** (`tools/native_sim.dart BANKCMP=1`, all golden WAVs): on the true tempo (octaves
allowed) 48 → 100 %, on 3:2 / 4:3 23 → 0 %; noise / speech confident 0 → 0 %. Full chain on
simulated traces, `fast_start` on: published tempo right 91 → 98 %; PLL phase sd at true
beats 0.17–0.34 → 0.02–0.06; but the PLL still settles ±0.3 beat or on the "and" on
b1/b2/t2/x2/d1/d2/t4/x3, so swaps on target 35 → 40 % (b1 0 → 93, x2 0 → 75, d1/d2/t4/x3
drop to ~0) — the bank fixes the tempo, the PLL phase is the next limit. First regular
swap median 0.9 → 1.1 s. Salience ~10× larger under v2 (not used live).
**Telemetry (always):** `bank_bpm`, `bank_conf`, `bk_r1/r2/rh/r32/r43/ro` = share of frames
the bank winner is at 1, 2×, ½, 3:2, 4:3 or other of the published tempo.
**Field-trace audio:** with `trace_on` the plugin also writes the microphone as
`audio_<n>.pcm` (s16le mono 16 kHz, 7 kHz low-pass) + `audio_<n>.json` (t0_ms),
12 MB rotation, 10 kept. `run_field_trace.sh` pulls it and makes `<name>.wav`;
`WAV=… flutter test tools/native_sim.dart` compares the banks on it. Note: v1 on the
band-limited audio is not v1 on the phone (a3 test: v1 151–184, v2 128).
**Revert:** `nb_v2 = NULL`.
**`sl_stride` retune (still NULL):** the quiet level now needs 8 bars down (was 4). Field
2def916a (trace pulled 2026-09-26) with the flag on: 4 bars gave 1.15 stride changes/min,
0.71 visible rate changes/min — Animals' 10–30 s breakdowns went to once-a-bar and back;
8 bars: 0.61 / **0.34**, field_0926 0.59 / **0.32**; d2's 30 s calm part still reaches
once-a-bar (12 bars lost it). Per part of the set: Levels / Animals / One More Time every
beat 95–100 %, DYWC 92 %, D.R.E. 76 % (octave flips 93↔187 = same rate), Watercolour 37 %
every beat / 55 % every 2nd / 8 % once a bar (its breakdown 24.2–24.6 min), Bohemian 75 %.
The stride counter stays above 0.5/min because it counts octave compensations.

### 2026-09-26 — 1.6.7+82: `sl_jump` two colours only; `bc_same_tempo_prior` off

**`sl_stride` (dark, NULL):** the colour RATE follows the section level — loud part / drop →
every beat (every 2nd above 170 BPM: 3 Hz photosensitivity floor), normal → the tempo rule,
quiet part → once a bar (4/4, and only while a bar is ≤ 4.5 s). Its own level track in
`SectionLevel`, stricter than the jump size: up 4 bars (drop 1), down 4 bars and 16 bars
after the last step up. `BarCadence.sectionStride`: the stride in force only changes where
the next beat opens a bar, so every gap is 1, 2 or 4 beats and stride 4 lands on beat 1;
the tempo rule's hold becomes 16 bars and the limits use the smoothed tempo. Group host:
the shared grid's `swapStride` follows it, re-anchored on the next downbeat. Telemetry
(shadow while off): `sls1/sls2/sls4`, `sls_chg`, event `sl_stride_chg`, `remote_cfg.sls`.
Offline field_0926 (flag on): 16 stride changes = 0.73/min, of which 6 are octave
compensations at an unchanged swap rate (tempo ×2 → stride ×2); **visible rate changes
0.45/min**, all at breakdowns and drops. d2 calm → once a bar; d1/d3 unchanged. Gaps on
the flag-on arm: 1/2/4 beats, plus the same ~20 odd gaps the flag-off arm has (tempo
flips, watchdog after silence); max gap 8.9 s in both arms = a real 8 s silence.
**Revert:** `sl_stride = NULL`.

**`fast_start` (dark, NULL):** one start instead of two. Measured on 1.6.7 (offline, live
config): the Dart IOI tempo exists after 0.3–1.9 s, the clock reaches scope after 1.4–13 s
(or not within 15 s), and the chain's regime debounce keeps it "beat-less" ~1.5 s longer —
meanwhile the old path shows a watchdog swap, a wake swap and 3–13 pulses, then BarCadence
starts over. With the flag: colour A holds (watchdog and wake swap held, max 5 s) until the
first Dart tempo; BarCadence then runs on the Dart tempo and phase (`AnalyzedAudio.
dartBeatPhase`, path `fs`); when the clock is in scope the same flywheel continues under the
grid, with no reset. The beat-less path stands aside until the chain leaves its debounce. No Dart
tempo within 5 s → the old start (never-freeze). **Offline, all music golden traces:** time
to first regular swap median 2.7 → 1.1 s, max 7.2 → 4.1 s; swaps/pulses before it 1–4 /
3–13 → 0 / 0 wherever the Dart tempo was right; field_0926 start 3.1 → 1.5 s. Isolated odd
gaps (20 s after the first regular swap) 14 → 14 across 93 traces: with the flag they sit
where the grid corrects a wrong Dart tempo (b1: Dart 85 = 3:2 of 128; x1/x2 busy
eighths), one rate change each — not a restart. Silence: first swap at 5.0 s (was 0).
**Revert:** `fast_start = NULL`.

**Field 2def916a (+81, `sl_jump` = 1, test set Levels / Animals / One More Time / DYWC /
Still D.R.E. / pause / Watercolour / Bohemian Rhapsody):** the owner saw a third colour
between the two. Cause: the jump drew B moved 40/70 % toward A along the HSV hue circle and
blended the same way — orange (29°) → blue (195°) passes through yellow and green (small
8 %, medium 46 % of bars). `sl_jump` set NULL the same evening.
**What:** the screen now only ever shows A, B or a point on the straight OKLab line between
them (`lib/common/oklab.dart`). Size only picks the transition: large (and a drop) = hard
cut, small / medium = OKLab blend over 80–200 ms. No brightness variants. Test: on every
palette + the 2def916a pair + 40 random pairs, every frame within 0.02 of the A–B line and
never darker than min(L_A, L_B) − 0.05; an RGB blend fails it.
**Also:** `bc_same_tempo_prior` → NULL on the 1.6.7 row. In 2def916a it re-locked
Watercolour (174) onto Still D.R.E.'s 93.2 after the pause (`prior_lock` 18:44) and held
the wrong tempo 2.8 min — the rule assumes the same song comes back, a DJ set does not.
**Revert:** `sl_jump = NULL`; `bc_same_tempo_prior = 1`.

### 2026-09-26 — 1.6.7+81: `sl_jump` SectionLevel (dark), replay applies the live registry

**What:** new pure module `section_level.dart`. Per bar: mean raw RMS (pre-Dart-AutoGain),
mean bands 0+1, onset edges per beat, each against a ~30 s baseline → `intensity` 0..1
(0.5 = as usual) and `trend` (slope over 6 bars). Output: colour-jump size small / medium /
large and hard cut vs crossfade, changed only on a bar boundary. Size follows a slow
intensity (EMA 0.3/bar), any change needs 2 bars, a step down also needs the last step up
to be 16 bars old. A
drop (level ×1.5 or bass ×2 against the last 4 bars, on a loud bar) goes large on its first
bar. SwapEffect with `sl_jump` = 1: B side is 40 / 70 / 100 % of the way from A (HSV, hue the
short way), hard cut on a drop or while large, crossfade 80–200 ms otherwise. **Never changes
when a swap fires.** Group: host writes `SectionLevel.toWire()` into sync byte 99 (payload
99 → 100, length-guarded; old clients ignore it); clients follow the host's byte, an old host
(no byte) leaves the client on its own flag. Telemetry always (flag off too): `sl_i10/50/90`,
`sl_s/m/l`, `sl_chg`, `sl_hard`, `sl_soft`; `remote_cfg.slj`.
**Why:** `energyLevel` is post-AutoGain and flat; MusicalSectionDetector never reports a
buildup and reports drops only after silence. Palettes have 2 colours, so a jump "size" has
to be derived from the pair.
**Offline** (new golden signals d1 build-up with clap roll + 20→900 Hz high-pass → drop with
bass, d2 loud/calm/loud, d3 quiet/loud contrast; native file captures on SM-G780G):
d1 groove M → build-up S (low end filtered away) → L 1.5 bars before the drop (claps as loud
as the drop) — first cut used level only and was 2.5 bars late, bass-return cue added;
d2 calm S within 5 s, loud L within 2 s; d3 loud L 2 s after, quiet M 5 s / S 9 s after,
loud L 2 s after. field_0926 (22 min): 24 size changes = 1.1/min, all at breakdowns / drops / the
L→M settle 30–45 s after a drop; stable stretches 246–606 s and 663–872 s: 0 changes. A
step detector on the fast intensity (first version) flapped M↔L 3.2/min on the same trace.
**Also:** `replay_show` now applies `DspParams.applyMap` with the live 1.6.7 config
(`tools/pull_live_cfg.sh`). Re-run of 45 traces + n2/n3/noise + t1–t5 + x1–x3: on-target
72.1 % both ways, t1–t5 readapt identical; only x1 cv 0.070 → 0.104 and n2.sal3 −0.01.
No earlier conclusion falls; the MusicalSection break share (70–100 %) was an artefact of
the missing registry.
**Flag / key:** `sl_jump` (0/1), `sl_hold_bars` (16, 2–32). NULL on every row.
**A/B expectation:** no timing metric moves (`sgap`, `sphase`, `swap_interval_cv`
identical within the 0.025 noise floor); `sl_chg` ≤ 1 per window in steady music;
visual only — judge by eye.
**Revert:** `sl_jump = NULL`.
**Outcome:** waiting for the owner to look at the intensity timeline.

### 2026-09-26 — 1.6.7+80: `pll_tempo_inject` (dark), PLL tempo telemetry, field-trace findings

**Field trace, first use** (`field_0926`: 1de7e096 28:47–38:38 + all of c1e8575f; the
first 28 min of 1de7e096 were lost to rotation — 4 × 12 MB kept only ~28 min, now 10 files):
the 170 BPM stretch (1de7e096 32:37 on) is **BEX taking a stable 2× answer** (170.4, stable)
while Dart IOI reads 81–87; the dwell guard then holds it (~500 held frames per 10 s window
whenever BEX drops). `bex_oct_release` does not fire because BEX's live value keeps moving
between ~170, ~85 and noise (60–120) — it never stays within ±4 % of IOI for 8 beats. Same
pattern in c1e8575f (184 vs IOI 93–119, BEX alternating 92/184). The native bank sat at its
60.6 floor for most of it, so the PLL ran at a different tempo from the published one.

**`pll_tempo_inject` (Kotlin + Swift + Dart, NULL):** the native PLL period blends (0.04 per
hop) toward the tempo Dart publishes via the new `setPublishedTempo` method (not `setConfig`,
which restarts capture on iOS), while it is < 3 s old; the phase still comes from the onsets.
Dart pushes on a > 0.5 % change and at least every second, only while the flag is on. The
features map now carries `pllBpm`; beat_sample gains `pbpm` (PLL tempo — never published
before; `nbpm` is the bank) and `pll_sd` (PLL phase sd at BarCadence swaps). `src_mismatch`
uses `pllBpm` when present.

**Offline (native_sim, open loop: published tempo from a baseline replay, injected into the
simulated PLL; base traces only — the device variants cannot be re-simulated):**
PLL phase sd at true beats base → inject: a1 0.29 → 0.02, a3 0.28 → 0.02, b1 0.24 → 0.035,
b2 0.17 → 0.045, t1 0.34 → 0.035, t2 0.19 → 0.041, t4 0.33 → 0.034, x3 0.18 → 0.027; already
low traces unchanged (≤ 0.045 everywhere). **But the mean phase is wrong on several**:
b1 +0.49, b2 +0.41, b3 −0.28, t1/t4 +0.30, t2 +0.38, x2 +0.48 beat — the onset correction
locks the now-steady PLL onto off-beat hats/bass. On target (−85 ± 60 ms): mean 36 → 61 %,
worst 0 → 0 % (b3, t4, x1, x3); x1 100 → 0 %. Cadence unchanged except n3_speech 0.98 → 0.92.
readapt true (s) base → inject: t2 7.6 → 5.3, t3 15.1 → 13.9, t4 2.1 → 2.0, t5 11.9 → never,
x1 never → 11.1, x2 never → 12.0. **Verdict: fixes the tempo, not the phase; do not enable
alone.** The field-trace replay can only show the baseline — a trace holds the native outputs,
not the audio, so a native change cannot be replayed on it.

Also: the OSF ring comment said "4 seconds at 45 Hz"; it is 180 hops × 10.667 ms = 1.92 s
(Kotlin; iOS depends on the callback interval).

### 2026-09-26 — 1.6.7+79: held-octave release, pulse cap, field trace, onset-candidate shadow

**Where the 2× of session d5b04e8a came from (beat_sample; no field trace existed):**
0:04–1:04 the **tempo dwell guard** held 205.7 — `dwl_hold` 330–501 frames per 10 s window —
while BEX live read 40–123 and Dart IOI 121–141. 205.7 vs ~128 is 1.6, not an octave; where
205.7 itself came from in the first 0.5 s (before BEX's first stable answer at 3.6 s) cannot be
read from beat_sample. 19:20–25:41: **BEX itself** proposed it (`bex_bpm` 207.7 at take 0.89),
then BEX hold and the dwell guard kept it (`dwl_hold` up to 501) while IOI said 86–107.
NativeOctaveGuard/TOA are not implicated (native was at its 62–65 floor, `src_nat` ≈ 0); `htg`
only halves. The probe log of the session carries tempo per second, not the layer.

**`bex_oct_release` / `bex_oct_beats` (`octave_release.dart`, 8 tests):** BEX live + IOI agree
(±4 %) for 8 beats on ≈ ½ or 2× (±6 %) of the held tempo → take BEX's value; BEX hold and the
dwell (`TempoDwell.adopt`) take it too. One value, never an average (56c7ab48). New golden
signals x1_100_busy8, x2_104_eighths, x3_96_rolls (8th-note first half, plain quarters after):
back to the true tempo after the change x1 24.2 → 7.2 s, x2 26.2 → 9.2 s; x3 never in both —
there BEX and IOI both say 192 stably, only native (95–100) is right, so it is not a hold.
No change on the 45 traces, n2/n3/noise, t1–t5.

**`pulse_cap`:** no brightness pulses while BarCadence owns the colour (both its branches).
A per-beat version still left house at 1.7 visual events/beat (the pulse lands just before the
swap of the same beat). Offline events per beat: mean 1.41 → 0.75, max 2.01 → 1.03; cadence
unchanged.

**Field trace (always compiled, armed by file):** `adb shell touch …/files/trace_on` → every
native features frame goes to `trace_<n>.jsonl` (golden format, 12 MB rotation, newest 4 kept).
`tools/run_field_trace.sh <name> [EXTRA]` pulls, concatenates, removes them from the phone and
replays through `replay_show.dart`. `replay_show.dart` now also logs brightness pulses.

**Onset-candidate shadow:** besides bands 0+1, trackers on gated OSF, native isBeat impulses and
native raw bass magnitude run in shadow; `beat_sample.opx_c50_<name>` / `opx_hi_<name>` (≥ 4).
The Dart bands are already pre-AutoGain, so "bands before AutoGain" is the existing `b01`.

### 2026-09-26 — 1.6.7+78: onset phase falls back to the PLL, runs in shadow, gate 4

**Fallback:** with `bl_onset_phase` on, the onset phase steers only while its confidence is
≥ `bl_onset_conf_min`; it hands back to the +77 path (PLL phase through the anti-phase test,
never a free run) after 2 beats under `conf_min − 0.5`. Entry snaps the next observation.
Default gate raised 3 → 4: at 3 n3_speech cadence fell 1.00 → 0.98; at 4 and 5 it is 1.00
with identical readapt and on-target numbers.

**House "regression" was a metric artefact.** `on the beat, comp.` subtracts the median offset
and counts the first 20 s. Measured instead: steady (> 25 s) swap offset vs the TRUE beat and
the share inside −85 ± 60 ms (the fire lead). House b3.sal3 / sim0: +77 swaps at +10 / +13 ms
(on the beat, i.e. no lead — 0 % on target), onset phase at −100 ms (100 %). The tracker alone
on b3.sal3: error −0.042 beat, p10–p90 0.002, confidence 7. The off-beat bass does not compete.
Band variants (`bl_onset_band`, dark): 0 b0+b1 rise 99.2 % mean / 91.9 % min on target; 1
bands[0] only lags 0.14 beat (53.5 % / 0 %); 2 normalised rise ≈ 0; 3 b0+0.5·b1 97.6 % / 76.3 %.
Default stays 0.

**Offline, +77 vs fallback (gate 4):** readapt true/settled t1 never/5.9 → 1.8/1.8, t2
1.6/8.8 → 4.7/2.8, t3 10.7 → 10.7, t4 6.9 → 1.8, t5 17.6/15.8 → 9.2/9.2. On target (−85 ± 60 ms,
steady): mean 72.1 → 99.2 %, worst trace 0 → 91.9 %. Cadence: 45-trace dominant 0.916 → 0.916;
b1 dev0/kick/sim0 and b3.dev0 −1 pt; n2/n3/noise unchanged.

**Shadow telemetry (always):** the tracker runs whenever BarCadence is in charge; per window
`op_c10/op_c50/op_c90`, `op_hi` (share ≥ 3), `op_d`/`op_dsd` (signed onset − PLL phase, beats),
`op_t` (share steered). `src_mismatch` and `remote_cfg.blop` are in this build.

### 2026-09-26 — `bl_onset_phase`: BarCadence phase from onsets, not from the PLL (dark)

**Semantics confirmed.** `beat_sample.nbpm` = `analyzer.nativeBpmRaw` = Kotlin `nativeTempoBpm`
(the resonator-bank winner, EMA 0.92/0.08). The published phase is `pllPhase`, whose period
blends toward that same value (0.04 × conf per hop when conf > 0.3, else toward `memorizedBpm`
at 0.002 — and field `nconf` ≈ 0.2, so in the field the PLL mostly follows a MEMORISED tempo
that is not in telemetry at all). On top of that every OSF > 0.35 pulls the phase toward the
nearest integer by up to 0.3 (osf × 0.30). Golden, bank on 85 while the music is 128
(b1_128_openhat, t1, t2): PLL wraps at 88–94 BPM, intervals p10/p90 555/789 ms, phase at the
TRUE beats sd 0.25–0.29 beat; where bank and song agree (b3, c1, c2) sd 0.02. That is the
±0.3-beat wobble of §5.2. Native stays under ~120 in the field because of the 80–155 groove
prior plus the alternation demotion (`altMinBpm` 130: at ≥ 130 BPM a strong/weak alternation
halves the tempo), with 5-BPM bins and a 1.9 s OSF ring (180 hops × 10.67 ms, not 4 s).

**What:** `lib/audio/onset_phase_tracker.dart` (7 tests) — ψ at the arbiter tempo, half-wave
rise of bands 0+1 into 16 bins, 10-beat exponential memory, parabolic peak, confidence =
peak/mean. With `bl_onset_phase` = 1 BarCadence is fed ψ − peak and the PLL phase is unused;
below `bl_onset_conf_min` (3) it coasts; on the first trusted frame the next observation is
taken whole. Telemetry `op_d` (|onset − PLL| beats), `op_c`, `op_t`; `remote_cfg.blop`.

**Offline (on the +77 config):**

| trace | +77 | + onset phase | + onset + bex 5000/5 |
|---|---|---|---|
| t1 | never / 5.9 | 1.8 / 1.8 | 1.8 / 1.8 |
| t2 | 1.6 / 8.8 | 4.8 / 6.7 | 18.4 / 7.7 |
| t3 | 10.7 / 10.7 | 10.7 / 10.7 | 8.2 / 7.4 |
| t4 | 6.9 / 6.9 | 1.8 / 1.8 | 1.8 / 1.8 |
| t5 | 17.6 / 15.8 | 9.1 / 9.1 | 6.8 / 6.8 |

On-beat (compensated, vs the true beat): a3.sal3 7 → 97 %, a3.sim0 18 → 97 %, a3.kick 81 → 98 %,
b1.sim0 75 → 90 %, b2 86 → 95 %; house b3.sal3/sim0 91 → 86 %, clean traces −2 pts. Cadence:
45-trace mean dominant 0.916 → 0.913 (0.921 with bex), 12 traces slightly worse (c2_174 −3/−4,
b2 −3, c1 cv 0.009 → 0.024); n2 / n3 / noise unchanged. Gate 2 vs 3 vs 5: same readapt, gate 2
lets n3_speech drop to 0.94–0.97. **Field risk:** the probe's thresholded bands-0+1 kicks were
phase-flat on real music through the mic; if `op_c` never passes 3 in the field the cadence
free-runs on the arbiter tempo — watch `op_t`.

### 2026-09-26 — BEX window measured (config only, NOT set) and `bl_src_consistency` (dark)

**BEX, offline, on top of the +77 config (coast + antiphase + prior):**

| arm | t1 | t2 | t3 | t4 | t5 (readapt true / settled, s) | tempo t3 / t5 | 45 traces dom / cv |
|---|---|---|---|---|---|---|---|
| +77 | never / 5.9 | 1.6 / 8.8 | 10.7 / 10.7 | 6.9 / 6.9 | 17.6 / 15.8 | 6.2 / 4.2 s | 0.916 / 0.079 |
| bex 4000/4 | 1.8 / 5.9 | 1.6 / 9.7 | 8.2 / 9.0 | 9.8 / 5.0 | never / 14.6 | 3.1 / 3.2 s | 0.920 / 0.073 |
| bex 5000/5 | 1.8 / 5.9 | 1.6 / 9.7 | 9.8 / 9.8 | 9.8 / 6.9 | 6.8 / 6.8 | 4.2 / 4.2 s | 0.924 / 0.071 |

Both: b1 open-hat plain/dev0/devk cv 0.026–0.033 → 0.075–0.087 (dominant 1.00 → 0.99); n2/n3/
noise unchanged; steady tempo 100 % everywhere. t2 never reaches 128 within 2 % in any arm
(the analyzer holds 122.7 — IOI; native is at 85). Not written to the database.

**`bl_src_consistency` / `bl_src_tol` (NULL):** BarCadence ignores the grid's phase while the
native PLL tempo (`nativeBpmRaw`) and the arbiter tempo (`a.bpm`) disagree by > 3 % and not by
an octave; the flywheel runs on the arbiter tempo. `src_mismatch` {r, ms ≥ 1 s} is logged even
with the flag off. Offline: t1 never → 1.5 s, t2 settled 8.8 → 2.1 s, t4 6.9 → 1.9 s; with bex
4000/4 all four at 1.6–6.6 s. **Caveats:** on t1 native sits at 85 from the first second, so the
flywheel free-runs from a PLL-seeded phase at 127.8 vs 128 — it lands on the beat and then
drifts (settled 28 s); regressions c2_174 kick/sal3/sim0 dominant −3 pts (a 3:2 native lock at
the start), b1 kick/sal3 −1, n3_speech.dev0 1.00 → 0.99. Tried and rejected: requiring 1.5 s of
persistent mismatch (t1/t4 back to never, regressions unchanged) and BeatClock's phase during
the mismatch (n3_speech 0.74–0.85).

### 2026-09-26 — 1.6.7+77: transition telemetry, rolling anti-phase (dark), and what the prior really reaches

**Chain on 1.6.7 (`aa_unified_clock` = 0), measured in code:**
phase → `features.nativeBeatPhase` (native PLL) → `a.beatPhase` → SwapEffect `_beatAlignmentPhase`
(locked/drifting: native; searching: BeatClock flywheel) → AntiphaseGuard offset → BarCadence.
bpm → native or Dart IOI via the arbiter/BEX/dwell → `a.bpm`; BeatClock's bpm is NOT used.
state → `BeatClock.confidence` → `a.beatClockState`; confidence → max(native/IOI conf, state
0.85/0.55/0.20). BarCadence's scope = state ≠ searching ∧ conf ≥ 0.5 ∧ not silent, and drifting
is already in scope (`cm_drifting` = 1). So `bc_same_tempo_prior` only turns drifting into
locked sooner — nothing BarCadence reads changes (phase native, bpm arbiter, scope already open).
To shorten the return it would have to seed the TEMPO: the arbiter / BEX (see below) or the
native resonator bank.

**Telemetry (always on, additive):** events `coast_start` {bpm}, `coast_end` {ms, how:
same|new|expired}, `antiphase_flip` {r, v (votes/8), why: enter|gap|seed|rolling}, `prior_lock`
{bpm}, `bl_regular` {ms: grid lost → four regular swaps again}; per-window counts in
`beat_sample.bl_ev`. `remote_cfg.bcar` for the new flag.

**`bc_antiphase_rolling` (NULL):** back-to-back 8-beat windows while in scope, flip when two
in a row pass ratio + 6/8. Golden: identical to coast+antiphase+prior on all 45 traces (b1 open
hat and b3 house included); t2 settled 8.8 → 4.0 s; t1 unchanged. **It cannot fix t1/t2**: there
the native bank locks to **85 BPM (= 128 × 2/3)** after the cut, the analyzer keeps 127.8 /
122.7 from IOI, and the published phase is the 85-BPM PLL's — the phase ROTATES against the
cadence, it is not a steady half-beat offset.

**Why the new tempo takes 4–10 s (diagnosis, no code change):** native reaches the new tempo
fast — t3 150 BPM (grid bin for 148) at 0.9 s, t5 100 at 3.0 s — while `a.bpm` follows at
6.2 s / 4.2 s. The delay is Dart-side, mainly BEX (`bex_window_ms` 8000, `bex_stable_n` 8).
Offline estimates: `bex_window_ms` 4000 + `bex_stable_n` 4 → t3 6.2 → 3.1 s, t5 4.2 → 3.2 s,
steady tempo unchanged on a3/b3/c2/b1; BEX off → t3 5.2 s but t5 6.2 s; everything short
(BEX off + `noct_jitter_ms` 3000 + dwell off) → t3 1.1 s but a3 steady tempo 100 → 87 %.
Native side: 29 candidates at 5-BPM steps put 128 between bins (125/130) while 85.0 matches
128 × 2/3 almost exactly — the 3:2 lock on t1/t2. Candidate: finer bins or peak interpolation
in `updateTempoTracking` (not measured; needs native_sim), and the published phase should not
come from a PLL the octave guard has flagged (offline `aa_unified_clock` = 1: t1 never → 6.5 s
on the true beat, but t5 17.6 s → never — not a free switch).

### 2026-09-26 — anti-phase test, same-tempo prior, jump gate (dark)

**Ground truth first:** the t1–t5 labels are right — strong kicks sit on the labelled beat
(50 vs 3 on the "and") and single-pattern segments put the kicks at +0.02…+0.04 beat. The
grid itself is wrong after the cut: t2 +0.48 beat, t5 +0.48 beat (R 0.74 / 1.00), swaps on
t1/t4 ~0.5 beat off in every arm; before the cut it is fine. No generator change.

**What (all NULL on every row):**
- `bc_antiphase` / `bc_antiphase_ratio` — `lib/audio/antiphase_guard.dart` (8 tests). Not in
  BeatClock: with `aa_unified_clock` = 0 the published phase is the native PLL's, so it sits
  at BarCadence's input and adds 0 / 0.5 to the grid phase. Armed on (re)entry into scope,
  after a >1 s frame gap (breaks never change state — the rms gate skips silent frames) and on
  every BarCadence re-seed. Uses the RISE of bands 0+1, not the level (the 200 ms off-beat
  bass out-weighs the kick in level and flipped a correct house grid), and needs 6 of 8 beats
  agreeing besides the 1.3 ratio (random onsets on n3_speech reached 1.3 by chance). A tie
  sides with the coasted flywheel — only when the arm came from a real coast; siding with it
  after a mere re-seed flipped n3_speech.dev0 (1.00 → 0.86).
- `bc_same_tempo_prior` — BeatClock: after searching, same tempo ±3 % + 3 confirmations
  (counted across searching and drifting) = locked. Unit test: 120 BPM break relock faster
  than off; a new tempo takes the unchanged path. No golden trace reaches `searching`, so it
  is not exercised offline.
- `bl_jump_min_conf` (0.8) + the counted jump beats must agree within 1 % — n3_speech is
  "locked" at 0.85 like music, so the confidence gate alone does not stop it.
- The whole-period stall fix is now behind `bl_coast_ms` (it had changed the default path).

**readapt_ms, true beat / settled (s):**

| trace | base | coast | +antiphase | +prior | all on |
|---|---|---|---|---|---|
| t1 xfade 128 | never / 5.9 | never / 5.9 | never / 5.9 | never / 5.9 | never / 5.9 |
| t2 124→128 | 1.6 / 8.8 | 1.6 / 8.8 | 1.6 / 8.8 | 1.6 / 8.8 | 1.6 / 8.8 |
| t3 128→148 | 10.7 / 10.7 | 10.7 / 10.7 | 10.7 / 10.7 | 10.7 / 10.7 | 6.6 / 7.4 |
| t4 break same | never / 1.6 | 6.9 / 6.9 | 6.9 / 6.9 | 6.9 / 6.9 | never / 5.8 |
| t5 break → 100 | never / 15.5 | never / 7.7 | 17.6 / 15.8 | 17.6 / 15.8 | 22.4 / 6.8 |

Golden regression (45 traces, dominant gap class / cv): coast, +antiphase, +prior are
identical to base on every trace, n3_speech and the noise controls included. All on: b1
0.99 → 0.90–0.92, a3.sal3/sim0 cv +0.05, n3_speech 1.00 → 0.89 (acq + jump + split 128).

### 2026-09-26 — BarCadence transitions: coast, fast gear, jump re-seed, stride per song (dark)

**What:** four dark behaviours in `lib/audio/bar_cadence.dart` (10 new tests, 32 total),
wired in `visualizer_effects.dart`, keys in `supabase/20260926_bl_transitions.sql`
(applied, every column NULL = off, no row sets them). Logged `blc` / `bla` / `blj` / `blsp`.
- `bl_coast_ms`: on `searching` (or a >1 s frame gap from the rms gate) the flywheel keeps the
  last tempo and phase instead of resetting; on the grid's return ±6 % tempo = continue,
  otherwise re-seed at once from the grid's first estimate. After the window: old path.
- `bl_acq_beats` + `bl_acq_phase_gain` 0.5 / `bl_acq_tempo_alpha` 0.25: fast gear after a
  re-seed or TWO consistent (within 0.1 beat) grid errors > 0.25 beat, N beats then a linear
  ramp back to 0.15 / 0.06.
- `bl_jump_pct` / `bl_jump_beats`: >3 % for 3 beats re-seeds (anchor held while counting —
  gliding shrank the counted deviation). Replaces the 8 % / 4-beat snap when on.
- `bl_stride_per_song` / `bl_stride_split`: stride fixed at (re)seed, no dead band.

Also: whole-period advance after a stall (the phase survives instead of restarting at "now").
Tools: `gen_signals.dart` writes five transition signals t1–t5 with `*.truth.json`;
native traces captured on the SM-G780G by file run; `analyze_probe.dart --truth` prints
`readapt_ms` (vs the TRUE beat, lead taken from the 20 s before the transition) and
`readapt_settled_ms` (vs where the swaps settled).

**Offline result (1.6.7 config = base; all four on, split 128 / 132):**

| trace | true: base → new128 / new132 | settled: base → new128 / new132 |
|---|---|---|
| t1 crossfade 128 | never → never / never | 5.9 → 5.9 / 5.9 s |
| t2 124 → 128 | 1.6 → 1.6 / 1.6 s | 8.8 → 8.8 / 8.8 s |
| t3 128 → 148 | 10.7 → 6.6 / 2.1 s | 10.7 → 7.4 / 2.1 s |
| t4 break, same grid | never → never / never | 1.6 → 5.8 / 5.3 s |
| t5 break → 100 | never → never / never | 15.5 → 7.7 / 7.7 s |

**The grid is the limit, not BarCadence:** after the transition the grid itself settles
~0.5 beat off the true beat on t1, t4, t5 (and −173 ms on t2) in BOTH arms, and takes
6–10 s to report the new tempo. On t4 the coast holds the correct pre-break phase and is
then pulled onto the grid's wrong one — that is why "settled" got slower there.

**Not worse? No, not everywhere.** Music: a3.sal3 / a3.sim0 cv 0.108 / 0.121 → 0.163 /
0.165 (fast gear follows a grid that is wrong there); b1 kick/sal3/sim0 dominant class
0.98–0.99 → 0.94–0.96 with split 128 (128 BPM sits on the split), fixed with 132 but then
b2 cv 0.105 → 0.157; c1.kick cv 0.021 → 0.055. Negative controls: n3_speech dominant
1.00 → 0.88 (jump re-seeds on speech tempo noise). Coast alone showed no regression.

**Expect if enabled:** faster settle after tempo changes (t3/t5), `readapt_settled` down;
watch cadence cv on steady songs. **Revert:** leave the columns NULL (they are).

### 2026-09-25 — `bl_kick_gain` back to 0 (config only): the kick signal is noise in the field

+76 probe (b5dcc1f6 + f49e8c33, 94 min): the bands-0+1-rise "kick" fires **2.7× per beat**
on real music at the phone mic, with a flat phase against the swaps even for the strongest
10 %. It cannot steer, and the probe's "near a heard kick" score is chance-level (≈ 70 %)
— including the +74/+75 readings. Cadence stays as is (`cm_bar_lock`, `cm_drifting` = 1).
Next: capture real songs through the phone mic, hand-label beats, validate a detector
offline before steering or scoring with it.
Revert: `update dsp_version_config set bl_kick_gain = 0.15 where app_version = '1.6.7';`

### 2026-09-25 — 1.6.7+76: BarCadence steered by the heard kick (`bl_kick_gain`)

**What:** `BarCadence.onKick` + `KickEdge` (bands 0+1 rise, same rule as the beat probe).
Recent kick phases (last 24, positions kept in the flywheel frame) form a histogram; a kick
steers only if it belongs to the ONE clear peak (`bl_kick_window` 0.1 beat). Two peaks more
than 0.2 beat apart (kick + off-beat bass) = kicks abstain, grid steers. While kicks steer,
the grid gives tempo and start only (`bl_grid_gain_kick` 0) — two references with an
integral settle halfway between them. Migration `supabase/20260925_bl_kick.sql` applied,
`bl_kick_gain` = **0.15 on the 1.6.7 row**. Logged `remote_cfg.blkg`.

**Why:** beat probe on 40c5a600 (+75) vs heard kicks: +6 ms at 126 BPM, −56 ms at 124,
+117 ms at 114, 43 % on the "and" at 151 — the cadence was right, the grid's phase was not.
Fleet `sphase` cannot see this (it is measured against the grid).

**Offline golden** (compensated on-beat, B → C): a3.sal3 22 → 87 %, a3.sim0 8 → 86 %,
a3.kick 81 → 95 %, b1.sim0 75 → 86 % (half-beat offset gone), b2 89 → 94 %; house b3
unchanged (kicks abstain); b1 plain/devk 88 → 85 %; cadence and never-freeze unchanged.
Rejected on the way: a fixed window around the flywheel (0.3 traps house at +0.25 beat =
+123 ms, 0.2 cannot reach a 0.23-beat error), grid tie-break and peak hysteresis (house
swung to 27–61 %).

**Expect:** beat probe per song — on-beat up, |offset| ≤ 60 ms, "and" share down on songs
like the 151 BPM one; cadence metrics unchanged.

**Revert:** `update dsp_version_config set bl_kick_gain = 0 where app_version = '1.6.7';`

### 2026-09-25 — 1.6.7+75: BarCadence lands on the beat again

**Field session cdcd0f32 (1.6.7+74, 112 min, `bll` 1):** the cadence goal was met —
locked gaps one class 89 % (<120 BPM 96 %, 120–140 92 %, >140 91 % at 2 beats), **3+-beat
gaps 0 %** (1.6.6 e580b5e4: 84 %), `swap_interval_cv` **0.07** (0.21), all locked swaps
`bl`. But the PHASE got worse: `sphase` b3+b4 **17 %** (1.6.6: 4.4 %), on-grid b6+b7 24 %
(46 %), peak moved to b0–b2 — swaps landing 0.1–0.3 beat late.

**Two causes, both reproduced offline in `bar_cadence_test.dart`:** (1) frame quantisation —
observation and fire both happen on a frame, so the flywheel settled one frame late
(+39 ms at 43 ms frames); now the crossing is dated back by `q × beatMs` and the fire goes on
the frame nearest the target. (2) the grid runs 1–3 % off the reported BPM, and a
phase-only loop keeps a steady error of slip/gain (+41 ms at 1.5 %, +80 ms at 3 %); now a
frequency term `bl_freq_gain` (0.006 ≈ gain²/4) folds the error into the period. After:
|median| < 15 ms in all four cases. Offline golden replay unchanged (one gap class
≥ 91.7 %, 3+ beats 0 %).

**Expect on +75:** `sphase` b3+b4 back ≤ 5 %, b6+b7 ≥ 45 %, cadence numbers unchanged.
Build number bumped only so the two builds can be told apart (`sha` is dirty on both).

### 2026-09-24 — 1.6.7: `cm_bar_lock` — one rule for when the colour changes

**What:** new pure module `lib/audio/bar_cadence.dart` + 14 tests. With `cm_bar_lock = 1`
the colour instant comes from a flywheel on the grid phase: period from the smoothed tempo,
phase pulled 15 % (`bl_phase_gain`) toward each observed fire-point crossing. Every beat
below 120 BPM (`bl_slow_bpm`), every 2nd above 140 (`bl_fast_bpm`), dead band keeps its
stride, change needs 8 s (`bl_hold_ms`) or a > 8 % tempo snap; bar-aligned only at
(re)start. While it is in charge the metronome tick, the chain colour and the phase-guard
park are bypassed; the chain still pulses. Scope = locked (+ drifting with `cm_drifting`).
Migration `supabase/20260924_cm_bar_lock.sql` applied; **1 on the 1.6.7 row**. Logged
`remote_cfg.bll`, swaps tagged `bl`.

**Why:** the cadence was never a pattern. Fleet 1.6.2–1.6.3: locked gaps 2/3/4+ beats at
~30/33/30 %. cs2: 1/2 mixed at steady tempo in 14–79 % of windows. Offline a3_128: 75 %
of commits were parks released either at the window opening or a beat later → 1,3 / 3,1;
and the published grid itself re-phases ±0.3 beat per beat (b1_128 gaps 1.32/1.68).

**Offline golden replay** (32 music traces, `tools/replay_show.dart` + `analyze_probe`):
one gap class ≥ 92.4 % on every trace, 28/32 ≥ 97 %; 3+-beat gaps 0 % (before up to 98 %).
On-beat (compensated) equal or better on 26/32; −4…−6 pts on c1_140 kick/sal3 and b3
sal3/sim0 (flywheel smoothing). Noise traces: never-freeze held (max gap ≤ 2.8 s; a grid
frozen after lock started the flywheel from phase — found and fixed during the bench).

**A/B expectation:** locked `sgap` dominated by one bucket (≥ 90 % of gaps), cv < 0.1,
`swaps` = `bl` in locked windows, `sphase` b3+b4 ≤ 2 %, wd share not up.

**Revert:** `update dsp_version_config set cm_bar_lock = 0 where app_version = '1.6.7';`

### 2026-09-24 — 1.6.7: `cm_drifting`, one start-up phase instead of two

**What:** the colour metronome's lock test becomes `pgGuardScope(state, cm_drifting)` —
locked, or drifting when the flag is on; never searching. New column
`dsp_version_config.cm_drifting` (`supabase/20260924_cm_drifting.sql`, applied), set to
**1 on the 1.6.7 row**. Logged as `remote_cfg.cmd`.

**Why:** the owner sees two phases before the show settles. e580b5e4: drifting 5.8–14.9 s
ran the raw chain at every due beat (`uc` bursts of 3/s at 187 BPM, cv 1.02) before the
metronome took over at the lock. Now the metronome runs from the first drifting tick.

**A/B expectation:** drifting `uc` share → ~0, drifting cv → ~0.2, no `swap_burst` before
lock; never-lock sessions still swap. Time to first drifting (~6 s) unchanged.

**Revert:** `update dsp_version_config set cm_drifting = 0 where app_version = '1.6.7';`

### 2026-09-24 — `cm_stride_two` switched off (config only)

**What:** `dsp_config` row 3 (`{"cm_stride_two": 1}`, `min_app_version` 1.6.4) set
`active = false`. No code change. Every build falls back to the 1.6.3+69 cadence.

**Why:** the owner's complaint — the swap loses its rhythm while the tempo stands still.
Locked windows at steady tempo (<2 % bpm change) holding both ≥2 one-beat and ≥2 two-beat
gaps: **1–5 %** on builds 60–69 (30+ sessions), **14–79 %** in 9 of 11 sessions since
`cs2 = 1` (build 71+). `swap_interval_cv` ~0.19 → 0.18–0.51, swaps/beat 0.37–1.12 and
session-dependent. Worst at ~150 BPM (3faaa718 79 %, 2d5b3abc 72 %), where stride 2 should
be forced, so it is not only the 120–141 dead band.

**Expectation:** mixed-window share back to ≤5 %, cv back to ~0.19, `remote_cfg.cs2`
absent. No new lever until that holds for a few evenings.

**Revert:** `update dsp_config set active = true where id = 3;`

### 2026-09-23 — 1.6.7+74: `cm_park_keep_parity`, and which gate dug the hole

**What:** (1) telemetry — a new `blk` key in the `beta_dsp_log.summary` jsonb, per 2 s
window, listing withheld colour swaps by the `_logBlock` tag as `tag:n;tag:n` with the
tags sorted (`pg`, `gc`, `up`, `rf`, `abs`, `rfp`, `pp`, `ph`). Additive to the existing
jsonb, no migration. (2) behaviour — `cm_park_keep_parity`, dark, default OFF: a
metronome commit may land only a whole number of strides from the **previous committed
swap**. Off-parity at the direct commit site parks instead of committing (`pp`);
off-parity at the park-release site holds for the next edge that is on parity (`ph`),
under the unchanged 1.5-beat expiry. `parkParityAllows()` in `visualizer_effects.dart`
is the whole rule.

**Why:** `cm_stride_two` clamps the stride to ≤ 2 and does so correctly, yet the golden
replay of a3_128 still showed 6.3 % of swap gaps at 3 beats. The two quantities are not
the same: the histogram measures committed swaps, and a park released one beat late
turns a 2,2,2 cadence into 3,1. 67.6 % of locked commits are released parks, so the
park, not the stride, sets the cadence the listener hears. Nothing in the server data
could attribute a hole to a gate — `SessionEventLogger._swapBlocks` never leaves the
device — hence the `blk` key shipping alongside.

**Flag / key:** `cm_park_keep_parity` (0/1, Dart default 0). `dsp_version_config` 1.6.7
is a clone of 1.6.6. `dsp_config` row **7**, `min_app_version` 1.6.7, rollout 100 %,
`active = false` — `{"cm_stride_two": 1, "cm_park_keep_parity": 1}`. It repeats
`cm_stride_two` because `selectParams` is winner-takes-all.

**A/B expectation:** `gap3` in the `summary` histogram drops toward 0 on the B arm while
`gap1`/`gap2` and `swap_count` hold, and `locked` does not fall. On golden: c2_174
0.0 → 0.0 % three-beat gaps, a3_128 6.3 → 1.8 %, `locked` unchanged (0.800 / 0.922),
longest hole unchanged (4075 / 4395 ms), swaps 112 → 111 and 137 → 137. The a3_128
residual is two `uc`→`uc` gaps in `drifting`, where the metronome is inactive and the
rule does not apply — every `cmp` gap is even. Side effect to watch: on c2_174 the flag
routes nearly all cm swaps through the park (`pg` 68 → 10, `pp` 113, `ph` 113, `cm`
60 → 5), which is neutral on golden but may raise commit lag in the field.

**Revert:** `cm_park_keep_parity = 0` (or `update dsp_config set active = false where
id = 7;`). The `blk` key is additive and needs no server-side undo.

**Outcome:** still measuring.

### 2026-09-22 — 1.6.6+73: swap gaps in beats, and the guard latch becomes visible

**What:** two observation-only additions to the existing `beta_dsp_log.summary` jsonb,
no schema change, no runtime behaviour change. (1) `gap1…gap5p` — per 2 s window, the
histogram of colour-swap gaps measured in beats against the grid live at the swap.
(2) `noct_sus` / `noct_ev` / `jump_ev` — the per-window share of frames with
`NativeOctaveGuard.suspect`, one record per rising edge of the latch
(`t_s|reason:nativeBpm:dartBpm`, reason `jit`/`x2`/`x15`/`any`/`high`), and one per Dart
tempo step over 15 % (`t_s|from>to:suspect:nativeBpm`). `NativeOctaveGuard` gained
`suspectReason`, set on the rising edge only and cleared by `reset()`;
`AnalyzedAudio` gained `nativeOctaveSuspect`, `nativeOctaveReason`, `nativeBpmRaw`.

**Why:** `swap_count` cannot tell an even 2-beat cadence from an alternating 1/3, which
is the distinction the whole `cm_stride_two` pre-registration turns on. And session
`bdc246db` held the evening's highest native confidence (`conf_raw` 0.249) at the
lowest native usage on record (`src_nat` 0.025) — a combination none of the arbiter's
confidence-reading exits can produce, leaving the guard's confidence-blind latch as the
only candidate and, until now, unlogged.

**Flag / key:** none — logging is unconditional. `dsp_version_config` 1.6.6 is a clone
of 1.6.4 and the `dsp_config` v2 rows stay at `min_app_version` 1.6.4, so the DSP
configuration is byte-identical to the previous build.

**A/B expectation:** not an A/B. Read on the next session: whether `noct_sus` is
materially above 0 while `src_nat` is near 0, and whether `jump_ev` entries carry
`suspect = 1`. If both, the guard is the tempo-excursion source; if `noct_sus` is ~0,
the hypothesis is dead and the arbiter is not the path to look at.

**Revert:** the three `summary` keys are additive — dropping them is a code revert of
`beta_telemetry_service.dart` + `supabase_service.dart`, nothing to undo server-side.

**Outcome:** still measuring.

### 2026-09-19 — `ab_split`: the arm is chosen on the device, not by a flip

**What:** new column `ab_split` (dark launch, NULL/0 = off) and `lib/core/ab_split.dart` gains
`pattern`, `letterFor` and `resolve`. With the flag on, each session picks its own arm from the
block index it already keeps (`abn`), pattern **A,B,B,A**. `arm` reports what ran, `pg` reports
what the server sent — captured before the override so the two cannot collapse into one number.
New `abx`: 0 off, 1 active, 2 refused. The debug overlay prints index and arm letter for the
CURRENT session only.

**Why:** the 2026-09-18 evening lost four blocks because the sequence depended on a database write
between blocks, triggered by a message, while the owner was playing music. The write never
happened; six sessions ran one arm and the identical fingerprint was the only trace. Nothing has to
be signalled or flipped now — the owner starts, plays, stops.

**Arms are absolute:** A = guard on (1), B = guard off (0), fixed in code. Not derived from the row.
An arm defined as "the inverse of whatever the row says" would mean different things in different
weeks and the data would stop pooling across evenings — the same defect as a field name carrying
two quantities, only slower to surface.

**The row keeps its authority through a refusal:** `ab_split = 1` with
`se_phase_guard_enabled != 1` does NOT run the split. The row's value runs and `abx = 2` is logged.
The pattern assumes A is the current production default; once production has moved, an evening run
against it measures something it cannot name. A refusal can produce the same `arm` as an A block,
which is why `abx` is a field and not an inference.

**Flag / key:** `ab_split`. Migration `supabase/20260919_ab_split.sql`, applied; column added to
`bootstrap.sql`; the key joins the `missing` check because it parses its own prefix and so never
moves `applied`.

**A/B expectation:** none yet — it ships OFF. First use is the four-block evening: `abn` 1..4 with
`abx = 1` throughout and `arm` reading 1,0,0,1.

**Revert:** `update dsp_version_config set ab_split = null;` — the column can stay.

**Outcome:** shipped off, not yet exercised in the field.

---

### 2026-09-18 — 1.6.3, and the config row that had to come with it

**What:** version 1.6.2+63 -> **1.6.3+64**, purely to separate telemetry. Plus
`supabase/20260918_dsp_version_config_1_6_3.sql`: an exact, column-for-column copy of the 1.6.2
row. 442 columns compared, 0 differing.

**Why:** `app_version` is what picks the row (`fetchDspVersionConfig(AppInfo.version)`). A 1.6.3
build with no 1.6.3 row finds nothing and runs on Dart compile-time defaults — `cm_enabled` false
(ColorMetronome OFF), no `cm_target_ms`, no shadow grid. That is a different app, and it would have
silently invalidated the arm-A baseline the version bump exists to separate. §15.31 again: an empty
credential is not an error, it is silence.

The copy is exact on purpose. Reviewing or improving a value inside a version bump would hide a
behaviour change inside a change that is supposed to have none.

**Flag / key:** none. No new column, no new key, no behaviour change.

**A/B expectation:** none. Every metric must read the same across the 1.6.2 -> 1.6.3 boundary; a
difference there is a bug in the copy, not a finding.

**Revert:** `delete from dsp_version_config where app_version = '1.6.3';` and set `version:` in
`pubspec.yaml` back to `1.6.2+63`.

**Outcome:** still measuring.

---

### 2026-09-18 — the arm gets a channel of its own, before anything can use it (`arm`, `n`)

**What:** telemetry only. `remote_cfg` gains two fields beside the existing `pg`:
`arm` — the phase-guard value the session ACTUALLY ran, falling back to
`SwapEffect.kPhaseGuardDefaultFlag` when the row carries no `se_phase_guard_enabled`; and
`n` — a per-session block index from the new `lib/core/ab_split.dart`, advanced once per
**visualizer entry** (`VisualizerScreen.initState`, which is also where the config is fetched),
persisted in SharedPreferences. No arm is selected yet: `ab_split` does not exist.

**Why:** the evening of 2026-09-18 lost four blocks because a planned config flip never ran, and
six sessions carried an identical FNV fingerprint with nothing to say the design had not happened.
The fingerprint is a property of the server's answer, not of the app's behaviour. Once an arm is
chosen locally the row stops being the truth about what ran, so the channel that records it has to
exist and be verified while the two still agree. `n` makes the pattern index auditable, which was
the only real advantage of a clock-derived arm, without giving up a balanced sequence.

The increment is unconditional — never gated on session length or on how it ended. An aborted block
burns a slot on purpose: an arm that depends on the outcome is not an arm, and the resulting hole in
`n` is visible rather than silently rebalanced.

**Flag / key:** none. No config key, no new column. `ab_split` follows in a separate change.

**A/B expectation:** none of its own. Verification is one session: `arm`, `pg` and `n` all present
in `remote_cfg`, and `n` incrementing across consecutive visualizer entries without an app restart.

**Revert:** `git revert <this commit>`.

**Outcome:** still measuring.

---

### 2026-09-18 — step 0: the phase guard off, as the B arm

**What:** `se_phase_guard_enabled` 1 -> **0** on the `1.6.2` row. Config only, no code.

**Why:** measured on 20 sessions / 968 min of locked audio. The guard parks **67.6 %** of all
colour commits (28 775 of 42 566) and releases them on a detector event, not on a grid time:
`phaseGuardCommitDue` waits for `isBeat` or a phase inside +/-`prox`, else expires after
`se_phase_guard_expiry` = 1.5 beats. `cad_jitter_max` is 580-622 ms in every tempo band, and 1.5
beats at 137 BPM is 657 ms — the largest interval error IS the expiry. Delivered gaps confirm it:
at commanded stride 2 the modal gap is **3 beats** (41.8 %) against 2 beats (39.7 %).

**Flag / key:** `se_phase_guard_enabled = 0`, app_version 1.6.2.

**A/B expectation** (pre-registered against build 60, 3371 locked windows, 562 min, 131.4 BPM):

| metric | A (measured) | B target |
|---|---|---|
| `swap_interval_cv` | 0.213 | < 0.18 |
| share `sgap_ms` >= 1500 ms | 25.9 % | < 12 % |
| `cad_jitter_max` | 607 ms | < 300 ms |
| swaps / min | 45.8 | unchanged +/- 10 % |
| `sdb`/(`sdb`+`sob`) | 25.16 % | **guard metric — must not fall** |

`blocks.pg` -> 0 and `swap_bar_pg` -> 0 are tautologies and are not results. If the intervals
regularise but the downbeat share falls, the answer is the middle lever
(`se_phase_guard_prox` 0.15 -> 0.30), not guard-off. The 334 ms floor is unaffected: it lives in
`_absoluteFloorBlocks` inside `_commitUnifiedSwap`, on every path, parked or not.

**Revert:** `update dsp_version_config set se_phase_guard_enabled = 1 where app_version = '1.6.2';`

**Outcome:** still measuring.

---

### 2026-09-18 — two commits that had no name of their own (`wk`, `cmp`)

**What:** telemetry only. Two colour commits that were logging under someone else's path tag now
carry their own. The silence/startup wake swap logs `wk` instead of the chain's `uc`. A colour swap
that the mid-beat phase guard parked, and that the release site then committed with `path: null`,
logs `cmp` when it came from `ColorMetronome` (`cg` is unchanged, `pg` blocks are unchanged). New
field `_pgFromMetronome`, cleared in `reset()` and set at both park sites.

**Why:** measured on 1.6.2 — 20 sessions, 968 minutes of locked audio. 28 775 of 42 566 commits
(67.6 %) were released parks, and every one of them logged as `uc`/`ucm`. `swaps.cm` showed 13 459,
which reads as "the metronome owns a third of the colour" when it in fact originates ~99 % of it
(`swap_bar` + `swap_bar_pg` are disjoint and are the honest denominator). A commit that loses its
origin makes a cadence A/B unreadable, and the next A/B is a cadence A/B.

**Flag / key:** none. No config key, no behaviour change, no new column.

**A/B expectation:** none of its own. This is the precondition for the `se_phase_guard_enabled`
A/B: in the A arm `cmp` + `cm` should account for ~99 % of locked commits, and `uc` should fall to
the handful of genuine non-metronome chain fires.

**Revert:** `git revert <this commit>` — nothing else reads the new tags yet.

**Outcome:** still measuring.

---

### 2026-09-15 — the shadow grid is ready to answer, and its numbers are built to be compared

**What:** `GridShadowRunner` now reports the four numbers the shadow run exists for, each
one built from the same denominator as its live counterpart, so the comparison is direct
rather than merely parallel (§13-e):

* `shadow_swaps`, `shadow_sgap` (beats) and `shadow_sgap_ms` — the beat histogram divides
  by the SAME window `beatMs` as `sgap`, never by the shadow's own tempo;
* `shadow_bar` — where in the bar the shadow swap landed, filed by the SAME BeatClock bar
  counter that fills `swap_bar`; the shadow has no bar counter and does not invent one;
* `shadow_pg` — what the grid would have done at every instant the phase guard parks,
  split into `tick` / `quiet` / `nogrid`, all three emitted with zeros included (§13-d),
  plus `shadow_pg_ms`, the tolerance-free median distance to the nearest shadow tick.

Two things that would have corrupted the run silently were fixed with it: the shadow's own
`AttackDetector` is no longer gated by `atk_enabled` (the flag governs what attacks do to
the visible swaps, and the shadow draws nothing — with it off the shadow grid would have
had no ATTACK path and no density guard), and every distance is measured from the NEWEST
frame rather than from the one leaving the lookahead queue, which carried a fixed ~64 ms
bias — 13 % of a beat at 120 BPM — into every comparison.

**Why:** `pg` parks 40 % of the live path's decisions and carries 98.8 % of all discarded
ones (§6.2.3, 2026-09-15). The one question the shadow run has to answer is what the grid
does in exactly those instants.

**Flag / key:** `grid_shadow` (still **0**). Nothing is drawn either way; the owner turns
it on in the database.

**A/B expectation:** `shadow_sgap` concentrated on 1–2 beats against today's 3.0–4.0;
`shadow_cv` well under `swap_interval_cv`; `shadow_bar` anchored on slots 0 and 2 against
today's flat `swap_bar`; and `shadow_pg` dominated by `tick` if the grid simply swaps
where the guard parks.

**Revert:** `grid_shadow = 0` — or `git revert` this commit; no live behaviour changes.

**Outcome:** still measuring — waiting for the owner's field session.

### 2026-09-14 — 1.6.2: the grid ticks, and five measurement rules came out of it

**What:** the swap grid works end to end on the golden traces for the first time.
`"does not tick"` became a type instead of a reserved number; minting an epoch became an
event with evidence counted in beats, and the evidence became the MEDIAN of a window
rather than two equal frames; the interval tolerance band went 2 % → 0.5 % once the
evidence made that affordable; the start-up runs at the grid's own pace; HOLD keeps
counting silently and resumes on the next tick of the lattice it slept on, so its door
(`grid_hold_nobeat_ms`) now DEFAULTS to 3500 ms; the density guard counts beat candidates
rather than every attack; and a new dark module, `BeatExplanation`, measures which period
and phase best EXPLAIN the attacks (§6.5) and runs beside the density guard without
touching the picture.

  click120_kick, locked grid   52 / expected ~53 (99 %), cv 0.007, tempo 120.008
  whole trace                  60 / 60 swaps, none under 334 ms, 14 epochs
  start-up                     10.1 beats to the grid, attack : grid rate 1.35x
  synthetic DJ set (3a)        cut followed in 6.0 beats, cv 0.017 / 0.013 / 0.009,
                               drop answered 0.33 beats late ON the downbeat
  measure, both traces         same tempo with and without hi-hats (140.05 / 139.9)

**Why:** every one of those was a measured failure first — 0 swaps out of 55 after the
engine reached gridLock, a grid anchored 12.7 days out, an evidence rule that collected
nothing on a 6 % noisy estimate, a hold that threw its phase away, a hi-hat that put the
show into HOLD for a whole track.

**Flag / key:** everything new is dark. `bex_enabled = 0` (and `bex_window_ms`,
`bex_sigma`, `bex_tol_div`, `bex_min_events`), `grid_enabled = 0`, `atk_enabled = 0`,
`grid_shadow = 0`, `fl_enabled = 0`, `brt_stepped = 0`. The one default that MOVED is
`grid_hold_nobeat_ms`, 0 → 3500 in code, and the grid itself is still off, so nothing in
production changes.

**A/B expectation:** none yet — 1.6.2 is a REFERENCE build. The first field session with
it must show `remote_cfg` with no `miss` for 1.6.2; if keys are missing, the names get
reported and the owner adds them.

**Revert:** `git revert 452b04d 10ed8c7 fc23071 b40e76e fbca422 2f6a91e 071dc72 72944f6
0bc8c6a 3b7ff35 dafd331` (newest first), or reset to `b62f55d`.

**Outcome:** still measuring — criteria 1 and 2 green on the click, 3 waits for a captured
trace of real music, 4 waits for the owner's eyes.

### 2026-09-13 — 1.6.0, and the config row that had to come with it

**What:** `pubspec.yaml` 1.5.2+41 → **1.6.0+42**, built and installed on
SM-G780G (R58R60Y1R4P).

**Why the version bump is not only a version bump:** the running APK's reported
version picks the `dsp_version_config` row, and there was no 1.6.0 row. A 1.6.0
build against 16 rows ending at 1.5.2 would have fetched nothing, every remote
key would have been missing, and every module would have fallen back to its
Dart default — a whole different configuration, reported by `remote_cfg.miss`
as a wall of names rather than as "no row". Copied 1.5.2 verbatim into 1.6.0
(423 columns, via `jsonb_populate_record` so no column list can go stale), so
the new version starts identical to the old one.

**Flag / key:** none changed. `grid_shadow`, `grid_enabled`, `atk_enabled` and
`fl_enabled` are 0 on 1.6.0 exactly as on 1.5.2 — verified after the insert.

**A/B expectation:** none. This build is the A arm: the shadow grid is compiled
in and off, so a microphone check here establishes that A2's native split
changed nothing.

**Revert:** `pubspec.yaml` back to 1.5.2+41; the 1.6.0 row can stay, it is inert.

**Outcome:** installed and launched, `versionName=1.6.0 versionCode=42` read
back from `dumpsys`. The device dropped off USB shortly after launch, so no log
was captured — the microphone check itself needs eyes and ears on the phone.

---

### 2026-09-13 — shadow mode: the grid runs, computes, and draws nothing

**What:** phase 4 stage B. `GridShadowRunner` (`lib/audio/grid_shadow.dart`)
constructs a `GridEngine` and an `AttackDetector`, feeds them the analysed
stream, and records what the grid WOULD have done. Not one pixel changes.

One field session then does two jobs: it yields the baseline of the old path
AND the grid's answer on the same audio, from the same build, with nothing to
revert if the answer is bad.

**Android only, and the gate is in the constructor, not in the queries.** On iOS
the OSF is not whitened (so §4.3's 0.25 attack floor is uncalibrated), the tempo
has no octave guard (so the grid would be evenly and confidently wrong, the
worst failure this architecture has, and `dspOctaveHalves` is not sent so
telemetry would not show it), the native timestamp is the emit instant rather
than the capture instant, and the capture latency is never sent. Shadow data
from iOS would read as the grid failing when it is the platform that is
missing — and three weeks later someone would quote it as evidence against the
architecture.

**The input stream is delayed by three frames.** §4.3's fourth clause needs three
frames of future, so an attack is only confirmed ~32 ms after the fact. Feeding
the grid live and marking the attack on the confirming frame would anchor every
ATTACK epoch 32 ms late. `AttackDetector.lookaheadFrames` is public so the two
cannot drift apart, and a test holds the alignment.

**Found while building it:** "did the colour change" was derived from "how long
since the last change", which hides the FIRST swap of every session — the one
with no gap to measure. Now a fact of its own (§15.29, third instance in a day).

**Flag / key:** `grid_shadow` (new, 0), plus `atk_*`. Both parse their own
prefix, so neither moves `applied` — both are echoed in `remote_cfg.flags`
(`gsh`, `atk`) and registered with `missingConfigKeys`.

**A/B expectation:** none — nothing is drawn. What the session should produce:
`shadow_mode_ratio` mostly `gridLock` means the grid had a tempo to stand on and
the rework is solving the stated problem; mostly `gridCoast` means the grid is
coasting on a guess and the real problem is tempo detection, which this rework
does not touch. That one number is the reason the shadow run exists.

**Revert:** `git revert` this commit; the flag defaults off regardless.

**Outcome:** **migration NOT applied** — `crowd_agent` cannot ALTER (by design)
and the Supabase MCP server is not connected. `supabase/dsp_config_2026_09_13_
grid_shadow_migration.sql` is committed and waiting. Until it runs, the columns
do not exist, both flags stay off, and `remote_cfg.miss` names them — which is
the §12.2 mechanism doing its job rather than a silent failure.

---

### 2026-09-13 — AttackDetector, the native split, and telemetry that ships before the thing it measures

**What:** phase 4 stages A1, A2 and A4.

- `AttackDetector` (`lib/audio/attack_detector.dart`, `atk_enabled = 0`): §4.3's
  four clauses finally have an owner. Median rather than mean, because the five
  frames behind a second hit contain the first one and a mean makes the detector
  deaf for 50 ms after every loud event. Ties in the local-maximum test break
  towards the earlier frame, so a flat top reports where the sound arrived.
- `AudioReactivePlugin.kt` split into `resetDspState` + `processFrame` +
  `processAudioLoop`. A pure move, verified as token streams against the
  original (159 / 168 / 682 tokens identical) and compiled.
- Telemetry for the GridEngine and for shadow mode, **empty**: `grid_mode_ratio`,
  `grid_epoch_n`/`_rate`, `grid_reanchor_count`, `grid_rupture_count`,
  `latency_cal_ms`, `brightness_capped_pct`, `shadow_cv`, `shadow_mode_ratio`,
  `shadow_epoch_n`/`_rate`, `shadow_vs_actual`, `shadow_lock_time`.
- `quality_profile` and `profile_downgrades` in `session_end` — a confounder
  recorded so the baseline can be segmented, not a behaviour change.
- `hasPerformanceIssues` deleted.

**Why:** a metric that arrives in the same release as the behaviour it measures
has no A arm. These ship first so the baseline session and the shadow session
come from the same build.

**Findings this produced, none of them fixed here:**

- `avgDspMs` measures the hop wait on Android and processing on iOS — same name,
  same field, two quantities. Reporting only; nothing decides on it. Seven such
  fields found between the platforms (§15.26), of which `audioDrops` **does**
  decide (quality downgrades) and `t` is what the grid keys off.
- The `0.25` attack floor of §4.3 is calibrated on the Android OSF, which is
  whitened. iOS has no whitening implementation, so the floor is not calibrated
  there.
- A rate computed over a sub-second window turns two epochs into "120 per
  minute". Every rate metric now needs a window of at least a second, and the
  raw count is emitted beside it.
- The downgrade counter, as first written, counted ATTEMPTS: a phone already on
  `safe` calls `_downgradeProfile` on every telemetry frame with drops and
  changes nothing. Moved inside the "did it actually change" branch.

**Flag / key:** `atk_enabled` (new, 0). No config columns yet — nothing reads
them until the wiring.

**A/B expectation:** none. Nothing changes behaviour.

**Revert:** `git revert` the three commits ba1aa29, 0024ebb and the one after.

**Outcome:** analyze clean, 1166 passed, 2 skipped. `dsp_frame_ms` deferred: it
needs a native change and must not land before the A2 split is verified on a
device.

---

### 2026-09-13 — mutation sweep: nine tests asserted nothing, sixteen mechanisms had no test

**What:** every mechanism in `grid_engine.dart` and `grid_trace.dart` was broken
one at a time — 54 mutations, each applied and reverted — and the suite run
against each. Before the fixes:

- **9 tests** that no mutation could fell: 10, 15, 20, 23, 25, 27 and three trace
  tests.
- **16 mechanisms** that no test could fell.

Three shapes of failure, all general, now written up as §14.-1:

1. **Tautology** — the property test read its threshold from the constant it was
   checking, so lowering the 334 ms floor to 1 ms moved the assertion with it.
   The number is WCAG 2.3.1's; the test carries its own copy now.
2. **Symmetric comparison** — test 23 compared host against joiner, both running
   the same code, so any bug in it cancelled. The expectation is computed in the
   test now.
3. **An input that never reaches the mechanism** — test 15 hovered at the clarity
   threshold instead of crossing it, so "at most one transition" held with both
   sustain timers set to zero.

Fixed: tests 10, 15, 20, 23 strengthened; 13 new `mechanism` tests (isolated
attack, minimum dwell, clarity sustain both ways, rounded beat index, IOI
coherence, the 2 s re-anchor gate, silence to HOLD, second-attack window,
density-exit hysteresis, stride 4 at 4/4, BPM range, clarity weights, COAST to
STALE, carried last swap); trace tests gained bisection, silence-mapping and
absolute expectations. Every test now falls to at least one mutation and every
mutation fells at least one test.

**Also:** `tPendingTick` removed from `_newEpoch`. It and the snap-to-old-tick
were one effect by two routes — removing either alone changed nothing, which is
why no test could tell them apart (§15.24). Snapping subsumes it: the first old
tick at or after `start` is never earlier than the next booked tick.

**Why:** a suite that cannot fail reads as coverage. The four empty tests found
the day before were not the whole of it.

**Flag / key:** none. `GridEngine` is still not wired into the app.

**A/B expectation:** none.

**Revert:** `git revert` the commit that follows 40c2c04.

**Outcome:** analyze clean, 1140 passed, 2 skipped (tests 29–30, no traces yet).

---

### 2026-09-13 — grid acceptance suite 30/30, and four of them had been empty

**What:** `GridEngine` completed against the §14 acceptance suite, plus the golden
trace chain (`lib/audio/grid_trace.dart`, `tool/capture_trace.dart`).

Engine, in order of how much each one mattered:

- Swaps in the tests are now **recorded live** and bisected to the microsecond.
  The previous helpers asked the engine, after the run, what colour had been
  showing at some past instant — a question it cannot answer, because it keeps
  no history and answers by extending the current epoch backwards. Tests 1, 6,
  9a and 26 were green and asserted nothing. Test 9b, the one strict enough to
  demand *exactly one* shortened interval, was the only thing that noticed.
- Snapping to an old tick and the `tPendingTick` bound are the same rule by two
  routes, and a phase-moving transition has to escape both. Removing the snap
  alone still landed the alignment fix a whole number of old intervals away.
- The first anchor goes on a **beat**, not on `now + 150 ms`. The 150 ms is a
  floor on when an epoch may start, not on where its anchor sits. Without this
  the grid started a sixth of a beat late and spent four corrections crawling
  back, each a visible 40 ms shortened interval.
- Phase is measured on the grid's **own** beat lattice. Measuring it against the
  beat period last reported meant a halved tempo reading (120 → 60) made half
  the grid's beats look like a half-beat error and triggered a hard re-anchor —
  caused by exactly the octave error §6.1 exists to ignore.
- The absolute floor is measured from the last tick the **outgoing** epoch
  really fires, not the last one before `now`.
- Beat events are indexed with rounding, not `floorDiv`: 27.00 and 26.94 beats
  after the anchor are the same beat, and flooring flipped `posInStride` every
  few seconds at stride 2.
- `GridInput.minScheduleAheadUs` (default 0) — a floor the network layer sets,
  since it is the only part that knows whether anyone is listening.
- Reduced flashing (§11.4): same epoch, colour from `floorDiv(index, 2)`.

**Why:** a suite that cannot fail is worse than no suite, because it reads as
coverage. See §14.0 and §15.23 of `docs/lighting/osnovni-efekt.md`.

**Flag / key:** none — `GridEngine` is not wired into the app yet. Nothing in
this entry changes runtime behaviour.

**A/B expectation:** none yet. When it is wired (phase 4) the metric is
`swap_interval_cv` down and `grid_jitter_max` down, both against the baselines
in `docs/lighting/QUERIES.md`.

**Revert:** `git revert d68e1db` and the trace commit after it.

**Outcome:** tests 29–30 are **skipped**, not passed: they need feature traces
captured from a device and `test/audio/goldens/` is empty. The chain that turns
a capture into a test exists and is itself tested; the capture leg needs a WAV
played through the real Kotlin pipeline.

---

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

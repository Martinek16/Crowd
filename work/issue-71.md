# Issue 71 — Eliminating 25 Hz BankVeto Ping-Pong, BpTempoHold Stale Teleports & Split-Window Octave Double-Counting

**Status:** VERIFIED (dark-launched behind default-OFF flags; pending owner review on `synth_song_23` eval-gate note & optional commit/activation)
**Date:** 2026-11-24
**Scope:** `lib/audio/bank_veto.dart`, `lib/audio/bp_tempo_hold.dart`, `lib/audio/audio_analyzer.dart`, `lib/core/session_report.dart`

---

## Symptom & Field Evidence

1. **25 Hz `BankVeto ↔ TempoConsensus` tempo ping-pong (`400428de@1300-1329s`, `dwl_hold=250/500`, `avg_bpm=119.5`):**
   - `dbpm=158.1`, `bex=159.9`, `pbpm=159.6`, `bank=80.0`.
   - On odd frames `_bankVeto` overrode `effectiveBpm = 80.0` and `_bexHeldBpm = 80.0`, temporarily blocking `_consensus` (`alias(159, 80)`). 20 ms later on even frames BEX restored `_bexHeldBpm = 159.9`, unblocking `_consensus` to override back to `159.0`.
   - Violates **SPEC G1 / R5** (published tempo must not oscillate at frame rate).
2. **`BpTempoHold` dead-zone stale-BPM teleports (`8296450f@381-410s, 450-548s, 649-724s, 2373-2424s`):**
   - Exact remembered BPMs (`181.6`, `148.1`, `157.4`, `159.9`, `199.8`) reappeared whenever `presence < 0.25` even though `BeatDetector`, native bank, and BEX all agreed on the new track (`presence` hovered in `[0.25, 0.50)` so `_goodBpm` was never overwritten, while `audio_analyzer.dart` also skipped `_bpHold.reset()` on `trackGapFlush` and never called `_bpHold.adopt()` after `octRel` / `veto` / `tc_consensus`).
   - Violates **SPEC R5** (track transition must settle smoothly without snapping back to an old song's tempo).
3. **`SessionReport._scanFindings` split-2s-window 2× octave double-counting:**
   - A single `1× ↔ 2×` octave jump occurring midway through a 2 s averaging window produces an average midpoint (`[90, 135, 180]` or `[180, 135, 90]`), causing `_scanFindings` to emit **two** `mid`/`high` non-octave `bpm_jump` findings instead of one `low` octave transition.

*(Investigated & rejected in this issue: `bl_pl_enter_beats` / `bl_pl_switch_cooldown_beats` on `phase_source_selector.dart` and `bank_veto_respect_consensus` on `bank_veto.dart` — both reverted after corpus ablations regressed tracks by −8.08 to −11.80 pts.)*

---

## Root Cause & Change

1. **`bank_veto_cooldown_ms` (`lib/audio/bank_veto.dart`, `lib/audio/audio_analyzer.dart`):**
   - Added conflict-triggered backoff (`cooldownMs`, clamped `0..60000 ms`, Dart default `0.0`): `_bankVeto` records `_lastVetoMs` on fire, and when `_consensus.evaluate(...)` overrides back (`agreed != null`) inside the 200 ms window, `_bankVeto.notifyOverridden(nowMs)` sets `_backoffUntilMs = nowMs + cooldownMs` and resets `_sinceMs` so the bank cannot flip back every 20 ms while valid one-shot pull-downs (without consensus pushback) remain unblocked. Cleared in `reset()`.
2. **`bph_no_stale_jump` (`lib/audio/bp_tempo_hold.dart`, `lib/audio/audio_analyzer.dart`):**
   - When `noStaleJump` (`bph_no_stale_jump >= 0.5`, Dart default `false`), `!wasHolding`, and `presence >= lowPresence`, count consecutive bars (`_mismatchBars`) where `publishedBpm` diverges `> 10%` from `_goodBpm` AND is not a `1× / 2× / 0.5×` harmonic (`!_isHarmonic(publishedBpm / _goodBpm)`); forget stale `_goodBpm` after 2 divergent bars. Wired `_bpHold.reset()` in `trackGapFlush` and `_bpHold.adopt()` in `octRel`, `veto`, and `tc_consensus` (gated on `_bpHold.noStaleJump`).
3. **`SessionReport._scanFindings` (`lib/core/session_report.dart`):**
   - Added `_isValidBpmJumpEdge` and split-2s-window 2× octave coalescing: monotonic `[prev, curr, next]` midpoints (`(curr - prev) * (next - curr) > 0` and `next/prev` within `2.0 ± 0.10` or `0.5 ± 0.05`) emit one `'low'` octave finding (`dur_s: 4.0`). Always active (telemetry reporting only, zero runtime DSP impact).

---

## Result

- **`python .claude/hooks/verify.py`:** PASS (`flutter analyze --no-pub`: `No issues found!`; 31 owning test targets: `+1866 ~2: All tests passed!`).
- **65-track offline corpus (`tools/eval/eval.py` vs `eval/issue71_base` `67.19`):**
  - Default-OFF (`bph_no_stale_jump=0`, `bank_veto_cooldown_ms=0`, `eval/issue71_default_v2`): **`67.19 -> 67.19`** (`0` track diffs on all 65 tracks — byte-identical flag-off behavior).
  - `bph_no_stale_jump=1` alone (`eval/issue71_bph_v2`): `67.14` (`-0.05`); `synth_drop_halftime_140` `68.81 -> 65.65` (`-3.16`), so it must not ship without `bank_veto_cooldown_ms`.
  - Combined arm (`bph_no_stale_jump=1`, `bank_veto_cooldown_ms=10000`, `eval/issue71_final2`): **`67.19 -> 67.54 (+0.35)`**, `synth_mus_halftime_140` `63.50 -> 87.26 (+23.76)`, `synth_drop_halftime_140` `68.81 -> 71.73 (+2.92)`. Only track `< -2.0`: `synth_song_23` (`50.52 -> 46.73`, `-3.79`) — `events.run1.jsonl` shows baseline ping-ponged `139.5 <-> 70.0` at 10 Hz from `t=31.27s` onward; stopping the oscillation held steady `139.5 BPM` (`tempo_octave_tolerant` unchanged `0.908 -> 0.908`, seg-2 latency `10.354s -> 1.757s`, `latency: 0 -> 50.0`), while vs the `70.0 BPM` reference `tempo_strict` moved `0.369 -> 0.255` and `on_beat_share` `0.639 -> 0.205` (`swap_offset_ms` `17.8 -> 88.9 ms`, `-6.51` weighted `on_beat` delta). Both flags remain OFF in Dart/live config pending explicit owner approval of the `synth_song_23` `2×` octave trade-off.
- **93.4 min real-phone field traces (`tools/eval/field_eval.py`, `eval/field/issue71_base` -> `eval/field/issue71_final2`):**
  - `field_2def`: `swaps_min` `72.1 -> 69.1`, `on_grid` `0.993 -> 0.994`, `holds_5s = 0`
  - `field_63f`: `swaps_min` `69.9 -> 67.5`, `on_grid` `0.996 -> 0.997`, `rate_changes_min` `0.05 -> 0.15`, `holds_5s = 0`
  - `field_c32`: `swaps_min` `62.1 -> 63.5`, `on_grid` `0.988 -> 0.986`, `rate_changes_min` `0.14 -> 0.0`, `holds_5s = 0`

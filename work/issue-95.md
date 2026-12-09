# issue-95 — Telemetry gaps in 1.0.0+151 field sessions

## Problem
Field telemetry from 1.0.0+151 (iPhone 12, 7 sessions of 16–116 min):
1. `beat_sample` stops at ~3000 s. Four long sessions had only 46–76 % window coverage.
2. Only 23–37 % of swaps/blocks survive the upload, with nothing to scale by. `calm_on/off`,
   `bpm_state_change` and `src_mismatch` are dropped too.
3. `bex_first_ms` reads ~14 h.
4. `frame_p95_ms` on iOS is always 16.7, while the same sessions have 89 ms frames.
5. The show log has no PULSE / NO PULSE state, no withheld-swap reason and no onsets, and its
   `conf` sits at 0.85.

## Root causes
1. `SessionEventLogger._log`: past `_maxEvents = 5000` only a shared 500-slot lane survived,
   and it covered only sync/lifecycle types. `beat_sample` was not in it.
2. `SupabaseService.capEvents` (upload, `maxCount` 1200) keeps the head (200), the tail (1000)
   and protected types from the middle. The state changes were not protected. The
   `events_downsampled` marker had only overall `total` / `retained` counts.
3. The value was copied from `AudioAnalyzer`. Its `_bexSessionStartMs` was set at the first
   frame the analyzer ever saw. The analyzer lives for the whole process unless
   `show_fresh_analyzer` is on, so the number counted from the start of the process, not from
   the start of the show.
4. The visualizer fed `BetaTelemetryService.onFrameTime` with the ticker delta. That delta
   follows the vsync timestamps (16.7 ms at 60 Hz), not the time a frame takes. Raster-bound
   jank never showed up in it. This was a Dart-side cause, so no native code was involved.
5. `conf` = `AnalyzedAudio.bpmConfidence`, which is `max(raw, 0.85 locked / 0.55 / 0.20)`.
   That is the right variable, but it is floored, so it always reads 0.85 while the clock is
   locked. The raw value is `liveConf`.
   No speech-vs-music decision exists in the code (PulseState / BeatPresence only measure
   pulse), so nothing was added for it.

## Change
- `session_event_logger.dart`: public `protectedCapEvents` = sync/lifecycle + `beat_sample` +
  the state changes (`bpm_state_change`, `calm_on/off`, `src_mismatch`, `eg_state`,
  `sl_stride_chg`, `coast_start/end`, `prior_lock`, `bl_regular`, effect/palette, silence,
  thermal/power/charging, saturation, `watchdog`, `remote_cfg`, `audio_config`, `venue_cal`,
  `learned_state`, `mark`). Each type has its own budget past the cap: 500, and 1500 for
  `beat_sample` (4 h 10 min). A flood of one type cannot starve another. `swap`,
  `swap_blocked`, `error` and the other high-rate rows stay capped.
- `bex_first_ms`: computed in the logger from the first `bexStable` frame, on its session
  clock, like `lock_ms`. The dead analyzer field, getter and parameter were removed.
- `supabase_service.dart` `capEvents`: protects the logger's set as well, and the marker adds
  `kept: {type: [kept, total]}` for every type it thinned.
- `beta_telemetry_service.dart`: `frameSpanMs(FrameTiming)` = `totalSpan` (vsync start to raster
  finish) and `onFrameTimings`. `visualizer_screen.dart` registers a timings callback for the
  whole screen. It feeds the 2 s windows and a ring of the last 3600 spans for the session-end
  `frame_p95_ms` / `frame_drop_pct`. The ticker list stays only for `measuredHz`.
- `show_log.dart` (schema stays 1, nothing existing changes meaning):
  - `tick` rows get `lconf` (raw conf) and `np` (1 = NO PULSE, 0 = CONFIDENT PULSE). Basic
    takes `np` from `SwapEffect.isCalmNow`, the other effects from
    `MusicalFrame.isConfidentPulse`. `np` is absent when not known.
  - New rows: `held:<reason>` (throttled to 250 ms, or 100 ms when the reason changes) and
    `onset` (BeatPresence regular edge, so at most the tempo rate).
  - `tools/eval/run_eval.dart` emits the same rows.

## Payload size
A `beat_sample` row is ~2.75 KB of JSON (measured on 1.0.0+151 rows). A 4 h upload is
1440 × 2.75 KB plus ~1200 other rows, about **4.4 MB** in one PostgREST update of
`app_sessions.events`. The largest `events` value that has landed so far is 1.9 MB.
4.4 MB has not been tried. If the gateway rejects it, the events of that session are lost
(the core row is written separately). Mitigation if it fails in the field: slim `beat_sample`
or upload `events` in parts.

## Dark launch
No flag: these are telemetry rows only. The show's decisions (colour, brightness, swaps) are
unchanged.

## Expectation (field)
- Long sessions: `beat_sample` window coverage close to 100 %.
- iOS `frame_p95_ms` varies and includes build + raster, so values rise on every device.
- `frame_drop_pct` now means "frame span > 33.3 ms".
- `bex_first_ms` is in seconds-range ms.
- Webapp: scale thinned counts by `kept[type][1] / kept[type][0]`.

## Verification
- `test/core/telemetry_gaps_test.dart`: 9 tests, one group per item (4 h cap, flood budget,
  thinning `kept`, `bex_first_ms` at a 14 h clock, FrameTiming span, show-log
  `lconf` / `np` / `held` / `onset`).
- analyze clean. `test/core` green. verify.py: see the commit.
- Eval gate: not applicable. No audio/visual decision changed, and the eval output gets only
  extra rows that `metrics.py` ignores. Not run through `make eval-compare` (UNVERIFIED).
- Device: untested. Owner field test: a session over 1 h on iOS, then check `beat_sample`
  coverage and `frame_p95_ms`.

## Open
- Speech-vs-music: no decision exists to log. Add it when a detector exists.

## Revert
`git revert <sha>`

## Payload bound (from PR 2, superseded there)

`capEvents` keeps at most 400 mid-log `beat_sample` rows (every k-th), with a `beat_samples_thinned` marker and the count in `kept.beat_sample`. A 4 h log otherwise uploads ~4.4 MB; the largest landed so far is 1.9 MB. Test: `a 4 h log keeps at most ~400 mid beat_sample rows, marked`.

Renumbered from issue-92 to issue-95 (PR 3 also took 92).

Also from PR 2: mid-session `duration_s` was `DateTime.now()` minus the SessionClock start (about the Unix time, seen on 80fc6fa3); now `SessionEventLogger.elapsedMs`.

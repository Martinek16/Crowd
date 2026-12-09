# Issue 94 — Telemetry: event cap starves long sessions, live duration is Unix time

_Renumbered from issue-91 on 2026-12-09: issue-91 was already taken by another unmerged branch. Commit messages before the rename still say issue-91._

## Context
Found while building the webapp session engine (crowd-webapp `feat/session-engine`,
`docs/AUDIT-2026-12.md` §3.2).

1. **Event cap.** `SessionEventLogger` caps the event list at 5000. Per-swap rows (`swap`,
   ~3 600/h) and withheld-swap rows (`swap_blocked`, ~1 300/h) share that budget, so it is full
   after ~50 min. From then on every normal event stops, `beat_sample` included — the 10 s
   windows the webapp scores a session on. Measured: 8296450f (`cap_reached` at 2948 s of
   5183 s), cd1f824d (3206 s of 6740 s); 24 sessions on prod carry `cap_reached`.
2. **Live duration.** Three mid-session writes compute
   `durationS = DateTime.now().millisecondsSinceEpoch - _sessionEventLogger.startMs`.
   `startMs` is on `SessionClock` (a stopwatch since app launch), not on the epoch, so the
   result is roughly the Unix time: running iOS session 80fc6fa3 stored
   `duration_s = 1 796 681 563`, and the partial report's `duration_s` is wrong the same way.
   The final write on clean exit already used the right value, so ended sessions looked fine.

## Changes
- `lib/core/session_event_logger.dart`: `swap` / `swap_blocked` get their own budget
  (`_maxDetailEvents` = 4000, marker `detail_cap_reached`); the 5000 budget now counts only
  normal events, which lasts ~10 h. New `elapsedMs` getter on the logger's own clock;
  `startMs` doc warns against mixing clocks.
- `lib/features/visualizer/visualizer_screen.dart`: the three mid-session duration writes
  (pause flush, partial report, periodic flush) use `elapsedMs`.
- `lib/core/supabase_service.dart`: `detail_cap_reached` is kept by upload downsampling.
  Upload payload bound (qa-specialist review, MAJOR): `beat_sample` rows are ~2.5 KB (measured
  2.3–2.7 KB on 0625c7df / 8296450f) and protected in `capEvents`; with the cap fix a 4 h session
  would upload ~1 440 of them (~3.6 MB). `capEvents` now keeps at most 400 mid-session samples
  (every k-th, evenly) and adds a `beat_samples_thinned {total, kept, every}` marker; head and tail
  stay complete. Largest events payload that has landed so far: 1.9 MB.
- `_uploadPartialReport` lost its unused `nowMs` parameter.

Telemetry only — no audio, visual or config change, no flag (a bug fix, nothing to A/B).
Eval gate not applicable. Memory bound: at most 4000 + 5000 + 500 reserved rows (was 5500). Upload: at most ~1 200 head/tail + 400 mid samples + other protected rows.

## Expectation
Sessions longer than ~50 min keep `beat_sample` windows to the end; the webapp's "event log
full" hole moves from ~50 min to ~10 h. `app_sessions.duration_s` of a running session equals
its age in seconds on both platforms.

## Verify
New tests: detail budget (swap and swap_blocked share it; swaps still recorded after the normal
cap), `elapsedMs` on the logger clock, `capEvents` thinning (bounded, evenly spread, marker,
untouched head/tail) and no thinning below the bound. Not covered by a test: the three
visualizer call sites (widget-level); checked by review. `python .claude/hooks/verify.py --base main` OK (analyze clean, 918 tests). Device: untested (needs an APK
and a > 50 min session).

## Revert
`git revert <sha>`.

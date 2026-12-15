# issue-133 — Whole-session A/B (`alt_per_session`, dark)

Status: implemented (1.0.0+165).

## Motivation
Owner (2026-12-15): switching arms every 5 minutes mid-session disrupts visual review and mixes states within one show. Wants whole-session A/B (session 1 = A, session 2 = B, balanced A/B/B/A) for any keys in `alt_b`.

## Change (dark, default OFF)
- `lib/core/alt_split.dart`: `AltSplit.apply(cfg, elapsedMs, {int sessionN = 0})` checks `alt_per_session >= 0.5` (finite). When active with a valid `alt_b` overlay, picks arm from `sessionPattern = [0, 1, 1, 0]` using `sessionN` (`AbSplit.n`) and returns `nextMs = null` (no mid-session switch). Rejects non-finite overlay values. When OFF, bit-identical to legacy time-based `alt_period_min`.
- `lib/features/visualizer/visualizer_screen.dart`: passes `sessionN: AbSplit.n` (already awaited via `await AbSplit.ready`) and logs `aps` in `remote_cfg`.
- `test/core/alt_split_test.dart`: verifies A/B/B/A pattern, `nextMs == null` even at 2 h elapsed, `sessionN <= 0` fallback, `NaN` flag/overlay safety.

## Revert
Set `alt_per_session = 0` in `dsp_config`.

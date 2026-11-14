# Issue 63: Visual Cadence Telemetry — Dropped Beat Accounting & Block Reason Aggregation

## 1. Problem Description
Field testing across varied music genres (notably rock and band music with dense guitar saturation and vocal presence) showed that the app occasionally skips an expected color swap on audible beats.
Previously:
1. `SessionReport` only aggregated basic medians (`ev_s`, `gap_p50`, `off_p50`, `cad_frac`) without session-wide gap distributions or block attribution.
2. `swap_drought` findings only triggered on total freeze/silence for ≥6 seconds, remaining completely blind to 1–2 dropped swaps (gaps of 3 or 4 beats, ~1.5–2.5 s).
3. The webapp had no direct visibility into why an expected beat was dropped (whether blocked by `hd` heard gate, `pg` phase guard, or `b_gap`/`rf` refractory limiter).

## 2. Solutions Applied
1. **Visual Cadence Aggregation (`_computeVisual`):**
   - Aggregated `sgap` histogram `[sub, 1, 2, 3, 4, 5+]` across all `beat_sample` windows.
   - Computed `dropped_beats` (sum of gaps ≥3 beats), `dropped_beats_pct`, and `stride2_pct`.
   - Aggregated session-wide block reasons map `blocks` (`{'hd': n, 'pg': n, 'rf': n, ...}`) and identified `top_block_reason`.
2. **Cadence Drop Finding Scanner (`_scanFindings`):**
   - Added `cadence_drop` finding emitted for windows with ≥2 dropped swaps and ≥25% cadence drop.
   - Attached block diagnostics (`data: {'dropped': n, 'total': n, 'blocks': {...}}`) for webapp drill-down.
3. **Exact Visual Swaps & Block Tracking (`SessionEventLogger`):**
   - In `logSwap`: emitted timestamped `{'e': 'swap', 'p': path}` event into the session timeline.
   - In `logSwapBlocked`: emitted rate-limited (≤1/100ms or on transition) `{'e': 'swap_blocked', 'r': reason}` event into timeline.
4. **Telemetry Protection against Mid-Session Truncation (`capEvents`):**
   - Enhanced `SupabaseService.capEvents` so high-value incidents (`cadence_drop`, `watchdog`, `swap_drought`, `swap_burst`, `bpm_jump`, `lock_lost`, `soft_reset`, `silence_*`, `thermal_*`) are NEVER dropped during mid-session downsampling.
5. **Webapp Master DSP Timeline & Cadence Explorer:**
   - Displayed exact visual swap dots on `MainDspExplorer` alongside OSF and beats.
   - Displayed blocked swaps with gate code tags (`[HD]`, `[PG]`, `[RF]`, `[BG]`).
   - Integrated `VisualCadenceCard` into both Timeline and Analysis tabs.
   - Consolidated `ReportTab` directly into `AnalysisTab` and removed the dead separate tab.
   - Preserved all single-occurrence incidents in `sessionVerdict.ts` so no error is hidden under "expected".
6. **Offline Deterministic Verification:**
   - Dart tests in `test/core/session_report_test.dart` and `test/core/supabase_service_events_test.dart` green (31/31 and 4/4).
   - `dart analyze lib/`: 0 issues found.
   - `npx tsc --noEmit` in `C:\Crowd\webapp`: 0 errors.

## 3. Verification
- `dart analyze lib/`: 0 issues found.
- `flutter test test/core/session_report_test.dart`: 31/31 tests green.

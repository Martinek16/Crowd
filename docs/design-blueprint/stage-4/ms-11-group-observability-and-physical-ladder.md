# MS-11 — Group Session Correlation, Monotonic Protected Telemetry & `2 -> 5 -> 15` Validation Ladder

> **Status:** `APPROVED (2026-11-28) — Queued After MS-10`  
> **Stage & Domain:** Stage 4 (Stability, Telemetry & Empirical Validation) · Group Observability & Field Ladder

---

## 1. Current State & Exact Code Locations (Verified Facts)

1. **`SessionEventLogger` relies on wall-clock `DateTime.now()` for durations/timestamps (`lib/core/session_event_logger.dart:572, 1746, 2544`):**
   - `_startMs = DateTime.now().millisecondsSinceEpoch;` (`:572`) and `t = DateTime.now().millisecondsSinceEpoch - _startMs!` (`:1746, :2544`). NTP adjustments, timezone/clock shifts, or suspend/resume cycles corrupt relative event timestamps (`t`) and session durations.
2. **Event cap `_maxEvents = 5000` silently drops late sync telemetry (`lib/core/session_event_logger.dart:194, 2545-2548`):**
   - Once `_events.length >= 5000` (reached in long dense beat sessions), every subsequent event — including `sync_ctx`, `sync_sum`, `grid_swap`, and `session_end` — is discarded after a single `cap_reached` entry.
3. **No `group_session_id` correlating host and client sessions (`supabase/bootstrap.sql:218-250`, `lib/features/group_mode/group_repository.dart:1414, 1477`):**
   - `app_sessions` stores individual `session_id` and `event_code`, which cannot disambiguate back-to-back runs or correlate which client phones joined the same host show instance for multi-phone spread evaluation.

---

## 2. Target Architecture

1. **Monotonic Clock + Injectable Time in `SessionEventLogger` (`lib/core/session_event_logger.dart`):**
   - Replace `DateTime.now().millisecondsSinceEpoch` for session elapsed timing (`_startMs`, relative `t`, beat-sample window boundaries, sync latency diffs) with `SessionClock.nowMs` (backed by monotonic `Stopwatch` in `lib/audio/session_clock.dart`) via an injectable `int Function()? clockNowMs` test seam (preserving zero wall-clock drift). Keep UTC ISO strings strictly for human-readable DB column metadata (`started_at`/`ended_at`).
2. **Protected Telemetry Lane at Event Cap (`lib/core/session_event_logger.dart`):**
   - Partition cap handling (`_maxEvents = 5000`):
     - Reserve the top `500` slots (or guarantee eviction of low-priority `beat_sample` / `swap_heard` bursts when near cap) for critical sync & lifecycle events (`sync_ctx`, `sync_sum`, `grid_swap`, `member_join`, `member_leave`, `cap_reached`, `session_end`).
     - Ensure `sync_*` and `grid_swap` never silently disappear even on 60+ minute concert sessions.
3. **Backward-Compatible `group_session_id` Correlation (`JOIN_ACK` -> `app_sessions`):**
   - Host generates one UUIDv4 `groupSessionId` per live show (`GroupSession`), serialized as a backward-compatible trailing 16-byte binary field (or length-guarded optional suffix) on `PacketType.joinAck` (`group_repository.dart:1414, 1477`). Legacy clients stop reading at the existing byte boundary cleanly.
   - New migration `supabase/20261128_stage4_group_session_id.sql` adds `group_session_id text` (+ index `idx_app_sessions_group_session_id`) to `app_sessions` (plus `bootstrap.sql` parity).
   - `SupabaseService.insertAppSession` writes `group_session_id` (only when non-null; graceful fallback if column missing in older schemas).
4. **Empirical `2 -> 5 -> 15` Android Physical Validation Ladder (`work/stage4-ladder/` or `work/issue-85.md`):**
   - Sequential validation using `tools/sync_clicks.py` + `app_sessions` + battery/thermal logs across real Android hardware:
     - **Tier 1 (2 phones):** Baseline Wi-Fi Aware NAN vs UDP fallback parity across `Basic` + `Flash` (`fe_torch_sync=1`, `fe_no_pulse_off=1`).
     - **Tier 2 (5 phones):** Multi-device join speed (`>= 95%` join success), late joiner parity, sustained 30+ min acoustic/battery run.
     - **Tier 3 (up to 15 phones):** High-density venue stress test (Wi-Fi Aware 8-peer NAN + UDP fan-out), measuring thermal stability and reconnection recovery (`<= 10 s`).

---

## 3. Android & iOS Impact (D2 Check)

- **Platform parity:** `SessionClock.nowMs`, protected event ring/eviction, and `JOIN_ACK` `group_session_id` trailing bytes are 100% pure Dart and identical on Android and iOS (`app_sessions.group_session_id` accepts both platforms cleanly for Stage 6 cross-platform sync analytics).

---

## 4. Invariants & Acceptance Criteria

- **Invariants:**
  - `JOIN_ACK` remains 100% backward-compatible with pre-MS-11 host/client builds (length-guarded trailing suffix only).
  - Monotonic `t` offsets in `SessionEventLogger` are non-decreasing (`t[i+1] >= t[i]`).
- **Exit Criteria:**
  1. Pure-Dart tests in `test/core/session_event_logger_stage4_test.dart` verify:
     - Monotonic timestamps stay strictly valid across simulated wall-clock jumps (`clockNowMs` monotonic).
     - After exceeding 5,000 normal events, subsequent `sync_ctx`, `sync_sum`, `grid_swap`, and `session_end` events are still recorded.
  2. Pure-Dart test in `test/features/group_mode/group_session_id_sync_test.dart` verifies host `JOIN_ACK` encodes `groupSessionId` cleanly, client decodes matching UUIDv4, and legacy shorter `JOIN_ACK` payloads parse cleanly with `groupSessionId == null`.
  3. **Founder Physical Validation Log (`2 -> 5 -> 15` phones)** records empirical measurements passing all 5 D5 dimensions:
     - Audio detection quality (`dropped_beats_pct < 8%`)
     - End-to-end audio-to-screen latency
     - Sync spread (`p95 <= 25 ms`, `max <= 45 ms` in Tier 1–2 lab Wi-Fi/NAN, full empirical measurement recorded in Tier 3)
     - Battery drain (`%/hr`) & thermal peak (`< 2`)
     - Join reliability (`>= 95%`) & disconnect recovery (`<= 10 s`).

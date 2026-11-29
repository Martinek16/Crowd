# Issue 85 — MS-11: Group Session Correlation, Monotonic Protected Telemetry & Validation Ladder

- **Stage / Milestone:** Stage 4 (`MS-11`, see [ms-11-group-observability-and-physical-ladder.md](../docs/design-blueprint/stage-4/ms-11-group-observability-and-physical-ladder.md))
- **Status:** In progress on `feat/ms-11-group-observability-and-ladder`

## Scope
1. **Monotonic Clock & Protected Telemetry Lane (`lib/core/session_event_logger.dart`, `lib/core/supabase_service.dart`):**
   - Replace `DateTime.now().millisecondsSinceEpoch` inside `SessionEventLogger` with injectable monotonic `SessionClock.nowMs` (`Stopwatch`-backed) and update unset sentinels to `-1`.
   - Reserve a protected `500`-event lane past `_maxEvents = 5000` (and align `SupabaseService._protectedEvents`) so `sync_ctx`, `sync_sum`, `grid_swap`, `member_join`, `member_leave`, `cap_reached`, and `session_end` are never silently dropped on long shows.
2. **Backward-Compatible `group_session_id` Correlation (`lib/features/group_mode/join_ack_codec.dart`):**
   - Host generates one UUIDv4 `groupSessionId` per live show, sent inside `PacketType.joinAck` JSON alongside NAN 255-byte trimming and sanitized by clients (legacy hosts without `groupSessionId` cleanly resolve to `null`).
   - Recorded to `app_sessions.group_session_id` via `supabase/20261129_stage4_group_session_id.sql` (plus `bootstrap.sql` parity and pre-migration schema fallback in `SupabaseService.insertAppSession`).

## Physical Validation Ladder Runbook (`2 -> 5 -> 15` Phones)
Execute sequentially with `tools/sync_clicks.py` and `app_sessions` telemetry (`WHERE group_session_id = '<uuid>'`):

| Tier | Devices | Transport Focus | Target D5 Gates |
|---|---|---|---|
| **Tier 1** | 2 Android phones | Wi-Fi Aware NAN vs UDP parity (`Basic` + `Flash`, `fe_torch_sync=1`, `fe_no_pulse_off=1`) | `dropped_beats_pct < 8%`, `p95 <= 25 ms`, `max <= 45 ms` |
| **Tier 2** | 5 Android phones | Join reliability, late joiner sync, sustained 30+ min thermal/battery run | `join >= 95%`, `p95 <= 25 ms`, `thermal_peak < 2`, `battery_drain_pct_hr` logged |
| **Tier 3** | 15 Android phones | High-density NAN (<=8 peer DP) + UDP fan-out, reconnect after drop | Empirical `p95` spread recorded, disconnect recovery `<= 10 s`, `thermal_peak < 2` |

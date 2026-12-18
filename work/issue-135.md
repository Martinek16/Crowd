# issue-135 — Telemetry delta checkpoints, off-frame report, optimistic feedback

Status: implemented, dark (`tel_delta_enabled`, `tel_offload_enabled` default OFF). Unverified on a phone.

## Motivation (audit 2026-12-18, thread "Popiši efekte in podatkovni sloj")
- DB 387/500 MB (free plan); `app_sessions` 159 MB, of it `events` 135 MB.
- pg_stat_statements: `UPDATE app_sessions SET events` 5,818x at 150 ms mean (+6,706x at 99 ms with the core payload); `beta_dsp_log` upsert 9,039x at 98 ms; `beta_beat_events` 12,793x at 48 ms.
- Every 2-min checkpoint re-sent the whole session so far, JSON-encoded on the UI isolate, in the same audio-frame callback as the show-log flush and `SessionReport.compute`.
- The append triggers `beta_dsp_log_append_arrays` / `beta_beat_events_append_arrays` already honour `flush_offset`, but the app never sent it. They only do so on UPDATE: an upsert runs the INSERT branch first, which clears `flush_offset` (checked in a rolled-back transaction). `summary` (dsp) and `conf_raw`/`bass_raw` (beats) are not named by the triggers, so they are always sent whole.

## Change
- `SupabaseService.betaDspPayload` (extracted, offset-aware), `beatEventsDeltaPayload`, `sendRowDelta` (no outbox, no schema ladder: a queued delta would be replaced by the next under the same dedup key), `appendSessionEvents` + `eventsDeltaOffset`; `telDelta` from `tel_delta_enabled`.
- `BetaTelemetryService._flushDelta`: offsets advance only on a confirmed write.
- `patchAppSessionProgress`: RPC append from a confirmed prefix; full write when nothing confirmed, buffer reset, or > 1200 events (stored array is a head/tail cut).
- `visualizer_screen`: `tel_offload_enabled` → partial report in `Isolate.run` (4 OSF-gate DspParams carried over; falls back on-thread on error), beta flush ≥ 30 s after the events flush.
- Feedback: optimistic thank-you; offline → outbox; rejection → form back with error.
- Migration `supabase/telemetry_2026_12_18_append_session_events.sql` (applied 2026-12-18).

## Measured offline
`test/core/telemetry_delta_test.dart`, 60-min session, 2-min checkpoints: beta checkpoint bytes 41.2 MB → 9.4 MB (23 %).

## A/B expectation
pg_stat time of checkpoint statements down; no change in stored data; `frame_drop_pct` around checkpoints down.

## Revert
`tel_delta_enabled=0`, `tel_offload_enabled=0`; drop function `append_session_events`.

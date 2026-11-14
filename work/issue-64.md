# Issue 64: Commercial-Grade Telemetry — Anomaly Triggers, Visual/Sync Channels & Score Alignment

## 1. Problem Description
Reviewing the end-to-end telemetry pipeline (`crowd` app -> Supabase -> `webapp`) for commercial launch readiness identified four structural gaps:
1. **Commercial Tiering Blind Spots (`BetaTelemetryService.decideTier`):**
   - At public launch, `tier 0` sessions withhold `beta_dsp_log` and `beta_beat_events` unless sampled, beta opt-in, or triggered by `_anomalyReasons`.
   - `_anomalyReasons` only checked `freeze`, `plugin_frozen`, `soft_reset`, `searching > 50%`, `droughts >= 2`, `thermal >= 2`, and `reportScore < 50`, missing `bpm_jumps`, `cadence_drop` (`dropped_beats_pct`), and `sync_degraded`.
2. **Missing 2-Second Time-Series Channels:**
   - **Visual brightness:** `beta_dsp_log` tracked swap counts and `brt_writes_n` (10 s) but lacked 2-s `brt_min` / `brt_avg` / `brt_max`, making it impossible to distinguish NO PULSE breathing from a visual freeze in the webapp.
   - **Group Sync:** `beta_dsp_log` only had `latency_ms` and session-total `packet_loss`, lacking 2-s `sync_off_ms` and `sync_stale_pct` time-series.
3. **Over-Optimistic `SessionReport._qualityScore`:**
   - `_qualityScore` ignored `dropped_beats_pct` and non-octave `bpm_jump`s, allowing sessions with broken cadence or jumping tempo to score 90+.
4. **Config Fingerprint:**
   - `remote_cfg` logged key counts without a deterministic config hash (`cfg_hash`) to uniquely identify the exact parameter set across A/B runs.

## 2. Planned Changes
1. **`BetaTelemetryService` (`lib/core/beta_telemetry_service.dart`):**
   - Add `onVisualFrame(double brightness)` and `onSyncSample({required int offsetMs, required bool stale})` accumulators flushed into 2-s snapshots (`brt_min`, `brt_avg`, `brt_max`, `sync_off_ms`, `sync_stale_pct`).
   - Expand `_anomalyReasons` / `decideTier` with `bpm_jumps`, `cadence_drop`, and `sync_degraded`.
2. **`SupabaseService.sendBetaDspBatch` (`lib/core/supabase_service.dart`):**
   - Serialize `brt_min`, `brt_avg`, `brt_max`, `sync_off_ms`, `sync_stale_pct` into `beta_dsp_log.summary` JSONB (zero schema migration required).
3. **`SessionReport` (`lib/core/session_report.dart`):**
   - Penalize `dropped_beats_pct > 5%` (up to -15 pts when `sgap_total >= 5`) and non-octave `bpm_jump`s >= 3 (up to -10 pts) in `_qualityScore`.
4. **`SessionEventLogger` (`lib/core/session_event_logger.dart`):**
   - Emit deterministic `cfg_hash` in `logRemoteConfig`.
5. **Webapp (`C:\Crowd\webapp`):**
   - Extend `DspLog` (`lib/types.ts`) and `DspPoint` (`lib/scoring/dspPoints.ts`) to parse `brt_min/avg/max`, `sync_off_ms`, and `sync_stale_pct` from `beta_dsp_log.summary`.
